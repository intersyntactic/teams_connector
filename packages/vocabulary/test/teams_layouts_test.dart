import 'dart:convert';

import 'package:checked_json/checked_json.dart' show JsonObject, JsonValue;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart';
import 'package:is_node_vocabulary/is_node_vocabulary.dart' show TrajectoryId;
import 'package:is_teams_vocabulary/is_teams_vocabulary.dart';
import 'package:test/test.dart';

import 'places_that_route.dart';

const conversation = '19:abc@thread.tacv2;messageid=1700000000000';
final trajectory = TrajectoryId.parse('a1' * 32)!;
final australia = TeamsBotConnectorAddress.parse(
  'https://smba.trafficmanager.net/au/',
)!;
final to = teamsPostEndpoint(Uri.parse(australia.value), conversation)!;

bool admitted(
  String serviceUrl, {
  String to = conversation,
  TeamsBotConnectorAddress? under,
}) {
  final endpoint = teamsPostEndpoint(Uri.parse(serviceUrl), to);
  return endpoint != null &&
      TeamsLayout.values.every(
        (layout) => layout
            .under(under ?? TeamsBotConnectorAddress.everywhere)
            .admits(endpoint),
      );
}

/// [message] as plain data.
Object? plain(JsonObject message) => jsonDecode(jsonEncode(message));

/// The message a card [body], and the menu of a last one, is sent in.
Map<String, Object?> activity({Object? body, Object? actions}) => {
  'type': 'message',
  'attachments': [
    {
      'contentType': 'application/vnd.microsoft.card.adaptive',
      'content': {
        r'$schema': 'http://adaptivecards.io/schemas/adaptive-card.json',
        'type': 'AdaptiveCard',
        'version': '1.5',
        'body': body,
        'actions': ?actions,
      },
    },
  ],
};

