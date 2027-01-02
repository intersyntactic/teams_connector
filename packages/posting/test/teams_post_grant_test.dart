/// The drawing in the real filling-in code: every post drawn is granted under
/// the real layout, says all of what the agent wrote, and fits Teams.
library;

import 'dart:convert';
import 'dart:math';

import 'package:checked_json/checked_json.dart' show JsonObject, JsonValue;
import 'package:is_account_vocabulary/is_account_vocabulary.dart' show Account;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart';
import 'package:is_node_vocabulary/is_node_vocabulary.dart'
    show EntryId, TrajectoryId;
import 'package:is_teams_posting/is_teams_posting.dart';
import 'package:is_teams_vocabulary/is_teams_vocabulary.dart';
import 'package:is_web_request_vocabulary/is_web_request_vocabulary.dart'
    show TextRequestBody;
import 'package:test/test.dart';

final trajectory = TrajectoryId.parse('a1' * 32)!;
final request = EntryId.parse('cd' * 32)!;
final australia = TeamsBotConnectorAddress.parse(
  'https://smba.trafficmanager.net/au/',
)!;
final layout = teamsOrdinaryPostLayout(australia);
final to = teamsPostEndpoint(
  Uri.parse(australia.value),
  '19:abc@thread.tacv2;messageid=1700000000000',
)!;
const footer = '3.7 · context 152k of 200k (76%)';

PostContent content(String text, {String? footer = footer}) => PostContent(
  text: PostText.parse(text)!,
  footer: footer == null ? null : PostText.parse(footer),
);

AnswerToDrawingRequest draw(
  PostContent content, {
  OrdinaryPostShape? under,
  PostEndpoint? at,
}) => drawTeamsPost(
  trajectory: trajectory,
  drawingRequest: request,
  shape: under ?? layout,
  to: at ?? to,
  content: content,
);

WhyNotDrawn refusal(AnswerToDrawingRequest answer) => switch (answer) {
  DrawnPost() => fail('drawn'),
  RefusedToDraw(:final why) => why,
};

/// The bodies of the requests that send [content], as the web driver gets
/// them.
List<String> sentBodies(PostContent content) {
  final drawn = switch (draw(content)) {
    final DrawnPost drawn => drawn,
    RefusedToDraw(:final why) => fail('refused: $why'),
  };
  final grant = OrdinaryPostGrant.of(
    shape: layout,
    to: to,
    asAccount: Account.parse('cam')!,
    trajectory: trajectory,
    // As the flight director reads it from the logbook.
    drawn: DrawnPost.fromJson(JsonValue.parse(drawn.toJson())),
  );
  return switch (grant?.sending) {
    PostSentAsWebRequests(:final requests) => [
      for (final request in requests)
        switch (request.proposed.body) {
          TextRequestBody(:final text) => text,
          final other => fail('not text: $other'),
        },
    ],
    final other => fail('not granted as web requests: $other'),
  };
}

/// [value], a JSON object.
Map<String, Object?> objectOf(Object? value) =>
    value! as Map<String, Object?>; // cast-ok: drawn by this package

/// The list at [key] of [object].
List<Object?> listAt(Map<String, Object?> object, String key) =>
    object[key]! as List<Object?>; // cast-ok: drawn by this package

Map<String, Object?> cardOf(String body) => objectOf(
  objectOf(listAt(objectOf(jsonDecode(body)), 'attachments').single)['content'],
);

/// Every text the cards show, in order, less the footer and the header a
/// split table's later pieces repeat.
List<String> shownTexts(List<String> bodies) {
  final texts = <String>[];
  String? lastHeader;
  List<String> cells(Object? row) => [
    for (final cell in listAt(objectOf(row), 'cells'))
      '${objectOf(listAt(objectOf(cell), 'items').single)['text']}',
  ];
  void show(Object? value) {
    final element = objectOf(value);
    if (element['type'] != 'Table') lastHeader = null;
    switch (element['type']) {
      case 'TextBlock' when element['isSubtle'] != true:
        texts.add('${element['text']}');
      case 'CodeBlock':
        texts.add('${element['codeSnippet']}');
      case 'Table':
        final [header, ...rows] = listAt(element, 'rows');
        final written = jsonEncode(header);
        if (written != lastHeader) texts.addAll(cells(header));
        lastHeader = written;
        rows.expand(cells).forEach(texts.add);
      case 'Container':
        listAt(element, 'items').forEach(show);
    }
  }

  for (final body in bodies) {
    listAt(cardOf(body), 'body').forEach(show);
  }
  return texts;
}

/// [text] less markdown's syntax, white space, and the word that names a
/// fence's language, none of which a card has to show.
String words(String text) => text
    .replaceAll(RegExp(r'^\s*(```|~~~)[A-Za-z0-9_+.-]*', multiLine: true), '')
    .replaceAll(RegExp(r'[\s#>|`~:\\-]'), '');

