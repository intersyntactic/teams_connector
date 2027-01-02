# is_teams_vocabulary

What Teams' relay ([is_teams_relay](https://pub.dev/packages/is_teams_relay))
and posting ([is_teams_posting](https://pub.dev/packages/is_teams_posting))
must agree on:

- Teams' ids: `TeamsMessageRef`, `TeamsUserId`, `EntraObjectId`, `BotAppId`.
- Where a post to a Teams conversation goes: `teamsPostEndpoint`, a
  `PostEndpoint` pinning the activity's `serviceUrl` and conversation.
- `TeamsLayout`: how each kind of message to Teams looks, as data an agency
  signs off, each under a name that stays the same: an ordinary post, an
  approval card, that card once it is answered, and a refusal notice. `under` takes the
  `TeamsBotConnectorAddress` the agency allows, on
  `https://smba.trafficmanager.net/`.
- `teamsFieldsNeverAPlace`: the fields of a Teams message no layout may let a
  connector fill, since they say where it goes, who sees it or who it is from.
- `TeamsCodeLanguage`: the languages a card's CodeBlock highlights.
- `CardActionVerb`: the verbs a card sends, which posting writes and the
  relay reads back from a press.

It holds types only, and depends only on other vocabularies. It is part of
[teams_connector](https://github.com/intersyntactic/teams_connector), whose
README describes the whole connector.
