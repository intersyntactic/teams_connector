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
}) => ApprovalCardContent(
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

JsonObject drawnBody(ApprovedText content) => switch (draw(content)) {
  DrawnPost(:final bodies) => bodies.single,
  RefusedToDraw(:final why) => fail('refused: ${why.wire}'),
};

bool granted(ApprovedText content, List<JsonObject> bodies) =>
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
    ) !=
    null;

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

/// The one TextRun of [richText].
Map<String, Object?> runOf(Object? richText) =>
    objectOf(listAt(objectOf(richText), 'inlines').single);

/// What a card shows, top to bottom.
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
  return shown;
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

    test('shows hidden and reordering characters by code point, and marks '
        'each line end of the action', () {
      final content = approval(
        why: 'a\u200bb',
        whatItDoes: 'x\u202ey',
        change: 'rm a\r\nrm b\u2066c',
      );
      final body = drawnBody(content);
      expect(shownBy(body)[5], 'a⟨U+200B⟩b');
      expect(shownBy(body)[1], 'x⟨U+202E⟩y');
      expect(shownBy(body)[3], 'rm a↵\nrm b⟨U+2066⟩c');
      expect(granted(content, [body]), isTrue);
    });

    test('with every text at its limit, in three-byte characters, is drawn, '
        'granted and within the message cap', () {
      final content = approval(
        why: '語' * teamsApprovalMaxLengths.why,
        whatItDoes: '語' * teamsApprovalMaxLengths.whatItDoes,
        change: '語' * teamsApprovalMaxLengths.change,
      );
      final body = drawnBody(content);
      expect(
        utf8.encode(jsonEncode(body)).length,
        lessThanOrEqualTo(teamsMessageByteCap),
      );
      expect(granted(content, [body]), isTrue);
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
    test('a hidden character left hidden', () {
      final hiding = approval(change: 'a\u202eb');
      final activity = plain(drawnBody(hiding));
      runOf(listAt(cardOf(activity), 'body')[3])['text'] = 'a\u202eb';
      expect(granted(hiding, [JsonValue.parse(activity).asObject()]), isFalse);
    });
    test('sent twice', () {
      final body = drawnBody(content);
      expect(granted(content, [body, body]), isFalse);
    });
  });
}
