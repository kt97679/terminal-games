# Vault

A maze under the ground, in bash: a figure that runs, climbs, jumps and fights, drawn in braille dots, among walls,
ladders and torches of block and line characters. It is not a port: the maze, the figures, the numbers and the name
are its own. Find the key, then the gate it opens; on the way there are treasures, weapons, and those who keep them.
Behind the gate is the next vault, deeper and larger, and every vault is made anew.

```
 ♥♥♥♥♥♥ x3  sword  arrows 11  treasures 3/25  vault 2  score 180  best 1900
▏   ▏   ▏   ▏   ▏   ▏   ▏   ▏   ▏   ▏   ▏   ▏   ▏   ▏   ▏   ▏   ▏   ▏   ▏   ▏

    ▁▁    ▁▁▁▁▁  ▁
                              ▁   ▁▁   ⢠⡐              ⣀⡔              ⢰⡀
 ▁                                     ⣸⡆▁▁▁   ⢀⡀      ⢸⡇       ⢀   ⢀⣤⣤⢸⡇
          ▁▁                ▁▁            ▁▁   ⢻⣿ ⢀         ▁▁  ⠈⢧  ⢾⣿⠃   ▁▁
                    ▁▁                      ⡤⠤⢴⣿⡇⣰⠃               ⢳⡤ ⣿⣇ ▁▁
                 ▁        ▁▁        ▁▁        ⣸⣿⣷⠛⠁               ⠁⠙⠳⢿⣿⡂
            ▁▁                ▁               ⢹⣿⣯⡄                  ⣴⡿⢿⣇
                                              ⣸⣿⠟⠁                 ⢰⡏ ⠈⢻⣆
                    ▁▁⣀⣀⣀⣀                   ⠰⣿⠙     ⣆⣼⣆⣼⣆⣼      ▁⠈⠛⠁   ⠽⠇    ▁
▔▔▔├──┤▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔├──┤▔▔▔▔▔▔▔▔
▏  ├──┤         ▏▁                              ▏             ▁    ├──┤   ▁▁
   ├──┤           ▁▁    ▁▁                        ▁⠸⣦⣤⣀⡟▁▁         ├──┤
▏  ├──┤⢀⡘       ▏      ⢰⡀              ⢀⡘       ▏  ⠈⢿⣿⣿⠁    ▁▁     ├──┤⢰⡀
   ├──┤⣸⡆     ▁     ⠠⢤⣄⢸⡇   ▁▁         ⢸⡇ ▁▁        ⣼⣿⡇ ▁▁         ├──┤⢰⣇     ▁
▏▁ ├──┤         ▏    ⢹⣿⠇ ⠰⡟▁                    ▏   ⣿⣿⡇     ▁▁     ├──┤
   ├──┤              ⢸⣿  ⠤⡇                         ⣿⣿⣷⣄           ├──┤
▏  ├──┤       ▁ ▏    ⣿⣿⡀ ⡼⣿         ▁▁      ▁▁  ▏  ⢨⣿⣿⡍⠛⠃          ├──┤   ▁▁
  ▁├──┤              ⣽⣿⣗⠈⢠⣿⡀  ▁                    ⣾⣿⢿⣿⡀⢦         ▁├──┤
▏  ├──┤ ⣀ ⣀⣀⣿⠿  ▏   ⣠⣿⡟⠈⠣⡞⠈⢷⡀    ▁⢀⣀⡀ ⣀⣀        ▏⢀⣼⡿⠁⠈⣿⡷⣄          ├──┤ ▁▁
   ├──┤⠶⠿⣿⢿⡿⠓⠤⠄    ⠘⠯⢸⣧⠤⠴⠛⠂▁⡷     ⠸⣿⠇▁⢿⡿         ⠾⣿⡄  ⠸⣿⣿⣆▁▁       ├──┤
▏▔▔▔▔▔▔▔▔▔▔▔▔▔▔ ▏▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔├──┤▔▔ ▏▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔
```

(The second vault at 80×24: you, sword in hand, running at a guard with spikes between; below, a rat, another guard,
bones, and the horned warden. On a terminal the stone is lit by the torches and everyone has their colours.)

## Running

    bash vault/vault.sh

It needs bash 5 or newer and a UTF-8 terminal of at least 80×24 whose font has the braille characters. The field is
160 by 92 dots, 80×23 characters, in the middle of the terminal under the top line; from 160×47 on it is drawn twice
as large and the figures with twice the detail. Resizing redraws it. The best score is kept in `~/.vault`.

