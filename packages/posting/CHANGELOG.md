# Changelog

`is_teams_posting` is one of three packages split from `is_teams_module`
at 0.3.3. Each version is tagged `is_teams_posting-vX.Y.Z`, annotated, on
main.

## 0.3.0

r5: posting draws; the flight director checks.

- `drawTeamsPost` answers a granted post with a `DrawnPost` of activity
  bodies, or a `RefusedToDraw`: `unknownShape` for a shape not Teams' or an
  endpoint it won't take, `tooLong` past 10 messages or for a piece no
  message holds. It never throws. Text and footer come from
  `textSlotSources`.
- It draws an `ApprovalCardContent` under `TeamsPostShape.approvalCard`, one
  message with Approve and Refuse, and refuses a card under a post's shape or
  a post under a card's (`unknownShape`), or a text past its limit
  (`tooLong`).
- `teamsPostMessages` is the drawing as plain activities, null where it
  can't fit.
- Every text a card holds is a run of the post or its footer: a quote is
  one TextBlock per line, a fence keeps its indent, a table with `\|` in a
  cell or a row longer than its header is drawn as written, text of only
  blank lines is read with `\n` line ends, and a split table's later
  pieces fall back to their own rows alone.
- A post too long is refused, never cut off: the cut-off note is gone.
- Removed: `TeamsPostRequests`, `teamsPostActivities`, `teamsPostRequest`,
  `teamsUpdateRequest`, `TeamsPost`, `teamsPostReadingRule` (now in
  is_teams_vocabulary) and the `teams-post-drawing` program.
- On is_conversation_vocabulary ^0.17.0 and is_teams_vocabulary ^0.3.0.

## 0.2.1

- On is_web_request_vocabulary ^0.14.0 and is_conversation_vocabulary
  ^0.14.1. Request bodies are `TextRequestBody`; a drawn activity that
  isn't interchange text is refused with an `ArgumentError`, never sent.
  `teams-post-drawing` refuses a post request whose body isn't text, so a
  built file can't pass through a post.

## 0.2.0

- Breaking: on is_account_vocabulary ^0.2.0, which replaces
  is_sign_in_vocabulary. `teamsPostRequest`, `teamsUpdateRequest` and
  `TeamsPostRequests` take an `Account` where they took a `SignIn`, and
  `teams-post-drawing` takes `--account` where it took `--sign-in`.
- Requires is_conversation_vocabulary ^0.14.0 (a post grant's `asAccount`),
  is_model_vocabulary ^0.10.0, is_web_request_vocabulary ^0.13.0 (a
  request's `account`) and is_teams_vocabulary ^0.2.0.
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
