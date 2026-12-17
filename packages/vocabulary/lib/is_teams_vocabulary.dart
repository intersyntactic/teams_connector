/// What Teams' relay and posting must agree on.
///
/// - Teams' ids ([TeamsMessageRef], [TeamsUserId], [EntraObjectId],
///   [BotAppId]).
/// - [teamsPostEndpoint], with [teamsConversationOrigin] and
///   [teamsConversationPathPrefix]: where a request to a Teams conversation
///   goes.
/// - [CardActionVerb]: the verbs a card sends, which posting writes and the
///   relay reads back.
library;

export 'src/card_action_verb.dart';
export 'src/teams_ids.dart';
export 'src/teams_post_endpoint.dart';
