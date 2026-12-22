# Chess

Chess against an engine written in Neno (`plugins/chess.neno`). The page only draws the board; the server keeps no
game: every call sends the whole position as a FEN text, and the page keeps the position between calls. Port 8150.

    neno build chess.neno --plugins plugins

## Calls

`POST /api/legal` with `{"fen": "..."}` answers 200 with every legal move of the side to move as plain text, moves
written as from square and to square (such as `e2e4 g1f3`), separated by spaces. The starting position has 20.

`POST /api/move` with `{"fen": "...", "move": "e2e4", "depth": 3}` plays the move, lets the engine answer and replies
200 with a JSON object:

- `fen`: the new position, with the player to move again (after `e2e4` from the start it is White's turn: the side
  field of the FEN is `w`);
- `reply`: the engine's move, four characters such as `e7e5` (empty when the game ended before the engine moved);
- `status`: `playing`, `check`, `checkmate` or `stalemate`;
- `score`: the engine's own judgement in hundredths of a pawn.

The move may be left out (the engine then moves first). The depth is optional (1 to 5, 3 when it is missing or
another number).

## Refused input

Normal chess rules decide what is legal: a move to a square the piece cannot reach, a move of the other side's
piece, or a move that leaves your own king in check is refused. The page only needs to know that the call failed
and what to show, so a refused call:

- answers with a status from 400 to 499;
- has a short message as its text, which the page shows to the player;
- carries no new position (no `fen` and no `reply` field), so the board and the side to move stay as they were.

This holds for a position that cannot be read (for example the text `not a position`, on both calls), for a move
that is not legal (`e2e5` or `e7e5` from the start) and for text that is not a move at all (`zz`). The exact
message and the exact status in that range are not fixed. After a refused move, the same position still has the
same legal moves (20 at the start), and a legal move from it is answered as above.
