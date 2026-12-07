#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev

# Stalk game written in pure bash
#
# This is a reimplementation of STALK (БРОДЯГА) for soviet PDP-11 clones
# (DVK, SM-4 with RT-11 and a 15IE-00-013 terminal), (C) Ульяновск, УЛПИ
# "Голография", 1989, after the Strugatskys' "Roadside Picnic". The rules and
# the screen are those of the original, read from the disassembled STALK.SAV
# (see STALK-RULES.md): the same number gives the same dungeon, and the same
# keys the same game.
#
# The golden ball lies on the deepest of the nine levels (the screen numbers
# them 0 to 8). Get next to it and bring it back to where you started, the top
# left corner of level 0. The dungeon is dark: you see what is next to you,
# and read about it below the map, or what your lantern lights. Around you:
# ladders %, gold *, food : ;, bottles $ +, armour ( ), weapons [ ], batteries
# < >, whistles ?, rings =, papyri &, magic wands / \, magic picks , and
# vending machines 1 A B; beasts are the other capital letters; mosquito
# patches " ', black holes (spaces), cold hands, bags, ghosts @ and much junk
# (the Cyrillic letters). Don't always trust your eyes. Every key is a turn;
# H shows all the commands.
#
# Keys: 7 8 9 4 6 1 2 3 or cursor keys, Home, End, PgUp, PgDn - move,
# 5 and . - down and up a ladder, 0 - rest, letters - commands (H shows them),
# X - quit. Latin letters work in either case, and with a Russian keyboard
# layout the command keys are taken by their place; where a thing is named
# (D, A) a Cyrillic letter is that letter. Enter gives CR LF, as RT-11 did.
#
# -e (not in the original): the game in English, translated as closely as it
# goes (stalk/ENGLISH.md, Russian and English side by side, explains what needs
# explaining). The keys stay; the junk's codes 140-176, Cyrillic letters on the
# 15IE-00-013, are shown as an ASCII terminal showed them (` a-z { | } ~), and
# where a thing is named (D, A) such a character is typed as it is shown.
#
# Start: type a number and Enter (it makes the dungeon). The original took the
# first key for itself (it only ended the count that seeds the dungeon); here
# a digit starts the number. The dungeon is built in the time the original
# needed on a DVK (about 2 seconds), with its messages.
#
# Where the original differs from this: N (the boss key) sent 15IE-00-013
# control codes, here it clears the screen until P; where the original wrote
# outside its map (a chaser on your row or column can take a stray row), it
# overwrote its own variables, here the chaser stays; and the slips of the
# original's screen with your @ are mended (-o shows them, see original_screen
# below).
#
# The original is hard: even a careful player who knows every trick wins
# about one game in thirty. -d fair and -d easy (not in the original) make it
# winnable: fair gives you a magic pick (out of walled-in corners and mosquito
# patches, and up through the floors with the ball) and 50 energy to start
# with, lets energy grow to 99, and says ОТДОХНУТЬ-БЫ always one turn before
# tiredness costs energy; easy also makes the lantern light 5x5 and show the
# witch's jelly. The score then names the difficulty.

set -u

# The original's screen had three slips with your @: in the dark it vanished whenever you did
# not move; with the lantern on it stayed behind when something moved you two cells (a
# mosquito patch, walking drunk, a whistle); and for a turn after a fall through a black hole
# it was missing with the lantern on, and in the dark the cells you came from showed what was
# on the level above. They are mended here; true (-o) shows them as they were.
original_screen=false
difficulty=original # original, fair or easy (-d)
english=false       # the messages in English, codes 140-176 as ASCII (-e)

usage() {
    echo "usage: $0 [-d difficulty] [-e] [-o] [-h]"
    echo "  -d difficulty  original (the default), fair or easy:"
    echo "                 fair - start with a magic pick and 50 energy, energy up to 99, and"
    echo "                 ОТДОХНУТЬ-БЫ (COULD DO WITH A REST) always a turn before"
    echo "                 tiredness costs energy"
    echo "                 easy - fair, and the lantern lights 5x5 and shows the witch's jelly"
    echo "  -e             in English, and the junk as ASCII characters"
    echo "  -o             the original's screen, with its slips with your @"
    echo "keys: 7 8 9 4 6 1 2 3 or cursor keys - move, 5 . - ladder down and up, 0 - rest,"
    echo "      H - help (all the commands), X - quit"
    exit 0
}

while getopts ":d:eoh" opt; do
    case $opt in
        d) case $OPTARG in original | fair | easy) difficulty=$OPTARG ;; *) usage ;; esac ;;
        e) english=true ;;
        o) original_screen=true ;;
        *) usage ;;
    esac
done

# what the difficulty changes: energy at the start and at most, a magic pick in the backpack
# at the start, ОТДОХНУТЬ-БЫ also when the next turn would cost energy, the witch's jelly
# under the lantern, how far the lantern lights
declare -i START_ENERGY=25 ENERGY_CAP=50 START_PICK=0 EARLY_REST=0 SHOW_JELLY=0 LANTERN_R=1
if [[ $difficulty != original ]]; then
    START_ENERGY=50 ENERGY_CAP=99 START_PICK=1 EARLY_REST=1
fi
if [[ $difficulty == easy ]]; then
    SHOW_JELLY=1 LANTERN_R=2
fi

# For tests: STALK_COUNT sets the count that seeds the random numbers,
# STALK_PATCH ("NAME=value ...") changes the game before the first turn, and
# STALK_DUMP names a file that gets the whole state when a command is awaited.

declare -i NLEV=9 ROWS=16 COLS=32 CELLS=4608 # levels, and the map size (cells of all levels)

# the screen shows the 7 bit codes of the game as the 15IE-00-013 did in KOI-7 N2:
# 140-176 are capital Cyrillic letters, 177 is a block
DISP=()
for ((i = 32; i < 96; i++)); do
    printf -v c %02x $i
    printf -v 'DISP[i]' %b "\\x$c"
done
i=96
for c in Ю А Б Ц Д Е Ф Г Х И Й К Л М Н О П Я Р С Т У Ж В Ь Ы З Ш Э Щ Ч █; do
    DISP[i++]=$c
done
DISP[0]=''
declare -A KOI=([Ъ]=127) # the codes of the Cyrillic letters
for ((i = 96; i < 127; i++)); do KOI[${DISP[i]}]=$i; done
if $english; then # 140-176 as an ASCII terminal showed them
    for ((i = 96; i < 127; i++)); do
        printf -v c %02x $i
        printf -v 'DISP[i]' %b "\\x$c"
    done
fi

# what each character on the map is (anything else is a bag)
KIND=()
kinds() {
    # Arguments: 1 - kind, 2 - characters
    local s=$2
    while [[ -n $s ]]; do
        printf -v c %d "'${s:0:1}"
        KIND[c]=$1
        s=${s:1}
    done
}
kinds ladder '%'; kinds gold '*'; kinds pick ','; kinds bottle '$+'; kinds hole ' '
kinds ring '='; kinds jelly '^'; kinds cross '#'; kinds armour '()'; kinds weapon '[]'
kinds whistle '?'; kinds food ':;'; kinds wand '/\'; kinds batteries '<>'; kinds patch "\"'"
kinds papyrus '&'; kinds hand 'CHJT'; kinds beast 'DEFGIKLMNOPQRSUVWXYZ'
kinds bundle '023456789{}'; kinds nothing '!-.'; kinds machine '1AB'; kinds ghost '@'
# junk: the message, and whether a new line follows it
JUNK=() JUNKLN=()
junk() {
    # Arguments: 1 - code, 2 - 1 when a new line follows, 3 - message
    KIND[$1]=junk JUNKLN[$1]=$2 JUNK[$1]=$3
}
junk 96 1 'МЫШЕЛОТ (В СОБСТВЕННОМ СОКУ)'
junk 98 1 'НАДПИСЬ "ЗДЕСЬ БЫЛ ВАСЯ"(ЗДЕСЬ ВАСЯ И ОСТАЛСЯ)'
junk 99 0 'ГРУДА КАМНЕЙ.'
junk 100 1 'МЕТЛА БАБЫ ЯГИ (СЛОМАНА)'
junk 101 0 'ЧЕРЕП.'
junk 102 1 'ПОЛУИСТЛЕВШИЙ СКЕЛЕТ'
junk 103 1 'СГОРЕВШАЯ ПЛАТА ПРОЦЕССОРА M2'
junk 104 1 'КУСОЧЕК НОЕВА КОВЧЕГА'
junk 105 1 'ЗАПИСКА:" АВТОРЫ ЖЕЛАЮТ ВАМ ВЕРНУТЬСЯ ЖИВЫМ..."'
junk 106 0 'ЧЕРНЫЙ ЯЩИК.'
junk 107 1 'ЛУЖА МАШИНHОГО МАСЛА'
junk 108 1 'ДИСТРИБУТ ОС "HOLOGRAPHYX V07" ДЛЯ ЭВМ PDP-12'
junk 109 0 'ДОХЛАЯ КРЫСА.'
junk 110 0 'ЗУДА.'
junk 111 0 'ПУСТЫШКА.'
junk 112 0 'КУЧА СЕПУЛЕК.'
junk 113 1 'ОСТАНКИ ПРЕДЫДУЩЕГО ПУТЕШЕСТ...'
junk 114 1 'НАДПИСЬ "ЗДЕСЬ ВЫ И ОСТАНЕТЕСЬ!"'
junk 115 1 $'УКАЗАТЕЛЬ:\t"КАК, ВЫ ЕЩЕ ЖИВЫ? ==> 158 М."'
junk 116 1 'ЗАЧИТАННЫЙ ЖУРНАЛ "ИЛЕКТРОНИКС ЭНД УАЙРЛЕСС УОРЛД(РАДИО)"'
junk 117 1 'ЖУРНАЛ "JUZHNYE DEWOCHKY" ЗА 21 АПРЕЛЯ 1989 ГОДА'
junk 118 0 'АРТЕФАКТ.'
junk 119 1 'НАДПИСЬ "ЗДЕСЬ-ТО МЫ ЕГО И С"ЕЛИ"'
junk 120 1 'НАДПИСЬ "ПРИВЕТ СИВОМУ"'
junk 121 1 'ЧТО-ТО ОЧЕНЬ МЕРЗКОЕ'
junk 122 0 'СЛЕДЫ ПИКНИКА.'
junk 124 1 'ОСЦИЛЛОГРАФ "ИО-4Б"'
junk 126 0 'ЧЕРТ-ТЕ ЧТО.'

