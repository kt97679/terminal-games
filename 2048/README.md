# 2048

2048 for the terminal, in bash. It is not a port: the puzzle of Gabriele Cirulli (2014), written here with its
rules, its palette and its messages.

```
                       2048  SCORE 2752 +8     BEST 2752

                       +-------+-------+-------+-------+
                       |       |       |       |       |
                       |   4   |   2   |   .   |   .   |
                       |       |       |       |       |
                       +-------+-------+-------+-------+
                       |       |       |       |       |
                       |  16   |   4   |   4   |   8   |
                       |       |       |       |       |
                       +-------+-------+-------+-------+
                       |       |       |       |       |
                       |  64   |  32   |  16   |   8   |
                       |       |       |       |       |
                       +-------+-------+-------+-------+
                       |       |       |       |       |
                       |  256  |  64   |  32   |  16   |
                       |       |       |       |       |
                       +-------+-------+-------+-------+

                   Join the numbers and get to the 2048 tile!
                   arrows/WASD/HJKL - move, n - new, q - quit
```

(That is `-a`, plain ASCII; by default the tiles are coloured blocks, as in the original.)

## Running

    bash 2048/2048.sh

It needs bash 4 or newer and a terminal of at least 42×22; the board is drawn in the middle of a bigger one, and
again when the terminal is resized.

| Option | |
|---|---|
| `-a` | plain ASCII and no colours (the default when `TERM` is `linux`, `vt100`, `vt220` or `dumb`) |
| `-c 256` | 256 colours: the original's palette, as near as they come (the default) |
| `-c 24` | 24-bit colours: the original's palette itself (the default when `COLORTERM` is `truecolor` or `24bit`) |
| `-n` | no animation: the tiles do not slide, the new one does not wait a moment |
| `-s seed` | a number: the same seed and the same moves give the same game |
| `-h` | the options and the keys |

## Keys

| Key | |
|---|---|
| the arrows, `W` `A` `S` `D`, `K` `H` `J` `L` (vi), or `8` `4` `2` `6` | move up, left, down, right |
| `n` (or `r`) | a new game; when the score is not 0 it asks first: `y` - yes, `n` - no |
| Space or Enter | keep going after a win; try again after the end |
| `q`, or Esc twice | quit |
| Ctrl-Z | suspend; `fg` brings the game back and draws it again |

## The rules

Tiles with numbers lie on a 4×4 board. A move slides every tile as far as it goes that way. Two tiles of the same
number that run into each other merge into one with their sum, and the sum is added to the score; a tile made by a
merge does not merge again in the same move, so `2 2 2 2` moved left gives `4 4`, `4 2 2` gives `4 4`, and `2 2 2`
moved right gives `2 4` with the 4 at the wall. A move that changes nothing is not a move. After every move a new
tile appears on a random empty cell: a 2, or a 4 one time in ten. The game begins with two of them.

Make a 2048 tile and you win: the game stops and offers to keep going, for 4096 and beyond (no second win is
announced). When no move can change the board, the game is over; if a move makes 2048 and ends the game at once, the
end is what is shown, as in the original.

The best score is kept in `~/.2048`.

## How it was checked

[`tools/`](tools/) holds a model of the game written after the original's JavaScript, which moves the tiles one by one
from the far side as the original does, while `2048.sh` slides a line at a time; `compare.py` plays the same moves on
both and compares the board, the score and the state after every move, and `playtest.py` plays `2048.sh` in a
pseudo-terminal as a player would. See [`tools/README.md`](tools/README.md).
