# Super Star Trek

    bash sst/sst.sh

The U.T. "Super Star Trek" of 1977 as PDP-11 terminals played it: a galaxy of 8×8 quadrants of 10×10 sectors,
a Klingon invasion force in it with its Commanders and, from the Good level up, a Super-commander; Romulans;
the starship Enterprise, a few starbases and a deadline. You scan, move under warp or impulse power, fire
phasers and photon torpedoes, raise shields, dock, rest, call a starbase for help, orbit planets, beam down
for dilithium crystals or fly there in the shuttle craft Galileo, and, if all else fails, try the experimental
death ray; the Klingons fire back, their Commanders hunt you and besiege your bases, stars go nova and
supernova, time warps throw you about. It is a game of slow teletypes: commands are typed, the answers are
lines of capitals.

```
  COMMAND ? SRSCAN

   1 2 3 4 5 6 7 8 9 10
 1 . .   . . . . . . .  STARDATE      3100.0
 2 . . . . . . . . . *  CONDITION     GREEN
 3 . . . . . . . . * .  POSITION      6 - 2, 10 - 8
 4 . . . . * . . . . .  LIFE SUPPORT  ACTIVE
 5 . * . . . . . . . .  WARP FACTOR   5.0
 6 . . . . . . . . . .  ENERGY        5000.00
 7 . . . . . . . . . .  TORPEDOES     10
 8 . . . . . . . . . .  SHIELDS       DOWN, 100 PCT 2500 UNITS
 9 . . . . . . . . . *  KLINGONS LEFT 2
10 . . . . . . . E . .  TIME LEFT     7.00
```

## Where it comes from

