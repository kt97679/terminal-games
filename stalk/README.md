# STALK (БРОДЯГА)

STALK - БРОДЯГА, "the tramp", on its title screen - for the terminal, in bash. The original is a dungeon game for
Soviet PDP-11 clones (the DVK and the SM-4 under RT-11, with a 15IE-00-013 terminal), written in Pascal at ULPI's
"Голография" laboratory in Ulyanovsk in 1989 - by Sergey Vershinin, a colleague recalls - after the Strugatskys'
*Roadside Picnic*. Its own source is lost (one has been rebuilt from another copy since: see
[its history](#its-history-and-its-other-copies)). This version was rebuilt from the program itself, `STALK.SAV`,
whose rules were read from its disassembly and written down in [STALK-RULES.md](STALK-RULES.md): the same number
gives the same dungeon, and the same keys the same game. The game speaks Russian; `-e` plays it in English, explained
in [ENGLISH.md](ENGLISH.md).

```
        ПОДЗЕМЕЛЬЕ             1
  0 - -                                                          РЕЙТИНГ    0
  ! . . .                                                        ЭНЕРГИЯ   25
  ! . . . С . .                                                  ОРУЖИЕ     0
    . . . . . . . .                                              ЗАЩИТА     0
      . . Щ . . @ .                                              В БАНКЕ    0
            . . . .
                                                                 ВРЕДНОСТЬ  1

                                                                  РЮКЗАК:
                                                                   ] ( < . . .
```

## Running

    bash stalk.sh

It needs bash 4 or newer and a UTF-8 terminal of at least 80×24 with Cyrillic letters. Type a number and Enter: it
makes the dungeon, which is built at the original's pace, with its messages.

| Option | |
|---|---|
| `-d original` | the original's rules, the default |
| `-d fair` | start with a magic pick and 50 energy, energy up to 99, and `ОТДОХНУТЬ-БЫ` (`COULD DO WITH A REST`) always a turn before tiredness costs energy |
| `-d easy` | as fair, and the lantern lights 5×5 and shows the witch's jelly |
| `-e` | in English (not in the original): the messages, the help and the panel, and the junk as ASCII characters |
| `-o` | the original's screen, with its slips with your `@` |
| `-h` | the options and the keys |

## Keys

Every key is a turn.

| Key | |
|---|---|
| `7` `8` `9` `4` `6` `1` `2` `3`, the arrow keys, Home, End, PgUp, PgDn | move |
| `5` / `.` | down / up a ladder |
| `0` | rest |
| `T` / `D` | take what you stand on / drop (it asks which: type the thing's character) |
| `E` / `Q` | eat / drink a bottle |
| `M` / `P` / `F` | ready a weapon / put on armour / get ready to fight |
| `L` / `O` / `B` | lantern on / off / change the batteries |
| `Z` / `A` | gold to the bank / buy, at a vending machine |
| `K` | a magic pick, then a direction: break a wall |
| `S` / `R` / `W` | blow a whistle / read a papyrus / wave a magic wand |
| `I` / `V` | put a ring on / take it off |
| `U` | call the genie: out of a tight spot, at a price |
| `Y` | roast a timid beast you stand on |
| `/` or `?` | turn the backpack round |
| `J` | redraw the screen |
| `N` | the boss key: a blank screen until `P` |
| `H` | help, every command (it costs 2 rating) |
| `X` | quit, then `Y` or `D` (`Д`) to confirm |

Latin letters work in either case. With a Russian keyboard layout the commands are taken by their place (`Р` is `H`);
where a thing is named (`D`, `A`), a Cyrillic letter is that letter. With `-e` the junk is typed as it is shown, a small
letter or `` ` { | } ~ ``.

## Playing

The golden sphere (`ЗОЛОТОЙ ШАР`, the wish-granting sphere of the novel) lies on the deepest of the nine levels, numbered 0 to 8 on the screen. Reach it, take it, and bring it
back to where you started, the top left corner of level 0. The dungeon is dark: you see what is next to you, and read
about it below the map, or what your lantern lights while its batteries last. Don't always trust your eyes.

| On the map | |
|---|---|
| `@` | you (and ghosts) |
| `!` `-` | walls |
| `%` | a ladder |
| `*` | gold |
| `:` `;` | food |
| `$` `+` | bottles |
| `(` `)` / `[` `]` | armour / weapons |
| `<` `>` | batteries |
| `?` `=` `&` | whistles, rings, papyri |
| `/` `\` / `,` | magic wands / magic picks |
| `1` `A` `B` | vending machines |
| other capital letters | beasts |
| `"` `'` | mosquito patches |
| a blank among the cells you see | a black hole |
| Cyrillic letters (with `-e`: `` ` ``, `a`-`z`, `{ \| } ~`) | junk |

| On the right | `-e` | |
|---|---|---|
| `ПОДЗЕМЕЛЬЕ` | `DUNGEON` | the dungeon's number |
| `РЕЙТИНГ` | `RATING` | rating: kills, levels gone down, gold banked |
| `ЭНЕРГИЯ` | `ENERGY` | energy: below 0, you die; food brings it back |
| `ОРУЖИЕ` / `ЗАЩИТА` | `WEAPON` / `DEFENCE` | weapon / armour |
| `В БАНКЕ` | `IN BANK` | money in the bank, for the vending machines |
| `ВРЕДНОСТЬ` | `HAZARD` | added to your tiredness every turn; rest (`0`) before it costs energy |
| `РЮКЗАК` | `BACKPACK` | the backpack, six slots |

The score at the end is rating + (energy + weapon + armour + bank / 5) / 3. Come home with the
ball and you may go on into a new dungeon, with twice as many things in it.

## Difficulty

The original is hard: even a careful player who knows every trick wins about one game in thirty. `-d fair` and
`-d easy`, not in the original, make it winnable; the dungeon is the same for the same number at every difficulty,
and the score line names the difficulty. Simulated players who see only the screen won this many games in a hundred:

| Player | original | `-d fair` | `-d easy` |
|---|---|---|---|
| novice (has not read the help) | 0 | 3 | 11 |
| informed (has read the help) | 0.4 | 23 | 51 |
| expert (knows every trick) | 3 | 33 | 59 |

Why these changes: [STALK-RULES.md](STALK-RULES.md), *Difficulty*; every run made while choosing them:
[tools/humansim-results.txt](tools/humansim-results.txt).

## How close to the original

[STALK-RULES.md](STALK-RULES.md) is the whole game - the screen, the random numbers, the dungeon's making, every cell,
command and message, the original's own bugs - and `stalk.sh` follows it. A Python model written from that document
played 320 games side by side with the original running in a PDP-11 emulator, matching it byte for byte after
every turn, and `stalk.sh` is checked against that model every turn. What differs, by choice:

- the first key you type starts the number (the original took it for itself, and the first digit was lost);
- `N`, the boss key, clears the screen until `P`, instead of sending the 15IE-00-013's control codes;
- where the original wrote outside its map and overwrote its own variables, a beast chasing you stays where it is;
- three slips of the original's screen with your `@` are mended (`-o` shows them).

## Its history, and its other copies

The game went round the DVKs and UKNCs under several names - ЗОНА, СТАЛКЕР, ПИКНИК (`ZONA.SAV`, `PIKNIK.SAV`) and,
here, БРОДЯГА - its messages changed with a binary editor while the game itself stayed the same. Its copyright line
names only the laboratory: `(C)УЛЬЯНОВСК УЛПИ "ГОЛОГРАФИЯ"`. In January 2024 Yuri Finkel, who worked there,
wrote that the author was his colleague Sergey Vershinin, and that some messages had been changed in later copies: a
magazine, *Wireless World*, turned into an obstetrics journal, and - he was not sure - a severed head had been the
remains of the previous traveller. All this, with the links, is on Nikita Zimin's
[page about the game](https://nzeemin.github.io/stalk.html).

In March and April 2021 Nikita Zimin, with members of the [zx-pk.ru forum](https://zx-pk.ru/threads/29331-igra-quot-zona-quot-na-dvk.html)
(Alexey Kislyi above all), disassembled a copy of the game into MACRO-11 that builds byte for byte, and then rebuilt its
Pascal - DVK Pascal, after OMSI Pascal-1 - which compiles to the same program but for a byte of its header. Both are in
his [uknc-various](https://github.com/nzeemin/uknc-various) repository: `STALK/STALK.MAC` and
[`STALK-PASCAL/STALK1.PAS`](https://github.com/nzeemin/uknc-various/blob/master/STALK-PASCAL/STALK1.PAS). There are
also Alexander Tishin's [commented version](http://sandro.pdp-11.ru/misc/stalker/stalk_literate.pas) of that source,
Sergey Vakulenko's [Free Pascal adaptation](https://github.com/sergev/vak-opensource/blob/master/languages/pascal/game-stalker/stalk1.pas)
and Nikita Zimin's [version for the browser](https://nzeemin.github.io/stalk/stalk.html).

His copy (`STALK/STALK.GME`, at the repository's commit d8ca079) and ours (`STALK.SAV`, after its own unpacker has run,
as [`tools/unpack.py`](tools/unpack.py) does it) have the same code, word for word: of their 24 KB only text differs -
the copyright line and 17 messages rewritten, 10 more with a letter or a sign changed. His says `(H) Hacked by Oleg
H.`, calls the game СТАЛКЕР and has its text in KOI-8, small letters too; ours has the laboratory's copyright line,
calls the game БРОДЯГА and is in KOI-7 capitals, as the DVK's terminal had them - and has the two messages Finkel
remembered as the first ones, `ЗАЧИТАННЫЙ ЖУРНАЛ "ИЛЕКТРОНИКС ЭНД УАЙРЛЕСС УОРЛД(РАДИО)"` and `ОСТАНКИ ПРЕДЫДУЩЕГО
ПУТЕШЕСТ...`; his has neither, but `ЗАЧИТАННЫЙ ЖУРНАЛ "АКУШЕРСТВО И ГИНЕКОЛОГИЯ"` and `ОТРЕЗАННАЯ ГОЛОВА ПРЕДЫДУЩЕГО
СТАЛКЕРА` among its own. So ours looks the earlier of the two, and `STALK1.PAS`, being the same program, is a second
account of the rules this version follows - one written in Pascal, with its variables named.

## The original, and the tools

[`tools/`](tools/) holds the PDP-11 emulator, the disassembler, the model and the checks that this came out of; its
[README](tools/README.md) says how to run them. `STALK.SAV` is not kept here, as its copyright is unknown:
`sh tools/fetch.sh` downloads it, and `python3 tools/rt11play.py tools/STALK.SAV` plays the original (Python 3;
Ctrl-C twice ends it, as in RT-11).
