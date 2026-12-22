# Terminal games

Life and Boxy run in the terminal and use the terminal plugin. Build them with `--plugins plugins` from the folder
of this repository. Both draw inside the alternate screen and put the terminal back as it was when they end. The
score in Boxy and the generation in Life are drawn with 5 digits (`00042`); the Boxy level is one digit.

## Life

Conway's Game of Life on a board 16 cells wide and 12 high that wraps at the edges. A glider starts in the top left
corner and walks across. The screen is:

- 12 rows of 16 cells, `#` for a live cell and `.` for an empty one;
- a row `GEN 00000` with the number of the generation, starting at 0;
- a row `Q quit  R again`.

Keys: `q` quits with exit code 0. `r` starts again: the board goes back to the first glider and the generation
back to 0. One generation is then worked out before the next frame, so the first frame after `r` shows `GEN 00001`
and the glider one step on, the same as the second frame of a fresh start. For that frame the first four rows
are `................`, `#.#.............`, `.##.............` and `.#..............`; the other eight rows
are all dots. In the first frame of a fresh start the first three rows are `.#..............`, `..#.............`
and `###.............`; the other nine rows are all dots. It stops by itself after 300 generations.

## Boxy

Run through a data centre and jump over what is in the way. The screen shows `SCORE 00000` and `LEVEL ` with their
numbers at the top, the runner (its head is `[o]`), and the line
`SPACE or UP: jump    Q: quit    R: restart` at the bottom. After a crash it shows `GAME OVER` and
`R: try again   Q: quit`. Keys: space or the up arrow jumps, `q` quits with exit code 0, `r` starts again.
