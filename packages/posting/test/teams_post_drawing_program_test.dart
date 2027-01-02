/// teams-post-drawing: `answer-requests` against the logbook service itself,
/// and `layout` against the layouts it prints. is_post_drawing_loop tests the
/// loop.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:checked_json/checked_json.dart' show JsonValue;
import 'package:is_account_vocabulary/is_account_vocabulary.dart' show Account;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart';
import 'package:is_flight_director_entries/is_flight_director_entries.dart';
import 'package:is_logbook_client/is_logbook_client.dart';
import 'package:is_node_vocabulary/is_node_vocabulary.dart'
    show EntryId, TrajectoryId;
import 'package:is_teams_vocabulary/is_teams_vocabulary.dart';
import 'package:is_web_request_vocabulary/is_web_request_vocabulary.dart'
    show TextRequestBody;
import 'package:test/test.dart';

import '../bin/teams_post_drawing.dart' as program;

const _address = 'https://smba.trafficmanager.net/au/';
final _australia = TeamsBotConnectorAddress.parse(_address)!;

void main() {
  group('answer-requests', () {
    final me = Process.runSync('id', ['-un']).stdout.toString().trim();
    const request = 'drawing-request.teams';
    const answer = 'answer-to-drawing-request.teams';
    // One user is the flight director and the drawing program here.
    const extendsLines = 'extends: $request -\nextends: $answer $request\n';
    final senders = '$me $request $answer\n${extendsLines}reads: $me *\n';

    late Directory dir;
    // Unix socket paths are short, about 104 bytes on macOS.
    setUp(() => dir = Directory('/tmp').createTempSync('td'));
    tearDown(() => dir.deleteSync(recursive: true));

    /// Starts the logbook service with [senders], and gives what stops it.
    Future<Future<void> Function()> serve(String senders) async {
      final folder = Directory('${dir.path}/logbook')..createSync();
      File('${dir.path}/senders').writeAsStringSync(senders);
      final process = await Process.start(
        Platform.resolvedExecutable,
        ['run', 'is_logbook_service:service'],
        environment: {
          'LOGBOOK_DIR': folder.path,
          'LOGBOOK_SOCKET': '${dir.path}/w.sock',
          'LOGBOOK_READ_SOCKET': '${dir.path}/r.sock',
          'LOGBOOK_SENDERS': '${dir.path}/senders',
        },
      );
      Future<void> stop() async {
        process.kill();
        await process.exitCode;
      }

      addTearDown(stop);
      final said = StringBuffer();
      process.stderr.transform(utf8.decoder).listen(said.write);
      final listening = Completer<void>();
      process.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(
            (line) {
              if (line.startsWith('code ') && !listening.isCompleted) {
                listening.complete();
              }
            },
            onDone: () {
              if (!listening.isCompleted) {
                listening.completeError(StateError('no logbook: $said'));
              }
            },
          );
      await listening.future.timeout(const Duration(seconds: 60));
      return stop;
    }

    Future<int> answerRequests(StringSink err) => program.run(
      ['answer-requests'],
      environment: {
        'LOGBOOK_READ_SOCKET': '${dir.path}/r.sock',
        'LOGBOOK_WRITE_SOCKET': '${dir.path}/w.sock',
      },
      out: StringBuffer(),
      err: err,
    );

    final to = teamsPostEndpoint(
      Uri.parse(_address),
      '19:abc@thread.tacv2;messageid=1700000000000',
    )!;

    DrawingRequest asking(String text, {int proposal = 1}) => DrawingRequest.of(
      proposal: EntryId.parse('$proposal'.padLeft(64, '0'))!,
      trajectory: TrajectoryId.parse('a' * 64)!,
      shape: teamsOrdinaryPostLayout(_australia),
      to: to,
      content: PostContent(
        text: PostText.parse(text)!,
        footer: PostText.parse('3.7'),
      ),
    )!;

    Future<void> ask(DrawingRequest asked) async => expect(
      await LogbookWriter('${dir.path}/w.sock')
          .write(asked.kind, asked.toEntryBody()),
      isA<Written>(),
    );

    /// The first [count] answers in the logbook.
    Future<List<AnswerToDrawingRequest>> answers(int count) async => [
      await for (final item
          in LogbookReader('${dir.path}/r.sock')
              .subscribe(kinds: {DrawingRequest.answerKindFor(teamsPlatform)})
              .where((item) => item is Entry)
              .take(count)
              .timeout(const Duration(seconds: 20)))
        if (item case Entry(:final body))
          AnswerToDrawingRequest.fromJson(JsonValue.decode(utf8.decode(body))),
    ];

    test('answers a request as the flight director would grant, and gives 1 '
        'when the logbook goes away', () async {
      final stop = await serve(senders);
      final asked = asking('# Plan\nhello');
      await ask(asked);
      final err = StringBuffer();
      final code = answerRequests(err);
      final [drawn] = await answers(1);
      final grant = OrdinaryPostGrant.of(
        shape: asked.shape,
        to: asked.to,
        asAccount: Account.parse('cam')!,
        trajectory: asked.trajectory,
        drawn: drawn as DrawnPost, // cast-ok: a refusal fails the test
      );
      final sending =
          grant!.sending
              as PostSentAsWebRequests; // cast-ok: Teams' posts go by web
      final sent = switch (sending.requests.single.proposed.body) {
        TextRequestBody(:final text) => text,
        final other => fail('not text: $other'),
      };
      for (final part in ['"Plan"', '"hello"', '"3.7"', asked.trajectory.hex]) {
        expect(sent, contains(part));
      }
      await stop();
      expect(await code.timeout(const Duration(seconds: 20)), 1);
      expect(err.toString(), contains('drawn as 1'));
      expect(err.toString(), isNot(contains('hello')));
    });

    test('answers a post too long with how many messages it takes, and the '
        'next one all the same', () async {
      await serve(senders);
      await ask(asking('x' * 300000));
      await ask(asking('hello', proposal: 2));
      unawaited(answerRequests(StringBuffer()));
      final [tooLong, drawn] = await answers(2);
      expect(
        tooLong,
        isA<RefusedToDraw>().having(
          (refused) => refused.why,
          'why',
          TooManyMessages.of(11),
        ),
      );
      expect(drawn, isA<DrawnPost>());
    });

    test('as a process, ends with 1 when the logbook goes away, and says '
        'why', () async {
      final stop = await serve(senders);
      await ask(asking('hello'));
      final process = await Process.start(
        Platform.resolvedExecutable,
        ['run', 'bin/teams_post_drawing.dart', 'answer-requests'],
        environment: {
          'LOGBOOK_READ_SOCKET': '${dir.path}/r.sock',
          'LOGBOOK_WRITE_SOCKET': '${dir.path}/w.sock',
        },
      );
      addTearDown(process.kill);
      final said = process.stderr.transform(utf8.decoder).join();
      unawaited(process.stdout.drain<void>());
      expect(await answers(1), [isA<DrawnPost>()]);
      await stop();
      expect(await process.exitCode.timeout(const Duration(seconds: 20)), 1);
      // The line a deploy waits for, to know it started well.
      expect(await said, startsWith('teams-post-drawing: caught up: '));
    });

    test('as a process, prints a whole layout before it ends', () async {
      final result = await Process.run(Platform.resolvedExecutable, [
        'run',
        'bin/teams_post_drawing.dart',
        'layout',
        'teams_answered_card',
        _address,
      ]);
      expect(result.exitCode, 0);
      expect(
        PostShape.fromJson(JsonValue.decode('${result.stdout}')),
        teamsAnsweredCardLayout(_australia),
      );
    });

    test('gives 78 when the sender table lets it write no answer', () async {
      await serve('$me $request\n${extendsLines}reads: $me *\n');
      await ask(asking('hello'));
      final err = StringBuffer();
      expect(
        await answerRequests(err).timeout(const Duration(seconds: 20)),
        78,
      );
      expect(err.toString(), contains(answer));
    });

    test('gives 78 without the sockets set, and 1 with no logbook '
        'there', () async {
      final unset = await program.run(
        ['answer-requests'],
        environment: const {},
        out: StringBuffer(),
        err: StringBuffer(),
      );
      expect(unset, 78);
      expect(await answerRequests(StringBuffer()), 1);
    });
  });

  group('layout', () {
    Future<(int, String, String)> run(List<String> args) async {
      final (out, err) = (StringBuffer(), StringBuffer());
      final code = await program.run(
        args,
        environment: const {},
        out: out,
        err: err,
      );
      return (code, out.toString(), err.toString());
    }

    for (final layout in TeamsLayout.values) {
      test('prints ${layout.wire} for the address given', () async {
        final (code, out, err) = await run(['layout', layout.wire, _address]);
        expect((code, err), (0, ''));
        expect(
          PostShape.fromJson(JsonValue.decode(out)),
          layout.under(_australia),
        );
      });
    }

    test('anything else is a usage error, printing no layout', () async {
      for (final args in [
        <String>[],
        ['send'],
        ['answer-requests', 'now'],
        ['layout'],
        ['layout', 'teams_ordinary_post'],
        ['layout', 'teams-ordinary-post', _address],
        ['layout', 'teams_ordinary_post', 'https://evil.example/au/'],
        ['layout', 'teams_ordinary_post', _address, _address],
      ]) {
        final (code, out, err) = await run(args);
        expect((code, out), (64, ''), reason: '$args');
        expect(err, contains('usage'));
      }
    });
  });
}
