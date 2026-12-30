# is_teams_posting

How the agent's posts reach people in Microsoft Teams, described and never
sent: `drawTeamsPost` answers a drawing request with what goes in the body of
each message's Adaptive Card, or a refusal (`UnknownShape`, `TooManyMessages`,
`TooLong`). Our side writes the messages around it from the layout an agency
signed (`teamsOrdinaryPostLayout`, in is_teams_vocabulary). Nothing checks what
the bodies hold, so this package's tests are what say a post is all there. It
draws no approval card and no notice: our side fills those in alone.

It holds no bot secret and names no address. It is part of
[teams_connector](https://github.com/intersyntactic/teams_connector), whose
README describes the whole connector.
