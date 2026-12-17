/// The Teams drawing of a post: how a post shows in a Teams conversation,
/// going out.
///
/// A post is drawn as an Adaptive Card per message, its text in it, and at
/// the bottom a footer saying the turn and how full the model's context is,
/// with "Close trajectory" in the card's menu. A post too long for one
/// message is split across several, in order, and only the last carries
/// the footer, the menu and any note that the post was cut off.
///
/// This package is the one place these bytes are made: [drawTeamsPost]
/// draws them, and `TeamsPostRequests` turns them into the requests that
/// post them, to the conversation's post endpoint as the logbook recorded
/// it.
library;

import 'dart:convert';

import 'package:is_model_vocabulary/is_model_vocabulary.dart'
    show CutOffModelOutput, ModelOutput, ModelUsage;
import 'package:is_node_vocabulary/is_node_vocabulary.dart' show TrajectoryId;

import 'fitting_runs.dart';

import 'package:is_teams_vocabulary/is_teams_vocabulary.dart'
    show CardActionVerb;

import 'teams_post_markdown.dart';

/// The most a message may weigh, encoded, by Microsoft's docs: about 28 KB.
/// Not yet measured against Teams.
const teamsMessageByteCap = 28000;

/// The most messages one post goes out as. Past it the post is cut off at
/// the last message, which says so: each message is up to
/// [teamsMessageByteCap], and every byte sent is kept in the logbook too.
const teamsPostMaxMessages = 10;

/// [output], the model's, as the Teams messages it goes out as, in posting order, each
/// [teamsMessageByteCap] or less once encoded, at most
/// [teamsPostMaxMessages], the last closing [trajectory]. Always at least
/// one.
List<Map<String, Object?>> teamsPostActivities(
  ModelOutput output, {
  required TrajectoryId trajectory,
  int byteCap = teamsMessageByteCap,
}) => drawTeamsPost(
  output.text,
  trajectory: trajectory,
  footer: switch (output.usage) {
    final usage? => contextFooter(usage),
    null => null,
  },
  cutOff: output is CutOffModelOutput,
  byteCap: byteCap,
  maxMessages: teamsPostMaxMessages,
);

/// The post [text] drawn for Teams: the messages it shows as, in posting
/// order, each [byteCap] or less once encoded, the last carrying [footer],
/// the menu that closes [trajectory] and, when [cutOff] or when it takes
/// more than [maxMessages], a note that it was cut off. Always at least
/// one. Pure: the same inputs draw the same bytes.
///
/// Throws an [ArgumentError] when [maxMessages] is below one, or when
/// [byteCap] can't hold the card with [footer] and a piece cut down to one
/// character, in the part of the post it cuts: the messages drawn and a
/// little past the last of them, which a post cut off never goes beyond.
List<Map<String, Object?>> drawTeamsPost(
  String text, {
  required TrajectoryId trajectory,
  String? footer,
  bool cutOff = false,
  int byteCap = teamsMessageByteCap,
  int? maxMessages,
}) {
  if (maxMessages != null && maxMessages < 1) {
    throw ArgumentError.value(maxMessages, 'maxMessages', 'is below one');
  }
  bool fitsAsLast(List<PostMarkdownBlock> body, {required bool cut}) =>
      _encodesWithin(
        _activity(body, closes: trajectory, cutOff: cut, footer: footer),
        byteCap,
      );
  // Every message is weighed as the last would be, footer and all, and with
  // the cut-off note whenever the post could be cut, so one that fits
  // stays fitting wherever it lands, the last place included.
  final weighCut = cutOff || maxMessages != null;
  bool fits(PostMarkdownBlock block) => fitsAsLast([block], cut: weighCut);
  // Pieces are cut only as messages need them, so of a long post past
  // maxMessages only the few pieces that end the last message are cut.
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
  var cut = cutOff;
  var start = 0;
  while (cutAtLeast(start + 1)) {
    // A piece left over once maxMessages are full is a message too many.
    if (maxMessages != null && messages.length == maxMessages) {
      cut = true;
      break;
    }
    final from = start;
    final end = endOfLongestRunThatFits(
      from,
      (end) =>
          cutAtLeast(end) &&
          fitsAsLast(pieces.sublist(from, end), cut: weighCut),
    );
    messages.add(pieces.sublist(from, end));
    start = end;
  }
  if (messages.isEmpty) messages.add(const []);
  return [
    for (var i = 0; i < messages.length; i++)
      i == messages.length - 1
          ? _activity(
              messages[i],
              closes: trajectory,
              cutOff: cut,
              footer: footer,
            )
          : _activity(messages[i], closes: null, cutOff: false, footer: null),
  ];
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

/// One message: an Adaptive Card 1.5, the shape that rendered in every
/// tenant tried, holding [blocks], then the cut-off note and the [footer]
/// when there are any. A post's last message [closes] its trajectory:
/// "Close trajectory" as a secondary action, which Teams draws in the
/// card's overflow menu rather than as a button, its data naming the
/// trajectory. A press is read as [CardActionVerb.close].
Map<String, Object?> _activity(
  List<PostMarkdownBlock> blocks, {
  required TrajectoryId? closes,
  required bool cutOff,
  required String? footer,
}) => {
  'type': 'message',
  'attachments': [
    {
      'contentType': 'application/vnd.microsoft.card.adaptive',
      'content': {
        r'$schema': 'http://adaptivecards.io/schemas/adaptive-card.json',
        'type': 'AdaptiveCard',
        'version': '1.5',
        'body': [
          for (final block in blocks) block.cardElement,
          if (cutOff)
            {
              'type': 'TextBlock',
              'text': '(reply cut off)',
              'wrap': true,
              'isSubtle': true,
            },
          if (footer != null)
            {
              'type': 'TextBlock',
              'text': footer,
              'wrap': true,
              'isSubtle': true,
            },
        ],
        if (closes != null)
          'actions': [
            {
              'type': 'Action.Execute',
              'title': 'Close trajectory',
              'verb': CardActionVerb.close.asSent,
              'data': {'trajectory': closes.hex},
              'mode': 'secondary',
            },
          ],
      },
    },
  ],
};
