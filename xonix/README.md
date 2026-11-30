# Xonix

Xonix for the terminal, in bash. The original XONIX was written in 1986 by I.Yu. Nikolaev (NICEVT) for Soviet PDP-11
clones - the DVK and the SM-4 under RT-11, with a 15IE-00-013 terminal. Its source is lost; this version was rebuilt
from the program itself, `XONIX.SAV`, found on an RT-11 disk image of the
[soviet-tetris](https://github.com/corkscrewey/soviet-tetris) project: the screen and the rules were read from its
disassembly.

```
################################################################################
################################################################################
###                                     *                            0       ###
###                                     *                                    ###
###                                     *                   0                ###
###                                     *                                    ###
###                                     *                                    ###
###                                     *                                    ###
###                                     @                                    ###
###                                                                          ###
###                                                                          ###
###                                                                          ###
###                                                                          ###
###                                                                          ###
###                                                                     0    ###
###                                                                          ###
###                                                                          ###
###                                                                          ###
###                                                                          ###
###                                                                          ###
###                                                                          ###
################################ ###############################################
################################################################################
Result:     0                G a m e:   0         Attempts:      9   Time:  61
```

(with `-a`; without it the land is drawn in reverse video)

## Running

    bash xonix.sh

It needs bash 4 or newer and a UTF-8 terminal of at least 80×24.

| Option | |
|---|---|
| `-a` | plain ASCII: the land is `#` instead of reverse video |
| `-o` | the player and the balls as the 15IE-00-013 showed them: `¤` and `o` |
| `-b BAUD` | the speed of the emulated terminal line, 4800 by default (see below) |
| `-h` | the options and the keys |

## Keys

| Key | |
|---|---|
| `8` `4` `6` `5` (the keypad's cross), the arrow keys, `w` `a` `s` `d` or `k` `h` `j` `l` | up, left, right, down |
| space | stop |
| `p` | pause |
| Ctrl-L | back to the title |
| `q`, or Esc twice | quit |
| Ctrl-Z | suspend; `fg` brings the game back |

On the title: Ctrl-O or Enter starts, Ctrl-L or `q` quits.

## Playing

The whole screen is the field. You, `@`, move on the land around the sea; in the sea you leave a trail `*`. Back on
the land, the trail and every part of the sea with no ball in it become land. Balls `0` bounce around the sea and off
each other. You lose an attempt when a ball touches your trail, when you run into your own trail, or when you come
back to the land at the very cell where you left it; you start again where the trail began.

Black bugs, holes in the land, move around it: if one catches you on the land, you lose an attempt and start again at
the top. Time (61 seconds) runs only while you are on the land; when it runs out, one more bug comes out, three at
most, and after that you lose an attempt. Fill 1000 cells of the sea to go to the next level, with one more ball and
one more attempt. Every filled cell is a point.

## How close to the original

The screen and the rules are the original's. The original had no timer: it ran as fast as the terminal line took its
output, so it got slower with more balls, and after every trip the land filled up slowly from top to bottom. That is
emulated here for a 4800 baud line; `-b 9600` makes everything twice as fast. The original counted time in its own
cycles, 1.2 to 1.6 units a second at 4800 baud; here time is counted in seconds, as the game is remembered. The
15IE-00-013 showed the land, character 127, as a solid block; here it is reverse video.

## The original

`XONIX.SAV` is not kept here, as its copyright is unknown; `sh ../stalk/tools/fetch.sh` downloads it with the STALK
binary into `../stalk/tools/`, and `python3 ../stalk/tools/rt11play.py ../stalk/tools/XONIX.SAV` plays it in a PDP-11
emulator (Python 3; Ctrl-C twice ends it, as in RT-11).
