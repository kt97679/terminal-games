# LUNAR

The lunar landing game of 1969, in bash. Jim Storer wrote it in the fall of 1969, a few months after Apollo 11, at
Lexington High School (Massachusetts), in FOCAL on the school's PDP-8/I; DEC put it in its users' program library
in 1970, and it was soon copied, rewritten and ported everywhere - into BASIC for *101 BASIC Computer Games* among
them. It is the first of all the lunar landers: a teletype, a capsule falling from 120 miles, and a question every
ten seconds - how much fuel to burn.

This version is that program, line by line, and with FOCAL's own arithmetic: the floating point of FOCAL, 1969, to
the bit - three 12-bit words, its rounding and truncations, its square root, its way of reading and typing numbers.
For the same answers it types what the PDP-8 typed, to the character: the two games printed in 1969 come out as on
their paper, and so do the hundreds more played against FOCAL itself, run in an emulated PDP-8 (see
[`tools/`](tools/)). Added: a picture of the descent in braille dots above the teletype's lines.

```
 LUNAR, 1969: THE ALTITUDE AGAINST THE TIME
 120 MI  ⠒⠢⠤⠤⠤⠤⠤⠤⠤⠤⣀⣀⣀⣀⣀⣀⣀⣀⡀
                           ⠈⠉⠉⠉⠉⠉⠒⠒⠒⠤⠤⠤⣀⣀
  10 MI                                  ⠉⠑⠒⠤⢄⡀
   1 MI                                       ⠈⠑⠢⣀
1000 FT                                           ⠑⠢⠤⠤⠤⠤⣀⣀   ⢀⣀⣀⡀  ⢀⣴⣄
                                                          ⠉⠉⠉⠁  ⠈⠉⠉⠑⠓⠑
 100 FT
  10 FT
      0 ⣀⣀⣀⣠⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣄⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣠⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣄⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣠⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣄⣀⣀⣀⣀⣀⣀⣀⣀⣀
   SECS  0                60               120              180             240
     130              3   1990        1176.06      4300.0      K=:200
     140              0   5040         556.96      2300.0      K=:170
     150              0   1040       -  21.21       600.0      K=:0
     160              0   1087          14.79       600.0      K=:0
     170              0    606          50.79       600.0      K=:30
     180              0    436       -  27.90       300.0      K=:0
     190              0    581           8.10       300.0      K=:8
     200              0    425          13.17       220.0      K=:10
     210              0    253          10.30       120.0      K=:
```

(The second game of the 1969 printout, at 210 seconds: 253 feet up, coming down at 10 miles an hour, 120 pounds of
fuel left. A negative velocity is upwards.)

## Running

    bash lunar/lunar.sh

It needs bash 4 or newer and a terminal; for the picture a UTF-8 terminal with braille characters (U+2800-28FF) of
at least 72×22 - a smaller one gets the teletype alone. The lines the teletype types scroll below the picture; at
the end the picture goes and the whole printout stays on the screen, as it would on the teletype's paper.

| Option | |
|---|---|
| `-t` | the teletype alone, no picture |
| `-s` | at the speed of a Teletype Model 33: ten characters a second |
| `-h` | the options |

## Playing

    CONTROL CALLING LUNAR MODULE. MANUAL CONTROL IS NECESSARY
    YOU MAY RESET FUEL RATE K EACH 10 SECS TO 0 OR ANY VALUE
    BETWEEN 8 & 200 LBS/SEC. YOU'VE 16000 LBS FUEL. ESTIMATED
    FREE FALL IMPACT TIME-120 SECS. CAPSULE WEIGHT-32500 LBS

Every ten seconds a line: the time, the altitude in miles and feet, the velocity in miles an hour (downwards; a
minus is upwards), the fuel left, and `K=:` - type the rate to burn the fuel at, in pounds a second, and Enter: 0,
or anything from 8 to 200 (fractions too). Anything else is NOT POSSIBLE, and asked again. When the fuel runs out
the capsule falls freely. On the moon, the impact velocity decides:

