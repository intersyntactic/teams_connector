import 'dart:convert';

import 'package:checked_json/checked_json.dart';
import 'package:is_account_vocabulary/is_account_vocabulary.dart' show Account;
import 'package:is_teams_posting/is_teams_posting.dart';
import 'package:is_web_address_vocabulary/is_web_address_vocabulary.dart'
    show Origin;
import 'package:is_web_request_vocabulary/is_web_request_vocabulary.dart';
import 'package:test/test.dart';

import '../bin/teams_post_drawing.dart' as app;

const origin = 'https://smba.trafficmanager.net';
const prefix = '/amer/v3/conversations/a%3A1personal/';
final trajectoryHex = 'a1' * 32;
final endpointArgs = [
  '--post-endpoint',
  '{"origin":"$origin","pathPrefix":"$prefix"}',
  '--account',
  'cam-teams',
  '--trajectory',
  trajectoryHex,
];

/// The app run on [args] with [stdin]: its exit code, the requests it
/// printed (decoded), and what it said on stderr.
Future<(int, List<ProposedRequest>, String)> run(
  List<String> args, {
  Object stdin = 'hi',
}) async {
  final out = StringBuffer(), err = StringBuffer();
  final code = await app.run(
    args,
    input: Stream.value(
      stdin is String ? utf8.encode(stdin) : stdin as List<int>,
    ), // cast-ok: test input
    out: out,
    err: err,
  );
  final printed = '$out';
  return (
    code,
    printed.isEmpty
        ? <ProposedRequest>[]
        : [
            for (final r in JsonValue.decode(printed).asList())
              decodeProposedRequest(r),
          ],
    '$err',
  );
}

/// The card's TextBlock texts in [request]'s message, in order.
List<String> texts(ProposedRequest request) => [
  for (final block in JsonObject.decode(
    _text(request.body),
  ).objects('attachments').single.object('content').objects('body'))
    block.string('text'),
];

