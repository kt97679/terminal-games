# Tools of DOCKER

They fetch the original's files, run the original beside `docker.sh` and compare them, and play `docker.sh` in a
pseudo-terminal. They need python3 and [pyte](https://github.com/selectel/pyte) (`pip install pyte`), and STALK's
tools: [`../../stalk/tools/rt11play.py`](../../stalk/tools/) (the PDP-11 and RT-11), `rt11ls.py` (the disk) and
`human.py` (the pseudo-terminal).

| File | |
|---|---|
| `fetch.sh` | downloads `rk6.dsk` ([kotofay337/pdp11games](https://github.com/kotofay337/pdp11games), at the commit these tools were checked with) and takes `DOCKER.SAV`, `DOCKER.DAT`, `DOCKER.HLP` and `DOCKER.REC` from it, each checked by its SHA-256; they are not kept in the repository (their copyright is not known) |
| `compare.py` | the original `DOCKER.SAV` in `rt11play.py` (`--latin`: the 15IE-00-013 in its Latin set, as the program's small letters want) and `docker.sh` in two pseudo-terminals: the same keys to both, the screens compared after every key (once both are quiet: the emulated original may pause while it reads the mazes before a player's), the list of players compared at the end. Scripts: a name (a known one, a new one, one too long, none, two words), the answer, then keys - at the menu `E`, `H` and two keys, another key or Esc; in the maze the VT52's arrows (`ESC A`-`ESC D`), `E`, `e`, keys that only ring the bell, Return. Half on the original mazes, half on crafted ones: 1-4 small mazes on other rows, of other widths, with trailing and leading spaces, 0-2 boxes, most beside their places, so that random keys finish some; players' lists with players at other mazes, at 0 and past the last. `--script FILE` replays one (`-v` prints a failed one) |
| `playtest.py` | `docker.sh` as a player meets it: `-h`, no `DOCKER.DAT`, a small terminal, a new player, the help (its Russian) and the players, the first maze, today's arrows and `J`, a wall, `E` to the menu and the end, the list written and read again; a crafted maze: a box pushed, onto its place and off it (the count), two boxes in a row, the maze again from its start; a maze done and the next, the last done (no more mazes), the list's order turned round; Ctrl-Z and `fg`, Ctrl-C (the list written), the terminal as it was |

    sh docker/tools/fetch.sh
    python3 docker/tools/compare.py --random 20
    python3 docker/tools/playtest.py

## What was checked

`compare.py --random`: 60 scripts (seed 7) and 40 (seed 3) the same, every screen and the list at the end. Found by
the comparisons on the way: numbers kept in plain arrays as their names (`P_LEVEL[i]=LEVEL`, `MAZE_FIRST[n]=first`:
the list got 0); an arrow at the menu - the original reads Esc alone there and starts the maze, and the letter goes
to the maze; Return - the original's `getchar()` lets it go by; and, in the tools, the original's slower start
(waited for) and the line `rt11play.py` adds at the end (allowed for). `playtest.py`: all its 35 checks.