David Matuszek and Paul Reynolds wrote STAR TREK at the University of Texas at Austin in 1973-74, in FORTRAN
for the CDC 6400/6600; Don Smith and Marc Newman modified it and added to it. Its PDP-11 build is `SST.SAV`, an
RT-11 FORTRAN IV program, with its manual `SST.DOC` ("produced for your enjoyment by David Matuszek and Paul
Reynolds with modifications by Don Smith"), both kept at dbit.com in
[pub/pdp11/rt11/games](http://www.dbit.com/pub/pdp11/rt11/games/). Its banner:

```
** U.T. -SUPER- STAR TREK **

LATEST UPDATE-31 MAR 77
ENEMIES HAVE PHOTON TORPEDOES
LOTS OF BUGS FIXED.
```

Its source is lost. `sst.sh` is that program read back from its code: RT-11 FORTRAN IV compiles to threaded
code - each statement a list of addresses of the runtime's routines and their operands - which
[`tools/decomp.py`](tools/) turns back into FORTRAN-like text, routine by routine, overlay by overlay. The CDC
source of 2 March 1977, printed in *STAR TREK: An Implementation Guide* (David Matuszek, Richard Cohen and Paul
Reynolds, "Starfleet Command, Dept. of Computer Sciences, The University of Texas"), gave the names; where the
two differ, `sst.sh` does what `SST.SAV` does. The runtime does its floating point in software, and `sst.sh`
computes as it does, bit for bit - the same rounding, the same sines and logarithms - with the same random
numbers (a 16-bit congruential generator). So a game here is the original's: a tournament number deals the same
galaxy, the same keys give the same hits, the same words typed to the last digit. [`tools/compare.py`](tools/)
runs `SST.SAV` in an emulated PDP-11 under RT-11 and `sst.sh` side by side, and compares their outputs byte for
byte.

The game's FORTRAN does survive in a sibling: its RSX-11 build (`** U.T. "SUPER" STAR TREK **`, "LATEST 6600
UPDATE: 29 DEC 76", "LATEST 11/45 UPDATE: 22 AUG 77") on the DECUS RSX SIG tape of spring 1978, with later
versions of it on the tapes of 1979 and 1980 and in a VMS directory of 1979-96 -
[ibiblio's PDP-11 archive](http://www.ibiblio.org/pub/academic/computer-science/history/pdp-11/) keeps them
(`rsx/decus/rsx78a/311274`, `trek`; see [Where the sources are](#where-the-sources-are)). It is the PDP-11 program some months after `SST.SAV` (31 March 1977),
changed for RSX and grown (a Tholian, the line printer), so it cannot stand in for `SST.SAV`'s source; but its
COMMON ends as `SST.SAV`'s does, not as the CDC one, and most of its routines are the same statements with the
same words. It names what the CDC listing left without a name (the crystals' CRYPROB, the citation's
ICITE and /PLAQ/, HELP's SHUTUP, the orbit's HEIGHT, MOVCOM's KRAWLX and KRAWLY), it shows which of the
original's slips are the game's own (below), it helped aim the hand-set games at the statements nothing had
run, and the citation program below comes from it.

## Playing

    bash sst/sst.sh [-q] [-b BAUD]

It asks for a regular, tournament or frozen game, its length, your level (novice, fair, good, expert,
emeritus) and a secret password (the self-destruct asks for it). At `COMMAND ?` type a command; it can be
abbreviated, and its numbers can follow it on the line or be answered to the questions it asks:

| | |
|---|---|
| `SRSCAN` `LRSCAN` `CHART` `STATUS` `DAMAGES` | the short- and long-range scans, the star chart, the status, the damage report |
| `MOVE` | under warp: `MOVE 1 -0.5` (manual, in quadrants: one right, half a quadrant down), `MOVE A 3 7` (to sector 3 - 7), `MOVE A 2 5 3 7` (to sector 3 - 7 of quadrant 2 - 5) |
| `WARP 6` `IMPULSE` | the warp factor; the impulse engines (slow, cheap) |
| `PHASERS 500` `PHOTONS 2 4 6 4 8` | phasers; photon torpedoes (two, at 4 - 6 and 4 - 8) |
| `SHIELDS UP` `DOWN` `TRANSFER` | the deflector shields |
| `DOCK` `REST 2` `HELP` | dock at a starbase next to you; rest; call a starbase for help |
| `ORBIT` `SENSORS` `TRANSPORT` `MINE` `CRYSTALS` `SHUTTLE` `PLANETS` | the planets |
| `REQUEST` `REPORT` `COMPUTER` `COMMANDS` | a line of the status (`REQUEST ENERGY`), the game's report, travel times, the list of commands |
| `ABANDON` `DESTRUCT` `DEATHRAY` `FREEZE` `TERMINATE` | (whole words only) |

Sectors and quadrants are given row first. The full rules are in `SST.DOC`, the original's manual (the game
says "TO HAVE A MANUAL PRINTED, USE- QUE &SST.DOC"); `sh sst/tools/fetch.sh` says where to get it.

The game types at 9600 baud, as the terminal line would; `-b 300` makes it a teletype, `-b 0` instant. It
pauses where the original did - a couple of seconds before a page of news, and one more after clearing the
screen if you asked for auto-paging - and types its alarms a character at a time; `-q` leaves the pauses and the
slow typing out. Ctrl-C quits.

`FREEZE` asks for a file name and saves the game in the current directory as the original did, its COMMON's
words in five blocks (`NAME.TRK`); a frozen game is started by answering `FROZEN` and the name. The files are
the original's own: one frozen here thaws in `SST.SAV` and the other way round.

`bash sst/sst.sh -a` plays [Tom Almy's later version](#tom-almys-version) instead.

## How close it is

It is meant to be the same program, and where it is not, that is a bug. The checks of [`tools/`](tools/)
compare whole games: some 700 games played by a bot that reads what the original types and answers like a
player (scanning, fighting, travelling to the Klingons, using planets, bases, the computer; several games in a
row), random command sequences, and 127 games started from states set by hand (a frozen game whose words were
changed: the last Klingon in front of you, the time running out, the life support failing, a warp-10 move, a
supernova in the quadrant with the landing party down, a ring of stars going nova around the ship) - all byte
for byte; together they run 99% of the original's statements. What none runs is a few draws of the random
numbers (a torpedo that misfires, the death ray's tribbles), an ending no routine asks for, and a few lines
like them.

What the original does, `sst.sh` does too, its slips included:

- the program's variables are FORTRAN IV's, static: when ATTACK is called again before it is done (its torpedo
  makes a star go nova, the nova pushes the Enterprise out of the quadrant and the enemies there fire as it
  leaves), the first call goes on with what the second left - its place in the list of enemies, its totals,
  its argument;
- overlays are read from the disk afresh, with their first values: PHASER forgets its last answer, MOVCOM its
  last distance, when another overlay was in the same memory in between;
- what the linker left in the memory of the COMMON (text) is the first value of every variable the game
  reads before it sets it;
- the FORTRAN runtime's errors: `?ERR 1 INTEGER OVERFLOW` and the routines it happened in, and the end of the
  program - the game meets one when the Super-commander and a Commander are in a quadrant that counts one
  Klingon, and reads the place of the enemy before the first (the RSX source reads it too: `KX(KLHERE-1)`);
- the Super-commander attacks a base it reaches only if neither its row nor its column is that of the base a
  Commander is attacking (`ISX.NE.BATX .AND. ISY.NE.BATY`, in the RSX source too);
- `DEBUG` (whole word) types a word of the COMMON, and costs the plaque.

Later versions of the game fixed six more of them (see [Where the sources are](#where-the-sources-are)).
`sst.sh` keeps them all, because `SST.SAV` has them:

- HELP called in standard orbit, with a base in the quadrant: the ship re-materializes beside the base still
  "in orbit" - `YOU MUST FIRST LEAVE STANDARD ORBIT.`, not docked - and DOCK refuses until it moves (fixed in
  Dave Sweeney's RT-11 version, 1980);
- HELP does not measure again how far the enemies are once the ship stands beside the base: they keep the
  distances from where the quadrant first put it, until the ship moves, and both sides hit by those (fixed in
  the VMS version, 4 December 1979);
- stars, planets and bases destroyed by enemy torpedoes, or by the novas and supernovas these set off, are
  counted against you as "destroyed by your action" (VMS, 13 June and 5 December 1979; Sweeney's too);
- REPORT tells of a base under attack after the Commander attacking it has left, and of an attack the damaged
  subspace radio never announced (VMS, 25 April 1979);
- the emergency override that fails to leave a supernova's quadrant always says `INSUFFICIENT ENERGY TO LEAVE
  QUADRANT.`, whatever kept the ship there (VMS, 23 April 1979);
- the planet report ends `NO INFORMATION AVAILABLE."`, with a stray quote (VMS rewrote it).

The later versions fix other bugs too, but those came with the RSX build and `SST.SAV` never had them: two
messages cut to 3 and 4 characters (`TORPEDO NEUTRALIZED.`, `SHUTTLE CRAFT NOW SERVING BIG MAC'S.`), a
misspelt variable in the shuttle's code, an ending called without its number, a Romulan that escapes with the
Super-commander, the last Klingon the phasers never touch that the 1979 readme tells of (`SST.SAV` hits them
all), and the Tholian's.

What is not the original's: `FREEZE` and `FROZEN` know only `DK:` and `SY:`, the current directory. And the
citation: a game won well enough at the Expert or Emeritus level offers a "Commodore Emeritus citation", and
the original prints it by chaining to `DK:PLAQUE.SAV` with the score, the Klingons killed per stardate and the
level - a program that is not with `SST.SAV`. The RSX-11 build of 1978 has it, as a routine given the same
three numbers in the same order, and `sst.sh` runs that one: it asks for your name and prints the citation on
the line printer - the Enterprise drawn in E's, "STARFLEET COMMAND BESTOWS TO YOU", your name, "THE RANK OF
"COMMODORE EMERITUS"", the date, the score - up to 114 columns wide. The printer here is the file `PLAQUE.TXT`
in the current directory (`SST_LP=FILE` names another); a line on the terminal says where it went, and the game
ends there, as the original did when it chained. [`tools/plaque.py`](tools/) checks it against that source and
against a citation the routine printed in 1992.

## Tom Almy's version

    bash sst/sst.sh -a [-q] [regular | tournament N | frozen FILE] [short | medium | long] [novice | ... | emeritus] [PASSWORD]

The game grew after 1977; the PDP-11 version Tom Almy played in the late 1970s says "Latest update-21 Sept 78".
Its FORTRAN is lost too; what was kept is Almy's conversion of it into C, made in 1995 from a listing he had
saved, with additions of his and of later versions (the Tholian and its web, the deep space probe...).
`almy.sh` is his program as he left it in 2015, in bash - [ALMY.md](ALMY.md) tells its story and how it was
checked; its tools are in [`tools/almy/`](tools/almy/).

## Where the sources are

Every file below was there in December 2026. If a place is gone, a copy may still be found by its name (the
names below are rare), by its size, or by its SHA-256.

**The game of 1977**, `SST.SAV` (95232 bytes) and its manual `SST.DOC` (59046 bytes): dbit.com,
[pub/pdp11/rt11/games](http://www.dbit.com/pub/pdp11/rt11/games/), beside the RT-11 Dungeon (`dungeo.sav`,
`dtext.dat`, `dindx.dat`, `dsave.dat`). [`tools/fetch.sh`](tools/fetch.sh) gets them and checks their SHA-256
(`sst.sav` c70e80a3..., `sst.doc` 61c23eff...).

**The CDC source of 2 March 1977** is printed in *STAR TREK: An Implementation Guide* (above).

**The RSX-11 sources and their later versions** are in ibiblio's PDP-11 archive,
[`pub/academic/computer-science/history/pdp-11/`](http://www.ibiblio.org/pub/academic/computer-science/history/pdp-11/)
(ibiblio was metalab.unc.edu and sunsite.unc.edu before; it serves these by plain http):

| Directory | What it is | Rare names in it |
|---|---|---|
| `rsx/decus/rsx78a/311274/` | the DECUS RSX SIG tape of spring 1978: the RSX-11 build, FORTRAN IV-PLUS, "LATEST 11/45 UPDATE: 22 AUG 77" | `startrk.ftn`, `cramshp.ftn`, `crmsena.ftn`, `movetho.ftn`, `plaque.ftn`, `trekots.bld`, `ref.doc` |
| `rsx/decus/rsx79a/307006/` | the 1979 tape: the same for RSX-11M's FOR compiler, with a pager for the rules | `rules.ftn`, `startrek.man`, `read.me` |
| `rsx/decus/rsx80a/310121/` | a 1980 tape: Dave Sweeney's version for RT-11 (DCIEM, Downsview, Ontario) | `startr.for`, `crysta.for`, `deathr.for`, `sstlnk.com`, `sstfor.com` |
| `rsx/decus/rsx80b/303041/` | the other 1980 tape: Cassius Smith's for RSX-11D (TRW), names cut to six letters | `trkntnoli.cmd`, `treklst.bld`, `trek.hed`, `lstonly.cmd` |
| `trek/` | the VMS version: changed through 1979 (its routines' headers date each change), the directory of 1996 | `trtrek.for`, `trekcom.for`, `tremexit.for`, `trcramsp.for`, `trplaque.for`, `plaque.dat`, `trek.pack` |

Copies of the same tree seen in December 2026:

- `ftp://freevms.nvg.org/pub/mirrors/metalab.unc.edu/computer-science/history/pdp-11/` - a mirror of
  ibiblio's tree (its `plaque` files have ibiblio's sizes);
- `ftp://ftp.maltedmedia.com/coco/Z80cpu.ea/z80cpu.eu/mirrors/oldcomputers.dyndns.org/cdrom/rsx11/` - the
  DECUS directories (`rsx78a/311274/`...), by its path from a CD-ROM of the RSX SIG tapes, with CR LF line
  ends: each text file is larger by its number of lines (`plaque.ftn` 4290 bytes, not 4187).

Some checks, for the copies with LF line ends (ibiblio's): `rsx78a/311274/plaque.ftn` 4187 bytes, SHA-256
9c4c1cf5...; `rsx78a/311274/startrk.ftn` 9085 bytes, feec2cc6...; `trek/plaque.dat` 2924 bytes, 51af9345...;
`trek/trtrek.for` 8777 bytes, a7d0b90f...; `rsx80a/310121/startr.for` 9155 bytes, aed996bd....
[`tools/fetch.sh`](tools/fetch.sh) gets `plaque.ftn` and `plaque.dat` and checks them in full.

Finding them with an FTP search engine (these were found with [mmnt.ru](https://www.mmnt.ru/), a search over
the listings of public FTP servers):

- search for an exact file name, not a word: `plaque` finds some 1800 files, nearly all pictures and music;
  `plaque.ftn`, `startrk.ftn`, `cramshp.ftn` or `trplaque.for` should find little but this game. Its routines
  have unusual names - `crmsena`, `cramloc`, `movetho`, `timewrp`, `autover`, `dreport`, `trcramsp`, `tremexit` - and
  any of them, with `.ftn`, `.for` or `tr...for`, is a good search;
- from a hit, "Find same size files" finds the same file under another name or path (4187 and 4290 bytes for
  `plaque.ftn`), and "Search this site only" lists the rest of a server;
- the directory names are the DECUS tape and the owner's number - `rsx78a/311274`, `rsx79a/307006`,
  `rsx80a/310121`, `rsx80b/303041` - and the copies above keep them, so a web search for `311274 startrk`
  or for the path may find one too;
- a server that is gone may still be in the Internet Archive's [Wayback Machine](https://web.archive.org/):
  try the ibiblio addresses above there.

## The files

- `sst.sh` - the game of 1977.
- `almy.sh`, [ALMY.md](ALMY.md) - Tom Almy's version.
- [`tools/`](tools/) - `SST.SAV` in an emulated PDP-11 beside `sst.sh`: the comparisons, the bot, the
  decompiler, the floating point; [`tools/README.md`](tools/README.md) says what each does.
