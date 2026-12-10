# Tools of Trails

They check the rules of `trails.sh` scene by scene and play it in a pseudo-terminal. They need python3;
`playtest.py` also needs [pyte](https://github.com/selectel/pyte) (`pip install pyte`) and the terminal driver of
STALK's tools, [`../../stalk/tools/human.py`](../../stalk/tools/human.py). There is no original to compare with:
Trails is not a port.

| File | |
|---|---|
| `logic.py` | each rule of the README in a scene of its own, played with `TRAILS_TEST=1` (see the comment above `test_state` in `trails.sh`: cycles placed and headed, wall squares added, turns asked for as by keys, steps played, the state printed after each): the walls; the starting places of two, three and four cycles; the countdown; a square a step; a turn, a turn back refused, two turns in one step taken one after the other; crashes into the wall, its own trail, another's, two into one square, two head on; three cycles with one out, its trail gone a second later; rounds won, the next round, the match won; the computer's count of the room, the open way taken rather than a pocket of twelve squares (levels 2 and 3), level 1 turning at a wall; the levels against each other over six matches |
| `playtest.py` | `trails.sh` as players meet it: `-h` and wrong options, no terminal, a terminal too small, the title over the arena, the top line, Space to play, the countdown, the cycle riding, an arrow and a letter turning it, `P`, a crash into the wall and the round lost, the next round, a resize to 160×48, Esc; two players (`-2`): W A S D the cyan cycle, the arrows the amber one; `-0 -c 3` to a round won; Ctrl-Z and `fg` in a shell; Ctrl-C; the terminal left as it was, no shell errors |

    python3 trails/tools/logic.py
    python3 trails/tools/playtest.py

## What was checked

`logic.py`: its 26 checks; over six matches of three rounds, level 2 beat level 1 18 rounds to none and level 3
beat level 2 18 to 8. `playtest.py`: its 29 checks. bash takes about 2.5 ms of a frame's 33 with two of the
computer's riders at level 2, 5.5 ms with three at level 3, at 80×24 and at 160×48 alike.
