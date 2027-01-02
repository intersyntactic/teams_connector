/// The part of the Bot Connector an agency's posts may go to.
library;

import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show
        AddressBase,
        LiteralBase,
        PinnedBase,
        addressPrefixFromText,
        addressPrefixText;

import 'teams_post_endpoint.dart';

/// An address on Microsoft's Bot Connector that a conversation's `serviceUrl`
/// must lie under, such as `https://smba.trafficmanager.net/au/`. Each agency
/// signs its own, so it can be as narrow as one tenant.
final class TeamsBotConnectorAddress {
  const TeamsBotConnectorAddress._(this.value, this.base);

  /// All of the Bot Connector.
  static final everywhere = TeamsBotConnectorAddress.parse(_botConnector)!;

  static const _botConnector = 'https://smba.trafficmanager.net/';

  /// [text] as an address; null unless it is an https address prefix, ending
  /// in `/`, on the Bot Connector.
  static TeamsBotConnectorAddress? parse(String text) {
    final prefix = addressPrefixFromText(text);
    final botConnector = addressPrefixFromText(_botConnector)!;
    if (prefix == null ||
        !PinnedBase.of(teamsServiceUrlPin, [botConnector])!.admits(prefix)) {
      return null;
    }
    return TeamsBotConnectorAddress._(
      text,
      PinnedBase.of(teamsServiceUrlPin, [prefix])!, // on an https origin
    );
  }

  /// The address [base] starts at; null unless that is one on the Bot
  /// Connector, pinned as a `serviceUrl` is.
  static TeamsBotConnectorAddress? ofBase(AddressBase base) => switch (base) {
    PinnedBase(:final name, within: [final prefix])
        when name == teamsServiceUrlPin =>
      parse(addressPrefixText(prefix)),
    PinnedBase() || LiteralBase() => null,
  };

  final String value;

  /// The start of a layout's address: a conversation's `serviceUrl`, which
  /// must lie under this one.
  final PinnedBase base;

  @override
  String toString() => value;
}
