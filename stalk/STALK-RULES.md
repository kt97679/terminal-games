# STALK (БРОДЯГА): the rules, read from the original

This is how the 1989 RT-11 game `STALK.SAV` works, read from its code. It is the
specification for `stalk.sh`. Everything but the title and the seed was
checked against the running original: `stalkref.py`, a model written from these rules, played 320 games
side by side with the original in the emulator and matched its memory and its
terminal output byte for byte after every turn (see *Checking*, at the end).
Those two (section 2) were read from the code and watched in the emulator.

Addresses like `012254` are octal addresses in the unpacked program (the game
is compiled Pascal; `R5` points to its globals at `060016`).

Conventions:

- **rnd(a, b)** is the game's random procedure (see *Random numbers*). It gives
  a whole number from a to b **inclusive**, and a and b each come up half as
  often as the numbers between them.
- Rows and columns are those of the map: row 1..16, column 1..32.
- "Message" means text written in the message area. "+⏎" means a new line
  follows it; without it the next message continues on the same line.

## 1. Screen

The terminal is 80x24, rows and columns counted from 0. All drawing uses VT52
codes: `ESC Y row+32 col+32` places the cursor, `ESC H ESC J` clears the
screen, `ESC K` clears to the end of the line. Text is KOI-7 N2: codes 140-176
show as capital Cyrillic letters (`a` is А, `~` is Ч), 100-137 as Latin capitals.

| What | Where |
|---|---|
| Header: TAB, `ПОДЗЕМЕЛЬЕ `, dungeon number in a field of 13 | row 0 (the number ends at column 31) |
| Map cell (row r, column c) | screen row r, column 2c |
| Level number (0..8, as stored) in a field of 3 | row 1, columns 0-2 (over the map's top-left corner) |
| Labels `РЕЙТИНГ ЭНЕРГИЯ ОРУЖИЕ ЗАЩИТА В БАНКЕ` | rows 1-5, from column 65 |
| Their values, field of 3, then a space | rows 1-5, column 74 |
| `ВРЕДНОСТЬ` and its value | row 7, label at 65, value at 74 |
| `РЮКЗАК:` | row 9, column 66 |
| Backpack, 6 slots, each a space and the item | row 10, from column 66 (items at 67, 69 ... 77) |
| Messages | rows 17-23, starting at row 17, column 0 |
| Cursor while waiting for a command | row 0, column 0 |

The labels are one string (address `005164`): `⏎`, 8 TABs, ` РЕЙТИНГ`, `⏎`, ...,
an empty line before ` ВРЕДНОСТЬ` and before `  РЮКЗАК:`.

**Redraw** (`004172`, used by J, by every level change, after the help and the
genie): clear the screen, header, labels, the five values, ВРЕДНОСТЬ, the
backpack, then every cell of the current level whose *seen* bit is set, row by
row, then clear the message area.

**Clearing the message area** (`001320`): cursor to row 16, then 7 times
LF + `ESC K` (rows 17-23), then cursor to row 17, column 0. This happens after
every command key, so messages from the command, the end of the turn and the
next look-around all appear together under the map. More than 7 lines of
messages scroll the whole screen, as on the original.

## 2. Start

1. Title: `*** (C)УЛЬЯНОВСК УЛПИ "ГОЛОГРАФИЯ"***`, new line, then
   ` ESC H ESC J ESC Y ESC SPACE` (the row byte is out of range, the cursor stays
   home, so the copyright line is cleared at once), then
   ` ██ Б Р О Д Я Г А ██       ` (the blocks are code 177), new line, and
   `ЗАГАДАЙТЕ ЧИСЛО. МОЖЕТ БЫТЬ, ОНО ВАМ ПРИГОДИТСЯ... ТАМ... `.
2. Keys already typed are thrown away. Then the game counts 0, 1, ... 2500, 0,
   ... while waiting for a key; that key is not shown and is not part of the
   number. The count becomes the low word of the random seed.
3. A number is read as a line, with echo (RT-11 line input), by the Pascal
   runtime (`051742`). Blanks, line ends, `+` and `,` are skipped and any `-`
   makes it negative, so a line of nothing else reads on (`-`, Enter, `5` is
   -5; an empty line keeps waiting). Then digits, added up in 16 bits (so -3
   is 65533 and 70000 is 4464), up to the first non-digit. If the first other
   character is not a digit, the runtime writes `Bad integer` (on the screen
   `BАД ИНТЕГЕР`: KOI-7 shows the small letters as capital Cyrillic ones) and
   the number is 0. It writes the same when its overflow check catches one -
   r × 8 + r × 2 for each digit, the two in 16 bits, carrying: 70000, but not
   65536 or 99999 - and keeps the number. The screen is cleared for the
   dungeon at once. The number becomes the high word of the seed.
4. The dungeon is generated (section 4) and play begins (section 5).

## 3. Random numbers

The Pascal runtime's generator (`050232`) keeps a 32-bit seed (high word = the
number, low word = the count):

- if the low word is 0: high word + 1, low word = 3;
- otherwise seed = seed × 65539 mod 2^31 (RANDU).

It returns r = seed / 2^31 as a DEC float (24 significant bits, cut, not
rounded). The game's procedure (`001046`) is

    rnd(a, b) = round(a + (b - a) × r)

