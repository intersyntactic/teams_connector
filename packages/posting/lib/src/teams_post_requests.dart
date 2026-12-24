/// The requests that make a post in a Teams conversation, and what each
/// one posted, for the airlock to grant, sign and send.
library;

import 'dart:convert';

import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show PostContent, PostsUnderWebAddress, WritesPostRequests;
import 'package:is_node_vocabulary/is_node_vocabulary.dart' show TrajectoryId;
import 'package:is_web_address_vocabulary/is_web_address_vocabulary.dart'
    show WebPath;
import 'package:is_web_request_vocabulary/is_web_request_vocabulary.dart'
    show
        ChangingMethod,
        ContentType,
        CreationReadingRule,
        JsonFieldName,
        JsonKey,
        JsonPath,
        ProposedRequest,
        RefusingStatus,
        TextRequestBody;

import 'teams_post_drawing.dart';

/// Teams' writer of post requests: each message of the post as
/// [drawTeamsPost] draws it, at most [teamsPostMaxMessages], posted to the
/// Bot Connector as `POST {prefix}activities`, where the prefix is the
/// conversation's as the logbook recorded it. Pure: no account, no I/O.
final class TeamsPostRequests
    implements WritesPostRequests<PostsUnderWebAddress> {
  const TeamsPostRequests();

  @override
  List<ProposedRequest> draw(
    PostsUnderWebAddress to,
    TrajectoryId trajectory,
    PostContent content,
  ) {
    final path = WebPath.parse('${to.prefix.pathPrefix.value}activities');
    if (path == null || !to.admitsAddress(to.prefix.origin, path)) {
      throw ArgumentError.value(to, 'to', 'has no path for activities');
    }
    return [
      for (final activity in drawTeamsPost(
        content.text.value,
        trajectory: trajectory,
        footer: content.footer?.value,
        maxMessages: teamsPostMaxMessages,
      ))
        ProposedRequest.change(
          to.prefix.origin,
          method: ChangingMethod.post,
          path: path,
          body: _jsonBody(activity),
        ),
    ];
  }

  /// Every 4xx is Teams refusing the message, and a 2xx names the message
  /// it created as `{"id": "<the message's id>"}`.
  @override
  CreationReadingRule get readingRule => teamsPostReadingRule;
}

/// How the Bot Connector answers a post: [TeamsPostRequests.readingRule].
final teamsPostReadingRule = CreationReadingRule.of(
  refusingStatuses: [
    for (var code = 400; code < 500; code++) RefusingStatus.parse(code)!,
  ],
  createdAt: JsonPath([JsonKey(JsonFieldName.parse('id')!)]),
)!;

/// [activity] as a JSON body. Post text and footer are interchange text,
/// so this refuses nothing a [PostContent] can hold.
TextRequestBody _jsonBody(Map<String, Object?> activity) =>
    TextRequestBody.of(jsonEncode(activity), ContentType.json) ??
    (throw ArgumentError('the drawn activity is not interchange text'));
