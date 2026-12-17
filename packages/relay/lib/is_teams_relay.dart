/// Teams' relay: what people say and press in Microsoft Teams, taken in as
/// recorded events and translated into the docking station's terms.
///
/// [TeamsDeliveryCheck] is the Teams check is_relay's projecting
/// `RelayServer` runs on every delivery; [teamsGate] is the checks it makes
/// and the [TeamsEvent] it makes, whose projection is what is recorded. The
/// keys it checks signatures against, [BotFrameworkKeys], are read with
/// [BotFrameworkKeysFromFile] from the file the machine's key fetcher
/// writes. [teamsRecordedEvent] reads a recorded projection back into the
/// same event, for whatever reads the logbook, and [TeamsEventTranslator],
/// which the relay runs on each delivery, translates it.
library;

export 'src/bot_framework_keys.dart';
export 'src/bot_framework_keys_file.dart';
export 'src/teams_delivery_check.dart';
export 'src/teams_event.dart';
export 'src/teams_event_translator.dart';
export 'src/teams_gate.dart';
