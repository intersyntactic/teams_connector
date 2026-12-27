/// The drawing against the flight director's check: every post drawn is
/// granted under Teams' shape, every text a card holds is a run of the
/// post, and a body changed after drawing is refused.
library;

import 'dart:convert';
import 'dart:math';

import 'package:checked_json/checked_json.dart'
    show JsonList, JsonObject, JsonValue;
import 'package:is_account_vocabulary/is_account_vocabulary.dart' show Account;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart';
import 'package:is_node_vocabulary/is_node_vocabulary.dart'
    show EntryId, TrajectoryId;
import 'package:is_teams_posting/is_teams_posting.dart';
import 'package:is_teams_vocabulary/is_teams_vocabulary.dart';
import 'package:test/test.dart';

final trajectory = TrajectoryId.parse('a1' * 32)!;
final grantEntry = EntryId.parse('cd' * 32)!;
final shape = TeamsPostShape.linksLive.shape;
final to = teamsPostEndpoint(
  Uri.parse('https://smba.trafficmanager.net/au/'),
  '19:abc@thread.tacv2;messageid=1700000000000',
)!;
const footer = '3.7 · context 152k of 200k (76%)';

PostContent content(String text, {String? footer = footer}) => PostContent(
  text: PostText.parse(text)!,
  footer: footer == null ? null : PostText.parse(footer),
);

AnswerToPostGrant draw(PostContent c, {PostShape? under, PostEndpoint? at}) =>
    drawTeamsPost(
      trajectory: trajectory,
      post: grantEntry,
      shape: under ?? shape,
      to: at ?? to,
      content: c,
    );

bool granted(PostContent c, List<JsonObject> bodies) =>
    GrantToPost.of(
      shape: shape,
      to: to,
      asAccount: Account.parse('cam')!,
      trajectory: trajectory,
      content: c,
      drawn: DrawnPost.of(
        trajectory: trajectory,
        post: grantEntry,
        bodies: bodies,
      )!,
    ) !=
    null;

List<JsonObject> bodiesOf(AnswerToPostGrant answer) => switch (answer) {
  DrawnPost(:final bodies) => bodies,
  RefusedToDraw(:final why) => fail('refused: ${why.wire}'),
};

/// Each body as plain Dart data, for reading and changing in a test.
Map<String, Object?> plain(JsonObject body) =>
    jsonDecode(jsonEncode(body))
        as Map<String, Object?>; // cast-ok: an object decodes to a map

JsonObject fromPlain(Map<String, Object?> body) =>
    JsonValue.parse(body).asObject();

Map<String, Object?> cardOf(Map<String, Object?> activity) =>
    ((activity['attachments']! as List<Object?>).single! // cast-ok: drawn here
            as Map<String, Object?>)['content']! // cast-ok: drawn here
        as Map<String, Object?>; // cast-ok: drawn here

/// [value], a JSON object this package drew.
Map<String, Object?> objectOf(Object? value) =>
    value! as Map<String, Object?>; // cast-ok: drawn by this package

/// The list at [key] of [object], which this package drew.
List<Object?> listAt(Map<String, Object?> object, String key) =>
    object[key]! as List<Object?>; // cast-ok: drawn by this package

/// Each text slot the post's own text is in, in order: TextBlocks,
/// code and table cells, less fallbacks, which repeat them, and less the
/// footer.
List<String> textSlots(List<JsonObject> bodies) {
  final slots = <String>[];
  void walk(Object? value) {
    final element = objectOf(value);
    switch (element['type']) {
      case 'TextBlock' when element['isSubtle'] != true:
        slots.add('${element['text']}');
      case 'CodeBlock':
        slots.add('${element['codeSnippet']}');
      case 'Table':
        for (final row in listAt(element, 'rows')) {
          for (final cell in listAt(objectOf(row), 'cells')) {
            listAt(objectOf(cell), 'items').forEach(walk);
          }
        }
      case 'Container':
        listAt(element, 'items').forEach(walk);
    }
  }

  for (final body in bodies) {
    listAt(cardOf(plain(body)), 'body').forEach(walk);
  }
  return slots;
}

