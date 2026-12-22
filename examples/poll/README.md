# Poll

Live voting: 2 to 6 options, a link to share, one vote for each browser, results that the page reads every 2
seconds, and a close button for the person who made the poll. The list work is in `plugins/poll.neno`. Port 8170.

    neno build poll.neno --plugins plugins

Every browser makes itself a token, a text of at least 8 characters. It sends that token as `owner` when it makes a
poll and as `voter` when it votes. Counts are one text with a number for each option, in order, such as `0,2,0`.

## Calls and answers

`POST /api/polls` with `{"question": "Tea or coffee?", "options": "Tea|Coffee|Water", "owner": "TOKEN"}`

- 201 with the poll as JSON: `code` (6 characters), `question`, `options`, `counts` (all 0, such as `0,0,0`) and
  `state` `open`. The owner token is kept to close the poll later and is never sent back in any answer.
- 422 with `ask a question` when the question is empty.
- 422 with `give at least 2 options` or `give at most 6 options` (options are split at `|`).
- 422 with `every option needs a name` when an option is empty (such as `A||C`).
- 422 with `the owner token is too short` when the owner token has fewer than 8 characters.

`GET /api/polls/CODE` answers 200 with the poll (counts and state), or 404 with `no such poll`.

`POST /api/polls/CODE/votes` with `{"voter": "TOKEN", "choice": 1}` (choice 0 is the first option)

- 201 with the poll, the chosen count one higher.
- 404 with `no such poll`.
- 409 with `this poll is closed` when the poll was closed.
- 422 with `the voter token is too short` (fewer than 8 characters).
- 422 with `no such option` when the choice is the number of options or more.
- 409 with `you have already voted` when the same token votes a second time on the poll.

`POST /api/polls/CODE/close` with `{"owner": "TOKEN"}`

- 200 with the poll, `state` now `closed` and the counts kept.
- 403 with `only the person who made the poll can close it` for any other token; the poll stays open.
- 404 with `no such poll`.

The page shows the close button only in the browser that made the poll and only while the poll is open.
