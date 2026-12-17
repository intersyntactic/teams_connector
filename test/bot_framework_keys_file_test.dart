import 'dart:convert';
import 'dart:io';

import 'package:checked_json/checked_json.dart';
import 'package:is_teams_conversation_connector/is_teams_conversation_connector.dart';
import 'package:is_teams_conversation_connector/src/replace_file_whole.dart';
import 'package:test/test.dart';

import 'support/fixtures.dart';

final jwksUri = Uri.parse('https://login.botframework.com/v1/.well-known/keys');

/// Microsoft's key set as the fixtures make it, with a certificate chain on
/// each key, as Microsoft serves them.
JsonObject servedKeySet() {
  final jwks = JsonObject.decode(jwksJson);
  return JsonObject.of({
    'keys': [
      for (final k in jwks.objects('keys'))
        {
          ...k,
          'x5t': 'thumbprint',
          'x5c': ['MIIcertificate-chain'],
        },
    ],
  });
}

void main() {
  setUpAll(setUpKeys);

  group('fetching', () {
    test('fetches the OpenID document, then the key set it names', () async {
      final fetched = <Uri>[];
      final jwks = await fetchBotFrameworkKeySet((url) async {
        fetched.add(url);
        return url == botFrameworkOpenIdDocument
            ? jsonEncode({'jwks_uri': jwksUri.toString()})
            : jwksJson;
      });
      expect(fetched, [botFrameworkOpenIdDocument, jwksUri]);
      expect(jwks.objects('keys'), hasLength(3));
    });

    test('refuses a key set served over plain http', () {
      expect(
        fetchBotFrameworkKeySet(
          (url) async => jsonEncode({
            'jwks_uri': 'http://login.botframework.com/v1/.well-known/keys',
          }),
        ),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('what the fetcher writes', () {
    test('only the RSA keys endorsed for msteams, and only what the gate '
        'reads of them', () {
      final contents = botFrameworkKeysFileContents(
        jwks: servedKeySet(),
        fetchedAt: now,
      );
      final written = contents.objects('keys');
      expect(written.map((k) => k.string('kid')), ['k1']);
      expect(written.single.keys, {
        'kty',
        'use',
        'kid',
        'n',
        'e',
        'endorsements',
      });
      expect(contents.string('fetchedAt'), '2026-11-06T10:00:00.000Z');
    });

    test('reads back as the same key the gate would have used', () {
      final read = readBotFrameworkKeysFile(
        JsonObject.decode(
          jsonEncode(
            botFrameworkKeysFileContents(jwks: servedKeySet(), fetchedAt: now),
          ),
        ),
      );
      expect(read.fetchedAt, now);
      final key = read.keys.byId('k1')!;
      expect(key.key.modulus, keys.byId('k1')!.key.modulus);
      expect(key.key.exponent, keys.byId('k1')!.key.exponent);
      expect(key.endorsements, {'msteams', 'skype'});
      expect(read.keys.byId('k2'), isNull);
    });

    test('writes nothing for a set with a malformed Teams key', () {
      final jwks = JsonObject.of({
        'keys': [
          ...servedKeySet().objects('keys'),
          {
            'kty': 'RSA',
            'kid': 'bad',
            'n': '***',
            'e': 'AQAB',
            'endorsements': ['msteams'],
          },
        ],
      });
      expect(
        () => botFrameworkKeysFileContents(jwks: jwks, fetchedAt: now),
        throwsA(isA<FormatException>()),
      );
    });

    test('passes over a malformed modulus on another channel\'s key', () {
      final jwks = JsonObject.of({
        'keys': [
          ...servedKeySet().objects('keys'),
          {
            'kty': 'RSA',
            'kid': 'bad',
            'n': '***',
            'e': 'AQAB',
            'endorsements': ['skype'],
          },
        ],
      });
      final written = botFrameworkKeysFileContents(jwks: jwks, fetchedAt: now);
      expect(written.objects('keys').map((k) => k.string('kid')), ['k1']);
    });

    test('writes nothing for a set with no key endorsed for msteams', () {
      final jwks = JsonObject.of({
        'keys': [
          for (final k in servedKeySet().objects('keys'))
            if (k.string('kid') != 'k1') k,
        ],
      });
      expect(
        () => botFrameworkKeysFileContents(jwks: jwks, fetchedAt: now),
        throwsA(isA<FormatException>()),
      );
    });

    for (final (name, keys) in [
      ('no keys', () => <Object?>[]),
      (
        'no key endorsed for msteams',
        () => [
          for (final k in servedKeySet().objects('keys'))
            if (k.string('kid') == 'k2') k,
        ],
      ),
    ]) {
      test('refuses a file with $name: it would 401 every delivery', () {
        final contents = JsonObject.of({
          'fetchedAt': '2026-11-06T10:00:00.000Z',
          'keys': keys(),
        });
        expect(
          () => readBotFrameworkKeysFile(contents),
          throwsA(isA<FormatException>()),
        );
      });
    }

    test('refuses a key set where two RSA keys share a kid', () {
      final k1 = servedKeySet().objects('keys').first;
      expect(
        () => BotFrameworkKeys.parse(
          JsonObject.of({
            'keys': [k1, k1],
          }),
        ),
        throwsA(isA<JsonFieldException>()),
      );
    });

    test('refuses a file whose fetch time is not UTC', () {
      final contents = JsonObject.of({
        ...botFrameworkKeysFileContents(jwks: servedKeySet(), fetchedAt: now),
        'fetchedAt': '2026-11-06T10:00:00',
      });
      expect(
        () => readBotFrameworkKeysFile(contents),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('the relay reading the file', () {
    late FileVersion? version;
    late String contents;
    late int reads;
    late bool readRefused;
    late List<String> logged;

    String written({DateTime? fetchedAt}) => jsonEncode(
      botFrameworkKeysFileContents(
        jwks: servedKeySet(),
        fetchedAt: fetchedAt ?? now,
      ),
    );

    setUp(() {
      contents = written();
      version = (modified: now, size: contents.length);
      reads = 0;
      readRefused = false;
      logged = [];
    });

    BotFrameworkKeysFromFile reader() => BotFrameworkKeysFromFile(
      BotFrameworkKeysFilePath.parse('/keys.json')!,
      versionOfFile: () => version,
      readFile: () {
        reads++;
        if (readRefused) {
          throw const FileSystemException(
            'Cannot open file',
            '/keys.json',
            OSError('Permission denied', 13),
          );
        }
        return contents;
      },
      log: logged.add,
    );

    KeysFileProblem? problemAt(BotFrameworkKeysFromFile r, DateTime at) =>
        switch (r.current(at)) {
          UsableBotFrameworkKeys() => null,
          NoUsableBotFrameworkKeys(:final problem) => problem,
        };

    test('uses keys up to 24 hours old, and refuses them after', () {
      final r = reader();
      expect(problemAt(r, now), isNull);
      expect(problemAt(r, now.add(botFrameworkKeysMaxAge)), isNull);
      expect(
        problemAt(
          r,
          now.add(botFrameworkKeysMaxAge + const Duration(seconds: 1)),
        ),
        KeysFileProblem.tooOld,
      );
    });

    test('refuses keys fetched more than five minutes ahead of its clock', () {
      final r = reader();
      expect(problemAt(r, now.subtract(botFrameworkKeysMaxAhead)), isNull);
      expect(
        problemAt(
          r,
          now.subtract(botFrameworkKeysMaxAhead + const Duration(seconds: 1)),
        ),
        KeysFileProblem.fetchedInTheFuture,
      );
    });

    test('reads the file once while it is unchanged', () {
      final r = reader();
      for (var i = 0; i < 5; i++) {
        r.current(now);
      }
      expect(reads, 1);
    });

    test('reads a replaced file at the next delivery, with no restart', () {
      final r = reader();
      final later = now.add(const Duration(hours: 30));
      expect(problemAt(r, later), KeysFileProblem.tooOld);
      contents = written(fetchedAt: later);
      version = (modified: later, size: contents.length);
      expect(problemAt(r, later), isNull);
      expect(reads, 2);
    });

    test('has no keys while there is no file, and reads one that comes', () {
      version = null;
      final r = reader();
      expect(problemAt(r, now), KeysFileProblem.missing);
      expect(reads, 0);
      version = (modified: now, size: contents.length);
      expect(problemAt(r, now), isNull);
    });

    test("an unreadable file leaves no keys, never the last file's", () {
      final r = reader();
      expect(problemAt(r, now), isNull);
      contents = '{"fetchedAt": "half a fi';
      version = (modified: now.add(const Duration(hours: 1)), size: 23);
      expect(problemAt(r, now), KeysFileProblem.unreadable);
      expect(logged.single, contains('unreadable'));
    });

    test('a refused read is tried again at the next delivery, so fixing '
        'the permission needs no new file', () {
      readRefused = true;
      final r = reader();
      expect(problemAt(r, now), KeysFileProblem.unreadable);
      expect(problemAt(r, now), KeysFileProblem.unreadable);
      expect(reads, 2);
      expect(logged, hasLength(1), reason: 'logged once while it lasts');
      expect(logged.single, startsWith(KeysFileProblem.unreadable.reason));
      readRefused = false;
      expect(problemAt(r, now), isNull);
      expect(reads, 3);
    });

    test('contents that do not parse are read once per version', () {
      contents = '{"fetchedAt": "half a fi';
      final r = reader();
      expect(problemAt(r, now), KeysFileProblem.unreadable);
      expect(problemAt(r, now), KeysFileProblem.unreadable);
      expect(reads, 1);
      expect(logged, hasLength(1));
    });

    test('every reason starts with the one prefix', () {
      for (final problem in KeysFileProblem.values) {
        expect(problem.reason, startsWith(keysUnusablePrefix));
      }
    });

    test('a file that is back after going missing is read again', () {
      final r = reader();
      expect(problemAt(r, now), isNull);
      final was = version;
      version = null;
      expect(problemAt(r, now), KeysFileProblem.missing);
      version = was;
      expect(problemAt(r, now), isNull);
      expect(reads, 2);
    });

    test('reads a real file from disk', () {
      final dir = Directory.systemTemp.createTempSync('teams-keys');
      addTearDown(() => dir.deleteSync(recursive: true));
      final path = '${dir.path}/keys.json';
      final r = BotFrameworkKeysFromFile(BotFrameworkKeysFilePath.parse(path)!);
      expect(problemAt(r, now), KeysFileProblem.missing);
      replaceFileWhole(path, written());
      expect(problemAt(r, now), isNull);
    });

    test('a file in a directory this user cannot enter is unreadable, '
        'not missing', () {
      final dir = Directory.systemTemp.createTempSync('teams-keys');
      final path = '${dir.path}/keys.json';
      replaceFileWhole(path, written());
      Process.runSync('chmod', ['000', dir.path]);
      addTearDown(() {
        Process.runSync('chmod', ['700', dir.path]);
        dir.deleteSync(recursive: true);
      });
      final r = BotFrameworkKeysFromFile(BotFrameworkKeysFilePath.parse(path)!);
      expect(problemAt(r, now), KeysFileProblem.unreadable);
      Process.runSync('chmod', ['700', dir.path]);
      expect(problemAt(r, now), isNull);
    });
  });

  group('the keys file path', () {
    test('is absolute', () {
      expect(
        BotFrameworkKeysFilePath.parse('/var/keys.json')?.path,
        '/var/keys.json',
      );
      for (final s in ['', 'keys.json', './keys.json', '/a\x00b']) {
        expect(BotFrameworkKeysFilePath.parse(s), isNull, reason: s);
      }
    });
  });

  group('replacing the file whole', () {
    late Directory dir;

    setUp(() => dir = Directory.systemTemp.createTempSync('teams-keys'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('replaces it, leaving nothing beside it', () {
      final path = '${dir.path}/keys.json';
      replaceFileWhole(path, 'first');
      replaceFileWhole(path, 'second');
      expect(File(path).readAsStringSync(), 'second');
      expect(dir.listSync().map((e) => e.path), [path]);
    });

    test('removes what a killed writer left beside it, and nothing else', () {
      final path = '${dir.path}/keys.json';
      File('$path.writing-123').writeAsStringSync('half');
      File('${dir.path}/other.json.writing-123').writeAsStringSync('theirs');
      File('$path.writing-notapid').writeAsStringSync('not ours');
      replaceFileWhole(path, 'whole');
      expect(File(path).readAsStringSync(), 'whole');
      expect(dir.listSync().map((e) => e.uri.pathSegments.last).toSet(), {
        'keys.json',
        'other.json.writing-123',
        'keys.json.writing-notapid',
      });
    });

    test('throws and writes nothing when it cannot write', () {
      final path = '${dir.path}/missing/keys.json';
      expect(
        () => replaceFileWhole(path, 'contents'),
        throwsA(isA<FileSystemException>()),
      );
      expect(dir.listSync(), isEmpty);
    });

    test('makes the file 0640 even where it was group- and world-writable', () {
      final path = '${dir.path}/keys.json';
      File(path).writeAsStringSync('old');
      Process.runSync('/bin/chmod', ['0666', path]);
      replaceFileWhole(path, 'new');
      expect(File(path).statSync().mode & 0x1ff, 0x1a0); // 0640
    });

    test('keeps the old file and removes its own when the mode cannot be '
        'set', () {
      final path = '${dir.path}/keys.json';
      File(path).writeAsStringSync('old');
      expect(
        () => replaceFileWhole(
          path,
          'new',
          makeOwnerWritableGroupReadable: (p) =>
              throw FileSystemException('chmod 0640 failed', p),
        ),
        throwsA(isA<FileSystemException>()),
      );
      expect(File(path).readAsStringSync(), 'old');
      expect(dir.listSync().map((e) => e.path), [path]);
    });
  });
}
