/// A Teams message as a [ProposedRequest]: described for a web driver to send, not
/// sent. The module names where the message goes and what it carries; the
/// airlock decides the request and the driver signs it with [Account]'s
/// token, so no secret is needed here.
library;

import 'dart:convert';

import 'package:is_web_request_vocabulary/is_web_request_vocabulary.dart'
    show ChangingMethod, ContentType, ProposedRequest, TextRequestBody;
import 'package:is_account_vocabulary/is_account_vocabulary.dart' show Account;
import 'package:is_web_address_vocabulary/is_web_address_vocabulary.dart'
    show WebPath;

import 'package:is_teams_vocabulary/is_teams_vocabulary.dart'
    show teamsConversationOrigin, teamsConversationPathPrefix;

import 'teams_post.dart';

/// [post] as a request: a new message, or one under
/// [TeamsPost.replyToId]. The driver's `Sent.created` is the new message's
/// id.
ProposedRequest teamsPostRequest(TeamsPost post, Account account) => _request(
  ChangingMethod.post,
  post.serviceUrl,
  post.conversation,
  post.replyToId,
  post.activity,
  account,
);

/// Replaces the bot's own message [activityId] with [activity]: how a card
/// changes after someone presses a button on it. Teams lets a bot edit only
/// its own messages.
ProposedRequest teamsUpdateRequest({
  required Uri serviceUrl,
  required String conversation,
  required String activityId,
  required Map<String, Object?> activity,
  required Account account,
}) => _request(ChangingMethod.put, serviceUrl, conversation, activityId, {
  ...activity,
  'id': activityId,
}, account);

/// Refuses a service URL [teamsConversationOrigin] has no site for.
ProposedRequest _request(
  ChangingMethod method,
  Uri serviceUrl,
  String conversation,
  String? activityId,
  Map<String, Object?> activity,
  Account account,
) {
  final origin = teamsConversationOrigin(serviceUrl);
  if (origin == null) {
    throw ArgumentError.value(serviceUrl, 'serviceUrl', 'is not an https site');
  }
  final prefix = teamsConversationPathPrefix(serviceUrl, conversation);
  final path = prefix == null
      ? null
      : WebPath.parse(
          '${prefix.value}activities'
          '${activityId == null ? '' : '/${Uri.encodeComponent(activityId)}'}',
        );
  if (path == null) {
    throw ArgumentError.value(conversation, 'conversation', 'leaves the site');
  }
  return ProposedRequest.change(
    origin,
    method: method,
    path: path,
    account: account,
    body:
        TextRequestBody.of(jsonEncode(activity), ContentType.json) ??
        (throw ArgumentError.value(
          'activity',
          'activity',
          'holds a noncharacter, which JSON text can\'t carry',
        )),
  );
}
