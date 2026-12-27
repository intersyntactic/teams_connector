/// How a post to Teams looks, as data the flight director checks every
/// drawn body against before it is sent.
library;

import 'package:checked_json/checked_json.dart' show JsonObject, JsonValue;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show PostShape;
import 'package:is_web_request_vocabulary/is_web_request_vocabulary.dart'
    show CreationReadingRule, JsonFieldName, JsonKey, JsonPath, RefusingStatus;

import 'card_action_verb.dart';
import 'teams_code_language.dart';
import 'teams_post_endpoint.dart';

/// The driver that sends a Teams post's requests: the web request driver,
/// which holds the bot's token and signs each request.
const teamsPostDriver = 'web-driver';

/// The Bot Connector every Teams post goes through: a conversation's
/// `serviceUrl` must lie under it.
const teamsBotConnectorPrefix = 'https://smba.trafficmanager.net/';

/// The most messages one post to Teams goes out as. Each is a request of
/// its own, and every byte sent is kept in the logbook too.
const teamsPostMaxMessages = 10;

/// The most a message may weigh, encoded, by Microsoft's docs: about 28 KB.
/// Not yet measured against Teams.
const teamsMessageByteCap = 28000;

/// The most UTF-16 code units one text slot holds: no slot can be longer
/// than the message it is in.
const teamsTextSlotMaxLength = teamsMessageByteCap;

/// Each of Teams' post shapes. An agency signs the ones it allows; the
/// flight director picks the one whose platform and pins are the
/// conversation's.
///
/// Every message is an Adaptive Card 1.5 activity. Its body is a list of
/// prose, headings, code, tables and quotes, each holding a run of the
/// post's text, and a subtle footer holding the footer; the last message
/// carries "Close trajectory" in the card's menu, its data naming the
/// trajectory. Nothing else can be in a body: no `entities`, so no one is
/// mentioned, no image, no `Action.OpenUrl`, and no `replyToId`.
enum TeamsPostShape {
  /// TextBlock markdown as the model wrote it, so `[label](url)` is a live
  /// link whose label may hide its target.
  linksLive;

  /// This shape as JSON, the data Nick signs off.
  JsonObject get json => JsonObject.of({
    'platform': teamsPlatform.value,
    'driver': teamsPostDriver,
    'webRequests': {
      'address': {
        'base': {
          'pinned': teamsServiceUrlPin.value,
          'within': [teamsBotConnectorPrefix],
        },
        'segments': [
          _literal('v3'),
          _literal('conversations'),
          {'pinned': teamsConversationPin.value},
          _literal('activities'),
        ],
      },
      'response': teamsPostReadingRule.toJson(),
    },
    'escapeTables': {
      'markdown': <String, Object?>{},
      'code': <String, Object?>{},
    },
    'templates': _templates,
    'body': 'activity',
    'maxRequestsPerPost': teamsPostMaxMessages,
  });

  /// This shape, read from [json] as the flight director reads it.
  PostShape get shape => _shapes[index];

  static final _shapes = [
    for (final s in values) PostShape.fromJson(JsonValue.parse(s.json)),
  ];

  /// The Teams shape [shape] is; null when it is none of them.
  static TeamsPostShape? of(PostShape shape) {
    for (final s in values) {
      if (s.shape == shape) return s;
    }
    return null;
  }
}

/// How the Bot Connector answers a post: every 4xx is Teams refusing the
/// message, and a 2xx names the message it created as `{"id": "<id>"}`.
/// Any other answer may have posted.
final teamsPostReadingRule = CreationReadingRule.of(
  refusingStatuses: [
    for (var code = 400; code < 500; code++) RefusingStatus.parse(code)!,
  ],
  createdAt: JsonPath([JsonKey(JsonFieldName.parse('id')!)]),
)!; // one field, and statuses that are all 4xx

/// The name of the template for code in [language].
String teamsCodeTemplate(TeamsCodeLanguage language) =>
    'code_${language.name.toLowerCase()}';

Map<String, Object?> _literal(Object? value) => {'literal': value};

Map<String, Object?> _object(Map<String, Object?> fields) => {'object': fields};

Map<String, Object?> _list(List<String> of, int min, int max) => {
  'list': {'of': of, 'min': min, 'max': max},
};

/// A slot holding a run of the post's text, escaped by [table].
Map<String, Object?> _text(String table) => {
  'text': {
    'escape': table,
    'maxLength': teamsTextSlotMaxLength,
    'nonEmpty': false,
    'source': 'post',
  },
};

Map<String, Object?> _textBlock(Map<String, Object?> also) => _object({
  'type': _literal('TextBlock'),
  'text': _text('markdown'),
  'wrap': _literal(true),
  ...also,
});

Map<String, Object?> _card({required bool closes}) => _object({
  'contentType': _literal('application/vnd.microsoft.card.adaptive'),
  'content': _object({
    r'$schema': _literal('http://adaptivecards.io/schemas/adaptive-card.json'),
    'type': _literal('AdaptiveCard'),
    'version': _literal('1.5'),
    'body': _list(_blocks, 0, 1000),
    if (closes) 'actions': _list(['close'], 1, 1),
  }),
});

final _blocks = [
  'prose',
  'heading_large',
  'heading_medium',
  'heading_default',
  for (final language in TeamsCodeLanguage.values) teamsCodeTemplate(language),
  'table',
  'quote',
  'footer',
];

final _templates = <String, Object?>{
  'activity': _object({
    'type': _literal('message'),
    'attachments': _list(['card', 'card_closing'], 1, 1),
  }),
  'card': _card(closes: false),
  'card_closing': _card(closes: true),
  'prose': _textBlock({}),
  'heading_large': _textBlock({
    'weight': _literal('Bolder'),
    'size': _literal('Large'),
  }),
  'heading_medium': _textBlock({
    'weight': _literal('Bolder'),
    'size': _literal('Medium'),
  }),
  'heading_default': _textBlock({
    'weight': _literal('Bolder'),
    'size': _literal('Default'),
  }),
  for (final language in TeamsCodeLanguage.values)
    teamsCodeTemplate(language): _object({
      'type': _literal('CodeBlock'),
      'codeSnippet': _text('code'),
      'language': _literal(language.asSent),
      'fallback': _object({
        'type': _literal('RichTextBlock'),
        'inlines': _list(['code_run'], 1, 1),
      }),
    }),
  'code_run': _object({
    'type': _literal('TextRun'),
    'text': _text('code'),
    'fontType': _literal('Monospace'),
  }),
  'table': _object({
    'type': _literal('Table'),
    'columns': _list(['column'], 1, 1000),
    'firstRowAsHeaders': _literal(true),
    'showGridLines': _literal(true),
    'rows': _list(['table_row'], 1, 1000),
    'fallback': {'template': 'prose'},
  }),
  'column': _literal({'width': 1}),
  'table_row': _object({
    'type': _literal('TableRow'),
    'cells': _list(['table_cell'], 1, 1000),
  }),
  'table_cell': _object({
    'type': _literal('TableCell'),
    'items': _list(['prose'], 1, 1),
  }),
  'quote': _object({
    'type': _literal('Container'),
    'style': _literal('emphasis'),
    'items': _list(['prose'], 1, 1000),
  }),
  'footer': _textBlock({'isSubtle': _literal(true)}),
  'close': _object({
    'type': _literal('Action.Execute'),
    'title': _literal('Close trajectory'),
    'verb': _literal(CardActionVerb.close.asSent),
    'data': _object({
      'trajectory': {'trajectory': <String, Object?>{}},
    }),
    'mode': _literal('secondary'),
  }),
};
