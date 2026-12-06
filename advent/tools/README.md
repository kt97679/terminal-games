# Tools of Adventure (ADVENT)

They fetch the original, list it, make `advent.sh`'s data from it, run it beside `advent.sh` and compare them, and
play `advent.sh` in a pseudo-terminal. They need python3 and [pyte](https://github.com/selectel/pyte) (`pip install
pyte`), and STALK's tools: [`../../stalk/tools/rt11play.py`](../../stalk/tools/) (the PDP-11 and RT-11, with the
FP11 that FORTRAN IV's code needs: `--fpu`), `rt11ls.py` (the disk), `human.py` (the pseudo-terminal) and
`disasm/pdp11dis.py` (the disassembler).

| File | |
|---|---|
| `fetch.sh` | downloads `rk6.dsk` ([kotofay337/pdp11games](https://github.com/kotofay337/pdp11games), at the commit these tools were checked with) and takes `ADVENT.SAV`, `AINDX.DAT` and `ATEXT.DAT` from it, checked by their SHA-256; they are not kept in the repository (their copyright is not known) |
| `listing.py` | the program's code, part by part: the root (the runtime, and the routines from 21134: A5TOA1, VOCAB, DSTROY, JUGGLE, MOVE, PUT, CARRY, DROP, BUG, INIRND, RND, SPEAK, PSPEAK, RSPEAK, GETIN, YES, SAVEGM, RSTRGM) and the two overlays read to 060540: 1 the start, 2 the main program - Woods' |
| `adventorig.py` | the original in `rt11play.py`'s PDP-11 on a script, as `advent.sh`'s test mode (`ADVENT_TEST=1`) runs: the keys of the lines the program reads, RT-11's line mode modelled (the echo, Delete, Ctrl-U, the line given after Return); the date (its random numbers); a saved game to restore; it gives the output and the saved game left |
| `mkdata.py` | `advent.sh`'s data block: the COMMON as the original has it at its first question (the arrays and the words by Woods' names), and the texts of `ATEXT.DAT`; `--check` compares it with the block in `advent.sh` |
| `asave.py` | the saved game's file (`ASAVE.DAT`; `AINDX.DAT` is one too): read and written as RT-11 FORTRAN does, and its variables, with the objects moved as the program moves them |
| `compare.py` | the original and `advent.sh` on the same scripts, every byte of the output and of the saved game: `--bot N` games of a player that reads the original's memory (into the cave or not; motions from its location's travel table, new places first; takes, drops, the lamp, the inventory, the score, saves and restores, random words, junk lines; it answers the questions); `--state N` games restored from saved games made up with `asave.py` (the player anywhere, the treasures in the building, carried or seen, objects about, the dwarves near, the cave closing or closed, hints due, the last life, brief), then the player; `--play LINE...` lines typed, shown; `--script FILE` one, `-v` shows where they part |
| `playtest.py` | `advent.sh` as a player meets it: the options, no terminal, the first question in Russian, Latin letters typed as Cyrillic ones, Latin capitals shown small, Delete, Ctrl-U, the instructions at 4800 and 9600 baud (timed), Cyrillic typed, a game saved in `~/.advent` and restored, Ctrl-Z and `fg`, the score and the end, a restore with nothing saved, `-b 0`, Ctrl-C, the terminal as it was |

    sh advent/tools/fetch.sh
    python3 advent/tools/compare.py --bot 10
    python3 advent/tools/compare.py --state 20
    python3 advent/tools/compare.py --play нет войди 'возьми лампу'
    python3 advent/tools/playtest.py

## How it was read

The program is RT-11 FORTRAN IV compiled to inline FP11 code, overlaid. A routine starts with `JSR R4,6674` and
its descriptor (its arguments are copied to its locals); the runtime's calls do the I/O: 5604 a formatted WRITE (the
format: compiled - 0236 and a count a literal, 022 an I field, 010 `/`, 012 `$`, 006 the end), 7300 and 7450 the
unformatted READ and WRITE, 10362 and 7014 a word and an array, 5260 the statement's end. The main program in
overlay 2 is Woods' 350-point Adventure (`advent.for` of [Quuxplusone/advent](https://github.com/Quuxplusone/advent),
`WOOD0350`): his statement functions first, then his labels in his order - so `advent.sh` follows his source, with
the addresses of the COMMON's variables found by their use, and each section checked against the code: its message
numbers, percentages and tables, and what the Russian version changed:

- the vocabulary: VOCAB compares the first four letters (two words), and the main program compares numbers where
  Woods compared words, except ENTER and WEST, kept in Latin; no SAY's second chance (Woods' VERB=SAY after "SAY
  WHAT?"), no MAGIC, DEMO, SAVED, HOURS of his;
- the random numbers: SYSLIB's RAN (RANDU: S × 65539 mod 2^31, the value cut to 24 bits) seeded by INIRND with the
  month and the day OR'd with the year from IDATE - which takes the month's 5 bits from bit 10 of RT-11's date, so
  the age bits make it 16 more from 2004 on; RND(N) is IFIX(RAN × N), PCT(N) RND(100) < N;
- FORTRAN's .AND. and .OR. call every function in them: PCT is called in `IF (LOC.EQ.33.AND.PCT(25)...)` whatever
  LOC is - each such call takes a random number (the description of every place, WEST, the travel table's 0%
  conditions, the dwarves);
- GETIN reads 20 characters; the first word's letters are decoded from the line's start (blanks before it are part
  of it); YES knows YE, Y, NO, N and ДА, Д, НЕ, Н;
- the output: A5TOA1 writes a word typed (its pairs, none of two blanks) and a tail, a record of its own (`?` and
  `.` with a NUL, where .PRINT stops with CR LF: the blank line after "I SEE NO ... ."); the runtime sends a line's
  line feed before the next line (none after a READ, none for `$`), the program's last line has none;
- the score command shows the score and asks whether to end (Woods' 8241); the verbs 30-32 are the port's own:
  SAVEGM, a message (201), RSTRGM;
- SAVEGM and RSTRGM write and read the COMMON in 13 records (`asave.py`): the overlay's locals (LIMIT, OLDLC2,
  WZDARK...) and the random numbers are not in them; RSTRGM checks two words of the first record against its own and
  says "ФАЙЛ СТАРЫЙ , ВОССТАНОВИТЕ ФАЙЛЫ." if they differ.

`mkdata.py` takes the data from the running original rather than from the files: overlay 1 reads `AINDX.DAT` (the
COMMON as a saved game) and finds the objects' and verbs' numbers by their Russian names - one of which, ПИРА for the
pyramid, finds the pirate (30) first.

## What was checked

`compare.py --bot 20 --lines 600 --seed 5`: 20 games (up to 449 lines, 22 places) - the same. `compare.py --state 30
--lines 150 --seed 9`: 30 games from made-up saved games, scores up to 309 - the same; and one of all the treasures
home, the cave closed, ВЗОРВИ at the right place: 350 of 350, "ПОЗДРАВЛЕНИЯ!!" - the same. `compare.py --state 40
--lines 300 --seed 2`: 40 games, scores up to 330 - the same. The saved games of the original and of `advent.sh` the
same byte for byte in all of them; the disk's ASAVE.DAT of 1994 restores the same. `playtest.py`: all its 24 checks,
the instructions 2.62 s at 4800 baud (the line: 2.52), 1.33 s at 9600 (1.26).

Found on the way: FORTRAN's .AND. calling PCT whatever the other operand; IDATE's month with the date's age bit;
the runtime's NUL-ended records (.PRINT's CR LF); the save files' block format, the buffer not cleared, logicals
written whole (-1) or by their low byte (GAVEUP, DSEEN: 0377); the knife has no texts (a made-up game with it at
hand makes the original read past ATEXT.DAT's end: `--state` leaves it out).
