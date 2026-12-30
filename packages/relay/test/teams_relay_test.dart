import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:checked_json/checked_json.dart';
import 'package:is_content_id/is_content_id.dart' show ObjectId;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show ApprovalCardSecret;
import 'package:is_relay/is_relay.dart';
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart'
    show EntriesToWrite, RelayedEvent, encodeRelayedTranslations;
import 'package:is_teams_relay/is_teams_relay.dart';
import 'package:test/test.dart';

import 'support/fixtures.dart';

/// How the fake logbook answers a write.
enum _Answer { ok, failed }

/// A logbook writer on a Unix socket, speaking its wire protocol: the
/// request `<kind>\n<previous>\n<body>` to the end of the stream, then one
/// line back.
final class _FakeLogbook {
  _FakeLogbook._(this._server, this.socket, this._dir);

  static Future<_FakeLogbook> start() async {
    final dir = await Directory.systemTemp.createTemp('teams');
    final path = '${dir.path}/w.sock';
    final server = await ServerSocket.bind(
      InternetAddress(path, type: InternetAddressType.unix),
      0,
    );
    final logbook = _FakeLogbook._(server, LogbookSocket.parse(path)!, dir);
    server.listen(logbook._serve);
    return logbook;
  }

  final ServerSocket _server;
  final Directory _dir;
  final LogbookSocket socket;

  _Answer answer = _Answer.ok;

  /// Each entry the writer said `ok` to: its kind and body.
  final recorded = <(String, Uint8List)>[];

  Future<void> _serve(Socket s) async {
    final b = BytesBuilder();
    await s.forEach(b.add);
    final request = b.takeBytes();
    final first = request.indexOf(0x0a);
    final second = request.indexOf(0x0a, first + 1);
    switch (answer) {
      case _Answer.ok:
        recorded.add((
          utf8.decode(request.sublist(0, first)),
          Uint8List.sublistView(request, second + 1),
        ));
        // The writer names the request's hash; the client holds it to that.
        s.write('ok ${ObjectId.of(request).hex}\n');
      case _Answer.failed:
        s.write('failed disk\n');
    }
    await s.close();
  }

  Future<void> stop() async {
    await _server.close();
    await _dir.delete(recursive: true);
  }
}