void main() {
  group('every layout', () {
    test('has a name of its own', () {
      expect(
        {for (final l in TeamsLayout.values) l.wire},
        {
          'teams_ordinary_post',
          'teams_approval_card',
          'teams_answered_card',
          'teams_refusal_notice',
        },
      );
    });

    for (final layout in TeamsLayout.values) {
      final shape = layout.under(australia);

      test('${layout.wire} is a name a rules table takes', () {
        expect(layout.wire, matches(RegExp(r'^[A-Za-z_][A-Za-z0-9_]{0,63}$')));
      });

      test('${layout.wire} reads back as the flight director reads it', () {
        expect(PostShape.fromJson(JsonValue.parse(shape.toJson())), shape);
        expect(shape.platform, teamsPlatform);
        expect(shape.driver, teamsPostDriver);
        expect(shape.pinNames, {teamsServiceUrlPin, teamsConversationPin});
      });

      test('${layout.wire} has no place that routes a message', () {
        expect(placesThatRoute(shape), isEmpty);
      });
    }
  });

  group('a layout breaks the rule', () {
    OrdinaryPostShape withField(String key, MessageField<InAPost> field) {
      final real = teamsOrdinaryPostLayout(australia);
      return OrdinaryPostShape.of(
        platform: real.platform,
        driver: real.driver,
        delivery: real.delivery,
        body: ObjectPart.of<InAPost>({...real.body.fields, key: field})!,
        maxRequestsPerPost: 1,
      )!;
    }

    final place = PlacePart(PlaceName.parse('extra')!, PlaceTakes.json);

    for (final key in [
      ...teamsFieldsNeverAPlace,
      ...teamsFieldsThatHoldThose,
      'data',
      'card',
      'actions',
      'selectAction',
      'fallback',
      'body',
      'items',
      'columns',
      'rows',
      'cells',
      'inlines',
      'images',
      'pages',
      'channelData',
      'ChannelData',
      'replyToId',
      'serviceUrl',
    ]) {
      test('with a place at $key', () {
        expect(placesThatRoute(withField(key, place)), [key]);
        expect(placesThatRoute(withField(key, PlaceThatMayBeLeftOut(place))), [
          key,
        ]);
        expect(placesThatRoute(withField(key, OnLastMessageOnly(place))), [
          key,
        ]);
      });
    }

    test('with a place deep inside a field that routes', () {
      final deep = ObjectPart.of<InAPost>({
        'onBehalfOf': ListPart([
          ObjectPart.of<InAPost>({'mri': place})!,
        ]),
      })!;
      expect(placesThatRoute(withField('channelData', deep)), ['channelData']);
    });

    test('with a whole attachment as a place', () {
      expect(placesThatRoute(withField('attachments', ListPart([place]))), [
        'attachments',
      ]);
    });

    test('but not with a place in a field that says nothing of the sort', () {
      expect(placesThatRoute(withField('text', place)), isEmpty);
    });
  });

  group("an agency's address", () {
    const tenant =
        'https://smba.trafficmanager.net/au/'
        '09e0393f-03f1-4206-84f3-8b127b750a5d/';

    test('is on the Bot Connector', () {
      expect(TeamsBotConnectorAddress.parse(tenant)?.value, tenant);
      for (final text in [
        '',
        'https://evil.example/au/',
        'http://smba.trafficmanager.net/au/',
        'https://smba.trafficmanager.net.evil.example/au/',
        'https://smba.trafficmanager.net:8443/au/',
        'https://smba.trafficmanager.net/au',
        'https://smba.trafficmanager.net/au/?x=1',
      ]) {
        expect(TeamsBotConnectorAddress.parse(text), isNull, reason: text);
      }
    });

    test('holds every message to the conversations under it', () {
      final under = TeamsBotConnectorAddress.parse(tenant)!;
      expect(admitted(tenant, under: under), isTrue);
      expect(
        admitted('https://smba.trafficmanager.net/au/', under: under),
        isFalse,
      );
      expect(
        admitted(
          'https://smba.trafficmanager.net/au/'
          '23d146fe-0000-4000-8000-000000000000/',
          under: under,
        ),
        isFalse,
      );
    });

    test('is part of the layout, so two agencies sign different ones', () {
      expect(
        teamsOrdinaryPostLayout(TeamsBotConnectorAddress.parse(tenant)!),
        isNot(teamsOrdinaryPostLayout(australia)),
      );
    });
  });

  group('a message can be aimed only at the Bot Connector', () {
    test("admits a region of Microsoft's Bot Connector", () {
      expect(admitted('https://smba.trafficmanager.net/au/'), isTrue);
      expect(admitted('https://smba.trafficmanager.net/amer'), isTrue);
    });

    test('refuses any other host, a lookalike included', () {
      for (final url in [
        'https://evil.example/au/',
        'https://smba.trafficmanager.net.evil.example/au/',
        'https://evil.example/smba.trafficmanager.net/au/',
        'https://smba.trafficmanager.net:8443/au/',
      ]) {
        expect(admitted(url), isFalse, reason: url);
      }
    });

    test('has no endpoint for a service URL that is not plain https', () {
      for (final url in [
        'http://smba.trafficmanager.net/au/',
        'https://user@smba.trafficmanager.net/au/',
        'https://smba.trafficmanager.net/au/?x=1',
        'https://smba.trafficmanager.net/au/#x',
      ]) {
        expect(teamsPostEndpoint(Uri.parse(url), conversation), isNull);
      }
    });

    test('refuses a conversation that would lead the path off its place', () {
      for (final to in ['..', 'a/../../x']) {
        expect(
          admitted('https://smba.trafficmanager.net/au/', to: to),
          isFalse,
        );
      }
      expect(teamsPostEndpoint(Uri.parse('https://x.example/'), ''), isNull);
    });
  });

  group('an ordinary post', () {
    final shape = teamsOrdinaryPostLayout(australia);
    MessageContents body(List<Object?> elements) =>
        MessageContents({teamsCardBodyPlace: JsonValue.parse(elements)});
    const hello = {'type': 'TextBlock', 'text': 'hello'};

    test('is one card a message, with Close trajectory on the last only', () {
      final messages = shape.messages(
        to: to,
        trajectory: trajectory,
        contents: [
          body([hello]),
          body([]),
        ],
      )!;
      expect(plain(messages.first), activity(body: [hello]));
      expect(
        plain(messages.last),
        activity(
          body: <Object?>[],
          actions: [
            {
              'type': 'Action.Execute',
              'title': 'Close trajectory',
              'verb': 'close',
              'data': {'trajectory': trajectory.hex},
              'mode': 'secondary',
              'associatedInputs': 'none',
            },
          ],
        ),
      );
    });

    test("has a Close no input in the body can change or hold up", () {
      final [message] = shape.messages(
        to: to,
        trajectory: trajectory,
        contents: [
          body([
            {'type': 'Input.Text', 'id': 'trajectory', 'value': 'nope'},
          ]),
        ],
      )!;
      final [close] = message
          .objects('attachments')
          .single
          .object('content')
          .objects('actions');
      expect(close.string('associatedInputs'), 'none');
      expect(close.object('data').string('trajectory'), trajectory.hex);
    });

    test('takes nothing but the card body', () {
      for (final name in ['channelData', 'recipient', 'type', 'actions']) {
        expect(
          shape.messages(
            to: to,
            trajectory: trajectory,
            contents: [
              MessageContents({
                teamsCardBodyPlace: JsonValue.parse([hello]),
                PlaceName.parse(name)!: JsonValue.parse('x'),
              }),
            ],
          ),
          isNull,
          reason: name,
        );
      }
    });
  });

  group('a refusal notice', () {
    final shape = teamsRefusalNoticeLayout(australia);
    Object? said(String sentence, TurnAfterRefusal turn) => plain(
      shape.message(
        to: to,
        trajectory: trajectory,
        notice: RefusalNotice(sentence: PostText.parse(sentence)!, turn: turn),
      )!,
    );

    test('is the sentence alone, with no button and nothing else said', () {
      for (final turn in TurnAfterRefusal.values) {
        expect(
          said('Not sent', turn),
          activity(
            body: [
              {
                'type': 'Container',
                'style': 'warning',
                'items': [
                  {
                    'type': 'RichTextBlock',
                    'inlines': [
                      {'type': 'TextRun', 'text': 'Not\u00a0\u200bsent'},
                    ],
                  },
                ],
              },
            ],
          ),
        );
      }
    });

    test('that is too long for Teams is not made', () {
      expect(
        shape.message(
          to: to,
          trajectory: trajectory,
          notice: RefusalNotice(
            sentence: PostText.parse('x' * 4001)!,
            turn: TurnAfterRefusal.ends,
          ),
        ),
        isNull,
      );
    });
  });

  test('an endpoint survives the logbook unchanged', () {
    final endpoint = teamsPostEndpoint(
      Uri.parse('https://smba.trafficmanager.net/au'),
      conversation,
    )!;
    expect(
      endpoint.pinned(teamsServiceUrlPin),
      'https://smba.trafficmanager.net/au/',
    );
    expect(
      decodePostEndpoint(JsonValue.parse(encodePostEndpoint(endpoint))),
      endpoint,
    );
  });
}
