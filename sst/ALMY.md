# Super Star Trek: Tom Almy's version

    bash sst/sst.sh -a          (or bash sst/almy.sh)

The Super Star Trek of the PDP-11 terminals as it grew after 1977 ([`sst.sh`](README.md) is the game of 1977): a
galaxy of 8×8 quadrants of 10×10 sectors, a Klingon invasion fleet in it, the starship Enterprise, a few
starbases and a deadline. You move, scan, fire phasers and photon torpedoes, raise shields, dock, call for help,
beam down to planets for dilithium crystals, launch deep space probes; the Klingons fire back and move,
commanders hunt you down and attack your bases, a Super-commander roams the galaxy, Romulans guard their Neutral
Zone, stars go nova and supernova, a Tholian spins its web. It is a game of the days of slow teletypes: commands
are typed, the answers are lines of text.

## Where it comes from

David Matuszek and Paul Reynolds wrote it at the University of Texas in 1973-74, in FORTRAN for the CDC 6600,
loosely after an earlier BASIC Star Trek of the same university; Don Smith and Marc Newman modified it and added
to it. It travelled to PDP-11s in PDP-11 FORTRAN: the build of March 1977 kept at dbit.com is
[`sst.sh`](README.md); the version Tom Almy played says "Latest update-21 Sept 78".

That PDP-11 FORTRAN source has not been found. What survives of it is Tom Almy's conversion into C: he played the
game on a PDP-11 in the late 1970s, made the PDP-11 FORTRAN fit a 56 KB machine with overlays, kept its listing
when he lost the machine in 1979, and in 1995 turned the listing into ANSI C, function by function, keeping its
variable names, its messages and much of its spirit ([almy.us/sst.html](https://almy.us/sst.html)). He added a
few things over the years, most of them taken from a later FORTRAN version or from the DECUS one: the emergency
exit (EMEXIT), the starbase's scanners and radio when docked, the Tholian web of the later version, a better
placing of the starbases, enemies that ram the Enterprise and, at the Expert and Emeritus levels, ordinary
Klingons and Romulans that move, the deep space probe of the DECUS version, a better death ray.

`almy.sh` is Almy's program as he left it in 2015 (a copy of his sources is on GitHub, at
[agiacalone/super-startrek](https://github.com/agiacalone/super-startrek)), in bash, function by function and
line by line - with the additions above, which his program has unless told otherwise, and without those of 2013
that it leaves out unless built with them (CLOAK, CAPTURE, SCORE and the `-f` option that turns the scans
around), and without one line of his debugging that typed "Hit ... energy ..." at every hit on the Enterprise.

## Playing

    bash sst/sst.sh -a [-q] [regular | tournament N | frozen FILE] [short | medium | long] [novice | ... | emeritus] [PASSWORD]

The game asks for a regular, tournament or frozen game, its length, your level and a password (for the self
destruct); the words can be given on the command line too, as the original allowed. A tournament game N is the
same galaxy and the same luck every time - and the same as Almy's program, built on Linux, deals for N. `-q`:
the alerts are typed at once (the original types them a character in 50 ms).

At `COMMAND>` type a command, abbreviated as you like (`COMMANDS` lists them), with its values on the same line or
answering the questions that follow. Sectors and quadrants are given row first: `MOVE AUTOMATIC 3 7` goes to sector
3 - 7 of this quadrant, `MOVE AUTOMATIC 2 5 3 7` to sector 3 - 7 of quadrant 2 - 5, `MOVE MANUAL 1 -0.5` moves one
quadrant right and half a quadrant down, and so does `MOVE 1 -0.5` (numbers alone mean manual). Among the others: `SRSCAN`,
`LRSCAN`, `CHART`, `STATUS`, `PHASERS 500`, `PHOTONS 2 4 6 4 8` (two torpedoes, at 4 - 6 and 4 - 8), `SHIELDS UP`,
`DOCK`, `WARP 6`, `REST 2`, `COMPUTER`, `DAMAGES`, `REPORT`, `CALL`, `QUIT`. `HELP <command>` reads the command's
section of Almy's `sst.doc`, which `sh sst/tools/almy/fetch.sh` fetches as `sst/almy.doc` (it is not kept here);
the whole manual is that file. `FREEZE NAME` saves the game in `NAME.trk`, in the current directory, and a frozen game
starts from it; Ctrl-C quits.

## How close it is

The C computes in doubles; bash has integers. A real number of the C is here an integer of millionths, or of
billionths where it decides a sector - the courses, the angles and the tracks of the ship, the torpedoes and the
probe - and sqrt, sin, cos, atan2, log, exp and pow are computed to about a billionth (pow to about 1e-12 inside).
The random numbers are glibc's rand() itself. So the C's formulas give the same results here: the tracks and
moves, the energies, the hits, the times, typed to their last digit. Where a value of the C falls within a
millionth or so of a rounding boundary of its last typed digit, that digit may come out the other way here; the
checks of [`tools/almy/`](tools/almy/) met that once in a few thousand numbers. The game's random choices depend on no such
digit.

What is not Almy's: FREEZE writes a text file of its own (the C wrote its memory as it was), so a frozen game of
his program cannot be thawed here, or the other way round; HELP looks for `sst.doc` in the current directory and
then for `almy.doc` beside `almy.sh`. Where the C reads past the end of an array (the repair of the death ray when docked reads
`damage[16]`, a zero), the port reads the zero.

The C's own slips are kept, as they make the game what it is: "The Enterprisehas been destroyed in battle.", the
Super-commander's move that adds the x step to y, a supernova that checks the quadrant's row against the
Enterprise's column, the commands CLOAK, CAPTURE and SCORE, left out, that are still taken and do nothing (so CA
is not CALL but CAPTURE), and the rest.

## The files

- `almy.sh` - the game.
- [`tools/almy/`](tools/almy/) - `fetch.sh` (Almy's `sst.doc` and C source), `logic.py` (the arithmetic against the
  C's formulas, the messages against its source), `csim.py` (the C's setup in Python), `bot.py` (a captain that
  plays whole games), `playtest.py` (the game in a terminal); [`tools/almy/README.md`](tools/almy/README.md) says
  what each checks.
