/// What every test signs and sends: two RSA keys, the key set Microsoft
/// would publish for them, tokens signed the way the Bot Connector signs
/// them, and the activities Teams sends.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:checked_json/checked_json.dart';
import 'package:is_relay/is_relay.dart' show KeepsRawDeliveries;
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart'
    show RelayedEvent;
import 'package:is_teams_relay/is_teams_relay.dart';
import 'package:is_teams_vocabulary/is_teams_vocabulary.dart';
import 'package:pointycastle/api.dart';
import 'package:pointycastle/asymmetric/api.dart';
import 'package:pointycastle/digests/sha256.dart';
import 'package:pointycastle/key_generators/api.dart';
import 'package:pointycastle/key_generators/rsa_key_generator.dart';
import 'package:pointycastle/random/fortuna_random.dart';
import 'package:pointycastle/signers/rsa_signer.dart';

const appId = '00000000-0000-0000-0000-00000000b07a';
final appBot = BotAppId.parse(appId)!;

/// A second bot served from the same endpoint.
const otherAppId = '00000000-0000-0000-0000-0000000b07b2';
final otherBot = BotAppId.parse(otherAppId)!;
const tenant = 'tenant-ada';
const serviceUrl = 'https://smba.trafficmanager.net/amer/';
final now = DateTime.utc(2026, 11, 6, 10);
final nowSeconds = now.millisecondsSinceEpoch ~/ 1000;

late RSAPrivateKey teamsKey; // kid k1, endorsed for msteams
late RSAPrivateKey otherKey; // kid k2, endorsed for another channel only

/// The key set as Microsoft serves it: JSON text.
late String jwksJson;

/// [jwksJson], read.
late BotFrameworkKeys keys;

/// Makes the keys. For a `setUpAll`: 2048-bit generation takes a moment.
void setUpKeys() {
  final k1 = _keyPair(1);
  final k2 = _keyPair(2);
  teamsKey = k1.privateKey;
  otherKey = k2.privateKey;
  jwksJson = jsonEncode({
    'keys': [
      _jwk('k1', k1.publicKey, ['msteams', 'skype']),
      _jwk('k2', k2.publicKey, ['skype']),
      {'kty': 'EC', 'kid': 'ec1', 'crv': 'P-256', 'x': 'AA', 'y': 'AA'},
    ],
  });
  keys = BotFrameworkKeys.parse(JsonObject.decode(jwksJson));
}

/// A relay's keys, read from a file as the fetcher would write [jwksJson]
/// at [fetchedAt]: held in memory, never on disk.
BotFrameworkKeysFromFile keysFromFile({DateTime? fetchedAt}) {
  final contents = jsonEncode(
    botFrameworkKeysFileContents(
      jwks: JsonObject.decode(jwksJson),
      fetchedAt: fetchedAt ?? now,
    ),
  );
  return BotFrameworkKeysFromFile(
    BotFrameworkKeysFilePath.parse('/keys.json')!,
    versionOfFile: () => (modified: now, size: contents.length),
    readFile: () => contents,
  );
}

Map<String, Object?> message({
  String id = '1730881234567',
  String text = 'Looks right to me',
}) => {
  'type': 'message',
  'id': id,
  'channelId': 'msteams',
  'serviceUrl': serviceUrl,
  'timestamp': '2026-11-06T10:00:00.000Z',
  'from': {
    'id': '29:1ada',
    'aadObjectId': 'ada00000-0000-4000-8000-000000000001',
    'name': 'Ada',
  },
  'recipient': {'id': '28:$appId', 'name': 'Bot'},
  'conversation': {
    'id': 'a:1personal',
    'conversationType': 'personal',
    'tenantId': tenant,
  },
  'channelData': {
    'tenant': {'id': tenant},
  },
  'text': text,
};

/// The secret the button in [cardAction] carries.
final cardSecret = '0a' * 32;

Map<String, Object?> cardAction() => {
  ...message(id: 'f:9001'),
  'type': 'invoke',
  'name': 'adaptiveCard/action',
  'replyToId': '1730881000000',
  'value': {
    'action': {
      'type': 'Action.Execute',
      'verb': 'approve',
      'data': {'secret': cardSecret},
    },
    'trigger': 'manual',
  },
}..remove('text');

Map<String, Object?> tokenClaims() => {
  'iss': botFrameworkIssuer,
  'aud': appId,
  'serviceurl': serviceUrl,
  'nbf': nowSeconds - 60,
  'exp': nowSeconds + 3600,
};

