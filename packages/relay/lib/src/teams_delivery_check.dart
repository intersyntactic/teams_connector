/// The Teams relay's check of a delivery, for is_relay's projecting
/// `RelayServer`: the token from the headers alone, then the activity once
/// the body is in hand.
///
/// What is recorded is the activity's [TeamsEvent] projection, never its
/// body, and an activity of a kind the module has no case for is refused
/// unrecorded. A body that can't be decoded is recorded as
/// [teamsUndecodableBodyProjection]. An invoke's response (a card press's
/// acknowledgement, a dialog) goes out with the 200 once the projection is
/// recorded.
library;

import 'dart:typed_data';

import 'package:is_relay/is_relay.dart';
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart'
    show RelayedEventSource;

import 'bot_framework_keys.dart';
import 'bot_framework_keys_file.dart';
import 'teams_event.dart';
import 'teams_event_translator.dart';
import 'teams_gate.dart';

final class TeamsDeliveryCheck
    implements ChecksAndProjectsDeliveries<TeamsToken> {
  TeamsDeliveryCheck({required this.spec, required this.keys});

  /// The largest body the relay reads, for `RelayServer`'s `maxBodyBytes`.
  /// Teams caps a message at about 28 KB, and an activity carries it at most
  /// twice (as `text` and again as an HTML attachment) with its entities;
  /// this is about four times that. A larger body gets a 413, which Teams
  /// treats as final.
  static const maxBodyBytes = 256 * 1024;

  final TeamsSourceSpec spec;

  /// Read from the file the machine's key fetcher writes, never fetched:
  /// a delivery that arrives while there are no usable keys is refused
  /// with a 503, and Teams sends it again.
  final BotFrameworkKeysFromFile keys;

  @override
  RelayedEventSource get source => teamsEventSource;

  @override
  HeaderCheck<TeamsToken> checkHeaders(DeliveryHeaders headers, DateTime now) {
    final BotFrameworkKeys keySet;
    switch (keys.current(now)) {
      case UsableBotFrameworkKeys(:final keys):
        keySet = keys;
      case NoUsableBotFrameworkKeys(:final problem):
        // Not the sender's fault: the fetcher hasn't written usable keys.
        return HeadersRefused(RefusalStatus.serviceUnavailable, problem.reason);
    }
    return switch (teamsToken(
      spec: spec,
      keys: keySet,
      headers: {'authorization': ?headers['authorization']},
      now: now,
    )) {
      TeamsTokenRefused(:final refusal) => HeadersRefused(
        refusal.status,
        refusal.reason,
      ),
      final TeamsToken token => HeadersVouch(token),
    };
  }

  @override
  ProjectedVerdict checkBody(TeamsToken vouched, Uint8List body) =>
      switch (teamsGateBody(spec: spec, token: vouched, body: body)) {
        TeamsActivityTaken(:final event, :final response) => RecordProjection(
          event.projection(),
          response: response,
        ),
        TeamsBodyUndecodable() => RecordProjection(
          teamsUndecodableBodyProjection,
        ),
        TeamsActivityRefused(:final refusal) => Refuse(
          refusal.status,
          refusal.reason,
        ),
      };
}
