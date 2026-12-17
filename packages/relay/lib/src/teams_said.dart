import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart';

import 'package:is_teams_vocabulary/is_teams_vocabulary.dart';

import 'teams_event.dart';

/// [message] as a [UserSaid]. A Reply carries what it quotes, and may then
/// have no words of its own: an @-mention of the bot on a quoted message
/// says "look at this". Null when Teams named no sender, or the message has
/// no words and quotes nothing.
///
/// A quoted bot is named by its channel id alone. A quoted person isn't:
/// Teams names them only by channel id, never by the Entra object id the
/// trajectory knows people by, so they are an [UnknownAuthor] with the name
/// Teams showed.
UserSaid? teamsSaid(TeamsMessage message) {
  final author = message.actor;
  final text = _plain(message.text ?? '');
  final source = message.ref?.source;
  final quotes = switch (message.quote) {
    final q? => _quote(message, q),
    null => null,
  };
  if (author == null || source == null) return null;
  if (text.isEmpty && quotes == null) return null;
  return UserSaid(
    author: author,
    source: source,
    text: ReceivedText.withBadCharactersReplaced(text),
    quotes: quotes,
  );
}

/// What [message] quotes, its author named when a bot and otherwise by the
/// name Teams showed, with Teams' preview of its text: the
/// only words of it the trajectory has when the quoted message never
/// reached it. A quote is always of a message in the same chat.
Quote? _quote(TeamsMessage message, TeamsQuote q) {
  final quoted = TeamsMessageRef.of(message.conversation, q.messageId);
  if (quoted == null) return null;
  final actor = teamsActor(message.tenant, user: q.senderId);
  return Quote(
    source: quoted.source,
    author: switch (actor) {
      final a? => KnownAuthor(a),
      null => UnknownAuthor(switch (q.senderName) {
        final name? => ReceivedText.withBadCharactersReplaced(name),
        null => null,
      }),
    },
    preview: switch (q.preview) {
      final p? => ReceivedText.withBadCharactersReplaced(p),
      null => null,
    },
  );
}

/// Text without Teams' `<at>…</at>` mentions and quote tags. Neither
/// pattern scans past a `<`, so each takes time linear in the text.
String _plain(String text) => text
    .replaceAll(RegExp(r'<at>[^<]*</at>'), '')
    .replaceAll(RegExp(r'<quoted[^<>]*/>'), '')
    .trim();
