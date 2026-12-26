# Terminal games

Games from the terminals of PDP-11 computers and their Soviet clones, the PDP-1's Spacewar!, the PDP-8's LUNAR and a
VAX's typing tutor, playable again in a modern terminal: each is one bash script, as close to the original as could be
made.

| Game | The original |
|---|---|
| [Pacman](pacman/) | PACMAN by Glen Hoffing, RCA Government Communications Systems, 1982: RATFOR, RSX-11M, a VT100 |
| [Breakout](breakout/) | BRKOUT, by the same author, the same year and system |
| [Centipede](centipede/) | CNTPED, the same |
| [Missile Command](missile/) | MISSIL, the same |
| [Xonix](xonix/) | XONIX by I.Yu. Nikolaev, NICEVT, 1986: RT-11 on a DVK or SM-4, a 15IE-00-013 terminal |
| [STALK (БРОДЯГА)](stalk/) | STALK, ULPI "Голография", Ulyanovsk, 1989: RT-11, the same machines; in Russian, and in English with `-e` |
| [Mars (МАРС)](mars/) | MARS, author unknown, known by 1988: RT-11, the same machines; in Russian |
| [Kalah (КАЛАХ)](kalah/) | KALAH, author unknown, 1983: Pascal, RT-11, the same machines; in Russian |
| [Patrol (ПАТРУЛЬ)](patrul/) | KOSMOS (PATRUL) by Л.В. Салихов, school 604: a real-time Star Trek, RT-11, the same machines; in Russian |
| [DOCKER](docker/) | a Sokoban for RT-11 by "LAS & Co Inc." in DECUS C; its 54 mazes come from the disk image (`docker/tools/fetch.sh`) |
| [Space Invaders](spcinv/) | SPACE INVADERS for RT-11 (MACRO-11, 1980-1982), from its source |
| [Jumping Jack](jj/) | JUMPING JACK "for PDP-11 computers" by "HELPFOOL ASSISTANT": DECUS C, RT-11, a VT52 |
| [Tetris](tet85/) | TET85, "GAME BY PAJITNOV A.L.", (C) ВЦ АН СССР 1985: Pascal, RT-11, a VT52 |
| [Stado (СТАДО)](stado/) | STADO, «Стадо» by А.Л. Пажитнов (touches by Р.А. Бронштейн), 1988: Pascal, RT-11, the 15IE-00-013; in Russian |
| [Adventure (ADVENT)](advent/) | ADVENT, Crowther and Woods' Colossal Cave (the 350-point version) in Russian, 1991: FORTRAN IV, RT-11, the DVK |
| [Super Star Trek](sst/) | U.T. Super Star Trek by David Matuszek and Paul Reynolds, University of Texas: the PDP-11 build of March 1977 (RT-11 FORTRAN IV), rebuilt from its code; `-a`: Tom Almy's C of a later version |
| [Spacewar!](spacewar/) | Spacewar! 3.1 by Steve Russell and the MIT team, 24 Sep 1962: the PDP-1 and its Type 30 display, drawn in braille dots; a computer pilot added |
| [LUNAR](lunar/) | the Lunar Landing Game by Jim Storer, Lexington High School, fall 1969: FOCAL on a PDP-8/I and a teletype, with FOCAL's arithmetic to the bit; a picture of the descent in braille dots added |
| [TYPIST](typist/) | TYPIST, Harris / Farinon Division, 1982: VAX-11 BASIC under VMS, a VT100 - a touch typing tutor, the first of the line of GNU Typist, with its 23 lessons |
| [Lines](lines/) | Color Lines, Gamos 1992 (DOS): its rules and random numbers, after a reconstruction of LINES.EXE |
| [2048](2048/) | not a port: the puzzle of Gabriele Cirulli, 2014, written in bash with its rules |
| [Snake](snake/) | not a port: a game in C and curses, 2013 |
| [Rocks](rocks/) | not a port: a game in the manner of Atari's arcade Asteroids, 1979, drawn in braille dots |
| [Corral](corral/) | not a port: a game in the manner of Taito's arcade Qix, 1981, drawn in braille dots |
| [Lander](lander/) | not a port: a game in the manner of Atari's arcade Lunar Lander, 1979, drawn in braille dots |
| [Salvo](salvo/) | not a port: an artillery duel, against the computer or two players, drawn in braille dots |
| [Swarm](swarm/) | not a port: a game in the manner of Namco's arcade Galaxian, 1979, one player or two, drawn in braille dots |
| [Tilt](tilt/) | not a port: a pinball table - flippers, plunger, bumpers, slingshots, lanes, drop targets - one player or two in turn, drawn in braille dots |
| [Vault](vault/) | not a port: a maze of corridors and ladders with a running, climbing, jumping figure - a key, a gate, keepers, weapons, treasures - drawn in braille dots among block characters |
| [Trails](trails/) | not a port: light cycles in the manner of the film Tron's, 1982, against the computer or two players, drawn in half blocks |

