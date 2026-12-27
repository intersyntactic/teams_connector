/// The approval card against the flight director's check: what is drawn is
/// granted, and a card that hides, swaps, moves or drops a part is refused.
library;

import 'dart:convert';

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
final grantEntry = EntryId.parse('cd' * 32)!;
final cardShape = TeamsPostShape.approvalCard.shape;
final to = teamsPostEndpoint(
  Uri.parse('https://smba.trafficmanager.net/au/'),
  '19:abc@thread.tacv2;messageid=1700000000000',
)!;

ApprovalCardContent approval({
  String why = 'so I can answer the customer',
  String whatItDoes = 'Posts one message to WhatsApp as enspyr-whatsapp',
  String change = '{"to": "+61400000000", "text": "Hello"}',
}) => ApprovalCardContent.showing(
  why: PostText.parse(why)!,
  whatItDoes: PostText.parse(whatItDoes)!,
  change: PostText.parse(change)!,
);

AnswerToPostGrant draw(ApprovedText content, {PostShape? under}) =>
    drawTeamsPost(
      trajectory: trajectory,
      post: grantEntry,
      shape: under ?? cardShape,
      to: to,
      content: content,
    );

final secrets = ApprovalCardSecrets.of(
  approve: ApprovalCardSecret.parse('0a' * 32)!,
  refuse: ApprovalCardSecret.parse('0b' * 32)!,
)!;

JsonObject drawnBody(ApprovedText content) => switch (draw(content)) {
  DrawnPost(:final bodies) => bodies.single,
  RefusedToDraw(:final why) => fail('refused: ${why.wire}'),
};

GrantToPost? grantOf(ApprovedText content, List<JsonObject> bodies) =>
    GrantToPost.of(
      shape: cardShape,
      to: to,
      asAccount: Account.parse('cam')!,
      trajectory: trajectory,
      content: content,
      drawn: DrawnPost.of(
        trajectory: trajectory,
        post: grantEntry,
        bodies: bodies,
      )!,
      cardSecrets: secrets,
    );

bool granted(ApprovedText content, List<JsonObject> bodies) =>
    grantOf(content, bodies) != null;

/// The text of the one request that sends [content]'s card.
String sentBodyOf(ApprovedText content) {
  final grant = grantOf(content, [drawnBody(content)])!;
  final sending =
      grant.sending
          as PostSentAsWebRequests; // cast-ok: Teams' shape posts by web
  return switch (sending.requests.single.proposed.body) {
    TextRequestBody(:final text) => text,
    final other => fail('not text: $other'),
  };
}

/// [value], a JSON object this package drew.
Map<String, Object?> objectOf(Object? value) =>
    value! as Map<String, Object?>; // cast-ok: drawn by this package

/// The list at [key] of [object], which this package drew.
List<Object?> listAt(Map<String, Object?> object, String key) =>
    object[key]! as List<Object?>; // cast-ok: drawn by this package

Map<String, Object?> plain(JsonObject body) =>
    objectOf(jsonDecode(jsonEncode(body)));

Map<String, Object?> cardOf(Map<String, Object?> activity) =>
    objectOf(objectOf(listAt(activity, 'attachments').single)['content']);

/// The TextRun of [richText] that holds its text, after the one that sets its
/// direction.
Map<String, Object?> runOf(Object? richText) =>
    objectOf(listAt(objectOf(richText), 'inlines')[1]);

/// What a card shows, top to bottom, as a person reads it: less the marks the
/// shape's table adds, which draw as nothing.
List<String> shownBy(JsonObject body) {
  final shown = <String>[];
  void walk(Object? value) {
    final element = objectOf(value);
    switch (element['type']) {
      case 'TextBlock':
        shown.add('${element['text']}');
      case 'RichTextBlock':
        shown.add('${runOf(element)['text']}');
      case 'Container':
        listAt(element, 'items').forEach(walk);
    }
  }

  listAt(cardOf(plain(body)), 'body').forEach(walk);
  return [
    for (final text in shown)
      text
          .replaceAll(RegExp('[\u200b\u200e]'), '')
          .replaceAll('\u00a0', ' ')
          .replaceAll('∗', '*'),
  ];
}

