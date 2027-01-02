# teams_connector

Teams' connector for intersyntactic. It lets a Microsoft Teams chat take part
in a mission: what a mission shows a person arrives as a message or a card,
and what they say and press there comes back as nodes on its trajectory. The
modules on that trajectory never learn Teams exists; a module that wants a person's review
or approval plugs into this one rather than speaking Teams itself.

It is a pub workspace of three packages:

- `packages/relay`, `is_teams_relay`: receives what Teams delivers, checks
  it, makes a closed projection of it and translates that into logbook
  entries, one per event. The programs `teams-relay` and
  `fetch-teams-keys`.
- `packages/posting`, `is_teams_posting`: lays an agent's post out for
  Teams: what goes in the body of each card. Our side writes the messages
  around it. It never sends anything itself. The program
  `teams-post-drawing`.
- `packages/vocabulary`, `is_teams_vocabulary`: what the two agree on:
  Teams' ids, where a post to a conversation goes, how each kind of message
  looks, as data, and the verbs a card sends.

## Shape

```
Teams ──POST (Bot Framework JWT)──▶ Teams relay ──event, with content────▶ receiver
                                     │  checks the token against            │  writes nodes,
                                     │  Microsoft's public keys; records    │  feeds the mission
                                     │  a projection, then responds; a card ▼
                                     │  press gets "Got it",         Bot Connector REST
                                     │  a Close "Closing…"           (posts and edits cards)
```

Four things about it are forced by Teams:

- **The relay holds no secret.** Microsoft signs with a private key and the
  relay checks against the published public keys, so all it needs is the
  bot's app id.
- **An event carries the message and what was submitted.** A card
  submission exists nowhere but the request that delivers it, and the bot
  can't read a chat back, so there is nothing to fetch later.
- **An activity can carry a credential** in fields the module never reads:
  a person's access token in a sign-in invoke or on a card press, a
  pre-authorised download link on a file. So the relay records a closed
  projection of each activity, `TeamsEvent`, never its body: only the
  fields the module reads, each typed, with no open subtree. An activity
  of a kind `TeamsEvent` has no case for is refused with a 403, recorded
  nowhere. Words a person types are kept, on purpose.
- **Repeats are ordinary traffic.** Teams re-sends anything it gets no
  response to within 15 seconds. The relay records every authentic copy
  and responds 200 only to a copy it recorded, inside 12 seconds; the
  projection keeps the activity's id, so the docking station decides each
  event once, by the reading's key. The serving and recording are
  is_relay's projecting `RelayServer`; the Teams check is
  `TeamsDeliveryCheck`.

v1 mirrors what is addressed to the bot: card actions, form submissions and
@-mentions, which in a one-to-one chat is every message. It asks for no Graph
permissions, so an organisation's IT has one thing to do: upload the app.

## What Teams sends, and how it is read

The docking station gives this module's reading every event the relay recorded,
in the logbook's order, and the reading says what each one is: something
said, a conversation joined, or nothing to admit. These are the facts about
Teams that reading rests on. Each says whether it was **measured** (seen in
bytes Teams really sent, with where) or is **unmeasured** (from Microsoft's
documentation or inference only).

**Conversations and threads.**

- A one-to-one chat's conversation id is `a:…`. Measured, in Hart's tenant.
  A group chat's is `19:…@thread.v2` by Microsoft's documentation; none is
  in the logbook, so unmeasured here.
- In a channel, every message names its *thread*, not the channel:
  `conversation.id` is `<channel id>;messageid=<the thread's first post>`.
  A new post's thread is itself: its id and the `messageid` are the same.
  A reply carries its thread's first post's id. `channelData.replyChain.id`
  repeats that id, and `channelData.channel.id` is the channel. Measured on
  15 Nov in the "AI Forensic Agents" team, Hart's tenant, for a new post and
  a reply.
- So each thread is a conversation of its own, and an answer sent back to
  its id lands in the thread. The reading names the channel as the
  conversation the thread sits within.
- A reply in a channel has `replyToId` null and no `quotedReply` entity:
  the thread is the reply. Measured, 15 Nov. In a chat, a Reply is
  different: `replyToId` is null too, but a `quotedReply` entity names the
  message quoted, and the text starts with `<quoted messageId=…/>`.
  Measured in a one-to-one chat on 14 Nov. A Reply in a group chat is
  unmeasured.
