# STALK in English

    bash stalk.sh -e

`-e` (not in the original) plays the game in English: every message, the help, the panel, the title. The translation
is as close to the original as English allows; the jokes are kept as they are and explained here, not replaced with
English ones. What does not change:

- **the keys**, so the help lists the same letters; `Y` or `D` (the `Д` key) still says yes;
- **the look**: capitals only, as on the 15IE-00-013, the spaced-out cries (`B E A S T !`), and every line where the
  original puts it. [`tools/encheck.py`](tools/encheck.py) checks that each English text has the Russian one's lines
  and fits where it stood; `tools/shcheck.py --english` plays the English game against the model turn by turn;
- **the original's slips**: the missing spaces in `DUNGEON,BY` and `DEAD.SHOULD`, the odd quotes in `A NOTE:" THE
  AUTHORS...`, the word cut off in `THE PREVIOUS TRAVE...`.

On the map, the junk had the codes 140-176, which the 15IE-00-013 showed as capital Cyrillic letters. With `-e` they
are shown as an ASCII terminal showed them: `` ` ``, `a` to `z`, `{ | } ~`. Capital letters are still beasts; where a
thing is named (`D`, `A`), type the junk's character as it is shown.

Every text and its English, side by side: `python3 tools/encheck.py --list`.

## The title

`БРОДЯГА` is a tramp, a vagrant. The English title is `S T A L K`, the program's own name: its file is `STALK.SAV`,
after the novel's stalkers.

## Names from Roadside Picnic

The game is after the Strugatskys' *Roadside Picnic*. Where the novel has a name for a thing, the English is the
name it has in the 1977 English translation (Antonina W. Bouis), which keeps closest to the Russian; the 2012
translation (Olena Bormashenko) renamed some of them - witches' jelly is hell slime there.

| Russian | English | |
|---|---|---|
| `ЗОЛОТОЙ ШАР` | `THE GOLDEN SPHERE` | the novel's wish-granting sphere, the game's goal |
| `ВЕДЬМИН СТУДЕНЬ!` | `WITCHES' JELLY!` | the novel's jelly that dissolves bones |
| `КОМАРИНАЯ ПЛЕШЬ` | `MOSQUITO MANGE` | the novel's patch of crushing gravity |
| `ПУСТЫШКА.` | `AN EMPTY.` | one of the novel's artifacts |
| `СЛЕДЫ ПИКНИКА.` | `TRACES OF A PICNIC.` | the novel's title: the Visitation as a picnic by the road |

## The jokes and the references

