# Lines

Color Lines (Цветные линии) for the terminal, in bash. The original is a DOS game by Gamos, Moscow, 1992. Its own
credits name Olga Demina (programming), Igor Ivkin and Gennady Denisov (graphics); Wikipedia names its author Oleg
Demin. This is not a port of its code but of its rules, as [Alex Rembish's
reconstruction](https://github.com/rembish/color-lines-game) of `LINES.EXE` gives them (its `re/NOTES.md`, checked
there against the original run in an emulator) - down to the random numbers: with the same seed and the same moves
the board goes as the original's did.

```
                             NEXT   GG    CC    BB
                                    GG    CC    BB
     KING            +------------------------------------+             YOU
     Handicap        | GG [RR]                            |
       100           | GG [RR] ..  ..  ..  ..  ..  ..  .. |               0
                     |                             YY     |
          ####       | ..  ..  ..  ..  ..  ..  ..  YY  .. |
          ####       | GG              GG                 |
          ####       | GG  ..  ..  ..  GG  ..  ..  ..  .. |
          ####       |                                    |
          ####       | ..  ..  ..  ..  ..  ..  ..  ..  .. |
          ####       |                                    |
          ####       | ..  ..  ..  ..  ..  ..  ..  ..  .. |
          ####       |                     MM             |
          ####       | ..  ..  ..  ..  ..  MM  ..  ..  .. |
          ####       |                                    |
                     | ..  ..  ..  ..  ..  ..  ..  ..  .. |
                     |     CC                             |
                     | ..  CC  ..  ..  ..  ..  ..  ..  .. |
                     |             GG                     |
                     | ..  ..  ..  GG  ..  ..  ..  ..  .. |
                     +------------------------------------+
       arrows, Space - take, put (or the mouse)   ? help   r new   q quit
```

(That is `-a`, plain ASCII, a ball its colour's letter; by default the balls are drawn in colour on a checkered
board.)

## Running

    bash lines/lines.sh

It needs bash 4 or newer (5 for the hundredths of the clock) and a terminal of at least 70×23; the board is drawn in
the middle of a bigger one, and again when the terminal is resized. In colour the mouse can be used too (a terminal
that reports clicks, as xterm's and most others do).

| Option | |
|---|---|
| `-a` | plain ASCII and no colours (the default when `TERM` is `linux`, `vt100`, `vt220` or `dumb`) |
| `-n` | no animation: a ball jumps to its cell, the one taken does not bounce, a line vanishes at once |
| `-s seed` | Turbo Pascal's RandSeed (0-4294967295): the same seed and the same moves give the same game; by default it comes from the clock, as the original's Randomize took it |
| `-h` | the options and the keys |

## Keys

| Key | |
|---|---|
| the arrows, `W` `A` `S` `D`, `K` `H` `J` `L` (vi), or `8` `4` `2` `6` | move the cursor |
| Space or Enter | take the ball under the cursor (another ball: take that one instead); put the taken ball in the empty cell under the cursor |
| a mouse click | the same, at the cell clicked |
| `?` (F1) | help |
| `b` (F2) | the bell on a refused move, on or off (the original beeped) |
| `n` (F3) | the next balls shown or not (shown or not, they are the same balls) |
| `r` (F4) | a new game - the top ten first, with the score so far, as F4 did |
| `q`, or Esc twice | quit |
| Ctrl-Z | suspend; `fg` brings the game back and draws it again |

## The rules

The board is 9×9 and the balls are of seven colours; five lie on it at the start and the colours of the next three
are shown. A move takes a ball to an empty cell it can reach through empty cells, up, down, left or right; a cell it
cannot reach refuses it. Five or more balls of one colour in a row, a column or a diagonal vanish and score, and then
nothing comes: you move again. Otherwise the three balls shown land on random empty cells (a line one of them makes
vanishes too, but scores nothing) and three new colours are shown. The game ends when the board is full.

A move's points are `Round(((n - 5)² + 5) × f)`, `n` the balls of its lines - a cross counts its centre once for each
of its lines - and `f = 2 - t / 6000 × 0.2`, `t` the seconds from the start of the turn to the move (taking a ball
again and refused cells count as thinking). That is:

| balls | 5 | 6 | 7 | 8 | 9 | a cross of two fives (10) |
|---|---|---|---|---|---|---|
| points | 10 | 12 | 18 | 28 | 42 | 60 |

and less only after about 50 minutes of thought.

The king, on the left, is the first of the top ten, kept in `~/.lines` (an empty one begins with "Handicap", 100
points, as the original's did). Your column on the right rises with your score - 20 steps of `score × 20 / king's
score` - and when you pass him the crown is yours and his column sinks. After the game, a score above someone's in the
top ten asks for your name (up to 13 letters).

### Kept as the original had them

- The random numbers: Turbo Pascal's (`RandSeed × 08088405h + 1`, `Random(N)` its high word mod N), drawn in the same
  places. A new ball's cell is `Random(80)`, then on to the next empty cell, so the bottom right cell is never drawn
  itself, only reached from the cells before it.
- The clock: the original summed hours, minutes and seconds in 16 bits, which wrap at 18:12:16. A move thought over
  across that moment, or across midnight, takes the wrong time: it scores less, or nothing.
- The score is a 16-bit word (it wraps after 65535), and the pretender's steps are `score × 20` in 16 bits.

### Not as the original

- No title screen, trumpeters or pictures of the king and the pretender: two columns and their names instead. No
  sound but the bell.
- The colours of the balls are this script's; the top ten is a text file, not `Lines.res`.
- Esc twice quits, not once (a single Esc begins every arrow key's code).
- The points are reckoned in integers; the original's 6-byte Reals could round the other way when `((n - 5)² + 5) ×
  f` falls on a half exactly - after 50 minutes of thought or more.

## How it was checked

[`tools/`](tools/): `compare.py --original` plays three games that Alex Rembish recorded from `LINES.EXE` itself
(fetched by `fetch.sh`): every move of them is legal in `lines.sh` too, so its board went as the original's, and the
final scores are the original's (70, 69 and 50 - 69 from a move thought over long enough to lose a point).
`compare.py --random` plays random games, from the opening and from crafted boards with long lines, crosses and
nearly full boards, on `lines.sh` and on a model written from the reconstruction's notes, and compares the state
before every move; `playtest.py` plays `lines.sh` in a pseudo-terminal. See [`tools/README.md`](tools/README.md).
