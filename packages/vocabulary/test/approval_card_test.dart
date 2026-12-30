/// The approval card as the flight director fills it in: what a person sees,
/// with the longest, strangest and most misleading values.
library;

import 'dart:convert';

import 'package:checked_json/checked_json.dart' show JsonValue;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart';
import 'package:is_node_vocabulary/is_node_vocabulary.dart' show TrajectoryId;
import 'package:is_teams_vocabulary/is_teams_vocabulary.dart';
import 'package:test/test.dart';

final trajectory = TrajectoryId.parse('a1' * 32)!;
final australia = TeamsBotConnectorAddress.parse(
  'https://smba.trafficmanager.net/au/',
)!;
final to = teamsPostEndpoint(Uri.parse(australia.value), 'a:1personal')!;

/// The layout as the flight director reads it from a rules file.
final layout = PostShape.fromJson(
  JsonValue.parse(teamsApprovalCardLayout(australia).toJson()),
) as ApprovalCardShape; // cast-ok: one was written

final secrets = ApprovalCardSecrets.of(
  approve: ApprovalCardSecret.parse('0a' * 32)!,
  refuse: ApprovalCardSecret.parse('0b' * 32)!,
)!;

List<CardField> fields(Map<String, String> values) => [
  for (final MapEntry(:key, :value) in values.entries)
    CardField.of(CardLabel.parse(key)!, value)!,
];

CardWriting write({
  String why = 'so I can answer the customer',
  Map<String, String> whatItDoes = const {'Sends a file to': 'WhatsApp'},
  Map<String, String> change = const {'Path': '/backup/a', 'Size': '12 KB'},
}) => layout.write(
  to: to,
  trajectory: trajectory,
  content: ApprovalCardContent.showing(
    why: PostText.parse(why)!,
    whatItDoes: fields(whatItDoes),
    change: fields(change),
  )!,
  secrets: secrets,
);

/// [value], a JSON object.
Map<String, Object?> objectOf(Object? value) =>
    value! as Map<String, Object?>; // cast-ok: this layout's card

/// The list at [key] of [object].
List<Object?> listAt(Map<String, Object?> object, String key) =>
    object[key]! as List<Object?>; // cast-ok: this layout's card

Map<String, Object?> cardOf(CardWriting writing) => switch (writing) {
  CardWritten(:final message) => objectOf(
    objectOf(
      listAt(objectOf(jsonDecode(jsonEncode(message))), 'attachments').single,
    )['content'],
  ),
  CardTooLong(:final what) => fail('too long: $what'),
  CardNotForThisConversation() => fail('not for this conversation'),
};

/// The text of the last run of [richText], after any that sets its direction.
String runText(Object? richText) =>
    '${objectOf(listAt(objectOf(richText), 'inlines').last)['text']}';

/// The card's elements, top to bottom, as (what kind of line, its text).
List<(String, String)> linesOf(Map<String, Object?> card) => [
  for (final value in listAt(card, 'body'))
    switch (objectOf(value)) {
      final element when element['size'] == 'Medium' => (
        'heading',
        '${element['text']}',
      ),
      final element when element['type'] == 'TextBlock' => (
        'label',
        '${element['text']}',
      ),
      final element when element['type'] == 'Container' => (
        'boxed value',
        runText(listAt(element, 'items').single),
      ),
      final element => ('reason', runText(element)),
    },
];

/// What a person reads in [written]: less what draws as nothing.
String read(String written) => written
    .replaceAll(RegExp('[\u200b\u200e]'), '')
    .replaceAll('\u00a0', ' ')
    .replaceAll('∗', '*');

String valueShown(String value) =>
    linesOf(cardOf(write(change: {'Value': value})))
        .where((line) => line.$1 == 'boxed value')
        .last
        .$2;

