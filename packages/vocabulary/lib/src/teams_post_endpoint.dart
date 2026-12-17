/// Where a request to a Teams conversation goes: the Bot Connector's paths,
/// `{serviceUrl}/v3/conversations/{conversation}/…`, with the service URL's
/// own path, the region (`/au/`, `/amer/`), in front. The relay records the
/// post endpoint when it reads an event; posting builds its requests under it.
library;

import 'package:is_web_address_vocabulary/is_web_address_vocabulary.dart'
    show AddressPrefix, Origin, PathPrefix;

/// The path every request to [conversation] on [serviceUrl] starts with:
/// the service URL's region, then `/v3/conversations/<conversation>/`.
///
/// A conversation id can be spelled in a path two ways (`19:…` and
/// `19%3A…`); [PathPrefix.covers] takes either, and the requests built here
/// and the post endpoint recorded for the conversation both spell it this
/// one way: the id percent-encoded, escapes in upper case. Null when the id
/// would lead the path off the site.
PathPrefix? teamsConversationPathPrefix(Uri serviceUrl, String conversation) {
  final region = serviceUrl.path.endsWith('/')
      ? serviceUrl.path.substring(0, serviceUrl.path.length - 1)
      : serviceUrl.path;
  return PathPrefix.parse(
    '$region/v3/conversations/${Uri.encodeComponent(conversation)}/',
  );
}

/// Where a post to [conversation] on [serviceUrl] goes: its origin and path
/// prefix, worked out once, when the event is read, and recorded. Null
/// unless both are: an https site and a path that stays on it.
AddressPrefix? teamsPostEndpoint(Uri serviceUrl, String conversation) {
  final origin = teamsConversationOrigin(serviceUrl);
  final prefix = teamsConversationPathPrefix(serviceUrl, conversation);
  return origin == null || prefix == null
      ? null
      : AddressPrefix.of(origin, prefix);
}

/// The site every request to a conversation on [serviceUrl] goes to. Null
/// unless it is an https site: the driver adds the token to the request,
/// and it must never travel in the clear.
Origin? teamsConversationOrigin(Uri serviceUrl) {
  // wire-ok: a URI scheme, checked against the one we accept.
  if (serviceUrl.scheme != 'https') return null;
  return Origin.parse(
    Uri(
      scheme: serviceUrl.scheme,
      host: serviceUrl.host,
      port: serviceUrl.port,
    ).toString(),
  );
}
