# Stado (СТАДО)

«Стадо» ("the herd") for the terminal, in bash. The original is `STADO.SAV` on the disk image `rk6.dsk`
([kotofay337/pdp11games](https://github.com/kotofay337/pdp11games)), dated 1988: "АВТОР ИГРЫ - А. Л. ПАЖИТНОВ",
"МЕЛКИЕ ДОРАБОТКИ - Р. А. БРОНШТЕЙН" - a puzzle by the author of Tetris, in Russian, written in Pascal for RT-11
and the DVK's terminal, the Elektronika 15IE-00-013. Its source is lost; this version was rebuilt from the machine
code and checked against the original run in an emulator, byte for byte.

```
ВЫИГРАНО: 0   ПРОПУЩЕНО: 0
===============================              ИСТОЧНИКИ ПРИТЯГИВАЮЩЕГО ИЗЛУЧЕНИЯ
! . . . . . . . . . . . . . . !                И ПРИТЯГИВАЕМЫЕ ИМИ ЧЕРЕПАХИ:
! . . . . . . . . . . . . . . !                     ABCD     EFGH
! . . . . . . . . . . . . . . !                         \   /
! . . . A . . E . . . . . . . !                          1 2
! . . . . . B . . . D . . . . !                        . . . .
! . . . . F . . C . . . . . . !               ADFG <-7 . . . . 3-> ABEF
! . . . . . . . . . . . . . . !               BCEH <-8 . . . . 4-> CDGH
! . . . . . . . . . . . . . . !                        . . . .
! . . . . . . G . . . . . . . !                          5 6
! . . H . . . . . . . . . . . !                         /   \
! . . . . . . . . . . . . . . !                     ACEG     BDFH
! . . . . . . . . . . . . . . !
! . . . . . . . . . . . . . . !                     ЧЕРЕПАХИ
! . . . . . . . . . . . . . . !            И ПРИТЯГИВАЮЩИЕ ИХ ИСТОЧНИКИ:
============================+==         1                 1                 1
                                      7 А 3             8 B 3             8 C 4
                                        5        1        6        2        5
PLEASE                                         7 D 4             8 E 3
                                        2        6        2        5        2
                                      7 F 3             7 G 4             8 H 4
                                        6                 5                 6
```

## Running

    bash stado/stado.sh

It needs bash 5 or newer (for its clock) and a UTF-8 terminal of at least 80×24.

| Option | |
|---|---|
| `-b baud` | the terminal line's speed: 4800 (the default, as the DVK's 15IE-00-013 had it), 9600, ...; 0 - no limit |
| `-h` | the options and the keys |

## Keys

Everything is typed as a line and ended with Return, as RT-11 took it: echoed, Delete takes back a character,
Ctrl-U the line. At "ВАМ НУЖНА ИНСТРУКЦИЯ?[Y]" `Y` gives the rules (anything else, Return alone too, does not); then
at PLEASE the number of a source, `1`-`8`; `0` asks "ХОТИТЕ ЗАКОНЧИТЬ ПАРТИЮ?[Y]" - `Y` ends it. Ctrl-Z suspends,
Ctrl-C quits. Latin letters are sent as capitals and Cyrillic ones as their KOI-7 codes, as the terminal's keyboard
did.

## Playing

Eight electric turtles, A to H, graze in a square pen; lead them out through the exit (`+`, in the bottom fence)
one by one in alphabetical order. On each side of the pen are two sources of attracting radiation: 1 and 2 at the
top, 3 and 4 on the right, 5 and 6 at the bottom, 7 and 8 on the left. Switched on, a source moves the four turtles
it attracts (the tables at the right: by source, and by turtle) a step towards its side - each one that sees it, with
no other turtle between it and that side. A turtle that reaches the fence runs away; one that reaches the exit out
of its turn runs away too. The score at the top counts the turtles led out in turn (ВЫИГРАНО) and those lost
(ПРОПУЩЕНО); when all eight are gone, the program ends.

## How close to the original

The rules, the screen and its order are the original's: what stado.sh sends to the terminal is what the original
sent, byte for byte (`tools/compare.py`), on scripts of typed lines and on games played by a player that watches
the original's memory. The program speaks to both of the 15IE-00-013's command sets: the VT52's, and after `Esc E`
the terminal's own, whose codes it uses at the start to slide its two tables from the left of the screen to the
right - 45 and 38 steps of a line feed and an inserted space for each row - with nothing but the 4800-baud line to
pace it (2.3 and 2.0 s). stado.sh sends the screen at the line's pace, and shows the terminal's own codes as a
modern terminal can (`ETB` back to the VT52's set; `BS` home, `FF` clear, `NAK` a new line, `DC3` a space put in at
the cursor).

Some of the original's ways, kept:

- **The start.** Turtles A-D always stand in the columns 5, 7, 9 and 11, each in the row 4, 6 or 8; E-H in the rows
  5, 7, 9 and 11, each in the column 4, 6 or 8 - 6561 starts in all. Which one comes from the number of looks at the
  keyboard while the first question waits for its line (the random numbers: seed × 13077 + 6925, 15 bits, as in
  Tetris 1985).
- **`[Y]` is not a default**: only `Y` gives the rules.
- **The runtime's reading of a number**: an empty line is passed over (the next one is read); blanks, a comma and a
  sign may come first; the number ends at anything not a digit (`4 5` is 4). Letters, or a number past 32767, give
  the runtime's own warning, "WARNING: ILLEGAL VALUE FOR INTEGER", " PROGRAM COUNTER: 10624" (4156 at the rules'
  question), and the value -32768: "???????".
- **The game ends when all eight are gone, or at `0` and `Y`**: there is no next game; the program ends.

Not as the original: the keys typed before the program reads them are echoed when it does (RT-11 echoed each one
at once); Ctrl-Z.

## How it was checked

See [tools/README.md](tools/README.md).
