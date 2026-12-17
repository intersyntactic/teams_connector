# is_teams_vocabulary

What Teams' relay ([is_teams_relay](https://pub.dev/packages/is_teams_relay))
and posting ([is_teams_posting](https://pub.dev/packages/is_teams_posting))
must agree on:

- Teams' ids: `TeamsMessageRef`, `TeamsUserId`, `EntraObjectId`, `BotAppId`.
- Where a request to a Teams conversation goes: `teamsPostEndpoint`, with
  `teamsConversationOrigin` and `teamsConversationPathPrefix`.
- `CardActionVerb`: the verbs a card sends, which posting writes and the
  relay reads back from a press.

It holds types only, and depends only on other vocabularies. It is part of
[teams_connector](https://github.com/intersyntactic/teams_connector), whose
README describes the whole connector.
