# Tools of Swarm

They check the rules of `swarm.sh` scene by scene, play it with a simulated player and play it in a
pseudo-terminal. They need python3; `playtest.py` also needs [pyte](https://github.com/selectel/pyte)
(`pip install pyte`) and the terminal driver of STALK's tools, [`../../stalk/tools/human.py`](../../stalk/tools/human.py).
There is no original to compare with: Swarm is not a port.

| File | |
|---|---|
| `logic.py` | each rule of the README in a scene of its own, played with `SWARM_TEST=1` (see the comment above `test_state` in `swarm.sh`: the swarm held still, aliens placed, dives started, ships placed, frames played with keys, the state printed after each): the swarm's rows and sway; the ship's speed and edges; the shot's speed, one in the air; the points in formation and diving, a commander after its two guards; the loop out to either side; a diver's shots at each level, aimed; off the bottom and back into its place; a ship lost to a shot and to a diver, the next one 75 frames later; the extra ship; the game over; the next wave; no more divers at once than the level allows, from the ends of the rows; two players, one of them out; the simulated player at each level |
| `bot.py` | a simulated player, through `SWARM_TEST=1` on a pipe: away from a shot or a diver coming down on it, else under the alien it can reach first, firing when under it; it prints the waves it cleared, its score and the frames it lasted (`--level`, `--seed`, `--games`, `--frames`, `--players 2`, `--trace`) |
| `playtest.py` | `swarm.sh` as players meet it: `-h` and wrong options, no terminal, a terminal too small, the title over the swarm, the best score from `~/.swarm`, Space to play, the wave's number; `-g`: a press sets the ship gliding, the other way turns it, down stops it; Space firing, `P`, a resize to 160×48; the kitty keyboard protocol asked and given back, a key held moving the ship and let go stopping it; two players at 120×30 (thin lines either side of the field), each on their keys; the last ship lost: the game over, the best score kept, Space again; Ctrl-Z and `fg` in a shell; Esc, Ctrl-C; the terminal left as it was, no shell errors |

    python3 swarm/tools/logic.py
    python3 swarm/tools/bot.py --level 2 --games 3
    python3 swarm/tools/playtest.py

## What was checked

`logic.py`: its 24 checks; the simulated player, 2500 frames from two seeds at each level, shot down 5 waves in
all at level 1, 3 at level 2, none at level 3. `playtest.py`: its 31 checks. bash takes about 7.5 ms of a frame's
33 at 80×24, one player or two, and 12 ms at 160×48.
