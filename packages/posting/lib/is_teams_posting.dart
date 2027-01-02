/// Teams posting: the way out to people in Teams.
///
/// [drawTeamsPost] answers a drawing request with what goes in each message's
/// card, or a refusal. Our side writes the messages, from the layout the
/// agency signed. Posting holds no bot secret, names no address and sends
/// nothing itself.
library;

export 'src/answer_to_drawing_request.dart';
export 'src/teams_post_drawing.dart';
