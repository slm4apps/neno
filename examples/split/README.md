# Split

A bill splitter. The sums are done in whole cents by `plugins/split.neno`, so the parts always add up to the total:
the cents that do not divide go one each to the people in order. Saved splits are listed and shared by a code.
Port 8160.

    neno build split.neno --plugins plugins

## Calls and answers

`POST /api/splits` with `{"total": "84.50", "tip": "15", "names": "Ann, Bob, Cy", "shares": "1, 1, 2"}`. The tip
(a percent) and the shares (one whole number for each name, 1 each when left out) are optional.

- 201 with the saved split as JSON: `code`, `total`, `tip`, `names`, `shares`, `tipamount`, `grand` and `amounts`
  (the money of each person in the order of the names, such as `33.34,33.33,33.33` for 100 between three).
  Money is written with two decimals. A tip of 15 percent on 123.45 is 18.52, so the grand total is 141.97.
- 400 with `missing field: names` (or `missing field: total`) when the field is not in the body.
- 422 with one message when the request is not right:
  - `the total must be an amount such as 84.50`
  - `the total must be more than 0`
  - `the tip cannot be more than 100 percent`
  - `give one share for each person, or none`
  - `a share is a whole amount from 1 to 999`

`GET /api/splits` answers 200 with the 20 newest splits.

`GET /api/splits/CODE` answers 200 with one split, or 404 with `no such split`.
