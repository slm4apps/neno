# Programs for the terminal

A Neno program does not have to be a server. This page covers what a game or a tool in a terminal needs: a start, variables,
loops, buffers, your own phrases, and the `terminal` plugin for the screen and the keyboard.

## The shape of a program

```
use the terminal plugin

make a buffer of 100 bytes as board

define "double" taking n
  calculate the n times 2 as n
  give back the n

when the program starts
  do "double" with 21 as answer
  log the answer
```

Order: `use` lines, then buffers, then `define` phrases, then one `when the program starts` block. Indent by two spaces.
There is no `serve on port` line in a terminal program. The program ends when the last line of the start block is done.

## One step per line

- `remember 5 as count` makes or changes a variable. Always write `the count` when you use it.
- `calculate the count plus 1 as count`. One operation per line: `plus`, `minus`, `times`, `divided by`, `remainder`.
  There are no brackets and no longer sums: use a second line. `divided by` can give a decimal; take the `remainder` away first.
- No negative number may be written (`remember -3 as n` stops the build). Make one with `calculate 0 minus 1 as below`; a `minus` that goes below zero gives `-3` and later lines read it as a number.
- The name after `as` on a `round` line is sometimes misread: `as r1` came back as `ri` and `as onedp` as `oneda`, and the build stops with "the model wrote the text ...". The short name `r` worked.
- Names are lowercase letters, digits and `_`. These words cannot be names: a, at, first, have, less, more, none, field, the, as, is, to, of, from, with, and, or.

## Choices

```
if the count is 3
  remember 0 as count
otherwise
  calculate the count plus 1 as count
if the count is more than 9, remember 9 as count
if the count is at least 5, give back 1
```

Tests: `is`, `is not`, `is more than`, `is less than`, `is at least`, `is at most`. The right side is a number or `the NAME`.
There is no `otherwise if`: put an `if` inside `otherwise`, or use several `if` lines. For "and", put one `if` inside another.

## Loops

```
remember 1 as going
repeat while the going is 1
  remember 0 as going

for each i from 0 to 9
  log the i
```

There is no `break`: change the variable in the `repeat while` line. The end number of `for each` is included.

## Buffers

A buffer is a row of bytes (numbers 0 to 255), counted from 0. `the part of the text from 2 to 5` gives bytes 2, 3 and 4 (the end is not included), `the length of the text` counts bytes, and `for each b in the board` walks the bytes.

- `make a buffer of 100 bytes as board`
- `put the byte 35 at the spot of board`, also `put the byte the c at 7 of board`. Work out the place on a line before.
- `remember the byte at the spot of board as c`

Reading or writing outside the buffer stops the program. Useful bytes: 10 end of line, 32 space, 35 `#`, 61 `=`.

In a text, one backslash is written as two: `"/ \\"` is slash, space, backslash.

## Your own phrases

`define "name" taking x and y`, or `taking x, y and z`. Call it with `do "name" with 1 and the y as result`, or
`do "name" with the x, 5 and the z as result`. It must take at least one value and end with `give back`.
A phrase has its own variables. It can use the buffers made at the top, and you can also pass a buffer: `do "name" with the board and 3 as z`.
When you do not need the answer, still write `as z`.

## The terminal plugin

| Call | What it does |
|---|---|
| `do "term.open" with 0 as z` | prepares the screen and the keys; call it once at the start |
| `do "term.close" with 0 as z` | puts the terminal back; call it once at the end |
| `do "term.clear" with 0 as z` | wipes the whole screen |
| `do "term.fill" with the board, 100 and 32 as z` | sets the first 100 bytes of the buffer to 32 (spaces) |
| `do "term.put" with the board, the spot and "[o]" as z` | copies a text into the buffer from that place on |
| `do "term.number" with the board, the spot and the score as z` | writes a whole number as exactly 5 digits |
| `do "term.show" with the board and 100 as z` | draws the first 100 bytes on the screen, from the top left corner |
| `do "term.key" with 0 as k` | the key that was pressed, or 0: 32 space, 113 q, 114 r. It does not wait |
| `do "term.wait" with 50 as z` | waits 50 milliseconds |
| `do "term.random" with 10 as n` | a random number from 0 to 9 |

A screen of 60 columns and 10 rows is a buffer of 610 bytes: every row has 61 bytes, the last of them is the byte 10.
The place of row `y`, column `x` is `y times 61 plus x`.

## A program file for the Mac

`tools/native/machwrite.py PROGRAM.neno OUT` makes a program for a Mac with Apple silicon. It starts on its own, with no emulator:

    python3 tools/native/machwrite.py examples/games/boxy.neno boxy
    ./boxy

The terminal plugin has a second file, `plugins/terminal.macos.neno`, with the phrases that ask a Mac for other things than Linux.
Your program stays the same on both. The build calls `codesign`, because a Mac with Apple silicon starts signed programs only.
