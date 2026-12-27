import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show ApprovedVerdict, HeldOffVerdict, VerdictOnShownMessage;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show AddressInExternalSystem, ConversationKind, ServerAssignedMessageId;
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart';

import 'teams_event.dart';
import 'teams_gate.dart';

import 'package:is_teams_vocabulary/is_teams_vocabulary.dart';

import 'teams_said.dart';

/// The source the Teams relay records its events under, so they are
/// `teams-event` entries, and the one this translator reads.
final teamsEventSource = RelayedEventSource.of(teamsPlatform);

/// The Teams translator, which the relay runs on each delivery it records:
/// what that delivery is, in the docking station's terms. It reads only the
/// delivery in hand and remembers nothing between deliveries.
///
/// It describes and decides nothing, since the docking station is what
/// admits events under trajectories: a message is [MessageSaid] with the
/// [UserSaid] made from it, bots added to a conversation are
/// [ActorsJoinedAddress] (Teams names a joining person by channel id alone,
/// so a join of people only is [NothingToAdmit]), a press of Approve or
/// Not yet on a card is [ShownMessageJudged] for that card, a press of a
/// post's "Close trajectory" is [PersonAskedToCloseTrajectory] naming that
/// post and the trajectory its data names, and everything else is
/// [NothingToAdmit] for now:
///
/// - a Close whose data names no trajectory. That id is the one thing read
///   from a card's own data, which the client sends back and could forge;
///   the docking station closes it only while it is the trajectory open at
///   the press's address, so a forged one reaches only what the presser
///   could close anyway;
/// - a message action's dialog opening, or its submission, such as call
///   settings';
/// - an `installationUpdate`, which Teams sends beside the
///   `conversationUpdate` of the same join, so one join is read once;
/// - an edit or a delete, until conversation_shapes has a shape for what a
///   message became;
/// - a press of Edit, which only reopens the choice on a card, and any verb
///   the cards don't send. No card takes a typed correction yet; when one
///   does, what was typed goes into [ProposedCorrectionVerdict] as text, and
///   the crux reads it as the shown shape's value.
///
/// An address is Teams' conversation id as Teams sends it. In a channel
/// that names a thread, `<channel>;messageid=<the thread's first post>`, so
/// each thread is an address of its own, and an answer sent back to it
/// lands in the thread; its [AdmissibleEvent.containingAddress] is its
/// channel, the mission whose trajectory it is.
///
/// Event keys: `message:<id>` for something said,
/// `conversationUpdate:<id>` for a join, and `invoke:<id>` for a press. Teams
/// sends a redelivery with the same activity id, so the two events it makes
/// share a key; two activities have two.
final class TeamsEventTranslator implements TranslatesRelayedEvents {
  const TeamsEventTranslator();

  @override
  RelayedEventSource get source => teamsEventSource;

  @override
  Translations translate(RelayedEvent event) => teamsTranslations(event);
}

/// What the Teams relay's [recorded] delivery is, in the docking station's
/// terms. A body this version doesn't read is [Unreadable].
Translations teamsTranslations(RelayedEvent recorded) {
  final TeamsEvent event;
  try {
    event = teamsRecordedEvent(recorded.bytes);
  } on FormatException {
    return Translations.one(const Unreadable());
  }
  return Translations.one(_read(event) ?? const Unreadable());
}

