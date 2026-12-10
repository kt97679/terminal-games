# Tools of Salvo

They check the rules of `salvo.sh` scene by scene and play it in a pseudo-terminal. They need python3;
`playtest.py` also needs [pyte](https://github.com/selectel/pyte) (`pip install pyte`) and the terminal driver of
STALK's tools, [`../../stalk/tools/human.py`](../../stalk/tools/human.py). There is no original to compare with:
Salvo is not a port.

| File | |
|---|---|
| `logic.py` | each rule of the README in a scene of its own, played with `SALVO_TEST=1` (see the comment above `test_state` in `salvo.sh`: the ground made flat, the guns placed, the wind and the aim set, shots simulated, frames played, the state printed after each): the hills and the guns' flat stretches (four seeds); farther with more charge, the same both ways (within a unit), 45 degrees the farthest, the wind carrying the shell, off the side and the turn passing; the crater's profile; the wind changing a turn; a hit, a burst within the blast, one outside it, a shot at its own feet; forty shots and a stalemate; the computer against itself to a match won, each new round begun by its last loser; the computer's shots to a hit at each level |
| `playtest.py` | `salvo.sh` as players meet it: `-h` and wrong options, no terminal, a terminal too small, the title over the hills, Space to play, the barrel and the charge on their keys (PgUp and PgDn too), the turn lit, the shot flying, the computer's turn and its aiming step by step, `P`, a resize, Esc; two players (`-2`): the right-hand gun's keys on its turn, its arrows the other way round; `-0` to a round won; Ctrl-Z and `fg` in a shell; Ctrl-C; the terminal left as it was, no shell errors |

    python3 salvo/tools/logic.py
    python3 salvo/tools/playtest.py

## What was checked

`logic.py`: its 25 checks; the computer against itself over twelve seeds needed on average 4.2 shots (both guns
together) to the first hit at level 1, 3.1 at level 2, 1.6 at level 3. `playtest.py`: its 28 checks. bash takes
13 to 17 ms of a frame's 33 at 80×24.