/// A token signed as the Bot Connector signs one: RS256 over
/// `base64url(header).base64url(claims)`.
String signedToken({
  RSAPrivateKey? key,
  Map<String, Object?> header = const {
    'typ': 'JWT',
    'alg': 'RS256',
    'kid': 'k1',
    'x5t': 'k1',
  },
  Map<String, Object?>? claims,
}) {
  final h = b64(utf8.encode(jsonEncode(header)));
  final c = b64(utf8.encode(jsonEncode(claims ?? tokenClaims())));
  final signer = RSASigner(SHA256Digest(), '0609608648016503040201')
    ..init(true, PrivateKeyParameter<RSAPrivateKey>(key ?? teamsKey));
  final signature = signer.generateSignature(utf8.encode('$h.$c'));
  return '$h.$c.${b64(signature.bytes)}';
}

/// Bodies the relay can't decode, each holding the text `SECRET` where it
/// can hold any.
final undecodableBodies = [
  ('text that is not JSON', 'SECRET'),
  ('JSON that is not an object', '["SECRET"]'),
  ('a whole number of 2^53', '{"text":"SECRET","n":9007199254740992}'),
  (
    'two keys that are one once replaced',
    r'{"SECRET\ufdd0":1,"SECRET\ufdd1":2}',
  ),
  // Deep enough that a recursive reader overflows its stack, which is an
  // Error that ends the relay.
  ('objects nested 10,000 deep', '${'{"":' * 10000}0${'}' * 10000}'),
];

String b64(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

/// What the relay records for [activity]: the projection the gate makes of
/// it, encoded as the relay encodes it, under a token the Bot Connector
/// would have sent it with. Throws a [StateError] when the gate refuses it,
/// which a test meaning to record it never wants. Needs [setUpKeys].
List<int> projectedBytes(Map<String, Object?> activity) {
  final a = JsonObject.of(activity);
  final recipient = a.objectOrNull('recipient')?.stringOrNull('id') ?? '';
  final claims = {
    ...tokenClaims(),
    'serviceurl': a.stringOrNull('serviceUrl'),
    'aud': recipient.startsWith('28:') ? recipient.substring(3) : appId,
  };
  return switch (teamsGate(
    spec: TeamsSourceSpec(
      botAppIds: {appBot, otherBot},
      tenants: TenantsTaken.anyTenant,
      callSettingsDialog: TeamsDialog.of(
        title: 'Call settings',
        card: JsonObject.of({
          'type': 'AdaptiveCard',
          'body': [
            {'type': 'Input.ChoiceSet', 'id': 'model'},
            {'type': 'Input.ChoiceSet', 'id': 'effort'},
          ],
        }),
      ),
    ),
    keys: keys,
    headers: {'Authorization': 'Bearer ${signedToken(claims: claims)}'},
    body: utf8.encode(jsonEncode(activity)),
    now: now,
  )) {
    TeamsActivityTaken(:final event) => utf8.encode(
      jsonEncode(event.projection().asUncheckedMap()),
    ),
    TeamsBodyUndecodable() => throw StateError('the body was undecodable'),
    TeamsActivityRefused(:final refusal) => throw StateError(
      'the gate refused it: ${refusal.reason}',
    ),
  };
}

/// A 2048-bit key, seeded so every run makes the same one.
AsymmetricKeyPair<RSAPublicKey, RSAPrivateKey> _keyPair(int seed) {
  final random = FortunaRandom()
    ..seed(KeyParameter(Uint8List.fromList(List.generate(32, (i) => seed))));
  final generator = RSAKeyGenerator()
    ..init(
      ParametersWithRandom(
        RSAKeyGeneratorParameters(BigInt.from(65537), 2048, 64),
        random,
      ),
    );
  return generator.generateKeyPair();
}

Map<String, Object?> _jwk(String kid, RSAPublicKey k, List<String> endorse) => {
  'kty': 'RSA',
  'use': 'sig',
  'kid': kid,
  'n': b64(_unsigned(k.modulus!)),
  'e': b64(_unsigned(k.exponent!)),
  'endorsements': endorse,
};

Uint8List _unsigned(BigInt n) {
  final hex = n.toRadixString(16);
  final even = hex.length.isOdd ? '0$hex' : hex;
  return Uint8List.fromList([
    for (var i = 0; i < even.length; i += 2)
      int.parse(even.substring(i, i + 2), radix: 16),
  ]);
}

/// A raw-delivery store that keeps what it is handed in memory.
final class KeptInMemory implements KeepsRawDeliveries {
  /// Each event kept, in order.
  final kept = <RelayedEvent>[];

  @override
  Future<void> keep(RelayedEvent event) async => kept.add(event);
}