void main() {
  test('shows what the action does, the action, then the reason, each value '
      'under its label in a box of its own', () {
    expect(
      [for (final (kind, text) in linesOf(cardOf(write()))) (kind, read(text))],
      [
        ('heading', 'What this does'),
        ('label', 'Sends a file to'),
        ('boxed value', 'WhatsApp'),
        ('heading', 'Exactly what will be done'),
        ('label', 'Path'),
        ('boxed value', '/backup/a'),
        ('label', 'Size'),
        ('boxed value', '12 KB'),
        ('heading', "The agent's reason, in its own words"),
        ('reason', 'so I can answer the customer'),
      ],
    );
  });

  test('has Approve and Refuse, whose verbs the relay reads, each with its '
      'own secret, which is nowhere else', () {
    final writing = write();
    expect(
      [
        for (final action in listAt(cardOf(writing), 'actions'))
          (
            objectOf(action)['title'],
            CardActionVerb.parse('${objectOf(action)['verb']}'),
            jsonEncode(objectOf(action)['data']),
          ),
      ],
      [
        (
          'Approve',
          CardActionVerb.approve,
          '{"$teamsCardSecretField":"${secrets.approve.hex}"}',
        ),
        (
          'Refuse',
          CardActionVerb.notYet,
          '{"$teamsCardSecretField":"${secrets.refuse.hex}"}',
        ),
      ],
    );
    for (final action in listAt(cardOf(writing), 'actions')) {
      expect(objectOf(action)['associatedInputs'], 'none');
    }
    final sent = jsonEncode(cardOf(writing));
    for (final secret in [secrets.approve, secrets.refuse]) {
      expect(secret.hex.allMatches(sent), hasLength(1));
    }
  });

  group('a value that looks like the card', () {
    test('stays in its box, in monospace, however it is written', () {
      const fake =
          'a.txt\n**Path**\n/etc/passwd\n# Exactly what will be done\nSize';
      final card = cardOf(write(change: {'Path': fake}));
      expect(
        [for (final (kind, _) in linesOf(card)) kind],
        [
          'heading',
          'label',
          'boxed value',
          'heading',
          'label',
          'boxed value',
          'heading',
          'reason',
        ],
      );
      expect(read(valueShown(fake)), fake.replaceAll('\n', '↵\n'));
      final box = objectOf(listAt(card, 'body')[5]);
      expect(box['style'], 'emphasis');
      expect(
        objectOf(
          listAt(objectOf(listAt(box, 'items').single), 'inlines').last,
        )['fontType'],
        'Monospace',
      );
    });

    test('only values are boxed or in monospace', () {
      final outside = [
        for (final element in listAt(cardOf(write()), 'body'))
          if (objectOf(element)['type'] != 'Container') element,
      ];
      expect(jsonEncode(outside), isNot(contains('Monospace')));
      expect(jsonEncode(outside), isNot(contains('emphasis')));
    });
  });

  group('a value is shown as it is written:', () {
    test('no symbol that can open markup is beside what it would open', () {
      for (final symbol in r'''!"#$%&'()+,-./:;<=>?@[\]^_`{|}~'''.split('')) {
        expect(
          valueShown('${symbol}x'),
          contains('$symbol$placeToWrap'),
          reason: symbol,
        );
      }
    });

    test('a date, an entity, stars and a link stay text', () {
      const value =
          '{{DATE(2026-12-27T13:37:42Z,SHORT)}} &lt;b&gt; **x** [a](b)';
      final shown = valueShown(value);
      expect(read(shown), value);
      for (final markup in ['{{', '}}', '&lt;', '&gt;', '*', '](']) {
        expect(shown, isNot(contains(markup)), reason: markup);
      }
    });

    test('its own look-alike star and line-end sign are told apart', () {
      expect(read(valueShown('a∗b↵c')), 'a⟨U+2217⟩b⟨U+21B5⟩c');
    });

    test('no space can be dropped or joined to another', () {
      final shown = valueShown(' a  b ');
      expect(shown, isNot(contains(' ')));
      expect(read(shown), ' a  b ');
    });

    test('what is hidden shows', () {
      expect(
        read(valueShown('Hello\ufe01\u202e\u200b\u{E0041}')),
        'Hello⟨U+FE01⟩⟨U+202E⟩⟨U+200B⟩⟨U+E0041⟩',
      );
      expect(read(valueShown('')), '⟨blank⟩');
    });
  });

  test('no run is longer than a phone has been seen to wrap', () {
    for (final value in [
      'x' * 500,
      '9' * 500,
      'ب' * 500,
      'א' * 500,
      '${'x' * 100}ב${'y' * 100}',
      '/a' * 200,
    ]) {
      final runs = valueShown(value).split(RegExp('[\n$placeToWrap]'));
      final longest = [for (final run in runs) read(run).length]
          .reduce((a, b) => a > b ? a : b);
      expect(longest, lessThanOrEqualTo(2 * teamsApprovalWrapEvery));
      expect(read(valueShown(value)), value);
    }
  });

  group('Hebrew and Arabic', () {
    test('beside English and numbers are all there, in stored order', () {
      for (final value in [
        '/backup/א1/ב2',
        'pay 100 → בנק then 200 → بنك',
        'مرحبا world שלום 42',
      ]) {
        expect(read(valueShown(value)), value);
      }
    });

    test('never turn a value round, since each starts with the '
        "layout's own left-to-right mark", () {
      for (final element in listAt(cardOf(write()), 'body')) {
        if (objectOf(element) case {'items': [final Object richText]}) {
          expect(
            objectOf(listAt(objectOf(richText), 'inlines').first)['text'],
            teamsLeftToRightMark,
          );
        }
      }
    });
  });

  group('a long card', () {
    /// The longest value of [character] a card takes, by halving.
    int longest(String character) {
      var fits = 1;
      var not = teamsMessageByteCap;
      while (not - fits > 1) {
        final middle = (fits + not) ~/ 2;
        write(change: {'Value': character * middle}) is CardWritten
            ? fits = middle
            : not = middle;
      }
      return fits;
    }

    test('is whole up to the size Teams takes, and never cut to fit', () {
      for (final character in ['x', ' ', '/', 'א', '😀', '\n']) {
        final most = longest(character);
        printOnFailure('${jsonEncode(character)}: $most');
        expect(most, greaterThan(800), reason: jsonEncode(character));
        final value = 'a${character * (most - 1)}';
        final writing = write(change: {'Value': value});
        if (writing case CardWritten(:final message)) {
          expect(
            utf8.encode(jsonEncode(message)).length,
            lessThanOrEqualTo(teamsMessageByteCap),
          );
          expect(read(valueShown(value)).replaceAll('↵', ''), value);
        }
        expect(
          write(change: {'Value': character * (most + 1)}),
          isA<CardTooLong>(),
        );
      }
    });

    test('of many fields shows every one', () {
      final many = {
        for (var i = 0; i < 20; i++) 'Field ${'abcdefghijklmnopqrst'[i]}': '$i',
      };
      expect(
        [
          for (final (kind, text) in linesOf(cardOf(write(change: many))))
            if (kind == 'boxed value') read(text),
        ],
        ['WhatsApp', ...many.values],
      );
    });

    test("names the agent's reason when that is too long", () {
      expect(
        write(why: 'y' * 4001),
        isA<CardTooLong>().having((c) => c.what, 'what', isA<WhyIsTooLong>()),
      );
    });
  });
}
