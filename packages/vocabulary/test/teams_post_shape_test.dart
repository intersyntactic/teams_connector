import 'package:checked_json/checked_json.dart' show JsonValue;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show
        PostAsWebRequests,
        PostShape,
        TextSource,
        decodePostEndpoint,
        encodePostEndpoint;
import 'package:is_logbook_vocabulary/is_logbook_vocabulary.dart'
    show DriverName;
import 'package:is_teams_vocabulary/is_teams_vocabulary.dart';
import 'package:test/test.dart';

const conversation = '19:abc@thread.tacv2;messageid=1700000000000';

bool admitted(String serviceUrl, {String to = conversation}) {
  final endpoint = teamsPostEndpoint(Uri.parse(serviceUrl), to);
  return endpoint != null &&
      TeamsPostShape.values.every((s) => s.shape.admitsPins(endpoint.pinMap));
}

void main() {
  group('the shape', () {
    test('reads back as the flight director reads it, and is known as '
        "Teams'", () {
      for (final s in TeamsPostShape.values) {
        final read = PostShape.fromJson(JsonValue.parse(s.json));
        expect(TeamsPostShape.of(read), s);
        expect(read.platform, teamsPlatform);
      }
    });

    test('is sent by the web request driver, as web requests', () {
      for (final s in TeamsPostShape.values) {
        expect(s.shape.driver, DriverName.parse('web-driver'));
        expect(s.shape.delivery, isA<PostAsWebRequests>());
      }
    });

    test('of an approval card is one message, holding each card text once '
        'and none empty', () {
      final shape = TeamsPostShape.approvalCard.shape;
      expect(shape.maxRequestsPerPost, 1);
      expect(
        [for (final slot in shape.textSlots) slot.source],
        unorderedEquals([
          TextSource.whatItDoes,
          TextSource.change,
          TextSource.why,
        ]),
      );
      expect(shape.textSlots.every((slot) => slot.nonEmpty), isTrue);
    });

    test('of an approval card shows every character this SDK knows as a '
        'control or a format one, but tab and line feed', () {
      final unseen = RegExp(r'[\p{Cc}\p{Cf}]', unicode: true);
      bool listed(int rune) => hiddenCharacterRanges.any(
        (range) => range.$1 <= rune && rune <= range.$2,
      );
      expect([
        for (var rune = 0; rune <= 0x10FFFF; rune++)
          if ((rune < 0xD800 || rune > 0xDFFF) &&
              rune != 0x09 &&
              rune != 0x0A &&
              unseen.hasMatch(String.fromCharCode(rune)) &&
              !listed(rune))
            rune.toRadixString(16),
      ], isEmpty);
    });

    test(
      'holds only runs of the post in its text slots, never a card text',
      () {
        final slots = TeamsPostShape.linksLive.shape.textSlots;
        expect(slots, isNotEmpty);
        expect({for (final slot in slots) slot.source}, {TextSource.post});
      },
    );

    test('pins exactly the service URL and the conversation', () {
      expect(TeamsPostShape.linksLive.shape.pinNames, {
        teamsServiceUrlPin,
        teamsConversationPin,
      });
    });
  });

  group('a post can be aimed only at the Bot Connector', () {
    test("admits a region of Microsoft's Bot Connector", () {
      expect(admitted('https://smba.trafficmanager.net/au/'), isTrue);
      expect(admitted('https://smba.trafficmanager.net/amer'), isTrue);
    });

    test('refuses any other host, a lookalike included', () {
      for (final url in [
        'https://evil.example/au/',
        'https://smba.trafficmanager.net.evil.example/au/',
        'https://evil.example/smba.trafficmanager.net/au/',
        'https://smba.trafficmanager.net:8443/au/',
      ]) {
        expect(admitted(url), isFalse, reason: url);
      }
    });

    test('has no endpoint for a service URL that is not plain https', () {
      for (final url in [
        'http://smba.trafficmanager.net/au/',
        'https://user@smba.trafficmanager.net/au/',
        'https://smba.trafficmanager.net/au/?x=1',
        'https://smba.trafficmanager.net/au/#x',
      ]) {
        expect(teamsPostEndpoint(Uri.parse(url), conversation), isNull);
      }
    });

    test('refuses a conversation that would lead the path off its place', () {
      expect(
        admitted('https://smba.trafficmanager.net/au/', to: '..'),
        isFalse,
      );
      expect(
        admitted('https://smba.trafficmanager.net/au/', to: 'a/../../x'),
        isFalse,
      );
      expect(teamsPostEndpoint(Uri.parse('https://x.example/'), ''), isNull);
    });
  });

  test('an endpoint survives the logbook unchanged', () {
    final endpoint = teamsPostEndpoint(
      Uri.parse('https://smba.trafficmanager.net/au'),
      conversation,
    )!;
    expect(
      endpoint.pinned(teamsServiceUrlPin),
      'https://smba.trafficmanager.net/au/',
    );
    expect(
      decodePostEndpoint(JsonValue.parse(encodePostEndpoint(endpoint))),
      endpoint,
    );
  });
}
