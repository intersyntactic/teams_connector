/// What Teams' relay and posting must agree on.
///
/// - Teams' ids ([TeamsMessageRef], [TeamsUserId], [EntraObjectId],
///   [BotAppId]).
/// - [teamsPlatform] and [teamsPostEndpoint]: where a post to a Teams
///   conversation goes, as the relay records it.
/// - [TeamsLayout]: how each kind of message to Teams looks, as data an
///   agency signs off, under the [TeamsBotConnectorAddress] it allows.
/// - [teamsFieldsNeverAPlace]: the fields no layout may open.
/// - [TeamsCodeLanguage]: the languages a card's CodeBlock highlights.
/// - [CardActionVerb]: the verbs a card sends, which posting writes and the
///   relay reads back.
library;

export 'src/card_action_verb.dart';
export 'src/teams_bot_connector_address.dart';
export 'src/teams_code_language.dart';
export 'src/teams_fields_never_a_place.dart';
export 'src/teams_ids.dart';
export 'src/teams_layouts.dart';
export 'src/teams_post_endpoint.dart';
