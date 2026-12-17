# Changelog

`is_teams_posting` is one of three packages split from `is_teams_module`
at 0.3.3. Each version is tagged `is_teams_posting-vX.Y.Z`, annotated, on
main.

## 0.1.2

- The note on a post that was cut off reads "(post cut off)", not
  "(reply cut off)".

## 0.1.1

- Requires `is_web_request_vocabulary` ^0.12.1, so nothing builds posting
  on 0.12.0. 0.12.1's `KeepsJsonFields.keepFrom`, which reads what Teams
  answers a post, refuses a body with an object of more than 512 keys
  before decoding it (on 0.12.0, keys chosen to collide stalled it for
  42 s), and replaces a lone surrogate or noncharacter in kept text.

## 0.1.0

- The drawing of a post (`drawTeamsPost`), the requests that post it
  (`TeamsPostRequests`, `teamsPostRequest`, `teamsUpdateRequest`) and the
  program `teams-post-drawing`, from `is_teams_module`. The changes since
  `is_teams_module` 0.3.3 are listed in `is_teams_relay`'s changelog.