LABELS=$'\r\n\t\t\t\t\t\t\t\t РЕЙТИНГ\r\n\t\t\t\t\t\t\t\t ЭНЕРГИЯ\r\n\t\t\t\t\t\t\t\t ОРУЖИЕ\r\n\t\t\t\t\t\t\t\t ЗАЩИТА\r\n\t\t\t\t\t\t\t\t В БАНКЕ\r\n\r\n\t\t\t\t\t\t\t\t ВРЕДНОСТЬ\r\n\r\n\t\t\t\t\t\t\t\t  РЮКЗАК:'
HELP1=$'\r\nЛАДНО, Я КОЕ-ЧТО ПОДСКАЖУ. ИТАК: ЗДЕСЬ ТВОРИТСЯ ЧЕРТ ЗНАЕТ ЧТО,\r\nНО НА ВОСЬМОМ УРОВНЕ ЛЕЖИТ ЗОЛОТОЙ ШАР. ТОЛЬКО ДОСТАВ ЕГО, ВЫ\r\nСМОЖЕТЕ ВЫЙТИ ИЗ ПОДЗЕМЕЛЬЯ,ПРИДЯ НА ТО ЖЕ МЕСТО, ОТКУДА ВЫ ВЫШЛИ\r\nВНАЧАЛЕ. СВОИМ ГЛАЗАМ НЕ ВСЕГДА СТОИТ ДОВЕРЯТЬ!\r\n ВЫ МОЖЕТЕ ИСПОЛЬЗОВАТЬ КОМАНДЫ:\r\nA - КУПИТЬ (НА ЗОЛОТО)\r\nB - ЗАМЕНИТЬ БАТАРЕИ\r\nD - ВЫБРОСИТЬ ПРЕДМЕТ\r\nE - ПОЕСТЬ\r\nF - ПРИГОТОВИТЬСЯ К СРАЖЕНИЮ\r\nH - HELP (ЭТОТ ТЕКСТ)\r\nI - НАДЕТЬ КОЛЬЦО\r\nJ - ОБНОВИТЬ ЭКРАН\r\nK - СЛОМАТЬ СТЕНКУ (КИРКОЙ)\r\nL - ВКЛЮЧИТЬ ФОНАРЬ\r\nM - ПРИГОТОВИТЬ ОРУЖИЕ\r\nN - КЛАВИША "ИДЕТ НАЧАЛЬНИК" (ОТБОЙ ТРЕВОГИ - "P")\r\nO - ВЫКЛЮЧИТЬ ФОНАРЬ\r\nP - НАДЕТЬ ДОСПЕХИ\r\nQ - ПИТЬ\r\nR - ЧИТАТЬ ПАПИРУС\r\nS - СВИСТНУТЬ\r\nT - ВЗЯТЬ ПРЕДМЕТ, НА КОТОРОМ СТОИШЬ\r\nU - ВЫЗВАТЬ ДЖИННА (ТОЛЬКО В БЕЗНАДЕЖНОМ СЛУЧАЕ!)...\tДАЛЬШЕ? '
HELP2=$'\r\nV - СНЯТЬ КОЛЬЦО\r\nW - ВЗМАХНУТЬ ВОЛШЕБНОЙ ПАЛОЧКОЙ\r\nX - ЗАКОНЧИТЬ\r\nY - ЗАЖАРИТЬ УБЕГАЮЩЕГО ЗВЕРЯ\r\nZ - ПЕРЕВЕСТИ ДЕНЬГИ В БАНК НА СЧЕТ ПЕЩЕРЫ.\r\n/ - ПЕРЕЛОЖИТЬ ВЕЩИ В РЮКЗАКЕ\r\n   П Е Р Е Д В И Ж Е Н И Е:\r\n\r\n\t7 8 9\r\n\t4   6 \t- ДВИЖЕНИЕ ПО УРОВНЮ\r\n\t1 2 3\r\n5 - ВНИЗ ПО ЛЕСТНИЦЕ\r\n. - ВВЕРХ ПО ЛЕСТНИЦЕ\r\n0 - ОТДЫХАТЬ.\r\n\r\nИСПОЛЬЗОВАТЬ МОЖНО ЛИШЬ ВЕЩИ, ЛЕЖАЩИЕ В РЮКЗАКЕ.\r\nПРИМЕЧАНИЕ:\r\n\tВОЛШЕБНАЯ КИРКА ВЫНЕСЕТ ВАС ИЗ "КОМАРИНОЙ ПЛЕШИ" ПРИ УДАРЕ ЕЙ ВНИЗ.\r\n\r\nНУ, ЧТО, ПОЙДЕМ ДАЛЬШЕ?'
GENIE=$'ЧТО, ВЛИП? ЛАДНО, ПОПРОБУЮ ТЕБЯ ПЕРЕНЕСТИ \r\nОТСЮДА. ТОЛЬКО ДОРОГОВАТО ЭТО ВСТАНЕТ...\r\nТЫ ГОТОВ? '
NOPE=' Н Е Л Ь З Я ! ! !'
CURSED='НА ЭТОЙ ШТУКЕ ЗАКЛЯТИЕ'
TITLE=' ██ Б Р О Д Я Г А ██       ' # the blocks are code 177
ASK='ЗАГАДАЙТЕ ЧИСЛО. МОЖЕТ БЫТЬ, ОНО ВАМ ПРИГОДИТСЯ... ТАМ... '
BADINT='BАД ИНТЕГЕР' # the Pascal runtime's "Bad integer", its small letters shown as KOI-7's capital Cyrillic

