# Changelog

`is_teams_vocabulary` is one of three packages split from
`is_teams_module` at 0.3.3. Each version is tagged
`is_teams_vocabulary-vX.Y.Z`, annotated, on main.


## 0.3.0

r5: a post is data checked by the flight director, and core names no
platform.

- On is_conversation_vocabulary ^0.17.0 and is_web_request_vocabulary
  ^0.15.0.
- `teamsPlatform`, Teams' `PlatformName`, with `teamsServiceUrlPin` and
  `teamsConversationPin`.
- `teamsPostEndpoint` returns a `PostEndpoint` pinning the activity's
  `serviceUrl` (as an address prefix ending in `/`) and its conversation;
  null unless the service URL is plain https. `teamsConversationOrigin`
  and `teamsConversationPathPrefix` are gone: the shape fills the address
  in.
- `TeamsPostShape.linksLive`: Teams' post shape as JSON. Adaptive Card 1.5
  activities holding prose, headings, code, tables, quotes and a subtle
  footer, each text a run of the post, and Close trajectory on the last.
  No mention, image, link button or reply-to can pass. The `serviceUrl`
  must lie under `https://smba.trafficmanager.net/`.
- `teamsPostReadingRule`, `teamsPostMaxMessages`, `teamsMessageByteCap`
  and `TeamsCodeLanguage` move here from is_teams_posting.
- The shape names its driver, `web-driver` (`teamsPostDriver`), and posts
  as web requests: its address and response rule are under `webRequests`.
  Every text slot reads from the post (`"source": "post"`).
- `TeamsPostShape.approvalCard`: the card a person presses Approve or
  Refuse on, one message. It shows the flight director's account
  (`whatItDoes`), the action (`change`), then the agent's reason (`why`) in
  a shaded box, each whole, in that order, under a fixed heading. Texts are
  TextRuns, escaped by `teamsApprovalTextTable`, which stops what
  Microsoft's renderers would redraw (markdown on iOS, `&lt;` on iOS and
  Android, `{{DATE(...)}}` everywhere), keeps right-to-left words in their
  order and every space in place, and marks each line end `↵`. Each button's `data` carries its own secret
  (`teamsCardSecretField`), which the grant fills in.
  `teamsApprovalMaxLengths` limits each text so any card that fits the
  shape fits one message.

## 0.2.0

- Requires is_conversation_vocabulary ^0.14.0, the version on
  is_account_vocabulary, which replaces is_sign_in_vocabulary. Breaking
  only by that range: nothing here changed.

## 0.1.0

- What Teams' relay and posting agree on, from `is_teams_module`: Teams'
  ids (`TeamsMessageRef`, `TeamsUserId`, `EntraObjectId`, `BotAppId`),
  where a post goes (`teamsPostEndpoint`, `teamsConversationOrigin`,
  `teamsConversationPathPrefix`), and the verbs a card sends
  (`CardActionVerb`).
