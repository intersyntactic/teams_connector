# Changelog

`is_teams_posting` is one of three packages split from `is_teams_module`
at 0.3.3. Each version is tagged `is_teams_posting-vX.Y.Z`, annotated, on
main.

## 0.3.0

r5: posting says what goes in a card's body, and our side writes the message.

- `drawTeamsPost` answers a drawing request with a `DrawnPost`, the elements of
  each card's `body` at `teamsCardBodyPlace` and nothing else, or a
  `RefusedToDraw`: `UnknownShape` for a layout not Teams' or a conversation it
  won't take, `TooManyMessages` with how many the post would take, `TooLong`
  when the footer leaves no room for the text. It never throws.
- The program `teams-post-drawing` is new: `answer-requests` answers the
  flight director's requests in the logbook, with is_post_drawing_loop, and
  `layout` prints a layout as JSON. It replaces the program of that name,
  which drew one post from stdin.
- `teamsCardBodies` is the drawing as plain data.
- A table with a row longer than its header is drawn as written, since a card
  would lose the rest of the row.
- A post too long is refused, never cut off: the cut-off note is gone.
- Removed: `TeamsPostRequests`, `teamsPostActivities`, `teamsPostRequest`,
  `teamsUpdateRequest`, `TeamsPost` and `teamsPostReadingRule` (now in
  is_teams_vocabulary).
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
