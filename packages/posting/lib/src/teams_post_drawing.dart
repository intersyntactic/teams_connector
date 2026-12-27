/// The Teams drawing of a post: how a post shows in a Teams conversation,
/// going out.
///
/// A post is drawn as an Adaptive Card per message, its text in it, and at
/// the bottom of the last a footer saying the turn and how full the
/// model's context is, with "Close trajectory" in the card's menu. A post
/// too long for one message is split across several, in order. One that
/// needs more than [teamsPostMaxMessages] is refused, never cut off.
///
/// [drawTeamsPost] answers a granted post with the bodies it draws, which
/// the flight director checks against [TeamsPostShape] before sending.
library;

import 'dart:convert';

import 'package:checked_json/checked_json.dart' show JsonObject;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show
        AnswerToPostGrant,
        ApprovalCardContent,
        ApprovedText,
        CardButton,
        CardSecretNode,
        DrawnPost,
        EscapeTableName,
        PostContent,
        PostEndpoint,
        PostShape,
        RefusedToDraw,
        TextSource,
        WhyNotDrawn,
        textSlotSources;
import 'package:is_model_vocabulary/is_model_vocabulary.dart' show ModelUsage;
import 'package:is_node_vocabulary/is_node_vocabulary.dart'
    show EntryId, TrajectoryId;
import 'package:is_teams_vocabulary/is_teams_vocabulary.dart'
    show
        CardActionVerb,
        TeamsPostShape,
        teamsApprovalChangeTable,
        teamsApprovalHeadings,
        teamsApprovalMaxLengths,
        teamsApprovalWordsTable,
        teamsCardSecretField,
        teamsMessageByteCap,
        teamsPostMaxMessages;

import 'fitting_runs.dart';
import 'teams_post_markdown.dart';

/// The bodies of the Bot Connector requests that post [content] to [to]
/// under [shape], for the post granted at [post] in [trajectory]; or a
/// refusal when [shape] is none of [TeamsPostShape]'s or doesn't admit
/// [to] (`unknownShape`), or the post needs more than
/// [teamsPostMaxMessages] messages or a piece that no message can hold
/// (`tooLong`). Never throws.
///
/// An approval card's three texts are drawn only under
/// [TeamsPostShape.approvalCard], each whole and in one message, or refused
/// `tooLong` when one passes its limit in [teamsApprovalMaxLengths].
///
/// The text and the footer are each of [textSlotSources], the strings the
/// check holds every text slot against, so each text a card holds is a
/// run of one of them.
AnswerToPostGrant drawTeamsPost({
  required TrajectoryId trajectory,
  required EntryId post,
  required PostShape shape,
  required PostEndpoint to,
  required ApprovedText content,
}) {
  RefusedToDraw refused(WhyNotDrawn why) =>
      RefusedToDraw(trajectory: trajectory, post: post, why: why);

  final drawnAs = TeamsPostShape.of(shape);
  if (drawnAs == null ||
      to.platform != shape.platform ||
      !shape.admitsPins(to.pinMap)) {
    return refused(WhyNotDrawn.unknownShape);
  }
  final List<Map<String, Object?>>? messages;
  switch ((drawnAs, content)) {
    case (TeamsPostShape.linksLive, PostContent()):
      // This shape joins no footer to the text, so the text and the footer
      // are sources of their own, in that order.
      final [text, ...footer] = textSlotSources(
        shape,
        content,
        TextSource.post,
      )!; // a post always has a post's text
      messages = teamsPostMessages(
        text,
        trajectory: trajectory,
        footer: footer.firstOrNull,
      );
    case (TeamsPostShape.approvalCard, final ApprovalCardContent card):
      messages = _approvalCard(shape, card);
    case (TeamsPostShape.linksLive, ApprovalCardContent()) ||
        (TeamsPostShape.approvalCard, PostContent()):
      return refused(WhyNotDrawn.unknownShape);
  }
  if (messages == null) return refused(WhyNotDrawn.tooLong);
  return DrawnPost.of(
    trajectory: trajectory,
    post: post,
    bodies: [for (final message in messages) JsonObject.of(message)],
  )!; // each drawing holds at least one message
}