| Russian | English | |
|---|---|---|
| `НАДПИСЬ "ЗДЕСЬ БЫЛ ВАСЯ"(ЗДЕСЬ ВАСЯ И ОСТАЛСЯ)` | `AN INSCRIPTION "VASYA WAS HERE"(AND HERE VASYA STAYED)` | Russian graffiti, as "Kilroy was here" is English |
| `КУЧА СЕПУЛЕК.` | `A HEAP OF SEPULKAS.` | Stanisław Lem's *Star Diaries*: sepulkas are "used for sepuling", and never explained |
| `МЕТЛА БАБЫ ЯГИ (СЛОМАНА)` | `BABA YAGA'S BROOM (BROKEN)` | the witch of Russian fairy tales flies in a mortar and sweeps her tracks with a broom |
| `КУСОЧЕК НОЕВА КОВЧЕГА` | `A BIT OF NOAH'S ARK` | |
| `ТРЕЗВОСТЬ-НОРМА НАШЕЙ ЖИЗНИ !` | `SOBRIETY-THE NORM OF OUR LIFE !` | a slogan of the Soviet anti-alcohol campaign of 1985, said by the bottle that makes you drunk |
| `ВЫПУСТИЛИ ДО ГОСПРИЕМКИ...` | `RELEASED BEFORE STATE ACCEPTANCE...` | госприёмка, the state inspection of Soviet factories' goods from 1987: said by a magic wand that does nothing |
| `ПЕРЕСТРОЙКА В РЮКЗАКЕ` | `PERESTROIKA IN THE BACKPACK` | перестройка is rearranging, and Gorbachev's reforms, the word of 1989 |
| `ПОДАЮ ТОЛЬКО ПО ПЯТНИЦАМ!` | `I GIVE ALMS ONLY ON FRIDAYS!` | what one says to a beggar: the vending machine's answer when the bank is empty |
| `ЧЕГО ИЗВОЛИТЕ?` | `WHAT IS YOUR PLEASURE?` | изволить, the old politeness of servants and shop assistants, here a vending machine's |
| `ЗАКОНЧИТЬ ИЗВОЛИТЕ? ` | `WOULD YOU CARE TO FINISH? ` | the same politeness |
| `ДЖИНН В ОТГУЛЕ` | `THE GENIE HAS A DAY OFF` | отгул, a Soviet worker's day off in return for overtime |
| `ЕДА ЮК!` | `FOOD YOK!` | юк is Tatar for "there is none" (Ulyanovsk is next to Tatarstan); Turkish *yok* is the same word |
| `"ВП".` | `"MW".` | волшебная палочка, a magic wand, cut to its letters |
| `НАДПИСЬ ГЛАСИТ: "САМ ДУРАК"` | `IT SAYS: "YOU'RE A FOOL YOURSELF"` | the playground retort, read off a papyrus |
| `"APCHXYZZYURR!!!"... ЗАКЛЯТИЕ СНЯТО` | `"APCHXYZZYURR!!!"... THE SPELL IS BROKEN` | XYZZY, the magic word of Colossal Cave Adventure, in a sneeze (апчхи is a Russian "atishoo") |
| `ПУЗЫРЕК С НАДПИСЬЮ "DRINK ME!"` | `A LITTLE BOTTLE LABELLED "DRINK ME!"` | Alice's bottle; "DRINK ME!" and "TAKE ME!" are in English in the original |
| `СГОРЕВШАЯ ПЛАТА ПРОЦЕССОРА M2` | `A BURNT-OUT M2 PROCESSOR BOARD` | M2 was the processor board of the Elektronika 60, a Soviet PDP-11 |
| `ДИСТРИБУТ ОС "HOLOGRAPHYX V07" ДЛЯ ЭВМ PDP-12` | `AN OS "HOLOGRAPHYX V07" DISTRIBUTION FOR A PDP-12` | the authors' group, Голография, as an operating system, versioned as RT-11 was (V05); the PDP-12 was a DEC computer of 1969 |
| `ЗАЧИТАННЫЙ ЖУРНАЛ "ИЛЕКТРОНИКС ЭНД УАЙРЛЕСС УОРЛД(РАДИО)"` | `A WELL-THUMBED MAGAZINE "ILEKTRONIKS END UAIRLESS UORLD(RADIO)"` | the British *Electronics & Wireless World* (*Wireless World* until the mid-1980s), written in Russian letters the way a Russian would say it - spelled back here letter by letter, accent and all; *Радио* was the Soviet radio magazine |
| `ЖУРНАЛ "JUZHNYE DEWOCHKY" ЗА 21 АПРЕЛЯ 1989 ГОДА` | `THE MAGAZINE "JUZHNYE DEWOCHKY" OF 21 APRIL 1989` | "Southern Girls", Russian in Latin letters in the original too |
| `ЛУЖА МАШИНHОГО МАСЛА` | `A PUDDLE OF MACHINE OIL` | what a vending machine becomes when it has sold you something; the original's word has a Latin H for its Н, invisible in Russian |
| `СВЕРТОК. С"ЕДИМ?` | `A PARCEL. SHALL WE EAT IT?` | `С"ЕДИМ` is съедим: the authors typed `"` for ъ, as was usual on terminals without it |
| `ВРЕДНОСТЬ` | `HAZARD` | вредность, the Soviet word for unhealthy working conditions: it grows with what you carry and adds to your tiredness every turn |
| `ЗАЩИТА` | `DEFENCE` | the panel's word for what armour gives |
| `ОСТАНКИ ПРЕДЫДУЩЕГО ПУТЕШЕСТ...` | `THE REMAINS OF THE PREVIOUS TRAVE...` | the traveller is cut off in the original too |

## Not known

The translation is a guess for these; corrections are welcome.

| Russian | English | |
|---|---|---|
| `МЫШЕЛОТ (В СОБСТВЕННОМ СОКУ)` | `A MYSHELOT (IN ITS OWN JUICE)` | perhaps мышь, a mouse, and кашалот, a sperm whale; "in its own juice" is how Soviet tinned fish was labelled |
| `ЗУДА.` | `AN ITCH.` | from зуд, an itch; perhaps an artifact in the novel's manner |
| `НАДПИСЬ "ПРИВЕТ СИВОМУ"` | `AN INSCRIPTION "REGARDS TO SIVY"` | Сивый, "grey", a nickname; whose, unknown |
| `ОСЦИЛЛОГРАФ "ИО-4Б"` | `AN OSCILLOSCOPE "IO-4B"` | the name of a Soviet instrument, as far as we know |

## Sources

- *Roadside Picnic*, its translations and its terms: [Wikipedia](https://en.wikipedia.org/wiki/Roadside_Picnic).
- Sepulkas: [Wikipedia](https://en.wikipedia.org/wiki/Sepulka).
- *Wireless World* and its names: [Wikipedia](https://en.wikipedia.org/wiki/Electronics_World).
- The Elektronika 60 and its M2 board: [Wikipedia](https://en.wikipedia.org/wiki/Electronika_60).
