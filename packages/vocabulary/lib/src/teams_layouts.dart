/// How each kind of message our side sends to Teams looks, as the data an
/// agency signs off.
library;

import 'package:checked_json/checked_json.dart' show JsonValue;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart';
import 'package:is_logbook_vocabulary/is_logbook_vocabulary.dart'
    show DriverName;
import 'package:is_web_request_vocabulary/is_web_request_vocabulary.dart'
    show CreationReadingRule, JsonFieldName, JsonKey, JsonPath, RefusingStatus;

import 'card_action_verb.dart';
import 'teams_bot_connector_address.dart';
import 'teams_post_endpoint.dart';

/// The driver that sends a message to Teams: the web request driver, which
/// holds the bot's token and signs each request.
final teamsPostDriver = DriverName.parse('web-driver')!;

/// The most messages one post to Teams goes out as.
const teamsPostMaxMessages = 10;

/// The most a message may weigh, encoded, by Microsoft's docs: about 28 KB.
/// Not yet measured against Teams.
const teamsMessageByteCap = 28000;

/// Each layout Teams has. Every message is an activity holding one Adaptive
/// Card 1.5, the version that rendered in every tenant tried.
enum TeamsLayout {
  /// An agent's post: [teamsOrdinaryPostLayout].
  ordinaryPost('teams_ordinary_post'),

  /// A card a person approves an action with: [teamsApprovalCardLayout].
  approvalCard('teams_approval_card'),

  /// What replaces that card once it is answered: [teamsAnsweredCardLayout].
  answeredCard('teams_answered_card'),

  /// Our side's word that something was refused: [teamsRefusalNoticeLayout].
  refusalNotice('teams_refusal_notice');

  const TeamsLayout(this.wire);

  /// The name a rules table gives this layout, in the letters, digits and `_`
  /// it takes. It stays the same as the layout changes, so a table's layout can
  /// be checked against the one named here.
  final String wire;

  /// The layout [name] names; null when none has it.
  static TeamsLayout? named(String name) {
    for (final layout in values) {
      if (layout.wire == name) return layout;
    }
    return null;
  }

  /// This layout for conversations whose `serviceUrl` lies under [address].
  PostShape under(TeamsBotConnectorAddress address) => switch (this) {
    ordinaryPost => teamsOrdinaryPostLayout(address),
    approvalCard => teamsApprovalCardLayout(address),
    answeredCard => teamsAnsweredCardLayout(address),
    refusalNotice => teamsRefusalNoticeLayout(address),
  };
}

/// The one place of [teamsOrdinaryPostLayout]: the elements of the card's
/// `body`, a JSON list.
///
/// Nothing checks what goes in it. It can hold an image, whose address a
/// reader's app fetches; links, and buttons that open a web page; a button
/// that posts words of the connector's as the person who presses it, or
/// closes the trajectory open there whatever its title says; and a card that
/// looks like an approval card, though a press on one carries no secret that
/// counts. It can't name the message's sender or recipient, or
/// the conversation it goes to, since those fields are outside it. Whether
/// Teams takes a mention from a card nested in it isn't known.
final teamsCardBodyPlace = PlaceName.parse('body')!;

/// An agent's post: up to [teamsPostMaxMessages] messages, everything in each
/// fixed but [teamsCardBodyPlace]. The last carries "Close trajectory" in the
/// card's menu, its data naming the trajectory.
OrdinaryPostShape teamsOrdinaryPostLayout(TeamsBotConnectorAddress address) =>
    OrdinaryPostShape.of(
      platform: teamsPlatform,
      driver: teamsPostDriver,
      delivery: _postedUnder(address),
      body: _activity({
        'body': PlacePart(teamsCardBodyPlace, PlaceTakes.json),
        'actions': OnLastMessageOnly(
          ListPart([
            _object({
              'type': _fixed('Action.Execute'),
              'title': _fixed('Close trajectory'),
              'verb': _fixed(CardActionVerb.close.asSent),
              'data': _object({'trajectory': const TrajectoryPart()}),
              // The card's overflow menu, not a button.
              'mode': _fixed('secondary'),
              ..._sendsItsDataAlone(),
            }),
          ]),
        ),
      }),
      maxRequestsPerPost: teamsPostMaxMessages,
    )!; // one place, and the service URL and conversation pinned

/// A left-to-right mark, which draws as nothing.
const teamsLeftToRightMark = '\u200e';

/// The field of a verdict button's `data` that holds its secret, which the
/// relay reads back from a press.
const teamsCardSecretField = 'secret';

/// The headings of an approval card, above the part each names.
const teamsApprovalHeadings = (
  whatItDoes: 'What this does',
  change: 'Exactly what will be done',
  why: "The agent's reason, in its own words",
);

/// The headings of the card once it is answered: none says the action was, or
/// will be, done.
const teamsAnsweredHeadings = (
  whatItDoes: 'What this does',
  change: 'Exactly what was asked for',
  why: "The agent's reason, in its own words",
);

/// How many characters of an approval card's text go without a place to wrap,
/// since phones cut a longer run off at the card's edge and say nothing.
/// Up to 20 wrapped on an iPhone at its normal text size; larger sizes
/// are not yet seen.
const teamsApprovalWrapEvery = 8;

