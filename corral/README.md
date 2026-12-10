# Corral

A game in the manner of Qix (Taito's arcade game of 1981), in bash, drawn in braille dots. It is not a port: it is
written from the rules every player of that game knows - a marker running along the edges of a field, drawing
lines across it to claim it bit by bit, while a whirling tangle of lines roams the open part and sparks run along
the edges - and its numbers and name are its own.

```
SCORE 1738    LIVES 3  LEVEL 1   12% of 75%  BEST 1738
⡏⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⠉⢹
⡇                                                                              ⢸
⡇                                                                              ⢸
⡇                                                                              ⢸
⡇                                                                              ⢸
⡇                                                                              ⢸
⡇                                                                              ⢸
⡇                                                                              ⢸
⡇                                                                              ⢸
⡇                                                                              ⢸
⡇                             ⠈⠢⡀                                              ⢸
⡇                               ⠈⢮⣶⡄                                           ⢸
⡇                                 ⠹⣿⣆                                          ⢸
⡇                                  ⠈⢿⣦⡀       ⠠⡦⠤⠤⠤⠤⠤⠤⠤⠤⠤⠤⠤⠤⠤⠤⠤⠤⠤⠤⠤⠤⠤⠤⠤⠤⠤⠤⠤⠤⠤⡄ ⢸
⡇                                    ⠹⡿⡢                                     ⡇ ⢸
⡇                                     ⠈                                      ⡇ ⢸
⣇                                                                            ⡇ ⢸
⡇                                       ⡖⠒⠒⠒⠒⠒⠒⠒⠒⠒⠒⠒⠒⠒⠒⠒⠒⠒⠒⠒⠒⠒⠒⠒⠒⠒⠒⠒⠒⠗⠒⠒⠒⠒⠒⠒⠒⠒⠓⠒⢺
⡇                                       ⡇                                      ⢸
⡇                                       ⡇                                      ⢸
⡇                                       ⡇                                      ⢸
⡇                                       ⡇                                      ⢸
⣇⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣇⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣸
```

(The bottom right claimed - blue on the screen - with two sparks on its edge; a second line being drawn, the
tangle to its left.)

## Running

    bash corral/corral.sh

It needs bash 5 or newer and a UTF-8 terminal of at least 80×24 whose font has the braille characters, and colours.
The field is 160 by 92 dots, two by four to a character: 80×23 characters under the top line. On a terminal of at
least 160×47 each dot is drawn as four (the lines two dots thick); between the two, and beyond, the field sits in
the middle. Resizing the terminal draws it again.

| Option | |
|---|---|
| `-s seed` | a number: the same tangles and sparks for the same keys at the same moments |
| `-h` | the options and the keys |

## Keys

As in [Xonix](../xonix/): a direction key sends the marker that way, and it goes on by itself - along an edge, or,
sent off the edge into the open field, drawing a line - until Space stops it or it can go no further (at a corner,
or where its line would touch itself). One press is enough, and nothing needs holding, in any terminal.

| Key | |
|---|---|
| arrows, `W` `A` `S` `D` or `H` `J` `K` `L` | go up, left, down, right |
| Space | stop |
| `Z` (or `X`) | slow lines on or off (`SLOW` on the top line): half the speed, twice the points |
| `P` | pause; `P` again goes on |
| Space or Enter | a game, before the first one and after one ends |
| Esc, Ctrl-C | the end |
| Ctrl-Z | suspend; `fg` brings the game back |

## The rules

The field is 160 dots wide and 92 high, its rim an edge; 14220 dots open. 30 frames a second.

- The marker moves 1.25 dots a frame along the edges - the lines that border the open field. Sent off them, it
  draws a line behind it: fast, at the same speed, or slow (with slow lines on), at half of it; switched on or off
  while drawing, the line goes on at the other speed, and is slow only if all of it was. The line may not cross or
  touch itself, nor the marker turn back along it.
- When the line reaches an edge again, it becomes one, and of the two parts of the field it divides, the one
  without the tangle is claimed: a point a dot (the line's dots too) drawn fast, two drawn slow; blue or red on the
  screen. Edges inside the claimed part are edges no more.
- The tangle - a line whose ends move each its own way, turning at random, with its last positions trailing - keeps
  to the open field, turning back from lines. It touching the line being drawn costs a life; so does a spark
  reaching the marker on an edge, or the fuse reaching it: standing still while drawing for 0.4 s lights it where
  the line left the edge, and it burns along the line at 0.375 dots a frame, stopping while the marker moves.
- A life lost: the line drawn is rubbed out, the marker goes back to where it left the edge, and the sparks start
  again from the top.
- Sparks run along the edges, keeping to them as they change, at 0.81 dots a frame on the first level. Two come at
  the top a second into a level (beside the middle, not next to the marker), one more every 20 seconds, up to six.
  Sparks on edges that are no longer edges are gone, and come again.
- With 75% of the field claimed the level is done, for 1000 points more for each percent over 75. From the third
  level there are two tangles, and a line that parts them ends the level at once, for 10000.
- Each level the tangles and sparks are faster; from the sixth the tangles move twice a frame. Now and then the
  tangle makes for the marker while it draws, the more often the later the level.
- Three lives. When the last is lost the game is over: its score is shown, the tangle whirls on, and a moment later
  Space begins another game.

The best score is kept in `~/.corral`.

## How it is drawn

The field is kept as a string a row, a character a dot (open, an edge, a line no longer an edge, claimed fast or
slow, the line being drawn). Each braille cell's dots and colours are worked out from the eight characters under it
(remembered for each pattern met), once for the whole field and afterwards only where a claim or a line changed it.
A cell takes the colour of a claim when no fewer of its dots are claimed than open. The tangles, sparks, marker and
fuse are drawn over that each frame; only the cells that changed are sent to the terminal. A claim is found by
filling the open field from the tangle a row's run at a time; even a large one is done in a tenth of a second or so.

## How it was checked

[`tools/`](tools/) has `logic.py`, which sets up a scene for each rule above and plays it frame by frame without a
terminal (`CORRAL_TEST=1`), and `playtest.py`, which plays `corral.sh` in a pseudo-terminal as a player would and
compares the screen, colours too, with the frames' cells. See [`tools/README.md`](tools/README.md).
