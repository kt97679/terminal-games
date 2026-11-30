# Missile Command

Missile Command for the terminal, in bash. It is a port of Glen Hoffing's MISSIL for the VT100, written in RATFOR for PDP-11 computers running RSX-11M (RCA
Government Communications Systems, 1982) and given away by DECUS, the DEC users' society, on its RSX83a tape.

```
                                       0

                                            *           *
                  *                 *
                      *                                 *
                                    *     *

                                              +












    ┌─┐                               ┌─┐                               ┌─┐
  ┌─┘ └─┐   ┌─┬─┐   ┌─┬─┐   ┌─┬─┐   ┌─┘ └─┐   ┌─┬─┐   ┌─┬─┐   ┌─┬─┐   ┌─┘ └─┐
──┴─────┴───┴───┴───┴───┴───┴───┴───┴─────┴───┴───┴───┴───┴───┴───┴─────┴───
 °°°°°°°°°°                        °°°°°°°°°                         °°°°°°°°°°
```

## Running

    bash missile.sh

It needs bash 4 or newer and a UTF-8 terminal of at least 80×24 that has the VT100 line drawing characters, as xterm
and most terminal emulators do.

The original switched lines 1-23 of the VT100 to double width, so its sky is 40 columns wide; line 24, the missiles
left, stayed normal. Here every cell of the sky is drawn as two characters, unless `-w` asks the terminal for the same
double width lines.

| Option | |
|---|---|
| `-a` | plain ASCII: `+ -` for the bases and cities, `o` for smart bombs and missiles, `#` for explosions |
| `-w` | real double width lines, as on the VT100 (xterm has them) |
| `-h` | the options |

## Keys

| Key | |
|---|---|
| `1`-`9` as on the keypad (`8` up, `3` down and right, ...), or the arrow keys | set the gunsight moving |
| `5` | stop it |
| `a` `s` `d` | fire from the left, middle, right base |
| `q`, or Esc twice | quit |
| Ctrl-Z | suspend; `fg` brings the game back and redraws it |

The gunsight `+` keeps moving until it meets the edge or you press `5`: aiming is "move, stop".

## Playing

Bombs `*` and smart bombs `°` fall on your six cities and three missile bases. A missile flies from its base to where
the gunsight was when you fired, and explodes there in a cloud `◆` that grows, holds and fades; every bomb inside it is
destroyed. The missile takes time to get there, so lead your targets, and move on to the next one at once. Smart bombs
do more harm and are harder to hit. Now and then a bomber `=>` crosses the sky and drops a bomb; it can be shot down
too.

Each base has ten missiles, shown under it; firing from an empty or destroyed base beeps. After each wave the bases
are rebuilt and rearmed, and a harder wave begins; a destroyed city stays destroyed, but every 10000 points gives a
new one. The game ends when the last city falls.

| | Points, first wave |
|---|---|
| a city left at the end of a wave | 100 |
| a missile not fired in a wave | 10 |
| a bomb | 25 |
| a smart bomb | 50 |
| a bomber | 100 |

All but the missiles' points grow with the waves: double from the second, triple from the fourth, and so on to the
24th.

## How close to the original

The bombs' and the missiles' moves, the timings and the scores follow the RATFOR source, and its variable names are
kept, so the two can be read side by side (as in the original, X is a row and Y a column).

## The original

Its source and documentation (`missil.doc`, `readme.msl`) are in
[`ftp.nvg.ntnu.no/.../rsx83a/312354/`](../ftp.nvg.ntnu.no/pub/mirrors/metalab.unc.edu/computer-science/history/pdp-11/rsx/decus/rsx83a/312354/), in the files that start with `msl` and `mis`.
