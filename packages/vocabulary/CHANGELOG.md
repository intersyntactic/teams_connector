# Changelog

`is_teams_vocabulary` is one of three packages split from
`is_teams_module` at 0.3.3. Each version is tagged
`is_teams_vocabulary-vX.Y.Z`, annotated, on main.


## 0.3.0

r5: how a message to Teams looks is data an agency signs, and core names no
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
- `TeamsLayout`, the four layouts, each for the `TeamsBotConnectorAddress` an
  agency allows, sent by `web-driver` as web requests:
  - `ordinaryPost`: an Adaptive Card 1.5 a message, everything fixed but the
    card's `body` (`teamsCardBodyPlace`), with Close trajectory on the last.
    Nothing checks what the body holds.
  - `approvalCard`: the card a person presses Approve or Refuse on. Each value
    of what the action does and of the action itself is alone in a shaded box,
    in monospace, under its label; the agent's reason comes last. No text is
    redrawn as markdown, `&lt;` or `{{DATE(...)}}`, each line end shows `↵`,
    and a long run can wrap every 8 characters. A card over
    `teamsApprovalCardByteCap` isn't made, so every one still fits once it is
    answered. Each button's `data` carries its own
    secret (`teamsCardSecretField`).
  - `answeredCard`: what replaces that card for everyone, by the Bot
    Connector's PUT to its message: how it ended, first and in a box of its
    own style, then all the card said, and no buttons.
  - `refusalNotice`: the flight director's sentence alone, in a box of its own
    style.
- `teamsFieldsNeverAPlace` and `teamsFieldsThatHoldThose`: what no layout may
  let a connector fill.
- `teamsPostReadingRule`, `teamsPostMaxMessages`, `teamsMessageByteCap`
  and `TeamsCodeLanguage` move here from is_teams_posting.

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
