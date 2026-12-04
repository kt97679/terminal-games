# Kalah (КАЛАХ)

Kalah for the terminal, in bash: you against the computer, two people, or the computer against itself. The original
KALAH ran on Soviet PDP-11 clones - the DVK and the SM-4 under RT-11, with a 15IE-00-013 terminal; it is a Pascal
program of 1983 whose author is unknown. This version was rebuilt from the program itself, `KALAH.SAV` on the games
disk of the [soviet-tetris](https://github.com/corkscrewey/soviet-tetris) project (the disk STALK, XONIX and MARS came
from): the screen, the rules and the computer's play were read from its disassembly, and the two were checked against
each other screen by screen (see [How close to the original](#how-close-to-the-original)). The computer makes the same
moves as the original, and takes as long to think as it did on a DVK.

```
                   A ХОДИТ :           B ХОДИТ :5

-------------------------------------------------------------------------------
КАЛАХ A11|A 6     4|A 5     3|A 4     1|A 3     1|A 2     2|A 1     0|КАЛАХ B34
         |         |         |         |         |         |         |
         |         |         |         |         |         |         |
         |         |         |         |         |         |         |
         |         |         |         |         |         |         |
         |         |         |         |         |         |         |
         | *       |         |         |         |         |         | *
         | *  *  * | *  *  * | *       | *       | *  *    |         | *  *  *
         |         |         |         |         |         |         | *  *  *
         ------------------------------------------------------------- *  *  *
         |B 1     0|B 2     3|B 3     2|B 4     0|B 5     0|B 6    11| *  *  *
         |         |         |         |         |         |         | *  *  *
         |         |         |         |         |         |         | *  *  *
         |         |         |         |         |         |         | *  *  *
 *  *    |         |         |         |         |         | *  *    | *  *  *
 *  *  * |         |         |         |         |         | *  *  * | *  *  *
 *  *  * |         |         |         |         |         | *  *  * | *  *  *
 *  *  * |         | *  *  * | *  *    |         |         | *  *  * | *  *  *
         |         |         |         |         |         |         |
-------------------------------------------------------------------------------
```

## Running

    bash kalah.sh

It needs bash 4 or newer and a UTF-8 terminal of at least 80×24.

| Option | |
|---|---|
| `-o` | the characters of the 15IE-00-013 terminal: the walls `|` as `Э`, «Bad integer» as `BАД ИНТЕГЕР`, Latin letters typed after a Cyrillic question as small Cyrillic ones |
| `-n` | no key when a game is over: the next one begins a second later, as in the original |
| `-b BAUD` | the speed of the emulated terminal line, 4800 by default |
| `-h` | the options |

## Playing

Each side has six pits - A's along the top, numbered 1 to 6 from right to left, B's along the bottom from left to
right - and a kalah: A's on the left, B's on the right. Every pit starts with six seeds; a seed is a star, and the
number in the corner of a pit is how many it has. A move takes all the seeds of one of your pits (they appear in a row
above the board) and sows them one by one counterclockwise: into your next pits, your kalah, the opponent's pits, but
never the opponent's kalah.

- If the last seed falls into your kalah, you move again.
- If it falls into an empty pit of yours and the pit opposite has seeds, the seed and all of those go to your kalah.
- When all the pits of one side are empty, the seeds left on the other side go to its kalah, and the game is over;
  it is also over as soon as a kalah has more than 36 seeds - half of the 72.

The program asks who plays A and who plays B - `М` (or `M`) for the machine, `Ч` (or `^`, which was the same key) for a
person - and, for the machine, how many moves ahead it looks: 1 to 10 (a move again counts as a move). Then who goes
first: `A` or `B`. Every answer ends with Enter, and a wrong answer brings the question again. The machine at depth 1
or 2 is quick and weak; depth 3 took about a second a move on the DVK, 4 about five, 5 half a minute, 6 a few minutes,
and so it is here. A person's move is the number of a pit with seeds, and Enter.

When a game is over, «НАЖМИТЕ ЛЮБУЮ КЛАВИШУ» (press any key) comes above the board, and a key begins the next one.
That is this version's: the original had no message - the last board stayed for less than a second and the
questions of the next game came (`-n` does that). The program never ends; Ctrl-C quits. Ctrl-Z suspends it, and `fg`
draws the screen again.

As in the original, the keyboard is the KOI-7 one of the terminal: Latin letters are capitals, and a Cyrillic letter
is the Latin key it shared. So `Б` answers B as well as `B` does, but `В` (the key of `W`) does not, although the
question says «А ИЛИ В»; `Ъ` was the DEL key and erases. A move typed with something after it (`3 4`, `3x`) is the
first number; letters where a number is expected print «Bad integer» where the cursor is - under the line typed - and
the question comes again; empty lines are skipped, as the Pascal of the original skipped them.

## How close to the original

[`tools/`](tools/README.md) runs the original `KALAH.SAV` in the PDP-11 emulator of STALK's tools and `kalah.sh` with
the same lines typed, and compares the screen at every line read, before every move and at the end of every game. In
sessions of random choices - the machine against itself at depths 1 to 4, against random moves of a person with wrong
ones among them, both people, two games in a row - every screen was the same. That includes the moves of the machine:
its evaluation was in the FIS floating point of the PDP-11 (a 24-bit fraction, truncated at every operation), and
`kalah.sh` does every one of those operations exactly, in integers.

The time is the DVK's: 500000 instructions a second, and a 4800 baud line that the program waited for when RT-11's 64
characters of output were taken. The time of a search is counted from what it did (positions looked at, evaluations,
seeds sown), with the cost of each measured on the original (within 3% for any move that took more than 0.1 s). A
game of the machine against itself at depth 3 takes 66 s here and 67 s by that model of the original.

## The program

The game is a Pascal program; the notes here are its addresses in `KALAH.SAV`.

- The search (11002) tries the pits 1 to 6 of the side to move on a copy of the board and keeps the first that is
  better than the best so far, beginning from -20000; a move again continues with the same side and one less depth,
  otherwise the opponent's value is negated. A finished game is worth +10000 to the side with more than 36 seeds,
  -10000 to the other, 0 for a draw - whatever the depth.
- The evaluation (10110) of a board for a side is `K + 17.3/(37 - K) - 40/S` for the side, minus the same for the
  opponent, plus 1.72, where `K` is the kalah and `S` a sum over the pits from a table of 13 × 6 numbers (1 to 12) by
  a pit's number and its seeds mod 13.
- The end of a game (6364) is checked after every move: a side with no seeds gives the other side's to its kalah.
- Line input is the Pascal runtime's: answers are the first character of a line, uppercased by subtracting 32 from
  codes from 140 up (which makes the Cyrillic letters Latin), and numbers are read as Pascal reads them, across lines.

## Other editions

The program is known in two builds of 1983 and a damaged copy of one of them:

- `KALAH.SAV` of games.dsk, of 7 September 1983, the one ported here: its evaluation is in the floating point of the
  FIS instructions, which the SM-4 had and the DVK's К1801ВМ1 had not.
- `KALAH.SAV` of `rk6.dsk` in [kotofay337/pdp11games](https://github.com/kotofay337/pdp11games), of 3 October 1983:
  the same program with the evaluation rewritten in integers - `500 K + 8650 mod (37 - K) + (-2000 mod S)` for each
  side, `mod` where the division was meant, and -4 instead of -40. Its machine plays worse.
- `KALAH.SAV` of the disk of Symbol Games (`rt11_symbol_games.dsk`), dated 1985: that integer build with one bit
  damaged - 016776 for 016676 at 10244 - which makes the loop moving the last seeds to a kalah run zero times: the
  game ends with seeds left in the pits, and the machine counts such an end as a draw unless a kalah already has more
  than 36.