/// What [slots], found in order in [text], leave out of it; a fence's info
/// word left out where it opens a fence. A slot that repeats a run met
/// before, as a split table's header does, covers nothing more.
String leftOut(String text, List<String> slots) {
  final out = StringBuffer();
  var at = 0;
  for (final slot in slots) {
    final found = text.indexOf(slot, at);
    if (found < 0) {
      // A split table's header, repeated in each piece, is a run met before.
      if (text.contains(slot)) continue;
      fail('not a run of the post: ${jsonQuote(slot)}');
    }
    out.write(text.substring(at, found));
    at = found + slot.length;
  }
  out.write(text.substring(at));
  return out.toString().replaceAllMapped(
    RegExp(r'(```|~~~)[A-Za-z0-9_+.-]*'),
    (m) => m[1]!,
  );
}

String jsonQuote(String s) => jsonEncode(s);

/// Markdown syntax and whitespace only.
final syntaxOnly = RegExp(r'^[\s#>|`~:-]*$');

/// Posts that cover every block and the four cases that once drew text no
/// run of the post holds.
final posts = {
  'prose': 'Hello **world**, a [link](https://example.com).\n\n- one\n- two',
  'headings': '# Big\n## Medium\n### Small ###\ntext',
  'code':
      '```python\nx = 1\n```\n\n```rust\nfn main(){}\n```\n\n```\nplain\n```',
  'table': '| a | b |\n|---|:-:|\n| x | y |\n| short |',
  'one-line quote': '> just one',
  'crlf': 'one\r\ntwo\r\n\r\nthree',
  'bare cr': 'one\rtwo',
  'multi-line quote': '> a\n> b\n>\n> c',
  'indented fence': '  ```\n  x\n    y\n  ```',
  'escaped pipe': '| a | b |\n|---|---|\n| x \\| y | z |',
  'backslash before a pipe': '| a | b |\n|---|---|\n| C:\\\\| z |',
  'long, split': List.filled(400, 'word ' * 20).join('\n\n'),
  'long code, split':
      '```js\n${List.filled(3000, 'let x = 1;').join('\n')}\n```',
  'long table, split': [
    '| n | text |',
    '| - | - |',
    for (var i = 0; i < 400; i++) '| $i | ${'z' * 20} |',
  ].join('\n'),
  'long quote, split': List.filled(2000, '> quoted line here').join('\n'),
  'one long line': 'x' * 60000,
};

