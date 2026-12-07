# STALK: how its rules were read, and how stalk.sh is checked

`../STALK-RULES.md` is the rules of the 1989 game, read from its code; `../stalk.sh` follows
them. These are the tools that found them and that check both. Python 3; `human.py` (and
so `shcheck.py`, `playtest.py`, `artifacts.py --sh`) also needs `pip install pyte`.

The original binary is not in this repository. First:

    sh fetch.sh

It downloads the RT-11 disk images of the
[soviet-tetris](https://github.com/corkscrewey/soviet-tetris/releases/tag/files) project,
takes `STALK.SAV` and `XONIX.SAV` from `games.dsk`, and makes `STALK.MEM`, the listing and
`strings.json` from them - each checked by its SHA-256; run again, it does nothing.

| File | What it is |
|---|---|
| `rt11play.py` | a PDP-11 (EIS, FIS; with `--fpu` the FP11 - exact, in fractions - for FORTRAN IV's inline code) with the RT-11 calls games need and the 15IE-00-013 terminal translated to a modern one: `python3 rt11play.py STALK.SAV` plays the original (`XONIX.SAV` too); `--sj` (the SJ monitor's keyboard: a poll with no key returns at once and takes RT-11's 111 instructions), `--dir DIR` (files) and `--koi8` (an 8-bit terminal) are for other games of the disks, `--help` says when; the monitor's fixed offsets name the console's registers, and a program's own handler in the keyboard's or the clock's vector gets their interrupts, as RT-11 left them enabled (TETRIS of 1985 and WALL of `rk6.dsk` drive the terminal so); channel 17 is open on the program's own file and the version 1 `.READ` reads its overlays (ADVENT of `rk6.dsk`) |
| `rt11test.py` | the RT-11 calls of `rt11play.py` checked one by one with tiny programs: what each pops from the stack, returns and sets; and the FP11's instructions, its formats, rounding and traps; run it after changing them |
| `stalkref.py` | a Python model of the whole game written from the rules (the executable form of the document); `Game(hi, lo, 'fair')` and `'easy'` have the rules of `stalk.sh -d` |
| `lockstep.py` | plays the original and the model side by side and compares them after every turn: memory and terminal output, byte for byte |
| `batch.sh first last` | many lockstep games, two at a time, results in `runs/` |
| `targeted.py` | three set-up cases the random games rarely reach |
| `shcheck.py` | plays `stalk.sh` and the model side by side, compares the state after every turn, and the screen with `--original-screen` (`stalk.sh -o`); `--difficulty` for `-d`; `--english` for `-e` (the map, the panel and the rows the messages take) |
| `encheck.py` | `stalk.sh -e` read from the script: every Russian text has its English, which fits where the Russian stood, and ENGLISH.md quotes them right; `--list` prints them side by side |
| `batch-sh.sh first last [options]` | many `shcheck.py` games, results in `runs-sh/`; the options go to every game |
| `playtest.py` | `stalk.sh` as a player meets it: quitting, Ctrl-C, Ctrl-Z, a small terminal, keys, death, the next dungeon, the boss key; the title, the help, junk, death and quitting in English; the number read as the original's runtime read it (`Bad integer`, a lone sign, its overflow check) |
| `human.py` | the pseudo-terminal harness used by those two |
| `bot.py` | a player with a sensible strategy that sees only what you see (`--cheat`: knows the map); plays many games, reports wins, depth, causes of death, where energy goes |
| `artifacts.py` | plays with `bot.py` and checks every screen for artifacts (`--fixed`: through `stalk.sh`, looking at its own screen; `--difficulty`) |
| `humansim.py` | a simulated human (novice, informed or expert: sees only the screen, makes people's mistakes, learns, gets fed up) playing evenings of a few games; reports how many end happy, engaged or frustrated, and what difficulty changes (`--tweaks`, `--difficulty`) would do |
| `humansim-runs.sh` | the nine runs behind the table in `../STALK-RULES.md` (*Difficulty*); `humansim-results.txt` holds every run made while choosing `-d` |
| `gentime.py` | when the original shows the messages of the dungeon generation (the times `stalk.sh` waits for) |
| `fetch.sh`, `rt11ls.py` | the binaries and what is made from them; `rt11ls.py IMAGE` lists an RT-11 disk image, `rt11ls.py IMAGE NAME...` extracts files |
| `unpack.py` | writes `STALK.MEM`, the program after its own unpacker has run |
| `mkstrings.py` | writes `strings.json`, every message the game writes, with its address |
| `disasm/stalkdis.py` | the annotated disassembly: `python3 disasm/stalkdis.py STALK.MEM disasm/names.txt > disasm/stalk-full.dis` |
| `disasm/v.py start end` | a part of the listing with the compiler's idioms folded (`MAP(...)`, `rnd(a,b)`, `for` loops, strings) |
| `disasm/pdp11dis.py`, `disasm/names.txt` | the disassembler, and names for the globals |

For example:

    python3 lockstep.py --turns 1000 --seed 5 --rich
    python3 shcheck.py --turns 1000 --seed 5 --rich --original-screen
    python3 shcheck.py --turns 1000 --seed 5 --rich --difficulty easy
    python3 humansim.py --persona informed --difficulty fair
    python3 playtest.py
    python3 encheck.py
    python3 shcheck.py --turns 1000 --seed 5 --rich --original-screen --english
    python3 disasm/v.py 035274 035400

`lockstep.py` and `shcheck.py` options: `--seed` (the test player's choices and the game's
count), `--number` (the number typed at the start), `--rich` (start with a
wand, whistle, papyrus, pick, food and a bottle), `--level N` (start on level
N), `--home` (start near the exit with the golden ball), `--dive N` (look for
a ladder after N turns on a level). `STALK_SH=` runs another copy of `stalk.sh`
than `../stalk.sh`.
