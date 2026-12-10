# Trails

A light-cycle game in bash, drawn in half blocks. It is not a port: it is written from the rules of the light
cycles of the 1982 film and the arcade and home games that followed it - cycles racing over a walled arena, each
leaving a solid wall of light behind it, none able to stop - and its arena, numbers and name are its own. Ride
against the computer (three levels, up to three of its riders), or against another player at the same keyboard, or
watch the computer ride against itself.

```
 CYAN 0    AMBER 0    VIOLET 0   ROUND 1   first to 3
█▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀█
█                   █  █                       █                               █
█                   █  █                █      █                               █
█                   █  █▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄█      █                               █
█                   █  ███▀▀▀██▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀                               █
█                   █  ███   ██▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄                          █
█                   █  ███   █                      █                          █
█                   █  ███   █                      █                          █
█                   █  ███   █                      █                          █
█▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄█  ███   █                      █                          █
█                     ▄███   █                      █                          █
█         ▄▄▄▄▄▄▄▄▄▄▄▄▀▀▀█   █                      ▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀         █
█          █▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀                                                 █
█          █                                                                   █
█          █                                                                   █
█          █                                                                   █
█          █                                                                   █
█          █                                                                   █
█       ▄  █                                                                   █
█       █  █                                                                   █
█       █  █                                                                   █
█       █  █                                                                   █
█▄▄▄▄▄▄▄▀▀▀▀▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄█
```

(Three of the computer's riders at level 3, nine seconds into a round, at 80×24. On a terminal each cycle's trail
has its colour - cyan, amber, violet, green - and its head is brighter.)

## Running

    bash trails/trails.sh

It needs bash 5 or newer and a UTF-8 terminal of at least 80×24. The arena is drawn in the middle of the terminal
under the top line, two squares to a character (its upper and lower halves); from 160×47 on, each square is drawn
two characters wide. Resizing the terminal redraws it.

| Option | |
|---|---|
| `-2` | two players at this keyboard |
| `-c riders` | the computer's riders, 0 to 3: 1 by default with one player, none with two, 2 with `-0`; four cycles at most |
| `-0` | no players: the computer's riders alone |
| `-l level` | the computer's riding: 1 (it looks two squares ahead), 2 (the default), 3 (it fights for room) |
| `-r rounds` | the rounds to win the match, 1 to 9 (3 by default) |
| `-s seed` | a number: the same riding for the same keys at the same moments |
| `-h` | the options and the keys |

## Keys

| Key | |
|---|---|
| ← ↑ → ↓ or `W` `A` `S` `D` | one player: turn that way |
| `W` `A` `S` `D` / ← ↑ → ↓ | two players: the first (cyan) / the second (amber) |
| Space or Enter | before a match and after one, play |
| `P` | stop; `P` again goes on |
| Esc, Ctrl-C | the end |
| Ctrl-Z | suspend; `fg` brings the game back |

## The rules

The arena is 80 squares wide and 46 high, a wall round its edge. 30 frames a second; a cycle goes a square every
second frame, 15 squares a second, and never stops.

- The cycles start facing the middle: the first (cyan) at 10 squares from the left wall, the second (amber) as far
  from the right, a third (violet) at the top, a fourth (green) at the bottom. A countdown of two and a half seconds
  begins each round.
- A cycle turns to its left or right; a key for the way it is going, or back the way it came, does nothing. Two
  turns pressed within one step are taken one a step: up and back quickly is a U-turn one square wide.
- A cycle that runs into the wall, into any trail - its own too - or into the square another cycle enters at the same
  step is out; two head on both are. Its trail flashes for a second and then goes, leaving the room open for the
  others.
- The last cycle riding wins the round; if the last ones crash at the same step, no one does. The first to win three
  rounds (or as many as `-r` says) wins the match.
- The computer's riders turn at the last moment, as a rider would who sees the wall coming. At level 1 a rider looks
  two squares ahead and turns now and then at random, into a pocket as soon as into the open. At level 2 it counts
  the room each way, as far as 60 squares, takes the way with more, and keeps off a square another cycle could take
  at the next step. At level 3 it counts as far as 260 squares, keeps off those squares still more, and in the open
  rides for the way ahead of the others, to cut them off. Over six matches of three rounds, level 2 beat level 1
  18 rounds to none, level 3 beat level 2 18 to 8.

## How it was checked

[`tools/`](tools/) has `logic.py`, which sets up a scene for each rule above and plays it step by step without a
terminal (`TRAILS_TEST=1`), and `playtest.py`, which plays `trails.sh` in a pseudo-terminal as players would. See
[`tools/README.md`](tools/README.md).