/// [content] as [TeamsPostShape.approvalCard]'s one message, or null when a
/// text is longer than its slot.
List<Map<String, Object?>>? _approvalCard(
  PostShape shape,
  ApprovalCardContent content,
) {
  String? shown(TextSource source, String table, int maxLength) {
    final text = shape.escapeTables[EscapeTableName.parse(table)!]!
        .escape(textSlotSources(shape, content, source)!.single)
        .text; // the card's shape holds both tables, and a card every source
    return text.length > maxLength ? null : text;
  }

  final whatItDoes = shown(
    TextSource.whatItDoes,
    teamsApprovalWordsTable,
    teamsApprovalMaxLengths.whatItDoes,
  );
  final change = shown(
    TextSource.change,
    teamsApprovalChangeTable,
    teamsApprovalMaxLengths.change,
  );
  final why = shown(
    TextSource.why,
    teamsApprovalWordsTable,
    teamsApprovalMaxLengths.why,
  );
  if (whatItDoes == null || change == null || why == null) return null;
  return [
    _message(
      body: [
        _heading(teamsApprovalHeadings.whatItDoes),
        _plainText(whatItDoes),
        _heading(teamsApprovalHeadings.change),
        _plainText(change, monospace: true),
        {
          'type': 'Container',
          'style': 'emphasis',
          'items': [_heading(teamsApprovalHeadings.why), _plainText(why)],
        },
      ],
      actions: [
        for (final (title, verb, button) in [
          ('Approve', CardActionVerb.approve, CardButton.approve),
          ('Refuse', CardActionVerb.notYet, CardButton.refuse),
        ])
          {
            'type': 'Action.Execute',
            'title': title,
            'verb': verb.asSent,
            // A mark, which the grant fills in with the button's secret.
            'data': {teamsCardSecretField: CardSecretNode(button).mark},
          },
      ],
    ),
  ];
}

Map<String, Object?> _heading(String text) => {
  'type': 'TextBlock',
  'text': text,
  'weight': 'Bolder',
  'wrap': true,
};

/// [text] as a TextRun, which reads no markdown.
Map<String, Object?> _plainText(String text, {bool monospace = false}) => {
  'type': 'RichTextBlock',
  'inlines': [
    {'type': 'TextRun', 'text': text, if (monospace) 'fontType': 'Monospace'},
  ],
};

/// The post [text] drawn for Teams: the messages it shows as, in posting
/// order, each [byteCap] or less once encoded, the last carrying [footer]
/// and the menu that closes [trajectory]. Always at least one; null when
/// it would take more than [maxMessages], or a piece won't fit a message
/// however it is cut, such as beside a footer too big for one. Pure: the
/// same inputs draw the same bytes.
List<Map<String, Object?>>? teamsPostMessages(
  String text, {
  required TrajectoryId trajectory,
  String? footer,
  int byteCap = teamsMessageByteCap,
  int maxMessages = teamsPostMaxMessages,
}) {
  if (maxMessages < 1) return null;
  bool fitsAsLast(List<PostMarkdownBlock> body) => _encodesWithin(
    _activity(body, closes: trajectory, footer: footer),
    byteCap,
  );
  // Every message is weighed as the last would be, footer and all, so one
  // that fits stays fitting wherever it lands, the last place included.
  bool fits(PostMarkdownBlock block) => fitsAsLast([block]);
  // Pieces are cut only as messages need them, so a post past maxMessages
  // costs about what maxMessages of it do.
  final unread = postMarkdownBlocks(text)
      .expand((block) => fits(block) ? [block] : block.splitToFit(fits))
      .iterator;
  final pieces = <PostMarkdownBlock>[];
  bool cutAtLeast(int count) {
    while (pieces.length < count && unread.moveNext()) {
      pieces.add(unread.current);
    }
    return pieces.length >= count;
  }

  final messages = <List<PostMarkdownBlock>>[];
  var start = 0;
  while (cutAtLeast(start + 1)) {
    if (messages.length == maxMessages) return null;
    final from = start;
    final end = endOfLongestRunThatFits(
      from,
      (end) => cutAtLeast(end) && fitsAsLast(pieces.sublist(from, end)),
    );
    // The first piece of a message is in it whether it fits or not: one
    // that doesn't is a piece no message can hold.
    if (end == from + 1 && !fits(pieces[from])) return null;
    messages.add(pieces.sublist(from, end));
    start = end;
  }
  if (messages.isEmpty) messages.add(const []);
  final drawn = [
    for (var i = 0; i < messages.length; i++)
      i == messages.length - 1
          ? _activity(messages[i], closes: trajectory, footer: footer)
          : _activity(messages[i], closes: null, footer: null),
  ];
  // Only a footer alone too big for a message reaches here unfitting.
  return drawn.every((m) => _encodesWithin(m, byteCap)) ? drawn : null;
}

