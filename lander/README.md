# Lander

A game in the manner of Lunar Lander (Atari's arcade game of 1979), in bash, drawn in braille dots. It is not a port:
it is written from the rules every player of that game knows - a lander drifting in over jagged mountains, a few
flat pads among them worth more the narrower they are, a throttle, a limited supply of fuel, the view zooming in as
the ground comes near - and its shapes, numbers and name are its own. (For the lunar lander that began it all, the
teletype game of 1969, see [LUNAR](../lunar/).)

```
SCORE 0     FUEL 1442 TIME 0:07  ALTITUDE 110  →11 ↓1 [####----]     BEST 0



                                             ⢠⣷⡆
                                             ⢡⠛⠃






                                                                              ⡠⠒
                                                                            ⡠⠊
       ⢀⣀⣀⣀                                          ⢠⣤⣤⣤⣤⢄⡀      ⢀⠤⠊⠑⠢⢄⡀ ⡠⠊
      ⢀⠎⠉⠉⠉⠣⡀                                       ⢠⠃x4   ⠈⠉⠒⠢⢄⡠⠒⠁     ⠈⠉
⠑⢄    ⡎ x5  ⠱⣀                                     ⢠⠃
  ⠑⢄ ⡜        ⠱⡀                                 ⢀⠤⠃
    ⠙          ⠈⠢⡀                              ⡠⠊
                 ⠑⠤⠤⠤⠤⠤⠤⠤⠒⠒⠒⠢⢄⡀        ⢀⠔⠑⠢⣀  ⢀⠔⠁
                              ⠈⠑⠒⠤⣀  ⢀⠔⠁    ⠑⠢⠊
                                   ⠉⠒⠁
```

(Seven seconds into a game at 80×24: the lander, turned a step, its engine at half throttle, high over an x5 pad and
an x4.)

## Running

    bash lander/lander.sh

It needs bash 5 or newer and a UTF-8 terminal of at least 80×24 whose font has the braille characters. The field is
the whole terminal but its top line, two by four dots to a character: a bigger terminal gives finer drawing, the same
game. Resizing the terminal resizes the field.

| Option | |
|---|---|
| `-l level` | 1 to 4, 2 by default: the gravity (3, 4, 5, 6 below), how fast the lander comes in, how gently it must land |
| `-s seed` | a number: the same mountains for the same keys at the same moments |
| `-h` | the options and the keys |

## Keys

| Key | |
|---|---|
| ← → or `A` `D` | turn the lander a step (15°) a press; held, a step every other frame |
| ↑ ↓ or `W` `S` | open, close the throttle a notch (eight notches) |
| Space | shut the engine; before a game and after one, play |
| `P` | stop; `P` again goes on |
| Esc, Ctrl-C | the end |
| Ctrl-Z | suspend; `fg` brings the game back |

The throttle stays where it was set: there is no key to hold.

## The rules

The world is 160 units high and 640 wide, and wraps round from side to side; the view shows the whole height and,
at 80×24, 280 units of its width, and moves on when the lander nears its edge. 30 frames a second.

- The ranges: mountains with a corner every 16 units, at most 2 units up for a unit across; four pads,
  each in its own quarter of the world, flat, 10 units wide for x5, 14 for x4, 20 for x3, 28 for x2. Each landing
  or crash brings a new range.
- Gravity pulls the lander down at 0.66, 0.88, 1.10 or 1.32 units a second per second (level 1 to 4). The engine at
  full throttle pushes 2.75 times as hard as level 2's gravity (2.42), along the lander's axis; each notch is an
  eighth of that.
- Fuel: 1500 units at the start; the engine burns 3.75 units a second a notch (30 at full throttle). With none left
  the engine stops.
- The lander comes in at the top of the view, 30% of the way across, drifting right at 11 units a second (8, 14,
  18 at levels 1, 3, 4), upright, the engine off.
- It touches the ground when any part of it does. It has landed if it is upright, both feet are on a pad, and it
  is coming down at no more than 6 units a second (7.3 at level 1, 5 at level 4) and moving across at no more than
  3 (3.8, 2.5). A landing at half those speeds or less is a fine one: 50 points times the pad's figure, and 50 units
  of fuel back. Any other is a hard one: 15 times the figure. Anything else is a crash: 150 units of fuel lost.
- After a landing or a crash, 3.5 seconds; then the next range, or the game is over if the fuel is gone.
- Close to the ground - under 26 units above it - the view zooms in three times, following the lander; above 34
  units it zooms out again.

The top line has the score, the fuel, the time, the altitude (above the ground right under the lander), the speed
across and down (in units a second) and the throttle; the best score, kept in `~/.lander`.

## How it was checked

[`tools/`](tools/) has `logic.py`, which sets up a scene for each rule above and plays it frame by frame without a
terminal (`LANDER_TEST=1`), `playtest.py`, which plays `lander.sh` in a pseudo-terminal as a player would, and
`bot.py`, a simulated player that flies to the pads and lands. See [`tools/README.md`](tools/README.md).