# -e: the English of every Russian text above and below, by the Russian text (msg looks it up); tools/encheck.py
# checks that every text has its English and that it fits where the Russian stood
declare -A EN=(
    [$'BАД ИНТЕГЕР']=$'Bad integer'
    [$'МЫШЕЛОТ (В СОБСТВЕННОМ СОКУ)']=$'A MOUSALOT (IN ITS OWN JUICE)'
    [$'НАДПИСЬ "ЗДЕСЬ БЫЛ ВАСЯ"(ЗДЕСЬ ВАСЯ И ОСТАЛСЯ)']=$'AN INSCRIPTION "VASYA WAS HERE"(AND HERE VASYA STAYED)'
    [$'ГРУДА КАМНЕЙ.']=$'A PILE OF STONES.'
    [$'МЕТЛА БАБЫ ЯГИ (СЛОМАНА)']=$'BABA YAGA\'S BROOM (BROKEN)'
    [$'ЧЕРЕП.']=$'A SKULL.'
    [$'ПОЛУИСТЛЕВШИЙ СКЕЛЕТ']=$'A HALF-DECAYED SKELETON'
    [$'СГОРЕВШАЯ ПЛАТА ПРОЦЕССОРА M2']=$'A BURNT-OUT M2 PROCESSOR BOARD'
    [$'КУСОЧЕК НОЕВА КОВЧЕГА']=$'A BIT OF NOAH\'S ARK'
    [$'ЗАПИСКА:" АВТОРЫ ЖЕЛАЮТ ВАМ ВЕРНУТЬСЯ ЖИВЫМ..."']=$'A NOTE:" THE AUTHORS WISH YOU TO RETURN ALIVE..."'
    [$'ЧЕРНЫЙ ЯЩИК.']=$'A BLACK BOX.'
    [$'ЛУЖА МАШИНHОГО МАСЛА']=$'A PUDDLE OF MACHINE OIL'
    [$'ДИСТРИБУТ ОС "HOLOGRAPHYX V07" ДЛЯ ЭВМ PDP-12']=$'AN OS "HOLOGRAPHYX V07" DISTRIBUTION FOR A PDP-12'
    [$'ДОХЛАЯ КРЫСА.']=$'A DEAD RAT.'
    [$'ЗУДА.']=$'AN ITCHER.'
    [$'ПУСТЫШКА.']=$'AN EMPTY.'
    [$'КУЧА СЕПУЛЕК.']=$'A HEAP OF SEPULKAS.'
    [$'ОСТАНКИ ПРЕДЫДУЩЕГО ПУТЕШЕСТ...']=$'THE REMAINS OF THE PREVIOUS TRAVE...'
    [$'НАДПИСЬ "ЗДЕСЬ ВЫ И ОСТАНЕТЕСЬ!"']=$'AN INSCRIPTION "HERE YOU WILL STAY!"'
    [$'УКАЗАТЕЛЬ:\t"КАК, ВЫ ЕЩЕ ЖИВЫ? ==> 158 М."']=$'A SIGNPOST:\t"WHAT, STILL ALIVE? ==> 158 M."'
    [$'ЗАЧИТАННЫЙ ЖУРНАЛ "ИЛЕКТРОНИКС ЭНД УАЙРЛЕСС УОРЛД(РАДИО)"']=$'A WELL-THUMBED MAGAZINE "ILEKTRONIKS END UAIRLESS UORLD(RADIO)"'
    [$'ЖУРНАЛ "JUZHNYE DEWOCHKY" ЗА 21 АПРЕЛЯ 1989 ГОДА']=$'THE MAGAZINE "JUZHNYE DEWOCHKY" OF 21 APRIL 1989'
    [$'АРТЕФАКТ.']=$'AN ARTIFACT.'
    [$'НАДПИСЬ "ЗДЕСЬ-ТО МЫ ЕГО И С"ЕЛИ"']=$'AN INSCRIPTION "THIS IS WHERE WE ATE HIM"'
    [$'НАДПИСЬ "ПРИВЕТ СИВОМУ"']=$'AN INSCRIPTION "HI TO GREYHEAD"'
    [$'ЧТО-ТО ОЧЕНЬ МЕРЗКОЕ']=$'SOMETHING VERY NASTY'
    [$'СЛЕДЫ ПИКНИКА.']=$'TRACES OF A PICNIC.'
    [$'ОСЦИЛЛОГРАФ "ИО-4Б"']=$'AN OSCILLOSCOPE "IO-4B"'
    [$'ЧЕРТ-ТЕ ЧТО.']=$'DEVIL KNOWS WHAT.'
    [$'\r\n\t\t\t\t\t\t\t\t РЕЙТИНГ\r\n\t\t\t\t\t\t\t\t ЭНЕРГИЯ\r\n\t\t\t\t\t\t\t\t ОРУЖИЕ\r\n\t\t\t\t\t\t\t\t ЗАЩИТА\r\n\t\t\t\t\t\t\t\t В БАНКЕ\r\n\r\n\t\t\t\t\t\t\t\t ВРЕДНОСТЬ\r\n\r\n\t\t\t\t\t\t\t\t  РЮКЗАК:']=$'\r\n\t\t\t\t\t\t\t\t RATING\r\n\t\t\t\t\t\t\t\t ENERGY\r\n\t\t\t\t\t\t\t\t WEAPON\r\n\t\t\t\t\t\t\t\t DEFENCE\r\n\t\t\t\t\t\t\t\t IN BANK\r\n\r\n\t\t\t\t\t\t\t\t HAZARD\r\n\r\n\t\t\t\t\t\t\t\t  BACKPACK:'
    [$'\r\nЛАДНО, Я КОЕ-ЧТО ПОДСКАЖУ. ИТАК: ЗДЕСЬ ТВОРИТСЯ ЧЕРТ ЗНАЕТ ЧТО,\r\nНО НА ВОСЬМОМ УРОВНЕ ЛЕЖИТ ЗОЛОТОЙ ШАР. ТОЛЬКО ДОСТАВ ЕГО, ВЫ\r\nСМОЖЕТЕ ВЫЙТИ ИЗ ПОДЗЕМЕЛЬЯ,ПРИДЯ НА ТО ЖЕ МЕСТО, ОТКУДА ВЫ ВЫШЛИ\r\nВНАЧАЛЕ. СВОИМ ГЛАЗАМ НЕ ВСЕГДА СТОИТ ДОВЕРЯТЬ!\r\n ВЫ МОЖЕТЕ ИСПОЛЬЗОВАТЬ КОМАНДЫ:\r\nA - КУПИТЬ (НА ЗОЛОТО)\r\nB - ЗАМЕНИТЬ БАТАРЕИ\r\nD - ВЫБРОСИТЬ ПРЕДМЕТ\r\nE - ПОЕСТЬ\r\nF - ПРИГОТОВИТЬСЯ К СРАЖЕНИЮ\r\nH - HELP (ЭТОТ ТЕКСТ)\r\nI - НАДЕТЬ КОЛЬЦО\r\nJ - ОБНОВИТЬ ЭКРАН\r\nK - СЛОМАТЬ СТЕНКУ (КИРКОЙ)\r\nL - ВКЛЮЧИТЬ ФОНАРЬ\r\nM - ПРИГОТОВИТЬ ОРУЖИЕ\r\nN - КЛАВИША "ИДЕТ НАЧАЛЬНИК" (ОТБОЙ ТРЕВОГИ - "P")\r\nO - ВЫКЛЮЧИТЬ ФОНАРЬ\r\nP - НАДЕТЬ ДОСПЕХИ\r\nQ - ПИТЬ\r\nR - ЧИТАТЬ ПАПИРУС\r\nS - СВИСТНУТЬ\r\nT - ВЗЯТЬ ПРЕДМЕТ, НА КОТОРОМ СТОИШЬ\r\nU - ВЫЗВАТЬ ДЖИННА (ТОЛЬКО В БЕЗНАДЕЖНОМ СЛУЧАЕ!)...\tДАЛЬШЕ? ']=$'\r\nALL RIGHT, I WILL GIVE YOU A HINT. SO: THE DEVIL KNOWS WHAT GOES ON HERE,\r\nBUT ON THE EIGHTH LEVEL LIES THE GOLDEN SPHERE. ONLY WHEN YOU HAVE IT\r\nCAN YOU LEAVE THE DUNGEON,BY COMING TO THE SAME PLACE YOU SET OUT FROM\r\nAT THE START. YOUR OWN EYES ARE NOT ALWAYS TO BE TRUSTED!\r\n YOU CAN USE THE COMMANDS:\r\nA - BUY (FOR GOLD)\r\nB - CHANGE THE BATTERIES\r\nD - THROW AN ITEM AWAY\r\nE - EAT\r\nF - GET READY TO FIGHT\r\nH - HELP (THIS TEXT)\r\nI - PUT ON A RING\r\nJ - REFRESH THE SCREEN\r\nK - BREAK A WALL (WITH A PICK)\r\nL - TURN THE LANTERN ON\r\nM - GET A WEAPON READY\r\nN - THE "BOSS IS COMING" KEY (ALL CLEAR - "P")\r\nO - TURN THE LANTERN OFF\r\nP - PUT ON ARMOUR\r\nQ - DRINK\r\nR - READ A PAPYRUS\r\nS - WHISTLE\r\nT - TAKE THE ITEM YOU ARE STANDING ON\r\nU - CALL THE GENIE (ONLY IN A HOPELESS CASE!)...\tNEXT? '
    [$'\r\nV - СНЯТЬ КОЛЬЦО\r\nW - ВЗМАХНУТЬ ВОЛШЕБНОЙ ПАЛОЧКОЙ\r\nX - ЗАКОНЧИТЬ\r\nY - ЗАЖАРИТЬ УБЕГАЮЩЕГО ЗВЕРЯ\r\nZ - ПЕРЕВЕСТИ ДЕНЬГИ В БАНК НА СЧЕТ ПЕЩЕРЫ.\r\n/ - ПЕРЕЛОЖИТЬ ВЕЩИ В РЮКЗАКЕ\r\n   П Е Р Е Д В И Ж Е Н И Е:\r\n\r\n\t7 8 9\r\n\t4   6 \t- ДВИЖЕНИЕ ПО УРОВНЮ\r\n\t1 2 3\r\n5 - ВНИЗ ПО ЛЕСТНИЦЕ\r\n. - ВВЕРХ ПО ЛЕСТНИЦЕ\r\n0 - ОТДЫХАТЬ.\r\n\r\nИСПОЛЬЗОВАТЬ МОЖНО ЛИШЬ ВЕЩИ, ЛЕЖАЩИЕ В РЮКЗАКЕ.\r\nПРИМЕЧАНИЕ:\r\n\tВОЛШЕБНАЯ КИРКА ВЫНЕСЕТ ВАС ИЗ "КОМАРИНОЙ ПЛЕШИ" ПРИ УДАРЕ ЕЙ ВНИЗ.\r\n\r\nНУ, ЧТО, ПОЙДЕМ ДАЛЬШЕ?']=$'\r\nV - TAKE OFF A RING\r\nW - WAVE A MAGIC WAND\r\nX - FINISH\r\nY - ROAST A FLEEING BEAST\r\nZ - TRANSFER MONEY TO THE BANK, TO THE CAVE ACCOUNT.\r\n/ - REARRANGE THE BACKPACK\r\n   M O V E M E N T:\r\n\r\n\t7 8 9\r\n\t4   6 \t- MOVING ABOUT THE LEVEL\r\n\t1 2 3\r\n5 - DOWN A LADDER\r\n. - UP A LADDER\r\n0 - REST.\r\n\r\nONLY THE THINGS IN THE BACKPACK CAN BE USED.\r\nNOTE:\r\n\tA MAGIC PICK, STRUCK DOWNWARDS, WILL GET YOU OUT OF "MOSQUITO MANGE".\r\n\r\nWELL THEN, SHALL WE GO ON?'
    [$'ЧТО, ВЛИП? ЛАДНО, ПОПРОБУЮ ТЕБЯ ПЕРЕНЕСТИ \r\nОТСЮДА. ТОЛЬКО ДОРОГОВАТО ЭТО ВСТАНЕТ...\r\nТЫ ГОТОВ? ']=$'WHAT, IN A FIX? ALL RIGHT, I\'LL TRY TO CARRY YOU \r\nOUT OF HERE. ONLY IT WILL COST YOU DEARLY...\r\nARE YOU READY? '
    [$' Н Е Л Ь З Я ! ! !']=$' C A N \' T ! ! !'
    [$'НА ЭТОЙ ШТУКЕ ЗАКЛЯТИЕ']=$'THERE IS A SPELL ON THIS THING'
    [$' ██ Б Р О Д Я Г А ██       ']=$' ██ S T A L K ██       '
    [$'ЗАГАДАЙТЕ ЧИСЛО. МОЖЕТ БЫТЬ, ОНО ВАМ ПРИГОДИТСЯ... ТАМ... ']=$'THINK OF A NUMBER. MAYBE IT WILL COME IN HANDY... THERE... '
    [$'   ДЛЯ ПОДСКАЗКИ НАЖИМАЙТЕ "H" ']=$'   FOR A HINT PRESS "H" '
    [$'\r\t\tТЕМНЫЙ  КОРИДОР ...     ']=$'\r\t\tDARK  CORRIDOR ...     '
    [$'\r\t\tС К Е Л Е Т Ы . . .   ']=$'\r\t\tS K E L E T O N S . . .   '
    [$'\r\tА-А-А-А-А-А-А-А-А-А-А-А-А . . . . . . .']=$'\r\tA-A-A-A-A-A-A-A-A-A-A-A-A . . . . . . .'
    [$'ПРОГНИВШИЙ ПОЛ ПРОВАЛИЛСЯ...']=$'THE ROTTEN FLOOR GAVE WAY...'
    [$'\tПОДЗЕМЕЛЬЕ ']=$'\tDUNGEON    '
    [$'ЛЕСТНИЦА.']=$'A LADDER.'
    [$'ЗОЛОТО.']=$'GOLD.'
    [$'ЗОЛОТОЙ ШАР!!!']=$'THE GOLDEN SPHERE!!!'
    [$'ВОЛШЕБНАЯ КИРКА.']=$'A MAGIC PICK.'
    [$'ПУЗЫРЕК С НАДПИСЬЮ "DRINK ME!"']=$'A LITTLE BOTTLE LABELLED "DRINK ME!"'
    [$'ЧЕРНАЯ ДЫРА']=$'A BLACK HOLE'
    [$'ОЙ, КАК БОЛЬНО!...']=$'OUCH, IT HURTS!...'
    [$'КОЛЬЦО.']=$'A RING.'
    [$'ВЕДЬМИН СТУДЕНЬ!']=$'WITCHES\' JELLY!'
    [$'ДОСПЕХИ.']=$'ARMOUR.'
    [$'ОРУЖИЕ.']=$'A WEAPON.'
    [$'СВИСТОК.']=$'A WHISTLE.'
    [$'ЕДА!!!']=$'FOOD!!!'
    [$'"ВП".']=$'"MW".'
    [$'БАТАРЕИ.']=$'BATTERIES.'
    [$'КОМАРИНАЯ ПЛЕШЬ']=$'MOSQUITO MANGE'
    [$'ПАПИРУС.']=$'A PAPYRUS.'
    [$'ХОЛОДНАЯ, СКОЛЬЗКАЯ РУКА СХВАТИЛА ВАС ЗА ГОРЛО...']=$'A COLD, SLIPPERY HAND HAS GRABBED YOU BY THE THROAT...'
    [$'НЕДУРСТВЕННО!']=$'NOT HALF BAD!'
    [$'ТЬФУ...']=$'UGH...'
    [$'СВЕРТОК. С"ЕДИМ?']=$'A PARCEL. SHALL WE EAT IT?'
    [$'БРОДЯЧИЙ ТОРГОВЫЙ АВТОМАТ']=$'A WANDERING VENDING MACHINE'
    [$'ПРИЗРАК.']=$'A GHOST.'
    [$'МЕШОК С НАДПИСЬЮ "TAKE ME!"']=$'A BAG LABELLED "TAKE ME!"'
    [$'НУ, СЕЙЧАС ОН ВАМ ПОКАЖЕТ...']=$'WELL, NOW HE WILL SHOW YOU...'
    [$'ЗАЩИЩАЙТЕСЬ ЖЕ!!!']=$'DO DEFEND YOURSELF!!!'
    [$'ГОТОВ!']=$'DONE FOR!'
    [$'З В Е Р Ь !']=$'B E A S T !'
    [$' БЕЗ ЛЕСТНИЦЫ?']=$' WITHOUT A LADDER?'
    [$'ТАМ!']=$'THERE!'
    [$'ГДЕ ЗОЛОТО-ТО?']=$'WHERE\'S THE GOLD, THEN?'
    [$'СПАСИБО!']=$'THANK YOU!'
    [$'ЕДА ЮК!']=$'FOOD YOK!'
    [$'БЕРЕМ']=$'TAKING IT'
    [$'РЮКЗАК ПОЛОН']=$'THE BACKPACK IS FULL'
    [$'ДОСПЕХИ НАДЕТЫ']=$'ARMOUR PUT ON'
    [$'НЕТУ']=$'NONE'
    [$'ОРУЖИЕ ПРИГОТОВЛЕНО']=$'WEAPON AT THE READY'
    [$'НЕТУ!']=$'NONE!'
    [$'БАТАРЕИ ЗАМЕНЕНЫ']=$'BATTERIES CHANGED'
    [$'БАТАРЕЙ НЕТ']=$'NO BATTERIES'
    [$'ФОНАРЬ ВКЛЮЧЕН']=$'THE LANTERN IS ON'
    [$'БАТАРЕИ СЕЛИ.НАДО БЫЛО ЭКОНОМИТЬ ... ']=$'BATTERIES DEAD.SHOULD HAVE SAVED THEM ... '
    [$'ФОНАРЬ ВЫКЛЮЧЕН']=$'THE LANTERN IS OFF'
    [$'ПЕРЕСТРОЙКА В РЮКЗАКЕ']=$'PERESTROIKA IN THE BACKPACK'
    [$'У-Р-Р-Р-А-А ! ! !']=$'H-U-R-R-R-A-H ! ! !'
    [$'ЗАКОНЧИТЬ ИЗВОЛИТЕ? ']=$'WOULD YOU CARE TO FINISH? '
    [$'А ВЕДЬ ПРЕДУПРЕЖДАЛИ...']=$'AND YOU WERE WARNED...'
    [$'СИЛОВОЕ ПОЛЕ ВКЛЮЧЕНО!']=$'THE FORCE FIELD IS ON!'
    [$'КОЛЬЦА НЕТ']=$'NO RING'
    [$'ЧТО-ЧТО?']=$'WHAT, WHAT?'
    [$'ПИТЬ НЕЧЕГО']=$'NOTHING TO DRINK'
    [$'ЧУВСТВУЕТЕ ПРИЛИВ СИЛ?']=$'FEEL A SURGE OF STRENGTH?'
    [$'ТРЕЗВОСТЬ-НОРМА НАШЕЙ ЖИЗНИ !']=$'SOBRIETY-THE NORM OF OUR LIFE !'
    [$'ЧТО ВЫБРОСИТЬ? ']=$'WHAT TO THROW AWAY? '
    [$'ОДНАКО, СВИСТОК НУЖЕН']=$'HOWEVER, A WHISTLE IS NEEDED'
    [$'Б А М - М - М ! ! !']=$'B A M - M - M ! ! !'
    [$'УНИЧТОЖЕНИЕ ЗВЕРЯ']=$'DESTRUCTION OF THE BEAST'
    [$'МАХАТЬ-ТО НЕЧЕМ !']=$'NOTHING TO WAVE, THOUGH !'
    [$'ВЫПУСТИЛИ ДО ГОСПРИЕМКИ...']=$'RELEASED BEFORE STATE ACCEPTANCE...'
    [$'"ДА БУДЕТ СВЕТ..."']=$'"LET THERE BE LIGHT..."'
    [$'ПОКА ВЫ ЛЕТЕЛИ СКВОЗЬ ЭТАЖИ, "ВП" ПОТЕРЯЛАСЬ']=$'WHILE YOU FLEW THROUGH THE FLOORS, THE "MW" GOT LOST'
    [$'ПРЕВРАЩЕНИЕ ДОГОНЯЮЩЕГО ЗВЕРЯ']=$'TRANSFORMATION OF THE CHASING BEAST'
    [$'А ЧИТАТЬ-ТО И НЕЧЕГО']=$'BUT THERE IS NOTHING TO READ'
    [$'"APCHXYZZYURR!!!"... ЗАКЛЯТИЕ СНЯТО']=$'"APCHXYZZYURR!!!"... THE SPELL IS BROKEN'
    [$'НАДПИСЬ ГЛАСИТ: "САМ ДУРАК"']=$'IT SAYS: "YOU\'RE A FOOL YOURSELF"'
    [$'ЛЕСТНИЦА -']=$'A LADDER -'
    [$'ЗОЛОТОЙ ШАР УКРАДЕН!']=$'THE GOLDEN SPHERE IS STOLEN!'
    [$'ЗОЛОТОЙ ШАР - 8']=$'THE GOLDEN SPHERE - 8'
    [$'ПОДОЙДИ БЛИЖЕ К АВТОМАТУ!']=$'COME CLOSER TO THE MACHINE!'
    [$'ЧЕГО ИЗВОЛИТЕ?']=$'WHAT IS YOUR PLEASURE?'
    [$'\rП О Л У Ч И Т Е !']=$'\rH E R E   Y O U   A R E !'
    [$'ПОДАЮ ТОЛЬКО ПО ПЯТНИЦАМ!']=$'I GIVE ALMS ONLY ON FRIDAYS!'
    [$'А СТЕНКУ ВЫ БУДЕТЕ ЛБОМ ПРОШИБАТЬ...']=$'WILL YOU BREAK THE WALL WITH YOUR HEAD...'
    [$'НАПРАВЛЕНИЕ? ']=$'DIRECTION? '
    [$'КУСОК СВОДА ОБРУШИЛСЯ И РАСКОЛОЛСЯ О ВАШУ ГЛУПУЮ ГОЛОВУ']=$'A PIECE OF THE VAULT FELL AND SHATTERED ON YOUR STUPID HEAD'
    [$'НУ, ЧЕГО РАЗМАХАЛСЯ?']=$'WELL, WHY ALL THE SWINGING?'
    [$'ДЖИНН В ОТГУЛЕ']=$'THE GENIE HAS A DAY OFF'
    [$'СИЛЫ НА ИСХОДЕ']=$'STRENGTH RUNNING OUT'
    [$'ФОНАРЬ ГАСНЕТ']=$'LANTERN GOING OUT'
    [$'ОТДОХНУТЬ-БЫ']=$'COULD DO WITH A REST'
    [$'\tВОТ ВЫ И СТАЛИ']=$'\tSO YOU HAVE BECOME THE'
    [$'-ОЙ ЖЕРТВОЙ ЭТОГО ПОДЗЕМЕЛЬЯ.']=$' VICTIM OF THIS DUNGEON.'
    [$'КАК, ВЫ ВЕРНУЛИСЬ?! НУ И НУ !!!\r\nА ДАЛЬШЕ ПОЙДЕТЕ?']=$'WHAT, YOU ARE BACK?! WELL, WELL !!!\r\nWILL YOU GO ON?'
    [$'А РАСПЛАЧИВАТЬСЯ КТО БУДЕТ?']=$'AND WHO IS GOING TO PAY?'
    [$'ВАШ СЧЕТ -']=$'YOUR SCORE -'
    [$'*** (C)УЛЬЯНОВСК УЛПИ "ГОЛОГРАФИЯ"***']=$'*** (C)ULYANOVSK ULPI "HOLOGRAPHY"***'
)

