# Changelog

`is_teams_vocabulary` is one of three packages split from
`is_teams_module` at 0.3.3. Each version is tagged
`is_teams_vocabulary-vX.Y.Z`, annotated, on main.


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
