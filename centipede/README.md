# Centipede

Centipede for the terminal, in bash. It is a port of Glen Hoffing's CNTPED for the VT100, written in RATFOR for PDP-11 computers running RSX-11M (RCA
Government Communications Systems, 1982) and given away by DECUS, the DEC users' society, on its RSX83a tape.

```
┌───────────────────────────────────────────────────────────┐
│ °   ◆ ◆ ◆ ◆ ◆ ◆ ◆ °                           °     ° °   │         0
│         < ◆ ◆ ◆ ◆         °                               │
│                                               ° °       ° │
│                             °                             │
│   °                       °                       °       │
│         °                                                 │
│                               °                 °         │
│                                               °           │
│                                 °                         │
│                                           °         °     │
│                                 °               °         │
│   °                           °         °                 │
│                                                   °       │
│   °   °                     °   ° °                 °     │
│ °           °                         °                   │
├                                     °                     ┤
│ π                                               °         │
│                                                           │
│                                                           │
│                                                           │
│                         ┴                                 │
│                                                           │
└───────────────────────────────────────────────────────────┘     GUNS: 2
```

## Running

    bash centipede.sh

It needs bash 4 or newer and a UTF-8 terminal of at least 80×24 that has the VT100 line drawing characters, as xterm
and most terminal emulators do.

The original switched every line of the VT100 to double width, so its screen is 40 columns wide. Here every cell is
drawn as a character and a space, unless `-w` asks the terminal for the same double width lines.

| Option | |
|---|---|
| `-a` | plain ASCII: `A` the gun, `@` the centipede, `o` mushrooms, `X` the spider, `F` the flea, `S` the scorpion |
| `-o` | the scorpion as the original drew it, the VT100 symbol for HT (␉); many fonts lack it, so it is `HT` otherwise |
| `-w` | real double width lines, as on the VT100 (xterm has them) |
| `-h` | the options and the keys |

## Keys

| Key | |
|---|---|
| `1`-`9` as on the keypad (`8` up, `3` down and right, ...), or the arrow keys | move the gun one square |
| `5` | stop |
| space, or any letter | fire |
| `q`, or Esc twice | quit |
| Ctrl-Z | suspend; `fg` brings the game back and redraws it |

Held down, a key repeats. As on the VT100, you cannot move and fire at the same time by holding both.

## Playing

Your gun `┴` moves in the bottom third of the screen, below the line marked at its edges, and fires straight up; only
one bullet `│` flies at a time. Centipedes, a head `<` `>` `V` and up to eleven segments `◆`, wind back and forth
through the mushrooms `°`, a row lower each time they meet the edge, a mushroom or another centipede; at the bottom
they climb back, staying in your zone. A segment you hit becomes a mushroom; hit in the middle, the centipede splits in
two. A mushroom takes four shots.

The spider `π` crosses your zone again and again, eating mushrooms. Past 5000 points fleas `£` drop straight down,
leaving mushrooms behind; past 10000 a scorpion crosses the screen and poisons the mushrooms it touches (`*`), and a
centipede that meets a poisoned mushroom dives to the bottom. The spider, the fleas and the centipedes kill you if
they reach your gun. You have three guns and get one more every 12000 points; when a gun dies, the damaged and
poisoned mushrooms are mended, 5 points each.

| Shot | Points |
|---|---|
| a centipede's head | 100 |
| a segment | 10 |
| a mushroom (four shots) | 1 |
| the spider: far, nearer, close to your gun | 300, 600, 900 |
| a flea | 200 |
| the scorpion | 1000 |

## How close to the original

The creatures' moves, the timings and the scores follow the RATFOR source, and its variable names are kept, so the
two can be read side by side (as in the original, X is a row and Y a column). The scorpion is `HT` (`S` with `-w`)
unless `-o`, as the VT100's HT symbol is missing from many fonts.

## The original

Its source and documentation (`cntped.doc`, `readme.cen`) are in
[`ftp.nvg.ntnu.no/.../rsx83a/312354/`](../ftp.nvg.ntnu.no/pub/mirrors/metalab.unc.edu/computer-science/history/pdp-11/rsx/decus/rsx83a/312354/), in the files that start with `cen` and `cnt`.