computed in DEC floats: r, the product and the sum are each cut to 24
significant bits, then 0.5 is added (subtracted for negatives) and the result
cut toward zero. The same thing in integers only (x is the new seed; this
matched the float version in 400,000 random draws over every range the game
uses, and fits easily in bash's 64-bit arithmetic):

    cut24(v) = v with all but its 24 highest significant bits cleared
    p = cut24((b - a) × cut24(x))
    s = p + a × 2^31
    rnd(a, b) = (cut24(s) + 2^30) >> 31          if s ≥ 0
              = −((cut24(−s) + 2^30) >> 31)      if s < 0   (only rnd(−7, 7))

The plain `a + ((b − a) × x + 2^30) >> 31` differs from it about once in
15,000 draws, only for the wide ranges (attributes), so a different bit 0
would make, for instance, another kind of wand.

Every call advances the seed, so the order of the calls in this document is
the order of the original and matters if `stalk.sh` is to build the same
dungeon from the same seed.

## 4. The dungeon

Nine levels, 0..8, each 16 rows × 32 columns. Each cell has a character and an
attribute word (`attr`). Attribute bits:

| Bits | Meaning |
|---|---|
| 0100 | seen: the cell is drawn on a redraw |
| 6 (bits 1-2) | kind or state: of bottles, whistles, papyri, monsters, witch's jelly |
| 3 (bits 0-1) | kind of a wand |
| 02000 | cursed (only looked at for items in the backpack) |

Generation (`006650`), with the screen cleared and the cursor at row 10,
column 2:

1. For each level 0..8: `a = rnd(0, 88)`. Row 1 and row 16 are `-`; rows 2-15
   have `!` in columns 1 and 32 and `.` in columns 2-31, whose attr is `a`.
   (So when `a` is 64 or more the whole floor of that level starts *seen*.)
2. Write `   ДЛЯ ПОДСКАЗКИ НАЖИМАЙТЕ "H" ` and a new line.
3. Horizontal walls, levels 1..8:

       row = rnd(2, 7)
       while row < 16:
           start = 2; end = rnd(1, 7)
           while end < 32:
               cells start..end of the row = '-'
               start = end + rnd(1, 5)
               end   = end + rnd(3, 10)
           row = row + rnd(0, 7)          (0 means the same row again)

4. CR, `\t\tТЕМНЫЙ  КОРИДОР ...     `.
5. Vertical walls, levels 1..8:

       col = rnd(2, 7)
       while col < 32:
           start = 2; end = rnd(1, 7)
           while end < 16:
               for rows start..end: '!' if the cell is '.', otherwise '#'
               start = end + rnd(1, 5)
               end   = end + rnd(2, 7)
           col = col + rnd(2, 5)

   So `#` marks where a vertical wall crosses a horizontal one.
6. CR, `\t\tС К Е Л Е Т Ы . . .   `.
7. As many times as the dungeon number (1 for the first): for every character
   code 040..177, `level = rnd(0, 8)` and *place* the character there.
   *Place* (`005702`): `row = rnd(2, 15)`, `col = rnd(2, 31)`, the cell becomes
   the character (over whatever was there, walls too) and its attr
   `rnd(0, 32767)` without the seen bit.
8. CR, `\tА-А-А-А-А-А-А-А-А-А-А-А-А . . . . . . .`.
9. On every level 0..8 place `^`, `*` and `%` (in that order); on level 8
   place one more `%` and a `,`.
10. Only for the first dungeon: backpack `] ( < . . .`, rating, weapon, armour
    and bank 0, energy 25, lantern off, ring off, not ready to fight, not
    drunk, batteries 400, fatigue 0.
11. For every dungeon: each backpack slot gets attr `rnd(0, 8191)` without the
    cursed bit; no golden ball; no chasers; level 0; redraw; clear the message
    area; message `ПРОГНИВШИЙ ПОЛ ПРОВАЛИЛСЯ...`; weight counter 0; the player
    at row 2, column 2; ВРЕДНОСТЬ 1.

The levels are generated at once and kept: what you change on a level stays.

## 5. A turn

The game is turn based: one command key, one turn (`012254`):

1. **Look around**: the 9 cells around the player and under the player, row
   by row (row -1, 0, +1; in each, column -1, 0, +1), each one acted on
   according to its character (section 6). "Here" below means the middle cell.
2. **Draw the player**: the character under the player is remembered and the
   cell is set to `@` for a moment.
   - Lantern on: the 3×3 cells around the player are drawn and marked seen,
     except that `^` shows as `.` unless its state is 4.
   - Lantern off: `@` is drawn at the player and the cell is marked seen, then
     the remembered character of the *previous* position is drawn there. If
     the player did not move, that is the same cell: the `@` disappears until
     the next move. (The original does this; at 4800 baud the `@` flashes.)
   - The cell gets its character back; the position becomes the previous one.
   - The player's cell is the one pointed to at the start of the turn, so
     after a fall through a black hole (step 1) it is still the cell of the
     level above: with the lantern on, the `@` is missing for a turn (the
     lantern draws the new level's cell there); in the dark the previous
     position, and next turn the cell you fell to, show what was on the level
     above (the remembered characters come from there).
3. **Panel**: level number, the five values, ВРЕДНОСТЬ; the backpack only if
   it changed (any backpack search marks it changed).
4. Cursor to 0,0, **read a key**, clear the message area.
5. **The command** (section 7).
6. **End of the turn** (section 9).

### Global counters the original shares

The original uses the same global variables for many loops, and two bugs
come from it. To behave the same, `stalk.sh` needs them too:

- **I, J** are the look-around's row and column offsets, and also the loop
  variables of the commands, the chasers and two places inside the
  look-around. When a beast becomes a chaser (6.3) the look-around stops
  after that cell; after a kill (6.3) it looks at one more cell, at row offset
  1..4 (the chaser slot number), column +1, and stops.
- **T22, T24** are scratch row and column used in many places (the lantern
  sets them to the last cell it drew, row+1 and column+1). A chaser on the
  player's row or column keeps the old T22 or T24 as its next row or column
  (section 9), so it can jump to an odd row. If that row is outside 1..16 the
  original writes outside the map (it corrupts its own variables or code);
  `stalk.sh` should ignore such a move.

## 6. What is in the cells

"Near" is any of the 8 neighbours, "here" the player's own cell. Messages are
written whenever the cell is looked at, so they repeat every turn while the
thing is close.

### 6.1 Items and places

| Code | Name | Near or here | Only here |
|---|---|---|---|
| `%` | ladder | `ЛЕСТНИЦА.` | 5 / . work (section 7) |
| `*` | gold | `ЗОЛОТО.` | |
| `,` | magic pick | `ВОЛШЕБНАЯ КИРКА.`; on level 8 it is the golden ball: `ЗОЛОТОЙ ШАР!!!` and you **have the ball** just by being next to it | |
| `$` `+` | bottle | `ПУЗЫРЕК С НАДПИСЬЮ "DRINK ME!"`+⏎ | |
| `=` | ring | `КОЛЬЦО.` | |
| `(` `)` | armour | `ДОСПЕХИ.` | |
| `[` `]` | weapon | `ОРУЖИЕ.` | |
| `?` | whistle | `СВИСТОК.` | |
| `:` `;` | food | `ЕДА!!!` | |
| `/` `\` | magic wand | `"ВП".` | |
| `<` `>` | batteries | `БАТАРЕИ.` | |
| `&` | papyrus | `ПАПИРУС.` | |
| `1` `A` `B` | wandering vending machine | `БРОДЯЧИЙ ТОРГОВЫЙ АВТОМАТ`+⏎ | A works (section 7) |
| `!` `-` `.` | wall, wall, floor | nothing | |
| `#` | wall crossing | nothing | it is not a wall: you can walk onto it, and then it turns into `!` or `-` (rnd(1, 2) = 1 gives `!`) under you |

Walls are only `!` and `-`. Anything else can be walked onto.

### 6.2 Things that act

| Code | Name | What happens |
|---|---|---|
| space | black hole | near or here: `ЧЕРНАЯ ДЫРА`+⏎. Here: you fall one level (up one level if you have the ball; nothing at the end of the range), energy −3, ВРЕДНОСТЬ +7, redraw, `ОЙ, КАК БОЛЬНО!...`+⏎. You keep your row and column. |
| `^` | witch's jelly | here only: `ВЕДЬМИН СТУДЕНЬ!`+⏎, energy −rnd(3, 15), ВРЕДНОСТЬ +rnd(0, 5), its state becomes 4 (from then on the lantern shows it as `^`, before that as `.`). |
| `"` `'` | mosquito patch (КОМАРИНАЯ ПЛЕШЬ) | near or here: `КОМАРИНАЯ ПЛЕШЬ`+⏎ and you are **pulled onto it**. With the ball the patch vanishes (becomes `.`) when it pulls you. Walking off is possible, but next turn it pulls you back: the way out is the pick struck down, a whistle, the genie or a wand. Nothing can be taken from it, and an item dropped on it is lost. |
| `C` `H` `J` `T` | cold hand | near or here: beep, `ХОЛОДНАЯ, СКОЛЬЗКАЯ РУКА СХВАТИЛА ВАС ЗА ГОРЛО...`+⏎, energy −rnd(2, 8), the hand becomes `.`. |
| `0` `2`-`9` `{` `}` | bundle (`{` `}` show as Ш Щ) | near: `СВЕРТОК. С"ЕДИМ?`+⏎. Here: it is eaten at once: t = rnd(−7, 7), energy + t. If t > 0: `НЕДУРСТВЕННО!`+⏎ and it becomes `z` (З, traces of a picnic), else `ТЬФУ...`+⏎ and it becomes `y` (Ы, something nasty). |
| `@` | ghost | near or here: `ПРИЗРАК.` and a `@` goes into the first empty backpack slot (ВРЕДНОСТЬ +1). With no empty slot the original writes `@` into the low byte of slot 1's attribute (a bug). The `@` can be dropped (and is a ghost again). |
| `_` `` ` `` (А) and code 177 | bag | near: `МЕШОК С НАДПИСЬЮ "TAKE ME!"`+⏎. Here: it turns into a random thing: character rnd(32, 126), attr rnd(1, 8191); it acts from the next turn. |

### 6.3 Beasts

`D E F G I K L M N O P Q R S U V W X Y Z` are beasts. Their state is attr bits
1-2 (`attr & 6`): 0 asleep, 2 timid, 4 and 6 hostile; 4 is stopped by walls when
it chases you, 6 is not.

**A beast near you** (`002574`): `З В Е Р Ь !`+⏎. If it is hostile (state 4 or
6) and not already one of chasers 1-3, it becomes a chaser: the first free
slot of 1-3 (slot 3, overwritten, if none is free) gets its letter, attr, row
and column. (This ends the look-around for the turn, see section 5.)

**A beast here**, in your cell (you walked onto it, or it reached you):

- asleep (your cell's attr & 6 = 0): it wakes as state 6,
  `НУ, СЕЙЧАС ОН ВАМ ПОКАЖЕТ...`+⏎.
- timid (state 2): it runs: target row + rnd(1, 3) − 2, column + rnd(1, 3) − 2;
  unless the target is a wall the beast moves there with its attr (over
  whatever is there) and your cell becomes `.`.
- hostile, with the ring's force field on: nothing.
- hostile, not ready to fight (F): it bites: if armour > 1, armour
  −rnd(2, 15), else energy −rnd(2, 15); beep, `ЗАЩИЩАЙТЕСЬ ЖЕ!!!`+⏎.
- hostile, ready to fight: you kill it: weapon −rnd(2, 11), armour −2, no
  longer ready, beep, `ГОТОВ!`+⏎, rating +10; negative armour is taken from
  energy and negative weapon from the rating (both then 0). Among chaser slots
  1-4 the first holding this letter (slot 4 if none) is freed, and the cell
  becomes `m` (М, a dead rat).

### 6.4 Junk: messages only

| Code | Shows | Message |
|---|---|---|
| `` ` `` 140 | Ю | `МЫШЕЛОТ (В СОБСТВЕННОМ СОКУ)`+⏎ |
| `b` | Б | `НАДПИСЬ "ЗДЕСЬ БЫЛ ВАСЯ"(ЗДЕСЬ ВАСЯ И ОСТАЛСЯ)`+⏎ |
| `c` | Ц | `ГРУДА КАМНЕЙ.` |
| `d` | Д | `МЕТЛА БАБЫ ЯГИ (СЛОМАНА)`+⏎ |
| `e` | Е | `ЧЕРЕП.` |
| `f` | Ф | `ПОЛУИСТЛЕВШИЙ СКЕЛЕТ`+⏎ |
| `g` | Г | `СГОРЕВШАЯ ПЛАТА ПРОЦЕССОРА M2`+⏎ |
| `h` | Х | `КУСОЧЕК НОЕВА КОВЧЕГА`+⏎ |
| `i` | И | `ЗАПИСКА:" АВТОРЫ ЖЕЛАЮТ ВАМ ВЕРНУТЬСЯ ЖИВЫМ..."`+⏎ |
| `j` | Й | `ЧЕРНЫЙ ЯЩИК.` |
| `k` | К | `ЛУЖА МАШИНHОГО МАСЛА`+⏎ (the H is Latin in the original) |
| `l` | Л | `ДИСТРИБУТ ОС "HOLOGRAPHYX V07" ДЛЯ ЭВМ PDP-12`+⏎ |
| `m` | М | `ДОХЛАЯ КРЫСА.` |
| `n` | Н | `ЗУДА.` |
| `o` | О | `ПУСТЫШКА.` |
| `p` | П | `КУЧА СЕПУЛЕК.` |
| `q` | Я | `ОСТАНКИ ПРЕДЫДУЩЕГО ПУТЕШЕСТ...`+⏎ |
| `r` | Р | `НАДПИСЬ "ЗДЕСЬ ВЫ И ОСТАНЕТЕСЬ!"`+⏎ |
| `s` | С | `УКАЗАТЕЛЬ:` TAB `"КАК, ВЫ ЕЩЕ ЖИВЫ? ==> 158 М."`+⏎ |
| `t` | Т | `ЗАЧИТАННЫЙ ЖУРНАЛ "ИЛЕКТРОНИКС ЭНД УАЙРЛЕСС УОРЛД(РАДИО)"`+⏎ |
| `u` | У | `ЖУРНАЛ "JUZHNYE DEWOCHKY" ЗА 21 АПРЕЛЯ 1989 ГОДА`+⏎ |
| `v` | Ж | `АРТЕФАКТ.` |
| `w` | В | `НАДПИСЬ "ЗДЕСЬ-ТО МЫ ЕГО И С"ЕЛИ"`+⏎ |
| `x` | Ь | `НАДПИСЬ "ПРИВЕТ СИВОМУ"`+⏎ |
| `y` | Ы | `ЧТО-ТО ОЧЕНЬ МЕРЗКОЕ`+⏎ |
| `z` | З | `СЛЕДЫ ПИКНИКА.` |
| `\|` | Э | `ОСЦИЛЛОГРАФ "ИО-4Б"`+⏎ |
| `~` | Ч | `ЧЕРТ-ТЕ ЧТО.` |

## 7. Commands

Keys arrive as on the KOI-7 N2 keyboard: Latin letters are capitals. Unknown
keys (and `: ; < = > @ C G`) give `ЧТО-ЧТО?`+⏎. Every key is a full turn, even
an unknown one. The backpack searches find the first slot holding the item;
"(cursed)" means: if that item's attr has bit 02000, `НА ЭТОЙ ШТУКЕ ЗАКЛЯТИЕ`+⏎
and nothing else happens.

| Key | Effect |
|---|---|
| 1-4, 6-9 | Move (numeric keypad directions). Into `!` or `-`: ` Н Е Л Ь З Я ! ! !`+⏎ and no move. |
| 5 / `.` | Down / up a ladder: you must stand on `%`, else ` БЕЗ ЛЕСТНИЦЫ?`+⏎. The chasers are forgotten. Up (only `.` above level 0): energy −2, rating +1. Down: rating +3; on level 8 nothing happens. **`.` on level 0 goes down.** Same row and column on the new level, then a redraw. |
| 0 | Rest: fatigue 0 (it still grows by ВРЕДНОСТЬ at the end of this turn). |
| A | Buy: you must stand on `1`, `A` or `B`, else `ПОДОЙДИ БЛИЖЕ К АВТОМАТУ!`+⏎. With bank ≤ 0: `ПОДАЮ ТОЛЬКО ПО ПЯТНИЦАМ!`+⏎. Else `ЧЕГО ИЗВОЛИТЕ?`, a key: if a slot is empty it gets **that key's character** (anything) with attr rnd(1, 8191) (it may be cursed), bank −rnd(10, 250), CR, `П О Л У Ч И Т Е !`+⏎, and the machine becomes `k` (К, a puddle of machine oil). With a full backpack nothing is written. |
| B | Batteries `<` `>` (cursed): slot empty, ВРЕДНОСТЬ −1, batteries 400, `БАТАРЕИ ЗАМЕНЕНЫ`+⏎. None: `БАТАРЕЙ НЕТ`+⏎. |
| D | `ЧТО ВЫБРОСИТЬ? `, a key (taken as typed): the slot with that character; none: `НЕТУ`+⏎; cursed: the message; `.`: nothing. Else ВРЕДНОСТЬ −1, the slot empties, and unless you stand on a mosquito patch the item replaces whatever is under you (a ladder too), with its attr. |
| E | Food `:` `;`: energy +18, slot empty, ВРЕДНОСТЬ −1, `СПАСИБО!`+⏎. None: `ЕДА ЮК!`+⏎. |
| F | Ready to fight: `У-Р-Р-Р-А-А ! ! !`+⏎. It lasts until the next kill. |
| H | Help: clear screen, page 1 (`005016`), `ДАЛЬШЕ? `, a key (if it is CR, one more), page 2 (`046416`) ending `НУ, ЧТО, ПОЙДЕМ ДАЛЬШЕ?`, a key (CR: one more), redraw, rating −2. |
| I | Ring `=` (cursed): `СИЛОВОЕ ПОЛЕ ВКЛЮЧЕНО!`+⏎, force field on, slot empty. None: `НЕТУ`+⏎. |
| J | Redraw. |
| K | Pick `,` needed, else `А СТЕНКУ ВЫ БУДЕТЕ ЛБОМ ПРОШИБАТЬ...`+⏎. `НАПРАВЛЕНИЕ? `, a key, clear the messages. 1-4, 6-9: the cell that way; if it is `!` or `-` (rows 2-15, columns 2-31 only) it becomes `c` (Ц, a heap of stones) and energy −1; otherwise `НУ, ЧЕГО РАЗМАХАЛСЯ?`+⏎. 5: your own cell becomes a black hole (you fall next turn; this is the way out of a mosquito patch), and `НУ, ЧЕГО РАЗМАХАЛСЯ?`+⏎. `.`: above level 0 the same cell one level up becomes a black hole and `КУСОК СВОДА ОБРУШИЛСЯ И РАСКОЛОЛСЯ О ВАШУ ГЛУПУЮ ГОЛОВУ`+⏎; then, on any level, `НУ, ЧЕГО РАЗМАХАЛСЯ?`+⏎. Other keys: ` Н Е Л Ь З Я ! ! !`+⏎ and `НУ, ЧЕГО РАЗМАХАЛСЯ?`+⏎. The pick is kept. |
| L | Lantern on if the batteries are above 0: `ФОНАРЬ ВКЛЮЧЕН`+⏎; else `БАТАРЕИ СЕЛИ.НАДО БЫЛО ЭКОНОМИТЬ ... `+⏎. |
| M | Weapon `[` `]` (cursed): slot empty, weapon +15, `ОРУЖИЕ ПРИГОТОВЛЕНО`+⏎. None: `НЕТУ!`+⏎. |
| N | Boss key: `ESC E`, 19 × code 022; wait for P; 19 × code 026, code 027. (15IE-00-013 control codes; on a modern terminal clear the screen, wait for P, redraw.) |
| O | Lantern off: `ФОНАРЬ ВЫКЛЮЧЕН`+⏎. |
| P | Armour `(` `)` (cursed): slot empty, armour +11, `ДОСПЕХИ НАДЕТЫ`+⏎. None: `НЕТУ`+⏎. |
| Q | Bottle `$` `+`: slot empty, ВРЕДНОСТЬ −1, then by its attr & 6: **0** everything in rows 2-15, columns 2-31 that is not `.` is drawn, walls and `#` as they are, the rest as random characters rnd(33, 126) (nothing is marked seen); **2** energy +20, fatigue 0, `ЧУВСТВУЕТЕ ПРИЛИВ СИЛ?`+⏎; **4** everything that is not `.` is drawn as it is and marked seen; **6** drunk for 20 turns, `ТРЕЗВОСТЬ-НОРМА НАШЕЙ ЖИЗНИ !`+⏎. 0 and 4 clear the message area after. None: `ПИТЬ НЕЧЕГО`+⏎. |
| R | Papyrus `&` (kept): by attr & 6: **0** clears the cursed bit of all six slots (and, a bug, of the next two words: chaser letters 1-4, so bit 2 of chaser 2's and chaser 4's letter is cleared), `"APCHXYZZYURR!!!"... ЗАКЛЯТИЕ СНЯТО`+⏎; **2** `НАДПИСЬ ГЛАСИТ: "САМ ДУРАК"`+⏎; **4** the first `%` on this level, rows 2-15 then columns 2-31: `ЛЕСТНИЦА -` row and column in fields of 4 (16 and 32 if there is none); **6** the first `,` on level 8, rows 1-15: `ЗОЛОТОЙ ШАР - 8` row column (fields of 4), or `ЗОЛОТОЙ ШАР УКРАДЕН!`+⏎ if there is none. None: `А ЧИТАТЬ-ТО И НЕЧЕГО`+⏎. |
| S | Whistle `?`: by attr & 6: **0** `Б А М - М - М ! ! !`+⏎, you are at row rnd(2, 15), column rnd(2, 31); **2** every cell within 2 rows and 2 columns (rows 2-15, columns 2-31 only), yours too, becomes a black hole, and the whistle is used up; **4** a beep; **6** `УНИЧТОЖЕНИЕ ЗВЕРЯ`+⏎, the chasers are forgotten and every capital Latin letter in the 3×3 around you becomes gold `*`. Only kind 2 is used up. None: `ОДНАКО, СВИСТОК НУЖЕН`+⏎. |
| T | Take what you stand on, into the first empty slot, with its attr: `БЕРЕМ`+⏎, ВРЕДНОСТЬ +1, the cell becomes `.`. Anything can be taken, even a ladder or a beast. On a mosquito patch: ` Н Е Л Ь З Я ! ! !`+⏎. Full: `РЮКЗАК ПОЛОН`+⏎. |
| U | Genie. With the ball: `ДЖИНН В ОТГУЛЕ`+⏎. Else `ЧТО, ВЛИП? ЛАДНО, ПОПРОБУЮ ТЕБЯ ПЕРЕНЕСТИ ⏎ОТСЮДА. ТОЛЬКО ДОРОГОВАТО ЭТО ВСТАНЕТ...⏎ТЫ ГОТОВ? `, a key; N: nothing. Otherwise rating, energy, weapon, armour and bank each −rnd(0, 15), the backpack is emptied, you go to row rnd(2, 15), column rnd(2, 31) and level min(rnd(0, 8), your level), redraw. |
| V | Take the ring off (if it is on): into an empty slot as `=` with attr 02000, **cursed**; force field off. Full: `РЮКЗАК ПОЛОН`+⏎ (it stays on). Not on: `КОЛЬЦА НЕТ`+⏎. |
| W | Wand `/` `\`, by attr & **3**: **3** `ВЫПУСТИЛИ ДО ГОСПРИЕМКИ...`+⏎ (does nothing, kept); **2** the whole level (rows 2-15, columns 2-31, column by column) is drawn and marked seen, the wand is used up, clear the messages, `"ДА БУДЕТ СВЕТ..."`+⏎; **1** you fly three levels down (up with the ball), within 0-8, the wand is used up, redraw, `ПОКА ВЫ ЛЕТЕЛИ СКВОЗЬ ЭТАЖИ, "ВП" ПОТЕРЯЛАСЬ`+⏎, ВРЕДНОСТЬ −1; **0** `ПРЕВРАЩЕНИЕ ДОГОНЯЮЩЕГО ЗВЕРЯ`+⏎, each of chasers 1-3 is forgotten and its cell becomes a random character rnd(36, 63) (an item, a digit bundle, ...), kept. None: `МАХАТЬ-ТО НЕЧЕМ !`+⏎. |
| X | `ЗАКОНЧИТЬ ИЗВОЛИТЕ? `, a key: D or Y (the Д key was D): `А ВЕДЬ ПРЕДУПРЕЖДАЛИ...`+⏎ and the score (section 10). Other keys: back to the game. |
| Y | Roast: if you stand on a capital Latin letter whose state is 2 (timid), it becomes food `:`. Else ` Н Е Л Ь З Я ! ! !`+⏎. |
| Z | Gold `*` to the bank: rating +1, ВРЕДНОСТЬ −1, slot empty, bank +rnd(10, 70), `ТАМ!`+⏎. None: `ГДЕ ЗОЛОТО-ТО?`+⏎. |
| / and ? | Rotate the backpack: slot 6 goes to slot 1, 1-5 move right. `ПЕРЕСТРОЙКА В РЮКЗАКЕ`+⏎. |

## 8. The hero

| Value | Start | Notes |
|---|---|---|
| РЕЙТИНГ (rating) | 0 | +10 a kill, +3 a level down, +1 a level up, +1 a deposit, +1 each time the weight counter passes 200, +50 for going on into a new dungeon; −2 a help, −1 when the batteries die |
| ЭНЕРГИЯ (energy) | 25 | at most 50 (cut at the end of each turn); below 0 at the end of a turn you die |
| ОРУЖИЕ (weapon) | 0 | +15 per weapon readied |
| ЗАЩИТА (armour) | 0 | +11 per armour put on |
| В БАНКЕ (bank) | 0 | may go below 0 by buying |
| ВРЕДНОСТЬ | 1 per dungeon | added to fatigue every turn; may go below 0 |
| fatigue | 0 | not shown |
| batteries | 400 | −1 a turn while the lantern is on |
| weight counter | 0 per dungeon | not shown |
| drunk | 0 | turns left |

Flags: lantern, force field (ring on), ready to fight (F), have the ball.

## 9. End of a turn

In this order (`035274`):

1. **Drunk**: if turns are left, row + rnd(1, 3) − 2 and column + rnd(1, 3) − 2
   (in that order); if the new place is within rows 2-15 and columns 2-31 you
   go there, **walls or not**, and one drunk turn is used.
2. Fatigue + ВРЕДНОСТЬ. Lantern on: batteries −1.
3. Weight counter + (weapon + armour) div 10 (Pascal div, toward zero). Above
   200: counter 0, rating +1, energy −1.
4. Energy below 5: `СИЛЫ НА ИСХОДЕ`+⏎. Energy above 50: 50.
5. Lantern on and batteries 2..9: `ФОНАРЬ ГАСНЕТ`+⏎. Batteries exactly 1:
   rating −1, lantern off, batteries 0.
6. Fatigue above 200: `ОТДОХНУТЬ-БЫ`+⏎. Above 215: energy −3, fatigue 50.
7. **Chasers**, slots 1-4 in order, each that holds a letter and is not on your
   cell: its next row is its row +1 or −1 toward yours, and **T22 unchanged if
   it is on your row**; the same for the column with T24 (section 5). If that
   cell is `!` or `-` and the chaser's state is 4, it gives up (slot freed).
   Otherwise: its old cell becomes `.` (drawn, even unseen), the new cell gets
   its letter (drawn) and its attr, over whatever was there (so state-6
   chasers go through walls and leave floor behind them), and row 18 is
   cleared (cursor to 18,0, `ESC K`). Chasers know nothing of levels: after a
   black hole, wand or genie they go on with the same rows and columns on the
   new level. One that reaches your cell stops there, and next turn you are
   on it (6.3).
8. **Death**, if energy is below 0: n = rnd(10, 1000),
   TAB `ВОТ ВЫ И СТАЛИ`, n in a field of 4, `-ОЙ ЖЕРТВОЙ ЭТОГО ПОДЗЕМЕЛЬЯ.`+⏎,
   then the score.
9. **Home**: on level 0 at row 2, column 2, having the ball: with bank ≥ 0,
   `КАК, ВЫ ВЕРНУЛИСЬ?! НУ И НУ !!!⏎А ДАЛЬШЕ ПОЙДЕТЕ?`, a key: Y gives
   dungeon number +1, rating +50 and a new dungeon (section 4: twice as many
   things for the second, and so on; your stats and backpack are kept); any
   other key ends with the score. With a negative bank:
   `А РАСПЛАЧИВАТЬСЯ КТО БУДЕТ?`+⏎ and the game goes on.

## 10. Score

    score = rating + (energy + weapon + armour + bank div 5) div 3

`ВАШ СЧЕТ -` and the score in a field of 5, then the program exits.

## 11. Quirks of the original

These are all in the original and in `stalkref.py`; whether `stalk.sh`
keeps them is a choice, but most of them are part of the game's character:

- The `@` vanishes in the dark when you don't move (section 5), with
  the lantern on an `@` stays behind when you are moved two cells at once
  (the lantern redraws only the 3x3 around you), and after a fall through a
  black hole the screen shows a turn of the level above (section 5).
- `.` on a ladder at level 0 takes you down.
- Being next to the golden ball is having it; taking it is not needed (and a
  `,` taken on level 8 is a pick in the backpack).
- Anything can be bought, including a ladder or the golden ball's `,` (which
  is then a pick), and anything can be taken.
- A removed ring is cursed.
- A ghost with a full backpack writes into slot 1's attribute.
- Papyrus kind 0 also clears bit 2 of chaser letters 2 and 4.
- A beast becoming a chaser ends the look-around; a kill makes it look at one
  odd cell; a chaser on your row or column takes a stale row or column. Rows
  outside the map corrupt the original's memory; `stalk.sh` should skip such
  a move rather than imitate the corruption.
- Chasers ignore level changes other than ladders.
- More than 7 message lines scroll the screen.

## stalk.sh

`stalk.sh` follows this document, including the quirks of section 11, with
these choices for a modern terminal:

- Output is ANSI and UTF-8: codes 140-176 as Cyrillic capitals, 177 as `█`.
  A scrolling region of 24 lines keeps the scrolling of section 1 on a
  taller terminal.
- Keys: Latin letters in either case are capitals; with a Russian layout
  the command keys count by their place (Р is H); at the D and A prompts a
  Cyrillic letter is its KOI-7 code, so junk can be dropped. Enter is CR and
  LF, as RT-11 delivered it (the help reads the LF after a CR).
- The count of section 2 comes from the time taken to press the first key.
  That key is not lost when it is a digit, a sign or a space: it starts the
  number (the original took it for itself, so the first digit typed
  vanished). The number is read with echo, Backspace and Ctrl-U.
- The dungeon appears at the original's pace: at 500,000 instructions a
  second (the emulator's DVK) the messages of section 4 came 0.30, 0.70 and
  1.40 s after the number, `А-А-А...` 0.40 s later for each pass of step 7,
  and the level screen 0.10 s after that; `stalk.sh` waits for these times.
- N clears the screen until P and then repaints it.
- The slips of the original's screen are mended (`-o` brings them back):
  in the dark your `@` no longer vanishes when you don't move (section 5);
  with the lantern on the `@` drawn last time is erased when something moved
  you more than one cell (a mosquito patch pulling you, walking drunk, a
  whistle), where the original left a second `@` (with `-d easy`: more than
  two cells); and after a fall the `@` is drawn, and in the dark the cells
  you leave show what is on this level. Only the drawing changes; the game
  is the same.
- Reads outside the map give 0; writes outside it are skipped (a chaser that
  would leave the map stays where it is).
- `-d fair` and `-d easy` are easier rules, not in the original (below);
  `-d original`, the default, is the original.
- `-e`, not in the original, plays it in English: every text has its
  English in one table in `stalk.sh`, looked up by the Russian text where it
  is written out, and codes 140-176 show as an ASCII terminal showed them
  (`` ` ``, `a`-`z`, `{ | } ~`), typed so at the D and A prompts. The keys,
  the layout and the game do not change. [ENGLISH.md](ENGLISH.md) explains
  the translation.

It was checked like the model: `shcheck.py` plays `stalk.sh` and
`stalkref.py` side by side and compares the whole state (`stalk.sh` dumps it
when `STALK_DUMP` names a file) after every turn, and with `-o` the rendered
screen too, at each difficulty (the model has the rules of `-d` built in);
`playtest.py` covers starting, quitting, Ctrl-C, Ctrl-Z, a small terminal,
the keyboard, death, the next dungeon and the boss key, and the same in
English. For `-e`, `encheck.py` reads the script: every Russian text has its
English, with the Russian one's lines, fitting where it stood; and
`shcheck.py --english` plays the English game against the model, comparing
the state, the map and the panel, and the rows the messages take. The emulator, the
model and the checkers are in `tools/` (its README says how to run them; the
original binary is fetched by `tools/fetch.sh`, not kept here).

### Difficulty (`-d`)

The original is hard. In `tools/humansim.py` simulated
players who see only the screen won 3 games in 100 when careful and with
every trick known (expert), about 1 in 230 when they had read the help
(informed), and none when they had not (novice). Most deaths come from the
witch's jelly, which looks like floor; from being walled in (a black hole
drops you into a closed corner, or a level has no ladder you can reach),
where only the genie helps, at up to 15 energy and your backpack; and from
tiredness, whose warning comes too late once ВРЕДНОСТЬ is high. No one
change helped much on its own; together a few did:

