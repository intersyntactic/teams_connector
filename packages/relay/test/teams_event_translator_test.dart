import 'dart:convert';
import 'dart:typed_data';

import 'package:checked_json/checked_json.dart';
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show ApprovedVerdict, HeldOffVerdict;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show
        AddressInExternalSystem,
        ApprovalCardSecret,
        ConversationKind,
        DrawnPost,
        ApprovalCardContent,
        ApprovalCardSecrets,
        CardField,
        CardLabel,
        CardWritten,
        MessageContents,
        OrdinaryPostGrant,
        PostSentAsWebRequests,
        KnownAuthor,
        PostContent,
        PostText,
        UnknownAuthor;
import 'package:is_content_id/is_content_id.dart' show ObjectId;
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart';
import 'package:is_node_vocabulary/is_node_vocabulary.dart';
import 'package:is_account_vocabulary/is_account_vocabulary.dart' show Account;
import 'package:is_outcome_vocabulary/is_outcome_vocabulary.dart' show Ran;
import 'package:is_teams_posting/is_teams_posting.dart' show drawTeamsPost;
import 'package:is_web_request_vocabulary/is_web_request_vocabulary.dart'
    show ResponseStatus, SuccessfulResponse, SuccessfulStatus, TextBody;
import 'package:is_teams_relay/is_teams_relay.dart';
import 'package:is_teams_vocabulary/is_teams_vocabulary.dart';
import 'package:test/test.dart';

import 'support/fixtures.dart';

/// [activity] as the relay hands it to its translator: projected.
RelayedEvent recorded(Map<String, Object?> activity) =>
    recordedBytes(projectedBytes(activity));

/// [bytes] as the relay hands them to its translator.
RelayedEvent recordedBytes(List<int> bytes) =>
    RelayedEvent(source: teamsEventSource, bytes: Uint8List.fromList(bytes));

/// What [bytes] translate to, from the translator's start.
Translation translatedBytes(List<int> bytes) {
  return const TeamsEventTranslator()
      .translate(recordedBytes(bytes))
      .items
      .single;
}

/// Each of [activities], translated: the event when there is one, and
/// [NothingToAdmit] otherwise.
List<Object> translateEach(Iterable<Map<String, Object?>> activities) => [
  for (final a in activities)
    switch (translatedBytes(projectedBytes(a))) {
      Translated(:final event) => event,
      final NothingToAdmit nothing => nothing,
      Unreadable() => fail('unreadable: $a'),
    },
];

final ada = ActorId.parse(
  'teams:$tenant/ada00000-0000-4000-8000-000000000001',
)!;
final bea = ActorId.parse(
  'teams:$tenant/bea00000-0000-4000-8000-000000000002',
)!;
final bot = ActorId.parse('teams:$tenant/bot:$appId')!;

Map<String, Object?> fromBea(String id) => {
  ...message(id: id, text: '<at>Bot</at> hi'),
  'from': {
    'id': '29:1bea',
    'aadObjectId': 'bea00000-0000-4000-8000-000000000002',
    'name': 'Bea',
  },
};

/// [activity], replying to Bea's message [id] as a Reply in a chat does.
Map<String, Object?> quotingBea(Map<String, Object?> activity, String id) => {
  ...activity,
  'text': '<quoted messageId="$id"/>\n${activity['text']}',
  'entities': [
    {
      'type': 'quotedReply',
      'quotedReply': {
        'messageId': id,
        'senderId': '29:1bea',
        'senderName': 'Bea',
        'preview': 'hi',
      },
    },
  ],
};

/// The message action [command], opened on message `1730881000000` and
/// submitted with [data], as the docs give a submitAction (not yet
/// measured).
Map<String, Object?> messageActionSubmitted(
  String command,
  Map<String, Object?> data,
) => {
  ...cardAction(),
  'name': 'composeExtension/submitAction',
  'value': {
    'commandId': command,
    'commandContext': 'message',
    'messagePayload': {'id': '1730881000000', 'body': <String, Object?>{}},
    'data': data,
  },
}..remove('replyToId');

/// Ada pressing the button whose verb is [verb] on card `1730881000000`.
Map<String, Object?> pressed(String verb) {
  final press = cardAction();
  ((press['value']! as Map)['action']! as Map)['verb'] = verb;
  return press;
}

