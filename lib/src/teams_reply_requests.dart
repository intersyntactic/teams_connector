/// The requests that post a reply in a Teams conversation, and what each
/// one posted, for the airlock to grant, sign and send.
library;

import 'dart:convert';

import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show PostContent, PostsUnderWebAddress, WritesPostRequests;
import 'package:is_shapes/is_shapes.dart' show TrajectoryId;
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
        RequestBody;

import 'teams_reply.dart';

/// Teams' writer of reply requests: each message of the reply as
/// [drawTeamsReply] draws it, at most [teamsReplyMaxMessages], posted to the
/// Bot Connector as `POST {prefix}activities`, where the prefix is the
/// conversation's as the logbook recorded it. Pure: no sign-in, no I/O.
final class TeamsReplyRequests
    implements WritesPostRequests<PostsUnderWebAddress> {
  const TeamsReplyRequests();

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
      for (final activity in drawTeamsReply(
        content.text.value,
        trajectory: trajectory,
        footer: content.footer?.value,
        maxMessages: teamsReplyMaxMessages,
      ))
        ProposedRequest.change(
          to.prefix.origin,
          method: ChangingMethod.post,
          path: path,
          body: RequestBody(jsonEncode(activity), ContentType.json),
        ),
    ];
  }

  /// Every 4xx is Teams refusing the message, and a 2xx names the message
  /// it created as `{"id": "<the message's id>"}`.
  @override
  CreationReadingRule get readingRule => teamsPostReadingRule;
}

/// How the Bot Connector answers a post: [TeamsReplyRequests.readingRule].
final teamsPostReadingRule = CreationReadingRule.of(
  refusingStatuses: [
    for (var code = 400; code < 500; code++) RefusingStatus.parse(code)!,
  ],
  createdAt: JsonPath([JsonKey(JsonFieldName.parse('id')!)]),
)!;
