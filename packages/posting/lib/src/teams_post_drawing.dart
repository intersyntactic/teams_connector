/// The Teams drawing of a post: what goes in each message's card, going out.
///
/// A post is drawn as an Adaptive Card per message, its text in it, and at
/// the bottom of the last a footer saying the turn and how full the
/// model's context is. A post too long for one message is split across
/// several, in order. One that needs more than its layout allows is refused,
/// never cut off.
///
/// [drawTeamsPost] answers a drawing request with the elements of each card's
/// body and nothing else. Our side writes the messages around them, "Close
/// trajectory" included, from the signed-off layout.
library;

import 'dart:convert';

import 'package:checked_json/checked_json.dart' show JsonValue;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show
        AnswerToDrawingRequest,
        DrawnPost,
        MessageContents,
        OrdinaryPostShape,
        PinnedBase,
        PostAsWebRequests,
        PostContent,
        PostEndpoint,
        PostText,
        RefusedToDraw,
        TooLong,
        TooManyMessages,
        UnknownShape,
        WhyNotDrawn,
        withLineFeeds;
import 'package:is_model_vocabulary/is_model_vocabulary.dart' show ModelUsage;
import 'package:is_node_vocabulary/is_node_vocabulary.dart'
    show EntryId, TrajectoryId;
import 'package:is_teams_vocabulary/is_teams_vocabulary.dart'
    show
        TeamsBotConnectorAddress,
        teamsCardBodyPlace,
        teamsMessageByteCap,
        teamsOrdinaryPostLayout;

import 'fitting_runs.dart';
import 'teams_post_markdown.dart';

/// What goes in each card of the messages that post [content] to [to] under
/// [shape], for the request written at [drawingRequest] in [trajectory]; or a
/// refusal: `UnknownShape` when [shape] isn't [teamsOrdinaryPostLayout] or
/// doesn't admit [to], `TooManyMessages` when the post needs more than
/// [shape] allows, and `TooLong` when the footer leaves no room for the text.
/// Never throws.
AnswerToDrawingRequest drawTeamsPost({
  required TrajectoryId trajectory,
  required EntryId drawingRequest,
  required OrdinaryPostShape shape,
  required PostEndpoint to,
  required PostContent content,
}) {
  RefusedToDraw refused(WhyNotDrawn why) => RefusedToDraw(
    trajectory: trajectory,
    drawingRequest: drawingRequest,
    why: why,
  );

  if (!_isTeamsOrdinaryPostLayout(shape)) return refused(const UnknownShape());
  // The last message is the biggest: only it has the menu.
  final around = shape.messages(
    to: to,
    trajectory: trajectory,
    contents: [_contentsOf(const [])],
  );
  if (around == null) return refused(const UnknownShape());
  final room = teamsMessageByteCap - utf8.encode(jsonEncode(around)).length + 4;
  // `+ 4`: the `[]` round the one message, and the empty body's own `[]`,
  // which each body's size counts again.

  final footer = switch (content.footer) {
    PostText(:final value) => withLineFeeds(value),
    null => null,
  };
  final footerSize = footer == null ? 0 : _sizeOf([_footerElement(footer)]);
  if (TooLong.of(length: footerSize + _leastRoomForText, most: room)
      case final tooLong?) {
    return refused(tooLong);
  }
  final bodies = teamsCardBodies(
    withLineFeeds(content.text.value),
    footer: footer,
    mostBytes: room,
  );
  if (bodies.length > shape.maxRequestsPerPost) {
    return refused(TooManyMessages.of(bodies.length)!); // more than 1
  }
  return DrawnPost.of(
    trajectory: trajectory,
    drawingRequest: drawingRequest,
    contents: [for (final body in bodies) _contentsOf(body)],
  )!; // there is always a body
}

/// The bytes a body must have left beside its footer. Any one character fits
/// in it, however it is drawn: in a code block a character goes in twice, in
/// up to twelve bytes each time.
const _leastRoomForText = 1000;

/// Whether [shape] is Teams' layout for an ordinary post, under whichever
/// address its agency signed.
bool _isTeamsOrdinaryPostLayout(OrdinaryPostShape shape) {
  if (shape.delivery case PostAsWebRequests(address: final posted)
      when posted.base is PinnedBase) {
    final address = TeamsBotConnectorAddress.ofBase(posted.base);
    return address != null && shape == teamsOrdinaryPostLayout(address);
  }
  return false;
}

MessageContents _contentsOf(List<Map<String, Object?>> body) =>
    MessageContents({teamsCardBodyPlace: JsonValue.parse(body)});

/// The post [text] as the bodies of the cards that show it, in posting order,
/// each a list of elements [mostBytes] or less once encoded, the last ending
/// with [footer]. Always at least one. Pure: the same inputs draw the same
/// bytes.
///
/// A body goes over [mostBytes] only where one character beside [footer]
/// would.
List<List<Map<String, Object?>>> teamsCardBodies(
  String text, {
  String? footer,
  required int mostBytes,
}) {
  List<Map<String, Object?>> body(
    Iterable<PostMarkdownBlock> blocks, {
    required bool isLast,
  }) => [
    for (final block in blocks) block.cardElement,
    if (footer != null && isLast) _footerElement(footer),
  ];
  // Every body is weighed as the last would be, footer and all, so one that
  // fits stays fitting wherever it lands, the last place included.
  bool fitsAsLast(List<PostMarkdownBlock> blocks) =>
      _encodesWithin(body(blocks, isLast: true), mostBytes);
  bool fits(PostMarkdownBlock block) => fitsAsLast([block]);

  final pieces = [
    for (final block in postMarkdownBlocks(text))
      if (fits(block)) block else ...block.splitToFit(fits),
  ];
  final messages = <List<PostMarkdownBlock>>[];
  var start = 0;
  while (start < pieces.length) {
    final from = start;
    final end = endOfLongestRunThatFits(
      from,
      (end) => end <= pieces.length && fitsAsLast(pieces.sublist(from, end)),
    );
    messages.add(pieces.sublist(from, end));
    start = end;
  }
  if (messages.isEmpty) messages.add(const []);
  return [
    for (final (index, blocks) in messages.indexed)
      body(blocks, isLast: index == messages.length - 1),
  ];
}

Map<String, Object?> _footerElement(String footer) => {
  'type': 'TextBlock',
  'text': footer,
  'wrap': true,
  'isSubtle': true,
};

int _sizeOf(Object? json) => utf8.encode(jsonEncode(json)).length;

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
