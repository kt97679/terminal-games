# Tools of Rocks

They check the rules of `rocks.sh` scene by scene, and play it in a pseudo-terminal. They need python3;
`playtest.py` also needs [pyte](https://github.com/selectel/pyte) (`pip install pyte`) and the terminal driver of
STALK's tools, [`../../stalk/tools/human.py`](../../stalk/tools/human.py). There is no original to compare with:
Rocks is not a port.

| File | |
|---|---|
| `logic.py` | each rule of the README in a scene of its own, played with `ROCKS_TEST=1` (see the top of `test_main` in `rocks.sh`: rocks, the ship and a saucer placed where wanted, keys given frame by frame, the state printed after each frame): a shot breaks a rock of each size, for its points; shots one every third frame at most, four in flight, 35 frames long, 11 units a frame from the nose; space wraps round; the ship's spin sped up and slowed by the turn keys, by as much each frame, and going on as it is when they are let go, the other key as long stopping it; with `-m` the turn only while a key is held; its thrust, top speed and slowing down; a rock hitting the ship; a ship more at 10000; a new ship 75 frames later, not spinning, and not while a rock is near the middle; the game's end, the best score; the waves, their sizes, at the edges away from the ship; hyperspace (the ship back at rest, not spinning); when saucers come and which, their points, leaving at the far edge, their shots at the ship and at rocks, a saucer and a rock, the ship and a saucer |
| `playtest.py` | `rocks.sh` as a player meets it: `-h` and wrong options, a terminal too small, the rocks drifting before a game with the title and the keys over them, the best score read from `~/.rocks` (and one with no number in it), the pace, Space to begin, the keys as a terminal sends them (letters, capitals, the arrows both ways, turns that let go of each other, the spin going on after a turn key is let go, a press each way stopping it, a kitty tap shorter than a frame still a frame's push, and with `-m` a press turning the ship 4 frames' worth) and by the kitty keyboard protocol (held from press to release, repeats, the protocol set and given back), fire and hyperspace, P to stop and go on, the end of a game (the score, `~/.rocks` written, Space again), a resize to 160×50 and back, Esc, Ctrl-C, Ctrl-Z and `fg` in a shell, the terminal left as it was, no shell errors; and, driving the game's own functions without a terminal, the screen as pyte has it against the dots of the frames, every tenth frame of 300, at 80×24 and 160×50 |

    python3 rocks/tools/logic.py
    python3 rocks/tools/playtest.py

`playtest.py` runs the game with `ROCKS_STATS=1`, which puts on the top line the frame, the turn and the thrust that
frame took (`L`, `R`, `T`), and the shots fired and the jumps made; at the end the game prints how much of a frame
bash itself took.

## What was checked

`logic.py`: its 35 checks. `playtest.py`: its 62 checks, three runs in a row.

The time bash takes for a frame (of the 33 ms there are): in a first wave about 4 ms at 80×24, 8 ms at 160×50 and
10 ms at 240×70; with 44 small rocks on the field, a saucer and four shots, about 7, 11 and 14 ms.