- A Teams message id is the millisecond it was posted (`1794736789259` is
  09:59:49.259 UTC on 15 Nov), unique only within its conversation. So a
  message is named by both: `<conversation>|<message id>`. Measured.
- A team's first channel has the team's own id. It is created as General,
  but its owner can rename it, so the name is no guide: in the "AI
  Forensic Agents" team it is called Intelligent Reports, and a post there
  arrived with `channelData.channel.id`, `channelData.teamsChannelId` and
  `channelData.team.id` all the team's id. Measured, 15 Nov. Every channel
  message measured so far was in a team's first channel. A post in any
  other channel is unmeasured: it should arrive with that channel's id in
  `channelData.channel.id` and the team's in `channelData.team.id`.

**Joins.**

- Adding the bot to a team is one join that Teams sends as two activities
  at the same moment: a `conversationUpdate` (`channelData.eventType`
  `teamMemberAdded`, with the bot in `membersAdded`) and an
  `installationUpdate` with `action` `add`. Both arrive in the team's
  first channel, the conversation whose id is the team's. The channel the
  installer picked is in `channelData.settings.selectedChannel`; both
  times it was the first channel too, so whether the join follows a
  different pick is unmeasured. The reading takes the
  `conversationUpdate` as the join and the `installationUpdate` as nothing,
  so one join is read once. Measured on 15 Nov, for two teams in Hart's
  tenant.
- The two activities of a join can arrive in either order, under a
  millisecond apart for a team (215 ms in the one-to-one join seen): the
  `conversationUpdate` came first for one team and
  the `installationUpdate` first for the other. The reading doesn't depend
  on the order. Measured in the logbook, 15 Nov; for a one-to-one chat the
  one join seen had the `conversationUpdate` first, so whether that order
  holds there is unmeasured.
- Installing the bot in a one-to-one chat sends the same pair, and its
  `membersAdded` names both the person and the bot. Measured, 15 Nov.
- Taking the bot out sends an `installationUpdate` with `action` `remove`.
  Measured in a one-to-one chat, 15 Nov.
- The join's `from` is whoever added the bot. Measured.

**Who someone is.**

- Teams names a person to the bot by a channel id, `29:…`, which means
  nothing outside this bot, and by their Entra object id
  (`from.aadObjectId`), which is who they are across Microsoft 365. Someone
  is attributed as `teams:<tenant>/<Entra object id>`. A person Teams gives
  no Entra object id for is no one, so their message is not admitted.
  Measured: every person's message so far carried one.
- A bot is `28:<app id>` with no Entra object id, and is attributed as
  `teams:<tenant>/bot:<app id>`. To a mission, another bot is a user like
  anyone else. Measured for this bot in `membersAdded`, 15 Nov. A message
  *from* another bot is unmeasured.
- A quote names its author only by channel id and display name, never an
  Entra object id. So the author is named from earlier events: if that
  person has sent something the logbook holds, the quote is attributed to
  them; otherwise it carries the display name Teams showed. Nothing is
  asked of Teams to find out. Measured shape, 14 Nov.

**What arrives at all.**