## Running

    bash pacman/pacman.sh

The games need bash 4 or newer and a UTF-8 terminal of at least 80×24. Each one's README gives its options, keys and
rules, and `-h` lists them.

## Where they come from

The first four were given away by DECUS, the DEC users' society, on its RSX83a tape; their RATFOR sources and
documentation are in [`ftp.nvg.ntnu.no/`](ftp.nvg.ntnu.no/pub/mirrors/metalab.unc.edu/computer-science/history/pdp-11/rsx/decus/rsx83a/312354/),
a mirror of that tape. The ports follow them closely and keep their variable names, so the two can be read side by
side.

XONIX, STALK, MARS, KALAH and PATRUL have no surviving source (for STALK Nikita Zimin has since reconstructed one from
another copy: see [`stalk/README.md`](stalk/README.md)). These versions were rebuilt from the programs themselves, found
on an RT-11 disk image of the [soviet-tetris](https://github.com/corkscrewey/soviet-tetris) project. [`stalk/tools/`](stalk/tools/)
holds what that took - a PDP-11 emulator that plays the originals, a disassembler, a model of STALK and the checks of
`stalk.sh` against it - and a script that downloads the two programs, which are not kept here;
[`mars/tools/`](mars/tools/), [`kalah/tools/`](kalah/tools/) and [`patrul/tools/`](patrul/tools/) play MARS, KALAH
and KOSMOS in that emulator and the bash versions side by side and compare their screens.

DOCKER, Space Invaders, Jumping Jack, Tetris, Stado and Adventure come from the disk image `rk6.dsk` of
[kotofay337/pdp11games](https://github.com/kotofay337/pdp11games) (Space Invaders also from its MACRO-11 source on
another disk); each one's `tools/` fetches the program, runs it in the same emulator and compares the bash version
with it.

Super Star Trek is `SST.SAV` of dbit.com, an RT-11 FORTRAN IV program of 1977 whose source is lost:
[`sst/tools/`](sst/tools/) turns its threaded code back into FORTRAN, runs it in the same emulator beside
`sst.sh` - bots, random and hand-set games - and compares the two byte for byte; its software floating point is
modelled bit for bit. `sst.sh -a` plays Tom Almy's C conversion of a later PDP-11 version, whose port
[`sst/tools/almy/`](sst/tools/almy/) checks against the C's formulas computed in Python's doubles.

Spacewar! is the PDP-1's: its paper tape (Steve Russell's, at bitsavers.org) is run in an emulated PDP-1 by
[`spacewar/tools/`](spacewar/tools/), which fetches it and compares `spacewar.sh` with it point for point.

LUNAR is the PDP-8's: [`lunar/tools/`](lunar/tools/) fetches FOCAL, 1969's paper tape and the program (as Jim
Storer's 1969 listing has it), runs them in an emulated PDP-8 and compares `lunar.sh` with them game for game.

TYPIST is the program of the DECUS VAX SIG tape of fall 1983 and its lessons file, from digiater.nl's OpenVMS
archive: [`typist/tools/`](typist/tools/) fetches them, runs `typist.sh` in a terminal beside a second program
written from the BASIC source and compares their screens; there is no VAX BASIC to run the original itself.

## License

The games, the tools and the documents of this repository are under the [MIT License](LICENSE), except:

- `ftp.nvg.ntnu.no/`: the original DECUS sources, kept as they were distributed;
- `snake/sna.c`: the GNU General Public License, version 2, as its header says;
- the lessons at the end of `typist/typist.sh` (its here-document): the DECUS tape's file TYPIST, as it was
  distributed.

Spacewar! is in the public domain; its credit paragraph is in [`spacewar/README.md`](spacewar/README.md) and in
`spacewar.sh`.

The original games remain their authors'.
