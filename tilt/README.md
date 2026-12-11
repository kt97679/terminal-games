# Tilt

A pinball table in bash, drawn in braille dots. It is not a port: the table is its own, after the
electromechanical and early solid-state tables of the 1970s and the home-computer pinball games of the early 1980s -
two flippers, a plunger, three pop bumpers, two slingshots, three top lanes, a bank of three drop targets and a
kickout hole. One player, or two taking turns ball by ball; on the title the computer plays it.

```
 T I L T
      ⣀⣀⠤⠤⠤⠤⠤⠤⠤⠤⠤⠤⠤⠤⠤⠤⠤⠤⠤⠤⠤⠤⢄⣀⡀        A PINBALL TABLE
   ⡠⠔⠉     ⡄   ⡄   ⡄   ⡄      ⠈⠑⠤⡀     the demo  110
 ⢀⠎        ⡇   ⡇   ⡇   ⡇         ⠘⡄
 ⡎          ⠐⠒  ⠐⠒  ⠐⠒           ⣀⢼⠁   Space - play
⢰⠁         ⣀⣀⡀                 ⢸⠊ ⠈⡆   BEST   0
⢸        ⡔⢉⣠⣤⣈⠱⡄  ⢀⡠⠤⣀         ⢸   ⡇   BONUS 0
⢸       ⣸⠠⣿⣿⣿⣿⡆⢸  ⡎⠠⡦⠈⡆        ⢸   ⡇   x1 x2 x3 x4 x5
⢸ ⣶⡆⠠ ⠠⡂⠈⢆⠘⠻⠿⠛⢠⠎  ⠘⠢⠤⠚         ⢸   ⡇   LANES   . . .   TARGETS | | |
⢸ ⣤       ⠉⠒⠒⠊⢡⠔⠒⢤         ⢆⣀⠆ ⢸   ⡇
⢸ ⠿           ⢇⠐⠗⢀⠇        ⠐⠒  ⢸   ⡇
⢸ ⣶           ⠈⠑⠒⠉             ⢸   ⡇
⢸ ⠛                            ⢸   ⡇
⢸ ⣿                            ⢸   ⡇   +100  BUMPER
⢸ ⠉                            ⢸   ⡇   +10  SLINGSHOT
⢸                              ⢸   ⡇   Z or ←   left flipper
⢸  ⢸  ⣧                  ⢠⡇ ⢸  ⢸   ⡇   / or →   right flipper
⢸  ⢸  ⡏⢆                ⢀⠎⡇ ⢸  ⢸   ⡇   ↑        both
⢸  ⢸  ⢇⠘⡄               ⡜⢀⠇ ⢸  ⢸   ⡇   Space or ↓   the plunger: hold
⢸  ⠸⣀  ⠉⠳              ⠰⠋⠁ ⢀⡸  ⢸   ⡇   N  nudge   P  stop   Esc  the end
⢸    ⠉⠢⢄⡀               ⣀⠤⠊⠁   ⢸   ⡇
⢸       ⠈⠷⣦⣄        ⢀⣤⡶⠏       ⢸   ⡇
⢸          ⠉⠛⠦⠄   ⠤⠞⠋⠁         ⢸   ⡇
⢸              ⠐⠖              ⢸⠉⠛⠉⡇
```

(The title at 80×24, the computer playing: the ball by the drop targets at the left with its trail behind it,
just off the left bumper - lit, a ring spreading from it, sparks flying - and the points in the ticker beside. The
kickout hole is at the right, the plunger at the bottom of its lane, the shoot-again lamp between the flippers. On a
terminal the walls, the bumpers, the slingshots, the flippers and the ball each have their colour.)

## Running

    bash tilt/tilt.sh

It needs bash 5 or newer and a UTF-8 terminal of at least 80×24 whose font has the braille characters. The table is
drawn under the top line with its panel beside it; from 116×47 on, each dot is drawn twice as large. Resizing the
terminal redraws it. The best score is kept in `~/.tilt`.

| Option | |
|---|---|
| `-2` | two players, taking turns ball by ball |
| `-b balls` | 3 (the default) or 5 |
| `-g` | the keys as a terminal sends them (see below) |
| `-s seed` | a number: the same demo and nudges for the same keys at the same moments |
| `-h` | the options and the keys |

## Keys