# the game's state, names as in STALK-RULES.md
declare -ai MAPC=() ATTR=()  # character and attribute of every cell, index level * 512 + (row - 1) * 32 + column - 1
declare -ai BP=() BPA=()     # backpack slots 1-6: character, attribute
declare -ai CH=() CHA=() CHR=() CHC=() # chasers 1-4: letter, attribute, row, column
declare -i GAME=1 WEIGHT=0 LEVEL=0 NR=0 NC=0 ROW=0 COL=0 I=0 J=0 T22=0 T24=0
declare -i FATIGUE=0 HARM=0 BATT=0 OLDROW=0 OLDCOL=0 DRUNK=0 SEEDHI=0 SEEDLO=0
declare -i BALL=0 LANTERN=0 FIGHT=0 FIELD=0 TMP52=0 KEY=0 UNDER=0 OLDUNDER=0 DIRTY=0
declare -i RATING=0 ENERGY=0 WEAPON=0 ARMOUR=0 BANK=0
declare -i PI=0 NI=0         # cells the original points to: the player's and the neighbour's (they can be stale)
declare -i at_row=0 at_col=0 # where your @ is on the screen (row 0: nowhere)
STATS=(none RATING ENERGY WEAPON ARMOUR BANK)
declare -i END=0 GAMEOVER=1 NEXTDUNGEON=2 # how a turn ended
declare -i R=0 C=0           # results of rnd and cut24
declare -i turns=0
screen=title # title, number, game, help or boss: what to redraw after ctrl-z and fg
keys_queue=()
numline=''   # the number as it is being typed
numtext=''   # the lines of it typed before, each with its line end
declare -i NUMVAL=0 NUMBAD=0
declare -i NOW=0 GEN_T0=0
# when the original (at about 500000 instructions a second, a DVK) showed the messages of
# the dungeon generation, in microseconds after it got the number: the skeletons take
# longer in each next dungeon
declare -i T_HINT=300000 T_CORRIDOR=700000 T_SKELETONS=1400000 T_SKELETON_PASS=400000 T_SCREEN=100000

# ---------------------------------------------------------------- output

# screen_buffer accumulates the output, it is printed when a key is awaited
screen_buffer=''
puts() {
    screen_buffer+=$1
}

flush_screen() {
    printf '%s' "$screen_buffer"
    screen_buffer=''
}

# the cursor to a map place: column c of the map is screen column 2c (VT52 ESC Y in the original)
at() {
    # Arguments: 1 - row, 2 - column
    local -i r=$(($1)) c=$(($2 * 2)) # (evaluated first: the caller's r and c may be meant)
    ((r < 0 && (r = 0), r > 23 && (r = 23), c < 0 && (c = 0), c > 79 && (c = 79)))
    puts $'\e['"$((r + 1));$((c + 1))H"
}

putc() {
    # Arguments: 1 - code, 2 - field width (optional)
    ((${2:-0} > 1)) && printf -v screen_buffer '%s%*s' "$screen_buffer" $(($2 - 1)) ''
    screen_buffer+=${DISP[$1 & 127]:-}
}

write_int() {
    # Arguments: 1 - value, 2 - field width (0 is the Pascal default, 13)
    local s
    printf -v s '%*d' $(($2 ? $2 : 13)) $(($1))
    screen_buffer+=$s
}

msg() {
    # Arguments: 1 - text (with -e its English), 2 - 1 when a new line follows (optional)
    if [[ $english == true && -n $1 ]]; then
        screen_buffer+=${EN["$1"]-$1}
    else
        screen_buffer+=$1
    fi
    ((${2:-0})) && screen_buffer+=$'\r\n'
}

beep() {
    puts $'\a'
}

clear_screen() {
    puts $'\e[H\e[J'
}

clear_messages() {
    at 16 0
    puts $'\n\e[K\n\e[K\n\e[K\n\e[K\n\e[K\n\e[K\n\e[K'
    at 17 0
}

hide_cursor() {
    printf '\e[?25l'
}

show_cursor() {
    printf '\e[?25h'
}

# ---------------------------------------------------------------- time

# from https://blog.dhampir.no/content/sleeping-without-a-subprocess-in-bash-and-how-to-sleep-forever
snore() {
    local IFS
    [[ -n "${_snore_fd:-}" ]] || { exec {_snore_fd}<> <(:); } 2>/dev/null ||
    {
        # workaround for MacOS and similar systems
        local fifo
        fifo=$(mktemp -u)
        mkfifo -m 700 "$fifo"
        exec {_snore_fd}<>"$fifo"
        rm "$fifo"
    }
    read ${1:+-t "$1"} -u $_snore_fd || :
}

# the time in microseconds into NOW (0 without EPOCHREALTIME, bash 4)
now_us() {
    local t=${EPOCHREALTIME:-0}
    NOW=${t/[.,]/}
}

# sleeps until the time given in microseconds (NOW is then that time)
wait_until() {
    # Arguments: 1 - time
    local t
    local -i d
    now_us
    ((NOW == 0)) && return # no clock: no pause
    ((d = $1 - NOW))
    ((d > 0)) || return
    printf -v t "%d.%06d" $((d / 1000000)) $((d % 1000000))
    snore $t
}

# ---------------------------------------------------------------- keys

