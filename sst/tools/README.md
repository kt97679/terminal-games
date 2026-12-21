# sst/tools - how sst.sh was checked

The original program, the RT-11 `SST.SAV` of 1978, is at dbit.com, which these tools could not reach; and its
FORTRAN source is lost. So `sst.sh` was checked against what it was made from: Tom Almy's C conversion of the
PDP-11 FORTRAN, his `sst.doc`, and the arithmetic of a C program - doubles, libm and glibc's rand(), which Python
has too.

    sh sst/tools/fetch.sh            # Almy's sst.doc into sst/, his C source into sst/tools/almy/ (both checked by SHA-256)
    python3 sst/tools/logic.py       # 18 checks, a few minutes
    python3 sst/tools/playtest.py    # 20 checks in a pseudo-terminal (needs pyte), half a minute
    python3 sst/tools/bot.py 1 10    # ten tournament games played to their end, some minutes each

## logic.py - the arithmetic against the C's

`sst.sh -T math|rand|setup|eval` lets a script reach the game's routines; `logic.py` writes the C's formulas in
Python, line for line, and compares:

- `math`: sqrt, sin and cos, atan2, log, exp and pow of the port against Python's math, to about 1e-9 (sqrt, whose
  results are millionths, to half a millionth);
- `rand`: srand() and rand() against the C library's own, called through ctypes (on glibc);
- `setup`: `choose()`, `setup()` and `newqad()` of 270 tournament games - 30 numbers, three lengths, three levels -
  against [`csim.py`](csim.py), the same C in Python: the galaxy, the bases, the commanders, the Super-commander,
  the planets and their crystals, the Romulans, the Enterprise's place, the quadrant square by square with its
  Tholian, stars and black holes, the enemies' energies and distances, the dates of the first events;
- `tracks`: 1500 torpedo tracks, aimed at random sectors with and without the deviation of a real shot, typed as
  the C types them (`7.7 - 8.0   7.3 - 7.0 ...`), to the last digit;
- `moves`: 1200 moves - to a sector, to a quadrant and sector, manual ones of whole and half sectors - ending in
  the same quadrant and sector as the C's, with the negative energy barrier;
- `phasers`: 300 automatic phaser shots at one to four Klingons, from the same random numbers: every hit typed,
  the Klingons destroyed, those that lose their firepower, the energy spent on empty space;
- `attack`: 300 attacks of Klingon phasers on the Enterprise, shields up and down: the hits typed, the critical
  hits and the devices they damage, the energy and the shields left;
- `texts`: the 743 messages of the C's source (sst/tools/almy, without CLOAK, CAPTURE, SCORE and DEBUG) are in
  `sst.sh`, word for word.

What it found and what was done about it: the C's `bigger`, the larger of a course's sine and cosine, is never 1,
because its angles are made with 0.5235988 for pi/6; on a course along an axis it is 1 - 1e-14 or so, and it
decides a move of 0.15 or 0.25 of a quadrant, so the port takes a billionth off there. A random number times a
small factor, and powers like 0.9 to the distance, lost digits in millionths; they are computed in billionths,
and log and exp in trillionths. After that, one typed number in a few thousand could still differ in its last
digit, where the C's value lies within a millionth of the rounding boundary; the checks allow the energy left
after an attack 3e-5 for that.

## playtest.py - in a terminal

`-h` and a wrong option; a game begun by answering the questions, the short-range scan with the Enterprise in
the sector the game named and the status beside it; QUIT and the questions after it; the same tournament from
the command line, dealt the same; Ctrl-C; HELP PHASERS, its pages, each waiting for a key, with nothing lost at the
page breaks; DESTRUCT and its slowly typed alert, a wrong password; FREEZE, EMEXIT (the screen cleared,
`emsave.trk`, exit status 1) and the frozen game thawed into the same quadrant; the end of the input; no complaint
of bash; the terminal as it was.

## bot.py - whole games

A captain that reads its scans and star charts, fights, docks, flies to the Klingons, explores, and now and then
does the rest - planets, probes, rest, the death ray, the computer, freeze, call - plays tournament games of every
length and level to their end, and fails a game in which bash complains or the game stops answering.
