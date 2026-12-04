# Tools of 2048

They check `2048.sh` against a model of the original game, and play it in a pseudo-terminal. They need python3;
`playtest.py` also needs [pyte](https://github.com/selectel/pyte) (`pip install pyte`) and the terminal driver of
STALK's tools, [`../../stalk/tools/human.py`](../../stalk/tools/human.py).

| File | |
|---|---|
| `compare.py` | a model of the game written after the original's JavaScript (`GameManager.prototype.move`: every tile, from the far side, goes as far as it can and merges with the tile it meets if that one has its number and was not made by a merge in this move), and the same commands played on it and on `2048.sh` with `GAME2048_TEST=1` (see the top of `2048.sh`); the board, the score, the win, the end and the new tile must be the same after every command. `--cases` tests the rules one by one from given boards; `--random N` plays N random games of 20 to 1500 commands, moves, new games and keep going among them, some from boards near a win or near the end |
| `playtest.py` | `2048.sh` as a player meets it: `-h`, a terminal too small, moves by the arrows, WASD, HJKL and 8 4 6 2 (the boards checked against the model), the colours of 256 and of 24 bits, a new game asked and refused and begun, a win and keep going, a game over and try again, the best score kept and read, a resize to bigger, to too small and back, Ctrl-Z and `fg` in a shell, Esc twice, Ctrl-C, the terminal left as it was |

    python3 2048/tools/compare.py --cases
    python3 2048/tools/compare.py --random 100
    python3 2048/tools/compare.py -v --seed 5 LURDDL
    python3 2048/tools/playtest.py

The new tile comes from the generator `2048.sh` uses, a 31-bit LCG of which the high 15 bits are taken: first the
number (a 4 when the draw out of 10 is 0), then one of the empty cells counted row by row. The original drew with
`Math.random()`, the number first too, and counted the cells column by column; that changes which game a seed gives,
not the odds.

## What was checked

`compare.py --cases`: the 14 cases. `compare.py --random 300 --seed 2026`: 137820 commands, among them 408 games
played to the end, 12 wins and 2 kept going - the same state after every one in `2048.sh` as in the model.
`playtest.py`: all its 39 checks.