void main() {
  test('prints one request: a post to the recorded endpoint, as the account, '
      'with the turn and context in the footer', () async {
    final (code, requests, _) = await run([
      ...endpointArgs,
      '--turn',
      '3',
      '--context-tokens',
      '152000',
      '--context-window',
      '200000',
    ], stdin: 'Hello **Nick**');
    expect(code, 0);
    final r = requests.single;
    expect(r.origin, Origin.parse(origin));
    expect(r.method, Method.post);
    expect(r.path.value, '${prefix}activities');
    expect(r.account, Account.parse('cam-teams'));
    expect(texts(r), ['Hello **Nick**', 'turn 3 · context 152k of 200k (76%)']);
  });

  test('the last message closes the trajectory given, by its id in the '
      "Close action's data", () async {
    final text = List.filled(4000, 'a line of the reply').join('\n');
    final (_, requests, _) = await run(endpointArgs, stdin: text);
    List<JsonObject> actions(ProposedRequest r) {
      final card = JsonObject.decode(_text(r.body))
          .objects('attachments')
          .single
          .object('content');
      return card.has('actions') ? card.objects('actions') : [];
    }

    for (final r in requests.take(requests.length - 1)) {
      expect(actions(r), isEmpty);
    }
    final close = actions(requests.last).single;
    expect(close.string('verb'), 'close');
    expect(close.object('data').string('trajectory'), trajectoryHex);
  });

  group('the footer', () {
    Future<String> footer(List<String> flags) async {
      final (code, requests, _) = await run([...endpointArgs, ...flags]);
      expect(code, 0);
      return texts(requests.single).last;
    }

    test('counts the turn and step from 1, given them from 0', () async {
      expect(await footer(['--turn', '2', '--step', '6']), '3.7');
      expect(await footer(['--step', '0', '--turn', '0']), '1.1');
      expect(await footer(['--turn', '1', '--step', '2']), '2.3');
    });

    test('says the step alone when given no turn', () async {
      expect(await footer(['--step', '6']), 'step 7');
    });

    test(
      'reads --turn without --step as an older loop does: unchanged',
      () async {
        // An older loop's --turn carries its step, and its footer has always
        // shown that number as given.
        expect(await footer(['--turn', '3']), 'turn 3');
      },
    );

    test('puts the context after the turn and step', () async {
      expect(
        await footer([
          '--turn',
          '2',
          '--step',
          '6',
          '--context-tokens',
          '152000',
          '--context-window',
          '200000',
        ]),
        '3.7 · context 152k of 200k (76%)',
      );
    });
  });

  test('no turn or context given: no footer', () async {
    final (_, requests, _) = await run(endpointArgs);
    expect(texts(requests.single), ['hi']);
  });

  test('a long reply is several messages, each within the cap, the footer '
      'only on the last', () async {
    final text = List.filled(4000, 'a line of the reply').join('\n');
    final (code, requests, _) = await run([
      ...endpointArgs,
      '--turn',
      '1',
    ], stdin: text);
    expect(code, 0);
    expect(requests.length, greaterThan(1));
    for (final r in requests) {
      expect(
        utf8.encode(_text(r.body)).length,
        lessThanOrEqualTo(teamsMessageByteCap),
      );
      expect(r.path.value, '${prefix}activities');
    }
    expect(texts(requests.last).last, 'turn 1');
    for (final r in requests.take(requests.length - 1)) {
      expect(texts(r), hasLength(1));
    }
  });

  test('past the most messages, the reply stops there and says it was cut '
      'off', () async {
    final text = List.filled(40000, 'a line of a very long reply').join('\n');
    final (code, requests, _) = await run(endpointArgs, stdin: text);
    expect(code, 0);
    expect(requests, hasLength(teamsPostMaxMessages));
    expect(texts(requests.last), contains('(post cut off)'));
    expect(
      utf8.encode(_text(requests.last.body)).length,
      lessThanOrEqualTo(teamsMessageByteCap),
    );
  });

  test('a bad call is exit 64 and prints nothing', () async {
    for (final args in [
      <String>[],
      [...endpointArgs, '--colour', 'red'],
      [...endpointArgs, '--turn'],
      [...endpointArgs, '--account', 'twice'],
      ['--post-endpoint', endpointArgs[1]],
      ['--account', 'cam-teams'],
      ['--origin', origin, '--path-prefix', prefix, '--account', 'x'],
      [
        '--post-endpoint',
        '{"origin":"$origin","pathPrefix":"/no/slash"}',
        '--account',
        'x',
      ],
      [
        '--post-endpoint',
        '{"origin":"not a url","pathPrefix":"$prefix"}',
        '--account',
        'x',
      ],
      ['--post-endpoint', 'not json', '--account', 'x'],
      // A key named twice would otherwise keep whichever came last.
      [
        '--post-endpoint',
        '{"origin":"$origin","origin":"https://elsewhere.example",'
            '"pathPrefix":"$prefix"}',
        '--account',
        'cam-teams',
        '--trajectory',
        trajectoryHex,
      ],
      [...endpointArgs, '--turn', 'three'],
      [...endpointArgs, '--step', '-1'],
      [...endpointArgs, '--step'],
      [...endpointArgs, '--step', '1', '--step', '2'],
      // No trajectory, or one not a TrajectoryId in lower-case hex.
      endpointArgs.sublist(0, 4),
      [
        ...endpointArgs.sublist(0, 4),
        '--trajectory',
        trajectoryHex.toUpperCase(),
      ],
      [...endpointArgs.sublist(0, 4), '--trajectory', 'a1' * 31],
      [...endpointArgs.sublist(0, 4), '--trajectory', 'g' * 64],
    ]) {
      final (code, requests, err) = await run(args);
      expect(code, 64, reason: '$args');
      expect(requests, isEmpty, reason: '$args');
      expect(err, contains('usage'), reason: '$args');
      expect(err, startsWith('teams-post-drawing: '), reason: '$args');
    }
  });

  test('a reply endpoint nested past the decoder limit is refused for its '
      'depth, as a usage error', () async {
    // Every other argument is valid, so the depth is the only thing to
    // refuse; the reason is checked because any non-object would also be 64.
    final args = [...endpointArgs]..[1] = '${'[' * 600}${']' * 600}';
    final (code, requests, err) = await run(args);
    expect(code, 64);
    expect(requests, isEmpty);
    expect(err, contains('nested more than 512 deep'));
  });

  test('empty, non-UTF-8 or noncharacter stdin is exit 65 and prints '
      'nothing', () async {
    for (final stdin in <Object>[
      '',
      '  \n',
      [0xff, 0xfe],
      'a\uFDD0b',
    ]) {
      final (code, requests, _) = await run(endpointArgs, stdin: stdin);
      expect(code, 65, reason: '$stdin');
      expect(requests, isEmpty);
    }
  });
}

/// The text of [body], which every Teams request carries.
String _text(RequestBody? body) => switch (body) {
  TextRequestBody(:final text) => text,
  _ => fail('not a text body: $body'),
};
