# Space Invaders

SPACE INVADERS for the terminal, in bash. The original is an RT-11 program in MACRO-11; its source names J. C. Venn
(24 March 1980), Mike Brook (the VT52, 4 July 1980), Ken Bell (the VT100, 18 January 1981) and Steve Brecher (levels
of expertise, instructions for the beginner, a new random number generator, the fast spaceship and more, 9-10 March
1982). It came to Soviet PDP-11 clones: `SPCINV.SAV`, its VT52 build, is on the disk images `rk6.dsk`
([kotofay337/pdp11games](https://github.com/kotofay337/pdp11games)) and `rt11_symbol_games.dsk`, and the second has
its source, `SPCINV.MAC`, too. This version is that source, routine by routine and with its names; what it sends to
the terminal is the original's, byte for byte, a tick at a time.

```
 SPACE INVADERS!       Bases:   3  Score:     0    Highest:      0
                          -=O=-

              /-O-\   \-O-/   /-O-\   \-O-/   /-O-\   \-O-/   /-O-\   \-O-/

              /-O-\   \-O-/   /-O-\   \-O-/   /-O-\   \-O-/   /-O-\   \-O-/

              /-O-\   \-O-/   /-O-\   \-O-/   /-O-\   \-O-/   /-O-\   \-O-/

              /-O-\   \-O-/   /-O-\   \-O-/   /-O-\   \-O-/   /-O-\   \-O-/

               \-O-/   /-O-\   \-O-/   /-O-\   \-O-/   /-O-\   \-O-/   /-O-\

               \-O-/   /-O-\   \-O-/   /-O-\   \-O-/   /-O-\   \-O-/   /-O-\



                                        O


           ##**#O    #####     *####     #####     #####     +####
           #####     #####     #####     #####     #####     #####
                         -- --
```

## Running

    bash spcinv/spcinv.sh

It needs bash 5 or newer (for its clock) and a terminal of at least 80×24. It asks for the level of expertise: the
Beginner gets the instructions, three missiles in the air at once and one bomb; the Intermediate two and two; the
Expert one missile against three bombs. The highest score is kept in `~/.spcinv`.

| Option | |
|---|---|
| `-o` | the original's way: the screen drawn at the line's pace, the cursor seen, the game held up by the line (see below) |
| `-b baud` | the terminal line's speed: 4800 (the default, as the DVK's 15IE-00-013 had it), 9600, ...; 0 - no limit |
| `-t ticks` | the clock's ticks a second: 50 (the default: RT-11 on a DVK) or 60 (as on 60-Hz mains) |
| `-h` | the options and the keys |

## Keys

| Key | |
|---|---|
| `,` or the left arrow | the base moves left, and on |
| `.` or the right arrow | the base moves right, and on |
| Space or the up arrow | the base stops and fires |
| another key, or the down arrow | the base stops |
| `Q` | the sound off and on |
| Esc | the end of the game; then Return plays again, Esc quits |
| Ctrl-Z, Ctrl-C | suspend (`fg` draws the screen again), quit |

## Playing

Six rows of eight invaders march left and right and step down at the edges, dropping bombs `O`; your base `-- --`
(`--!--` with a missile ready, by default) fires missiles `!` from behind six barriers, which bombs and missiles
wear away (`#` `*` `+` `-`) and invaders wipe out as they come down on them. An invader is worth 30 points in the
top row down to 5 in the bottom one; a spaceship crossing the top, 50 to 200, and 200 more for a fast one `=*>>>`.
The fewer invaders are left in the row that moves, the faster they march. Each base hit costs one of the three; a
new one waits at the left in its hangar until you move it out (or for 120 ticks). In its hangar, and in the first
columns out of it, the base does not fire: Space only stops it there. Missiles fly one at a time at Expert, two at
Intermediate, three at Beginner, a short while apart; one fired from under a barrier hits the barrier. Shoot a whole
wave and the next comes, with more bombs and more fast ones - and one more base.

## How close to the original

Everything that is on the screen comes from the original's routines in their order: the same characters in the
same places, a tick's output in one piece, the random numbers of its generator (`2053 × seed + 13849`, seeded from
the clock as it started), and its ways - a missile cleaning the smoke of an exploded invader is drawn a line above
itself for that tick; from the third wave on every chance of a bomb is taken (its mask shifted to nothing - "NEVER
GETS TO ZERO", says the comment, but it does); the top row always drops fast bombs.

With `-o` the time is the original's too: the game moves at the clock's ticks, at most one a tick, and its output
goes out through a 4800-baud line with RT-11's 64-character buffer - on the screen a few characters at a time, as
the line sent them, the cursor going from one thing to the next as on the VT52 (which could not hide it; it comes to
rest in the gap of the base). When a tick has more to print than the buffer takes, the program waits for the line,
as it did; keys typed meanwhile wait too, and are taken at the next pass of its loop. Side by side with the original
in `rt11play.py` at 4800 baud, the base goes as far and stops as late after Space. It is jerky, as the original was
at that speed: the invaders move a row at a time, and a row is about 100 characters - 0.2 s of the line, in which
nothing else moves; so the base goes in steps of about 33 ms with a stop of 0.23 s every seven or eight of them.

By default the same game is smoothed. Each tick is drawn at once and the cursor is hidden; in its place, the gap of
the base, a missile `!` shows while one is ready to fire (`--!--`) - not in the hangar, and at Expert not while its one
missile flies. The game keeps the line's
pace, but spread evenly: a row's 0.2 s are paid in equal parts by the ticks till the next row moves, the rest of the
output by the average of the last four ticks - so with all the invaders there the base goes a column every 60-65 ms,
about as far a second as with `-o`, without the stops; as the invaders are shot, the game goes faster, as the
original did. `-b 0` takes the line away: 50 ticks a second, as the program would go with no terminal to wait for.

Not as the original (with `-o` too): today's arrows are taken for `,` `.` Space and a stop (the original took Esc as
the end); small letters are taken as capitals, as the 15IE-00-013's KOI-7 N2 keyboard sent them; an empty answer to
the level is asked again (the original took the next line for it); the highest score is a text file, not
`SPCINV.DAT`.

## How it was checked

[`tools/compare.py`](tools/) runs the original `SPCINV.SAV` in [`../stalk/tools/rt11play.py`](../stalk/tools/)'s
PDP-11 (by `tools/spcorig.py`) and `spcinv.sh` in its test mode on the same scripts - the clock one tick later at
every reading, keys at given ticks - and compares what they send to the terminal, byte for byte: random keys, and a
player that aims and fires (`tools/bot.py`) through many waves; [`tools/playtest.py`](tools/) plays `spcinv.sh` in a
pseudo-terminal, the 4800-baud line's time included. See [`tools/README.md`](tools/README.md).
