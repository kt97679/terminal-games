# Tetris (TET85)

TETRIS for the terminal, in bash. The original is `TET85.SAV` on the disk image `rk6.dsk`
([kotofay337/pdp11games](https://github.com/kotofay337/pdp11games)): "GAME BY PAJITNOV A.L.", "(C) ВЦ АН СССР. 1985" -
a Tetris of the Computing Centre of the USSR Academy of Sciences, the year after Alexey Pajitnov's first one, in
English, written in Pascal for RT-11 and a VT52. Its source is lost; this version was rebuilt from the machine code,
routine by routine, and checked against the original run in an emulator, byte for byte.

```
FULL LINES: 16
LEVEL:2                  <! . . . . . . . . . .!>
SCORE:180                <! . . . . . . . . . .!>   7:LEFT  8:TURN  9:RIGHT
 $                       <! . . . . . . . . . .!>   4:SPEED UP  5:DROP
                         <![][] . . . . . . . .!>   1:LOOK AHEAD
                         <![][] . . . . . . . .!>   0:ERASE THIS TRANSPARENT
                         <! . . . . . . . . . .!>
                         <! . . . . . . . . . .!>
                         <! . . . . . . . . . .!>
                         <! . . . . . . . . . .!>
                         <! . . . . . . . . . .!>
                [][][][] <! . . . . . . . . . .!>
                         <! . . . . . . . . . .!>
                         <! . . . . . . . . . .!>
                         <![][][] . . . . . . .!>
                         <![][][] .[] .[] . . .!>
                         <![][][] .[][][][] .[]!>
                         <![] .[][][][][][][][]!>
                         <![][][] .[][][][][][]!>
                         <![][][][][][][][][] .!>
                         <![][][][][][][][] .[]!>
                         <!====================!>
                           \/\/\/\/\/\/\/\/\/\/
```

## Running

    bash tet85/tet85.sh

It needs bash 5 or newer (for its clock) and a UTF-8 terminal of at least 80×24.

| Option | |
|---|---|
| `-o` | the original's way: the screen drawn at the line's pace, the cursor seen, the keys taken twice a row (see below) |
| `-b baud` | the terminal line's speed: 4800 (the default, as the DVK's 15IE-00-013 had it), 9600, ...; 0 - no limit (the game then keeps the pace it has at 4800, without the line's part) |
| `-h` | the options and the keys |

## Keys

| Key | |
|---|---|
| `7`, ← | left |
| `9`, → | right |
| `8`, ↑ | turn |
| `5`, space, ↓ | drop |
| `4` | faster: the next level (up to 9) |
| `1` | look ahead: the next piece shown at the left, and hidden again |
| `0` | erase the help |
| Ctrl-Z, Ctrl-C | suspends, quits |

The title stays till a key; then the level, a key `0`-`9`. After a game: your name, for the table of the 20 best,
and "ONCE MORE? (Y/N)" - `Y` plays again. These two are typed into a line, echoed, Delete and Ctrl-U to correct it,
and ended with Return: RT-11 took them so (below). The arrows are this version's; the original took only the keys.

## Playing

A piece falls a row at a time in a glass ten cells wide and twenty deep; it lands when it cannot fall any more, and
a row filled across goes, the rows over it coming down. A piece costs a point for every row it falls by itself (the
last, the one it does not fall, too); a drop costs nothing; where it lands it brings 25 + 3 × the level. Looking
ahead costs 5 points a piece shown. The status at the top left shows the full lines, the level and the score - its
thousands as dollars, five a line. Past 5 full lines the next level, and so on: the level ends past 5 + 10 × it
lines, a bell, and the pieces fall faster; `4` goes to the next level at once. The glass full - the end.

## How close to the original

The rules, the screen and its order are the original's: what tet85.sh sends to the terminal is what the original
sent its VT52, byte for byte (`tools/compare.py`), on scripted games and on games played by a player that watches
the original's memory, through hundreds of lines and up to level 9. The time too: the original has no clock. At the
start it counts how many times a loop of its own runs while the terminal line sends a character, and then waits a
piece's fall by that: when the line has sent the last change of the screen, 275 - 30 × the level character-times
more. A row of the fall is also 60 characters of the screen (the piece erased and drawn again: 30 each), so at 4800
baud a row takes 0.70 s at level 0 and 0.135 s at level 9; at 9600 baud the game is twice as fast, as the original
was on a faster line. With `-o` tet85.sh sends the screen at the line's pace and holds the game up as RT-11's
64-character output ring did; the title's letters change at its pace too (760 characters a letter: 1.6 s).

Some of the original's ways, kept:

- **The random numbers**: seed × 13077 + 6925, 15 bits; the seed is the number of looks at the keyboard while the
  level is asked (in the original about 4400 a second; tet85.sh counts the time).
- **The keyboard is RT-11's.** The game reads it in RT-11's special mode, a key at a time, unechoed; the keys typed
  wait in RT-11's ring and are taken one a look, two looks a row of the fall. The runtime's reads of the name and the
  answer turn the special mode off, and nothing turns it on before the next game's level is asked - so that level
  goes into a line, echoed, and needs Return; then the rest of that line is read away. Small letters come as capitals
  (RT-11 gives a program capitals unless it asks for small letters; this one does not). Keys typed on the title
  while the frame is being sent are read away with the one that starts the game, so a level typed then is lost.
- **The title's letters** run A, B, ... Y, then `@` (the program counts them modulo 26 from `@`), then A again.
- **The score is a word without a sign**: looking ahead too often at the start takes it below 0, and the status
  shows 65 thousands (65 dollars) and the rest; the table shows it with its sign, -89, but puts it above every
  other (it compares without the sign).
- **A key after a drop** in the same row of the fall still moves the piece: the program erases its old place again
  and draws it at the new one, and the dropped image stays on the screen - and the piece, no longer landed, can
  slide along the bottom.
- **`4`** shows the new level only when the status is written again, as the piece lands.
- **The table of the 20 best** (`TET.DAT`, here `~/.tet85`, the same 400 bytes as numbers): a new name goes in
  below every higher score and above an equal one; a name that starts with a space is not put in; the name is cut at
  16 characters.

All that is the game with `-o`, and its look too: at 4800 baud the screen is drawn as the line sent it, a few
characters at a time - a piece's move is its old place erased and the new one drawn, 30 characters each, so for a
moment it is half there - and the cursor, which the VT52 could not hide, goes from one thing to the next. The keys
wait for the program's two looks a row: at level 0, 0.7 s.

By default the same game is smoothed. What the program writes goes to a copy of the VT52's screen and is drawn at
once where the copy differs from today's terminal - a move, the old place and the new, in one piece. The cursor is
hidden, and seen only where you type: the level, the name, the question. A key is taken as it is typed, a look of its
own between the program's two (a drop ends the wait for the fall at once), and its move is drawn at once. In a game
only the fall's own time on the line is waited for, so the rows go at the original's pace, evenly: neither the keys'
moves nor a new piece, the status or the rows coming down after a full line hold the fall up, as the line did. The
title's letters change all at once, at the line's pace, and a key ends the title at once. `-b` sets the pace as with
`-o`.

Not as the original (with `-o` too): the arrows; the table's file; its Russian line (KOI-7 after SO) shown in UTF-8.

## How it was checked

See [tools/README.md](tools/README.md).
