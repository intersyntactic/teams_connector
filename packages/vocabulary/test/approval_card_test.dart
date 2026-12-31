/// The approval card, and that card once it is answered, as the flight
/// director fills them in: what a person sees, with the longest, strangest and
/// most misleading values.
library;

import 'dart:convert';

import 'package:checked_json/checked_json.dart' show JsonValue;
import 'package:is_account_vocabulary/is_account_vocabulary.dart' show Account;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart';
import 'package:is_node_vocabulary/is_node_vocabulary.dart' show TrajectoryId;
import 'package:is_outcome_vocabulary/is_outcome_vocabulary.dart';
import 'package:is_teams_vocabulary/is_teams_vocabulary.dart';
import 'package:is_web_request_vocabulary/is_web_request_vocabulary.dart';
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

ApprovalCardContent saying({
  String why = 'so I can answer the customer',
  Map<String, String> whatItDoes = const {'Sends a file to': 'WhatsApp'},
  Map<String, String> change = const {'Path': '/backup/a', 'Size': '12 KB'},
}) => ApprovalCardContent.showing(
  why: PostText.parse(why)!,
  whatItDoes: fields(whatItDoes),
  change: fields(change),
)!;

CardWriting writeContent(ApprovalCardContent content) => layout.write(
  to: to,
  trajectory: trajectory,
  content: content,
  secrets: secrets,
);

CardWriting write({
  String why = 'so I can answer the customer',
  Map<String, String> whatItDoes = const {'Sends a file to': 'WhatsApp'},
  Map<String, String> change = const {'Path': '/backup/a', 'Size': '12 KB'},
}) => writeContent(saying(why: why, whatItDoes: whatItDoes, change: change));

/// The answered card's layout, read as [layout] is.
final answeredLayout = PostShape.fromJson(
  JsonValue.parse(teamsAnsweredCardLayout(australia).toJson()),
) as AnsweredCardShape; // cast-ok: one was written

/// An id Teams gave a card posted on 30 December 2026.
final cardId = ServerAssignedMessageId.parse('1798617760880')!;

CardWriting answer(ApprovalCardContent content, CardResult result) =>
    answeredLayout.write(
      posted: PostedMessage.answering(to, cardId),
      trajectory: trajectory,
      content: content,
      result: result,
    );

CardPersonName named(String name) => CardPersonName.of(name)!;

