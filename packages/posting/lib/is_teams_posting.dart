/// Teams posting: the way out to people in Teams.
///
/// [drawTeamsPost] draws a post as Teams messages and cards, and
/// [TeamsPostRequests] turns them into the requests that post them, and
/// says what each one posted, for the airlock to grant and sign.
/// [teamsPostRequest] and [teamsUpdateRequest] describe a message as a
/// request for a web driver to sign and send. Posting holds no bot secret
/// and sends nothing itself.
library;

export 'src/teams_post.dart';
export 'src/teams_post_drawing.dart';
export 'src/teams_post_requests.dart';
export 'src/teams_requests.dart';
