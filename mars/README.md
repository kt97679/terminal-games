# Mars (МАРС)

Mars for the terminal, in bash. The original MARS ran on Soviet PDP-11 clones - the DVK and the SM-4 under RT-11, with
a 15IE-00-013 terminal; it was known by 1988 (the book «Компьютерные игры», «Знание», lists it among the war games),
its author is unknown and its source is lost. This version was rebuilt from the program itself, `MARS.SAV` on the
games disk of the [soviet-tetris](https://github.com/corkscrewey/soviet-tetris) project, the disk XONIX and STALK came
from: the screen and the rules were read from its disassembly, and the two were checked against each other cycle by
cycle (see [How close to the original](#how-close-to-the-original)).

```
Количество марсиан =    10








                                                                            !
                                                                      *<O>*
                                                                        O!
                                                                        !
                                                         *****



                                                    O
                                                 O
                                     OO
                              O  OO                                ==#==
                           OOO   O    O    O    O    O    O    O
                      ...   I   /V\  /V\  /V\  /V\  /V\  /V\  /V\
              O        .   /~\  _M_  _M_  _M_  _M_  _M_  _M_  _M_
```

## Running

    bash mars.sh

It needs bash 4 or newer and a UTF-8 terminal of at least 80×24.

| Option | |
|---|---|
| `-o` | the graves as the 15IE-00-013 showed them: `/Ч\` (the program drew `/~\`, the terminal had `Ч` for `~`) |
| `-b BAUD` | the speed of the emulated terminal line, 4800 by default (see below) |
| `-f FILE` | the file of the players' results, `~/.mars` by default |
| `-h` | the options and the keys |

## Keys

| Key | |
|---|---|
| `7` `8` `9` | the launcher goes left, stops, goes right: fast |
| `4` `5` `6` | the same, at a middle speed |
| `1` `2` `3` | the same, slowly |
| the arrow keys, Home, End, PgUp, PgDn | as `8` `2` `4` `6`, `7`, `1`, `9`, `3` |
| space | fire |
| `q` | a full load of rockets (it costs as many points) |
| Ctrl-N or `a` | the autopilot on and off |
| `p` | pause |
| Ctrl-C, or Esc twice | flee: the round ends with a fine of 10000 |
| Ctrl-Z | suspend; `fg` brings the game back (the round is drawn again) |

Before a round the game asks which game to play (`N` `O` `K` `S` `W`), your password and your class (`0`-`5`, or `M`
for a marathon). An empty password quits, and so does Ctrl-C at the first or the last of these questions.

## Playing

Martians come in flying saucers `*<O>*`, one at a time, from the left or the right, cross the sky, change their
course and speed and bomb the 14 people at the bottom of the screen. You drive a rocket launcher along the ground -
it goes on in its direction until you stop it, and turns back at the sides - and shoot the saucers down. A rocket `!`
that meets a bomb `O` destroys it. A saucer that is hit blinks and explodes; a saucer that flies away comes back later.
The round is won when all the saucers of the class are shot down, and lost with the last person.

A bomb that hits the barrel puts the launcher out of action (`==O==`) for a while, longer with every hit; a second bomb
that falls on it while it is out of action keeps it there for as long as the bomb stays. A bomb that hits a person
kills them, and the person leaves a grave; a bomb can destroy the grave too. The launcher holds a few rockets
(`==#==` when there are none) and loads another one now and then. The autopilot (`$=!=$`) shoots at any bomb over the
barrel that would fall on a living person, repairs the launcher and gives it a rocket to do so, and charges for its
services.

The result of a round is a table:

| Line | Points |
|---|---|
| Вы провели сеанс # | the number of your round in this game |
| Затрачено времени | how much the launcher moved while saucers were in the sky (faster counts more, standing still not at all): minus an eighth of it |
| Уничтожено марсиан | +100 each |
| Перехвачено бомб | +10 each |
| Пущено ракет | −1 each, and the rockets bought |
| Повреждение установки | −40 a hit of the launcher |
| Услуги компьютера | the autopilot's time and work |
| Потеряно людей | the class's fine for each person: 321 in class 0 ... 71 in class 5 |
| Сврошено бомб | +1 for each bomb the saucers dropped |
| Разрушено захоронений | −20 a grave |
| ПРИЗ / ШТРАФ | won: (6 − class) × 128; lost: as much the other way; fled: −10000 |

Then come your best result in this game and class, and the best of all the players with their name. Lines with no
points are not shown.

### Classes

| Class | Saucers | Rockets | Saucers fly down to line | Pause in a cycle |
|---|---|---|---|---|
| 5 | 10 | 2 | 9 | longest |
| 4 | 15 | 3 | 11 | |
| 3 | 20 | 4 | 13 | |
| 2 | 25 | 5 | 15 | |
| 1 | 35 | 6 | 17 | |
| 0 | 45 | 7 | 18 | none |

Win a class with a total that is not negative and enough people left (11, 12 or 13, depending on the class) and you
are told to go to the next one, from 5 down to 0. `M` at the class prompt starts a marathon: classes 5 to 0 one after another, as long
as you keep winning; its total is a record of its own.

### Games

| | |
|---|---|
| `N` | normal |
| `K` | the saucers change course three times as often |
| `O` | a saucer hit by another saucer's bomb explodes (in the other games it only stalls), and a shot down saucer may come back to life while it blinks - the more saucers were killed by bombs, the likelier |
| `S` | `O` and `K` together |
| `W` | wild: everything of `O`, course changes seven times as often, more bombs, saucers come back to life more, and the autopilot now and then switches itself on or off |

### Players

Players are known by their password: the first time the game asks whether you play for the first time; then it keeps
your number of rounds and your best result in each game and class, and shows who holds the record. A password that
begins with a known one is taken for it (as in the original, which compared up to the end of the known one). Up to 16
players fit in the file.

## How close to the original

The screen, the rules and the results are the original's, and so are its quirks: a line of the results table that is
skipped leaves its count behind (`Потеряно людей 7192` is 7 written over the computer's 8192), the very first total
of a session is one point higher than the others (they all count one point too many), a saucer's bombing depends on bytes it reads from the program's own
code, and the texts keep the original's spelling («Сврошено бомб» - its text in small letters was retyped from a
version in capitals, where it was «СБРОШЕНО»). The random numbers are a table of 10000 made at the start of a round
from the time you took to choose the class, as in the original: the original counted its polls of the keyboard, here
200 µs make a poll. A key pressed before the class question makes the game ask again («Повторите еще раз»), as it did.

The tools in [`tools/`](tools/) play the original in an emulator and this script side by side with the same keys,
and compare the screen after every cycle of the game and at every question; they found them the same in every game,
class and kind of round they tried (see [`tools/README.md`](tools/README.md)).

The original had no timer: a cycle took as long as its output needed on the terminal line, plus a short pause that
depended on the class - about 20 cycles a second at 4800 baud. That is emulated here for a 4800 baud line; `-b 9600`
makes everything twice as fast.

What is different: the records are kept in a text file instead of the original's `MARS.DAT`; the arrow keys, `a`,
`p` and Esc are added; the graves are drawn `/~\` as the program meant (`-o` shows what the terminal showed); and the
password is shown in capitals, as the KOI-7 keyboard typed it.

## Editions

Five editions of MARS were compared before this one was chosen:

| Edition | Found | What it is |
|---|---|---|
| `MARS.SAV` (1986) | the DVK archive, `rt11_symbol_games` | the first: keys 4/5/6 and 1/2/3, autopilot shots bought with Ctrl-N, classes and the marathon; this copy has a much harder class 0 (100 saucers) |
| `MARS.SAV` | [pyJIoH/Mars](https://github.com/pyJIoH/Mars), a browser port that runs it in an emulator | the same with the usual class 0 and another file name |
| `MARS1.SAV` (1990) | the DVK archive | a generous branch: up to 75 rockets, short repairs, games `O` and `K` at the class prompt, Enter switches the autopilot, its table of results inside the program file; KOI-8 text |
| `MARS2.SAV` (1990) | the DVK archive | the five games, the keypad of speeds, the autopilot on Ctrl-N, saucers lower in the easy classes; KOI-8 text |
| `SMARS.SAV` (1993) | the DVK archive | `MARS2`'s game (97% the same code) writing to the terminal directly, with the texts in capitals |
| `MARS.SAV` (1989) | soviet-tetris, `games.dsk` | `SMARS`, packed and with the texts in small letters for the 15IE-00-013: **this port** |

The games disk's edition is the richest branch, its earliest dated copy, and comes from the same disk as XONIX and STALK.
