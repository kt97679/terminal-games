# Tools of Spacewar!

They run the original paper tape in an emulated PDP-1 beside `spacewar.sh` and compare them, fit the frame's time,
and play `spacewar.sh` in a pseudo-terminal. They need python3; `timing.py` numpy; `playtest.py`
[pyte](https://github.com/selectel/pyte) (`pip install pyte`) and STALK's [`human.py`](../../stalk/tools/) (the
pseudo-terminal).

| File | |
|---|---|
| `fetch.sh` | downloads `spacewar3.1_24-sep-62.bin`, Steve Russell's tape of Spacewar! 3.1 (bitsavers.org; from the mirror of [spacewar1962/spacewar](https://github.com/spacewar1962/spacewar), at the commit these tools were checked with), checked by its SHA-256; it is not kept in the repository |
| `pdp1.py` | a PDP-1 as MIT had it (no hardware multiply/divide: `mus` and `dis` are the step instructions), enough for the tape: 18-bit ones' complement, the instructions as open-simh's `pdp1_cpu.c` does them, read-in mode and `rpb` (the tape loads itself through its own loader), the Type 30 (`dpy`; its completion pulse 50 us after the point, `ioh` waiting for it), the control boxes (`iot 11`), sense switches, test word; time in 5-us memory cycles. `--dis`: the loaded core as a listing, with the 3.1 listing's names |
| `mkstars.py` | the star catalog for `spacewar.sh` (core 06077-07750) from the tape; `--check` compares it with the script's |
| `compare.py` | the same script to the tape and to `spacewar.sh` (`SPACEWAR_TEST=1`, see the top of `spacewar.sh`): sense switches, test word, the control boxes' word for so many frames, continue after a halt. Compared frame by frame: every point put on the display (its place, intensity and order) and the core the game keeps - the object table, all 43 variables, the random number, the Planetarium's counters, window and four list pointers. `--seed N`: two made-up pilots holding buttons for a while (turns, thrust, fire, now and then hyperspace); `--switches`, `--testword`; `--script FILE`; `--time`: also the frame times, `spacewar.sh`'s reckoning against the tape's cycles; `--needle L`, `--wedge L`: `spacewar.sh`'s computer pilot flies that ship, and the tape is given its buttons as it pressed them, frame by frame (a continue at each halt) |
| `pilots.py` | the computer pilot's levels against each other: `spacewar.sh`'s test mode (`SPACEWAR_TEST=3`, no display) flies both ships, the score shown after each game; each pairing both ways round, in parallel; won, lost, both survived, none. `--set FTOL:3=120`: a level's setting changed (the test script's `v` line), to try it |
| `timing.py` | fits the frame's time on the PDP-1 to the work done in it, as `spacewar.sh` counts it (17500 frames of seven runs); prints the numbers the script holds, `--check` checks them |
| `playtest.py` | `spacewar.sh` as players meet it: `-h`, wrong options, a small terminal, the scope and the console at 80x24 (the ships where the tape starts them, the sun), the pace, the keys as a terminal sends them (held 0.15 s; capitals; hyperspace and the Needle gone; the arrows, also as SS3, Space, the down arrow; a turn key letting go of the other way's, so that quick turns are not hyperspace), the switches by 1-6, P (stopped, nothing moves; on), Esc; the kitty keyboard protocol (asked, set, keys held through their repeats until released, two at once, a turn letting go of the other, an arrow and Space let go one by one, given back at the end); 160x50 (the console at the right), 100x40 (a line under the scope); Ctrl-C; Ctrl-Z and `fg` from a shell; `-n 3` (the console says so, the computer presses the Needle's buttons, the arrows fly the Wedge), `-w 2` (the arrows fly the Needle), `-n 1 -w 5`; `-c`: the score at a game's end, halted, Space; the terminal as it was after each (`SPACEWAR_STATS=1` shows the control word on the console for it). Without a terminal's timing: 300 frames drawn at 80x24 and 160x50, the screen (pyte's, fed what the script wrote) holding just the dots the frames drew, every tenth frame; an explosion at the star with its sparks kept near it |

    sh spacewar/tools/fetch.sh
    python3 spacewar/tools/compare.py --seed 1 --frames 2000 --time
    python3 spacewar/tools/compare.py --seed 2 --frames 2000 --switches 25 --testword 340
    python3 spacewar/tools/mkstars.py --check
    python3 spacewar/tools/timing.py --check
    python3 spacewar/tools/compare.py --seed 3 --frames 2000 --needle 5 --wedge 2
    python3 spacewar/tools/pilots.py --games 5 --pairs 2:1,3:2,4:3,5:4
    python3 spacewar/tools/playtest.py

## What was checked

All the same, point for point and word for word, frame by frame:

| Run | Frames | Points | Went through |
|---|---|---|---|
| `--seed 101 --frames 4000` | 4000 | 676187 | 303 frames with explosions, 172 in hyperspace, 320 breaking out, 6 new games |
| `--seed 102 --switches 1` | 3000 | 558212 | angular momentum; 242, 192, 359, 2 |
| `--seed 103 --switches 25` | 3000 | 568723 | a light star that kills; 261, 160, 273, 3 |
| `--seed 104 --switches 346` | 3000 | 454586 | no stars, no star; 232, 130, 194, 2 |
| `--seed 105 --switches 6` | 3000 | 478628 | 242, 224, 448, 2 |
| `--seed 106 --testword 340` | 2953 | 588629 | a match of 3 with the score after each game: 2 halts |
| `--seed 107 --testword 140 --switches 5` | 2172 | 364534 | a match of 1 game, a killing star: 4 halts |

The frame times of the same runs: the tape's 41-54 ms on the average (21 to 89), `spacewar.sh`'s reckoning off by
0.18-0.30 ms on the average, 2.1 at most, the totals within 0.2%.

With the computer pilot flying (its buttons given to the tape), all the same too:

| Run | Frames | Points | |
|---|---|---|---|
| `--seed 61 --needle 5 --wedge 3` | 1500 | 285799 | 71 frames with explosions, 2 new games |
| `--seed 62 --needle 4 --wedge 2 --switches 1` | 2500 | 494519 | angular momentum |
| `--seed 63 --needle 1 --wedge 5 --switches 25` | 2500 | 480096 | a light star that kills |
| `--seed 64 --wedge 3 --testword 40` | 1634 | 311737 | against the made-up pilot; a halt |
| `--seed 71 --needle 5 --wedge 2 --time` | 2500 | 476599 | hyperspace; the frame times within 0.2 ms |
| `--seed 72 --needle 3 --switches 15 --testword 40` | 1569 | 287111 | 3 halts |

`playtest.py`: all its 64 checks. At 80x24, 160x50 and 240x70 bash takes 13-15 ms of a frame's 45; with the computer
pilot about 20.

`pilots.py --games 5` (ten games a pairing): 2 beat 1 8:2, 3 beat 1 7:2, 3 beat 2 6:0, 4 beat 3 8:2, 5 beat 4 8:1,
5 beat 1 10:0 (the rest, both ships destroyed). The levels came out in order only after three fixes it found: the
pilot's noise had made it fire less often rather than miss (it fired only when its error happened to be small) - now
it fires when it believes it is on target; a pilot that looked every frame flipped between mending its orbit and
aiming, and did neither - once mending, it now goes on until the orbit is half as wide again; and a longer range and
a bolder orbit, given to the lower levels, made them stronger than the higher - those are the same from level 2 up.

## What was found

- The tape is not the listing everywhere: its last block ends at 07744, so the star catalog it loads lacks 6 Pisc and
  2 Ceti and has 91 Aqar at another height (652375, not 622377); the four words to 07750 stay as core was (zero, as
  emulators have it: two stars where the sky's x is 0, on the centre line). `spacewar.sh` has the tape's catalog.
- The square root (`sqt`) is not the root above 040000 (its `sal` drops a bit), and inputs up to about 077000 come
  from ships near the corners; `spacewar.sh` runs its 18 passes as written. The divide (`idv`) takes the low bit of
  the dividend from whatever was in IO; that too is kept. The multiply is exact, so it is one bash expression.
- Sense switch 3 does nothing in 3.1: the old control word it tests is never stored (Landsteiner noted it).
- Found in play (the owner): an explosion at the star threw sparks into the scope's four corners - the magnifying
  multiplied its far sparks too, and they wrapped round (now only 20 points about the centre are magnified); and a
  ship jumped to hyperspace in mid-flight - a quick left then right counted as both turn buttons, the keys each held
  0.15 s or overlapping as the hand moved (now a turn key lets go of the other; Q, U and the down arrow jump). The
  screen itself was checked against the frames' dots then, and holds them exactly.
- Found by the first comparisons: an array assigned `MTB[0]=SS1` held the text "SS1" (the tables are now integer
  arrays); the outline compiler named its functions after a table word (a `shift` too early); and in play
  `local -i x=AC>>8` - bash took `>>8` for a redirection, plotting every point at its 18-bit value and writing a file
  named `8`.
