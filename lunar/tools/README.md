# Tools of LUNAR

They check `lunar.sh` against the original: LUNAR typed into FOCAL, 1969, running in an emulated PDP-8. They need
python3; `playtest.py` also needs [pyte](https://github.com/selectel/pyte) (`pip install pyte`) and the terminal
driver of STALK's tools, [`../../stalk/tools/human.py`](../../stalk/tools/human.py). The originals - FOCAL's paper
tape and the program as the 1969 listing has it - are not kept here: `sh lunar/tools/fetch.sh` fetches them.

| File | |
|---|---|
| `fetch.sh` | fetches `focal69.bin` (FOCAL, 1969's paper tape) and `lunar1969.fc` (the program as the 1969 listing has it: a transcription, put back as the listing is - its spaces measured on the scan, and checked against the printed games' columns), checked by their SHA-256 |
| `pdp8.py` | a PDP-8 (4K words, no EAE) with its teletype: the memory instructions, the operate groups, interrupts, the keyboard and the printer (a character every 100 instructions), typed text fed in at a teletype's pace; enough to load FOCAL's BIN tape and run it |
| `lunarorig.py` | the original: FOCAL started from its tape, its `=` before numbers patched out (as for the printouts of 1969) and its extended functions dropped (as its start-up dialogue does - without the room they take FOCAL cannot hold the program), the program typed in, G, and each answer typed when it asks; `--check` plays the two games of the 1969 printouts and finds the lines printed then in what it types |
| `focalfp.py` | FOCAL's floating point in Python, routine by routine (FLOAT.ZZM: add and subtract, multiply, divide, powers, FITR, FSQT, the input and the output conversion); `lunar.sh` does the same in bash |
| `fptest.py` | `focalfp.py` against FOCAL's own routines, called in the emulated PDP-8 (a few pseudo-instructions put in memory, the function entries, FLOUTP for output in a set of formats, `S X=` and `A X` for input), numbers of every kind, normalized and not; `--bash lunar.sh` the same cases through `lunar.sh -T fp` against `focalfp.py` |
| `compare.py` | whole games: each played in the original by a pilot (a careful one reckoning the burn the height and speed call for, rough ones, random ones, and now and then an answer FOCAL must refuse - 1 to 7, over 200, below 0, letters, nothing), then by `lunar.sh -T game` with the same answers; the two printouts must be the same to the character; YES now and then for a second game |
| `playtest.py` | `lunar.sh` as a player meets it, in a pseudo-terminal: `-h`, a wrong option, no terminal; the two games of the 1969 printouts at the keyboard (the lines below the picture as `-T game` types them), the picture (its axes, the trail, the capsule, a crater, a landing), YES in small letters, N0 asked again, NO, `*` and the end; an answer FOCAL refuses (the error on the typed line, `*`, G again); NOT POSSIBLE; resizing (wider; too small - the teletype alone; back), Ctrl-Z and `fg`, Ctrl-C, the printout left on the screen, the terminal as it was; `-t`, a small terminal, `-s` (ten characters a second) |

    sh lunar/tools/fetch.sh
    python3 lunar/tools/lunarorig.py --check
    python3 lunar/tools/fptest.py [--n 3000] [--seed 1]
    python3 lunar/tools/fptest.py --bash lunar/lunar.sh [--n 3000]
    python3 lunar/tools/compare.py [--games 20] [--seed 1] [--answers '0 0 170 ...'] [--fixed]
    python3 lunar/tools/playtest.py

`lunar.sh -T fp` reads operations from stdin, one a line, and prints each result (`+ - * / ^` and two packed
numbers, `i` FITR, `q` FSQT, `o` a number and a format, `n` text to read as a number); `lunar.sh -T game` plays a
game with the answers from stdin, no terminal, and prints what the teletype would.

## What was learnt on the way

- FOCAL's priorities are not algebra's: `^ * / - +`, each a level of its own, the equal ones from the left. So
  `A-B+C` is (A−B)+C but `A+B-C` is A+(B−C), `A*B/C` is (A·B)/C but `A/B*C` is A/(B·C). For LUNAR it matters in
  03.40, `N+S*K-M`, whose rounding differs from (N+S·K)−M's - one of the places the transcription has wrong.
- FOCAL, 1969 types `=` before every number; the 1969 printouts have none, as its source allows ("(CLA)- TO SUPPRESS
  "=""). With its extended functions kept (FOCAL's start-up asks), there is no room for LUNAR's text: FOCAL stops
  at line 05.90 with `?10.:5`; the school's must have been without them.
- MULDIV's "ISZ OVER2 /ROUNDUP LAST BIT" skips the return when the guard word was 7777, running on into the divide
  - but a product of two normalized magnitudes is always shifted left after it, so that word is even, and it never
  happens.
- FITR rounds a fraction up when its first 12 bits are all ones; output rounds up when the next digit is 4 or
  more; DNORM turns a mantissa of exactly 4000 0000 into +0.5 at the next exponent (the sign lost); IF looks at
  the high word only. FSQT of a number not normalized can go round for ever.
- FOCAL types a RUBOUT before an error message (and NULs at its start); the teletype prints nothing for them, and
  `lunarorig.py` leaves them out of the printout.

## What was checked

`lunarorig.py --check`: the 17 lines of the two 1969 games looked for, all found as printed. `fptest.py --n 3000
--seed 2`: 24365 cases, no difference. `fptest.py --bash`: 2586 cases (seed 1) and 4986 (seed 7), no difference.
`compare.py`: 40 games (seed 3), then 60 (seed 11) - every ending but PERFECT among them, NOT POSSIBLE in half, the
velocity turning upwards in many - and `--fixed` (a PERFECT LANDING, a GOOD LANDING found with a float model of the
program, and the 1969 games): the same printouts, every one. `playtest.py`: its 30 checks.
