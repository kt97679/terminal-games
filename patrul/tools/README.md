# Tools of the Patrol port

These play the original KOSMOS in an emulator and `patrul.sh` side by side, and compare them. They need python3 with
[pyte](https://github.com/selectel/pyte) (`pip install pyte`), and the PDP-11 emulator of STALK's tools,
[`../../stalk/tools/rt11play.py`](../../stalk/tools/rt11play.py). The original program is not kept here:

    sh patrul/tools/fetch.sh

downloads the soviet-tetris disks, takes `PATRUL.SAV` out of `games.dsk` and makes `KOSMOS.SAV` of it with
`kosmos.patch` (the texts and the password where they differ), each checked by its SHA-256.

| File | |
|---|---|
| `kosorig.py` | runs `KOSMOS.SAV` in rt11play's PDP-11 with the SJ monitor's keyboard call (it never waits) and a script of keys, and records the screen at every loop of polling - every batch of the main wait (its entry at 2040) and every poll of the phasers (30406) - at every key waited for, and at the end |
| `compare.py` | plays the same script on `kosorig.py` and on `patrul.sh -o` (with `PATRUL_TEST=1`, see the top of `patrul.sh`) and compares every screen; `--random N` makes N random scripts of `--frames` loops: a class and a seed, and keys of every kind at random moments - the drives, phasers with shots, torpedoes and their courses, the shield, repairs, docking, the map, the death ray with right and wrong passwords |
| `playtest.py` | `patrul.sh` in a pseudo-terminal as a player meets it: `-h`, a small terminal, the title and the class, the time going by itself, Latin and Cyrillic keys, an arrow key, Ctrl-Z and `fg`, Ctrl-C, the terminal left as it was |
| `kosmos.patch` | what makes KOSMOS.SAV of PATRUL.SAV |

    python3 patrul/tools/compare.py --seed 100 --klass 1 --frames 300 --keys '3:Z,4:esc-C,5:\r,10:F,20:1'
    python3 patrul/tools/compare.py --random 30 --frames 1500
    python3 patrul/tools/playtest.py

## The time of a poll

The program measures time by polling the keyboard 2048 times. How long a poll took is RT-11's: the SJ monitor of
RT-11 V5.3 (`RT11SJ.SYS` on `rl0.dsk` of the soviet-tetris disks; its resident part begins at block 33) was loaded into
the emulator, its EMT entry (offset 1514) set as the trap's vector, and a `.TTYIN` with no key run through it: 111
instructions, with a nested EMT 360 that sets the carry. `rt11play.py` counts them for every empty poll under `--sj`,
and `patrul.sh` takes a batch as 2048 × (111 + 3) instructions at a DVK's 500000 a second.