| Option | |
|---|---|
| `-l level` | the keepers: 1 (few and slow), 2 (the default), 3 (many, quick, parrying) |
| `-v vault` | start in this vault, 1 to 9 (from the second with a sword, from the third with a bow too) |
| `-g` | the keys as a terminal sends them: a press sets you running until another (see below) |
| `-8` | 256 colours, even where the terminal says it has more (`COLORTERM`) |
| `-s seed` | a number: the same vaults, and the same luck for the same keys at the same moments |
| `-h` | the options and the keys |

## Keys

| Key | |
|---|---|
| ← → or `A` `D` | run |
| ↑ or `W` | jump; at a ladder (within 8 dots of its middle) climb |
| ↓ or `S` | duck; at the top of a ladder climb down |
| Space | strike |
| `X`, `F` or Enter | shoot an arrow |
| `1` `2` `3` | the fists, the sword, the axe |
| `M` | the map of what you have seen |
| `P` | stop; `P` again goes on |
| Esc, Ctrl-C | the end |
| Ctrl-Z | suspend; `fg` brings the game back |

A terminal tells of a key pressed and repeated, but not of its release. Where it has the kitty keyboard protocol
(kitty, WezTerm, foot, Ghostty and others) Vault asks for it and a key acts while it is held. Elsewhere, or with
`-g`, one press sets you running until the other way, down, a blow or something in the way stops you; one press of
up at a ladder takes you all the way.

## The figures

None is a picture in the script. Each is a skeleton: the lean of the body, the angles of the thighs, knees, upper
arms and elbows, the height above the ground (`POSE`; `BACK` for the figure on a ladder, seen from behind). When a
pose is first needed its limbs are drawn as lines with round ends, row by row, into dots (`figure`, `limb`), the far
arm and leg first, darker, and kept for each place the dots can have within a character (`phase`). A cell takes the
colour most of its dots have. The run is twelve poses a cycle, 27 dots on the ground:

```
                    ⢀⡀           ⢀⣀                        ⢀⡀           ⢀⣀
       ⢾⣿⠄          ⢻⣿           ⢻⣿⠂          ⢾⣿⠄          ⢻⣿           ⢻⣿⠂
    ⠓⠦⢤⣶⡏⢀⡄      ⡤⠤⢴⣿⡇        ⠠⠞⢛⣿⡇        ⠓⠦⢤⣶⡏⢀⡄      ⡤⠤⢴⣿⡇        ⠠⠞⢛⣿⡇
     ⠐⣿⣿⠛⠏         ⣸⣿⠷⠚⠁        ⣸⣿⠗⠛⠁       ⠐⣿⣿⠛⠏         ⣸⣿⠷⠚⠁        ⣸⣿⠗⠛⠁
      ⢻⣿⡄          ⢹⣿⣧⡄        ⢀⣿⠻⣧⡄         ⢻⣿⡄          ⢹⣿⣧⡄        ⢀⣿⠻⣧⡄
    ⣤⣤⣼⡿⢿⡀         ⣸⣿⠟⠁       ⢀⣼⠋ ⠈⣷       ⣤⣤⣼⡿⢿⡀         ⣸⣿⠟⠁       ⢀⣼⠋ ⠈⣷
    ⠘   ⠘⠷⠆       ⠰⣿⠙         ⠺⠅   ⠘⠉      ⠘   ⠘⠷⠆       ⠰⣿⠙         ⠺⠅   ⠘⠉
```

A jump, two hands of a climb, ducking; then a blow of the sword, a kick, the bow:

