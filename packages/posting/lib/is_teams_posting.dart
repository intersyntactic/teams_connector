/// Teams posting: the way out to people in Teams.
///
/// [drawTeamsPost] answers a granted post with the Bot Connector bodies it
/// is sent as, drawn as Teams messages and cards, or a refusal. The flight
/// director checks each body against the post's [TeamsPostShape] before
/// anything is sent. Posting holds no bot secret, names no address and
/// sends nothing itself.
library;

import 'package:is_teams_vocabulary/is_teams_vocabulary.dart'
    show TeamsPostShape;

export 'src/teams_post_drawing.dart';