- The app's manifest asks for no resource-specific permissions (it has no
  `authorization` block). Without them, Teams delivers only messages that
  @mention the bot in a group chat or a channel; in a one-to-one chat every
  message arrives. Mention-only is from Microsoft's documentation: every
  group or channel message in the logbook mentions the bot, but no
  unmentioned post has been sent since the bot joined, so its absence is
  unmeasured. Nothing depends on it: the translator decides from each
  message whether it is for the agent (it @mentions the bot, or quotes the
  bot's post), so an app given those permissions sends the rest through as
  not for the agent.
- To be offered in a team at all, the manifest's bot must list the `team`
  scope. Measured on 15 Nov: without it, Teams showed only About, Share and
  Uninstall, and the admin centre's Add to team was greyed out.

**Edits and deletes.** An edit is a `messageUpdate` reusing the message's
id (`channelData.eventType` `editMessage`); a delete is a `messageDelete`
(`softDeleteMessage`). Both shapes are from hand-written test bodies, so
unmeasured. So is the docking station's key planned for them,
`<type>:<id>@<timestamp>`, which rests on a redelivery keeping its
timestamp and a second edit getting a new one. A restored message
arriving as a `messageUpdate` with `undeleteMessage` is unmeasured too.
They are read as nothing to admit until there is a shape for what a
message became.

**Card presses (`ShownMessageJudged`).**

- A press is an `invoke` named `adaptiveCard/action`. It names its card
  only by the card's activity id, in `replyToId`, and says which button by
  `value.action.verb`. Measured through the gate on 10 Nov, and in a group
  chat on 13 Nov in Hart's tenant, where the echo bot edited the pressed
  card by that id. No press is in the logbook yet: it
  began on 15 Nov.
- The card's own `value.action.data` comes back from the Teams client,
  which can be made to send anything, so it is never read as which node a
  card shows. That is known only to whatever sent the card.
- A card's activity id comes back in the Bot Connector's response to
  sending it. Editing a card needs it, so that much is measured. Whether
  the logbook of a send keeps it, which a press needs in order to be traced
  to its node, is being decided with the airlock.
- Teams wants an invoke answered within about 15 seconds, and sends it
  again if not. The relay answers at once with a fixed message, before
  anything is admitted, and an edit to the card can follow later. While
  the press is handled, Teams greys the card out. Measured, 10 Nov.
- A press in a channel, and a card with inputs (a typed correction), are
  unmeasured.

## Status

The way in is here: the relay (`packages/relay/bin/teams_relay.dart`, on is_relay's
`RelayServer`) serves `POST /api/messages`, reads Microsoft's keys from the
file the machine's key fetcher writes (`packages/relay/bin/fetch_teams_keys.dart`,
`packages/relay/lib/src/bot_framework_keys_file.dart`), passes each
delivery through the gate (`packages/relay/lib/src/teams_gate.dart`), and records the
`TeamsEvent` projection it makes (`packages/relay/lib/src/teams_event.dart`), translated
by `TeamsEventTranslator` (`packages/relay/lib/src/teams_event_translator.dart`) into
one entry per event. The way out is described, never sent: Teams' layouts
(`packages/vocabulary/lib/src/teams_layouts.dart`) are data an agency signs
off, `drawTeamsPost` (`packages/posting/lib/src/teams_post_drawing.dart`) says
what goes in the body of each card of an ordinary post, and our side writes
the messages. Approval cards, what replaces
one once it is answered, and refusal notices are our side's alone. The
connector holds no bot secret. The program `teams-post-drawing`
(`packages/posting/bin/teams_post_drawing.dart`) answers the flight director's
drawing requests in the logbook.

## Installing the bot in a tenant