```
       ⣀⢠                                   ⢠            ⣤
      ⠐⣿⣿           ⢀⣀        ⠈⢧⣸⣿⡆         ⢸⣿⣿ ⢀        ⣿⢾⣿⠆⢸⡆
      ⣠⣿⡇           ⠹⣿⣦⡞     ⣀⣀⣈⣹⣿⣤⡴⠞⠁      ⠘⣿⣿⢦⣿        ⠘⣿⣿⡶⠛⠁          ⠰⣿⣆
     ⣸⣿⣿         ⠒⢒⣶⣿⡟⠉      ⠈⠉⠉⢸⣿           ⣿⣿ ⠈         ⣿⣿⠁           ⢀⣴⣯⠁
     ⠘⣿⠿⣶⣤       ⠰⠋⣸⣿⡁          ⣿⣿⣄         ⢠⣿⠛⠿⣶⡄       ⣴⡟⠻⣷⣄         ⢠⣾⣿⣿⣶⡞⠁
     ⣸⠟ ⣸⡇      ⢀⣀⣴⡿⠛⠻⣿        ⣠⣿⠉⢹⡇        ⢸⡇  ⣿       ⠘⣿  ⢸⡏         ⠙⢿⣿⠟⠁
    ⠸⣏  ⠉⠉     ⠻⠋⠉⠉   ⣿⣤      ⢾⠋  ⠈⠷⠆       ⢸⡧  ⠉        ⠿  ⠘⠇        ⠰⡟⠛⠿⠃

                         ⣀⠴⠂                             ⣀⡀
     ⣾⣿⡇           ⠐⣿⣷ ⣀⣶⠊⠁      ⢰⣿⡆       ⠺⣿⡆            ⢿⣿ ⠈⢢
     ⢸⣿⡆ ⣀         ⢠⣾⡷⠞⠉         ⣴⣯⡁        ⣿⣧⣀⣠⠄       ⢠⣤⣿⣷⣶⣤⣼
     ⢸⣿⣟⠋⠉         ⢸⣿           ⢴⣿⠏⠙⠛⠒⡞⠦⠤⢄⣀⢺⡿⣿⣏⣀⣀         ⣿⣿  ⡼
     ⠈⣿⣿          ⢀⣿⣿⡆         ⢀⣾⣿⣄        ⠘⠃⣽⡟⠛⠛⠛⠛⠛⠁    ⠈⣿⣿
     ⣼⠟⣿⠂        ⢀⣾⠏⠘⣿        ⢠⡾⠋⠈⢻⡇         ⣿⠃          ⣸⠟⢻⡇
    ⠾⡇ ⢿⣤       ⠠⢿⡁  ⣿⡤      ⠰⣿   ⢸⣧        ⢸⣯          ⠰⣯ ⢸⣧⠄
```

## The rules

30 frames a second; a dot is a quarter of a character's height, the figure is 24 of them high.

- **The maze.** Rooms of 16 characters by 11, five by two on the screen: 10 by 4 rooms in the first vault, 15 by 4
  in the second, 15 by 6 in the third and fourth, 20 by 6 from the fifth on. Every room can be reached. The key is
  in a far room, the gate in the farthest from the entrance.
- **You** run 2.25 dots a frame and jump 14 dots high, 31 far at a run. You fall any height unharmed.
- **In the way:** gaps in the floor (you fall to the corridor below), blocks 8 dots high, spikes (2 hearts), spikes
  that come and go (in for 1.5 seconds, their tips showing for 0.4, out for 1.2).
- **Hearts and lives.** Six hearts, three lives. Hurt, you are safe for 1.6 seconds. With no hearts left you start
  again where you came onto the screen, the vault as you left it.
- **Weapons:**

  | | takes | reaches | a blow lasts |
  |---|---|---|---|
  | fists (and feet) | 1 | 13 dots | 9 frames |
  | the sword, in the first vault | 2 | 21 | 12 |
  | the axe, the warden's | 4 | 21 | 17 |
  | the bow, in the second vault or an archer's | 2 | the corridor | 10 |

  A blow also strikes an arrow out of the air.
- **The keepers:**

  | | strength | takes | points | |
  |---|---|---|---|---|
  | rat | 1 | 1 | 20 | runs up and down; jump over it or strike |
  | bat | 1 | 1 | 30 | hangs until you are near, then swoops over the floor; ducking helps |
  | guard | 4 | 1 | 100 | comes for you when he sees you and raises his sword before a blow; at levels 2 and 3 parries some of yours |
  | archer | 3 | 1 | 120 | from the second vault; shoots along the corridor at the height of your chest: duck |
  | bones | 4 | 1 | 80 | slow; fall apart and get up again, once |
  | the warden | 14 | 2 | 500 | keeps the key from the second vault on; your blows do not stop his |

  Guards, archers, bones and the warden gain 1 of strength every second vault. They stay on their screen, and keep
  clear of the edges of gaps and spikes.
- **Treasures:** a coin 10, a goblet 25, a gem 50, a crown 100, the key 50. The gate gives 100 for each vault down so
  far, and 250 for each if you have all the vault's treasures. A potion gives back 2 hearts, the gate 1.
- **The levels** (`-l`): how many keepers there are, how fast they come, how long they take to strike and between
  blows, how often guards parry (never, 22%, 44%).

## How it was checked

[`tools/`](tools/) has `logic.py`, a scene for each rule above and 200 random vaults looked over; `bot.py`, a
simulated player who goes through whole vaults; and `playtest.py`, which plays the game in a pseudo-terminal as
players would. See [`tools/README.md`](tools/README.md).
