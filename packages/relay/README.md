# is_teams_relay

Teams' relay: what people say and press in Microsoft Teams, taken in as
recorded events and translated into the docking station's terms.

- `TeamsDeliveryCheck` and `teamsGate` check each delivery's Bot Framework
  token against Microsoft's published keys and make a closed projection of
  the activity, `TeamsEvent`, which is what gets recorded; never its body.
- `TeamsEventTranslator` says what each recorded event is, at receipt, and
  remembers nothing.
- The programs `teams-relay` (on is_relay's `RelayServer`) and
  `fetch-teams-keys`, which writes the keys file the relay reads.

It holds no secret and makes no outbound request. It is part of
[teams_connector](https://github.com/intersyntactic/teams_connector), whose
README describes running the relay and installing the bot.
