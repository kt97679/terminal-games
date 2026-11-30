# Pacman

Pacman for the terminal, in bash. It is a port of Glen Hoffing's PACMAN for the VT100, written in RATFOR for PDP-11
computers running RSX-11M (RCA Government Communications Systems, 1982) and given away by DECUS, the DEC users'
society, on its RSX83a tape.

```
┌───────────────┐   ┌───────────────┐
│· · · · · · · ·│   │· · · · · · · ·│
│°┌────┐·┌────┐·│   │·┌────┐·┌────┐°│
│·└────┘·└────┘·└───┘·└────┘·└────┘·│
│· · · · · · · · · · · · · · · · · ·│
│·┌────┐·┌┐·├────┬─┬────┤·┌┐·┌────┐·│                                 80
│·└────┘·││ · · ·│ │· · · ││·└────┘·│
│· · · · │├────┤·└─┘·├────┤│ · · · ·│
├──────┐·││·$· · · · · · ·││·┌──────┤
└──────┘·└┘·┌────▁▁▁────┐·└┘·└──────┘
:::::::  · ·│  #     &  │· ·  :::::::                                 @ @ @
┌──────┐·┌┐·└───────────┘·┌┐·┌──────┐
│      │·││%             ·││·│      │
├──────┘@└┘·├────┬─┬────┤·└┘·└──────┤
│· · · · · · · · │ │ · · · · · · · ·│
│·┌────┐ ┌─────┐·│ │·┌─────┐·┌────┐·│
│·└──┐ │ └─────┘·└─┘·└─────┘·│ ┌──┘·│
│° · │ │            · · · · ·│ │ · °│
├──┤·└─┘·┌┐·├────┬─┬────┤·┌┐·└─┘·├──┤
│· · · · ││ · · ·│ │· · · ││ · · · ·│
│·┌──────┘└────┐·│ │·┌────┘└──────┐·│
│·└────────────┘·└─┘·└────────────┘·│
│· · · · · · · · · · · · · · · · · ·│
└───────────────────────────────────┘
```

## Running

    bash pacman.sh

It needs bash 4 or newer and a UTF-8 terminal of at least 80×24 that has the VT100 line drawing characters, as xterm
and most terminal emulators do.

| Option | |
|---|---|
| `-a` | plain ASCII: `+ - \|` for the maze, `.` for the dots, `*` for the energizers |
| `-o` | the monsters as the original drew them, as the VT100 symbols for LF, CR, FF and NL (␊ ␍ ␌ ␤); many fonts lack them |
| `-h` | the options and the keys |

## Keys

| Key | |
|---|---|
| `8` `2` `4` `6`, or the arrow keys | up, down, left, right |
| `q`, or Esc twice | quit |
| Ctrl-Z | suspend; `fg` brings the game back and redraws it |

The digits are the VT100 keypad's arrows, as in the original. There is no need to hold a key: pacman goes on until he
meets a wall. A turn that is not open yet is remembered and taken at the first opening, unless you press another key
first.

## Playing

Eat every dot and energizer while the four monsters chase you: Lefty `%`, Curly `$`, Fluffy `#` and Nellie `&`.
After an energizer they turn into diamonds `◆` and you can eat them; when they become checkerboards `▒` they are about
to turn back. A cleared board is followed by a new one, faster, up to the sixth. Now and then a fruit appears under
the monsters' prison: `A` on the first board, `B` on the second, up to `F`. You have three pacmen and get one more at
10,000 points. Beside the maze: the score, the pacmen left, the fruit eaten.

| Eaten | Points |
|---|---|
| a dot `·` | 10 |
| an energizer `°` | 50 |
| the 1st, 2nd, 3rd, 4th monster after an energizer | 200, 400, 800, 1600 |
| a fruit: `A` apple, `B` berry, `C` cherry, `D` date, `E` eggplant, `F` fig | 100, 300, 500, 700, 1000, 2000 |

## How close to the original

The maze, the monsters' moves and speeds, the timings and the scores follow the RATFOR source, and its variable names
are kept, so the two can be read side by side. What differs is only how some things look:

- pacman is `@`; the original drew an asterisk;
- the tunnels are `:`, so you see where they are (the monsters slow down in them); the original's tunnel character
  is a blank in the VT100's graphics set;
- the monsters are `% $ # &`, as the VT100 symbols are missing from many fonts (`-o` shows them);
- the monsters' door is a lower block `▁`, as the VT100's horizontal scan line 7 is missing from many fonts.

## The original

Its source and documentation (`pacman.doc`, `readme.pac`) are in
[`ftp.nvg.ntnu.no/.../rsx83a/312354/`](../ftp.nvg.ntnu.no/pub/mirrors/metalab.unc.edu/computer-science/history/pdp-11/rsx/decus/rsx83a/312354/),
in the files that start with `pac`. This port was written in 2019, then checked against the source line by line and
corrected in 2026; the commits say what changed.
