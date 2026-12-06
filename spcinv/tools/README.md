# Tools of Space Invaders

They run the original `SPCINV.SAV` beside `spcinv.sh` and compare them, and play `spcinv.sh` in a pseudo-terminal.
They need python3, [pyte](https://github.com/selectel/pyte) (`pip install pyte`) for the player and the playtest,
and STALK's tools: [`../../stalk/tools/rt11play.py`](../../stalk/tools/) (the PDP-11 and RT-11), `rt11ls.py` (the
disk) and `human.py` (the pseudo-terminal).

| File | |
|---|---|
| `fetch.sh` | downloads `rk6.dsk` ([kotofay337/pdp11games](https://github.com/kotofay337/pdp11games), at the commit these tools were checked with) and takes `SPCINV.SAV` from it, checked by its SHA-256; it is not kept in the repository |
| `spcorig.py` | runs `SPCINV.SAV` in `rt11play.py`'s PDP-11 on a script, as `spcinv.sh`'s test mode runs (`SPCINV_TEST=1`, see the top of `spcinv.sh`): the clock (`.GTIM`) one tick later at every reading, so that every pass of the program's loop is a tick; `.TTYIN` and `.TTINR` from the script; the output as the VT52 got it, `\037` at every reading of the clock. With a player (`bot.py`) the keys are the player's, written down as a script |
| `bot.py` | a player: it reads the screen (the original's output on a pyte screen), goes under an invader of the lowest row, now and then under the spaceship, steps away from a bomb above it, fires; after a game it plays again a few times |
| `compare.py` | the same script to both, the outputs compared byte for byte. `--random N`: random scripts - a level (a wrong answer now and then), the clock and the highest score at random, keys at random ticks (mostly Space, `,` and `.`; Q, another key, Esc with Return or Esc after it), Return now and then for a game that is over; `--bot`: `bot.py` plays the original, its keys then go to `spcinv.sh`; counts what the games went through (waves, spaceships hit, bases lost, ...) |
| `playtest.py` | `spcinv.sh` as a player meets it: `-h`, wrong options, a small terminal, the level asked (again after a wrong answer), the instructions, the screen of a game, the base by `,` `.` and the arrows, a missile, an invader shot, Esc and Return, Esc and Esc, the highest score kept and read again; at 4800 baud with `-o` the first screen's time against the line's, the screen changing a few characters at a time, the cursor seen, `.` and Space (stopping and firing) while the line is busy; at 4800 baud smoothed (the default) the first screen at once, no missile `!` in the base's gap in the hangar and one there out of it (none with `-o`), the cursor hidden in play (seen at the question after a game, and at the end), the base going evenly and about as fast as with `-o`, `.` and Space; Ctrl-Z and `fg` (the cursor seen at the shell, hidden again), Ctrl-C |

    sh spcinv/tools/fetch.sh
    python3 spcinv/tools/compare.py --random 20
    python3 spcinv/tools/compare.py --random 5 --bot
    python3 spcinv/tools/playtest.py

## What was checked

All the same, byte for byte and tick for tick:

- `compare.py --random 40 --seed 21`: 184888 ticks, 184 games, 202 screens of invaders (new games and new waves),
  76 spaceships hit (19 fast ones), 248 bases lost.
- `compare.py --random 40 --seed 31` (with the hangar scripts): 314464 ticks, 195 games, 213 screens of invaders,
  60 spaceships hit (9 fast), invaders drawn on the barriers' lines 15969 times.
- `compare.py --random 8 --bot --seed 11` (of 10; stopped for time): sessions of 1734 to 30558 ticks, the longest
  with 21 screens of invaders - the masks of the bombs shifted to nothing and on.
- a game of 30000 ticks with the base in its hangar: the invaders down to the bottom line (row 23), the barriers
  wiped.

`playtest.py`: all its 43 checks. Found by the first comparison: an assignment with spaces in its subscript
(`x=INV[k * 8 + r1]`) - bash took `*` for the files of the folder and ran one; fixed with `((...))`.

Found by playing at 4800 baud (the first version passed the checks above, which run the line as fast as it goes):
Space did nothing while the line was busy - the script, behind the clock, looked for a key with a timeout of a
microsecond, and bash's `read` gives up on so short a timeout before it reads a key that is there; and the screen
moved in jerks - a tick's output went to the terminal at once, then the script waited for the line. Now the output
goes out as the line sends it, and keys are never read with `read -t`: on a terminal bash's timed `read` loses a key
that comes as the time runs out - about one in twenty, polling as this game polls (3000 keys typed into such a loop
in a pseudo-terminal: 133 lost; with `read -t 0` and a plain `read`: none). The same probe against the original in
`rt11play.py`: the first screen in the same 1.8 s, the base as far right after the same time, and after Space it
stops in the same column.

Then the owner found the movement still jerky - it was the original's: with `-o`, and the original in `rt11play.py`
alike, the base going right with all the invaders there moves in steps of 31-35 ms with a stop of 232-236 ms every
seven or eight steps (a row of invaders, 96 characters, holds the program up; one tick: 12 characters for the base, 4
for the cursor, the 96 of a row every eighth tick). Smoothed (the default), measured the same way: steps of 52-69 ms,
the deviation 3 ms, 61-62 columns in 3.93 s (with `-o`, 60-65 in 3.95-4.0 s).
