# Tools of Tilt

They check the table of `tilt.sh` scene by scene and play it in a pseudo-terminal. They need python3; `playtest.py`
also needs [pyte](https://github.com/selectel/pyte) (`pip install pyte`) and the terminal driver of STALK's tools,
[`../../stalk/tools/human.py`](../../stalk/tools/human.py). There is no original to compare with: Tilt is not a
port.

| File | |
|---|---|
| `logic.py` | each rule of the README in a scene of its own, played with `TILT_TEST=1` (see the comment above `test_state` in `tilt.sh`: the ball placed with a speed, frames played with the flippers' and the plunger's keys held, the state printed after each): the mask (a wall's band and its way out); gravity; a bounce; 120 random balls of random speeds with the flippers at random, 200 frames each - none into a wall (its centre never within a dot of a wall's line) or off the table; a pop bumper, a slingshot; the left flipper's shot; a ball cradled on a raised flipper; the drain and the bonus counted in times the multiplier; the plunger's full pull and a weak one; the one-way gate; the top lanes, all three, the lights moved round; the drop targets, all three; the kickout hole, the extra ball; a tilt and no tilt; three balls and the game over; two players' turns; the demo for 20000 frames |
| `playtest.py` | `tilt.sh` as players meet it: `-h` and wrong options, no terminal, a terminal too small; the title over the demo, the best from `~/.tilt`; Space: a game, the ball on the plunger; the demo's hits lighting the table and filling the ticker; `-g`: the plunger pulled while Space could be held, Z, the arrows, the up arrow both, N shaking the table, N twice (DANGER), `P`; a resize to 160×48; the kitty keyboard protocol: the plunger and a flipper held and let go; `-2`; the last ball drained (the game over, the best kept); Ctrl-Z and `fg` in a shell; Esc, Ctrl-C; the terminal left as it was, no shell errors |

    python3 tilt/tools/logic.py
    python3 tilt/tools/playtest.py

## What was checked

`logic.py`: its 24 checks; in 120 random balls' 24000 frames, 157 bumper and 67 slingshot hits, 47 drains, no ball
into a wall; the demo (seed 3, 20000 frames, 6.7 minutes): 22 balls, 19 s a ball, 175 bumper hits, 18 lanes, 37
targets, 36 times in the kickout hole, 4 extra balls. `playtest.py`: its 31 checks. bash takes about 7 ms of a
frame's 20 at 80×24, 11 ms at 120×48 (the dots doubled).
