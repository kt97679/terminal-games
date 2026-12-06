# Tools of Stado (СТАДО)

They fetch the original, list it, run it beside `stado.sh` and compare them, and play `stado.sh` in a
pseudo-terminal. They need python3 and [pyte](https://github.com/selectel/pyte) (`pip install pyte`), and STALK's
tools: [`../../stalk/tools/rt11play.py`](../../stalk/tools/) (the PDP-11 and RT-11), `rt11ls.py` (the disk),
`human.py` (the pseudo-terminal) and `disasm/pdp11dis.py` (the disassembler).

| File | |
|---|---|
| `fetch.sh` | downloads `rk6.dsk` ([kotofay337/pdp11games](https://github.com/kotofay337/pdp11games), at the commit these tools were checked with) and takes `STADO.SAV` from it, checked by its SHA-256; it is not kept in the repository (its copyright is not known) |
| `listing.py` | the program's code: `pdp11dis.py` from the start and again from every gap after a return or a jump. The program is Pascal of the same compiler as Tetris 1985 (globals at R5, every index checked, the same random numbers) with another runtime; its procedures are 1000 (the score), 1310 (does a turtle see a side), 2664 (a step shown), 3440 (random) and the main program at 3534; `stado.sh` keeps those numbers |
| `stadoorig.py` | the original in `rt11play.py`'s PDP-11 on a script, as `stado.sh`'s test mode (`STADO_TEST=1`) runs: the keys typed at the looks at the keyboard of the first question (a look is `\037` in the output), then the keys for the runtime's reads; RT-11's line mode modelled (the echo, Delete, Ctrl-U, the line given after Return) |
| `compare.py` | the original and `stado.sh` on the same scripts, every byte: `--random N` scripts of random lines (sources, 0 and the answers, numbers out of range, signs, commas, letters, overflow, Delete, Ctrl-U, empty lines, the rules or not); `--bot N` games of a player that reads the original's memory and leads the turtle whose turn it is to the exit, now and then a source at random, 0 and N, till all are out; `--script FILE` one, `-v` shows where they part |
| `playtest.py` | `stado.sh` as a player meets it: the options, a terminal too small, the title, `y` echoed as `Y`, the rules, the two tables sliding at 4800 and 9600 baud (timed), the pen, the score, PLEASE, a source and the turtles it moves, 9, letters (the runtime's warning), a Cyrillic letter echoed, Delete, Ctrl-Z and `fg`, 0 and N, 0 and y, Ctrl-C, the terminal as it was |

    sh stado/tools/fetch.sh
    python3 stado/tools/compare.py --random 20
    python3 stado/tools/compare.py --bot 10
    python3 stado/tools/playtest.py

## What was checked

`compare.py --random 100 --seed 4`: 100 scripts, 2166 questions - the same. `compare.py --bot 30 --seed 3`: 30
games, 2026 questions, up to 3 turtles led out in turn, 12 of them to the end - the same. `playtest.py`: all its 22 checks; the
slides 2.80 s and 2.76 s after the tables' titles show (the line: 2.85 and 2.74), 1.34 s at 9600 baud (1.42).

Found on the way: the codes `ETB`, `BS`, `FF`, `NAK`, `DC3` that looked like padding are the 15IE-00-013's own
command set (after `Esc E`), as the UKNC's terminal documents it: `BS` home, `FF` clear, `NAK` CR LF, `DC3` a space
inserted - the tables slide; the random numbers' constants are octal (31425, 15415: Tetris 1985's 13077 and 6925).
