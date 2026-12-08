# Spacewar!

Spacewar! 3.1 for the terminal, in bash, drawn in braille dots. The original is the PDP-1 program of MIT's
Spacewar!, version 3.1 of 24 September 1962 - the last of the original team, put together by Steve Russell; it ran
on the PDP-1's Type 30 point-plotting display, with "control boxes" built for it. This version is that program,
routine by routine and with its names, and with its arithmetic: 18-bit words in ones' complement, as the PDP-1 had
them. Every position, every random number and every point it puts on the display is the original's, frame by frame
(see [`tools/`](tools/)). Not in the original: a computer pilot, at five levels, to fly either ship.

> Spacewar! was conceived in 1961 by Martin Graetz, Stephen Russell, and Wayne Wiitanen. It was first realized on the
> PDP-1 in 1962 by Stephen Russell, Peter Samson, Dan Edwards, and Martin Graetz, together with Alan Kotok, Steve
> Piner, and Robert A Saunders. Spacewar! is in the public domain, but this credit paragraph must accompany all
> distributed versions of the program.

```
       ⠠         ⠂    ⢀                               SPACEWAR! 3.1  24 sep 62
         ⠄              ⠐         ⠐  ⠐         ⠈
          ⠁     ⠁       ⠂                             Needle     0
          ⠂                             ⡀             Wedge      0
                                    ⢀   ⣰⠏⠂  ⠒
                                      ⣠⣾⠋ ⠁           switches . . . . . .
                                     ⢨⠿⠏        ⠄
                                    ⡴⠁                Needle  A D  S  W  Q
                            ⡀      ⠈  ⢀               Wedge   J L  K  I  U
    ⠠    ⠄      ⠄ ⠂  ⡀                         ⠠⠄            turn  thrust
                ⡀          ⢰⡀                                   fire  hyper
             ⢀  ⠁           ⡇             ⠂     ⠁
                ⠂                       ⠐             1-6 switches
      ⠁   ⡀     ⡀⡀                ⠠                   Space stop  Esc end
                            ⠈              ⡀
               ⢠⢷                      ⡀
               ⣼⢸⡆⠁           ⠠
               ⠛⡛⠃
               ⠁
       ⠐                      ⠂             ⠐⠠
                                ⠐                ⠁
```

The Needle (top) turns, fires its exhaust and a torpedo; the Wedge waits at the lower left; the sun burns in the
middle; Peter Samson's "Expensive Planetarium" - the real night sky, star by star - drifts slowly behind them.

## Running

    bash spacewar/spacewar.sh            two players
    bash spacewar/spacewar.sh -n 3       you fly the Wedge (the arrows and Space), the computer the Needle

It needs bash 5 or newer (for its clock), a UTF-8 terminal with braille characters (U+2800-28FF; any common font has
them), and at least 80×24. A larger terminal (or a smaller font) gives a larger scope: the PDP-1's 1024×1024 points
become a square of braille dots, 2×4 to a character cell - 96×96 at 80×24, 200×200 at 160×50.

| Option | |
|---|---|
| `-n level` | the computer flies the Needle, at level 1 (a beginner) to 5 (an ace); see below |
| `-w level` | the computer flies the Wedge; with both, the computer plays itself |
| `-s switches` | the sense switches set, e.g. `-s 15` (see below); keys 1-6 flip them in play, as on the console |
| `-g games` | a match of that many games, 1-31 (a tie adds one), then the score - the test word's five middle switches |
| `-c` | the score after every game, the scores kept on - the test word's switch 12 |
| `-m scale` | the ships, their exhaust, the explosions and the sun drawn magnified by scale/8; `-m 8` - true to scale. By default as large as the scope's coarseness needs (×4 at 80×24, ×2 at 160×50, none from 200×100) |
| `-l` | the keys as a terminal sends them (see below), even where the kitty keyboard protocol is there |
| `-h` | the options and the keys |

## Keys

| | Needle | Wedge | or |
|---|---|---|---|
| turn left | `A` | `J` | ← |
| turn right | `D` | `L` | → |
| thrust | `S` | `K` | ↑ |
| fire | `W` | `I` | Space |
| hyperspace | `Q` (both turn buttons) | `U` | ↓ |

The arrows, Space and ↓ fly the Wedge - or the Needle, when the computer flies the Wedge (`-w`). `1`-`6` flip the
sense switches, P stops the game and goes on (the console's stop and continue switches), Esc ends it; Ctrl-Z
suspends, Ctrl-C quits. At a halt (the score, below) Space, Enter or P goes on.

The control box's hyperspace was both turn buttons at once; here it is Q, U or ↓ only. A turn key pressed lets go
of the other way's: on a keyboard the two overlap for a moment as the hand moves from one to the other (and, below,
a key counts as held a moment after it came), and quick turns left and right would jump the ship away.

The control boxes had buttons held down, and a terminal does not say when a key is let go. Where the terminal speaks
the [kitty keyboard protocol](https://sw.kovidgoyal.net/kitty/keyboard-protocol/) (kitty, foot, Ghostty, Alacritty
and others; the game asks the terminal), a key is held from its press to its release, and both pilots may hold
several at once. Elsewhere (and with `-l`) each key counts as held for 0.15 s after it comes, and its auto-repeat
keeps it held; a tap turns the ship a little or fires one torpedo, but a terminal repeats only the last key pressed,
so a pilot holding one key loses it when the other presses one.

