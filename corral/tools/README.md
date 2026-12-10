# Tools of Corral

They check the rules of `corral.sh` scene by scene, and play it in a pseudo-terminal. They need python3;
`playtest.py` also needs [pyte](https://github.com/selectel/pyte) (`pip install pyte`) and the terminal driver of
STALK's tools, [`../../stalk/tools/human.py`](../../stalk/tools/human.py). There is no original to compare with:
Corral is not a port.

| File | |
|---|---|
| `logic.py` | each rule of the README in a scene of its own, played with `CORRAL_TEST=1` (see the comment above `test_state` in `corral.sh`: the marker, tangles and sparks placed, keys held frame by frame, the state printed after each frame, rows of the field and counts of its dots on asking): the field at the start; the marker along the edges, not off them without a draw key, round corners; lines fast and slow, the draw key let go, a line not touching itself; claims - the side without the tangle, the points fast and slow, a slow line finished fast, edges no longer edges; the fuse lit, burning, waiting while the marker moves, reaching it; the line drawn into the tangle and the tangle moving into the line; sparks coming, keeping to the edges both ways, reaching the marker, passing where a line left the edge, gone with their edges and coming again, one more every 600 frames up to six; 75% and the bonus over it, the next level, two tangles parted, the last life; the tangle keeping to the open field and its length |
| `playtest.py` | `corral.sh` as a player meets it: `-h` and wrong options, a terminal too small, the field before a game with the title and the keys over it, the best score read from `~/.corral` (and one with no number in it), the tangle moving, the pace, the field in the middle of a wider terminal, Space to begin, the keys as a terminal sends them (a press moving the marker 4 frames, the arrows both ways, no leaving the edge without a draw key, a line readied, drawn on by itself, turned, claiming a corner in blue; the slow line readied) and by the kitty keyboard protocol (held from press to release, repeats, the protocol set and given back, a fast claim in blue and a slow one in red, worth twice as much), P to stop and go on, the end of a game (the score, `~/.corral` written, Space again), a resize to 160×50 (each dot as four) and back, Esc, Ctrl-C, Ctrl-Z and `fg` in a shell, the terminal left as it was, no shell errors; and, driving the game's own functions without a terminal, the screen as pyte has it against the frames' cells - character, colour and background - every tenth frame of 300, at 80×24 and 160×50, the field's rim all there |

    python3 corral/tools/logic.py
    python3 corral/tools/playtest.py

`playtest.py` runs the game with `CORRAL_STATS=1`, which puts on the top line the frame, the direction and draw key
the frame took, the line's length, the fuse and the marker's place; at the end the game prints how much of a frame
bash itself took.

## What was checked

`logic.py`: its 33 checks. `playtest.py`: its 54 checks, three runs in a row.

The time bash takes for a frame (of the 33 ms there are): about 2 ms at 80×24 and 3 to 5 ms at 160×50 on the first
level; 7 to 10 ms on the sixth (two tangles, moving twice a frame). The frame of a claim of half the field takes
about 40 ms at 80×24 and 90 ms at 160×50, where four times as many cells are drawn again.
