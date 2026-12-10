# Salvo

An artillery duel in bash, drawn in braille dots. It is not a port: it is written from the rules of the artillery
games every computer has had since the mainframes - two guns on a range of hills, the wind blowing across, the
elevation and the charge set in turn, the shell flying and blowing a crater where it falls - and its shapes,
numbers and name are its own. Play the computer (three levels), or another player at the same keyboard, or watch
the computer play itself.

```
          ANGLE 55  CHARGE  86   WIND ← 12   0 : 0   ANGLE 55  CHARGE  51

                                            ⢀⢀⠠⠐⠐⠐⠈⠈⠈⠁⠂⠂⠄⢄
                                         ⠠⠐⠈              ⠈⠐⠄⡀
                                      ⠠⠐⠈                     ⠡⢀
                                    ⠄⠈                          ⠂⡀
                                  ⠄⠁                             ⠐⢀
                                ⠄⠁                                 ⠂⡀
                             ⢀⠈                                     ⠐
                            ⠐            ⢀⣴⣾⣿⣦⣀                      ⠈⠄
                          ⡀⠁            ⣠⣾⣿⣿⣿⣿⣿⣧⣀                     ⠐
                         ⠂             ⣰⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣶⣷⣶⣶⣶⣤⡀              ⠈⡀
                       ⠈             ⢀⣴⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣤     ⡀⣠⣴⣤⣄⠠⡀  ⠠
                     ⡀⠈           ⢀⣤⣶⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣦⣤⣴⣾⣿⣿⣿⣿⣿⣷⣱⣤⣄⡀⠐
                    ⠄           ⣤⣾⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⠁ ⠂
                  ⡠           ⣰⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣦⣄⠈⡀
                 ⡜⢀⣤⣤⣤⣄     ⣠⣾⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿
               ⢶⣿⣿⣾⣿⣿⣿⣿⣿⣶⣤⣤⣶⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣷⣤⣤⣶⣄
         ⢀⣀⣀⣀⣀⣤⣾⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣇
⣷⡀     ⣠⣾⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿
⣿⣷⣤⣀⣀⣠⣾⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿
```

(The computer against itself at 80×24: the right-hand gun's shot coming down beside the left-hand one, whose last
shot - over the big hill and short - is still dotted in the sky. On a terminal the guns, the trails and the ground
each have their colour.)

## Running

    bash salvo/salvo.sh

It needs bash 5 or newer and a UTF-8 terminal of at least 80×24 whose font has the braille characters. The range is
drawn as large as the terminal allows under the top line; resizing the terminal redraws it.

| Option | |
|---|---|
| `-2` | two players at this keyboard, taking turns (by default you have the left-hand gun, the computer the right) |
| `-0` | the computer plays both guns |
| `-l level` | the computer's aim: 1 (wild, slow to learn), 2 (the default), 3 (close at once) |
| `-r rounds` | the rounds to win the match, 1 to 9 (3 by default) |
| `-s seed` | a number: the same hills and winds for the same shots |
| `-h` | the options and the keys |

## Keys

For whichever gun's turn it is (its numbers lit on the top line):

| Key | |
|---|---|
| ← → or `A` `D` | the barrel's tip a degree that way: for the left-hand gun ← raises it, for the right-hand one → does |
| ↑ ↓ or `W` `S` | the charge up, down by one |
| PgUp PgDn | the charge up, down by ten |
| Space or Enter | fire; before a match and after one, play |
| `P` | stop; `P` again goes on |
| Esc, Ctrl-C | the end |
| Ctrl-Z | suspend; `fg` brings the game back |

## The rules

The range is 320 units wide and 160 high. 30 frames a second.

- The hills: three waves of random length and height and a little roughness, 8 to 115 units high. Each gun stands
  on a flat stretch 13 units wide, the left-hand one somewhere between 30 and 90 units from the left edge, the other
  as far from the right.
- The barrel's elevation is 0 to 90 degrees above the horizontal, towards the other gun; the charge 1 to 100. The
  shell leaves the barrel's tip at a charge's 1/20 of a unit a frame (5 units at 100); gravity takes 0.06 units a
  frame per frame off its climb. A charge of 50 at 45 degrees carries 130 units over flat ground.
- The wind: -15 to 15, blowing left or right; each point of it pushes the shell 0.0012 units a frame per frame - at
  15, a third of the gravity. It is new each round and shifts by up to 3 every turn.
- The shell bursts where it meets the ground, or on a gun when it comes within 7 units of the gun's middle; off the
  side of the range it is gone. The burst digs a crater 8 units deep and 15 wide, and destroys a gun within 11 units
  of it (its own too). A gun whose ground is dug away settles lower.
- A destroyed gun loses the round; with both destroyed, or forty shots and neither, the round is played again. The
  loser of a round fires first in the next; the first to win three rounds (or as many as `-r` says) wins the match.
- Both guns see where their last shot went: its trail stays dotted in the sky until their next.
- The computer works out the shot that would land on the other gun - the same flight, the same wind and hills -
  and aims off it by an error: up to 70 units at level 1, 40 at level 2, 18 at level 3, the error shrinking to 75%,
  60%, 45% of itself with each shot it has fired. It is seen turning its barrel and setting its charge, as a player
  would.

## How it was checked

[`tools/`](tools/) has `logic.py`, which sets up a scene for each rule above and plays it frame by frame without a
terminal (`SALVO_TEST=1`), and `playtest.py`, which plays `salvo.sh` in a pseudo-terminal as players would. See
[`tools/README.md`](tools/README.md).