# reads a key into KEY, as the game got it: capital Latin letters, Enter as CR LF
getkey() {
    # Arguments: 1 - "item" when a thing is named (D, A): Cyrillic letters are then KOI-7 codes 140-177
    local k s
    flush_screen
    if ((${#keys_queue[@]})); then
        KEY=${keys_queue[0]}
        keys_queue=("${keys_queue[@]:1}")
        return
    fi
    until IFS= read -r -n1 -d '' k; do :; done
    case $k in
        $'\e')
            s=''
            while IFS= read -r -n1 -d '' -t 0.02 k; do
                s+=$k
                [[ $s == [\[O] || $s == '['[0-9] ]] || break
            done
            case $s in
                '[A'|OA) k=8 ;; '[B'|OB) k=2 ;; '[C'|OC) k=6 ;; '[D'|OD) k=4 ;;
                '[H'|OH|'[1~'|'[7~') k=7 ;; '[F'|OF|'[4~'|'[8~') k=1 ;;
                '[5~') k=9 ;; '[6~') k=3 ;; '[E'|OE|'[G'|Ou) k=5 ;;
                '') k=$'\e' ;;
                *) getkey; return ;;
            esac ;;
        $'\n'|$'\r')
            KEY=13
            keys_queue=(10)
            return ;;
    esac
    if [[ ${1:-} == item && -n ${KOI[${k^^}]:-} ]]; then
        KEY=${KOI[${k^^}]}
        return
    fi
    if [[ ${1:-} == item ]] && $english; then # 140-176 typed as they are shown
        printf -v KEY %d "'$k"
        ((KEY >= 96 && KEY <= 126)) && return
    fi
    # a Russian layout: the Latin key at the same place
    local ru='ЙЦУКЕНГШЩЗХЪФЫВАПРОЛДЖЭЯЧСМИТЬБЮйцукенгшщзхъфывапролджэячсмитьбю'
    local en='QWERTYUIOP[]ASDFGHJKL;'"'"'ZXCVBNM,.QWERTYUIOP[]ASDFGHJKL;'"'"'ZXCVBNM,.'
    [[ $k == [ёЁ] ]] && k='`'
    if [[ $ru == *"$k"* ]]; then
        s=${ru%%"$k"*}
        k=${en:${#s}:1}
    fi
    [[ $k == [a-z] ]] && k=${k^}
    printf -v KEY %d "'$k"
    ((KEY > 127 && (KEY = 0)))
}

# ---------------------------------------------------------------- random numbers

# cut24: v with only its 24 highest significant bits, into C (DEC floats keep 24 bits)
cut24() {
    # Arguments: 1 - value, not negative
    local -i v=$1 k=0
    ((v < 16777216)) && { C=v; return; }
    ((v >> 16 >= 16777216 && (k += 16)))
    ((v >> (k + 8) >= 16777216 && (k += 8)))
    ((v >> (k + 4) >= 16777216 && (k += 4)))
    ((v >> (k + 2) >= 16777216 && (k += 2)))
    ((v >> (k + 1) >= 16777216 && (k += 1)))
    ((k++, C = v >> k << k))
}

# rnd: the game's random number from a to b (both included, each half as likely as the others), into R
rnd() {
    # Arguments: 1 - a, 2 - b
    local -i x s
    if ((SEEDLO == 0)); then # the Pascal runtime's generator: RANDU
        ((SEEDHI = (SEEDHI + 1) & 65535, SEEDLO = 3))
    else
        ((x = ((SEEDHI << 16 | SEEDLO) * 65539) & 0x7fffffff, SEEDHI = x >> 16, SEEDLO = x & 65535))
    fi
    cut24 $((SEEDHI << 16 | SEEDLO))
    cut24 $((($2 - $1) * C))
    ((s = C + $1 * 2147483648))
    if ((s >= 0)); then
        cut24 $s
        ((R = (C + 1073741824) >> 31))
    else
        cut24 $((-s))
        ((R = -((C + 1073741824) >> 31)))
    fi
}

# ---------------------------------------------------------------- the map

# m: the character of a cell into C; outside the map the original read its other variables, 0 here
m() {
    # Arguments: 1 - level, 2 - row, 3 - column
    local -i i=$(($1 * 512 + $2 * 32 + $3 - 33))
    ((C = i >= 0 && i < CELLS ? MAPC[i] : 0))
}

# setm: the original wrote over its other variables outside the map, that is not done here
setm() {
    # Arguments: 1 - level, 2 - row, 3 - column, 4 - character
    local -i i=$(($1 * 512 + $2 * 32 + $3 - 33))
    ((i >= 0 && i < CELLS && (MAPC[i] = $4)))
}

a() {
    # Arguments: 1 - level, 2 - row, 3 - column; the attribute into C
    local -i i=$(($1 * 512 + $2 * 32 + $3 - 33))
    ((C = i >= 0 && i < CELLS ? ATTR[i] : 0))
}

seta() {
    # Arguments: 1 - level, 2 - row, 3 - column, 4 - attribute
    local -i i=$(($1 * 512 + $2 * 32 + $3 - 33))
    ((i >= 0 && i < CELLS && (ATTR[i] = $4 & 65535)))
}

point_player() {
    ((PI = LEVEL * 512 + ROW * 32 + COL - 33))
}

point_neighbour() {
    ((NI = LEVEL * 512 + NR * 32 + NC - 33))
}

# the cells pointed to: P for the player's, N for the neighbour's
pcell() { ((C = PI >= 0 && PI < CELLS ? MAPC[PI] : 0)); }
set_pcell() { ((PI >= 0 && PI < CELLS && (MAPC[PI] = $1))); }
ncell() { ((C = NI >= 0 && NI < CELLS ? MAPC[NI] : 0)); }
set_ncell() { ((NI >= 0 && NI < CELLS && (MAPC[NI] = $1))); }
pattr() { ((C = PI >= 0 && PI < CELLS ? ATTR[PI] : 0)); }
set_pattr() { ((PI >= 0 && PI < CELLS && (ATTR[PI] = $1 & 65535))); }
nattr() { ((C = NI >= 0 && NI < CELLS ? ATTR[NI] : 0)); }
set_nattr() { ((NI >= 0 && NI < CELLS && (ATTR[NI] = $1 & 65535))); }

# find: the first backpack slot holding character a or b (7 if none), into C
find() {
    # Arguments: 1 - a, 2 - b
    local -i i=1
    while ((i < 7 && BP[i] != $1 && BP[i] != $2)); do ((i++)); done
    ((C = i, DIRTY = 1))
}

# ---------------------------------------------------------------- the dungeon

place() {
    # Arguments: 1 - character
    rnd 2 15; ROW=R
    rnd 2 31; COL=R
    setm LEVEL ROW COL $1
    rnd 0 32767
    seta LEVEL ROW COL $((R & ~64))
}

new_dungeon() {
    local -i l r c i n
    now_us; GEN_T0=NOW
    clear_screen
    at 10 1
    flush_screen
    for ((LEVEL = 0; LEVEL < NLEV; LEVEL++)); do
        rnd 0 88; T22=R
        n=LEVEL*512
        for ((J = 1; J <= COLS; J++)); do MAPC[n + J - 1]=45; done
        for ((I = 2; I <= 15; I++)); do
            ((MAPC[n + (I - 1) * 32] = 33))
            for ((J = 2; J <= 31; J++)); do
                ((i = n + (I - 1) * 32 + J - 1, MAPC[i] = 46, ATTR[i] = T22))
            done
            ((MAPC[n + (I - 1) * 32 + 31] = 33))
        done
        for ((J = 1; J <= COLS; J++)); do MAPC[n + 480 + J - 1]=45; done
    done
    wait_until $((GEN_T0 + T_HINT))
    msg '   ДЛЯ ПОДСКАЗКИ НАЖИМАЙТЕ "H" ' 1
    flush_screen
    for ((LEVEL = 1; LEVEL < NLEV; LEVEL++)); do # horizontal walls
        rnd 2 7; I=R
        while ((I < 16)); do
            T22=2
            rnd 1 7; T24=R
            while ((T24 < 32)); do
                for ((J = T22; J <= T24; J++)); do setm LEVEL I J 45; done
                rnd 1 5; ((T22 = R + T24))
                rnd 3 10; ((T24 = R + T24))
            done
            rnd 0 7; ((I = R + I))
        done
    done
    wait_until $((GEN_T0 + T_CORRIDOR))
    msg $'\r\t\tТЕМНЫЙ  КОРИДОР ...     '
    flush_screen
    for ((LEVEL = 1; LEVEL < NLEV; LEVEL++)); do # vertical walls, # where they cross the others
        rnd 2 7; J=R
        while ((J < 32)); do
            T22=2
            rnd 1 7; T24=R
            while ((T24 < 16)); do
                for ((I = T22; I <= T24; I++)); do
                    m LEVEL I J
                    setm LEVEL I J $((C == 46 ? 33 : 35))
                done
                rnd 1 5; ((T22 = R + T24))
                rnd 2 7; ((T24 = R + T24))
            done
            rnd 2 5; ((J = R + J))
        done
    done
    wait_until $((GEN_T0 + T_SKELETONS))
    msg $'\r\t\tС К Е Л Е Т Ы . . .   '
    flush_screen
    for ((J = 1; J <= GAME; J++)); do # every character once a dungeon number
        for ((I = 32; I < 128; I++)); do
            rnd 0 8; LEVEL=R
            place I
        done
    done
    wait_until $((GEN_T0 + T_SKELETONS + GAME * T_SKELETON_PASS))
    msg $'\r\tА-А-А-А-А-А-А-А-А-А-А-А-А . . . . . . .'
    flush_screen
    for ((LEVEL = 0; LEVEL < NLEV; LEVEL++)); do
        place 94; place 42; place 37 # ^ * %
    done
    LEVEL=8
    place 37; place 44 # % ,
    if ((GAME == 1)); then
        BP=(0 93 40 60 46 46 46) # ] ( <
        ((START_PICK && (BP[4] = 44))) # ,
        RATING=0 ENERGY=0 WEAPON=0 ARMOUR=0 BANK=0 I=6
        ENERGY=START_ENERGY LANTERN=0 FIELD=0 FIGHT=0 DRUNK=0 BATT=400 FATIGUE=0 DIRTY=1
    fi
    for ((I = 1; I <= 6; I++)); do
        rnd 0 8191
        BPA[I]=$((R & ~1024))
    done
    BALL=0
    for ((I = 1; I <= 4; I++)); do CH[I]=32; done
    LEVEL=0
    wait_until $((GEN_T0 + T_SKELETONS + GAME * T_SKELETON_PASS + T_SCREEN))
    level_change 74
    clear_messages
    msg 'ПРОГНИВШИЙ ПОЛ ПРОВАЛИЛСЯ...'
    WEIGHT=0 ROW=2 COL=2 HARM=1
}

# ---------------------------------------------------------------- drawing

redraw() {
    local -i r c i
    at_row=0
    clear_screen
    msg $'\tПОДЗЕМЕЛЬЕ '
    write_int GAME 0
    msg "$LABELS"
    for ((I = 1; I <= 5; I++)); do
        at I 37
        write_int ${STATS[I]} 3
        putc 32
    done
    at 7 37
    write_int HARM 3
    at 10 33
    for ((I = 1; I <= 6; I++)); do putc BP[I] 2; done
    at 0 0
    for ((I = 1; I <= ROWS; I++)); do
        for ((J = 1; J <= COLS; J++)); do
            ((i = LEVEL * 512 + I * 32 + J - 33))
            ((ATTR[i] & 64)) && { at I J; putc MAPC[i]; }
        done
    done
    clear_messages
}

# the screen as it was (after ctrl-z and fg, and after the boss key); the original had no need of it
show_game() {
    local -i r c i
    clear_screen
    msg $'\tПОДЗЕМЕЛЬЕ '
    write_int GAME 0
    msg "$LABELS"
    for ((r = 1; r <= 5; r++)); do
        at r 37
        write_int ${STATS[r]} 3
        putc 32
    done
    at 7 37
    write_int HARM 3
    at 10 33
    for ((r = 1; r <= 6; r++)); do putc BP[r] 2; done
    for ((r = 1; r <= ROWS; r++)); do
        for ((c = 1; c <= COLS; c++)); do
            ((i = LEVEL * 512 + r * 32 + c - 33))
            ((ATTR[i] & 64)) && { at r c; putc MAPC[i]; }
        done
    done
    at 1 0
    write_int LEVEL 3
    at ROW COL
    putc 64
    at_row=ROW at_col=COL
    at 0 0
}

lantern_view() {
    local -i di dj i ch
    for ((di = -LANTERN_R; di <= LANTERN_R; di++)); do
        for ((dj = -LANTERN_R; dj <= LANTERN_R; dj++)); do
            if ((LANTERN_R > 1 && (ROW + di < 1 || ROW + di > ROWS || COL + dj < 1 || COL + dj > COLS))); then
                continue # the 5x5 lantern (easy) stops at the edge
            fi
            ((T22 = ROW + di, T24 = COL + dj))
            m LEVEL T22 T24
            ch=C
            a LEVEL T22 T24
            if ((ch == 94 && (C & 6) != 4 && !SHOW_JELLY)); then # the witch's jelly looks like floor
                at T22 T24
                putc 46
            else
                seta LEVEL T22 T24 $((C | 64))
                at T22 T24
                putc ch
            fi
        done
    done
    if ((LANTERN_R > 1)); then
        ((T22 = ROW + 1, T24 = COL + 1)) # and leaves T22, T24 as the 3x3 does (the chasers take them)
    fi
}

draw_player() {
    pcell; UNDER=C
    set_pcell 64
    # (after a fall through a black hole pcell is still your cell on the level above, as in the
    # original, until the next turn; at_row 0 means the screen was redrawn since the last time)
    if ((LANTERN)); then
        lantern_view
        if $original_screen; then
            :
        elif ((at_row == 0)); then
            at ROW COL # after a fall the lantern drew the new level's cell where you are (the original left it)
            putc 64
        elif ((at_row - ROW > LANTERN_R || ROW - at_row > LANTERN_R || at_col - COL > LANTERN_R || COL - at_col > LANTERN_R)); then
            show_cell at_row at_col # the @ of last time, the lantern did not light its cell (the original left it)
        fi
    else
        at ROW COL
        putc 64
        pattr; set_pattr $((C | 64))
        # the cell you came from; the original drew what was under you there, even when you did not
        # move (which hid the @) and after a fall (a cell of the level above)
        if $original_screen; then
            at OLDROW OLDCOL
            putc OLDUNDER
        elif ((at_row > 0 && (OLDROW != ROW || OLDCOL != COL))); then
            show_cell OLDROW OLDCOL
        fi
    fi
    set_pcell UNDER
    OLDROW=ROW OLDCOL=COL OLDUNDER=UNDER
    at_row=ROW at_col=COL
}

# a cell as the lantern shows it
show_cell() {
    # Arguments: 1 - row, 2 - column
    local -i ch
    m LEVEL $1 $2; ch=C
    a LEVEL $1 $2
    ((ch == 94 && (C & 6) != 4 && !SHOW_JELLY && (ch = 46))) # the witch's jelly looks like floor
    at $1 $2
    putc ch
}

draw_panel() {
    at 1 0
    write_int LEVEL 3
    for ((I = 1; I <= 5; I++)); do
        at I 37
        write_int ${STATS[I]} 3
        putc 32
    done
    at 7 37
    write_int HARM 3
    at 10 33
    if ((DIRTY)); then
        for ((I = 1; I <= 6; I++)); do putc BP[I] 2; done
    fi
    DIRTY=0
}

# ---------------------------------------------------------------- one turn

turn() {
    point_player
    look_around
    draw_player
    draw_panel
    at 0 0
    ((${#STALK_DUMP}))&& dump
    ((turns++))
    screen=game
    getkey
    clear_messages
    command
    ((END)) && return
    end_of_turn
}

look_around() {
    for ((I = -1; I <= 1; I++)); do
        for ((J = -1; J <= 1; J++)); do
            ((NR = ROW + I, NC = COL + J))
            point_neighbour
            ncell
            cell $C
        done
    done
}

cell() {
    # Arguments: 1 - character
    local -i own=$((I == 0 && J == 0)) t
    local kind=bag
    (($1 >= 32 && $1 <= 126)) && kind=${KIND[$1]:-bag}
    case $kind in
        ladder) msg 'ЛЕСТНИЦА.' ;;
        gold) msg 'ЗОЛОТО.' ;;
        pick)
            if ((LEVEL == 8)); then
                msg 'ЗОЛОТОЙ ШАР!!!'
                BALL=1
            else
                msg 'ВОЛШЕБНАЯ КИРКА.'
            fi ;;
        bottle) msg 'ПУЗЫРЕК С НАДПИСЬЮ "DRINK ME!"' 1 ;;
        hole)
            msg 'ЧЕРНАЯ ДЫРА' 1
            ((own)) || return
            if ((BALL)); then
                ((LEVEL > 0 && LEVEL--))
            else
                ((LEVEL < 8 && LEVEL++))
            fi
            ((ENERGY -= 3, HARM += 7))
            level_change 74
            msg 'ОЙ, КАК БОЛЬНО!...' 1 ;;
        ring) msg 'КОЛЬЦО.' ;;
        jelly)
            ((own)) || return
            msg 'ВЕДЬМИН СТУДЕНЬ!' 1
            rnd 3 15; ((ENERGY -= R))
            rnd 0 5; ((HARM += R))
            set_nattr 4 ;;
        cross)
            ((own)) || return
            rnd 1 2
            set_pcell $((R == 1 ? 33 : 45)) ;;
        armour) msg 'ДОСПЕХИ.' ;;
        weapon) msg 'ОРУЖИЕ.' ;;
        whistle) msg 'СВИСТОК.' ;;
        food) msg 'ЕДА!!!' ;;
        wand) msg '"ВП".' ;;
        batteries) msg 'БАТАРЕИ.' ;;
        patch)
            msg 'КОМАРИНАЯ ПЛЕШЬ' 1
            ROW=NR COL=NC
            point_player
            ((BALL)) && set_pcell 46 ;;
        papyrus) msg 'ПАПИРУС.' ;;
        hand)
            beep
            msg 'ХОЛОДНАЯ, СКОЛЬЗКАЯ РУКА СХВАТИЛА ВАС ЗА ГОРЛО...' 1
            rnd 2 8; ((ENERGY -= R))
            set_ncell 46 ;;
        beast)
            if ((own)); then beast_here; else beast_near LEVEL NR NC; fi ;;
        bundle)
            if ((own)); then
                rnd -7 7; T22=R
                ((ENERGY += T22))
                if ((T22 > 0)); then
                    msg 'НЕДУРСТВЕННО!' 1
                    set_pcell 122
                else
                    msg 'ТЬФУ...' 1
                    set_ncell 121
                fi
            else
                msg 'СВЕРТОК. С"ЕДИМ?' 1
            fi ;;
        nothing) ;;
        machine) msg 'БРОДЯЧИЙ ТОРГОВЫЙ АВТОМАТ' 1 ;;
        ghost)
            msg 'ПРИЗРАК.'
            find 46 46; T22=C
            ((T22 < 7 && HARM++))
            if ((T22 < 7)); then
                BP[T22]=64
            else
                ((BPA[1] = (BPA[1] & 0xff00) | 64)) # the original wrote past the backpack
            fi ;;
        junk) msg "${JUNK[$1]}" ${JUNKLN[$1]} ;;
        *) # a bag
            if ((own)); then
                rnd 32 126; set_pcell R
                rnd 1 8191; set_pattr R
            else
                msg 'МЕШОК С НАДПИСЬЮ "TAKE ME!"' 1
            fi ;;
    esac
}

