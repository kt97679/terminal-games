# Tools of Tetris (TET85)

They fetch the original, list it, run it beside `tet85.sh` and compare them, and play `tet85.sh` in a
pseudo-terminal. They need python3 and [pyte](https://github.com/selectel/pyte) (`pip install pyte`), and STALK's
tools: [`../../stalk/tools/rt11play.py`](../../stalk/tools/) (the PDP-11 and RT-11), `rt11ls.py` (the disk),
`human.py` (the pseudo-terminal) and `disasm/pdp11dis.py` (the disassembler).

| File | |
|---|---|
| `fetch.sh` | downloads `rk6.dsk` ([kotofay337/pdp11games](https://github.com/kotofay337/pdp11games), at the commit these tools were checked with) and takes `TET85.SAV` from it, checked by its SHA-256; it is not kept in the repository (its copyright is not known) |
| `listing.py` | the program's code: `pdp11dis.py` from the start and again from every gap after a return or a jump; `tet85.sh` was written from it, routine by routine, under the original's addresses (`fall()` is 6016) - the Pascal compiler's code reads plainly: the globals at R5, a for-loop's variable, bounds and test on the stack, the runtime's routines for write, writeln, multiply, div and mod |
| `tet85orig.py` | the original in `rt11play.py`'s PDP-11 on a script, as `tet85.sh`'s test mode (`TET85_TEST=1`) runs: the keys typed at the given looks at the keyboard (a look is `\037` in the output), more for the reads that wait, `TET.DAT` given and taken back; RT-11's keyboard modelled - its ring, its line mode (the echo, Delete, Ctrl-U, the line given after Return) when the job status word's special mode is off, small letters as capitals; the program's measure of the line and its waits taken out (the time is not compared there: the playtest checks it) |
| `compare.py` | the original and `tet85.sh` on the same scripts, every byte of the output and of `TET.DAT` left: `--random N` scripts of random keys (a table of 0-20 players or none, scores over 32767 too, names with Delete and Ctrl-U, Y and N); `--bot N` runs of a player that reads the original's memory, places each piece where it leaves the glass lowest with the fewest holes, presses a key at random now and then, and after a while only drops till the game ends - then the table, Y, the next level typed with Return; `--script FILE` one, `-v` shows where they part |
| `playtest.py` | `tet85.sh` as a player meets it: the options, a terminal too small; with `-o` the title and its Russian line, the letters changing at the line's pace, the level, the glass, the cursor seen, a piece's fall at level 0 and 2 at 4800 baud (rows a second), 7 9 8 and the arrows, 1, 0, 4, a drop, Ctrl-Z and `fg`, the glass full, the name echoed as capitals with Delete, the table, `y` and the next level typed into a line, `~/.tet85` kept; smoothed (the default): the cursor hidden but at the level, the name and the question, the title's letters changing all at once, a key ending the title at once, the pace at level 0, a key's move drawn at once, four keys typed quickly taken as typed, the piece never half drawn while it moves, turns and falls, a drop, Ctrl-Z and `fg`, the pace at 9600 baud and with no limit; Ctrl-C, the terminal as it was |

    sh tet85/tools/fetch.sh
    python3 tet85/tools/compare.py --random 20
    python3 tet85/tools/compare.py --bot 8
    python3 tet85/tools/playtest.py

## What was checked

`compare.py --random 40 --seed 2`: 40 scripts, 17689 looks at the keyboard, 80 games ended - the same.
`compare.py --bot 4`: 28734 looks, up to 498 full lines and level 9 - the same; `compare.py --bot 16 --seed 3`
(games played to the end, the table, the next game): 36762 looks, 32 games ended, up to 212 lines - the same.
`playtest.py`: all its 50 checks; the pace of the fall 1.43 rows a second at level 0 with `-o` and 1.44 smoothed
(the original's at 4800 baud: 1.43), 1.77 at level 2 with `-o` (1.75), 2.92 smoothed at 9600 baud (2.89), 1.76
smoothed with no limit (1.75); smoothed, a key's move drawn 0.06 s after it was typed (between two rows of the
fall), the next letter of the title after 1.56 s, all at once.

Found on the way: the runtime's reads leave RT-11's special mode off, so the second game's level needs Return; keys
typed on the title are read away with the first; the title's 26th letter is `@`; the score is shown and ranked as a
word without a sign; a key after a drop moves the piece again.