| Impact velocity | |
|---|---|
| under 1 mph | PERFECT LANDING !-(LUCKY) |
| under 10 | GOOD LANDING-(COULD BE BETTER) |
| under 22 | CONGRATULATIONS ON A POOR LANDING |
| under 40 | CRAFT DAMAGE. GOOD LUCK |
| under 60 | CRASH LANDING-YOU'VE 5 HRS OXYGEN |
| 60 and over | SORRY,BUT THERE WERE NO SURVIVORS-YOU BLEW IT! IN FACT YOU BLASTED A NEW LUNAR CRATER ... FT. DEEP |

Then TRY AGAIN? - `YES` or `NO`. After NO comes FOCAL's `*`, where `G` runs the program again and anything else ends
it. The teletype had capitals only: small letters typed are taken as capitals.

What FOCAL makes of what is typed is kept, oddities and all: an answer is read as FOCAL reads a number, so `1.5E2`
is 150, a letter (but E) is a digit worth 1 to 26 (`YES` is the number 25E19 - which is how the program tells it
from `NO`, 155; and `N0`, with a zero, is 140: asked again, as in the 1969 printout), a line with nothing on it is
0, and a number of more than ten digits is FOCAL's error `?23.36 @ 02.20`, after which the program is back at `*`
(`G` to play again).

## How it is done

The program is the listing of 1969, the one in the scan of Jim Storer's own printout, each line of it a branch of
a `case`, its expressions taken apart as FOCAL's evaluator takes them: its operators' priorities are `^` `*` `/`
`-` `+`, highest first, so `M*G/Z*K` is (M·G)/(Z·K) and `N+S*K-M` is N+(S·K−M), and every operation is rounded to
three words on its own. The arithmetic is FOCAL's floating-point package (FLOAT.ZZM), routine by routine, done
with bash's 64-bit integers: the 36-bit accumulator with its guard word, the alignment, the normalization, the
24-by-24-bit multiplication, the bit-by-bit division, the integer powers by repeated multiplication, FSQT's
Newton's method from its fixed first guess, FITR (which rounds up a fraction of 0.99976 or more), the input
conversion (digits into a 36-bit integer, then a multiplication by 10 or 0.1 for each place) and the output
(scaled by 10 and 0.1, digits by multiplying by ten, rounded up from a 4 in the next digit). The game's numbers -
16000.0, 3539.86 - come out exactly as printed in 1969 because they are computed exactly as then.

Also kept: the bug Martin C. Martin found in 2024 - the time to the lowest point of a rising-again descent (line
08.10) is underestimated, the factor of two left out of the quadratic formula, so that a landing burnt to
perfection can go back up instead of touching down.

The picture: the altitude on a logarithmic scale (so the last hundred feet show as well as the first hundred
miles), against the time, 240 seconds wide or more if the descent takes longer; the trail of every step the
program took (more than one between two lines when it closes in on the ground), the capsule along it, its flame
while it burns; on the moon, the capsule upright, or on its side after a hard landing, or a crater.

## The original

The listing and the two sample games, from Jim Storer's box of 1969 printouts, are at his page,
<https://cs.brandeis.edu/~storer/LunarLander/LunarLander.html>; the scans are also in
[jhinrichsen/lunar-lander](https://github.com/jhinrichsen/lunar-lander) (`doc/`), with a transcription of the
listing and FOCAL, 1969's paper tape for SIMH. FOCAL's sources, recreated by Charles Lasner, are in the PiDP-8/I
project. [`tools/fetch.sh`](tools/fetch.sh) fetches the tape and the transcription (and puts the transcription back
as the listing has it); they are not kept here.

The printouts of 1969 have no `=` before the numbers that FOCAL, 1969 types: their FOCAL was patched not to (its
source says how); this version, like those printouts, has none.