/// Posts that cover every block and what has once been drawn wrong.
final posts = {
  'prose': 'Hello **world**, a [link](https://example.com).\n\n- one\n- two',
  'headings': '# Big\n## Medium\n### Small ###\ntext',
  'code':
      '```python\nx = 1\n```\n\n```rust\nfn main(){}\n```\n\n```\nplain\n```',
  'table': '| a | b |\n|---|:-:|\n| x | y |\n| short |',
  'a table row longer than the header': 'a | b\n-|-\n2 | y | extra',
  'one-line quote': '> just one',
  'crlf': 'one\r\ntwo\r\n\r\nthree',
  'bare cr': 'one\rtwo',
  'multi-line quote': '> a\n> b\n>\n> c',
  'an empty quote': '>\n>',
  'indented fence': '  ```\n  x\n    y\n  ```',
  'escaped pipe': '| a | b |\n|---|---|\n| x \\| y | z |',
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
  'control characters': '\u0001' * 6000,
};

void expectWhole(String text) {
  final bodies = sentBodies(content(text));
  expect(words(shownTexts(bodies).join('\n')), words(text), reason: text);
  for (final body in bodies) {
    expect(utf8.encode(body).length, lessThanOrEqualTo(teamsMessageByteCap));
  }
  for (final (index, body) in bodies.indexed) {
    final isLast = index == bodies.length - 1;
    final card = cardOf(body);
    expect(card.containsKey('actions'), isLast);
    expect(
      listAt(card, 'body').any((e) => objectOf(e)['isSubtle'] == true),
      isLast,
    );
  }
}

void main() {
  group('every post drawn is granted, says all the agent wrote, fits Teams, '
      'and ends with the footer and the menu:', () {
    for (final MapEntry(key: name, value: text) in posts.entries) {
      test(name, () => expectWhole(text));
    }

    test('300 of random markdown', () {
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
        'tab\there',
        '😀 emoji',
        '`inline`',
        '| only |',
      ];
      for (var n = 0; n < 300; n++) {
        final text = [
          for (var i = random.nextInt(40) + 1; i > 0; i--)
            pieces[random.nextInt(pieces.length)],
        ].join(random.nextBool() ? '\n' : '\r\n');
        if (PostText.parse(text) != null) expectWhole(text);
      }
    });
  });

  test('a post with no footer has none', () {
    final bodies = sentBodies(content('hi', footer: null));
    expect(listAt(cardOf(bodies.single), 'body'), hasLength(1));
  });

  test('a drawing holds the card body and nothing else', () {
    final drawn = draw(content('hi')) as DrawnPost; // cast-ok: it fits
    expect(
      {for (final one in drawn.contents) ...one.places.keys},
      {teamsCardBodyPlace},
    );
  });

  test('an answer names the request and the trajectory', () {
    final answer = draw(content('hi'));
    expect(answer.trajectory, trajectory);
    expect(answer.drawingRequest, request);
  });

  test('a post is as big as a message allows before it takes another', () {
    final bodies = sentBodies(content('x' * 60000));
    expect(
      utf8.encode(bodies.first).length,
      greaterThan(teamsMessageByteCap - 1000),
    );
  });

  group('a refusal', () {
    test('of a post past ten messages says how many it would take', () {
      expect(refusal(draw(content('x' * 300000))), TooManyMessages.of(11));
    });

    test('of a footer that leaves no room for the text says so', () {
      expect(
        refusal(draw(content('hi', footer: 'f' * 30000))),
        isA<TooLong>().having(
          (why) => why.length,
          'length',
          greaterThan(30000),
        ),
      );
    });

    test("of a layout that isn't Teams' is unknown shape", () {
      final other = OrdinaryPostShape.of(
        platform: layout.platform,
        driver: layout.driver,
        delivery: layout.delivery,
        body: layout.body,
        maxRequestsPerPost: 9,
      )!;
      expect(refusal(draw(content('hi'), under: other)), const UnknownShape());
    });

    test("of a conversation the layout won't take is unknown shape", () {
      final elsewhere = PostEndpoint.of(teamsPlatform, {
        teamsServiceUrlPin: 'https://smba.trafficmanager.net/amer/',
        teamsConversationPin: 'a:1',
      })!;
      final slack = PostEndpoint.of(PlatformName.parse('slack')!, {
        teamsServiceUrlPin: australia.value,
        teamsConversationPin: 'a:1',
      })!;
      for (final at in [elsewhere, slack]) {
        expect(refusal(draw(content('hi'), at: at)), const UnknownShape());
      }
    });
  });

  test("an agency's layout with an address of its own is drawn for", () {
    final tenant = teamsOrdinaryPostLayout(
      TeamsBotConnectorAddress.parse('${australia.value}some-tenant/')!,
    );
    final read = PostShape.fromJson(JsonValue.parse(tenant.toJson()));
    expect(
      draw(
        content('hi'),
        under: read as OrdinaryPostShape, // cast-ok: one was written
        at: teamsPostEndpoint(
          Uri.parse('${australia.value}some-tenant/'),
          'a:1',
        ),
      ),
      isA<DrawnPost>(),
    );
  });

  test('an answer survives the logbook unchanged', () {
    for (final answer in [draw(content('hi')), draw(content('x' * 300000))]) {
      final JsonObject written = answer.toJson();
      expect(AnswerToDrawingRequest.fromJson(JsonValue.parse(written)), answer);
    }
  });
}
