/// What Teams' relay and posting must agree on.
///
/// - Teams' ids ([TeamsMessageRef], [TeamsUserId], [EntraObjectId],
///   [BotAppId]).
/// - [teamsPlatform] and [teamsPostEndpoint]: where a post to a Teams
///   conversation goes, as the relay records it.
/// - [TeamsPostShape]: how a post to Teams looks, as data the flight
///   director checks each drawn body against, with
///   [teamsPostReadingRule] for the Bot Connector's answer.
/// - [TeamsCodeLanguage]: the languages a card's CodeBlock highlights.
/// - [CardActionVerb]: the verbs a card sends, which posting writes and the
///   relay reads back.
library;

export 'src/card_action_verb.dart';
export 'src/hidden_characters.dart' show hiddenCharacterRanges;
export 'src/teams_code_language.dart';
export 'src/teams_ids.dart';
export 'src/teams_post_endpoint.dart';
export 'src/teams_post_shape.dart';
