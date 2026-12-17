/// The verbs a Teams card sends: posting writes them onto the card and the
/// relay reads them back from a press.
library;

/// The verbs our cards send, read once from the string Teams carries.
enum CardActionVerb {
  approve('approve'),
  notYet('notyet'),

  /// Reopens the choice on a card, and writes nothing.
  edit('edit'),

  /// Asks to close the trajectory the card stands in.
  close('close');

  const CardActionVerb(this.asSent);

  /// The verb as the card sends it.
  final String asSent;

  static final _byAsSent = {for (final v in values) v.asSent: v};

  /// The verb [asSent] names, or null for one our cards don't send.
  static CardActionVerb? parse(String? asSent) => _byAsSent[asSent];
}
