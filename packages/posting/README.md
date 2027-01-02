# is_teams_posting

How the agent's posts reach people in Microsoft Teams, described and never
sent: `drawTeamsPost` answers a drawing request with what goes in the body of
each message's Adaptive Card, or a refusal (`UnknownShape`, `TooManyMessages`,
`TooLong`). Our side writes the messages around it from the layout an agency
signed (`teamsOrdinaryPostLayout`, in is_teams_vocabulary). Nothing checks what
the bodies hold, so this package's tests are what say a post is all there. It
draws no approval card and no notice: our side fills those in alone.

The program `teams-post-drawing` runs it, with the loop every connector
shares, [is_post_drawing_loop](https://github.com/intersyntactic/post_drawing_loop):

```
LOGBOOK_READ_SOCKET=<absolute path> LOGBOOK_WRITE_SOCKET=<absolute path> \
  teams-post-drawing answer-requests
```

It answers each of the flight director's Teams drawing requests in the
logbook and never returns while the logbook is there. It exits 78 when
starting it again would stop it the same way (a socket not set, or the sender
table refusing it), and 1 when it should be started again. A post that takes
over 5 seconds to draw is refused, so it can't hold up the others. The sender table
needs, beside what it gives the flight director:

```
<this user> answer-to-drawing-request.teams
extends: drawing-request.teams -
extends: answer-to-drawing-request.teams drawing-request.teams
reads: <this user> drawing-request.teams answer-to-drawing-request.teams
```

`teams-post-drawing layout <layout> <address>` prints one of `TeamsLayout`'s
layouts as JSON, for an agency's rules and its sign-off. It exits 64 on a
layout or an address it doesn't know.

It holds no bot secret and names no address. It is part of
[teams_connector](https://github.com/intersyntactic/teams_connector), whose
README describes the whole connector.
