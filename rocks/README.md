# Rocks

A game in the manner of Asteroids (Atari's arcade game of 1979), in bash, drawn in braille dots. It is not a port:
it is written from the rules every player of that game knows - a ship among drifting rocks that break when shot,
saucers that cross and fire, space that wraps round - and its shapes, numbers and name are its own.

```
SCORE 0       SHIPS 3  WAVE 1   BEST 0
         ⢠⠒⠉⠁  ⢣
         ⠸⡀     ⡱                ⠐
          ⠈⠢⡀⢀⣀⠤⠃                   ⠄
            ⠈⠁
                                        ⢀                    ⢀⡠⠤⣀
                                                             ⡎   ⠑⢢
                                                            ⢜     ⡇
                                             ⠂              ⠈⠒⠢⢄⡀⡠⠃
                                                                ⠈
       ⡰⠊⠉⠒⢄⡀                                   ⠈⢖⠤⣀
      ⢠⠃    ⡜                                    ⠈⢾⠉⠁
      ⠱⣀⡀   ⡇
        ⠈⠑⠢⠊                                                      ⣀⡀
                                                                ⢠⠋ ⠈⠑⠤⡀
                                                               ⢀⠎    ⢰⠁
                                                                ⠣⠤⣀  ⡸
                                                                   ⠉⠊
```

(The ship in the middle, turned and thrusting, its shots flying up-right; a game's first seconds at 80×24.)

## Running

    bash rocks/rocks.sh

It needs bash 5 or newer and a UTF-8 terminal of at least 80×24 whose font has the braille characters. The field is
the whole terminal but its top line, two by four dots to a character: a bigger terminal gives finer drawing, the same
game. Resizing the terminal resizes the field, with everything in it.

| Option | |
|---|---|
| `-l` | the keys as a terminal sends them, each press held 4 frames (see below) |
| `-m` | no angular momentum: the ship turns only while a turn key is held, at a steady rate |
| `-s seed` | a number: the same rocks and saucers for the same keys at the same moments |
| `-h` | the options and the keys |

## Keys

| Key | |
|---|---|
| ← → or `A` `D` | turn |
| ↑ or `W` | thrust |
| Space or `F` | fire |
| ↓ or `S` | hyperspace |
| `P` | stop; `P` again goes on |
| Space or Enter | a game, before the first one and after one ends |
| Esc, Ctrl-C | the end |
| Ctrl-Z | suspend; `fg` brings the game back |

Where the terminal has the kitty keyboard protocol (kitty, WezTerm, foot, Ghostty and others) the game asks for it,
and a key is held from its press to its release (and for a frame at least, however short the press); two keys held
together both count. Elsewhere, and with `-l`, a key counts as held for the 4 frames (0.13 s) after each press and
after each of its auto-repeats, so holding it works once the repeats begin (there is a gap after the first press, as
long as the terminal's repeat delay) - frames, not time, so that every press turns the ship as far, or spins it as
much, as any other. Fire fires once a press, and as the key repeats, at most ten shots a second; hyperspace jumps
once a press.

## The rules

The world is 768 units high and as wide as the terminal's shape makes it (1335 at 80×24); it wraps round at every
edge, for everything in it. 30 frames a second.

- Turning has angular momentum, as in [Spacewar!](../spacewar/) with its first sense switch on: a turn key speeds the ship's spin
  up, by as much each frame, to a turn in 1.4 s at most (reached in half a second), and the other key slows it down
  by as much, then spins it the other way. Nothing else slows the spin: let go, and the ship spins on as it was, for
  ever. To stop it, turn the other way as long as it was turned - without the kitty protocol, a press of one key
  undoes a press of the other. With `-m` the ship turns only while a turn key is held, a turn in 1.4 s.
- Thrust speeds the ship up along its heading, to at most 8 units a frame; without thrust it slows down by a 64th
  every frame.
- Shots: four in flight at most, 11 units a frame on top of the ship's speed, lasting 35 frames (1.2 s).
- Rocks: large, medium and small (52, 26 and 13 units in radius), each drifting at its own speed, the smaller the
  faster. A shot breaks a large one into two medium (20 points), a medium one into
  two small (50), a small one to dust (100).
- A rock that touches the ship destroys it, and breaks as if shot, for the points. A new ship comes in the middle,
  at rest, 2.5 s later, once nothing is within 150 units of the middle (or 10 s after that, whatever is there).
- Three ships to begin with, and one more every 10000 points.
- Hyperspace: the ship is gone for 0.8 s, safe from everything, and comes back at rest, not spinning, at a random
  place - which can be next to a rock.
- A wave of rocks comes at the edges, away from the ship: 4 large ones in the first, 2 more in each next, up to 11.
  Three seconds after the last rock is gone comes the next wave.
- Saucers: the first 20 s into a game, the next 13 to 30 s after one is gone, a little sooner each wave (never in
  less than 5 s); the wait counts only while the ship is there. A saucer comes in at the left or the right edge and
  flies across, turning up or down now and then, and is gone at the other edge. A large one (200 points) fires at
  random every 1.2 s; a small one (1000 points) every 0.9 s, aimed at the ship, the better the higher the score.
  Below 10000 points one saucer in four is small, from 10000 three in four, from 40000 all of them.
- A saucer's shots destroy the ship and break rocks (no points for those). A saucer that hits a rock is destroyed
  with it, for no points; one that hits the ship is destroyed with it, for its points.
- When the last ship is lost the game is over: its score is shown, the rocks drift on, and a moment later Space
  begins another game.

The best score is kept in `~/.rocks`.

## How it is drawn

Every shape is an outline: the ship (an arrowhead with a notched tail, and a flickering flame), the saucer, and
four rocks, each at the three sizes; the ship is turned in 64 directions. They are scaled to the field and turned
into braille cells once, for each of the eight ways a centre can fall in a cell; each frame only the cells that
changed are sent to the terminal, the cursor moved only where the changed cells are not next to each other. On a
terminal of fewer than 41 lines the ship is drawn at the size it has on 41, a little larger than it counts for
hitting things, so that where it points can be seen.

## How it was checked

[`tools/`](tools/) has `logic.py`, which sets up a scene for each rule above and plays it frame by frame without a
terminal (`ROCKS_TEST=1`), and `playtest.py`, which plays `rocks.sh` in a pseudo-terminal as a player would and
compares the screen with the frames' dots. See [`tools/README.md`](tools/README.md).
