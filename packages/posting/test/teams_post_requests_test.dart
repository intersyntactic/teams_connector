import 'dart:convert';

import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart';
import 'package:is_outcome_vocabulary/is_outcome_vocabulary.dart';
import 'package:is_node_vocabulary/is_node_vocabulary.dart' show TrajectoryId;
import 'package:is_teams_posting/is_teams_posting.dart';
import 'package:is_teams_vocabulary/is_teams_vocabulary.dart';
import 'package:is_web_request_vocabulary/is_web_request_vocabulary.dart';
import 'package:test/test.dart';

final trajectory = TrajectoryId.parse('a1' * 32)!;
final to = PostsUnderWebAddress(
  teamsPostEndpoint(
    Uri.parse('https://smba.trafficmanager.net/amer/'),
    '19:c1@thread.v2',
  )!,
);
const writer = TeamsPostRequests();

PostContent content(String text, {String? footer}) => PostContent(
  text: PostText.parse(text)!,
  footer: footer == null ? null : PostText.parse(footer),
);

void main() {
  group('draw', () {
    test('posts each part, in order, under the endpoint, with no sign-in, '
        'keeping no body: the grant keeps what readingRule reads', () {
      final text = [for (var i = 0; i < 4; i++) 'p$i ${'x' * 20000}']
          .join('\n\n');
      const footer = 'turn 3 · context 152k of 200k (76%)';
      final requests = writer.draw(
        to,
        trajectory,
        content(text, footer: footer),
      );
      final activities = drawTeamsPost(
        text,
        trajectory: trajectory,
        footer: footer,
        maxMessages: teamsPostMaxMessages,
      );
      expect(requests.length, greaterThan(1));
      expect(requests, hasLength(activities.length));
      for (var i = 0; i < requests.length; i++) {
        final r = requests[i];
        expect(r.method, Method.post);
        expect(r.signIn, isNull);
        expect(r.keep, BodyToKeep.none);
        expect('${r.origin}', 'https://smba.trafficmanager.net');
        expect(
          '${r.path}',
          '/amer/v3/conversations/19%3Ac1%40thread.v2/activities',
        );
        expect(to.admitsAddress(r.origin, r.path), isTrue);
        expect(r.body!.text, jsonEncode(activities[i]));
        expect(r.body!.contentType, ContentType.json);
      }
    });

    test('is built from its inputs alone: the same inputs, the same '
        'requests, every field', () {
      final text = [for (var i = 0; i < 30; i++) 'p$i ${'é' * 1500}']
          .join('\n\n');
      String described() => jsonEncode([
        for (final r in writer.draw(to, trajectory, content(text)))
          encodeProposedRequest(r),
      ]);
      expect(described(), described());
    });

    test('closes the trajectory it is given on the last card only', () {
      final text = [for (var i = 0; i < 3; i++) 'p$i ${'x' * 20000}']
          .join('\n\n');
      final bodies = [
        for (final r in writer.draw(to, trajectory, content(text)))
          r.body!.text,
      ];
      expect(bodies.length, greaterThan(1));
      expect(bodies.last, contains(trajectory.hex));
      for (final b in bodies.take(bodies.length - 1)) {
        expect(b, isNot(contains(trajectory.hex)));
      }
    });

    test('stops at teamsPostMaxMessages, the last saying it was cut off', () {
      final text = [for (var i = 0; i < 40; i++) 'p$i ${'x' * 20000}']
          .join('\n\n');
      final requests = writer.draw(to, trajectory, content(text));
      expect(requests, hasLength(teamsPostMaxMessages));
      expect(requests.last.body!.text, contains('(reply cut off)'));
    });
  });

  group('draw refuses a post asked to carry', () {
    for (final (what, bad) in [
      ('a noncharacter', 'a\uFDD0b'),
      ('a lone surrogate', 'a\uD800b'),
    ]) {
      test('$what in its text, naming the part and not the text', () {
        expect(
          () => writer.draw(to, trajectory, content(bad)),
          throwsA(
            isA<ArgumentError>().having(
              (e) => '${e.message}',
              'message',
              allOf(contains('post text'), isNot(contains(bad))),
            ),
          ),
        );
      });

      test('$what in its footer', () {
        expect(
          () => writer.draw(to, trajectory, content('fine', footer: bad)),
          throwsA(
            isA<ArgumentError>().having(
              (e) => '${e.message}',
              'message',
              contains('post footer'),
            ),
          ),
        );
      });
    }
  });

  group('readingRule', () {
    Outcome<List<CreatedId>> read(WebResponse response) =>
        writer.readingRule.outcomeOf([Ran(response)]);

    test('is Ran with the id the Bot Connector answered', () {
      final outcome = read(
        succeeded(201, const TextBody('{"id":"1794969959813"}')),
      );
      expect(outcome, isA<Ran<List<CreatedId>>>());
      expect(
        [for (final id in (outcome as Ran<List<CreatedId>>).output) id.value],
        ['1794969959813'],
      );
    });

    test('is NothingRan for any 4xx, a 429 included', () {
      for (final code in [400, 403, 404, 429, 499]) {
        expect(read(failed(code)), isA<NothingRan>(), reason: '$code');
      }
    });

    test('is StoppedPartway when it cannot be told', () {
      for (final response in <WebResponse>[
        failed(502),
        redirectNotFollowed(302),
        succeeded(200),
        succeeded(200, const TextBody('not json')),
        succeeded(200, const TextBody('{"id":""}')),
        succeeded(200, const TextBody('{}')),
      ]) {
        expect(read(response), isA<StoppedPartway<List<CreatedId>>>());
      }
    });
  });
}

/// A 2xx [code] answer carrying [body].
SuccessfulResponse succeeded(int code, [ResponseBody body = const NoBody()]) =>
    switch (ResponseStatus.parse(code)) {
      final SuccessfulStatus status => SuccessfulResponse(status, body: body),
      _ => throw ArgumentError.value(code, 'code', 'is not 2xx'),
    };

/// A 3xx [code] answer whose redirect the grant didn't follow.
RedirectNotFollowedResponse redirectNotFollowed(int code) =>
    switch (ResponseStatus.parse(code)) {
      final RedirectStatus status => RedirectNotFollowedResponse(
        status,
        const NoHop(WhyNoHop.noLocation),
      ),
      _ => throw ArgumentError.value(code, 'code', 'is not 3xx'),
    };

/// A 1xx, 4xx or 5xx [code] answer, refused for [refusedBecause].
UnsuccessfulResponse failed(int code, [String? refusedBecause]) =>
    switch (ResponseStatus.parse(code)) {
      final UnsuccessfulStatus status => UnsuccessfulResponse(
        status,
        refusedBecause: refusedBecause,
      ),
      _ => throw ArgumentError.value(code, 'code', 'is not 1xx, 4xx or 5xx'),
    };
