# Tools of Lines

They check `lines.sh` against the original's rules and three of its recorded games, and play it in a
pseudo-terminal. They need python3; `playtest.py` also needs [pyte](https://github.com/selectel/pyte)
(`pip install pyte`) and the terminal driver of STALK's tools, [`../../stalk/tools/human.py`](../../stalk/tools/human.py).

| File | |
|---|---|
| `fetch.sh` | downloads `original/games.json` (not kept here): three games Alex Rembish recorded from the original `LINES.EXE` - the seed, every move with its two clock readings, the final score - from [his reconstruction](https://github.com/rembish/color-lines-game) (`tests/fixtures/games.json`, BSD 3-Clause), at the commit these tools were checked with, checked by its SHA-256 |
| `compare.py` | `--original`: those games played on `lines.sh` (`LINES_TEST=1`, see the top of `lines.sh`): every move must be legal there too and the final score the original's. `--random N`: N games of random moves on `lines.sh` and on a model written here from the reconstruction's notes (`re/NOTES.md`: the random numbers, where a ball lands, the line check with a cross's centre once per line, the order of the placings and checks, the points and the 16-bit clock); the state before every move and at the end must be the same. The player there takes the longest run of its colour it can make, sometimes plays at random, now and then tries an unreachable cell first (it must be refused, with nothing changed); it thinks for seconds mostly, now and then for hours, sometimes across midnight or 18:12:16; some games begin from crafted boards: lines through one empty cell (long lines, crosses), or a board nearly full (the end, fewer than three balls to come) |
| `playtest.py` | `lines.sh` as a player meets it: `-h` and wrong options, a terminal too small, the opening and a move against the model, the cursor by the arrows, WASD, HJKL and 8 4 6 2, a ball taken and put, a refused cell and the bell (and `b`), a line of five: its 10 points, nothing placed after it, the pretender's and the king's columns; `n`, `?`, the mouse, a full board and the top ten, a name typed and kept in `~/.lines`, a new game; with animation: the taken ball bouncing and a ball walking its way; a resize, Ctrl-Z and `fg`, Esc twice, Ctrl-C, the mouse let go and the terminal left as it was |

    sh lines/tools/fetch.sh
    python3 lines/tools/compare.py --original
    python3 lines/tools/compare.py --random 100
    python3 lines/tools/playtest.py

## What was checked

`compare.py --original`: the three games the same (scores 70, 69 and 50; the 69 has a line of five thought over for
3553 seconds, which scored 9). `compare.py --random 300 --seed 8`: 9747 moves, 1250 of them lines, 112 of six or more
and 24 crosses, 232 games to the end - the same state before every move. `playtest.py`: all its 46 checks.

The points are reckoned in integers here and in the model alike, so neither tests the original's 6-byte Reals at an
exact half (after 50 minutes of thought or more); the reconstruction transliterates them (`core/ln_real48.c`).