beast_here() {
    local -i r c
    pattr
    if (((C & 6) == 0)); then # asleep: it wakes up angry
        nattr; set_nattr $((C | 6))
        msg 'НУ, СЕЙЧАС ОН ВАМ ПОКАЖЕТ...' 1
        return
    fi
    nattr
    if (((C & 6) == 2)); then # timid: it runs away
        rnd 1 3; ((r = R - 2 + ROW, T22 = r))
        rnd 1 3; ((c = R - 2 + COL, T24 = c))
        m LEVEL r c
        if ((C != 33 && C != 45)); then
            pcell; KEY=C
            set_pcell 46
            setm LEVEL r c KEY
            pattr; seta LEVEL r c C
        fi
        return
    fi
    ((FIELD)) && return
    if ((!FIGHT)); then # it bites
        rnd 2 15
        if ((ARMOUR > 1)); then ((ARMOUR -= R)); else ((ENERGY -= R)); fi
        beep
        msg 'ЗАЩИЩАЙТЕСЬ ЖЕ!!!' 1
        return
    fi
    rnd 2 11 # you kill it
    ((WEAPON -= R, ARMOUR -= 2, FIGHT = 0, UNDER = 46))
    beep
    msg 'ГОТОВ!' 1
    ((RATING += 10))
    ((ARMOUR < 0 && (ENERGY += ARMOUR, ARMOUR = 0)))
    ((WEAPON < 0 && (RATING += WEAPON, WEAPON = 0)))
    pcell
    I=1 # the look-around's own counter, as in the original
    while ((CH[I] != C && I < 4)); do ((I++)); done
    CH[I]=32
    set_pcell 109
}

beast_near() {
    # Arguments: 1 - level, 2 - row, 3 - column
    local -i ch av
    m $1 $2 $3; ch=C
    a $1 $2 $3; av=C
    msg 'З В Е Р Ь !' 1
    ((av & 4)) || return
    ((ch == CH[1] || ch == CH[2] || ch == CH[3])) && return
    I=0 # the look-around's counters again: it stops after this
    for ((J = 1; J <= 3; J++)); do
        ((I++))
        ((CH[I] == 32)) && break
    done
    CH[I]=ch CHA[I]=av CHR[I]=$2 CHC[I]=$3
}

level_change() {
    # Arguments: 1 - key: J only redraws, 5 goes down, . goes up
    DIRTY=1
    if (($1 != 74)); then
        pcell
        if ((C != 37)); then
            msg ' БЕЗ ЛЕСТНИЦЫ?' 1
            return
        fi
        for ((I = 1; I <= 4; I++)); do CH[I]=32; done
        if (($1 == 46 && LEVEL != 0)); then
            ((LEVEL--, ENERGY -= 2, RATING++))
        elif ((LEVEL != 8)); then
            ((LEVEL++, RATING += 3))
        else
            point_player
            point_neighbour
            return
        fi
    fi
    redraw
}

move() {
    # Arguments: 1 - row step, 2 - column step
    m LEVEL $((ROW + $1)) $((COL + $2))
    if ((C == 33 || C == 45)); then
        msg "$NOPE" 1
    else
        ((ROW += $1, COL += $2))
        point_player
    fi
}

# ---------------------------------------------------------------- commands

command() {
    local -i k=KEY
    local c=${DISP[k & 127]:-}
    ((k > 32 && k < 96)) || c=''
    case $c in
        1) move 1 -1 ;; 2) move 1 0 ;; 3) move 1 1 ;; 4) move 0 -1 ;;
        6) move 0 1 ;; 7) move -1 -1 ;; 8) move -1 0 ;; 9) move -1 1 ;;
        5|.) level_change k ;;
        0) FATIGUE=0 ;;
        Q) drink ;;
        D) drop ;;
        Z)
            find 42 42; I=C
            if ((I < 7)); then
                ((RATING++, HARM--))
                BP[I]=46
                rnd 10 70; ((BANK += R))
                msg 'ТАМ!' 1
            else
                msg 'ГДЕ ЗОЛОТО-ТО?' 1
            fi ;;
        S) whistle ;;
        E)
            find 58 59; I=C
            if ((I < 7)); then
                ((ENERGY += 18))
                BP[I]=46
                ((HARM--))
                msg 'СПАСИБО!' 1
            else
                msg 'ЕДА ЮК!' 1
            fi ;;
        T)
            find 46 46; I=C
            if ((I < 7)); then
                pcell
                if ((C == 34 || C == 39)); then
                    msg "$NOPE" 1
                else
                    msg 'БЕРЕМ' 1
                    ((HARM++))
                    BP[I]=C
                    pattr; BPA[I]=C
                    set_pcell 46
                fi
            else
                msg 'РЮКЗАК ПОЛОН' 1
            fi ;;
        P) use 41 40 ARMOUR 11 'ДОСПЕХИ НАДЕТЫ' 'НЕТУ' ;;
        M) use 91 93 WEAPON 15 'ОРУЖИЕ ПРИГОТОВЛЕНО' 'НЕТУ!' ;;
        B) use 60 62 '' 0 'БАТАРЕИ ЗАМЕНЕНЫ' 'БАТАРЕЙ НЕТ' ;;
        L)
            if ((BATT > 0)); then
                LANTERN=1
                msg 'ФОНАРЬ ВКЛЮЧЕН' 1
            else
                msg 'БАТАРЕИ СЕЛИ.НАДО БЫЛО ЭКОНОМИТЬ ... ' 1
            fi ;;
        O)
            LANTERN=0
            msg 'ФОНАРЬ ВЫКЛЮЧЕН' 1 ;;
        W) wand ;;
        /|'?')
            ((TMP52 = BP[6], J = BPA[6]))
            for ((I = 1; I <= 5; I++)); do ((BP[7 - I] = BP[6 - I], BPA[7 - I] = BPA[6 - I])); done
            I=7
            ((BP[1] = TMP52, BPA[1] = J, DIRTY = 1))
            msg 'ПЕРЕСТРОЙКА В РЮКЗАКЕ' 1 ;;
        F)
            FIGHT=1
            msg 'У-Р-Р-Р-А-А ! ! !' 1 ;;
        N) boss ;;
        X)
            msg 'ЗАКОНЧИТЬ ИЗВОЛИТЕ? '
            getkey
            if ((KEY == 68 || KEY == 89)); then # D (the Д key) or Y
                msg 'А ВЕДЬ ПРЕДУПРЕЖДАЛИ...' 1
                score
            fi ;;
        J) level_change 74 ;;
        R) papyrus ;;
        I)
            find 61 61; I=C
            if ((I < 7)); then
                if ((BPA[I] & 1024)); then
                    msg "$CURSED" 1
                else
                    msg 'СИЛОВОЕ ПОЛЕ ВКЛЮЧЕНО!' 1
                    FIELD=1
                    BP[I]=46
                fi
            else
                msg 'НЕТУ' 1
            fi ;;
        V)
            if ((FIELD)); then
                find 46 46; I=C
                if ((I < 7)); then
                    BP[I]=61 BPA[I]=1024 FIELD=0 # the ring is cursed now
                else
                    msg 'РЮКЗАК ПОЛОН' 1
                fi
            else
                msg 'КОЛЬЦА НЕТ' 1
            fi ;;
        A) buy ;;
        K) pick ;;
        Y)
            pattr
            local -i st=$((C & 6))
            pcell
            if ((st == 2 && C >= 65 && C <= 90)); then
                set_pcell 58 # roasted: food
            else
                msg "$NOPE" 1
            fi ;;
        H) help ;;
        U) genie ;;
        *) msg 'ЧТО-ЧТО?' 1 ;;
    esac
}