/// The most bytes an approval card may be: under [teamsMessageByteCap] by
/// enough that the card still fits once it is answered, whoever answered it.
const teamsApprovalCardByteCap = teamsMessageByteCap - 1000;

/// The card a person presses Approve or Refuse on: what the action does, the
/// action itself, then the agent's reason.
///
/// Each value of the first two is alone in a shaded box, in monospace, under
/// its label, so a value can't pass for a label, a heading or another value.
/// Only its whole size, [teamsApprovalCardByteCap], limits a value.
ApprovalCardShape teamsApprovalCardLayout(TeamsBotConnectorAddress address) =>
    ApprovalCardShape.of(
      platform: teamsPlatform,
      driver: teamsPostDriver,
      delivery: _postedUnder(address),
      escapeTables: {_shownAsWritten: _showsAsWritten},
      body: _activity({
        'body': ListPart(_whatACardIsAbout(teamsApprovalHeadings)),
        'actions': ListPart([
          _verdictButton('Approve', CardActionVerb.approve, CardButton.approve),
          // The relay reads this verb as a HeldOffVerdict, which the flight
          // director takes as a refusal that ends the card.
          _verdictButton('Refuse', CardActionVerb.notYet, CardButton.refuse),
        ]),
      }),
      mostBytes: teamsApprovalCardByteCap,
    )!; // each field, label, value and secret once

/// What replaces an approval card for everyone once it is answered or runs
/// out of time: how it ended, then the card's own words, and no buttons.
///
/// How it ended comes first, large and bold, in a box of the style Adaptive
/// Cards keep for an accent. No other part of the card has a box of that
/// style, so the agent's reason can't pass for it by saying the same words.
AnsweredCardShape teamsAnsweredCardLayout(TeamsBotConnectorAddress address) =>
    AnsweredCardShape.of(
      platform: teamsPlatform,
      driver: teamsPostDriver,
      delivery: _changedUnder(address),
      escapeTables: {_shownAsWritten: _showsAsWritten},
      body: _activity({
        'body': ListPart([
          _object({
            'type': _fixed('Container'),
            'style': _fixed('accent'),
            'items': ListPart([
              _textRuns([
                _object({
                  'type': _fixed('TextRun'),
                  // Its box and this many characters weigh less than the
                  // buttons that go and [teamsApprovalCardByteCap]'s room.
                  'text': CardResultPart(_cardText(maxLength: 300)),
                  'weight': _fixed('Bolder'),
                  'size': _fixed('Large'),
                }),
              ]),
            ]),
          }),
          ..._whatACardIsAbout(teamsAnsweredHeadings),
        ]),
      }),
      mostBytes: teamsMessageByteCap,
    )!; // each field, label and value once, how it ended once, and the message

/// A notice that something was refused: the flight director's sentence alone,
/// in a box of the style Adaptive Cards keep for a warning, which no post
/// this package's connector draws has.
///
/// It has no words for starting again: when the agent was stopped, our side
/// closes the trajectory and the sentence says so.
NoticeShape teamsRefusalNoticeLayout(TeamsBotConnectorAddress address) =>
    NoticeShape.of(
      platform: teamsPlatform,
      driver: teamsPostDriver,
      delivery: _postedUnder(address),
      body: _activity({
        'body': ListPart([
          _object({
            'type': _fixed('Container'),
            'style': _fixed('warning'),
            'items': ListPart([
              _textRuns([
                _run(SentencePart.of(_showsAsWritten, maxLength: 4000)!),
              ]),
            ]),
          }),
        ]),
      }),
    )!; // one sentence

/// How the Bot Connector answers a post: every 4xx is Teams refusing the
/// message, and a 2xx names the message it created as `{"id": "<id>"}`.
/// Any other answer may have posted.
final teamsPostReadingRule = CreationReadingRule.of(
  refusingStatuses: [
    for (var code = 400; code < 500; code++) RefusingStatus.parse(code)!,
  ],
  createdAt: JsonPath([JsonKey(JsonFieldName.parse('id')!)]),
)!; // one field, and statuses that are all 4xx

PostAsWebRequests _postedUnder(TeamsBotConnectorAddress address) =>
    PostAsWebRequests.of(
      base: address.base,
      segments: _activities,
      response: teamsPostReadingRule,
    )!; // its literal segments are plain words

/// A change to a message already posted: the Bot Connector's PUT to that
/// message, which it answers as it answers a post, with the message's own id.
PostAsWebRequests _changedUnder(TeamsBotConnectorAddress address) =>
    PostAsWebRequests.of(
      base: address.base,
      segments: [..._activities, const ChangedMessageSegment()],
      response: teamsPostReadingRule,
      method: MethodOfRequest.put,
    )!; // as above

final _activities = [
  LiteralSegment.of('v3')!,
  LiteralSegment.of('conversations')!,
  PinnedSegment(teamsConversationPin),
  LiteralSegment.of('activities')!,
];