## The game

Two ships, the Needle and the Wedge, duel around a star that pulls them in; space wraps around at the scope's edges.
Each has 32 torpedoes (one every 16 frames; they live 96 frames) and fuel for its rockets. Hyperspace (both turn
buttons) takes a ship out of sight for 32 frames; it comes back somewhere else, first as a single dot for 64 frames,
and may break up as it does - the risk grows with every jump; 8 jumps at most, 128 frames apart. A ship hit by a
torpedo or by the other ship explodes; torpedoes meeting destroy each other.

When a ship is gone, or both are out of torpedoes, the game goes on for 192 frames and ends; the survivor scores (both
do, if both are there). The next game begins at once - unless `-c` or the end of a `-g` match halts the machine with
the scores in its lights (here: on the scope), until Space.

The sense switches, as the program reads them:

| Switch | On |
|---|---|
| 1 | angular momentum: the turn buttons speed the spin up and slow it down, and it goes on (off: the ship turns only while a button is held, 128 times as fast) |
| 2 | a light star: a quarter of the gravity |
| 3 | meant to give single shots instead of salvoes; in 3.1 it changes nothing (the old control word it compares with is never kept) |
| 4 | no stars in the background |
| 5 | the star kills: a ship that falls into it explodes (off: the ship is thrown to the antipode, the point farthest from the star; space wrapping round, it is seen split across the scope's four corners, and drifts back from there) |
| 6 | no star: no sun, no gravity |

## The computer pilot

`-n` and `-w` hand a ship to a pilot that is not in the original: it presses that ship's buttons, frame by frame,
as a person at its control box would, judging from what is on the scope - where the ships and torpedoes are, how
they move, which way it points. The game itself is unchanged (`tools/compare.py --needle`, `--wedge` give the tape
the buttons it pressed, and the two play the same). It turns toward where its torpedo would meet the other ship
and fires when it thinks it is on target and near enough; it keeps out of the star by building an orbit, thrusting
sideways, when its course would take it too close (a ship can't thrust straight away from the star: near it the
pull is far stronger than the rockets). The levels:

| Level | Looks again every | Judges the lead within | Also |
|---|---|---|---|
| 1 | 12 frames | 10° | aims where the ship is, not ahead of it; doesn't mind the star; fires at random now and then |
| 2 | 8 frames | 5° | leads the target, keeps an orbit |
| 3 | 5 frames | 3° | |
| 4 | 3 frames | 1.6° | |
| 5 | every frame | 0.5° | jumps to hyperspace when a torpedo is about to hit |

Each level against another (`tools/pilots.py`, ten games each, five with each ship): 2 beat 1 eight times, lost
twice; 3 beat 2 six times, both died in four; 4 beat 3 eight to two; 5 beat 4 eight to one (both died once); 5 beat 1
ten to none. A frame is about 45 ms: level 3 looks again about as often as a quick person reacts, level 5 much
faster.

## How it is drawn and timed

The Type 30 lit a point and its phosphor glowed on. Here a dot is lit for the frame it was plotted in and the next
one - the stars, which the program draws every second frame, stay steady, the flickering sun leaves a short trail.
The ships are 6 and 12 points wide and 23-29 long, a few dots on a terminal's scope, too few to see which way a ship
points; so by default they are drawn magnified about their centres, and so are their exhaust, the explosions and the
sun - out to 20 points from the centre; what lies farther (the long exhaust, the sparks an explosion flings far) is
only moved out with it, not magnified, or it would wrap round the scope to its far side. Where things are and what
hits what are the original's: a magnified ship may look as if it touched a torpedo that, to the PDP-1, missed it.

A frame takes as long as it took on the PDP-1, which had no clock: about 45 ms, from 30 to 85 - more with more on the
scope, every second frame longer for the stars, and the program filling in with an idle loop when there was less to
do. The time is reckoned from the work done in the frame (`tools/timing.py` fitted it to the emulated original; it is
within a fifth of a millisecond on the average).

## Where it comes from

The program is the binary paper tape `spacewar3.1_24-sep-62.bin` from Steve Russell's own box of tapes
([bitsavers.org](http://bitsavers.org/bits/DEC/pdp1/papertapeImages/20031202/SteveRussell_box1/); mirrored by the
[Spacewar! Critical Code Studies project](https://github.com/spacewar1962/spacewar)); its source is the Macro listing
"spacewar 3.1 24 sep 62" (`spacewar3.1_complete.txt` at [masswerk.at](https://www.masswerk.at/spacewar/sources/)).
Norbert Landsteiner's ["Inside Spacewar!"](https://www.masswerk.at/spacewar/inside/) explains it routine by routine.
The tape is the authority where they differ: the star catalog it loads ends four words early (6 Pisc and 2 Ceti
missing, 91 Aqar's height not the listing's), and so does this version's.

`tools/` runs the tape in an emulated PDP-1 and compares the two; see [`tools/README.md`](tools/README.md).
