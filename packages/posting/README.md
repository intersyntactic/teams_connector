# is_teams_posting

How the agent's posts reach people in Microsoft Teams, described and never
sent:

- `drawTeamsPost` draws a post as Teams messages and Adaptive Cards, cut to
  fit Teams' size limit.
- `TeamsPostRequests` turns them into the requests that post them, for the
  airlock to grant and a web driver to sign and send, and reads back what
  each one posted.
- `teamsPostRequest` and `teamsUpdateRequest` describe one message, or an
  edit of the bot's own card, as a request.
- The program `teams-post-drawing` prints a post's requests from its text on
  stdin.

It holds no bot secret. It is part of
[teams_connector](https://github.com/intersyntactic/teams_connector), whose
README describes the whole connector.