# P, M and B: an item from the backpack that must not be cursed
use() {
    # Arguments: 1, 2 - item characters, 3 - value it raises (none for batteries), 4 - by how much, 5 - message, 6 - message if there is none
    find $1 $2; I=C
    if ((I < 7)); then
        if ((BPA[I] & 1024)); then
            msg "$CURSED" 1
        else
            BP[I]=46
            if [[ -z $3 ]]; then
                ((HARM--, BATT = 400))
            else
                (($3 += $4))
            fi
            msg "$5" 1
        fi
    else
        msg "$6" 1
    fi
}

drink() {
    find 36 43; I=C
    ((I < 7)) || { msg 'ПИТЬ НЕЧЕГО' 1; return; }
    BP[I]=46
    ((HARM--))
    case $((BPA[I] & 6)) in
        0) scan_level 0 ;; # everything shows, as nonsense
        2)
            ((ENERGY += 20, FATIGUE = 0))
            msg 'ЧУВСТВУЕТЕ ПРИЛИВ СИЛ?' 1 ;;
        4) scan_level 1 ;; # everything shows as it is
        6)
            DRUNK=20
            msg 'ТРЕЗВОСТЬ-НОРМА НАШЕЙ ЖИЗНИ !' 1 ;;
    esac
}

scan_level() {
    # Arguments: 1 - 1 to show things as they are, 0 as nonsense
    local -i i
    for ((I = 2; I <= 15; I++)); do
        for ((J = 2; J <= 31; J++)); do
            ((i = LEVEL * 512 + I * 32 + J - 33))
            ((MAPC[i] == 46)) && continue
            at I J
            if (($1)); then
                putc MAPC[i]
                ((ATTR[i] |= 64))
            else
                KEY=MAPC[i]
                if ((KEY != 33 && KEY != 35 && KEY != 45 && KEY != 46)); then
                    rnd 33 126; KEY=R
                fi
                putc KEY
            fi
        done
    done
    clear_messages
}

drop() {
    local -i k
    msg 'ЧТО ВЫБРОСИТЬ? '
    getkey item; k=KEY
    clear_messages
    find k k; I=C
    if ((I >= 7)); then
        msg 'НЕТУ' 1
    elif ((BPA[I] & 1024)); then
        msg "$CURSED" 1
    elif ((k != 46)); then
        ((HARM--))
        BP[I]=46
        pcell
        if ((C != 34 && C != 39)); then # on a mosquito patch it is lost
            set_pcell k
            set_pattr BPA[I]
        fi
    fi
}

whistle() {
    local -i i j
    find 63 63; T22=C
    ((T22 < 7)) || { msg 'ОДНАКО, СВИСТОК НУЖЕН' 1; return; }
    case $((BPA[T22] & 6)) in
        4) beep ;;
        2) # black holes all around
            for ((I = -2; I <= 2; I++)); do
                for ((J = -2; J <= 2; J++)); do
                    ((i = ROW + I, j = COL + J))
                    ((i >= 2 && i <= 15 && j >= 2 && j <= 31)) && setm LEVEL i j 32
                done
            done
            BP[T22]=46 ;;
        0)
            msg 'Б А М - М - М ! ! !' 1
            rnd 2 15; ROW=R
            rnd 2 31; COL=R
            point_player ;;
        6)
            msg 'УНИЧТОЖЕНИЕ ЗВЕРЯ' 1
            for ((I = 1; I <= 4; I++)); do CH[I]=32; done
            for ((I = -1; I <= 1; I++)); do
                for ((J = -1; J <= 1; J++)); do
                    m LEVEL $((ROW + I)) $((COL + J))
                    ((C >= 65 && C <= 90)) && setm LEVEL $((ROW + I)) $((COL + J)) 42
                done
            done ;;
    esac
}

wand() {
    local -i i
    find 47 92; I=C
    ((I < 7)) || { msg 'МАХАТЬ-ТО НЕЧЕМ !' 1; return; }
    case $((BPA[I] & 3)) in
        3) msg 'ВЫПУСТИЛИ ДО ГОСПРИЕМКИ...' 1 ;;
        2) # light: the whole level, seen
            for ((J = 2; J <= 31; J++)); do
                for ((T22 = 2; T22 <= 15; T22++)); do
                    ((i = LEVEL * 512 + T22 * 32 + J - 33))
                    at T22 J
                    putc MAPC[i]
                    ((ATTR[i] |= 64))
                done
            done
            BP[I]=46
            clear_messages
            msg '"ДА БУДЕТ СВЕТ..."' 1 ;;
        1) # a flight through three floors
            if ((BALL)); then
                ((LEVEL -= 3, LEVEL < 0 && (LEVEL = 0)))
            else
                ((LEVEL += 3, LEVEL > 8 && (LEVEL = 8)))
            fi
            BP[I]=46
            level_change 74
            msg 'ПОКА ВЫ ЛЕТЕЛИ СКВОЗЬ ЭТАЖИ, "ВП" ПОТЕРЯЛАСЬ' 1
            ((HARM--)) ;;
        0) # the chasing beasts turn into things
            msg 'ПРЕВРАЩЕНИЕ ДОГОНЯЮЩЕГО ЗВЕРЯ' 1
            for ((T22 = 1; T22 <= 3; T22++)); do
                ((CH[T22] == 32)) && continue
                CH[T22]=32
                rnd 36 63
                setm LEVEL CHR[T22] CHC[T22] R
            done ;;
    esac
}

papyrus() {
    local -i r c
    find 38 38; I=C
    ((I < 7)) || { msg 'А ЧИТАТЬ-ТО И НЕЧЕГО' 1; return; }
    case $((BPA[I] & 6)) in
        0)
            for ((J = 1; J <= 6; J++)); do ((BPA[J] &= ~1024)); done
            ((CH[2] &= ~4, CH[4] &= ~4)) # the original went two words past the backpack
            J=9
            msg '"APCHXYZZYURR!!!"... ЗАКЛЯТИЕ СНЯТО' 1 ;;
        2) msg 'НАДПИСЬ ГЛАСИТ: "САМ ДУРАК"' 1 ;;
        4) # where the ladder is
            for ((r = 2; r < 16; r++)); do
                for ((c = 2; c < 32; c++)); do
                    ((MAPC[LEVEL * 512 + r * 32 + c - 33] == 37)) && break
                done
                ((MAPC[LEVEL * 512 + r * 32 + c - 33] == 37)) && break
            done
            T22=r T24=c
            msg 'ЛЕСТНИЦА -'
            write_int r 4
            write_int c 4
            msg '' 1 ;;
        6) # where the golden ball is
            for ((r = 1; r < 16; r++)); do
                for ((c = 2; c < 32; c++)); do
                    ((MAPC[8 * 512 + r * 32 + c - 33] == 44)) && break
                done
                ((MAPC[8 * 512 + r * 32 + c - 33] == 44)) && break
            done
            T22=r T24=c
            if ((r == 16 && c == 32)); then
                msg 'ЗОЛОТОЙ ШАР УКРАДЕН!' 1
            else
                msg 'ЗОЛОТОЙ ШАР - 8'
                write_int r 4
                write_int c 4
                msg '' 1
            fi ;;
    esac
}

buy() {
    local -i k
    pcell
    if ((C != 49 && C != 65 && C != 66)); then
        msg 'ПОДОЙДИ БЛИЖЕ К АВТОМАТУ!' 1
    elif ((BANK > 0)); then
        msg 'ЧЕГО ИЗВОЛИТЕ?'
        getkey item; k=KEY
        find 46 46; I=C
        if ((I < 7)); then
            BP[I]=k
            rnd 1 8191; BPA[I]=R
            rnd 10 250; ((BANK -= R))
            msg $'\rП О Л У Ч И Т Е !' 1
            set_pcell 107 # a puddle of machine oil
        fi
    else
        msg 'ПОДАЮ ТОЛЬКО ПО ПЯТНИЦАМ!' 1
    fi
}

pick() {
    local -i r c
    find 44 44; I=C
    ((I < 7)) || { msg 'А СТЕНКУ ВЫ БУДЕТЕ ЛБОМ ПРОШИБАТЬ...' 1; return; }
    msg 'НАПРАВЛЕНИЕ? '
    getkey
    clear_messages
    T22=ROW T24=COL
    case $KEY in
        49) ((T22 = ROW + 1, T24 = COL - 1)) ;;
        50) ((T22 = ROW + 1)) ;;
        51) ((T22 = ROW + 1, T24 = COL + 1)) ;;
        52) ((T24 = COL - 1)) ;;
        53) set_pcell 32 ;; # a black hole under you
        54) ((T24 = COL + 1)) ;;
        55) ((T22 = ROW - 1, T24 = COL - 1)) ;;
        56) ((T22 = ROW - 1)) ;;
        57) ((T22 = ROW - 1, T24 = COL + 1)) ;;
        46)
            if ((LEVEL > 0)); then
                setm $((LEVEL - 1)) ROW COL 32
                msg 'КУСОК СВОДА ОБРУШИЛСЯ И РАСКОЛОЛСЯ О ВАШУ ГЛУПУЮ ГОЛОВУ' 1
            fi ;;
        *) msg "$NOPE" 1 ;;
    esac
    m LEVEL T22 T24
    if ((T22 >= 2 && T22 <= 15 && T24 >= 2 && T24 <= 31 && (C == 33 || C == 45))); then
        setm LEVEL T22 T24 99 # a heap of stones
        ((ENERGY--))
    else
        msg 'НУ, ЧЕГО РАЗМАХАЛСЯ?' 1
    fi
}

help() {
    screen=help
    clear_screen
    msg "$HELP1"
    getkey
    ((KEY == 13)) && getkey
    msg "$HELP2"
    getkey
    ((KEY == 13)) && getkey
    screen=game
    level_change 74
    ((RATING -= 2))
}

genie() {
    if ((BALL)); then
        msg 'ДЖИНН В ОТГУЛЕ' 1
        return
    fi
    msg "$GENIE"
    getkey
    ((KEY == 78)) && return # N
    for ((I = 1; I <= 5; I++)); do
        rnd 0 15
        ((${STATS[I]} -= R))
    done
    for ((I = 1; I <= 6; I++)); do BP[I]=46; done
    I=7
    rnd 2 15; ROW=R
    rnd 2 31; COL=R
    rnd 0 8; T22=R
    point_player
    ((T22 > LEVEL && (T22 = LEVEL)))
    LEVEL=T22
    level_change 74
}

# N: "the boss is coming". The original sent 15IE-00-013 control codes here.
boss() {
    screen=boss
    clear_screen
    flush_screen
    while true; do
        getkey
        ((KEY == 80)) && break # P
    done
    screen=game
    I=20
    show_game
}

