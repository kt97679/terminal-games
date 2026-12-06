# Tools of Jumping Jack

They fetch the original, read it back, run it beside `jj.sh` and compare them, and play `jj.sh` in a pseudo-terminal.
They need python3 and [pyte](https://github.com/selectel/pyte) (`pip install pyte`), and STALK's tools:
[`../../stalk/tools/rt11play.py`](../../stalk/tools/) (the PDP-11 and RT-11), `rt11ls.py` (the disk), `human.py` (the
pseudo-terminal) and `disasm/pdp11dis.py` (the disassembler).

| File | |
|---|---|
| `fetch.sh` | downloads `rk6.dsk` ([kotofay337/pdp11games](https://github.com/kotofay337/pdp11games), at the commit these tools were checked with) and takes `JJ.SAV` from it, checked by its SHA-256; it is not kept in the repository (its copyright is not known) |
| `fulldis.py` | the program's code, all of it: `pdp11dis.py` again and again from the cases of the switches DECUS C made (the sparse tables and the `JMP @T(R0)` ones) |
| `decomp.py` | that listing as rough pseudo-C - the registers and the arguments' stack kept as expressions, so `bput(JX, 4*JFL+3, ' -O  ')` reads as one line; jj.sh was written from it, function by function, under the original's addresses (`move()` is 7422) |
| `jjorig.py` | the original in `rt11play.py`'s PDP-11 on a script, as `jj.sh`'s test mode (`JJ_TEST=1`) runs: the keys at the given looks at the keyboard (a look is `\037` in the output), the name and the answer for the waiting reads, `jjack.dat` given and taken back; it also gives the stray argument of every `rand()` call (below) |
| `compare.py` | the original and `jj.sh` on the same scripts, every byte of the output and the table left in `jjack.dat`: `--random N` scripts of random keys (half of them with a table of 0-20 players, a name of 0-18 characters, all the answers), `--bot N` games played by a player that reads the original's memory (it jumps when a gap is over Jack, steps aside from what comes, walks now and then); `--script FILE` one, `-v` shows where they part |
| `playtest.py` | `jj.sh` as a player meets it: the options, a terminal too small, the first screen, a level's screen, 7 8 9 and the arrows, a bump on the bottom floor, the frames a second at 4800 and 9600 baud, five lives gone, the name (cut at 10 letters, the original's way), the hall of fame, N, the table kept in `~/.jjack`; Ctrl-Z and `fg`, Ctrl-C, the terminal as it was |

    sh jj/tools/fetch.sh
    python3 jj/tools/compare.py --random 20
    python3 jj/tools/compare.py --bot 8
    python3 jj/tools/playtest.py

## The stray argument of rand()

DECUS C's `rand()` takes an argument: when it is not 0, the result's remainder by it. JJ calls it with none, so it
divides by what its caller's stack slot holds - whatever an earlier call left there. `jjorig.py` reads it at every
call, and `compare.py` gives the original's values to `jj.sh` with the script (`g` lines), so that the rest is
compared byte for byte. For play `jj.sh` has its own guess, from where the values came in the emulator (the
instruction that wrote the slot last, over many games): 10356 for a new gap or hazard - a return address that the
score's printing leaves, always; for one that comes round again, 1 (the x pushed when the last one was wiped) or 10356
if the score was printed since. `compare.py` counts how often the guess would have given another random number: 57
of 4260 numbers in the games below (1.3%). On a DVK the clock's and the terminal's interrupts push into that stack
too, so the real machine's values cannot be known; under the emulator, with RT-11's own code not run, they are these.

## What was checked

`compare.py --random 20 --seed 5`: 20 scripts, 182674 looks at the keyboard, 39 screens of a level - the same.
`compare.py --bot 8 --seed 7`: 8 games, 241927 looks, 31 screens of a level (up to the seventh) - the same.
`playtest.py`: all its 22 checks. Found on the way: the table is a record of DECUS C's `fput()` (its length first);
with no file the original clears 440 bytes at an address it has not set (in the emulator 0, the vectors and the JSW,
so `jjorig.py` always gives it a file); and the frames a second (10.7 at 4800 baud with two gaps, the line's 10.0).