| Key | |
|---|---|
| `Z` or ← (or `A`) | the left flipper |
| `/` or → (or `L`) | the right flipper |
| ↑ | both flippers |
| Space or ↓ (or Enter) | the plunger: hold to pull it back, let go to shoot; before a game, play |
| `N` | nudge the table |
| `P` | stop; `P` again goes on |
| Esc, Ctrl-C | the end |
| Ctrl-Z | suspend; `fg` brings the game back |

A flipper is up while its key is held. A terminal sends a key when it is pressed and again as it repeats, but not
when it is let go, so where the terminal has the kitty keyboard protocol (kitty, WezTerm, foot, Ghostty and others)
Tilt asks for it, and a flipper goes down and the plunger shoots as soon as the key is let go. Elsewhere, or with
`-g`, a key counts as held for 0.6 s after the last press or repeat the terminal sent: a tap is a flip that stays up
0.6 s, a key held down keeps it up, and the plunger shoots 0.6 s after Space is let go.

## The rules

The table is 72 dots wide and 92 high. 50 frames a second.

- **The ball** falls with the table's slope, 9/256 of a dot a frame more each frame (from rest, the length of the
  table in 1.4 s), up to 4 dots a frame. It bounces off a wall with half the speed it came in with (rubber posts
  0.7, guides 0.4, flippers 0.3), and rolls along one it is pressed against.
- **The plunger**: held, it pulls back for up to a second; let go, it shoots the ball at 1.6 to 3.5 dots a frame. A
  weak shot comes back down the lane; one gate at its top lets the ball out but not back in.
- **The flippers**: 12 dots long, up through 56 degrees in four frames, down in nine. The ball takes their speed
  where it touches them - near the tip a shot goes the length of the table. Held up, one cradles the ball at its
  pivot.
- **Pop bumpers**: 100, and a kick of 1.6 dots a frame. **Slingshots** (their inner faces), hit hard enough: 10
  and a kick.
- **Top lanes**: 300 to light one (100 if lit), the bonus 1000 more; all three lit: 3000 and the bonus multiplier
  up one, to x5 at most, and the lanes out again. A flipper's key moves the lit lanes round, left or right.
- **Drop targets**: 500 each, the bonus 1000 more; all three down: 5000, the special lit at the kickout hole, and
  the targets up again a second later.
- **The kickout hole**: holds the ball a second, 1000, the bonus 1000 more, then kicks it out to the left; with the
  special lit, an extra ball.
- **The drain**: the ball gone between or beside the flippers. The bonus is paid times the multiplier; then the
  next ball (an extra ball first: the same player shoots again), the lanes, the targets, the special and the
  multiplier as at the start. Three balls (or five), each player in turn with `-2`.
- **Nudge**: the ball kicked up a little and sideways at random. Each nudge adds 35 to a meter that drops 50 a
  second: 50 or more, DANGER; 80 or more, TILT - the flippers dead, the bumpers and targets scoring nothing, no
  bonus, until the ball drains. Three nudges in half a second tilt; two do not.
- A ball that stands still for two seconds (on a post's top, say) is shaken free.

## What lights up

- The ball leaves a faint trail of where it was the last three frames.
- A pop bumper hit lights up, a ring spreads from it and sparks fly; a slingshot lights and sparks.
- A drop target sinks, lit, sending sparks; the top lanes' lamps light, and all three blink with the walls.
- The walls blink lit for the multiplier, all the targets, an extra ball and the game's end; red, and the table
  shaken, after a TILT, till the ball drains. A nudge shakes the table.
- The kickout hole's lamp flashes while it holds the ball, which leaves it in a burst of sparks; the special's lamp
  blinks while it is lit, the shoot-again lamp between the flippers while an extra ball waits.
- The plunger snaps up as it shoots; the ball goes down the drain in a red spray.
- The bonus is counted into the score at the drain, 1000 (times the multiplier) at a time, the score rolling up to
  it; the last points go by in a ticker in the panel, and the messages glint.

## How it was checked

[`tools/`](tools/) has `logic.py`, which sets up a scene for each rule above and plays it frame by frame without a
terminal (`TILT_TEST=1`) - 120 random balls with the flippers at random too, none into a wall or off the table -
and runs the demo for 20000 frames, and `playtest.py`, which plays `tilt.sh` in a pseudo-terminal as players
would. See [`tools/README.md`](tools/README.md).
