# DOCKER

DOCKER - "DIG - Docker Game v01.7 by LAS & Co Inc." - for the terminal, in bash. The original is a Sokoban written
in DECUS C for Soviet PDP-11 clones (the DVK and the SM-4 under RT-11), with its 54 mazes in `DOCKER.DAT`, a help
page in `DOCKER.HLP` and the list of players in `DOCKER.REC`; it is on the disk image `rk6.dsk`
([kotofay337/pdp11games](https://github.com/kotofay337/pdp11games)) and on `rt11_symbol_games.dsk`, the same files on
both. Its author signs as "LAS & Co Inc."; its mazes begin with Sokoban's classic ones (Thinking Rabbit), the first
with some of its walls left out. This version was rebuilt from the program itself, routine by routine; it reads the
original's mazes and help as they are, so they are not kept here: `tools/fetch.sh` takes them from the disk image.

```
                ██████████
                ██      ██
                ██[]    ██
            ██████    []██████
            ██    []    []  ██
        ██████                          ████████████
        ██                  ██████████████    ::::██
        ██  []    []                          ::::██
        ██████████            ██ЯR████████    ::::██
                ██            ██████    ████████████
                ████████████████
          Player : KOS ; Level : 1 ; Boxes :   6
```

## Running

    sh docker/tools/fetch.sh        # once: DOCKER.DAT, DOCKER.HLP (and DOCKER.REC, DOCKER.SAV) from rk6.dsk
    bash docker/docker.sh [name]

It needs bash 4 or newer and a UTF-8 terminal of at least 80×24. Without a name it asks, as the original's C library
did (`NAME:`); a name it does not know asks "Create new player [Y/N]". Each player's maze is kept in
`~/.docker-game.rec` (`-r` for another file), in the original's format; the first time it starts from the disk's list.

| Option | |
|---|---|
| `-d dir` | where `DOCKER.DAT` and `DOCKER.HLP` are (by default the script's folder, then its `tools/`) |
| `-r file` | the list of players (by default `~/.docker-game.rec`) |
| `-h` | the options and the keys |

## Keys

| Where | Key | |
|---|---|---|
| the menu | `E` | the end: the list of players written |
| | `H` | the help, then the players and their mazes |
| | another key | the maze, from its start |
| the maze | the arrows (or, added, `H` `J` `K` `L`) | move, and push a box |
| | `E` | back to the menu |
| anywhere | Ctrl-Z | suspend; `fg` draws the screen again |

## Playing

You are `ЯR`, the docker, in a maze of walls `██`; push every box `[]` onto a place `::`. A box goes only when you walk
into it and the cell behind it is free; two boxes in a row do not move, and nothing is ever pulled. When the last box
stands on a place, the menu comes back and the next key brings the next maze. The bottom line counts the boxes not
on a place yet.

## How close to the original

The screen, the messages and the rules are the original's, and so are its ways:

- A box on its place looks like any other: only the count on the bottom line tells.
- `E` in a maze goes back to the menu, and any key there starts the maze again from its start: the only undo there
  is.
- The list of players is read with each one put at its head, and written from the head: it comes out in the other
  order every time.
- Return is no key at the menu or in a maze (the C library's `getchar()` let it go by), and Esc at the menu is a key
  like any other: it starts the maze.
- After the last maze, "No more mazes ..." and the end; the player's maze is then one past the last, and the next
  game ends at once too.
- A player whose maze is 0 or less goes through all the mazes to the end, as the original's countdown did.

Not as the original: today's arrow keys are read as the 15IE-00-013's (`ESC A`-`ESC D`), and `H J K L` move too; small
letters work at the menu (the 15IE-00-013's KOI-7 N2 keyboard sent capitals); a missing list of players is an empty
one (the original stopped: "No data file on volume"); Ctrl-C writes the list too (the original lost the game).

## How it was checked

[`tools/compare.py`](tools/) runs the original `DOCKER.SAV` in [`../stalk/tools/rt11play.py`](../stalk/tools/)'s
PDP-11, the terminal in its Latin set, beside `docker.sh`, sends both the same keys and compares the screens after
every key and the list of players at the end - on the original mazes and on crafted ones (small, of other rows and
widths, boxes beside their places, mazes without boxes), with players at other mazes, past the last one and at 0;
[`tools/playtest.py`](tools/) plays `docker.sh` in a pseudo-terminal. See [`tools/README.md`](tools/README.md).