/// The trajectory the replies in these tests were posted in.
final trajectoryHex = 'c1' * 32;

/// Ada pressing "Close trajectory" on reply `1730881000000`, its data naming
/// [trajectory] as the Teams drawing of a reply writes it, or naming none.
Map<String, Object?> closePressed({String? trajectory}) {
  final press = pressed('close');
  ((press['value']! as Map)['action']! as Map)['data'] = {
    'trajectory': ?trajectory,
  };
  return press;
}

/// CAM added to [conversation] by Ada, with anyone in [alsoAdded], as
/// Teams sent it on 15 Nov.
Map<String, Object?> added({
  String id = 'f:24c8730b',
  List<String> alsoAdded = const [],
}) => {
  ...message(id: id),
  'type': 'conversationUpdate',
  'membersAdded': [
    {'id': '28:$appId'},
    for (final a in alsoAdded) {'id': a},
  ],
}..remove('text');

void main() {
  setUpAll(setUpKeys);

  group('something said', () {
    test(
      'is MessageSaid, with its UserSaid, in its conversation, under its id',
      () {
        final [r] = translateEach([message()]);
        final said = r as MessageSaid;
        expect(
          said.addressInExternalSystem,
          AddressInExternalSystem.parse('teams:a:1personal'),
        );
        expect(said.key, EventKey.parse('message:1730881234567'));
        expect(said.from, ada);
        expect(said.message.value, 'a:1personal|1730881234567');
        expect(said.node.text.text, 'Looks right to me');
      },
    );

    test(
      'says the kind of conversation: a channel is never claimed public',
      () {
        ConversationKind kindIn(String? conversationType) {
          final activity = message();
          activity['conversation'] = {
            'id': 'a:1personal',
            'conversationType': ?conversationType,
            'tenantId': tenant,
          };
          final [r] = translateEach([activity]);
          return (r as MessageSaid).conversationKind;
        }

        expect(kindIn('personal'), ConversationKind.oneToOne);
        expect(kindIn('groupChat'), ConversationKind.groupChat);
        // Teams' activity doesn't say whether a channel is standard or
        // private, so the translator claims neither.
        expect(kindIn('channel'), ConversationKind.notKnown);
        expect(kindIn('somethingNew'), ConversationKind.notKnown);
        expect(kindIn(null), ConversationKind.notKnown);
      },
    );

    group(
      'says whether a message is for the agent from the message itself:',
      () {
        Map<String, Object?> mentioning(String id) => {
          'type': 'mention',
          'mentioned': {'id': id, 'name': 'Someone'},
          'text': '<at>Someone</at>',
        };
        Map<String, Object?> quotingPostBy(String senderId) => {
          'type': 'quotedReply',
          'quotedReply': {
            'messageId': '1794611050347',
            'senderId': senderId,
            'senderName': 'Someone',
            'preview': 'hi',
          },
        };
        WhetherForTheAgent forTheAgent(
          String? conversationType, [
          List<Map<String, Object?>> entities = const [],
        ]) {
          final activity = message(text: '<at>Someone</at> hello');
          activity['conversation'] = {
            'id': 'a:1chat',
            'conversationType': ?conversationType,
            'tenantId': tenant,
          };
          activity['entities'] = entities;
          final [r] = translateEach([activity]);
          return (r as MessageSaid).forTheAgent;
        }

        const bot = '28:$appId';
        const anotherBot = '28:00000000-0000-0000-0000-0000000000aa';

        test('everything in a one-to-one chat', () {
          expect(
            forTheAgent('personal'),
            WhetherForTheAgent.everyMessageHereIsForTheAgent,
          );
        });

        for (final type in ['groupChat', 'channel']) {
          test('in a $type, by a mention of the bot it was delivered to', () {
            expect(
              forTheAgent(type, [mentioning(bot)]),
              WhetherForTheAgent.mentionsTheAgent,
            );
            expect(
              forTheAgent(type, [mentioning(anotherBot)]),
              WhetherForTheAgent.notForTheAgent,
            );
            expect(
              forTheAgent(type, [mentioning('29:1bea')]),
              WhetherForTheAgent.notForTheAgent,
            );
          });

          test('in a $type, by a quote of that bot\'s post', () {
            expect(
              forTheAgent(type, [quotingPostBy(bot)]),
              WhetherForTheAgent.quotesAPostOfTheAgents,
            );
            expect(
              forTheAgent(type, [quotingPostBy('29:1bea')]),
              WhetherForTheAgent.notForTheAgent,
            );
          });

          test('in a $type, not for the agent with neither', () {
            expect(forTheAgent(type), WhetherForTheAgent.notForTheAgent);
          });
        }

        test('not known with neither, where Teams names no kind', () {
          expect(forTheAgent(null), WhetherForTheAgent.notKnown);
          expect(forTheAgent('meeting'), WhetherForTheAgent.notKnown);
          expect(
            forTheAgent(null, [mentioning(bot)]),
            WhetherForTheAgent.mentionsTheAgent,
          );
        });
      },
    );

    test('in a channel thread is in that thread, within its channel', () {
      // As a channel post arrived on 15 Nov: its conversation names the
      // thread by its first post, and a new post's first post is itself.
      const channel = '19:abc@thread.tacv2';
      const thread = '$channel;messageid=1794736789259';
      final [r] = translateEach([
        {
          ...message(id: '1794736789259', text: '<at>Bot</at> test'),
          'conversation': {
            'id': thread,
            'conversationType': 'channel',
            'tenantId': tenant,
          },
          'channelData': {
            'tenant': {'id': tenant},
            'channel': {'id': channel},
            'team': {'id': channel},
          },
        },
      ]);
      final said = r as MessageSaid;
      expect(said.addressInExternalSystem.value, 'teams:$thread');
      expect(
        said.containingAddress,
        AddressInExternalSystem.parse('teams:$channel'),
      );
      expect(said.node.text.text, 'test');
    });

    test('in a chat sits inside nothing', () {
      final [r] = translateEach([message()]);
      expect((r as MessageSaid).containingAddress, isNull);
    });

    test('delivered twice has one key', () {
      final [a, b] = translateEach([message(), message()]);
      expect((a as MessageSaid).key, (b as MessageSaid).key);
    });

    test('quoting a person names them as Teams showed, even one heard '
        'from: Teams names a quoted person by channel id alone', () {
      final [_, r] = translateEach([
        fromBea('act-1'),
        quotingBea(message(id: 'act-2', text: '<at>Bot</at>'), 'act-1'),
      ]);
      // Only an @-mention on a quote says "look at this", with no words.
      expect((r as MessageSaid).node.text.text, isEmpty);
      final quotes = r.node.quotes!;
      expect((quotes.author as UnknownAuthor).displayName?.text, 'Bea');
      expect(quotes.source.value, 'a:1personal|act-1');
    });

    test('quoting with words carries them and the quote', () {
      final [r] = translateEach([
        quotingBea(message(id: 'act-2', text: 'not quite'), 'act-1'),
      ]);
      expect((r as MessageSaid).node.text.text, 'not quite');
      expect(r.node.quotes!.source.value, 'a:1personal|act-1');
    });

    test('unclosed quote tags take linear time to strip', () {
      final text = '<quoted ' * 20000;
      final clock = Stopwatch()..start();
      final [r] = translateEach([message(id: 'act-2', text: text)]);
      expect(clock.elapsed, lessThan(const Duration(seconds: 1)));
      expect((r as MessageSaid).node.text.text, text.trim());
    });

    test('quoting a bot names the bot, which needs nothing learnt first', () {
      final [r] = translateEach([
        {
          ...quotingBea(message(id: 'act-2', text: 'this one'), 'act-0'),
          'entities': [
            {
              'type': 'quotedReply',
              'quotedReply': {'messageId': 'act-0', 'senderId': '28:$appId'},
            },
          ],
        },
      ]);
      expect(
        ((r as MessageSaid).node.quotes!.author as KnownAuthor).actor,
        bot,
      );
    });

    test('by another bot is MessageSaid too: a bot is a user', () {
      final [r] = translateEach([
        {
          ...message(id: 'act-2', text: 'Build 41 failed'),
          'from': {'id': '28:other-bot', 'name': 'CI'},
        },
      ]);
      expect((r as MessageSaid).from.value, 'teams:$tenant/bot:other-bot');
      expect(r.node.text.text, 'Build 41 failed');
    });

    group('says whether a person said it', () {
      WhetherSaidByAPerson byAPerson(Map<String, Object?> from) {
        final [r] = translateEach([
          {...message(id: 'act-2'), 'from': from},
        ]);
        return (r as MessageSaid).byAPerson;
      }

      test('a 29: id with an Entra object id is a person', () {
        final [r] = translateEach([message()]);
        expect(
          (r as MessageSaid).byAPerson,
          WhetherSaidByAPerson.saidByAPerson,
        );
      });

      test('a 28: id with no Entra object id is a bot', () {
        expect(
          byAPerson({'id': '28:other-bot', 'name': 'CI'}),
          WhetherSaidByAPerson.saidByABot,
        );
      });

      test('a 28: id with an Entra object id is neither pattern', () {
        expect(
          byAPerson({
            'id': '28:other-bot',
            'aadObjectId': '00000000-0000-0000-0000-0000000000aa',
          }),
          WhetherSaidByAPerson.notKnown,
        );
      });
    });

    test('quoting themselves names them as Teams showed', () {
      final [r] = translateEach([quotingBea(fromBea('act-2'), 'act-1')]);
      final author = (r as MessageSaid).node.quotes!.author as UnknownAuthor;
      expect(author.displayName?.text, 'Bea');
    });

    test('quoting someone not yet heard from names them as Teams showed', () {
      final [r] = translateEach([
        quotingBea(message(id: 'act-2', text: '<at>Bot</at>'), 'act-1'),
      ]);
      final author = (r as MessageSaid).node.quotes!.author as UnknownAuthor;
      expect(author.displayName?.text, 'Bea');
    });

    test('by someone Teams names no Entra id for is nothing to admit', () {
      final [r] = translateEach([
        {
          ...message(),
          'from': {'id': '29:1ada', 'name': 'Ada'},
        },
      ]);
      expect(r, isA<NothingToAdmit>());
    });

    test('with no words and no quote is nothing to admit', () {
      final [r] = translateEach([message(text: '<at>Bot</at>')]);
      expect(r, isA<NothingToAdmit>());
    });
  });

  group('a join', () {
    test('of CAM is ActorsJoinedAddress, by whom it was added', () {
      final [r] = translateEach([added()]);
      final joined = r as ActorsJoinedAddress;
      expect(
        joined.addressInExternalSystem,
        AddressInExternalSystem.parse('teams:a:1personal'),
      );
      expect(joined.key, EventKey.parse('conversationUpdate:f:24c8730b'));
      expect(joined.from, ada);
      expect(joined.joiners, [bot]);
    });

    test("of a team is the team's first channel itself, inside nothing", () {
      // As CAM's addition to a team arrived on 15 Nov: in the team's first
      // channel, whose id is the team's, with no channel of its own named.
      const team = '19:abc@thread.tacv2';
      final [r] = translateEach([
        {
          ...added(),
          'conversation': {
            'id': team,
            'conversationType': 'channel',
            'tenantId': tenant,
          },
          'channelData': {
            'tenant': {'id': tenant},
            'eventType': 'teamMemberAdded',
            'team': {'id': team},
          },
        },
      ]);
      final joined = r as ActorsJoinedAddress;
      expect(
        joined.addressInExternalSystem,
        AddressInExternalSystem.parse('teams:$team'),
      );
      expect(joined.containingAddress, isNull);
    });

    test('naming its own conversation as its channel sits inside nothing', () {
      // The installationUpdate beside a team join named it so on 15 Nov.
      const team = '19:abc@thread.tacv2';
      final [r] = translateEach([
        {
          ...added(),
          'conversation': {
            'id': team,
            'conversationType': 'channel',
            'tenantId': tenant,
          },
          'channelData': {
            'tenant': {'id': tenant},
            'channel': {'id': team},
            'team': {'id': team},
          },
        },
      ]);
      expect((r as ActorsJoinedAddress).containingAddress, isNull);
    });

    test('lists only bots: Teams names a joining person by channel id '
        'alone', () {
      final [_, r] = translateEach([
        fromBea('act-1'),
        added(alsoAdded: ['29:1bea', '29:1cyd']),
      ]);
      expect((r as ActorsJoinedAddress).joiners, [bot]);
    });

    test('of only people is nothing to admit', () {
      final [r] = translateEach([
        {
          ...added(),
          'membersAdded': [
            {'id': '29:1bea'},
          ],
        },
      ]);
      expect(r, isA<NothingToAdmit>());
    });

    test('of no one it can name is nothing to admit', () {
      final [r] = translateEach([
        {...added(), 'membersAdded': <Object?>[]},
      ]);
      expect(r, isA<NothingToAdmit>());
    });

    test("is read once: the installationUpdate sent beside it isn't", () {
      final [a, b] = translateEach([
        added(),
        {...message(id: 'f:e8a5f8fa'), 'type': 'installationUpdate'}
          ..['action'] = 'add'
          ..remove('text'),
      ]);
      expect(a, isA<ActorsJoinedAddress>());
      expect(b, isA<NothingToAdmit>());
    });
  });

  group('a press on a card', () {
    test('of Approve is ShownMessageJudged for that card: ApprovedVerdict', () {
      final [r] = translateEach([pressed('approve')]);
      final responded = r as ShownMessageJudged;
      expect(
        responded.addressInExternalSystem,
        AddressInExternalSystem.parse('teams:a:1personal'),
      );
      expect(responded.key, EventKey.parse('invoke:f:9001'));
      expect(responded.from, ada);
      expect(responded.to.value, '1730881000000');
      expect(responded.verdict, isA<ApprovedVerdict>());
      expect(
        responded.approvalCardSecretSha256,
        ApprovalCardSecret.parse(cardSecret)!.sha256,
      );
    });

    test('names the card by the id the Bot Connector gave the post, the same '
        'id the post\'s grant records', () {
      final trajectory = TrajectoryId.parse(trajectoryHex)!;
      final shape = teamsOrdinaryPostLayout(
        TeamsBotConnectorAddress.everywhere,
      );
      final to = teamsPostEndpoint(Uri.parse(serviceUrl), 'a:1personal')!;
      final grant = OrdinaryPostGrant.of(
        shape: shape,
        to: to,
        asAccount: Account.parse('cam')!,
        trajectory: trajectory,
        drawn: drawTeamsPost(
          trajectory: trajectory,
          drawingRequest: EntryId.parse('cd' * 32)!,
          shape: shape,
          to: to,
          content: PostContent(text: PostText.parse('Approve this?')!),
        ) as DrawnPost, // cast-ok: a short post is drawn
      )!;
      final sending =
          grant.sending
              as PostSentAsWebRequests; // cast-ok: Teams' shape posts by web
      final posted = switch (sending.outcomeOf([
        Ran(
          SuccessfulResponse(
            ResponseStatus.parse(201)! as SuccessfulStatus, // cast-ok: a 2xx
            body: const TextBody('{"id":"1730881000000"}'),
          ),
        ),
      ])) {
        Ran(:final output) => output.single.id,
        final other => fail('not posted: $other'),
      };
      final [r] = translateEach([
        {...pressed('approve'), 'replyToId': posted.value},
      ]);
      expect((r as ShownMessageJudged).to, posted);
    });

    test('of each button on an approval card our side wrote is that verdict, '
        'with the sha256 of that button\'s own secret', () {
      final secrets = ApprovalCardSecrets.of(
        approve: ApprovalCardSecret.parse('0a' * 32)!,
        refuse: ApprovalCardSecret.parse('0b' * 32)!,
      )!;
      final fields = [CardField.of(CardLabel.parse('Path')!, '/backup/a')!];
      final written =
          teamsApprovalCardLayout(TeamsBotConnectorAddress.everywhere).write(
            to: teamsPostEndpoint(Uri.parse(serviceUrl), 'a:1personal')!,
            trajectory: TrajectoryId.parse(trajectoryHex)!,
            content: ApprovalCardContent.showing(
              why: PostText.parse('to keep a copy')!,
              whatItDoes: fields,
              change: fields,
            )!,
            secrets: secrets,
          ) as CardWritten; // cast-ok: a short card is written
      final buttons = written.message
          .objects('attachments')
          .single
          .object('content')
          .objects('actions');
      final verdicts = [
        for (final event in translateEach([
          for (final button in buttons)
            {
              ...pressed(button.string('verb')),
              'value': {'action': button.asUncheckedMap()},
            },
        ]))
          event as ShownMessageJudged, // cast-ok: a verdict's press
      ];
      expect(verdicts.first.verdict, isA<ApprovedVerdict>());
      expect(verdicts.last.verdict, isA<HeldOffVerdict>());
      expect(
        [for (final v in verdicts) v.approvalCardSecretSha256],
        [secrets.approve.sha256, secrets.refuse.sha256],
      );
    });

    test('of Not yet is ShownMessageJudged for that card: HeldOffVerdict', () {
      final [r] = translateEach([pressed('notyet')]);
      expect((r as ShownMessageJudged).verdict, isA<HeldOffVerdict>());
    });

    test('of Close is PersonAskedToCloseTrajectory, naming that reply and '
        'the trajectory its data names', () {
      final [r] = translateEach([closePressed(trajectory: trajectoryHex)]);
      final asked = r as PersonAskedToCloseTrajectory;
      expect(
        asked.addressInExternalSystem,
        AddressInExternalSystem.parse('teams:a:1personal'),
      );
      expect(asked.key, EventKey.parse('invoke:f:9001'));
      expect(asked.from, ada);
      expect(asked.addressedTo, bot);
      expect(asked.message.value, 'a:1personal|1730881000000');
      expect(asked.trajectory, TrajectoryId.parse(trajectoryHex));
    });

    test('of the Close on a post our side wrote names the '
        'trajectory it was built with', () {
      final trajectory = TrajectoryId.parse(trajectoryHex)!;
      final reply = teamsOrdinaryPostLayout(TeamsBotConnectorAddress.everywhere)
          .messages(
            to: teamsPostEndpoint(Uri.parse(serviceUrl), 'a:1personal')!,
            trajectory: trajectory,
            contents: [
              MessageContents({
                teamsCardBodyPlace: JsonValue.parse(const <Object?>[]),
              }),
            ],
          )!
          .single;
      final card = JsonObject.decode(jsonEncode(reply))
          .objects('attachments')
          .single
          .object('content');
      final close = card.objects('actions').single;
      final press = pressed(close.string('verb'));
      ((press['value']! as Map)['action']! as Map)['data'] = close
          .object('data')
          .asUncheckedMap();
      final [r] = translateEach([press]);
      expect((r as PersonAskedToCloseTrajectory).trajectory, trajectory);
    });

    test('of Close passes on any trajectory its data names: the docking '
        'station closes it only while it is open at this address', () {
      final elsewhere = 'd2' * 32;
      final [r] = translateEach([closePressed(trajectory: elsewhere)]);
      expect(
        (r as PersonAskedToCloseTrajectory).trajectory,
        TrajectoryId.parse(elsewhere),
      );
    });

    // One naming a trajectory not in lower-case hex is refused at the gate.
    test('of Close naming no trajectory is nothing to admit', () {
      for (final press in [closePressed(), pressed('close')]) {
        final [r] = translateEach([press]);
        expect(r, isA<NothingToAdmit>(), reason: '$press');
      }
    });

    // The retired "Close trajectory" action isn't recorded at all: the gate
    // refuses a command the manifest doesn't declare.
    test('a message action submitted, whatever its data, is nothing to '
        'admit: no message action closes a trajectory', () {
      final [r] = translateEach([
        messageActionSubmitted(callSettingsCommandId, {
          'model': 'x',
          'trajectory': trajectoryHex,
        }),
      ]);
      expect(r, isA<NothingToAdmit>());
    });

    test('naming no card is nothing to admit', () {
      final [r] = translateEach([pressed('approve')..remove('replyToId')]);
      expect(r, isA<NothingToAdmit>());
    });

    test('by someone Teams names no Entra id for is nothing to admit', () {
      final [r] = translateEach([
        {
          ...pressed('approve'),
          'from': {'id': '29:1ada', 'name': 'Ada'},
        },
      ]);
      expect(r, isA<NothingToAdmit>());
    });

    test("never reads the card's own data as what it shows", () {
      // The data comes back from the Teams client, which can send anything.
      final forged = pressed('approve');
      ((forged['value']! as Map)['action']! as Map)['data'] = {
        'node': 'someone-elses',
        'secret': cardSecret,
      };
      final [a] = translateEach([pressed('approve')]);
      final [b] = translateEach([forged]);
      expect((b as ShownMessageJudged).to, (a as ShownMessageJudged).to);
    });
  });

  group('nothing to admit, for now', () {
    test('an edit or a delete, until a shape says what a message became', () {
      final translated = translateEach([
        {...message(text: 'now'), 'type': 'messageUpdate'},
        {...message(), 'type': 'messageDelete'}..remove('text'),
      ]);
      expect(translated, everyElement(isA<NothingToAdmit>()));
    });

    test('a press of Edit, which only reopens the choice on a card', () {
      final [r] = translateEach([pressed('edit')]);
      expect(r, isA<NothingToAdmit>());
    });

    test('call settings opened or submitted, and an install', () {
      Map<String, Object?> action(String name) => {
        ...cardAction(),
        'name': name,
        'value': {
          'commandId': callSettingsCommandId,
          'messagePayload': {'id': '1730881000000'},
        },
      };
      final translated = translateEach([
        action('composeExtension/fetchTask'),
        action('composeExtension/submitAction'),
        {...message(), 'type': 'installationUpdate', 'action': 'add'}
          ..remove('text'),
      ]);
      expect(translated, everyElement(isA<NothingToAdmit>()));
    });
  });

  group('is unreadable, so the station logs it, for', () {
    test('a raw activity, which is not a projection', () {
      expect(
        translatedBytes(utf8.encode(jsonEncode(fromBea('act-1')))),
        isA<Unreadable>(),
      );
    });

    test('bytes that are not JSON', () {
      expect(translatedBytes(utf8.encode('not json')), isA<Unreadable>());
    });

    for (final (which, offset) in [('an older', -1), ('a newer', 1)]) {
      test('a projection of $which version', () {
        final p = jsonDecode(
          utf8.decode(projectedBytes(fromBea('act-1'))),
        ) as Map<String, Object?>; // cast-ok: our own projection's JSON
        p['projection'] = teamsProjectionVersion + offset;
        expect(translatedBytes(utf8.encode(jsonEncode(p))), isA<Unreadable>());
      });
    }

    test('a message whose id can\'t name it as a source message', () {
      expect(
        translatedBytes(projectedBytes(fromBea('act|1'))),
        isA<Unreadable>(),
      );
    });

    test('a recorded message whose id can\'t make an event key', () {
      final p = jsonDecode(
        utf8.decode(projectedBytes(fromBea('act-1'))),
      ) as Map<String, Object?>; // cast-ok: our own projection's JSON
      p['id'] = 'a' * 582;
      expect(translatedBytes(utf8.encode(jsonEncode(p))), isA<Unreadable>());
    });
  });

  group('the translator', () {
    test('reads every event the same, translated again', () {
      final activities = [
        added(),
        fromBea('act-1'),
        quotingBea(message(id: 'act-2', text: '<at>Bot</at>'), 'act-1'),
        pressed('notyet'),
        closePressed(trajectory: trajectoryHex),
      ];
      String described(Object r) => switch (r) {
        MessageSaid() => 'said ${r.key} ${r.from} ${r.node.quotes?.author}',
        ActorsJoinedAddress() => 'joined ${r.key} ${r.joiners}',
        ShownMessageJudged() => 'responded ${r.key} ${r.to} ${r.verdict}',
        PersonAskedToCloseTrajectory() =>
          'asked to close ${r.key} ${r.from} ${r.message}',
        _ => '$r',
      };
      expect(
        translateEach(activities).map(described),
        translateEach(activities).map(described),
      );
    });
  });

  group('postEndpoint', () {
    test('is the conversation at its service URL, for every event', () {
      final translated = translateEach([
        added(),
        fromBea('act-1'),
        pressed('approve'),
        closePressed(trajectory: trajectoryHex),
      ]);
      final chat = teamsPostEndpoint(Uri.parse(serviceUrl), 'a:1personal');
      expect(chat, isNotNull);
      expect(
        translated.map((r) => (r as AddressedEvent).postEndpoint),
        everyElement(chat),
      );
    });

    test('in a channel thread is the thread, so a reply lands in it', () {
      const channel = '19:abc@thread.tacv2';
      const thread = '$channel;messageid=1794736789259';
      final [r] = translateEach([
        {
          ...message(id: '1794736789259', text: '<at>Bot</at> test'),
          'conversation': {
            'id': thread,
            'conversationType': 'channel',
            'tenantId': tenant,
          },
          'channelData': {
            'tenant': {'id': tenant},
            'channel': {'id': channel},
            'team': {'id': channel},
          },
        },
      ]);
      expect(
        (r as MessageSaid).postEndpoint,
        teamsPostEndpoint(Uri.parse(serviceUrl), thread),
      );
    });

    test('follows the service URL Teams sent, region and all', () {
      const au = 'https://smba.trafficmanager.net/au/';
      final [r] = translateEach([
        {...fromBea('act-1'), 'serviceUrl': au},
      ]);
      expect(
        (r as MessageSaid).postEndpoint,
        teamsPostEndpoint(Uri.parse(au), 'a:1personal'),
      );
    });
  });

  group('addressedTo', () {
    const otherAppId = '00000000-0000-0000-0000-0000000b07b2';
    final otherBot = ActorId.parse('teams:$tenant/bot:$otherAppId')!;

    test('is the bot each translated event was sent to', () {
      final translated = translateEach([
        added(),
        fromBea('act-1'),
        pressed('approve'),
        closePressed(trajectory: trajectoryHex),
      ]);
      expect(translated.map((r) => (r as AddressedEvent).addressedTo), [
        bot,
        bot,
        bot,
        bot,
      ]);
    });

    test('follows the recipient, so each pooled bot is named', () {
      final [r] = translateEach([
        {
          ...fromBea('act-1'),
          'recipient': {'id': '28:$otherAppId', 'name': 'Other'},
        },
      ]);
      expect((r as MessageSaid).addressedTo, otherBot);
    });

    test('is written and read back as the docking station and its readers '
        'do', () {
      final translated = translateEach([
        added(),
        fromBea('act-1'),
        pressed('approve'),
        closePressed(trajectory: trajectoryHex),
      ]);
      for (final r in translated.cast<AddressedEvent>()) {
        final written = encodeTranslatedEvent(r);
        expect(written.string('addressedTo'), bot.value);
        final stored = jsonEncode(written.asUncheckedMap());
        final read = decodeTranslatedEvent(JsonObject.decode(stored));
        expect(read.addressedTo, bot);
        expect(
          jsonEncode(encodeTranslatedEvent(read).asUncheckedMap()),
          stored,
        );
      }
    });
  });

  group('every delivery the relay takes in', () {
    final deliveries = {
      'a message': message(),
      'a message from Bea': fromBea('act-1'),
      'a quote': quotingBea(fromBea('act-2'), '1730881000000'),
      'Approve': pressed('approve'),
      'Not yet': pressed('notyet'),
      'Edit': pressed('edit'),
      'Close': closePressed(trajectory: trajectoryHex),
      'Close naming nothing': closePressed(),
      'a join': added(),
      'a join with people': added(alsoAdded: ['29:1bea', '29:1cyd']),
      'a join of another bot': added(alsoAdded: ['28:$otherAppId']),
      for (final (why, body) in undecodableBodies)
        'undecodable: $why': utf8.encode(body),
    };
    Translations translate(Object delivery) =>
        const TeamsEventTranslator().translate(recordedOf(delivery));

    test('names the same events however often it is translated, since the '
        'docking station decides once for each address and key', () {
      for (final MapEntry(key: name, value: delivery) in deliveries.entries) {
        expect(
          compareEventIdentities(translate(delivery), translate(delivery)),
          isEmpty,
          reason: name,
        );
      }
    });

    test("is written as entries that read back as Teams', naming only "
        "Teams' addresses and actors", () {
      var written = 0;
      for (final MapEntry(key: name, value: delivery) in deliveries.entries) {
        final event = recordedOf(delivery);
        switch (encodeRelayedTranslations(event, translate(delivery))) {
          case EntriesToWrite(:final entries):
            for (final (kind, body) in entries) {
              written++;
              expect(kind.name, 'teams-event', reason: name);
              expect(
                RelayedTranslation.read(ObjectId.of(body), kind, body),
                isA<EntryRead>(),
                reason: name,
              );
            }
          case TranslationNamesAnotherPlatform(:final item):
            fail('$name: item $item names another platform');
        }
      }
      expect(written, greaterThan(5));
    });
  });
}

/// [delivery], an activity or bytes as they arrived, as the relay hands it
/// to its translator.
RelayedEvent recordedOf(Object delivery) => switch (delivery) {
  final Map<String, Object?> activity => recorded(activity),
  final List<int> bytes => recordedBytes(bytes),
  _ => throw ArgumentError.value(delivery, 'delivery'),
};