/// What [event] is, [NothingToAdmit] where there is nothing to admit by
/// design, or null where a part it needs (its address, key or card) can't
/// be read.
Translation? _read(TeamsEvent event) {
  final address = AddressInExternalSystem.parse('teams:${event.conversation}');
  if (address == null) return null;
  // A thread sits inside its channel. A team-wide event arrives in the
  // team's first channel itself, which sits inside nothing.
  final containingAddress = switch (event.channel) {
    final c? when c != event.conversation => AddressInExternalSystem.parse(
      'teams:$c',
    ),
    _ => null,
  };
  // The gate held the token's audience to the activity's recipient, so
  // this is the bot Teams verified it was sent to.
  final addressedTo = teamsBotActor(event.tenant, event.bot);
  // The gate held serviceUrl to the token's `serviceurl` claim, so the
  // origin is the one Microsoft signed for; the path is the conversation.
  // Teams' Bot Connector takes a post under a web address that names
  // the conversation. Which of Teams' shapes a post takes is the agency's.
  final postEndpoint = teamsPostEndpoint(event.serviceUrl, event.conversation);
  switch (event) {
    case TeamsMessage():
      final key = EventKey.parse('message:${event.id.value}');
      // A message it can't refer to is one it can't read. Past that,
      // teamsSaid is null for a sender with no Entra id (a person the
      // trajectory can't name) or no words and no quote: nothing to admit.
      if (key == null || event.ref == null) return null;
      final node = teamsSaid(event);
      if (node == null) return const NothingToAdmit();
      return Translated(
        MessageSaid(
          addressInExternalSystem: address,
          containingAddress: containingAddress,
          addressedTo: addressedTo,
          postEndpoint: postEndpoint,
          conversationKind: teamsConversationKind(event.conversationType),
          forTheAgent: teamsForTheAgent(event),
          byAPerson: teamsSaidByAPerson(event),
          key: key,
          node: node,
        ),
      );
    case TeamsConversationUpdate():
      final key = EventKey.parse('conversationUpdate:${event.id.value}');
      if (key == null) return null;
      // Teams names a joiner only by channel id, so only a bot can be
      // named; a join of no bot is nothing to admit.
      return switch (ActorsJoinedAddress.of(
        addressInExternalSystem: address,
        containingAddress: containingAddress,
        addressedTo: addressedTo,
        postEndpoint: postEndpoint,
        from: event.actor,
        key: key,
        joiners: [
          for (final user in event.added) ?teamsActor(event.tenant, user: user),
        ],
      )) {
        final joined? => Translated(joined),
        null => const NothingToAdmit(),
      };
    case TeamsCardAction(:final card?, :final actor?):
      final key = EventKey.parse('invoke:${event.id.value}');
      final to = TeamsMessageRef.of(event.conversation, card)?.source;
      // The card as posting recorded it: the `id` the Bot Connector gave
      // the post, which Teams sends back as the press's `replyToId`.
      final post = ServerAssignedMessageId.parse(card);
      if (key == null || to == null || post == null) return null;
      // Null with no secret, which the gate never records for a verdict.
      Translation? judged(VerdictOnShownMessage verdict) =>
          switch (event.secretSha256) {
            final secretSha256? => Translated(
              ShownMessageJudged(
                addressInExternalSystem: address,
                containingAddress: containingAddress,
                addressedTo: addressedTo,
                postEndpoint: postEndpoint,
                from: actor,
                key: key,
                to: post,
                verdict: verdict,
                approvalCardSecretSha256: secretSha256,
              ),
            ),
            null => null,
          };
      return switch (event.verb) {
        CardActionVerb.approve => judged(const ApprovedVerdict()),
        CardActionVerb.notYet => judged(const HeldOffVerdict()),
        // A Close names the trajectory its post was in; one that names
        // none closes nothing.
        CardActionVerb.close => switch (event.trajectory) {
          final trajectory? => Translated(
            PersonAskedToCloseTrajectory(
              addressInExternalSystem: address,
              containingAddress: containingAddress,
              addressedTo: addressedTo,
              postEndpoint: postEndpoint,
              from: actor,
              key: key,
              message: to,
              trajectory: trajectory,
            ),
          ),
          null => const NothingToAdmit(),
        },
        // Edit only reopens the choice on a card.
        CardActionVerb.edit || null => const NothingToAdmit(),
      };
    case TeamsCardAction() ||
        TeamsMessageUpdate() ||
        TeamsMessageDelete() ||
        TeamsMessageActionOpen() ||
        TeamsMessageActionSubmit() ||
        TeamsInstallationUpdate():
      return const NothingToAdmit();
  }
}

/// The kind of conversation Teams' `conversationType` names. A channel is
/// [ConversationKind.notKnown], never public: a bot's activity doesn't say
/// whether a channel is standard or private, and calling it public would
/// claim what the translator can't see. None is not known either.
ConversationKind teamsConversationKind(
  TeamsConversationType? conversationType,
) => switch (conversationType) {
  TeamsConversationType.personal => ConversationKind.oneToOne,
  TeamsConversationType.groupChat => ConversationKind.groupChat,
  TeamsConversationType.channel || null => ConversationKind.notKnown,
};

/// Whether [message] is for the agent, decided from the message itself,
/// so no permission the app is given can make it wrong. Everything in a
/// one-to-one chat is. Elsewhere it is when it @mentions the bot it was
/// delivered to, or quotes one of that bot's posts, and otherwise it isn't.
/// Where Teams doesn't say what kind of conversation it is, a message with
/// neither is not known, since it may be a one-to-one chat.
WhetherForTheAgent teamsForTheAgent(TeamsMessage message) {
  if (message.conversationType == TeamsConversationType.personal) {
    return WhetherForTheAgent.everyMessageHereIsForTheAgent;
  }
  bool isTheBot(TeamsUserId account) =>
      BotAppId.ofChannelAccount(account) == message.bot;
  if (message.mentions.any(
    (m) => m is TeamsMentionOfAccount && isTheBot(m.id),
  )) {
    return WhetherForTheAgent.mentionsTheAgent;
  }
  if (message.quote case final quote? when isTheBot(quote.senderId)) {
    return WhetherForTheAgent.quotesAPostOfTheAgents;
  }
  return message.conversationType == null
      ? WhetherForTheAgent.notKnown
      : WhetherForTheAgent.notForTheAgent;
}

/// Whether a person or a bot sent [event], from the two patterns seen in
/// what the relay records: a person's channel id `29:…` with an Entra
/// object id, and a bot's `28:<app id>` with none. Anything else, such as a
/// sender with no id, is [WhetherSaidByAPerson.notKnown], never a guess.
WhetherSaidByAPerson teamsSaidByAPerson(TeamsEvent event) =>
    switch ((event.from, event.fromAadObjectId)) {
      (final from?, _?) when !from.isBot => WhetherSaidByAPerson.saidByAPerson,
      (final from?, null) when from.isBot => WhetherSaidByAPerson.saidByABot,
      _ => WhetherSaidByAPerson.notKnown,
    };
