/// Where a post to a Teams conversation goes: the Bot Connector's
/// `{serviceUrl}v3/conversations/{conversation}/activities`, with the
/// service URL's own path, the region (`/au/`, `/amer/`), in front. The
/// relay records the endpoint when it reads an event; the flight director
/// fills the shape's address in from it.
library;

import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show PinName, PlatformName, PostEndpoint;

/// Teams, as a platform is named in addresses, endpoints and shapes.
final teamsPlatform = PlatformName.parse('teams')!;

/// The pin naming the Bot Connector a conversation is reached through: the
/// activity's `serviceUrl`, as an address prefix ending in `/`.
final teamsServiceUrlPin = PinName.parse('serviceUrl')!;

/// The pin naming the conversation: the activity's `conversation.id`, sent
/// as one percent-encoded path segment.
final teamsConversationPin = PinName.parse('conversation')!;

/// Where a post to [conversation] on [serviceUrl] goes. Null unless
/// [serviceUrl] is https with no query, fragment or user info: a token
/// travels with every post, and never in the clear. Its path gets a
/// closing `/` when it has none, as Teams sends it both ways.
PostEndpoint? teamsPostEndpoint(Uri serviceUrl, String conversation) {
  // wire-ok: a URI scheme, checked against the one we accept.
  if (serviceUrl.scheme != 'https' ||
      serviceUrl.host.isEmpty ||
      serviceUrl.hasQuery ||
      serviceUrl.hasFragment ||
      serviceUrl.userInfo.isNotEmpty ||
      conversation.isEmpty) {
    return null;
  }
  final path = serviceUrl.path.endsWith('/')
      ? serviceUrl.path
      : '${serviceUrl.path}/';
  final base = Uri(
    scheme: 'https',
    host: serviceUrl.host,
    port: serviceUrl.port,
    path: path,
  ).toString();
  return PostEndpoint.of(teamsPlatform, {
    teamsServiceUrlPin: base,
    teamsConversationPin: conversation,
  });
}