| | original | `-d fair` | `-d easy` |
|---|---|---|---|
| backpack of the first dungeon (section 4, step 10) | `] ( < . . .` | `] ( < , . .`: a magic pick | as fair |
| energy at the start, at most (sections 8, 9) | 25, 50 | 50, 99 | as fair |
| `ОТДОХНУТЬ-БЫ` (section 9, step 6) | fatigue above 200 | also when fatigue + ВРЕДНОСТЬ is above 215: the turn before tiredness costs energy | as fair |
| the lantern (section 5, step 2) | 3×3; `^` shows as `.` until its state is 4 | as original | 5×5 (cells outside the map left out; T22 and T24 left as the 3×3 leaves them, row+1 and column+1); `^` shows as `^` and is marked seen |
| the score line (section 10) | | ends with `  (FAIR)` | ends with `  (EASY)` |

The pick breaks walls (K and a direction, energy −1), takes you out of a
mosquito patch (K 5) and, with the ball, up through the floors (K 5 makes a
black hole, which takes you up). The dungeon is the same for the same
number at every difficulty.

Simulated players, 50 evenings of up to five games each (an evening ends at
a win or after three frustrating games); percent of games won, and in
brackets of evenings with a win:

| player | original | `-d fair` | `-d easy` |
|---|---|---|---|
| novice (has not read the help) | 0 (0) | 3 (14) | 11 (44) |
| informed (has read the help) | 0.4 (2) | 23 (76) | 51 (96) |
| expert (knows every trick) | 3 (14) | 33 (82) | 59 (98) |

## Checking

- `lockstep.py`: the original runs in the emulator and `stalkref.py` beside it,
  with the same seed and keys. After every turn the whole of the game's
  variables (maps, attributes, values, backpack, chasers, the random seed) and
  every byte sent to the terminal are compared; the first comparison of each
  game covers the whole generated dungeon. A test player walks to the
  nearest things, takes them, uses every command and dives down ladders; some
  games start rich, on a deep level or near home with the ball. Of 320 games,
  318 matched completely to the end (121,355 turns in all; 11 games reached
  level 8, and the hero came home with the ball 75 times). The other 2
  stopped early, at a chaser moving outside the map, where the original
  corrupts its own memory; they matched up to that point.
- `targeted.py`: three set-up cases the random games missed (buying with an
  empty bank, buying with money, reading where the stolen ball is). With them
  every message written during play has been produced and compared.