void main() {
  setUpAll(setUpKeys);

  late _FakeLogbook logbook;
  late HttpServer server;
  late HttpClient client;
  late List<String> logged;
  late BotFrameworkKeysFromFile keys;
  late KeptInMemory raw;

  final dialog = TeamsDialog.of(
    title: 'Call settings',
    card: JsonObject.of({'type': 'AdaptiveCard', 'version': '1.5'}),
  );

  setUp(() async {
    logged = [];
    logbook = await _FakeLogbook.start();
    keys = keysFromFile();
    raw = KeptInMemory();
    final relay = RelayServer.projecting(
      check: TeamsDeliveryCheck(
        spec: TeamsSourceSpec(
          botAppIds: {appBot},
          tenants: TenantsTaken.only({tenant})!,
          callSettingsDialog: dialog,
        ),
        keys: keys,
      ),
      translator: const TeamsEventTranslator(),
      rawDeliveries: raw,
      logbook: logbook.socket,
      path: RelayPath.parse('/api/messages')!,
      budget: const Duration(seconds: 2),
      rate: WriteRateBound(perMinute: 600, burst: 60),
      maxBodyBytes: TeamsDeliveryCheck.maxBodyBytes,
      now: () => now,
      log: logged.add,
    );
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    unawaited(relay.serve(server));
    client = HttpClient();
  });

  tearDown(() async {
    client.close(force: true);
    await server.close(force: true);
    await logbook.stop();
  });

  Future<(int, String, ContentType?)> post(
    Object? activity, {
    String? token,
    String? body,
  }) async {
    final req = await client.post('127.0.0.1', server.port, '/api/messages');
    req.headers.set('authorization', 'Bearer ${token ?? signedToken()}');
    req.headers.contentType = ContentType.json;
    req.add(utf8.encode(body ?? jsonEncode(activity)));
    final res = await req.close();
    return (
      res.statusCode,
      await res.transform(utf8.decoder).join(),
      res.headers.contentType,
    );
  }

  /// Everything kept so far, as text: every entry recorded, and every
  /// delivery's bytes the raw store was handed.
  String recordedText() => [
    for (final (_, entry) in logbook.recorded) utf8.decode(entry),
    for (final event in raw.kept) utf8.decode(event.bytes),
  ].join('\n');

  test('records what a message translates to, keeps its projection, then '
      '200', () async {
    final bytes = Uint8List.fromList(projectedBytes(message()));
    final (status, body, _) = await post(message());
    expect(status, 200);
    expect(body, isEmpty);
    final event = RelayedEvent(source: teamsEventSource, bytes: bytes);
    final entries =
        (encodeRelayedTranslations(
              event,
              const TeamsEventTranslator().translate(event),
            ) as EntriesToWrite) // cast-ok: a message translates to one
            .entries;
    expect(
      [
        for (final (kind, entry) in logbook.recorded)
          (kind, utf8.decode(entry)),
      ],
      [for (final (kind, entry) in entries) (kind.name, utf8.decode(entry))],
    );
    expect(raw.kept.single.bytes, bytes);
  });

  group('the body cap', () {
    /// A message whose JSON body is exactly [bytes] long.
    String messageOfLength(int bytes) {
      final empty = utf8.encode(jsonEncode(message(text: ''))).length;
      return jsonEncode(message(text: 'a' * (bytes - empty)));
    }

    test('records a message exactly at the cap', () async {
      final (status, _, _) = await post(
        null,
        body: messageOfLength(TeamsDeliveryCheck.maxBodyBytes),
      );
      expect(status, 200);
      expect(logbook.recorded, hasLength(1));
    });

    test('refuses a byte over the cap with 413, recording nothing', () async {
      final (status, _, _) = await post(
        null,
        body: messageOfLength(TeamsDeliveryCheck.maxBodyBytes + 1),
      );
      expect(status, 413);
      expect(logbook.recorded, isEmpty);
    });
  });

  test('answers a card press with the acknowledgement once recorded', () async {
    final (status, body, type) = await post(cardAction());
    expect(status, 200);
    expect(type?.mimeType, 'application/json');
    expect(jsonDecode(body), {
      'statusCode': 200,
      'type': 'application/vnd.microsoft.activity.message',
      'value': 'Got it',
    });
    expect(logbook.recorded, hasLength(1));
  });

  test("records only the sha256 of a verdict's secret, in the logbook and "
      'the raw store alike', () async {
    expect((await post(cardAction())).$1, 200);
    final hash = ApprovalCardSecret.parse(cardSecret)!.sha256.hex;
    expect(hash.allMatches(recordedText()), hasLength(2));
    expect(recordedText(), isNot(contains(cardSecret)));
    expect(logged.join('\n'), isNot(contains(cardSecret)));
  });

  test('works the sha256 out itself, whatever hash a press brings', () async {
    final theirs = ApprovalCardSecret.parse('0c' * 32)!.sha256.hex;
    final press = cardAction();
    final value = press['value']! as Map<String, Object?>; // cast-ok: fixture
    final action = value['action']! as Map<String, Object?>; // cast-ok: fixture
    for (final at in [press, value, action]) {
      at['secretSha256'] = theirs;
    }
    action['data'] = {'secret': cardSecret, 'secretSha256': theirs};
    expect((await post(press)).$1, 200);
    expect(recordedText(), isNot(contains(theirs)));
    expect(
      recordedText(),
      contains(ApprovalCardSecret.parse(cardSecret)!.sha256.hex),
    );
    action['data'] = {'secretSha256': theirs};
    expect((await post(press)).$1, 400);
  });

  group("keeps nothing of a card Teams hands back, its buttons' secrets "
      'least of all, when the card comes', () {
    final card = {
      'contentType': 'application/vnd.microsoft.card.adaptive',
      'content': {
        'type': 'AdaptiveCard',
        'actions': [
          {
            'type': 'Action.Execute',
            'verb': 'approve',
            'data': {'secret': cardSecret},
          },
        ],
      },
    };
    final echoed = <String, Map<String, Object?>>{
      'as an attachment': {
        ...message(),
        'attachments': [card],
      },
      'as an attachment of an edit': {
        ...message(),
        'type': 'messageUpdate',
        'channelData': {
          'eventType': 'editMessage',
          'tenant': {'id': tenant},
        },
        'attachments': [card],
      },
      'as text in an attachment': {
        ...message(),
        'attachments': [
          {...card, 'content': jsonEncode(card['content'])},
        ],
      },
      'inside a quoted reply': {
        ...message(),
        'entities': [
          {
            'type': 'quotedReply',
            'quotedReply': {
              'messageId': '1730881000000',
              'senderId': '28:$appId',
              'content': card,
              'attachments': [card],
            },
          },
        ],
      },
      'in a field of its own': {...message(), 'summary': jsonEncode(card)},
      'as the message an action was opened on': {
        ...cardAction(),
        'name': 'composeExtension/fetchTask',
        'value': {
          'commandId': callSettingsCommandId,
          'messagePayload': {
            'id': '1730881000000',
            'attachments': [card],
          },
        },
      },
      'beside the action of a press': {
        ...cardAction(),
        'value': {
          'action': {
            'type': 'Action.Execute',
            'verb': 'approve',
            'data': {'secret': cardSecret, 'other': cardSecret},
          },
          'card': card,
        },
      },
    };
    for (final MapEntry(key: how, value: activity) in echoed.entries) {
      test(how, () async {
        expect((await post(activity)).$1, 200);
        expect(raw.kept, hasLength(1));
        expect(recordedText(), isNot(contains(cardSecret)));
        expect(logged.join('\n'), isNot(contains(cardSecret)));
      });
    }
  });

  test('refuses a message a button posted as the person who pressed it, '
      'keeping none of it', () async {
    final (status, _, _) = await post({
      ...message(text: 'Yes, go ahead'),
      'value': {'secret': cardSecret},
    });
    expect(status, 403);
    expect(logbook.recorded, isEmpty);
    expect(raw.kept, isEmpty);
    expect(logged.join('\n'), contains('message posted by a button'));
    expect(logged.join('\n'), isNot(contains(cardSecret)));
  });

  for (final (what, data) in <(String, Object?)>[
    ('no data', null),
    ('no secret', <String, Object?>{}),
    ('a secret too short', {'secret': '0a' * 31}),
    ('a secret in capitals', {'secret': '0A' * 32}),
    ('a secret that is no string', {'secret': 7}),
  ]) {
    test('refuses an Approve or a Refuse with $what, saying so in the log '
        'and recording nothing', () async {
      for (final verb in ['approve', 'notyet']) {
        final press = cardAction();
        final action =
            (press['value']! as Map<String, Object?>)['action']!
                as Map<String, Object?>; // cast-ok: this fixture's own
        action['verb'] = verb;
        data == null ? action.remove('data') : action['data'] = data;
        final (status, body, _) = await post(press);
        expect(status, 400);
        expect(body, isNot(contains('Got it')));
      }
      expect(logbook.recorded, isEmpty);
      expect(raw.kept, isEmpty);
      expect(logged, hasLength(2));
      expect(logged, everyElement(contains('card press without a secret')));
      expect(logged.join('\n'), isNot(contains('0a0a')));
    });
  }

  final openSettings = {
    ...cardAction(),
    'name': 'composeExtension/fetchTask',
    'value': {
      'commandId': callSettingsCommandId,
      'messagePayload': {'id': '1730881000000'},
    },
  };

  test('answers call settings opened with the dialog, recording nothing, '
      'since an opened dialog is nothing to admit', () async {
    final (status, body, _) = await post(openSettings);
    expect(status, 200);
    expect(jsonDecode(body), dialog.response.asUncheckedMap());
    expect(logbook.recorded, isEmpty);
  });

  for (final (what, body) in undecodableBodies) {
    test('records nothing of a body it cannot decode, and keeps only that '
        'one came, then 200: $what', () async {
      final (status, answer, _) = await post(null, body: body);
      expect(status, 200);
      expect(answer, isEmpty);
      expect(logbook.recorded, isEmpty);
      expect(
        utf8.decode(raw.kept.single.bytes),
        '{"projection":$teamsProjectionVersion,"unreadable":"decode"}',
      );
      expect(logged.join('\n'), isNot(contains('SECRET')));
    });
  }

  test('refuses a kind it has no case for with 403, recording nothing', () {
    return Future.forEach(
      <Map<String, Object?>>[
        {...message(), 'type': 'typing'}..remove('text'),
        {...message(), 'type': 'messageReaction'}..remove('text'),
        {...message(), 'type': 'event', 'name': 'tokens/response'},
        {...cardAction(), 'name': 'task/fetch'},
        {...cardAction()}..remove('name'),
      ],
      (activity) async {
        expect((await post(activity)).$1, 403, reason: '$activity');
      },
    ).then((_) => expect(logbook.recorded, isEmpty));
  });

  test("never records a card press's token, only its verb", () async {
    // Universal Actions single sign-on puts a person's token on the press.
    final press = cardAction();
    (press['value']! as Map<String, Object?>)['authentication'] = {
      'id': 'x',
      'token': 'a-person-s-access-token',
    };
    (press['value']! as Map<String, Object?>)['state'] = 'magic-code-123456';
    expect((await post(press)).$1, 200);
    expect(logbook.recorded, hasLength(1));
    expect(
      recordedText(),
      allOf(
        contains('"verb":"approve"'),
        isNot(contains('access-token')),
        isNot(contains('magic-code')),
      ),
    );
  });

  test("never records a file's address, link or contents", () async {
    final shared = {
      ...message(),
      'attachments': [
        {
          'contentType': 'application/vnd.microsoft.teams.file.download.info',
          'contentUrl':
              'https://x.sharepoint.com/sites/s/plan.docx?tempauth=secret1',
          'name': 'plan.docx',
          'content': {
            'downloadUrl': 'https://x.sharepoint.com/dl?tempauth=secret2',
            'uniqueId': 'u-1',
            'fileType': 'docx',
          },
        },
        // A sharing link carries its grant in the path, not the query.
        {
          'contentType': 'reference',
          'contentUrl': 'https://x.sharepoint.com/:w:/g/secret3-in-the-path',
          'name': 'shared.docx',
        },
      ],
    };
    expect((await post(shared)).$1, 200);
    expect(
      recordedText(),
      allOf(
        contains('"name":"plan.docx"'),
        contains('"name":"shared.docx"'),
        isNot(contains('sharepoint')),
        isNot(contains('secret')),
      ),
    );
  });

  test(
    'writes a resend as the same entry, which the logbook holds once',
    () async {
      await post(message());
      await post(message());
      expect(logbook.recorded, hasLength(2));
      final [(firstKind, first), (secondKind, second)] = logbook.recorded;
      expect(secondKind, firstKind);
      expect(utf8.decode(second), utf8.decode(first));
    },
  );

  test('with the logbook failing, answers a message 503', () async {
    logbook.answer = _Answer.failed;
    final (status, body, _) = await post(message());
    expect(status, 503);
    expect(body, isEmpty);
  });

  test('with the logbook failing, answers a card press 503 and no '
      'acknowledgement', () async {
    logbook.answer = _Answer.failed;
    final (status, body, _) = await post(cardAction());
    expect(status, 503);
    expect(body, isEmpty);
  });

  test('logs the reason, never the text', () async {
    await post(message(text: 'a sentence that must not be logged'));
    expect(logged, isNotEmpty);
    expect(logged.join('\n'), isNot(contains('must not be logged')));
  });

  group('the check alone', () {
    TeamsDeliveryCheck check() => TeamsDeliveryCheck(
      spec: TeamsSourceSpec(
        botAppIds: {appBot},
        tenants: TenantsTaken.only({tenant})!,
      ),
      keys: keys,
    );

    TeamsToken vouched() => switch (check().checkHeaders(
      DeliveryHeaders({'Authorization': 'Bearer ${signedToken()}'}),
      now,
    )) {
      HeadersVouch(:final vouched) => vouched,
      final other => fail('headers not vouched for: $other'),
    };

    // The gate's own refusals, each as the status is_relay answers with. A
    // body over the cap is is_relay's to refuse: it reads the body.
    test('refuses an object that is not an activity as a bad request', () {
      expect(
        check().checkBody(vouched(), utf8.encode('{}')),
        isA<Refuse>().having(
          (r) => r.status,
          'status',
          RefusalStatus.badRequest,
        ),
      );
    });
  });

  test(
    'refuses a bad token with 401, recording nothing, and logs why',
    () async {
      expect((await post(message(), token: 'not.a.token')).$1, 401);
      expect(logbook.recorded, isEmpty);
      expect(
        logged.single,
        allOf(contains('401'), contains(TeamsRefusal.tokenUnreadable.reason)),
      );
    },
  );

  test(
    'refuses a sign-in invoke, so no token or code is ever recorded',
    () async {
      for (final name in [
        'signin/tokenExchange',
        'signin/verifyState',
        'SignIn/tokenExchange',
      ]) {
        final invoke = {
          ...cardAction(),
          'name': name,
          'value': {'id': 'x', 'token': 'eyJ.a.user.token'},
        };
        expect((await post(invoke)).$1, 403, reason: name);
      }
      expect(logbook.recorded, isEmpty);
      expect(logged.join('\n'), isNot(contains('eyJ')));
      expect(logged.join('\n'), isNot(contains('signin')));
    },
  );

  test('answers a key not in the set with 503, so Teams sends it again, '
      'recording nothing and logging no key the sender named', () async {
    final token = signedToken(
      header: const {'alg': 'RS256', 'kid': 'kid-chosen-by-sender'},
    );
    expect((await post(message(), token: token)).$1, 503);
    expect(logbook.recorded, isEmpty);
    expect(
      logged.join('\n'),
      allOf(
        contains(TeamsRefusal.tokenKeyUnknown.reason),
        isNot(contains('kid-chosen-by-sender')),
      ),
    );
  });

  test('refuses an activity from a tenant not allowed with 403', () async {
    final elsewhere = {
      ...message(),
      'conversation': {'id': 'a:1personal', 'tenantId': 'other'},
      'channelData': {
        'tenant': {'id': 'other'},
      },
    };
    expect((await post(elsewhere)).$1, 403);
    expect(logbook.recorded, isEmpty);
  });

  for (final (name, noUsableKeys, problem) in [
    (
      'there is no keys file',
      () => BotFrameworkKeysFromFile(
        BotFrameworkKeysFilePath.parse('/keys.json')!,
        versionOfFile: () => null,
        readFile: () => throw const FileSystemException('no file'),
      ),
      KeysFileProblem.missing,
    ),
    (
      'its keys are more than a day old',
      () => keysFromFile(
        fetchedAt: now.subtract(const Duration(hours: 24, seconds: 1)),
      ),
      KeysFileProblem.tooOld,
    ),
  ]) {
    test('says "try again", and why, while $name', () async {
      final relay = RelayServer.projecting(
        check: TeamsDeliveryCheck(
          spec: TeamsSourceSpec(
            botAppIds: {appBot},
            tenants: TenantsTaken.only({tenant})!,
          ),
          keys: noUsableKeys(),
        ),
        translator: const TeamsEventTranslator(),
        rawDeliveries: KeptInMemory(),
        logbook: logbook.socket,
        path: RelayPath.parse('/api/messages')!,
        budget: const Duration(seconds: 2),
        rate: WriteRateBound(perMinute: 600, burst: 60),
        now: () => now,
        log: logged.add,
      );
      final other = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => other.close(force: true));
      unawaited(relay.serve(other));
      final req = await client.post('127.0.0.1', other.port, '/api/messages');
      req.headers.set('authorization', 'Bearer ${signedToken()}');
      req.add(utf8.encode(jsonEncode(message())));
      final res = await req.close();
      await res.drain<void>();
      expect(res.statusCode, 503);
      expect(logbook.recorded, isEmpty);
      expect(logged.single, contains(problem.reason));
    });
  }
}