final results = [
  CardApproved(named('Nick')),
  CardRefused(named('Nick')),
  const CardTimedOut(),
];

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
      final element when element['style'] == 'accent' => (
        'result',
        runText(listAt(element, 'items').single),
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

  group('once it is answered', () {
    test('it says how it ended first, then all the card said', () {
      for (final (result, words) in [
        (results[0], 'Approved by Nick'),
        (results[1], 'Refused by Nick'),
        (results[2], 'Timed out'),
      ]) {
        expect(
          [
            for (final (kind, text) in linesOf(
              cardOf(answer(saying(), result)),
            ))
              (kind, read(text)),
          ],
          [
            ('result', words),
            ('heading', 'What this does'),
            ('label', 'Sends a file to'),
            ('boxed value', 'WhatsApp'),
            ('heading', 'Exactly what was asked for'),
            ('label', 'Path'),
            ('boxed value', '/backup/a'),
            ('label', 'Size'),
            ('boxed value', '12 KB'),
            ('heading', "The agent's reason, in its own words"),
            ('reason', 'so I can answer the customer'),
          ],
        );
      }
    });

    test('it has no button and no secret', () {
      for (final result in results) {
        final card = cardOf(answer(saying(), result));
        expect(card.containsKey('actions'), isFalse);
        for (final word in ['Action.', 'secret', secrets.approve.hex]) {
          expect(jsonEncode(card), isNot(contains(word)));
        }
      }
    });

    test('nothing the agent wrote looks like how it ended', () {
      const fake = 'Approved by Nick';
      final card = cardOf(
        answer(
          saying(
            why: fake,
            whatItDoes: {'Result': fake},
            change: {'Result': '$fake\n**$fake**'},
          ),
          CardRefused(named('Nick')),
        ),
      );
      expect(
        [
          for (final (kind, text) in linesOf(card))
            if (kind == 'result') read(text),
        ],
        ['Refused by Nick'],
      );
      final [_, ...rest] = listAt(card, 'body');
      expect(jsonEncode(rest), isNot(contains('accent')));
      expect(jsonEncode(rest), isNot(contains('Large')));
    });

    test('a name in Hebrew or Arabic keeps its place', () {
      for (final name in ['דנה', 'نور Smith', 'O\'Brien-Núñez']) {
        expect(
          read(
            linesOf(cardOf(answer(saying(), CardApproved(named(name)))))
                .first
                .$2,
          ),
          'Approved by $name',
        );
      }
    });

    /// The longest name of [character] the result has room for.
    String longestName(String character) {
      var name = character;
      while (answer(saying(), CardApproved(named('$name$character')))
          is CardWritten) {
        name += character;
      }
      return name;
    }

    test('everything a card takes still fits, whoever answered', () {
      final names = [
        for (final character in ['x', 'x ', '-', 'ن', '语', '😀'])
          longestName(character),
      ];
      expect(names.map((name) => name.length), everyElement(greaterThan(60)));
      final contents = [
        for (final character in ['x', ' ', '/', 'א', '语', '😀', '\n', '"'])
          saying(change: {'Value': character * longest(character)}),
        for (final why in ['y' * 2000, '语' * 2500])
          () {
            var fields = <String, String>{'A': 'a'};
            while (true) {
              final more = {
                ...fields,
                'A${'b' * (fields.length % 20)}'
                        '${'c' * (fields.length ~/ 20 % 3)}':
                    'value' * 20,
              };
              if (more.length == fields.length ||
                  writeContent(saying(why: why, change: more))
                      is! CardWritten) {
                return saying(why: why, change: fields);
              }
              fields = more;
            }
          }(),
      ];
      for (final content in contents) {
        expect(writeContent(content), isA<CardWritten>());
        for (final result in [
          for (final name in names) ...[
            CardApproved(named(name)),
            CardRefused(named(name)),
          ],
          const CardTimedOut(),
        ]) {
          final answered = answer(content, result);
          expect(answered, isA<CardWritten>());
          expect(
            [
              for (final (kind, text) in linesOf(cardOf(answered)))
                if (kind != 'result' && kind != 'heading') (kind, text),
            ],
            [
              for (final (kind, text) in linesOf(cardOf(writeContent(content))))
                if (kind != 'heading') (kind, text),
            ],
          );
        }
      }
    });

    group('is a change to the very message the card was posted as:', () {
      ApprovalCardGrant card([ApprovalCardContent? content]) =>
          switch (ApprovalCardGrant.of(
            shape: layout,
            to: to,
            asAccount: Account.parse('cam')!,
            trajectory: trajectory,
            content: content ?? saying(),
            cardSecrets: secrets,
          )) {
            CardGranted(:final grant) => grant,
            CardNotGranted(:final why) => fail('$why'),
          };

      PostSentAsWebRequests sending() => switch (AnsweredCardGrant.of(
        shape: answeredLayout,
        card: card(),
        posted: PostedMessage.answering(to, cardId),
        result: results.first,
      )) {
        AnsweredCardGranted(:final grant) =>
          grant.sending as PostSentAsWebRequests, // cast-ok: Teams posts so
        AnsweredCardNotGranted(:final why) => fail('$why'),
      };

      test('a full card, the longest message id and the longest name a rules '
          'file takes fit together', () {
        final longestId = ServerAssignedMessageId.parse('1' * 256)!;
        for (final name in [
          'a' * 64,
          'a-' * 32,
          // As a card may show the one before, a space for each hyphen.
          '${'a ' * 31}ab',
          '语' * 64,
        ]) {
          expect(name, hasLength(64));
          for (final character in ['x', '语', '-']) {
            final full = saying(
              change: {'Value': character * longest(character)},
            );
            for (final result in [
              CardApproved(named(name)),
              CardRefused(named(name)),
              const CardTimedOut(),
            ]) {
              final granting = AnsweredCardGrant.of(
                shape: answeredLayout,
                card: card(full),
                posted: PostedMessage.answering(to, longestId),
                result: result,
              );
              expect(granting, isA<AnsweredCardGranted>(), reason: name);
            }
          }
        }
      });

      test('one PUT that names it', () {
        final request = sending().requests.single.proposed;
        expect(request.method, Method.put);
        expect(
          '${request.path}',
          '/au/v3/conversations/a%3A1personal/activities/1798617760880',
        );
      });

      test("Teams' answer to one, as it gave it, is read as done", () {
        Outcome<List<PostedMessage>> answered(int status, String body) =>
            sending().outcomeOf([
              Ran(
                SuccessfulResponse(
                  ResponseStatus.parse(status)!
                      as SuccessfulStatus, // cast-ok: a 2xx
                  body: TextBody(body),
                ),
              ),
            ]);
        for (final body in ['{"id":"1798617760880"}', '{}', '']) {
          expect(
            answered(200, body),
            isA<Ran<List<PostedMessage>>>().having(
              (ran) => ran.output.single.id,
              'id',
              cardId,
            ),
            reason: body,
          );
        }
        expect(
          answered(200, '{"id":"1"}'),
          isNot(isA<Ran<List<PostedMessage>>>()),
        );
      });
    });
  });
}