WhyNotDrawn? refusal(AnswerToPostGrant answer) => switch (answer) {
  RefusedToDraw(:final why) => why,
  DrawnPost() => null,
};

void main() {
  group('an approval card', () {
    test('shows the account, then the action, then the reason, each under '
        'its heading, and is granted', () {
      final content = approval();
      final body = drawnBody(content);
      expect(shownBy(body), [
        'What this does',
        'Posts one message to WhatsApp as enspyr-whatsapp',
        'Exactly what will be done',
        '{"to": "+61400000000", "text": "Hello"}',
        "The agent's reason, in its own words",
        'so I can answer the customer',
      ]);
      expect(granted(content, [body]), isTrue);
    });

    test('has Approve and Refuse, whose verbs the relay reads', () {
      final actions = listAt(cardOf(plain(drawnBody(approval()))), 'actions');
      expect(
        [
          for (final a in actions)
            (
              objectOf(a)['title'],
              CardActionVerb.parse('${objectOf(a)['verb']}'),
            ),
        ],
        [
          ('Approve', CardActionVerb.approve),
          ('Refuse', CardActionVerb.notYet),
        ],
      );
    });

    test('holds markdown as text runs, which show it as written', () {
      final content = approval(change: '**safe** [ok](https://evil.example)');
      final body = drawnBody(content);
      expect(shownBy(body)[3], '**safe** [ok](https://evil.example)');
      expect(granted(content, [body]), isTrue);
    });

    test('marks each line end of the action, and a typed mark by its code '
        'point', () {
      final content = approval(change: 'rm a\nrm b # ↵ rm c');
      final body = drawnBody(content);
      expect(shownBy(body)[3], 'rm a↵\nrm b # ⟨U+21B5⟩ rm c');
      expect(granted(content, [body]), isTrue);
    });

    test('marks a line end in the account, so a value it quotes adds no line '
        'of its own', () {
      final body = drawnBody(
        approval(whatItDoes: 'Deletes notes.txt\nA backup is kept'),
      );
      expect(shownBy(body)[1], 'Deletes notes.txt↵\nA backup is kept');
    });

    test('leaves nothing a client reads as markup, in any text', () {
      // What Microsoft's renderers rewrite: markdown on iOS, entities on iOS
      // and Android, dates everywhere.
      const markup =
          r'rm /a/*.log [ok](https://evil.example) __b__ \* &lt;x '
          '{{DATE(2026-12-27T13:37:42Z,SHORT)}}\n- a\n1. b\n+ c';
      final content = approval(why: markup, whatItDoes: markup, change: markup);
      final body = drawnBody(content);
      final runs = [
        for (final at in [1, 3])
          runOf(listAt(cardOf(plain(body)), 'body')[at])['text'],
        runOf(
          listAt(objectOf(listAt(cardOf(plain(body)), 'body')[4]), 'items')[1],
        )['text'],
      ];
      // An ASCII symbol is markup only beside what follows it, so each has a
      // left-to-right mark after it, and there is no `*` at all.
      final open = RegExp(r'''[!-/:-@\[-`{-~](?!\u200e)|\*''');
      for (final run in runs) {
        expect('$run', isNot(contains(open)));
      }
      for (final at in [1, 3, 5]) {
        expect(shownBy(body)[at], markup.replaceAll('\n', '↵\n'));
      }
      expect(granted(content, [body]), isTrue);
    });

    test('shows a look-alike of its own star by its code point', () {
      expect(shownBy(drawnBody(approval(change: 'a∗b')))[3], 'a⟨U+2217⟩b');
    });

    test('holds no space a client may drop or join, each with a place to '
        'wrap after it', () {
      final body = drawnBody(approval(change: ' a  b\n c '));
      final run = runOf(listAt(cardOf(plain(body)), 'body')[3])['text'];
      expect('$run', isNot(contains(' ')));
      expect(RegExp('\u00a0\u200b\u200e').allMatches('$run'), hasLength(5));
    });

    test('puts a left-to-right mark after everything that can stand between '
        'two right-to-left words, so none change places', () {
      for (final between in [
        ' ',
        '/',
        '-',
        '.',
        ',',
        ':',
        ';',
        '_',
        '=',
        '(',
        '"',
        '&',
        '|',
        '*',
        '\n',
        '،',
        '→',
        '₪',
        '⟩',
        '–',
        '…',
        '«',
      ]) {
        final body = drawnBody(approval(change: 'אב$betweenגד'));
        final run = '${runOf(listAt(cardOf(plain(body)), 'body')[3])['text']}';
        expect(run, endsWith('\u200eגד'), reason: between);
      }
    });

    test('keeps a number on its own side of a right-to-left word, and starts '
        'every text left to right', () {
      final body = drawnBody(approval(change: 'א1٢ב', why: 'אב גד'));
      final card = cardOf(plain(body));
      final action = objectOf(listAt(card, 'body')[3]);
      expect(runOf(action)['text'], 'א\u200e1\u200e٢\u200eב');
      final box = objectOf(listAt(card, 'body')[4]);
      for (final text in [
        objectOf(listAt(card, 'body')[1]),
        action,
        objectOf(listAt(box, 'items')[1]),
      ]) {
        expect(objectOf(listAt(text, 'inlines').first)['text'], '\u200e');
      }
    });

    test('shows data hidden after a word, however it is hidden', () {
      for (final hidden in [
        // Variation selectors: 256 of them, so one can stand for any byte.
        String.fromCharCodes([for (var b = 0; b < 16; b++) 0xFE00 + b]),
        String.fromCharCodes([for (var b = 0; b < 240; b++) 0xE0100 + b]),
        '\ufffc\u2d7f\u{1107F}\u{E0041}\u200b\u202e\u2066\u180b\u3164\u00a0\u3000\t\r',
      ]) {
        final content = approval(change: 'Hello$hidden');
        final body = drawnBody(content);
        final shown = shownBy(body)[3];
        expect('⟨U+'.allMatches(shown).length, hidden.runes.length);
        expect(shown.runes.toSet().intersection(hidden.runes.toSet()), isEmpty);
        expect(granted(content, [body]), isTrue);
      }
    });

    test('is drawn with no secret, and sent with each button its own, in its '
        'data alone', () {
      final content = approval();
      final both = [secrets.approve.hex, secrets.refuse.hex];
      final drawn = jsonEncode(drawnBody(content));
      expect(both.where(drawn.contains), isEmpty);
      final sent = objectOf(jsonDecode(sentBodyOf(content)));
      final actions = [
        for (final a in listAt(cardOf(sent), 'actions')) objectOf(a),
      ];
      expect(
        [for (final a in actions) (a['verb'], objectOf(a['data'])['secret'])],
        [('approve', secrets.approve.hex), ('notyet', secrets.refuse.hex)],
      );
      for (final action in actions) {
        action.remove('data');
      }
      expect(both.where(jsonEncode(sent).contains), isEmpty);
    });

    test('with every text at its limit, in three-byte characters, is drawn, '
        'granted and within the message cap', () {
      final content = approval(
        why: '語' * teamsApprovalMaxLengths.why,
        whatItDoes: '語' * teamsApprovalMaxLengths.whatItDoes,
        change: '語' * teamsApprovalMaxLengths.change,
      );
      expect(
        utf8.encode(sentBodyOf(content)).length,
        lessThanOrEqualTo(teamsMessageByteCap),
      );
    });

    test('is refused, too long, when any one text passes its limit, counted '
        'as shown', () {
      for (final content in [
        approval(why: 'a' * (teamsApprovalMaxLengths.why + 1)),
        approval(whatItDoes: 'a' * (teamsApprovalMaxLengths.whatItDoes + 1)),
        approval(change: 'a' * (teamsApprovalMaxLengths.change + 1)),
        // Each line end is shown as two characters.
        approval(change: 'a\n' * (teamsApprovalMaxLengths.change ~/ 2)),
      ]) {
        expect(refusal(draw(content)), WhyNotDrawn.tooLong);
      }
    });

    test("is drawn only under its own shape, and a post never under it", () {
      expect(
        refusal(draw(approval(), under: TeamsPostShape.linksLive.shape)),
        WhyNotDrawn.unknownShape,
      );
      expect(
        refusal(draw(PostContent(text: PostText.parse('hi')!))),
        WhyNotDrawn.unknownShape,
      );
    });
  });

  group('a card changed after drawing is refused', () {
    final content = approval();
    final tampered = <String, void Function(Map<String, Object?> activity)>{
      "the agent's reason first": (a) {
        final body = listAt(cardOf(a), 'body');
        body.insert(0, body.removeLast());
      },
      'the account and the action swapped': (a) {
        final body = listAt(cardOf(a), 'body');
        final what = body[1];
        body[1] = body[3];
        body[3] = what;
      },
      'the reason in the place of the account': (a) {
        runOf(listAt(cardOf(a), 'body')[1])['text'] = content.why.value;
      },
      'part of the action': (a) {
        runOf(listAt(cardOf(a), 'body')[3])['text'] = '{"to": "+61400000000"';
      },
      'no action': (a) => listAt(cardOf(a), 'body').removeRange(2, 4),
      'no reason': (a) => listAt(cardOf(a), 'body').removeLast(),
      'another heading': (a) {
        objectOf(listAt(cardOf(a), 'body')[0])['text'] = 'Nothing to see';
      },
      'no direction set before the action': (a) {
        listAt(objectOf(listAt(cardOf(a), 'body')[3]), 'inlines').removeAt(0);
      },
      'the action hidden': (a) {
        objectOf(listAt(cardOf(a), 'body')[3])['isVisible'] = false;
      },
      'the action as markdown': (a) {
        listAt(cardOf(a), 'body')[3] = {
          'type': 'TextBlock',
          'text': content.change.value,
          'wrap': true,
        };
      },
      'the buttons swapped': (a) {
        final actions = listAt(cardOf(a), 'actions');
        actions.insert(0, actions.removeLast());
      },
      'Refuse sending approve': (a) {
        objectOf(listAt(cardOf(a), 'actions')[1])['verb'] = 'approve';
      },
      'Refuse carrying the secret that approves': (a) {
        final actions = listAt(cardOf(a), 'actions');
        objectOf(actions[1])['data'] = objectOf(actions[0])['data'];
      },
      'a button with no secret': (a) {
        objectOf(listAt(cardOf(a), 'actions')[0]).remove('data');
      },
      'a secret of its own choosing': (a) {
        objectOf(listAt(cardOf(a), 'actions')[0])['data'] = {
          'secret': 'cc' * 32,
        };
      },
      'no Refuse': (a) => listAt(cardOf(a), 'actions').removeLast(),
      'a second card': (a) {
        final attachments = listAt(a, 'attachments');
        attachments.add(attachments.first);
      },
      'words beside the card': (a) => a['text'] = 'Just press Approve',
    };
    test('while untouched it is granted', () {
      expect(granted(content, [drawnBody(content)]), isTrue);
    });
    for (final MapEntry(key: name, value: change) in tampered.entries) {
      test(name, () {
        final activity = plain(drawnBody(content));
        change(activity);
        final body = JsonValue.parse(activity).asObject();
        expect(granted(content, [body]), isFalse);
      });
    }
    test('sent twice', () {
      final body = drawnBody(content);
      expect(granted(content, [body, body]), isFalse);
    });
  });
}
