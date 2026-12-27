# is_teams_posting

How the agent's posts reach people in Microsoft Teams, described and never
sent: `drawTeamsPost` answers a granted post with the bodies of the Bot
Connector requests it goes out as, an Adaptive Card per message, or a
refusal (`unknownShape`, `tooLong`). The flight director checks every body
against Teams' post shape (`TeamsPostShape`, in is_teams_vocabulary) before
anything is sent, so each text a card holds must be a run of the approved
post or its footer.

It holds no bot secret and names no address. It is part of
[teams_connector](https://github.com/intersyntactic/teams_connector), whose
README describes the whole connector.
