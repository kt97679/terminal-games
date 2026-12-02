# Tools of the Mars port

These play the original MARS in an emulator and `mars.sh` side by side, and compare them. They need python3 with
[pyte](https://github.com/selectel/pyte) (`pip install pyte`), and the PDP-11 emulator of STALK's tools,
[`../../stalk/tools/rt11play.py`](../../stalk/tools/rt11play.py). The original program is not kept here:

    sh mars/tools/fetch.sh

downloads the soviet-tetris disks and takes `MARS.SAV` out of `games.dsk`, checked by its SHA-256.

| File | |
|---|---|
| `marsorig.py` | runs `MARS.SAV` in rt11play's PDP-11 with the RT-11 calls it needs (the SJ monitor's keyboard call, which never waits; `.GTLIN`; `MARS.DAT` in memory) and a script of keys, and records the screen after every cycle of the game (a pass through its main loop at 10012) and at every question |
| `compare.py` | plays the same script on `marsorig.py` and on `mars.sh -o` (with `MARS_TEST=1`, see the top of `mars.sh`) and compares every screen; `--random N` makes N random scripts of `--frames` cycles in random games and classes |
| `marsbot.py` | a simple player of the original: it reads the saucers from the program's memory, goes under the lowest one, fires, buys rockets |
| `botcompare.py` | whole sessions - menus, passwords, several rounds, marathons, results and records - played by the bot on the original and then by its keys on `mars.sh` |
| `statecmp.py` | for a script saved as JSON (a list of the items above): the first cycle where the original's state - the place in the random table, the saucers, the launcher, the supply of bombs - differs from `mars.sh`'s (`MARS_DUMP=1`) |
| `timing.py` | how long the original's cycles took on a DVK (500000 instructions a second) with a 4800 baud line; `mars.sh` paces its cycles by the model this gave |

    python3 mars/tools/compare.py --seed 1000 --klass 3 --frames 800 --keys '20:6,60:\040,100:5'
    python3 mars/tools/compare.py --random 10 --frames 1500
    python3 mars/tools/botcompare.py 5

## What was checked

`compare.py --random` with 1500 cycles in all five games and all classes, and `botcompare.py` sessions with won, lost
and fled rounds, marathons and several players: the screens of `mars.sh -o` were the same as the original's after
every cycle and at every question.

## Notes from the disassembly

The game runs a cycle as the sequence of its routines (main loop at 10012 of the unpacked program): the autopilot's
random switch (game W), the keyboard, time and services, the autopilot, the count of saucers and the end of the
round, course changes, saucers, rockets, rocket-saucer and rocket-bomb hits, bombing, falling bombs, bomb-saucer hits,
rocket-bomb hits again, bombs on the launcher, the people and the graves, the dying people, new saucers and
explosions, the launcher; then a delay loop of the class. `mars.sh` keeps that order, since the random numbers and
the screen depend on it. Some of what it keeps:

- the random numbers are a table of 10000 bytes 0..100 made at the start of a round from the count of keyboard
  polls at the class prompt (s = 12869 s + 6925 mod 32768, number = ((s >> 8) + 1) × 25 / 32); the walk skips the
  table's first byte and starts again after the last;
- before bombing, a saucer looks at byte 37562 + its column, meant to be a person: past the 14 people it reads the
  count of people and then the program's own code;
- the bombs' supply can go below zero, and the saucers go on bombing;
- the results' shifts of the time and of the computer's services carry bits from one counter into the other;
- a result line with no points is skipped, and the next one is written over its count.
