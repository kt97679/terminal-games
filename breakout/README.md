# Breakout

Breakout for the terminal, in bash. It is a port of Glen Hoffing's BRKOUT for the VT100, written in RATFOR for PDP-11
computers running RSX-11M (RCA Government Communications Systems, 1982) and given away by DECUS, the DEC users'
society, on its RSX83a tape.

```
┌───────────────────────────────────────────────────────────────┐
│                                                               │     10
│   ┌───┬───┬───┬───┬───┬───┬───┬───┬───┬───┬───┬───┬───┬───┐   │
│   ├───┼───┼───┼───┼───┼───┼───┼───┼───┼───┼───┼───┼───┼───┤   │
│   ├───┼───┼───┼───┼───┼───┼───┼───┼───┼───┼───┼───┼───┼───┤   │
│   ├───┼───┼───┼───┼───┼───┼───┼───┼───┼───┼───┼───┼───┼───┤   │
│   ├───┼───┼───┼───┼───┼───┼───┼───┼───┼───┼───┼───┼───┼───┘   │
│   └───┴───┴───┴───┴───┴───┴───┴───┴───┴───┴───┴───┴───┘       │
│                                                               │
│                                                               │
│                                                           °   │
│                                                               │
│                                                               │
│                                                               │
│                                                               │
│                                                               │
│                                                               │
│                                                               │
│                                                               │
│                                                               │
│                                                               │
│                                                               │
│                 ▔▔▔▔▔▔                                        │       °   °
└───────────────────────────────────────────────────────────────┘
```

## Running

    bash breakout.sh

It needs bash 4 or newer and a UTF-8 terminal of at least 80×24 that has the VT100 line drawing characters, as xterm
and most terminal emulators do.

The original switched every line of the VT100 to double width, so its screen is 40 columns wide. Here every cell is
drawn as two characters, unless `-w` asks the terminal for the same double width lines.

| Option | |
|---|---|
| `-a` | plain ASCII: `+ - \|` for the walls and bricks, `0` for the ball, `=` for the paddle |
| `-o` | the paddle as the original drew it, the VT100's horizontal scan line 1; many fonts lack it |
| `-w` | real double width lines, as on the VT100 (xterm has them) |
| `-h` | the options and the keys |

## Keys

| Key | |
|---|---|
| `4`, `a`, `h` or the left arrow | the paddle left |
| `6`, `d`, `l` or the right arrow | the paddle right |
| `q`, or Esc twice | quit |
| Ctrl-Z | suspend; `fg` brings the game back and redraws it |

A key moves the paddle one step; held down, it repeats.

## Playing

Five rows of bricks hang near the top; the ball bounces off the walls, the bricks and your paddle, and every brick it
hits is gone. Clear them all and a new wall appears. A ball that gets past the paddle is lost; you have three, and
the ones in reserve are shown at the bottom right. The longer a ball stays in play, and the higher your score, the
faster it goes.

A brick is worth 10 to 50 points, more the higher its row: a whole wall of 70 is worth 2100.

## How close to the original

The ball's moves and speeds, the bounces, the timings and the scores follow the RATFOR source, and its variable names
are kept, so the two can be read side by side (as in the original, `BALLX` is the ball's row and `BALLY` its
column). The paddle is a block `▔` unless `-o`, as the VT100's scan line 1 is missing from many fonts.

## The original

Its source and documentation (`brkout.doc`, `readme.bko`) are in
[`ftp.nvg.ntnu.no/.../rsx83a/312354/`](../ftp.nvg.ntnu.no/pub/mirrors/metalab.unc.edu/computer-science/history/pdp-11/rsx/decus/rsx83a/312354/), in the files that start with `bko` and `brk`.
