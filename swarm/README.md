# Swarm

A shooter in bash, drawn in braille dots. It is not a port: it is written from the rules of the arcade Galaxian
(Namco, 1979) and the games like it - a swarm hanging over the field in formation, its aliens peeling off one by
one to loop over and dive at your ship, firing as they come, a commander bringing its guards with it - and its
shapes, numbers and name are its own. One player, or two at one keyboard side by side.

```
 SCORE 180     SHIPS 3   WAVE 1   BEST 180
                                                      ⠈
                             ⢀ ⣤⡄⢀                ⢀ ⣤⡄⢀     ⢦⣠⣦⣠⠆  ⢀
                             ⠈⡽⠯⠿⡍                ⠈⡽⠯⠿⡍   ⠄ ⠔⠓⠗⠓⠄
                ⢀       ⢀      ⢀      ⢀      ⢀      ⢀
           ⠠          ⠸⢴⣻⣳⠼⠂ ⠸⢴⣻⣳⠼  ⠸⢴⣻⣳⠼  ⠸⢴⣻⣳⠼  ⠸⢴⣻⣳⠼
                       ⠁  ⠁   ⠁  ⠁   ⠁  ⠁⠠  ⠁  ⠁   ⠁  ⠁
               ⠰⣄⣧⣇⡴⠠ ⠰⣄⣧⣇⡴  ⠰⣄⣧⣇⡴  ⠰⣄⣧⣇⡴  ⠰⣄⣧⣇⡴  ⠰⣄⣧⣇⡴  ⠰⣄⣧⣇⡴  ⠰⣄⣧⣇⡴
 ⠠              ⠊⠈⠈⠂   ⠊⠈⠈⠂   ⠊⠈⠈⠂   ⠊⠈⠊⠂   ⠊⠈⠈⠂   ⠊⠈⠈⠂   ⠊⠈⠈⠂   ⠊⠈⠈⠂          ⠠
        ⢠⡀⣆⡆⣠  ⢠⡀⣆⡆⣠  ⢠⡀⣆⡆⣠  ⢠⡀⣆⡆⣠  ⢠⡀⣆⡆⣠  ⢠⡀⣆⡆⣠         ⢠⡀⣆⡆⣠  ⢠⡀⣆⡆⣠  ⢠⡀⣆⡆⣠
         ⠝⠙⠙⠅   ⠝⠙⠙⠅   ⠝⠙⠙⠅   ⠝⠙⠙⠅   ⠝⠙⠙⠅   ⠝⠙⠙⠅          ⠝⠙⠙⠅   ⠝⠙⠙⠅   ⠝⠙⠙⠅
⢀       ⢀ ⡄⡄⢀  ⢀ ⡄⡄⢀    ⠐           ⢀ ⡄⡄⢀                       ⢀ ⡄⡄⢀  ⢀ ⡄⡄⢀
        ⠈⡳⠻⠳⡋  ⠈⡳⠻⠳⡋    ⠠           ⠈⡳⠻⠳⡋                       ⠈⡳⠻⠳⡋  ⠈⡳⠻⠳⡋
                                                     ⢀



 ⡀
              ⠁                                  ⠁

                 ⢀                 ⠄

                           ⢀⣇            ⢀            ⠠
                          ⠾⠺⠻⠺⠆                                  ⠄
```

(Six seconds into a game at 80×24: a guard looping out of the formation at the top right, a few drones shot down,
the ship below, stars drifting through. On a terminal the commanders, the guards and the drones each have their
colour, as do the ships and the shots.)

## Running

    bash swarm/swarm.sh

It needs bash 5 or newer and a UTF-8 terminal of at least 80×24 whose font has the braille characters. The field
is drawn in the middle of the terminal under the top line, with thin lines either side where the terminal is wider;
from 160×47 on, each dot is drawn twice as large. Resizing the terminal redraws it. The best score is kept in
`~/.swarm`.

| Option | |
|---|---|
| `-2` | two players at this keyboard, side by side |
| `-l level` | the swarm: 1 (slow to dive, a shot a diver), 2 (the default), 3 (quick, three shots a diver) |
| `-g` | the keys as a terminal sends them: a press sets the ship gliding until another (see below) |
| `-s seed` | a number: the same swarm for the same keys at the same moments |
| `-h` | the options and the keys |

## Keys

A terminal sends a key when it is pressed and again as it repeats, but not when it is let go, and two players'
keys held at once do not both repeat. So where the terminal has the kitty keyboard protocol (kitty, WezTerm, foot,
Ghostty and others), Swarm asks for it and the ship moves while its key is held; elsewhere, or with `-g`, a press sets the ship gliding that way until the other way, the stop key or the
edge - one press is enough, nothing needs holding.

| Key | one player | two players: the first | the second |
|---|---|---|---|
| move left, right | ← → or `A` `D` | `A` `D` | ← → |
| fire | Space, ↑ or `W` | `W` or Space | ↑ or Enter |
| stop (gliding) | ↓ or `S` | `S` | ↓ |

| Key | |
|---|---|
| Space or Enter | before a game and after one, play |
| `P` | stop; `P` again goes on |
| Esc, Ctrl-C | the end |
| Ctrl-Z | suspend; `fg` brings the game back |

## The rules

The field is 160 dots wide and 92 high. 30 frames a second.

- The swarm: 36 aliens in five rows - 2 commanders, 6 guards, then 8, 10 and 10 drones - 14 dots apart across, 9
  down, swaying from side to side together, their wings beating.
- Your ship moves 2 dots a frame along the bottom. It has one shot in the air at a time, flying up 5 dots a frame;
  the next is ready on its nose when that one hits or leaves the field.
- Now and then an alien from the end of a row - one with no neighbour on one side - loops up and out of the
  formation, away from the middle, and dives at a ship, steering after it and firing on the way down; a commander
  brings up to two guards from below it, flying with it. A diver that misses goes off the bottom and comes back
  into its place from the top. When five or fewer are left they dive three times as often, all at once if they
  can.
- A shot, or a diver flying into your ship, takes the ship. The next comes 2.5 seconds later, when nothing of the
  swarm is close to where it appears. You start with three ships and get one more at 7000 points; two players each
  have their own ships, score and shot, and the game goes on until both have none.
- Points: in formation a drone 30, a guard 50, a commander 60; diving 60, 100, 150, and a diving commander 100
  more for each guard of its own shot down before it (350 for all three, guards first).
- The swarm shot down, the next comes in, its dives more frequent.
- The levels: a dive every 4 seconds (level 1), 2.7 (2), 1.7 (3) in the first wave, and more often each wave after;
  at most 2, 3, 4 diving at once (more each second wave); 1, 2, 3 shots a diver, falling 2, 2.5, 3 dots a frame;
  the divers falling 1.1, 1.4, 1.6 dots a frame and turning after the ship more sharply.

## How it was checked

[`tools/`](tools/) has `logic.py`, which sets up a scene for each rule above and plays it frame by frame without a
terminal (`SWARM_TEST=1`), `bot.py`, a simulated player, and `playtest.py`, which plays `swarm.sh` in a
pseudo-terminal as players would. See [`tools/README.md`](tools/README.md).
