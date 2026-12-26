# Tools of Vault

They check the rules of `vault.sh` scene by scene, send a simulated player through whole vaults and play the game in a
pseudo-terminal. They need python3; `playtest.py` also needs [pyte](https://github.com/selectel/pyte)
(`pip install pyte`) and the terminal driver of STALK's tools, [`../../stalk/tools/human.py`](../../stalk/tools/human.py).
There is no original to compare with: Vault is not a port.

| File | |
|---|---|
| `logic.py` | each rule of the README in a scene of its own, played with `VAULT_TEST=1` (its commands are in `vault.sh` above `test_state`): the run, the jump, walls, ladders, gaps, blocks, shelves, both kinds of spikes, ducking, the weapons and the bow, each keeper's ways, the things, the key and the gate, lives; the same seed giving the same game; every pose of every figure drawn, at both sizes; the corners of every screen; 200 random vaults looked over - all rooms joined, one key, nothing in a wall or on a ladder, no gap over another (`-v`: what each scene measured; a word: only the scenes with it in their name) |
| `bot.py` | a simulated player, frame by frame through `VAULT_TEST=1`: by the shortest way to the weapon, the key and the gate (`--all`: to every treasure first), jumping over what is in the way, striking at whoever stands before it, ducking under arrows. `--safe`: it cannot be hurt - is there a way through the vault at all? `--draw`: every frame drawn too. `--keys FILE`: its keys, for `VAULT_KEYS`. Also `--vault`, `--vaults`, `--level`, `--seed`, `--games`, `--trace` |
| `playtest.py` | `vault.sh` as players meet it: `-h` and wrong options, no terminal, a terminal too small; the title and its runner; `-g`: one press runs, jumps, climbs a whole ladder, stops; the kitty keyboard protocol: a key acts while it is held; the map, `P`, resizing to 160×48 and back, `-8`; the last life lost, the best score kept; the same keys on the screen and in the test mode ending in the same place; Ctrl-Z and `fg`; Esc, Ctrl-C; the terminal as it was |

    python3 vault/tools/logic.py
    python3 vault/tools/bot.py --safe --games 40
    python3 vault/tools/bot.py --level 3 --vaults 3 --games 10
    python3 vault/tools/playtest.py

`VAULT_KEYS=FILE bash vault/vault.sh -s SEED` plays the keys of a file, a line a frame (letters as in `keys_from`),
once a game is begun; `VAULT_STATS=1` adds the frame, your place and your pose to the top line and tells the time a
frame takes at the end.

## What was checked

`logic.py`: its 30 scenes. `bot.py --safe`: 203 vaults - 80 of the first size, 60 of the second, 38 of the third (3 of
them with every treasure taken), 25 of the largest - and it got through every one. Playing for real, ten games of up to
three vaults a level, it lost 4 lives at level 1, 11 at level 2 and 14 at level 3, where three games ended early.
`playtest.py`: its 35 checks. bash takes about 5 ms of a frame's 33 at 80×24 and 11 ms at 160×48; a new vault or
another screen takes some tens of milliseconds more, once.

Each kind of check was shown to fail: 22 faults put into copies of `vault.sh` one at a time - a lower jump, bones that
get up for ever, a room cut off, a coin on a ladder, a guard at the edge of a gap, a pose missing, no redraw after a
resize, the best score not kept, and others - were all caught.

## What was learnt on the way

- A test mode that does not draw does not see what drawing breaks: a pose numbered -3 stopped the game after a ladder,
  not the tests. Hence `--draw`.
- `bash game.sh &` starts with Ctrl-C ignored, and bash cannot trap what was ignored when it started: `playtest.py`
  sets it back before it starts the game.
- The flames and the glints take bash's `RANDOM`, not the game's own numbers: else what is drawn would change what
  happens, and the same keys would not play the same game.
