# Patrol (ПАТРУЛЬ, КОСМОС)

A real-time Star Trek for the terminal, in bash. The original ran on Soviet PDP-11 clones - the DVK and the SM-4 under
RT-11, with a 15IE-00-013 terminal; it says «Автор: Салихов Л.В. Шк.604» and «(C) ABH CORP.», and it is known under
three names: KOSMOS.SAV on the disk of Symbol Games, and two copies changed by other hands - PATRUL.SAV on the games
disk of the [soviet-tetris](https://github.com/corkscrewey/soviet-tetris) project (the disk STALK, XONIX, MARS and KALAH
came from) and COSM.SAV (see [Editions](#editions)). Its source is lost. This version was rebuilt from the program
itself: the screen and the rules were read from its disassembly, and the two were checked against each other screen
by screen (see [How close to the original](#how-close-to-the-original)). The texts are KOSMOS's own.

```
########################  -ЛОКАТОР БЛИЖНЕГО ОБЗОРА-
#                      #   / *-+-+-+-+-+-+-+-+-* \     Координаты  ГЕЛИОСА
#    ВРЕМЯ.....1760    #   1 | . . . . . # . . | 1    ~~~~~~~~~~~~~~~~~~~~~
#    ЭНЕРГИЯ...3913    #   2 | . . . . . . . . | 2    Сектор.........1-5
#                      #   3 | . . . . . . . . | 3    Квадрант.......5-6
#                      #   4 | . . . . . . . . | 4 ___________________________
# обстановка спокойная #   5 | . . . . . G . . | 5 ! Локатор дальнего обзора !
#                      #   6 | . . . . . . . . | 6 |~~~~~~~~~~~~~~~~~~~~~~~~~|
#                      #   7 | . . . . . . . . | 7  █                       █
########################   8 | . . . . . . # . | 8  █  3.0     2.0     8.0  █
|~~~~~~~~~~~~~~~~~~~~~~|   \ *-+-+-+-+-+-+-+-+-* /  █  6.0     7.0     8.0  █
|=== ЗАЩИТНОЕ  ПОЛЕ ===|    \  1 2 3 4 5 6 7 8  /  |_________________________|
| 0%......50%.....100% |                О С Н О В Н О Й  Р Е Ж И М
| ████---------------- |
|                      |  Текущее значение :  20
|    ТОРПЕДЫ:  10      |  Расход энергии   :   5
|______________________|

  ++++++++++++++++++++    <- З Н А Ч Е Н И Е  З А Щ И Т Н О Г О  П О Л Я ->
 +     КЛИНГОНОВ      +  !====!====!====!====!====!====!====!====!====!====!
 + - - - - -- - - - - +            █
 +  ОСТАЛОСЬ   :   36 +  !====!====!====!====!====!====!====!====!====!====!
 +  УНИЧТОЖЕНО :    0 +  0%  10%  20%  30%  40%  50%  60%  70%  80%  90%  100%
  ++++++++++++++++++++
```

## Running

    bash patrul.sh

It needs bash 4 or newer and a UTF-8 terminal of at least 80×24.

| Option | |
|---|---|
| `-o` | the characters of the 15IE-00-013 terminal: the frames' `|` and `~` as `Э` and `Ч` |
| `-b BAUD` | the speed of the emulated terminal line, 4800 by default |
| `-h` | the options and the keys |

## Keys

The keys are the Latin letters of the original's keyboard; its help shows the Cyrillic letters of the same keys, and
those work too (`Ф` is `F`, `К` is `K`...).

| Key | |
|---|---|
| `1`-`9`, Home, PgUp, End, PgDn | the photon drive: `7 8 9 / 4 5 6 / 1 2 3` add to the speed in that direction (up to 3 each way), `5` stops; it moves the ship by itself, and the time and the energy go faster with the speed |
| the arrow keys | the impulse drive: one sector that way, for one of ten impulses |
| `M` | the drives: impulses, the accumulator, the speed |
| `I` | the impulse accumulator on or off: when on, it makes an impulse a tick for 36 of energy |
| `F` | phasers: a bar charges for each Klingon of the quadrant, at random, for energy; `1`-`7` fires at that one - the fuller its bar against your shield, the surer - and a full bar fires by itself; Enter ends |
| `T` | a photon torpedo: then its course, `1`-`9` (`5` - not to fire); the ship's speed is added to it |
| `Z` | the shield: the left and right arrows change it by ten, Enter ends; it takes a quarter of itself in energy a tick |
| `R` | repairs: the up and down arrows choose a device, left and right its speed; it costs energy a tick |
| `K` | the galaxy map |
| `D` | the diagnostics of the devices, or back to the coordinates and the long range scan |
| `B`, `O` | dock at a base or an automatic refueller next to the ship; undock |
| `L` | the death ray: it asks for a password |
| space | the keys of the mode |
| Ctrl-C | quits (as twice on RT-11) |
| Ctrl-Z | suspend; `fg` draws the screen again |

## Playing

The starship ГЕЛИОС (`G`) patrols a galaxy of 8×8 quadrants of 8×8 sectors, and has to destroy all the Klingons
(`K`) before the time (1800) or the energy (4000) run out. The time goes by itself - a unit every half a second, more
when the photon drive runs fast - and whatever happens happens then: about every three seconds the Klingons of the
quadrant move, lay mines (`$`) and attack, each hitting harder than the shield, damaging devices and taking energy;
devices repair themselves slowly when they are set to; a supernova may burn a quadrant with its Klingons (`*` on the
map); a truce may repair everything; the superklingon wanders from quadrant to quadrant and destroys the bases it
meets - it takes four torpedoes. Stars (`#`) and black holes (invisible) are in the way: flying into a star brakes and
damages the ship, into a black hole or a mine ends the game. A base (`B`, from four in class 1 to one in class 4)
refills the energy and the torpedoes and repairs everything; an automatic refueller (`A`) gives 1000 of energy and 3
torpedoes, once. The map shows for each quadrant visited or scanned its stars, a base or refueller, and its Klingons.

The class at the start - 1 to 4, from a green cadet to an admiral in retirement - decides how many Klingons there
are, how hard they hit and how many bases. The game ends with a message on why, and a word about you that depends on
your class and on whether any Klingon is left.

## How close to the original

[`tools/`](tools/README.md) runs the original in the PDP-11 emulator of STALK's tools, with RT-11's keyboard call of
the SJ monitor (which never waits), and `patrul.sh` with the same keys at the same moments - a moment is a loop of
polling the keyboard, a batch of the main wait or a poll of the phasers - and compares the screen at every one of
them. In 92 random scripts of 300 to 1500 loops - every key, the phasers, torpedoes, the shield, repairs, docking,
the death ray with right and wrong passwords - the screens were the same.

The time is a DVK's. The program has no clock: its time is a batch of 2048 polls of the keyboard. RT-11's own SJ
monitor (V5.3, from the soviet-tetris project's system disk), run in the emulator, takes 111 instructions for a poll
that finds no key; with the program's own three, a batch is 233472 instructions - 0.47 s at the 500000 instructions a
second of a DVK - and the terminal line takes the time of its output at 4800 baud. A key ends a batch at once, as it
did: typing fast held the time back.

Kept as the program had them:

- a Klingon's hit takes the energy twice (the routine subtracts it, then calls the one that subtracts and shows it);
- a supernova's message always says «уничтожено 0 клингонов»: the count was taken from a register that printing the
  status had just used;
- the coordinates panel prints the quadrant on the line «Сектор» and the sector on «Квадрант»;
- three wrong passwords of the death ray end the game however far apart, unless the right one came in between.

## Editions

- KOSMOS.SAV (Symbol Games) is the one ported: the Klingons, the password `HOBOT`.
- PATRUL.SAV (games.dsk) is KOSMOS with a rude name for the Klingons in thirteen of its texts and another password of
  six keys; nothing else. `tools/kosmos.patch` turns it back into KOSMOS, which is how `tools/fetch.sh` gets the
  original.
- COSM.SAV (Symbol Games) is KOSMOS packed, with its texts edited by someone else: «Автор unknown ... (Galaxy)», the
  Klingons as «карабасы», phasers as «фазоры», torpedo «стартеры», other ranks and messages, the same six-key password.

The program offers its instructions only when STTR.HLP is on the disk; no copy of it has been found.
