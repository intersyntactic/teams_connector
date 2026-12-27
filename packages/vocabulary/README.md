# is_teams_vocabulary

What Teams' relay ([is_teams_relay](https://pub.dev/packages/is_teams_relay))
and posting ([is_teams_posting](https://pub.dev/packages/is_teams_posting))
must agree on:

- Teams' ids: `TeamsMessageRef`, `TeamsUserId`, `EntraObjectId`, `BotAppId`.
- Where a post to a Teams conversation goes: `teamsPostEndpoint`, a
  `PostEndpoint` pinning the activity's `serviceUrl` and conversation.
- `TeamsPostShape`: how a post to Teams looks, as data an agency signs off
  and the flight director checks every drawn body against, with
  `teamsPostReadingRule` for the Bot Connector's answer. Its `serviceUrl`
  must lie under `https://smba.trafficmanager.net/`.
- `TeamsCodeLanguage`: the languages a card's CodeBlock highlights.
- `CardActionVerb`: the verbs a card sends, which posting writes and the
  relay reads back from a press.

It holds types only, and depends only on other vocabularies. It is part of
[teams_connector](https://github.com/intersyntactic/teams_connector), whose
README describes the whole connector.
