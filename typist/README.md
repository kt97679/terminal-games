# TYPIST

The touch typing tutor of 1982, in bash. TYPIST comes from Harris / Farinon Division of San Carlos, California, in
November 1982: VAX-11 BASIC under VMS, for the terminals it asks about - HP's, DEC's VT52 and VT100, Heath's H19. Its
note bears the name of Steve Swenson, and DECUS, the DEC users' society, gave it away with its 23 lessons on the VAX
SIG tape of fall 1983 (`[VAX83C.HARRIS]`). Its lessons are still in use: it is the first program of the line that
became Typist and GNU Typist, whose manual begins its history with a program "written for VAX/VMS BASIC by someone at
Harris Corp (Ft. Lauderdale, FL)", and GNU Typist's T, N and S series are these lessons - of the T series' 705 lines
of text, 684 are there unchanged.

This version is that program, line by line (the BASIC line numbers are in its comments), with the lessons file as
DECUS gave it at its end. Its arithmetic is VAX BASIC's: the speed and the errors are worked out in SINGLE, rounded as
a VAX rounds, and printed as `NUM1$` prints them. As there is no VAX BASIC here to run the original, the script was
checked against a second program written again from the BASIC source, screen by screen (see [`tools/`](tools/)).

A drill line of lesson T1, two keys wrong:

```
Use the left hand for the F and the right hand for the J.




fff jjj fff jj ff jj f j f j
        X    X
```

A speed page of lesson S2, typed in 13 seconds with two keys wrong - the blank after "chief" and the "a" of
"shall", which are in reverse video, as are the figures and the last line:

```
Ralph Waldo Emerson

My chief want in life is someone who shall make me do what I can.












                                       typing speed (words per minute) = 60
                                       with 3.07692 percent errors


         hit any key to continue
```

## Running

    bash typist/typist.sh

It needs bash 4 or newer and a terminal of at least 80×24. `-h` lists the lessons and the keys; there are no options.

## Playing

The program asks two questions. The first, `enter teminal type [ HP(1) , DEC(2) , Heath(3) ] ?`: answer 2 - this
terminal is taken for a VT100. The second, the lesson: `t1` to `t16` touch typing, `s1` to `s4` speed drills, `n1`
to `n3` the calculator keypad, in either case and with no blanks. Then the lesson, page by page:

- a page of text or a banner: read it, then any key;
- an instruction and a drill line: type the line; a wrong key puts an X under its place, with a beep, and you go
  on; RETURN at the end;
- a speed page: the text comes up and you type over it, RETURN at the end of each line; a wrong key shows the
  right character in reverse video; after the last line, the words a minute (five characters a word, the time in
  whole seconds) and the percent of errors.

At the questions and after a line, DEL rubs out a character and Ctrl-U the line, as VMS did. One lesson a run: at
its end the program ends. Ctrl-C quits, Ctrl-Z suspends.

The lessons:

| | |
|---|---|
| T1-T12 | touch typing on the standard keyboard: the home keys, then a few letters a lesson, the shift keys, the figures, some punctuation |
| T13 | "There is no Lesson 13!  Don't you know that 13 is an unlucky number?" |
| T14-T16 | the other symbols, on the layout of Heath's H19 and H89; T15 ends with two BASIC programs to type, a square root by Newton's method and a quadratic equation (whose roots, `-B+SQR(D)/2/A`, are a slip of their own) |
| N1-N3 | the numeric keypad of the H19 |
| S1-S4 | speed: its rules and practice; quotations from "famous (and not so famous) people"; Dickens, Swift and Stevenson; soliloquies from *Romeo and Juliet*, *Julius Caesar* and *The Merchant of Venice* |

## The original's ways

They are kept:

