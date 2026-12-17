import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:checked_json/checked_json.dart';
import 'package:is_teams_conversation_connector/is_teams_conversation_connector.dart';
import 'package:is_teams_conversation_connector/src/fetch_teams_keys.dart';
import 'package:test/test.dart';

import 'support/fixtures.dart';

final jwksUri = Uri.parse('https://login.botframework.com/v1/.well-known/keys');

void main() {
  setUpAll(setUpKeys);

  group('a run', () {
    late Directory dir;
    late String path;
    late List<String> out;
    late List<String> err;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('teams-keys');
      path = '${dir.path}/keys.json';
      out = [];
      err = [];
    });
    tearDown(() => dir.deleteSync(recursive: true));

    Future<String> microsoft(Uri url, {String? keySet}) async =>
        url == botFrameworkOpenIdDocument
        ? jsonEncode({'jwks_uri': jwksUri.toString()})
        : keySet ?? jwksJson;

    Future<FetchTeamsKeysExit> run(
      List<String> args, {
      Future<String> Function(Uri url)? get,
    }) => runFetchTeamsKeys(
      args,
      get: get ?? microsoft,
      now: () => now,
      out: out.add,
      err: err.add,
    );

    test('writes the Teams keys and exits 0', () async {
      expect(await run([path]), FetchTeamsKeysExit.wroteTheFile);
      expect(FetchTeamsKeysExit.wroteTheFile.code, 0);
      final read = readBotFrameworkKeysFile(
        JsonObject.decode(File(path).readAsStringSync()),
      );
      expect(read.fetchedAt, now);
      expect(read.keys.byId('k1'), isNotNull);
      expect(out.single, 'wrote 1 Teams keys to $path');
    });

    for (final (name, args) in [
      ('none', () => <String>[]),
      ('a relative path', () => ['keys.json']),
      ('two paths', () => [path, path]),
    ]) {
      test('exits 64 for $name', () async {
        expect(await run(args()), FetchTeamsKeysExit.usage);
        expect(FetchTeamsKeysExit.usage.code, 64);
        expect(err.single, startsWith('usage:'));
      });
    }

    for (final (name, get) in [
      (
        'a fetch fails',
        (Uri url) async => throw const HttpException('GET: 500'),
      ),
      (
        'a Teams key is malformed',
        (Uri url) async => url == botFrameworkOpenIdDocument
            ? jsonEncode({'jwks_uri': jwksUri.toString()})
            : jsonEncode({
                'keys': [
                  {
                    'kty': 'RSA',
                    'kid': 'bad',
                    'n': '***',
                    'e': 'AQAB',
                    'endorsements': ['msteams'],
                  },
                ],
              }),
      ),
    ]) {
      test('exits 1 and leaves the old file when $name', () async {
        File(path).writeAsStringSync('the old file');
        expect(
          await run([path], get: get),
          FetchTeamsKeysExit.failedFileLeftAsItWas,
        );
        expect(FetchTeamsKeysExit.failedFileLeftAsItWas.code, 1);
        expect(File(path).readAsStringSync(), 'the old file');
        expect(err.single, contains('is left as it was'));
      });
    }

    test('exits 1 when it cannot write', () async {
      final missing = '${dir.path}/missing/keys.json';
      expect(await run([missing]), FetchTeamsKeysExit.failedFileLeftAsItWas);
      expect(dir.listSync(), isEmpty);
    });
  });

  group('getting a URL', () {
    late HttpServer server;
    late HttpClient client;

    setUp(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      client = HttpClient();
      unawaited(
        server.forEach((req) {
          switch (req.uri.path) {
            case '/moved':
              req.response
                ..statusCode = HttpStatus.found
                ..headers.set('location', '/keys');
            case '/keys':
              req.response.write('the keys');
            default:
              req.response.statusCode = HttpStatus.internalServerError;
          }
          req.response.close();
        }),
      );
    });
    tearDown(() async {
      client.close(force: true);
      await server.close(force: true);
    });

    Uri at(String path) => Uri.parse('http://127.0.0.1:${server.port}$path');

    test('reads a body answered 200', () async {
      expect(await getBodyRefusingRedirects(client, at('/keys')), 'the keys');
    });

    test('refuses a redirect rather than following it', () {
      expect(
        getBodyRefusingRedirects(client, at('/moved')),
        throwsA(isA<HttpException>()),
      );
    });

    test('refuses any other status', () {
      expect(
        getBodyRefusingRedirects(client, at('/broken')),
        throwsA(isA<HttpException>()),
      );
    });
  });
}
