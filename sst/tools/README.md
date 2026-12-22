# sst/tools - how sst.sh was read from SST.SAV, and how it is checked

`../sst.sh` is the PDP-11 game `SST.SAV` (RT-11 FORTRAN IV, 1977) read back from its code. These are the tools
that read it and that check the bash program against the original, run in the PDP-11 and RT-11 emulator of
STALK ([`../../stalk/tools/rt11play.py`](../../stalk/tools/)). Python 3.

The original is not in this repository: `sh fetch.sh` says where it comes from and checks the files put in
`orig/` (`sst.sav`, `sst.doc`; for the citation, `plaque.ftn` and `plaque.dat` from ibiblio's PDP-11 archive) by
their SHA-256. `SST_SAV=` names another copy of `sst.sav`, `SST_SH=` another `sst.sh`.

## Reading the program

RT-11 FORTRAN IV compiles to threaded code: a statement is a list of the addresses of the runtime's routines,
each followed by its operands, and the runtime jumps from one to the next (`JMP @(R4)+`). The runtime is
software floating point too - the machine needs no floating-point hardware.

| File | What it is |
|---|---|
| `routines.py` | the segments of `SST.SAV` - the root and its nine overlays, in two overlay regions - and the FORTRAN routines in each (`python3 routines.py` lists them) |
| `decomp.py` | the threaded code back into FORTRAN-like text: `python3 decomp.py all > all.txt` (every routine, some 6000 lines), `python3 decomp.py ov2 PHASER`; `-r` puts each statement's address before it. The runtime's ops (`OPS`) were named by running each in the emulator |
| `syms.py` | the names of the COMMON (from the CDC source's declarations, matched to the addresses) and of its arrays |
| `raw.py`, `dis.py` | the threaded code as words with the ops' names; the native code (the runtime, the MACRO routines) disassembled with STALK's disassembler |
| `gencommon.py` | writes the part of `sst.sh` that turns the COMMON into its 1117 words and back (FREEZE, THAW, DEBUG) and holds the words `SST.SAV` starts with |
| `f11.py` | the runtime's floating point in Python, bit for bit: + - * / with their own rounding, SQRT digit by digit, SIN, COS, ALOG, EXP, ATAN polynomials, X**Y, X**N, FLOAT, IFIX, AINT, the comparisons |
| `fharness.py`, `ftest.py` | the runtime's own routines run in the emulator on random operands against `f11.py` (`python3 ftest.py 20000`: all of them, bit for bit) |
| `fvec.py` | the same operations of `sst.sh` (its functions, taken out of it) against `f11.py` |

## Checking the game

| File | What it is |
|---|---|
| `sstorig.py` | `SST.SAV` in rt11play, its keyboard a script and its clock (`.GTIM`) a number given, a tick more at each reading - as `sst.sh` reads them with `SST_TEST=1` |
| `compare.py` | both on the same lines typed, their outputs compared byte for byte: `python3 compare.py -v "TOURNAMENT 1" SHORT NOVICE PW SRSCAN "PHASERS 300"` (each program in a directory of its own, for FREEZE) |
| `bot.py` | a player of the original: it reads what the original types (the scans, the status, the questions) and answers - scans, fights, travels to the Klingons, orbits planets and mines them, docks, rests, uses the computer, plays again - with random choices; each game's lines are then typed into `sst.sh` and the outputs compared: `python3 bot.py -n 100 -s 1 -k` |
| `fuzz.py` | random command lines, numbers and answers, out of order too: `python3 fuzz.py -n 50 -l 100` |
| `scen.py` | games started from states set by hand: a game frozen by the original, words of its COMMON changed (the last Klingon in front of the ship, the time or the life support running out, a warp-10 trip, a base under attack, the shuttle on a planet...), thawed by both; or a new game typed from the start (`fresh`): `python3 scen.py -n 3`, `python3 scen.py novaring snovalucky` |
| `plaque.py` | the citation, which `SST.SAV` leaves to a program not kept with it (`DK:PLAQUE.SAV`): `sst.sh`'s, the RSX-11 build's PLAQUE of 1978, against that routine's source (`plaque.ftn`: its constants read as the compiler read the lines, the picture line by line) and against `plaque.dat`, a page a later build of it printed in 1992, printed again from its name, date and numbers |
| `chain.py` | the citation's start: `scen.py`'s wins at the Expert and Emeritus levels run in the original to its `.CHAIN` to `DK:PLAQUE.SAV` (what it leaves there printed: the score, the Klingons per stardate, the skill) and in `sst.sh` to its plaque, which must show them |
| `cover.py` | which statements of `SST.SAV` a set of games runs (the threaded code's addresses mapped back to `decomp.py -r`'s statements): `python3 cover.py --scen 2 games/*.txt` |

A difference is printed with the 600 bytes before it, from both programs; `bot.py`, `fuzz.py` save the lines of
a game that differs in `fail/`, and every bot game's in `games/`.

## What they found

The arithmetic: `ftest.py` 150000 random cases of each of + - * / and thousands of each function, and
`fvec.py` 24000 of `sst.sh`'s - no difference. The games: 690 bot games of up to 800 lines (up to a hundred
thousand bytes of output each), about 100 random scripts and 127 hand-set cases, each case played with two or
three clocks, are the same byte for byte. `cover.py` finds a fifth of the bot games and the cases running 4584 of
the 4628 statements of `SST.SAV` (99.0%). The last 52 cases were aimed, with the RSX-11 source beside the
decompiled code, at the 208 statements nothing had run before: the debug lines, CRAMF's negative and too-big
numbers, a nova that destroys a planet (with the landing party on it), throws a Commander into a black hole or
buffets the ship from four sides at once, a supernova that destroys the last Klingons, the Super-commander's
ways to the bases, the questions of SHIELDS, WARP, MOVE AUTOMATIC, PHOTONS asked one at a time... - all the same.
What is left: rare draws (a torpedo that misfires, the crystals lost in an escape, the death ray's tribbles,
GOODBYE-CRUEL-WORLD), an enemy torpedo that pushes the ship into a black hole, a FINISH no routine calls (the
"CAPTAIN KIRK" soup), and some RETURNs that the tracer does not see.

Some of what made the first differences, and what `sst.sh` does about them:

- FORTRAN IV's variables are static. ATTACK's torpedo can make a star go nova, the nova push the ship out of
  the quadrant, and the enemies there fire as it leaves - ATTACK again, before the first is done; the first
  then goes on with the second's variables, its argument too (so its enemies fire only phasers). `sst.sh`
  keeps ATTACK's and MOVE's variables in globals, as the program keeps them in its memory.
- An overlay is read from the disk each time it is called after another of its region: its variables start
  again from what the file holds. PHASER reads an answer it set only in another branch; MOVCOM compares the
  distance of an enemy that fled with the last one set. `sst.sh` follows which overlay is in memory.
- The COMMON in `SST.SAV` is not zeros but text the linker left there; the game reads some of it before it
  sets it (`KX(20)` among them). `sst.sh` starts from the same words.
- PAGE runs on into the second's delay after clearing the screen: three seconds, not two, and three times 66
  readings of the clock.
- The runtime's error table: INTEGER OVERFLOW, FLOATING ZERO DIVIDE and others end the program after naming
  the routines; FLOATING OVERFLOW and SQRT OF NEGATIVE NUMBER are typed three times, the fourth ends it;
  FLOATING UNDERFLOW is ignored. A game met one: NEWQAD, placing the Super-commander after a Commander in a
  quadrant that counted one Klingon, reads the place of an enemy before the first (`KX(0)`, which is
  `QUAD(10,10)`, and `KY(0)`, which is `KX(20)`), and 10 times that overflows.
- DEBUG's variable N is the word at DATE + 2(N - 1), for the integers and the reals alike.
- The RSX-11 build's source (DECUS RSX SIG tape, spring 1978; ibiblio's PDP-11 archive) is a sibling of
  `SST.SAV` from the same PDP-11 port: its COMMON ends as `SST.SAV`'s, ... ISCATE, CRYPROB, ICITE, IPHWHO,
  BATX, BATY, CRACKS(12), which named the words `syms.py` had left as addresses, and most of its routines say
  what `SST.SAV`'s do, word for word. Read beside the decompiled code it shows where a slip is the game's own:
  NEWQUAD reads `KX(KLHERE-1)` when it makes a Commander's quadrant the Super-commander's, and SCOM's
  `ISX.NE.BATX .AND. ISY.NE.BATY`, are in it too.
- The citation: at its `.CHAIN` the original leaves at 510-516 the score, the Klingons killed per stardate (a
  REAL) and the skill - what the RSX-11 PLAQUE takes in `COMMON /PLAQ/ ISCORE, PERDATE, ISKILL`. `chain.py`
  runs two hand-set wins (Expert, Emeritus) in the emulator to the `.CHAIN`, the frozen game's mark cleared,
  and in `sst.sh` with a name typed after: the same output up to it, and the plaque shows the numbers the
  original passes. `plaque.py` finds the routine's text in `sst.sh` and prints the 1992 page again, the same.