- A line with mistakes is not asked again. T1 says it is ("If you did make a mistake, I will beep at you and make
  you do the line again"); this program beeps and goes on. The lessons may be older than this program - in 2021 a
  [TUHS post](https://www.tuhs.org/pipermail/tuhs/2021-February/023072.html) remembered a typing tutor of before
  1979 that was "very probably a precursor" of this one.
- An instruction of two lines shows only its last (T5: "the end of each line."; T10).
- In a group of drill lines only the first comes with its instruction: each line clears the screen when done.
- Banners start at column 30, and their tabs push them further: "LESSON T3" stands at column 57.
- On the longest speed pages (in T15, S1, S3 and S4) the figures, on lines 20 and 21, cover the right half of the text's
  last lines.
- The clock is in whole seconds of the day: a test across midnight gives a negative speed, and one done within a
  second would stop the program with VAX BASIC's `%BAS-F-DIVBY_ZER, Division by 0`.
- A lesson that is not there - a slip of the name, a blank before it - stops the program: `%BAS-F-ENDFILDEV, End of
  file on device`. So does a terminal type that is not a number: `%BAS-F-ILLNUM, Illegal number`.
- The answer 1, HP, puts the HP's reverse video codes around the reversed text, and a VT100 shows them as an A
  before it and an @ after; Heath's codes show nothing. Reverse video comes with any answer: the program asks the
  VMS screen package for it too, which gives it on a VT100.
- "teminal".

Where this one differs:

- LINE FEED (Ctrl-J) at a question is RETURN here. bash's read turns a CR into a LF, so the two cannot be told
  apart; on the VAX an answer ended by LF was empty - the program looks for the CR - and no lesson was found.
- After a resize the screen is drawn again at the next key (bash runs its trap when its read returns).
- What could not be measured is as the VAX BASIC manual describes it: the first two lines of a run-time error (the
  channel, PC and traceback lines are left out), `NUM1$` rounding a halfway number up, `TIME(0)` in whole seconds.

## How it was checked

[`tools/`](tools/) holds the checks:

| File | |
|---|---|
| `fetch.sh` | fetches the original - the program, its lessons, its two notes - into `tools/orig/`, each file checked by its SHA-256 |
| `model.py` | TYPIST.BAS written again in Python from the BASIC source: the pages, VMS's reads, SINGLE in exact fractions, `NUM1$`, and a VT100 to show it all |
| `arith.py` | `typist.sh`'s arithmetic against the model's: 20,000 SINGLE divisions, 21,811 pairs of figures (a test of 0 seconds, across midnight, a whole day, halfway cases), 30 answers to `VAL` |
| `compare.py` | `typist.sh` in a pseudo-terminal, seen through a terminal emulator (pyte), against the model, a simulated pupil typing into both - mistakes, keys past a line's end, DEL and Ctrl-U, LF - and the screens compared before every RETURN, at every "hit any key" and at the end: 40 runs, each of the 23 lessons and the questions' cases, 1,584 screens; and the lessons in the script against the original file, byte for byte |
| `playtest.py` | what the model does not cover: `-h`, no terminal, a small one, a lesson from a shell and back, Ctrl-Z and fg at a question, in a drill and on a speed page, a resize, Ctrl-C, the terminal settings as they were |

    sh typist/tools/fetch.sh
    python3 typist/tools/arith.py
    python3 typist/tools/compare.py
    python3 typist/tools/playtest.py

They need python3; `compare.py` and `playtest.py` also need [pyte](https://github.com/selectel/pyte) and STALK's
terminal driver, [`../stalk/tools/human.py`](../stalk/tools/human.py). Each check was also shown to fail: 19 faults
planted in `typist.sh` one at a time - an X a column late, the errors not counted, `NUM1$` rounding down, a division
cut instead of rounded, a letter of the lessons changed, no redraw after `fg`, and others - were all caught.

## Where the sources are

The VAX SIG tape of fall 1983 is in the OpenVMS archive of digiater.nl,
<https://www.digiater.nl/openvms/decus/vax83c/>, its Harris directory at
<https://www.digiater.nl/openvms/decus/vax83c/harris/>:

| File | Bytes | SHA-256 | |
|---|---|---|---|
| `typist.bas` | 7,141 | `f0368d50…` | the program, 30 November 1982 |
| `typist` | 45,810 | `3e00ff77…` | the lessons, 13 November 1983 |
| `typist.doc` | 678 | `96f5d4e3…` | its note: "TYPIST - touch typing tutoring program / Steve Swenson, Harris-Farinon" |
| `aaareadme.txt` | 844 | `2893436f…` | the directory's note, with the contacts, Steve Swenson and John Chong |
| `typist.exe` | 11,264 | | the program, compiled |

The same directory has the authors' QD (a FORTRAN display of the print queues) and SCRFT.DIF. Its note says it
"replaces the [HARRIS] directory on earlier VAX SIG tapes", so TYPIST is on earlier tapes too. Should the archive go,
the names to search for are the directory's, `vax83c` and `harris`, and the files', `typist.bas` and `typist.doc`.

GNU Typist's lessons `t.typ`, `n.typ` and `s.typ` (in its source, <https://ftp.gnu.org/gnu/gtypist/>, and its
packages) are these lessons, under the GPL, in its own lesson language.