void main() {
  group('every post drawn', () {
    for (final MapEntry(key: name, value: text) in posts.entries) {
      test('is granted: $name', () {
        final c = content(text);
        final bodies = bodiesOf(draw(c));
        expect(granted(c, bodies), isTrue);
      });

      test(
        'holds only runs of the post, covering it but for syntax: $name',
        () {
          final bodies = bodiesOf(draw(content(text)));
          final rest = leftOut(withLineFeeds(text), textSlots(bodies));
          expect(rest, matches(syntaxOnly));
        },
      );
    }

    test('of random markdown is granted, every one', () {
      final random = Random(5);
      const pieces = [
        '# heading',
        '## sub',
        'prose with **bold**',
        '- item',
        '> quote',
        '>',
        '```py',
        '```',
        '  ```',
        '~~~',
        '| a | b |',
        '|---|---|',
        r'| x \| y | z |',
        '| 1 | 2 | 3 |',
        '',
        '   ',
        '\r',
        'tab\there',
        '😀 emoji',
        '#',
        '`inline`',
        '| only |',
      ];
      for (var n = 0; n < 300; n++) {
        final lines = [
          for (var i = random.nextInt(40) + 1; i > 0; i--)
            pieces[random.nextInt(pieces.length)],
        ];
        final text = lines.join(random.nextBool() ? '\n' : '\r\n');
        final post = PostText.parse(text);
        if (post == null) continue;
        final c = content(text);
        final answer = draw(c);
        if (answer is RefusedToDraw) continue;
        expect(granted(c, bodiesOf(answer)), isTrue, reason: jsonQuote(text));
        expect(
          leftOut(withLineFeeds(text), textSlots(bodiesOf(answer))),
          matches(syntaxOnly),
          reason: jsonQuote(text),
        );
      }
    });

    test('with no footer is granted, and has no footer', () {
      final c = content('hi', footer: null);
      final bodies = bodiesOf(draw(c));
      expect(granted(c, bodies), isTrue);
      expect(
        (cardOf(plain(bodies.single))['body']! as List<Object?>)
            .length, // cast-ok: drawn here
        1,
      );
    });
  });

  group('the answer', () {
    test('names the grant and the trajectory', () {
      final answer = draw(content('hi'));
      expect(answer.trajectory, trajectory);
      expect(answer.post, grantEntry);
    });

    test('is a refusal, too long, past ten messages', () {
      final answer = draw(content('x' * 300000));
      expect(answer, isA<RefusedToDraw>());
      expect((answer as RefusedToDraw).why, WhyNotDrawn.tooLong);
    });

    test('is a refusal, too long, when the footer alone overfills a '
        'message', () {
      final answer = draw(content('hi', footer: 'f' * 30000));
      expect((answer as RefusedToDraw).why, WhyNotDrawn.tooLong);
    });

    test('is a refusal, unknown shape, for a shape not Teams\'', () {
      final json = plain(TeamsPostShape.linksLive.json)
        ..['maxRequestsPerPost'] = 9;
      final other = PostShape.fromJson(fromPlain(json));
      final answer = draw(content('hi'), under: other);
      expect((answer as RefusedToDraw).why, WhyNotDrawn.unknownShape);
    });

    test('is a refusal, unknown shape, for an endpoint the shape won\'t '
        'take', () {
      final elsewhere = PostEndpoint.of(teamsPlatform, {
        teamsServiceUrlPin: 'https://evil.example/au/',
        teamsConversationPin: 'a:1',
      })!;
      final slack = PostEndpoint.of(PlatformName.parse('slack')!, {
        teamsServiceUrlPin: 'https://smba.trafficmanager.net/au/',
        teamsConversationPin: 'a:1',
      })!;
      for (final at in [elsewhere, slack]) {
        final answer = draw(content('hi'), at: at);
        expect((answer as RefusedToDraw).why, WhyNotDrawn.unknownShape);
      }
    });
  });

  group('a body changed after drawing is refused', () {
    final c = content('Hello world');
    Map<String, Object?> drawn() => plain(bodiesOf(draw(c)).single);
    List<Object?> bodyOf(Map<String, Object?> a) =>
        cardOf(a)['body']! as List<Object?>; // cast-ok: drawn here

    final tampered = <String, Map<String, Object?> Function()>{
      'text not in the post': () {
        final a = drawn();
        (bodyOf(a).first! as Map<String, Object?>)['text'] =
            'Hello secret'; // cast-ok: drawn here
        return a;
      },
      'a mention': () => drawn()
        ..['entities'] = [
          {'type': 'mention'},
        ],
      'a reply to another message': () => drawn()..['replyToId'] = '1',
      'another trajectory in Close': () {
        final a = drawn();
        final close =
            (cardOf(a)['actions']! as List<Object?>)
                    .single! // cast-ok: drawn here
                as Map<String, Object?>; // cast-ok: drawn here
        close['data'] = {'trajectory': 'ef' * 32};
        return a;
      },
      'a link button': () {
        final a = drawn();
        cardOf(a)['actions'] = [
          {
            'type': 'Action.OpenUrl',
            'title': 'x',
            'url': 'https://evil.example',
          },
        ];
        return a;
      },
      'an image': () {
        final a = drawn();
        bodyOf(a).add({'type': 'Image', 'url': 'https://evil.example/p.png'});
        return a;
      },
    };
    test('untouched, it is granted', () {
      expect(granted(c, [fromPlain(drawn())]), isTrue);
    });
    for (final MapEntry(key: name, value: make) in tampered.entries) {
      test(name, () => expect(granted(c, [fromPlain(make())]), isFalse));
    }
  });

  test('every body is a JSON list of one card', () {
    final bodies = bodiesOf(draw(content('hi')));
    expect(bodies.single.valueAtKeyFromData('attachments'), isA<JsonList>());
  });
}