/// The footer under a post: `3.7 · context 152k of 200k (76%)`, with each
/// part only when given, or null when none is. [turn] and [step] are as
/// shown, and together read `turn.step`; either alone is named, `turn 3` or
/// `step 7`. A turn is a person's message through to the agent's final post; a step
/// is one model call within that turn and what it caused.
String? postFooter({
  int? turn,
  int? step,
  int? contextTokens,
  int? contextWindow,
}) {
  final parts = [
    ?switch ((turn, step)) {
      (final t?, final s?) => '$t.$s',
      (final t?, null) => 'turn $t',
      (null, final s?) => 'step $s',
      (null, null) => null,
    },
    if (contextTokens != null) contextFooterOf(contextTokens, contextWindow),
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}

/// How full the model's context is after the call [usage] reports, such as
/// `context 152k of 200k (76%)`, or `context 152k` when the model's window
/// isn't known. Rounded up, never down: it is a warning.
String contextFooter(ModelUsage usage) =>
    contextFooterOf(usage.context, usage.contextWindow);

/// [used] tokens of a [window], as [contextFooter] says it.
String contextFooterOf(int used, int? window) {
  if (window == null || window <= 0) return 'context ${tokenCount(used)}';
  final percent = (used * 100 + window - 1) ~/ window;
  return 'context ${tokenCount(used)} of ${tokenCount(window)} ($percent%)';
}

/// [tokens] in thousands below a million and millions above, rounded up:
/// `152k`, `1.1M`, `2M`.
String tokenCount(int tokens) {
  final thousands = (tokens + 999) ~/ 1000;
  if (thousands < 1000) return '${thousands}k';
  final tenthsOfMillions = (tokens + 99999) ~/ 100000;
  final whole = tenthsOfMillions ~/ 10;
  final tenth = tenthsOfMillions % 10;
  return tenth == 0 ? '${whole}M' : '$whole.${tenth}M';
}

/// [text] in parts that each [fits], in order, which joined back with what
/// was cut between them give [text] again. Cut at a blank line where one
/// does, else at a line break, else between characters, never inside one.
/// One part when [text] fits whole, empty or not. Throws an
/// [ArgumentError] when a part would have to be less than one character.
List<String> splitToFit(String text, bool Function(String part) fits) =>
    splitTextToFitLazily(text, fits).toList();

/// Whether [json] encodes to [byteCap] bytes of UTF-8 or fewer, the same
/// bytes `utf8.encode(jsonEncode(json))` gives. Encoding stops at the first
/// chunk past [byteCap], so refusing a card far too big costs no more than
/// refusing one just too big.
bool _encodesWithin(Object? json, int byteCap) {
  final encoding = JsonUtf8Encoder().startChunkedConversion(
    _ByteCounter(byteCap),
  );
  try {
    encoding
      ..add(json)
      ..close();
  } on _PastByteCap {
    return false;
  }
  return true;
}

/// Counts the bytes it is given, and throws [_PastByteCap] once they pass
/// [byteCap].
final class _ByteCounter implements Sink<List<int>> {
  _ByteCounter(this.byteCap);

  final int byteCap;
  var _count = 0;

  @override
  void add(List<int> chunk) {
    _count += chunk.length;
    if (_count > byteCap) throw const _PastByteCap();
  }

  @override
  void close() {}
}

/// Thrown by [_ByteCounter] to stop an encoding that has passed its cap.
final class _PastByteCap implements Exception {
  const _PastByteCap();
}

/// One message of a post: [blocks], then the [footer] when there is one. A
/// post's last message [closes] its trajectory: "Close trajectory" as a
/// secondary action, which Teams draws in the card's overflow menu rather
/// than as a button, its data naming the trajectory. A press is read as
/// [CardActionVerb.close].
Map<String, Object?> _activity(
  List<PostMarkdownBlock> blocks, {
  required TrajectoryId? closes,
  required String? footer,
}) => _message(
  body: [
    for (final block in blocks) block.cardElement,
    if (footer != null)
      {'type': 'TextBlock', 'text': footer, 'wrap': true, 'isSubtle': true},
  ],
  actions: closes == null
      ? null
      : [
          {
            'type': 'Action.Execute',
            'title': 'Close trajectory',
            'verb': CardActionVerb.close.asSent,
            'data': {'trajectory': closes.hex},
            'mode': 'secondary',
          },
        ],
);

/// An activity holding one Adaptive Card 1.5, the version that rendered in
/// every tenant tried.
Map<String, Object?> _message({
  required List<Map<String, Object?>> body,
  required List<Map<String, Object?>>? actions,
}) => {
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