# ---------------------------------------------------------------- the end of a turn

end_of_turn() {
    local -i r c ch av
    if ((DRUNK > 0)); then
        rnd 1 3; ((T22 = R + ROW - 2))
        rnd 1 3; ((T24 = R + COL - 2))
        ((T22 >= 2 && T22 <= 15 && T24 >= 2 && T24 <= 31 && (ROW = T22, COL = T24, DRUNK--)))
        point_player
    fi
    J=1
    ((FATIGUE += HARM))
    ((LANTERN && BATT--))
    ((WEIGHT += (WEAPON + ARMOUR) / 10))
    ((WEIGHT > 200 && (WEIGHT = 0, RATING++, ENERGY--)))
    ((ENERGY < 5)) && msg 'СИЛЫ НА ИСХОДЕ' 1
    ((ENERGY > ENERGY_CAP && (ENERGY = ENERGY_CAP)))
    ((LANTERN && BATT > 1 && BATT < 10)) && msg 'ФОНАРЬ ГАСНЕТ' 1
    ((BATT == 1 && (RATING--, LANTERN = 0, BATT = 0)))
    ((FATIGUE > 200 || EARLY_REST && FATIGUE + HARM > 215)) && msg 'ОТДОХНУТЬ-БЫ' 1
    ((FATIGUE > 215 && (ENERGY -= 3, FATIGUE = 50)))
    for ((I = 1; I <= 4; I++)); do # the chasers
        ((CH[I] == 32 || (CHR[I] == ROW && CHC[I] == COL))) && continue
        # a chaser on your row (column) takes T22 (T24) as it was: the original's slip
        ((ROW > CHR[I] && (T22 = CHR[I] + 1) || ROW < CHR[I] && (T22 = CHR[I] - 1)))
        ((COL > CHC[I] && (T24 = CHC[I] + 1) || COL < CHC[I] && (T24 = CHC[I] - 1)))
        ((r = T22, c = T24, ch = CH[I], av = CHA[I]))
        m LEVEL r c
        if (((C == 33 || C == 45) && (av & 6) == 4)); then
            CH[I]=32 # it gives up at the wall
            continue
        fi
        # outside the map the original wrote over its own variables; here the chaser stays
        (((LEVEL * 512 + r * 32 + c - 33) < 0 || (LEVEL * 512 + r * 32 + c - 33) >= CELLS)) && continue
        setm LEVEL CHR[I] CHC[I] 46
        at CHR[I] CHC[I]
        putc 46
        setm LEVEL r c ch
        at r c
        putc ch
        seta LEVEL r c av
        CHR[I]=r CHC[I]=c
        at 18 0
        puts $'\e[K'
    done
    if ((ENERGY < 0)); then
        rnd 10 1000
        I=R
        msg $'\tВОТ ВЫ И СТАЛИ'
        write_int I 4
        $english && ordinal I
        msg '-ОЙ ЖЕРТВОЙ ЭТОГО ПОДЗЕМЕЛЬЯ.' 1
        score
        return
    fi
    if ((LEVEL == 0 && BALL && ROW == 2 && COL == 2)); then
        if ((BANK >= 0)); then
            msg $'КАК, ВЫ ВЕРНУЛИСЬ?! НУ И НУ !!!\r\nА ДАЛЬШЕ ПОЙДЕТЕ?'
            getkey
            if ((KEY == 89)); then # Y
                END=NEXTDUNGEON
            else
                score
            fi
        else
            msg 'А РАСПЛАЧИВАТЬСЯ КТО БУДЕТ?' 1
        fi
    fi
}

ordinal() {
    # Arguments: 1 - a number: its English ordinal ending (-e: THE 123RD VICTIM)
    local -i n=$(($1))
    local s=TH
    ((n % 100 / 10 == 1)) || case $((n % 10)) in 1) s=ST ;; 2) s=ND ;; 3) s=RD ;; esac
    puts $s
}

score() {
    local -i t
    ((t = ENERGY + WEAPON + ARMOUR + BANK / 5, I = RATING + t / 3))
    msg 'ВАШ СЧЕТ -'
    write_int I 5
    [[ $difficulty == original ]] || puts "  (${difficulty^^})"
    ((${#STALK_DUMP})) && dump end
    END=GAMEOVER
}

# ---------------------------------------------------------------- start

title() {
    local k n
    local -i t0 count
    screen=title
    msg '*** (C)УЛЬЯНОВСК УЛПИ "ГОЛОГРАФИЯ"***' 1
    puts $' \e[H\e[J\e[H'
    msg "$TITLE" 1
    msg "$ASK"
    flush_screen
    while read -r -t 0 && IFS= read -r -n1 -d '' -t 0.01 k; do :; done # keys typed before
    now_us; t0=NOW
    until IFS= read -r -n1 -d '' k; do :; done
    # the original counted 0..2500 while it waited; this is the count it would have reached
    if [[ -n ${EPOCHREALTIME:-} ]]; then
        now_us
        ((count = (NOW - t0) / 25 % 2501))
    else
        ((count = RANDOM % 2501)) # bash 4
    fi
    [[ -n ${STALK_COUNT:-} ]] && count=$STALK_COUNT
    SEEDLO=count
    # the number, read as RT-11 reads a line (with echo); Pascal reads an integer from it.
    # The original took the key that ended the count for itself; here a digit, sign or
    # space starts the number (any other key is still only the end of the count).
    screen=number
    show_cursor
    numline='' numtext=''
    [[ $k == [0-9+\ -] ]] && { numline=$k; printf '%s' "$k"; }
    n=''
    while [[ -z $n ]]; do
        IFS= read -r -n1 -d '' k || continue
        case $k in
            $'\n'|$'\r')
                printf '\r\n'
                numtext+=$numline$'\n' numline=''
                read_integer && n=$NUMVAL ;;      # (nothing but blanks and signs yet: it reads on)
            $'\x7f'|$'\b')
                [[ -n $numline ]] && { numline=${numline%?}; printf '\b \b'; } ;;
            $'\x15') # ctrl-u
                while [[ -n $numline ]]; do numline=${numline%?}; printf '\b \b'; done ;;
            [[:print:]])
                numline+=$k
                printf '%s' "$k" ;;
        esac
    done
    hide_cursor
    ((NUMBAD)) && { msg "$BADINT"; flush_screen; } # (the dungeon's first clear follows at once, as it did)
    SEEDHI=NUMVAL
    screen=game
}

read_integer() {
    # The Pascal runtime's read of an integer (051742) from numtext, the lines typed: blanks, '+' and ',' are
    # skipped, '-' (any of them) makes it negative, line ends too - it reads on; then digits, added up in 16 bits.
    # Bad integer (NUMBAD) when the first other character is not a digit (the value is 0), or when its overflow
    # check (r x 8 + r x 2, each in 16 bits, carrying) catches one - it misses many. Returns 1 if it reads on.
    local s=$numtext c
    local -i i=0 n=${#numtext} r neg=0 t
    NUMBAD=0
    while ((i < n)); do
        c=${s:i:1}
        if [[ $c == [$' \n+,'] ]]; then
            ((i++))
        elif [[ $c == - ]]; then
            ((neg = 1, i++))
        else
            break
        fi
    done
    ((i < n)) || return 1
    if [[ $c != [0-9] ]]; then
        ((NUMVAL = 0, NUMBAD = 1))
        return 0
    fi
    ((r = c, i++))
    while ((i < n)) && [[ ${s:i:1} == [0-9] ]]; do
        ((t = (r * 8 & 65535) + (r * 2 & 65535), t > 65535 && (NUMBAD = 1), r = (t + ${s:i:1}) & 65535, i++))
    done
    ((NUMVAL = neg ? -r & 65535 : r))
    return 0
}

patch() {
    local kv
    for kv in ${STALK_PATCH:-}; do
        [[ $kv =~ ^([A-Z]+)([0-9]*)=(-?[0-9]+)$ ]] || continue
        local name=${BASH_REMATCH[1]} idx=${BASH_REMATCH[2]} val=${BASH_REMATCH[3]}
        case $name in
            BP) BP[idx]=val ;;
            BPA) BPA[idx]=val ;;
            M) MAPC[idx]=val ;;
            A) ATTR[idx]=val ;;
            LEVEL|ROW|COL|ENERGY|BANK|BALL|RATING|WEAPON|ARMOUR|HARM|BATT|LANTERN) printf -v "$name" %d "$val" ;;
        esac
    done
}

# the whole state, one line, for tests
dump() {
    local -i i
    local s="${1:-turn} $turns"
    s+=" GAME=$GAME WEIGHT=$WEIGHT LEVEL=$LEVEL NR=$NR NC=$NC ROW=$ROW COL=$COL I=$I J=$J T22=$T22 T24=$T24"
    s+=" FATIGUE=$FATIGUE HARM=$HARM BATT=$BATT OLDROW=$OLDROW OLDCOL=$OLDCOL DRUNK=$DRUNK SEEDHI=$SEEDHI SEEDLO=$SEEDLO"
    s+=" BALL=$BALL LANTERN=$LANTERN FIGHT=$FIGHT FIELD=$FIELD TMP52=$TMP52 KEY=$KEY UNDER=$UNDER OLDUNDER=$OLDUNDER"
    s+=" RATING=$RATING ENERGY=$ENERGY WEAPON=$WEAPON ARMOUR=$ARMOUR BANK=$BANK PI=$PI NI=$NI DIRTY=$DIRTY"
    for i in 1 2 3 4 5 6; do s+=" BP$i=${BP[i]:-0} BPA$i=${BPA[i]:-0}"; done
    for i in 1 2 3 4; do s+=" CH$i=${CH[i]:-0} CHA$i=${CHA[i]:-0} CHR$i=${CHR[i]:-0} CHC$i=${CHC[i]:-0}"; done
    s+=" MAP=${MAPC[*]} ATTR=${ATTR[*]}"
    printf '%s\n' "$s" >> "$STALK_DUMP"
}

on_suspend() {
    flush_screen
    printf '\e[r\e[m\e[24;1H'
    show_cursor
    stty $stty_g
    trap - TSTP
    kill -TSTP $$
}

on_resume() {
    stty -echo -icanon -iexten
    printf '\e[1;24r'
    case $screen in
        title|number)
            puts $'\e[H\e[J'
            msg "$TITLE" 1
            msg "$ASK"
            flush_screen
            [[ $screen == number ]] && { printf '%s' "$numline"; show_cursor; } ;;
        game) hide_cursor; show_game ;;
        help) hide_cursor; clear_screen; msg "$HELP1"; msg "$HELP2" ;;
        boss) hide_cursor; clear_screen ;;
    esac
    flush_screen
    trap on_suspend TSTP
}

at_exit() {
    flush_screen # final screen is left as is
    printf '\e[r\e[m\e[24;1H'
    show_cursor
    stty $stty_g # let's restore terminal state
    echo
}

main() {
    local -i rows cols i
    read -r rows cols < <(stty size 2>/dev/null) || rows=24 cols=80
    ((rows < 24 || cols < 80)) && {
        echo "Terminal should be at least 80x24, current size is ${cols}x${rows}"
        exit 1
    }
    STALK_DUMP=${STALK_DUMP:-}
    stty_g=$(stty -g) # let's save terminal state
    trap at_exit EXIT
    trap exit INT TERM
    trap on_suspend TSTP
    trap on_resume CONT
    stty -echo -icanon -iexten # -iexten: ctrl-o and ctrl-v are keys (BSD, macOS)
    for ((i = 0; i < CELLS; i++)); do ATTR[i]=0; done
    printf '\e[1;24r\e[H\e[J' # the game knows 24 lines: messages scroll within them
    hide_cursor
    title
    while true; do
        END=0
        new_dungeon
        patch
        STALK_PATCH=''
        while ((!END)); do
            turn
        done
        ((END == GAMEOVER)) && break
        ((GAME++, RATING += 50))
    done
}

main
