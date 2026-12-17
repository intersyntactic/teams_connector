/// The Teams conversation connector: what people say and press in
/// Microsoft Teams, taken in as nodes on a trajectory, and the way back out
/// to them.
///
/// The way in: [TeamsDeliveryCheck], the Teams check is_relay's projecting
/// `RelayServer` runs on every delivery; [teamsGate], the checks it makes
/// and the [TeamsEvent] it makes, whose projection is what is recorded;
/// the keys it checks signatures against, [BotFrameworkKeys], which the
/// relay reads with [BotFrameworkKeysFromFile] from the file the machine's
/// key fetcher writes; [teamsRecordedEvent], which reads a recorded
/// projection back into the same event, for whatever reads the logbook; and
/// [TeamsEventTranslator], which the relay runs on each delivery to
/// translate it into the docking station's terms. Translators bring things
/// in; drawings take things out. The way out: [drawTeamsPost], the Teams
/// drawing of a post, and [TeamsPostRequests], the requests that post it
/// and what each one posted, for the airlock to grant and sign; and
/// [teamsPostRequest] and [teamsUpdateRequest], which describe a message as
/// a request for a web driver to sign and send. The connector holds no bot
/// secret and sends nothing itself.
library;

export 'src/bot_framework_keys.dart';
export 'src/bot_framework_keys_file.dart';
export 'src/teams_delivery_check.dart';
export 'src/teams_event.dart';
export 'src/teams_event_translator.dart';
export 'src/teams_gate.dart';
export 'src/teams_ids.dart';
export 'src/teams_post.dart';
export 'src/teams_post_drawing.dart';
export 'src/teams_post_requests.dart';
export 'src/teams_requests.dart';
