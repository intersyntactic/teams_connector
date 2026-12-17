/// The keys Microsoft signs Teams deliveries with, read from the JSON Web Key
/// Set that the Bot Connector's OpenID document points at
/// (`https://login.botframework.com/v1/.well-known/keys`).
///
/// They are PUBLIC keys, so the gate holds nothing a leak would hurt, only
/// the bot's app id, which is printed in the app's own manifest. Fetching
/// the set is a separate program's (bin/fetch_teams_keys.dart), so the gate
/// that reads it stays pure and the relay makes no outbound request.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:checked_json/checked_json.dart';
import 'package:pointycastle/asymmetric/api.dart';

/// The channel id a Teams activity carries, and the endorsement a key needs
/// to sign one.
const teamsChannelId = 'msteams';

/// Whether [k], one JWK, is an RSA key for signatures: the only kind the
/// gate checks a token against.
bool isRsaSigningKey(JsonObject k) =>
    // wire-ok: a JWK's kty and use, each checked against the one we accept.
    k.stringOrNull('kty') == 'RSA' && (k.stringOrNull('use') ?? 'sig') == 'sig';

/// One signing key, and the channels it is endorsed for.
final class BotFrameworkKey {
  const BotFrameworkKey(this.key, this.endorsements);

  final RSAPublicKey key;

  /// Channel ids (`msteams`, ...) this key may sign for. A token for a Teams
  /// activity signed by a key not endorsed for `msteams` is refused: the
  /// endorsement is what makes the activity's `channelId` trustworthy.
  final Set<String> endorsements;
}

/// The key set, by key id.
final class BotFrameworkKeys {
  BotFrameworkKeys._(this._byId);

  final Map<String, BotFrameworkKey> _byId;

  /// The key a token's header names, or null when the set has none by that
  /// id: a key rotated out, or a token from somewhere else.
  BotFrameworkKey? byId(String kid) => _byId[kid];

  /// Whether any key in the set may sign for Teams ([teamsChannelId]).
  bool get hasKeyEndorsedForTeams =>
      _byId.values.any((k) => k.endorsements.contains(teamsChannelId));

  /// The RSA signing keys in [jwks], a decoded `{"keys": [...]}` document.
  ///
  /// A key of another type or use is passed over rather than refused, so a
  /// set Microsoft extends with, say, an EC key still yields its RSA keys. A
  /// malformed RSA key is a [JsonFieldException]: half a key set is a fault
  /// to see, not one to route around. So are two RSA keys with one `kid`,
  /// since which of them signed a token could not be told.
  static BotFrameworkKeys parse(JsonObject jwks) {
    final byId = <String, BotFrameworkKey>{};
    for (final k in jwks.objects('keys')) {
      if (!isRsaSigningKey(k)) continue;
      final kid = k.string('kid');
      if (byId.containsKey(kid)) {
        throw JsonFieldException.at(
          k.path.named('kid'),
          const WantedPhrase('a kid no other key has'),
        );
      }
      byId[kid] = BotFrameworkKey(
        RSAPublicKey(
          _unsigned(k.string('n'), k.path.named('n')),
          _unsigned(k.string('e'), k.path.named('e')),
        ),
        (k.stringsOrNull('endorsements') ?? const []).toSet(),
      );
    }
    return BotFrameworkKeys._(byId);
  }
}

/// The base64url [text] read at [at] as an unsigned big-endian integer,
/// the way a JWK writes an RSA modulus and exponent.
BigInt _unsigned(String text, FieldPath at) {
  final Uint8List bytes;
  try {
    bytes = base64Url.decode(base64Url.normalize(text));
  } on FormatException {
    throw JsonFieldException.at(at, const WantedPhrase('base64url'));
  }
  if (bytes.isEmpty) {
    throw JsonFieldException.at(at, const WantedPhrase('a non-empty integer'));
  }
  return bytes.fold(BigInt.zero, (n, b) => (n << 8) | BigInt.from(b));
}
