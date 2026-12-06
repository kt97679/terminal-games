# Adventure (ADVENT)

Colossal Cave in Russian, for the terminal, in bash. The original is `ADVENT.SAV` with its data files `AINDX.DAT`
and `ATEXT.DAT` on the disk image `rk6.dsk` ([kotofay337/pdp11games](https://github.com/kotofay337/pdp11games)),
dated 17-12-1991: Crowther and Woods' Adventure of 1977, the 350-point version, translated - its instructions give
the address of DECUS and that of the terminal systems bureau of Kurganpribor, Kurgan - and built with RT-11's
FORTRAN IV, overlaid, for the DVK and its KOI-7 terminal. Its source is lost; this version was rebuilt from the
machine code - Woods' FORTRAN, read back routine by routine, with the Russian version's own changes - and checked
against the original run in an emulator, byte for byte.

```
ДОБРО ПОЖАЛОВАТЬ В ПУТЕШЕСТВИЕ! ЖЕЛАЕТЕ ИНСТРУКЦИИ?
>НЕТ
ТЫ СТОИШЬ В КОНЦЕ ДОРОГИ ПЕРЕД НЕБОЛЬШИМ КИРПИЧНЫМ ЗДАНИЕМ.
ВОКРУГ ТЕБЯ ЛЕС. НЕБОЛЬШОЙ РУЧЕЙ ВЫТЕКАЕТ ИЗ-ПОД СТРОЕНИЯ ВНИЗ ПО ЛОЩИНЕ
>ВОЙДИ
ТЫ ВНУТРИ ЗДАНИЯ, В ПРЕКРАСНОМ ДОМЕ ДЛЯ КЛАДОИСКАТЕЛЕЙ С РОДНИКОМ ВНУТРИ
НА ЗЕМЛЕ НЕСКОЛЬКО КЛЮЧЕЙ.
ЛАМПА ЕДВА СВЕТИТ.
ЗДЕСЬ ЕСТЬ ПИЩА.
ЗДЕСЬ ЕСТЬ БУТЫЛКА С ВОДОЙ.
>ВОЗЬМИ ЛАМПУ
ОТЛИЧНО
>
```

## Running

    bash advent/advent.sh

It needs bash 5 or newer and a UTF-8 terminal.

| Option | |
|---|---|
| `-b baud` | the terminal line's speed: 4800 (the default, as the DVK's terminal had it), 9600, ...; 0 - no limit |
| `-h` | the options |

The game saved is `~/.advent` (`ADVENT_SAVE` names another file): it is the original's `ASAVE.DAT`, block for block,
so either program can restore what the other saved - `rk6.dsk` has one of 1994, 28 moves into a game.

## Typing

Commands are one or two words, typed as a line and ended with Return, as RT-11 took them: echoed, Delete takes back
a character, Ctrl-U the line (its echo, `^U`, shows as "чу": the terminal is in its Russian set). The program reads
the first 20 characters of a line and knows a word by its first four letters.

The terminal's keyboard sent the Cyrillic letters as the KOI-7 codes 0140-0176, which are the Latin small letters'
codes; so here a Cyrillic letter may be typed as such, or as its Latin letter: `wojdi` is ВОЙДИ (а b ц d е f г h и
j к l м n о p я r с t у v в w ь x ы y з z, and ш `{`, щ `}`, э `|`, ю `` ` ``, ч `~`). Latin capitals are the
codes 0101-0132, which the terminal showed as the small Cyrillic letters, and which mean nothing to the game but in
`YES`, `NO`, `Y`, `N` (as ДА, НЕТ, Д, Н), `ENTER` and `WEST` (see below). Ctrl-Z suspends, Ctrl-C quits.

Some words: motions - С, Ю, В, З, СВ, СЗ, ЮВ, ЮЗ (the compass), ВВЕРХ, ВНИЗ, ВОЙДИ, ВЫЙДИ, НАЗАД, ДОРОГА, ЗДАНИЕ,
ЛЕС, ...; ВОЗЬМИ, БРОСЬ, ОТКРОЙ, ЗАКРОЙ, ВКЛЮЧИ, ВЫКЛЮЧИ, СКАЖИ, ЕШЬ, ВЫПЕЙ, НАЛЕЙ, БРОСЬ, КИНЬ, УБЕЙ, КОРМИ,
ПРОЧИТАЙ, РАЗБЕЙ, ВЗОРВИ, ИЩИ, ИМУЩЕСТВО (what you carry), ОСМОТРИСЬ, КРАТКО; ПОМОГИ and СПРАВКА tell more.
ЭФФЕКТ is Woods' SCORE (the score, and "ТЫ ДЕЙСТВИТЕЛЬНО ХОЧЕШЬ ЗАКОНЧИТЬ ИГРУ?"), СЧЕТ his QUIT. ЗАПИШИ (ЗАПОМНИ,
ПАУЗА, СОХРАНИ) saves the game and ВОССТАНОВИ (ВСПОМНИ) restores it; ВРЕМЯ (ЧАСЫ): "КОЛОССАЛЬНАЯ ПЕЩЕРА ВСЕ ВРЕМЯ
ОТКРЫТА, БЛАГОДАРЯ ВАШЕЙ пдп-11" (PDP in Latin capitals).

## Playing

Somewhere nearby is Colossal Cave, where others have found fortunes in treasure and gold, though it is rumoured
that some who enter are never seen again. Find the fifteen treasures and bring them to the building; mind your lamp,
the dwarves and the pirate. 350 points: for the treasures found and brought back, for getting into the cave and
deep into it, for not dying (three lives), and for the end.

## How close to the original

What advent.sh sends to the terminal is what the original sent, byte for byte (`tools/compare.py`), on scripts of
typed lines, on games played by a player that reads the original's memory, and on games restored from saved games
made up for the purpose (the cave closing and closed, the treasures here and there, the dwarves about, hints near);
and the saved games each leaves are the same, byte for byte. Its texts are the original's 849 records of
`ATEXT.DAT` in their KOI-7, shown as the terminal showed them: after `SO` (with which the first text begins) the
Russian set - 0100-0137 the small Cyrillic letters, 0140-0176 the capitals - and the Latin one after `SI` (DECUS's
address in the instructions). The output is the runtime's: a line's line feed is sent before the next one, the
program's last line has none. It goes out at the line's pace.

Some of the original's ways, kept:

- **Four letters.** The instructions say the words are known by their first six letters; the program knows them by
  four, and of the words that share them the first in its table wins: ВХОД (enter) is the entrance too, СВЕТ the lamp
  as well as "light", ЗАПА... the reservoir as well as the west.
- **The first word from the line's start.** Blanks before the first word are taken as part of it: `  ВОЙДИ` is not
  understood.
- **ENTER and WEST.** Woods' checks of these two words stayed, in Latin: `ENTER` and a word typed in Latin capitals
  is the word alone (`ENTER ДОМ` goes in; with ВОДУ or ПОТОК, "ТЫ ЗАМОЧИЛ НОГИ." by the stream), and `WEST` gets,
  one time in ten, "ЕСЛИ ПРЕДПОЧИТАЕШЬ, МОЖЕШЬ ПЕЧАТАТЬ З ВМЕСТО ЗАПАД." - before the answer to a word unknown.
- **СЧЕТ quits.** The translation made Woods' QUIT the word for "score" (and SCORE ЭФФЕКТ).
- **The pirate is the pyramid.** The program finds its objects' numbers by their names: ПИРА(МИДА) found ПИРА(Т)
  first. So the pirate may take the pyramid in the plover's room and the dark room, which Woods forbade, and the
  hint for the dark room never comes.
- **The random numbers come from the date** (SYSLIB's RAN, seeded with the month and the day, each OR'd with the
  year): the same day, the same cave - and from 2004 the month is taken with a bit of the date's age, 16 more.
- **Saved games**: the lamp's battery is not in them (a restored game keeps the one it had), nor the random numbers;
  restoring with no game saved ends the program with the runtime's error ("?ERR 28 OPEN FAILED FOR FILE ..."), as
  it did.
- **Its texts' slips**: "ТЫ СОБИРАЕТЕШСЯ", "В КОМНАТЕ теБе УГРОЖАЮТ" (Latin T and E in KOI-7's Russian set), a tab
  in the score's line.

Not as the original: the keys typed while the program writes are echoed when it reads them (RT-11 echoed each one
at once); Ctrl-Z.

## How it was checked

See [tools/README.md](tools/README.md).