Make the app in the Teams Developer Portal (https://dev.teams.microsoft.com/apps),
signed in to the tenant that will publish it. Under App features, add a bot:
register a new one, or enter the id of a bot already registered (CAM's is
registered in Hart's tenant). Set its endpoint to the relay's address plus
`/api/messages`, and give it the scopes it needs (personal, group chat,
team). Then publish it to your own organisation from the portal, or download
the app package and give it to the other tenant's Teams admin to upload. A
package already uploaded is replaced only by one with a higher version.

To offer "Call settings" in a message's "..." menu, add a message extension
with an action command whose id is `callSettings`, for the message context,
that fetches its dialog from the bot. The dialog is the Adaptive Card the
relay reads from `TEAMS_SETTINGS_DIALOG`.

## Running the relay

```
dart run packages/relay/bin/fetch_teams_keys.dart /var/lib/intersyntactic-teams-keys/keys.json

TEAMS_APP_IDS=<the bots' app ids, comma-separated> TEAMS_TENANT_ALLOWLIST=<tenant ids, comma-separated> \
LOGBOOK_SOCKET=<the logbook's writer's Unix socket> \
TEAMS_KEYS_FILE=/var/lib/intersyntactic-teams-keys/keys.json \
RAW_DELIVERIES_ROOT=<a 0700 directory of the relay's own> \
  dart run packages/relay/bin/teams_relay.dart
```

It listens on `127.0.0.1:8087` for a TLS proxy in front. The bot's messaging
endpoint is `https://<host>/api/messages`. Each event translated from an
accepted activity's projection is recorded with the logbook's one writer, as
a `teams-event` entry, before Teams gets its response; an activity with
nothing to admit writes nothing. The kind names the source, so the writer's
sender table, which lets only the relay's user send `teams-event`, vouches
that every such entry came through the gate. The projection itself, never
the activity's body, is kept for 30 days under `RAW_DELIVERIES_ROOT`, named
by the sha256 each entry carries, so a translation can be checked against
what it was made from.
For the arm64 box:

```
mkdir -p build
dart compile exe packages/relay/bin/teams_relay.dart --target-os linux --target-arch arm64 \
  -o build/teams_relay-linux-arm64
dart compile exe packages/relay/bin/fetch_teams_keys.dart --target-os linux --target-arch arm64 \
  -o build/fetch_teams_keys-linux-arm64
```

### Microsoft's keys: one fetcher per machine, a file every relay reads

The relay makes no outbound request. `fetch_teams_keys` is the only thing
that talks to Microsoft. It's a program of its own, run on a timer once per
machine, not once per relay: the keys are the Bot Framework channel's, the
same for every bot and tenant. Which bot a delivery is for is the token's
audience, which each relay checks against its own `TEAMS_APP_IDS`.

Each run fetches the OpenID document and the key set it names (about
780 KB, nearly all of it certificate chains), refusing any redirect. It
keeps only the RSA signing keys endorsed for `msteams`: their `kid`, `n`,
`e` and endorsements, about 48 KB. Those are read with the gate's own
parser, so a malformed Teams key, or two Teams keys with one `kid`, fails
the run. The result is read back the way the relay
reads it before it is written. The file is written beside its final name
(clearing any half-written file a killed run left there), flushed, then
renamed over it, so a relay reads the old file or the new one, never part
of either. The run then exits, so the memory reading Microsoft's document
took goes back to the system: kept inside a long-lived relay, that one
burst grew the Dart runtime's young-object space for good. A run exits 0
once the file is replaced, 64 for a missing or relative path, and
non-zero otherwise, leaving the old file as it was.

The relay checks the file's modified time and size on every delivery and
reads it again when either changes, so new keys are in use from the next
delivery with no restart. A read the system refused, such as for a
permission, is tried again at the next delivery, so fixing the permission
needs no new file. It answers 503, never trusting older keys, when the file
is:

- missing (`no keys file`);
- unreadable, in a directory the relay can't enter, malformed, or holding
  no key endorsed for `msteams` (`keys file unreadable`), even if the file
  before it was good;
- **more than 24 hours old** by the `fetchedAt` it records (`keys file
  older than 24 hours`): Microsoft asks a bot to refresh its copy at least
  once every 24 hours, so that is the age a key may reach before it is
  refused. Run the fetcher every 12 hours and retry a failed run, so one
  bad fetch never takes the relays down;
- fetched more than 5 minutes ahead of the relay's clock (`keys file
  fetched ahead of this clock`), which means a clock has gone wrong.

Each reason is logged after the one prefix `keys unusable: `, so a check
of the relay's log can match the prefix alone, whatever reasons are added
later. Teams sends a delivery again after a 503. With usable keys, a request with
no token gets a 401, so a 401 to an unsigned probe shows the relay has read
a usable file.

## What the Teams relay vouches for, and the risk it carries

is_relay leaves eight things to each source
([DESIGN.md, "What a source must supply"](https://github.com/intersyntactic/relay/blob/main/DESIGN.md#what-a-source-must-supply)).
This is how the Teams relay answers each one.

### The accepted risk: approvals rest on the token staying private

The Bot Framework token proves who sent a delivery: the Bot Connector,
for this bot, on this service URL. It says nothing about the body. With a
captured token, every field of the activity is the holder's to write,
`from` included. Two of those fields act as identities downstream.
`ShownMessageJudged.from` becomes a `NodeApproval` or `NodeCorrection` in
agent_loop, and `MessageChanged.from` drives withdrawal. So whoever holds a
captured token can approve, correct or withdraw in anyone's name.

An approval card narrows this for actions. Each of its buttons carries a
secret of its own, made by the flight director for that card, and an
approval counts only with that card's Approve secret (Nick, 2026-12-27). So
a captured token alone can't approve an action. It still can for someone who
can also read the card, or who controls the proxy or the bot's registered
endpoint while a person presses, or who can read the flight director's
grant in the logbook, which holds both secrets as they are. The relay itself
records only the sha256 of the one pressed.

Nick accepted the rest on 2026-11-24. The owners are teams_module and
agent_loop. It is accepted because a capture needs the box itself (the TLS
proxy, its logs, or the loopback hop from the proxy to the relay), and
because the token expires. The alternative, stopping a sender-only source
from emitting approvals at all, would end approvals from Teams.

### The eight points

1. **The check.** `TeamsDeliveryCheck` is a `ChecksAndProjectsDeliveries`:
   the activity body can carry credentials this module never reads (a
   sign-in token, a pre-authorised download link), so the relay records a
   closed projection, the `TeamsEvent`, and never the body. The projection
   keeps the activity's id and conversation, which the `EventKey` is built
   from, and carries `teamsProjectionVersion`. An activity id that isn't 1
   to 581 printable ASCII characters (`TeamsActivityId`) is refused as
   malformed, so every id recorded makes an `EventKey`. Every id seen so
   far is 13 digits or `f:` and a GUID. It is built from the activity
   alone, with no clock in it. An activity of a kind the module has no case
   for is refused unrecorded. A body that can't be decoded is recorded as
   `teamsUndecodableBodyProjection`, a fixed marker that says one came and
   holds nothing of it.
2. **The budget.** 12 seconds. Teams expects an answer within 15, which
   leaves 3 for the write and the answer.
3. **The body cap and the write rate.** The write rate is bounded at 600 a
   minute with bursts of 60. The body cap is 256 KiB
   (`TeamsDeliveryCheck.maxBodyBytes`): Teams caps a message at about 28 KB,
   and an activity carries it at most twice with its entities. A larger
   body gets a 413 and is not recorded. The cap is sized from Microsoft's
   limit, not yet from a measured activity.
4. **A delivery that gets a 5xx.** Teams resends anything it gets no
   answer to within 15 seconds, and a 5xx is expected to be resent the
   same way. That resend behaviour is what the code relies on; it has not
   been measured here. There is no sweep: Teams offers no way to ask for a
   delivery again, and a one-to-one chat can't be read back without
   permission over every chat in the tenant. A delivery Teams gives up on
   is lost.
5. **What the signature covers.** The sender only: the token's signature,
   issuer, audience (exactly one configured bot), expiry and not-before
   (with 5 minutes of clock skew), and its `serviceurl` claim, which must
   match the activity's. It covers no part of the body, so the body is the
   token holder's (the accepted risk above). The token has a time, so a
   captured token stops working when it expires; within that time, it can
   send any body.
6. **What decides what is recorded.** The check reads one header,
   `Authorization`, and only to decide authenticity. Everything recorded
   comes from the body, and the body is not covered at all. That is what the
   accepted risk above records, not a gap in the check. The tenant allowlist
   and the `msteams` channel check read the body, and refuse; they don't
   choose a label. Neither can be made of a body that can't be decoded, so
   its marker can come from any tenant a valid token was issued for.
7. **Redelivery.** The `EventKey` is built from Teams' own activity id
   (`message:<id>`, `conversationUpdate:<id>`, `invoke:<id>`), so a resend
   of the same activity is decided once, even if its bytes differ.
8. **Configuration that fails closed.** With `TEAMS_APP_IDS`,
   `TEAMS_TENANT_ALLOWLIST`, `LOGBOOK_SOCKET` or `TEAMS_KEYS_FILE` missing
   or malformed, the relay refuses to start (exit 78) rather than starting
   and refusing everything; an empty tenant list can't mean "every
   tenant". Microsoft's signing keys come from the machine's keys file
   (above), never fetched for a request. While that file is missing,
   unreadable, more than 24 hours old or from ahead of the clock, every
   delivery is answered 503 at the door. A token signed by a key not in
   the file is answered 503 too, since it may be a key Microsoft published
   since the last fetch: Teams sends it again, and it is taken once a fetch
   has brought the key in. That only helps if a fetch runs while Teams is
   still resending, which a 12-hourly fetch mostly won't.

## Running the tests

```
dart pub get
dart test
```
