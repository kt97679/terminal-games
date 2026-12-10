# Tools of Lander

They check the rules of `lander.sh` scene by scene, play it in a pseudo-terminal, and let a simulated pilot fly it.
They need python3; `playtest.py` and `bot.py` also need [pyte](https://github.com/selectel/pyte) (`pip install
pyte`) and the terminal driver of STALK's tools, [`../../stalk/tools/human.py`](../../stalk/tools/human.py). There
is no original to compare with: Lander is not a port.

| File | |
|---|---|
| `logic.py` | each rule of the README in a scene of its own, played with `LANDER_TEST=1` (see the comment above `test_state` in `lander.sh`: the ground made flat with a pad, the lander placed, keys frame by frame, the state printed after each frame): the ranges (the ground everywhere, no cliffs, joined round the world, six seeds); gravity at each level; a notch of throttle and its fuel, full throttle upright and turned, the engine off, no fuel no thrust; turning, a step every other frame, both ways; the world wrapping round; the ceiling; a fine landing (the points, the fuel back, at rest on the pad), a hard one, five kinds of crash (too fast down, tilted, too fast across, off the pad, a foot over its edge: the fuel lost, the sparks); the next range after 3.5 s; the game over; the zoom in and out |
| `playtest.py` | `lander.sh` as a player meets it: `-h` and wrong options, no terminal, a terminal too small, the title over the mountains and the pads' figures, the best score from `~/.lander`, Space to play, the lander drifting and falling, the throttle up and down (the bar, the fuel going), Space shutting the engine, turning, `P` to pause and go on, a resize, Esc; Ctrl-Z and `fg` in a shell; a game at full throttle until the fuel is gone, the crash, the game over, Space - again; Ctrl-C; the terminal left as it was, no shell errors |
| `bot.py` | a simulated pilot: plays `lander.sh` in a pseudo-terminal through its keys, reading the top line (with `LANDER_STATS=1` it has the lander's place, speed, heading and throttle, and the pads). It picks the pad most worth its distance, flies over at a speed it can brake from, comes down slower and slower, upright for the last 12 units, and lands; then the next range, until the fuel is gone. It checks the points and the fuel each landing gives, and that the lander rests on the pad. `--level N`, `--rough` (its timing off now and then), `--trace`, `--snap SECS...` (the screen at those times), `--show`, `--cast FILE` |

    python3 lander/tools/logic.py
    python3 lander/tools/playtest.py
    python3 lander/tools/bot.py [--secs N] [--seed N] [--level N] [--rough] [--show] [--cast FILE]

## What was checked

`logic.py`: its 38 checks. `playtest.py`: its 26 checks. `bot.py`: seed 3 at level 2 (two fine landings on x5
pads, then the fuel ran out), seed 5 at level 1 (fine landings on x5, x4, x3 pads), seed 6 at level 4 with
`--rough` (a fine landing on x4, then out of fuel): no problem found. A landing takes the bot 30 to 50 seconds and
300 to 700 units of fuel - more than a good pilot needs. bash takes 17 ms of a frame's 33 at 200×30, the size the
bot plays at.
