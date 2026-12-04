# Tools of the Kalah port

These play the original KALAH in an emulator and `kalah.sh` side by side, and compare them. They need python3 with
[pyte](https://github.com/selectel/pyte) (`pip install pyte`), and the PDP-11 emulator of STALK's tools,
[`../../stalk/tools/rt11play.py`](../../stalk/tools/rt11play.py). The original program is not kept here:

    sh kalah/tools/fetch.sh

downloads the soviet-tetris disks and takes `KALAH.SAV` out of `games.dsk`, checked by its SHA-256.

| File | |
|---|---|
| `kalahorig.py` | runs `KALAH.SAV` in rt11play's PDP-11 with a list of lines typed, and records the screen at every line the program waits for (its `.TTYIN` at 20706), before every move (the main loop at 12566) and at the end of every game (12652) |
| `compare.py` | types the same lines into `kalahorig.py` and `kalah.sh -o` (with `KALAH_TEST=1`, see the top of `kalah.sh`) and compares every screen; `--random N` makes N random sessions: who plays each side, the depths (`--depth`, 3 by default), who goes first, and a person's moves, wrong ones among them; `--games G` plays G games in a session |
| `timing.py` | the machine against itself at the given depths, in real time: the original in rt11play.py (a DVK's 500000 instructions a second, a 4800 baud line) and `kalah.sh`, side by side |
| `playtest.py` | `kalah.sh` in a pseudo-terminal as a player meets it: `-h`, a small terminal, Cyrillic and Latin answers, backspace, a game against the machine, a wrong move, Ctrl-Z and `fg`, the key after a game and `-n`, Ctrl-C, the terminal left as it was |

    python3 kalah/tools/compare.py -v Ч М 2 A 3 4 5 1 2 6
    python3 kalah/tools/compare.py --random 40 --depth 3
    python3 kalah/tools/compare.py --random 40 --depth 2 --games 2
    python3 kalah/tools/timing.py 3 3
    python3 kalah/tools/playtest.py

## What was checked

86 random sessions - 3900 moves of the machine and of people at depths 1 to 4, among them sessions of two games and
every kind of wrong answer and move - gave the same 9000 screens in `kalah.sh -o` as in the original. `timing.py 3 3`:
69 s for the game in rt11play, 66 s in `kalah.sh`. `playtest.py`: all its checks.

## How the time was measured

The search's time was counted on the original: the instructions from the call of the search to its return, for every
move of games at depths 1 to 3, fitted to what the search did - 876 instructions a position looked at, 386 an
evaluation, 241 a move tried, 148 a seed moved, 168 a pit with seeds in an evaluation - within 3% for every move
that took more than 0.1 s. A seed drawn took 840 instructions; the delay loop of the program is 2000 × n empty
turns, 26012 + 8000 n instructions (n = 1 after the machine's move, 47 after a game).