/// An activity holding one Adaptive Card with these further [cardFields].
ObjectPart<K> _activity<K extends MessageKind>(
  Map<String, MessageField<K>> cardFields,
) => _object({
  'type': _fixed('message'),
  'attachments': ListPart([
    _object({
      'contentType': _fixed('application/vnd.microsoft.card.adaptive'),
      'content': _object({
        r'$schema': _fixed(
          'http://adaptivecards.io/schemas/adaptive-card.json',
        ),
        'type': _fixed('AdaptiveCard'),
        'version': _fixed('1.5'),
        ...cardFields,
      }),
    }),
  ]),
});

ObjectPart<K> _object<K extends MessageKind>(
  Map<String, MessageField<K>> fields,
) => ObjectPart.of(fields)!; // its keys are this file's

FixedPart<K> _fixed<K extends MessageKind>(Object value) =>
    FixedPart(JsonValue.parse(value));

/// What the action does, the action itself, then the agent's reason, each
/// under its heading.
List<ListEntry<K>> _whatACardIsAbout<K extends ACardKind>(
  ({String whatItDoes, String change, String why}) headings,
) => [
  _heading(headings.whatItDoes),
  EachField(CardFields.whatItDoes, _labelAndBoxedValue()),
  _heading(headings.change),
  EachField(CardFields.change, _labelAndBoxedValue()),
  _heading(headings.why),
  _textRuns([_run(WhyPart(_cardText(maxLength: 4000)))]),
];

ObjectPart<K> _heading<K extends ACardKind>(String text) => _object({
  'type': _fixed('TextBlock'),
  'text': _fixed(text),
  'weight': _fixed('Bolder'),
  'size': _fixed('Medium'),
  'wrap': _fixed(true),
});

/// A field's label, then its value in a box of its own.
List<ListEntry<InACardField>> _labelAndBoxedValue() => [
  _object({
    'type': _fixed('TextBlock'),
    'text': const FieldLabelPart(),
    'weight': _fixed('Bolder'),
    'wrap': _fixed(true),
  }),
  _object({
    'type': _fixed('Container'),
    'style': _fixed('emphasis'),
    'items': ListPart([
      _textRuns([
        // Phones take a paragraph's direction from its first letter, which
        // the agent may have chosen.
        _run(_fixed(teamsLeftToRightMark)),
        _run(
          FieldValuePart(_cardText(maxLength: teamsMessageByteCap)),
          monospace: true,
        ),
      ]),
    ]),
  }),
];

ObjectPart<K> _textRuns<K extends MessageKind>(List<ObjectPart<K>> runs) =>
    _object({'type': _fixed('RichTextBlock'), 'inlines': ListPart(runs)});

/// [text] as a TextRun, which reads no markdown on most clients.
ObjectPart<K> _run<K extends MessageKind>(
  MessagePart<K> text, {
  bool monospace = false,
}) => _object({
  'type': _fixed('TextRun'),
  'text': text,
  if (monospace) 'fontType': _fixed('Monospace'),
});

/// A button whose press the relay reads as [verb], carrying [button]'s
/// secret.
ObjectPart<InACard> _verdictButton(
  String title,
  CardActionVerb verb,
  CardButton button,
) => _object({
  'type': _fixed('Action.Execute'),
  'title': _fixed(title),
  'verb': _fixed(verb.asSent),
  'data': _object({teamsCardSecretField: CardSecretPart(button)}),
  ..._sendsItsDataAlone(),
});

/// What keeps an input elsewhere in the card from changing what a press
/// sends, or from holding it up until it is filled in.
Map<String, FixedPart<K>> _sendsItsDataAlone<K extends MessageKind>() => {
  'associatedInputs': _fixed('none'),
};

final _shownAsWritten = EscapeTableName.parse('shownAsWritten')!;

CardTextStyle _cardText({required int maxLength}) => CardTextStyle.of(
  _shownAsWritten,
  maxLength: maxLength,
  wrapEvery: teamsApprovalWrapEvery,
)!; // both are over 0

/// What keeps a client from showing a text as anything but what it is.
///
/// A TextRun should read no markup, but Microsoft's renderers do: the iOS one
/// reads markdown, iOS and Android decode `&lt;` and its kind, and every one
/// shows `{{DATE(...)}}` as a date. A [placeToWrap] after each character that
/// can open markup stops it from being read as such. It draws as nothing and
/// moves no right-to-left word. A card's text can't hold one of its own.
final _showsAsWritten = EscapeTable.of({
  for (final symbol in _symbols.split('')) symbol: '$symbol$placeToWrap',
  // The iOS renderer reads `*` as markdown whatever is beside it.
  '*': '∗$placeToWrap',
  '∗': '⟨U+2217⟩',
  // No client drops a no-break space, from a run or at the edge of a line.
  ' ': '\u00a0$placeToWrap',
  // So a line end can be seen, and a typed sign for one told apart.
  '\n': '↵\n',
  '↵': '⟨U+21B5⟩',
})!; // each key is one character

/// ASCII's punctuation and symbols but `*`, any of which markdown may read.
const _symbols = r'''!"#$%&'()+,-./:;<=>?@[\]^_`{|}~''';
