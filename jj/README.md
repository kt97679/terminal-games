# Jumping Jack

JUMPING JACK for the terminal, in bash. The original is `JJ.SAV` on the disk image `rk6.dsk`
([kotofay337/pdp11games](https://github.com/kotofay337/pdp11games)): "HELPFOOL ASSISTANT (nry) invites you to JUMPING
JACK for PDP-11 computers" - a Jumping Jack (after Imagine Software's ZX Spectrum game of 1983) written in DECUS C for
RT-11 and a VT52, on the Soviet PDP-11 clones. Its source is lost; this version was rebuilt from the machine code,
function by function, and checked against the original run in an emulator, byte for byte.

```
======================================================================
                                                                           Q
                                                                          /#\
                                                                          j i
======================================================================
                                                                           Q
                                                                          /#\
                                                                          j i
==========================================   =========================
     o-                                                                    Q
   >()                                                                    /#\
    ii                                                                    j i
======================================================================
                                                                           Q
                                                                          /#\
                                                                          j i
======================================================================



=================================================   ==================
                                    O-                                       35
                                   /#\
                                   j i
```

## Running

    bash jj/jj.sh

It needs bash 5 or newer (for its clock) and a terminal of at least 80×24.

| Option | |
|---|---|
| `-b baud` | the terminal line's speed: 4800 (the default, as the DVK's 15IE-00-013 had it), 9600, ...; 0 - no limit |
| `-h` | the options and the keys |

## Keys

| Key | |
|---|---|
| `7`, ← | Jack walks left |
| `8`, ↓ | Jack stops |
| `9`, → | Jack walks right |
| any other key, ↑ | Jack jumps |
| Ctrl-Z, Ctrl-C | suspends, quits |

After a game: your name, if it gets into the hall of fame, then "Yet another try ?" - `N` quits, any other key plays
again. The arrows are this version's; the original took only the keys.

## Playing

Jack stands at the bottom under six floors (lines of `=`); gaps (`=   =`) run along the floors, each a floor lower
when it comes back round. Jump when a gap is over Jack and he goes up through it, 5 points times the level; jump
under the floor and he bumps his head and is stunned for a while. A gap that comes under him drops him a floor, and
the hazards on the floors - birds `>()` and tanks `###>` - stun him when they run into him. On the bottom
floor a bump or a fall costs one of five lives (the spare ones stand at the right). Up through the top floor - the
next level: one more hazard, and every jump through a gap adds a gap. Walking off one side, Jack comes in on the
other.

## How close to the original

The rules, the screen and its order are the original's: what jj.sh sends to the terminal is what the original sent
its VT52, byte for byte (`tools/compare.py`), on scripted games and on games played by a player that watches the
original's memory, through seven levels. The time too: the original has no clock, it runs as fast as the processor
and the line let it, and the line is what decides - a frame of the game is one `.PRINT` of about 25 characters a
hazard or gap, at 4800 baud (a frame with two gaps, 48 characters: ten frames a second; at the tenth level, about
two). jj.sh sends the screen at the line's pace and holds the game up as RT-11's 64-character output ring did; the
processor's own time (about 600 instructions a hazard, at a DVK's 500000 a second) is added too.

Some of the original's ways, kept:

- **The random numbers.** The program calls DECUS C's `rand()` with no argument, and that `rand()` takes one - when
  it is not 0, it returns the remainder by it. So `rand()` divides by whatever the caller's stack slot holds. Run in
  the emulator, that is always 10356 (a return address left by the score's printing) when a gap or a hazard is made:
  so a new gap always moves left, and starts on the first or second floor, and of the program's ten kinds of hazards
  only the first four come up (two birds and two tanks; never its trains, cars and monsters). When a
  hazard or gap comes round, the slot mostly holds 1 (it waits 10 frames), or 10356 if the score was printed since
  (10 or 11). jj.sh does the same; on the DVK the clock's and the terminal's interrupts wrote into the stack too, so
  there it may have come out otherwise now and then. The seed is the number of looks at the keyboard before the first
  key, as in the original (about a thousand a second).
- **The hall of fame** (`jjack.dat`, here `~/.jjack`, the same 484 bytes as numbers): a new name goes in only above a
  lower score, so a game of 0 points gets in only past a negative one; and the program cuts the name at the place
  given by the last character typed (Return gives a line feed after it: 10 letters), or past the name, into the table,
  when 16 are typed. The level shown is the level reached minus one, from the count of levels.
- **Bumping the head on the bottom floor** costs a life, as does falling to it.
- After "Yet another try ?" Return plays again (the program reads a byte it never set).

Not as the original: the arrows; the original crashed without `jjack.dat` (it cleared 440 bytes at an address it had
not set - in the emulator, at 0: the vectors), jj.sh starts an empty table; its small letters are shown as small
letters (on a DVK in its Russian set they came out Cyrillic until the program sent SI, at the hall of fame).

## How it was checked

See [tools/README.md](tools/README.md).
