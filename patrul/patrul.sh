#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev

# Patrol (ПАТРУЛЬ) game written in pure bash
#
# This is a reimplementation of the real-time Star Trek of Soviet PDP-11 clones (DVK, SM-4 with RT-11 and a
# 15IE-00-013 terminal) by Л.В. Салихов of school 604, "(C) ABH CORP.", known as KOSMOS, PATRUL and COSM;
# the program here is KOSMOS.SAV of the symbol games disk, of which PATRUL.SAV on the games disk of the
# soviet-tetris project is a copy with a rude name for the Klingons. Its source is lost; the screen and the
# rules here were taken from the disassembly, and the two were checked against each other screen by screen.
#
# The starship ГЕЛИОС patrols a galaxy of 8x8 quadrants of 8x8 sectors and has to destroy all the Klingons
# before its time or its energy runs out. Time goes on by itself: the Klingons attack, the devices break,
# stars explode. Keys (as on the original; the Cyrillic letters are the same keys):
#   1-9 (or Home, PgUp...)  the photon drive: 7 8 9 / 4 5 6 / 1 2 3 add to the speed in that direction, 5 stops
#   arrow keys              the impulse drive: one sector in that direction (costs an impulse)
#   M (М)  the drives        F (Ф)  phasers: 1-7 fires at a Klingon, Enter ends
#   T (Т)  a torpedo: then its course, 1-9 (5 - no)       L (Л)  the death ray (it wants a password)
#   K (К)  the galaxy map    Z (З)  the shield: left/right arrows, Enter ends
#   R (Р)  repairs: up/down choose a device, left/right its speed, Enter ends
#   B (Б)  dock at a base    O (О)  undock       D (Д)  diagnostics / coordinates      I  impulse accumulator
#   space  help for the mode
# Ctrl-C quits (as twice on RT-11), Ctrl-Z suspends.

set -u
export LC_ALL=C # bytes: the texts are the program's own, in KOI-7

usage() {
    echo "usage: $0 [-o] [-b baud] [-h]"
    echo "  -o       original characters of the 15IE-00-013 terminal: | ~ shown as Э Ч"
    echo "  -b baud  speed of the emulated terminal line, 4800 by default"
    echo "keys: 1-9 photon drive, arrows impulse drive, M drives, F phasers, T torpedo, L death ray,"
    echo "      K map, Z shield, R repair, B dock, O undock, D diagnostics, I accumulator, space help; ctrl-c quits"
    exit 0
}

use_original=false
declare -i BAUD=4800
while getopts ":ob:h" opt; do
    case $opt in
        o) use_original=true ;;
        b) [[ $OPTARG =~ ^[0-9]+$ ]] && ((OPTARG >= 300 && OPTARG <= 1000000)) || usage
           BAUD=$OPTARG ;;
        *) usage ;;
    esac
done

# For tests: PATRUL_TEST=1 plays PATRUL_SCRIPT (words) instead of the keyboard and does not wait:
# k:X - a key when the game waits for one, s:N:X - the class key X after N polls (N is the seed),
# f:F:X - the key X at the F-th loop of polling (counted from 1 as tools/kosorig.py counts them);
# X may be \ooo. Before every loop of polling the game prints \037F, before a key \037K.
TEST=${PATRUL_TEST:-0}

# ---------------------------------------------------------------------- the terminal
# The program's texts are KOI-7 with SO/SI and VT52 codes; koi() writes them as the 15IE-00-013 showed
# them: 140-176 capital Cyrillic letters, 100-136 small ones after SO, 177 a block (Ъ after SO);
# without -o, | and ~ standing alone among other signs are shown as themselves (they drew frames).
CAP=(Ю А Б Ц Д Е Ф Г Х И Й К Л М Н О П Я Р С Т У Ж В Ь Ы З Ш Э Щ Ч Ъ)
SML=(ю а б ц д е ф г х и й к л м н о п я р с т у ж в ь ы з ш э щ ч ъ)
declare -i SO=0 NCH=0
declare -A KOI=()                                 # translations, by SO and the text
OUT=''
SCREEN=''                                         # all written since the screen was cleared (for fg)

letter() { # is code $1 a letter where it stands (SO in $2)
    local -i b=$1
    ((b >= 0x60 && b < 0x7f && b != 0x7c && b != 0x7e || $2 && b >= 0x40 && b < 0x60))
}

koi() { # text: its bytes, as the terminal showed them
    local s=$1 key="$SO$1"
    if [[ $TEST != 1 ]] && ((${#s} > 96)) && [[ $s == ?*$'\eY'* ]]; then # long: it is seen being drawn
        local head=${s%%$'\eY'*} rest
        rest=${s:${#head}+2}
        koi "$head"
        pace
        while [[ -n $rest ]]; do
            head=${rest%%$'\eY'*}
            rest=${rest:${#head}}
            [[ -n $rest ]] && rest=${rest:2}
            koi $'\eY'"$head"
            ((NCH > 64)) && pace
        done
        return
    fi
    ((NCH += ${#s}))
    local v=${KOI["$key"]-}
    if [[ -n $v ]]; then
        OUT+=${v#?}
        SO=${v:0:1}
        return
    fi
    local o='' ch
    local -i i n=${#s} b p=0 q r c so=SO
    for ((i = 0; i < n; i++)); do
        printf -v b '%d' "'${s:i:1}"
        if ((b == 27 && i + 1 < n)); then
            ch=${s:i+1:1}
            if [[ $ch == Y ]] && ((i + 3 < n)); then
                printf -v r '%d' "'${s:i+2:1}"
                printf -v c '%d' "'${s:i+3:1}"
                ((r = (r & 127) - 32, c = (c & 127) - 32, r = r < 0 ? 0 : r > 23 ? 23 : r, c = c < 0 ? 0 : c > 79 ? 79 : c))
                o+=$'\e['"$((r + 1));$((c + 1))H"
                ((i += 3, p = 0))
            else
                case $ch in
                    A) o+=$'\e[A' ;; B) o+=$'\e[B' ;; C) o+=$'\e[C' ;; D) o+=$'\e[D' ;;
                    H) o+=$'\e[H' ;; J) o+=$'\e[J' ;; K) o+=$'\e[K' ;;
                esac
                ((i++, p = 0))
            fi
            continue
        fi
        ((b &= 127))
        if ((b == 14)); then so=1
        elif ((b == 15)); then so=0
        elif ((b == 10 || b == 13 || b == 8 || b == 7)); then printf -v ch "\\$(printf '%03o' $b)"; o+=$ch
        elif ((b < 32)); then :
        elif ((b == 127)); then if ((so)); then o+='Ъ'; else o+='█'; fi
        elif ((b >= 0x60)); then
            if ! $use_original && ((!so && (b == 0x7c || b == 0x7e))); then
                q=0
                ((i + 1 < n)) && printf -v q '%d' "'${s:i+1:1}"
                if ! letter $p 0 && ! letter $q 0; then
                    if ((b == 0x7c)); then o+='|'; else o+='~'; fi
                    p=b
                    continue
                fi
            fi
            o+=${CAP[b - 0x60]}
        elif ((so && b >= 0x40)); then o+=${SML[b - 0x40]}
        else printf -v ch "\\$(printf '%03o' $b)"; o+=$ch
        fi
        ((p = b >= 32 ? b : 0))
    done
    KOI["$key"]="$so$o"
    OUT+=$o
    SO=so
}

chr() { # RES: the byte of code $1
    printf -v RES "\\$(printf '%03o' $(($1 & 255)))"
}

cur() { # ESC Y with the bytes the program gave: row+32, column+32 (2754)
    local r c
    chr $1; r=$RES
    chr $2; c=$RES
    koi $'\eY'"$r$c"
}

putc() { # a character by its code
    chr $1
    koi "$RES"
}

num() { # 2644: four digits, the first zeros as spaces
    local -i v=$1 k d
    local s=''
    for ((k = 0; k < 4; k++)); do
        d=0
        while ((v -= 10, v >= 0)); do ((d++)); done
        chr $((v + 8#72)); s=$RES$s
        v=d
    done
    for ((k = 0; k < 3; k++)); do
        [[ ${s:k:1} == 0 ]] || break
        s=${s:0:k}' '${s:k+1}
    done
    koi "$s"
}

flush() {
    printf '%s' "$OUT"
    SCREEN+=$OUT
    OUT=''
}

cls() { # ESC H ESC J (13706)
    flush
    SCREEN=''
    koi "$T_13716"
}

marker() {
    [[ $TEST == 1 ]] && { flush; printf '\037%s' "$1"; }
}

# ---------------------------------------------------------------------- time
# from https://blog.dhampir.no/content/sleeping-without-a-subprocess-in-bash-and-how-to-sleep-forever
snore() {
    local IFS
    [[ -n "${_snore_fd:-}" ]] || { exec {_snore_fd}<> <(:); } 2>/dev/null ||
    {
        local fifo
        fifo=$(mktemp -u)
        mkfifo -m 700 "$fifo"
        exec {_snore_fd}<>"$fifo"
        rm "$fifo"
    }
    read ${1:+-t "$1"} -u $_snore_fd || :
}

NOW=0
now_us() {
    local t=${EPOCHREALTIME:-}
    if [[ -n $t ]]; then NOW=$((10#${t/[.,]/})); else NOW=$(($(date +%s) * 1000000)); fi
}

# The time of the original: a DVK ran 500000 instructions a second; RT-11's .TTYIN with no key took 111
# of them, a poll of the program 114; the line took 10 bits a character and RT-11 kept 64 of them.
# MT: the program's time, LF: when the line has sent everything, LAST: the time shown (microseconds).
declare -i INSTR=0 MT=0 LF=0 LAST=0 T0=0
pace() {
    flush
    [[ $TEST == 1 ]] && { NCH=0 INSTR=0; return; }
    local -i ct=$((10000000 / BAUD)) target d
    ((MT += INSTR * 2, INSTR = 0))
    ((NCH)) && ((LF = (LF > MT ? LF : MT) + NCH * ct, NCH = 0, MT = MT > LF - 65 * ct ? MT : LF - 65 * ct))
    ((target = MT > LF ? MT : LF, d = target - LAST))
    if [[ -n ${EPOCHREALTIME:-} ]]; then
        now_us
        ((T0 == 0 || NOW - T0 - LAST > 500000)) && T0=$((NOW - LAST))
        ((d = T0 + target - NOW))
    fi
    LAST=$target
    ((d > 0)) && snore "$((d / 1000000)).$(printf '%06d' $((d % 1000000)))"
}

resync() { ((MT = LF = LAST = T0 = 0)); }

# ---------------------------------------------------------------------- keys
# a key as the KOI-7 keyboard sent it in the Latin register: letters as capitals; a Cyrillic letter as the
# Latin one of its key (Ф is F); the arrow keys as ESC A..D, as the 15IE-00-013 sent them
KEYQ=''                                           # keys read but not yet taken (bytes)
KEYMAP=(65 66 87 71 68 69 86 90 73 74 75 76 77 78 79 80 82 83 84 85 70 72 67 94 91 93 95 89 88 92 64 81)
read_keys() { # what was typed, into KEYQ
    local k k2 k3
    local -i b b1 cp
    while read -t 0 && IFS= read -r -n1 -d '' k; do
        printf -v b '%d' "'$k"
        if ((b == 0xd0 || b == 0xd1)); then
            IFS= read -r -n1 -d '' -t 0.05 k2 || continue
            printf -v b1 '%d' "'$k2"
            ((cp = (b & 0x1f) << 6 | (b1 & 0x3f), cp == 0x401 || cp == 0x451 ? (cp = 0x415) : 0,
              cp >= 0x430 && cp < 0x450 ? (cp -= 0x20) : 0))
            ((cp >= 0x410 && cp < 0x430)) && { chr ${KEYMAP[cp - 0x410]}; KEYQ+=$RES; }
        elif ((b >= 0x80)); then
            :
        elif [[ $k == $'\e' ]]; then
            IFS= read -r -n1 -d '' -t 0.05 k2 || { KEYQ+=$'\e'; continue; }
            if [[ $k2 == [[O] ]]; then
                IFS= read -r -n1 -d '' -t 0.05 k3 || continue
                case $k3 in
                    A | B | C | D) KEYQ+=$'\e'$k3 ;;
                    H) KEYQ+=7 ;; F) KEYQ+=1 ;; E) KEYQ+=5 ;;
                    [1-6]) IFS= read -r -n1 -d '' -t 0.05 k2
                        case $k3 in 1) KEYQ+=7 ;; 4) KEYQ+=1 ;; 5) KEYQ+=9 ;; 6) KEYQ+=3 ;; esac ;;
                esac
            else
                KEYQ+=$'\e'$k2
            fi
        elif [[ $k == $'\n' ]]; then
            KEYQ+=$'\r'
        else
            [[ $k == [a-z] ]] && k=${k^^}
            KEYQ+=$k
        fi
    done
}

KEY=-1 # the code of the key taken, -1: none
take_key() { # a key, if there is one (.TTYIN with the carry set when none)
    read_keys
    if [[ -n $KEYQ ]]; then
        printf -v KEY '%d' "'${KEYQ:0:1}"
        KEYQ=${KEYQ:1}
    else
        KEY=-1
    fi
}

script_next() { # kind -> ITEM, the next script item of that kind, or the end of the run
    ((${#SCRIPT[@]})) || exit 0
    ITEM=${SCRIPT[0]}
    [[ ${ITEM%%:*} == "$1" ]] || exit 0
    SCRIPT=("${SCRIPT[@]:1}")
    ITEM=${ITEM#*:}
}

script_key() { # the code of \ooo or a character
    if [[ $1 == \\[0-7][0-7][0-7] ]]; then KEY=$((8#${1:1})); else printf -v KEY '%d' "'$1"; fi
}

wait_key() { # a key, waiting for it (.TTYIN, BCS .-2)
    marker K
    if [[ $TEST == 1 ]]; then
        script_next k
        script_key "$ITEM"
        return
    fi
    pace
    while true; do
        take_key
        ((KEY >= 0)) && break
        snore 0.02
    done
    resync
}

# ---------------------------------------------------------------------- texts
# the program's texts, as its bytes (KOI-7: Cyrillic letters are Latin ones after SO), each with how the
# terminal showed it (as it would after SI; some are printed after SO), named by their addresses
# 
T_2746=$''
# {Y}
T_2774=$'\033Y'
# {22,20}ВАМ НУЖНА ИНСТРУКЦИЯ ? [Y..N]
T_5024=$'\016\033Y64wam nuvna instrukciq ?\017 [Y..N]'
# {22,24}НАЖМИТЕ ЛЮБУЮ КЛАВИШУ
T_5070=$'\016\033Y68navmite l`bu` klawi{u\017'
# {20,18}Автор: Салихов Л.В. Шк.604      {2,48}(C) ABH ЦОРП.    {10,6} ****   *****   ******   ****  ******** **  ** **** **  **   **{13,13}*******   ***** ******** *******  **   **   ***** **{9,6}**  **  **  **  **  **  **  **  **  **  **  ** **  ***  **   **{14,13}**   **  **  ** *  **  * **    ** **   **  **  ** ******{8,6}    **  **  **  **          **  **  **  **  ** **  ***  ***  **{15,13}**   ** **   **    **    **    **  ****** **   ** **   **{7,6}  ***   *****   *****     ***   **  **  ****** **** **  ** * **{16,13}**   ** *******    **    *******       ** **   ** **   **{6,6}    **  **  **  **          **  **  **  **  ** **   **  **  ***{17,13}**   ** **   **    **    **        *****  **   ** ******{5,6}**  **  **  **  **  **  **  **   ** **  **  ** **   **  **   **{4,6} ****   *****   ******   ****    *****  **  ** **   **  ** * **{10,0}{K}{13,0}{K}{9,0}{K}{14,0}{K}{8,0}{K}{15,0}{K}{7,0}{K}{16,0}{K}{6,0}{K}{17,0}{K}{5,0}{K}{4,0}{K}
T_5124=$'\033Y42\016aWTOR: sALIHOW l.w. {K.604      \017\033Y"P(C) ABH corp.    \033Y*& ****   *****   ******   ****  ******** **  ** **** **  **   **\033Y--*******   ***** ******** *******  **   **   ***** **\033Y)&**  **  **  **  **  **  **  **  **  **  **  ** **  ***  **   **\033Y.-**   **  **  ** *  **  * **    ** **   **  **  ** ******\033Y(&    **  **  **  **          **  **  **  **  ** **  ***  ***  **\033Y/-**   ** **   **    **    **    **  ****** **   ** **   **\033Y\'&  ***   *****   *****     ***   **  **  ****** **** **  ** * **\033Y0-**   ** *******    **    *******       ** **   ** **   **\033Y&&    **  **  **  **          **  **  **  **  ** **   **  **  ***\033Y1-**   ** **   **    **    **        *****  **   ** ******\033Y%&**  **  **  **  **  **  **  **   ** **  **  ** **   **  **   **\033Y$& ****   *****   ******   ****    *****  **  ** **   **  ** * **\033Y* \033K\033Y- \033K\033Y) \033K\033Y. \033K\033Y( \033K\033Y/ \033K\033Y\' \033K\033Y0 \033K\033Y& \033K\033Y1 \033K\033Y% \033K\033Y$ \033K'
# {7,20}В В Е Д И Т Е   С В О Й   К Л А С С{9,24}1. Зеленый курсант{10,24}2. Звездный капитан сверхсрочник{11,24}3. Старый галактический волк{12,24}4. АДМИРАЛ В ОТСТАВКЕ{H}
T_6727=$'\016\033Y\'4w w e d i t e   s w o j   k l a s s\033Y)81. zELENYJ KURSANT\033Y*82. zWEZDNYJ KAPITAN SWERHSRO^NIK\033Y+83. sTARYJ GALAKTI^ESKIJ WOLK\033Y,84. admiral w otstawke\017\033H'
# {2,21}И Г Р А   О К О Н Ч Е Н А{8,16}
T_7330=$'\016\033Y"5i g r a   o k o n ~ e n a\033Y(0'
# ПОЗДРАВЛЯЮ !! ВСЕ КЛИНГОНЫ УНИЧТОЖЕНЫ
T_7373=$'pozdrawlq` !! wse klingony uni~toveny'
# ВАМ НЕ ХВАТИЛО ВРЕМЕНИ ДЛЯ ПОБЕДЫ
T_7441=$'wam ne hwatilo wremeni dlq pobedy'
# ВЫ РАСТРАТИЛИ ВСЮ ЭНЕРГИЮ КОРАБЛЯ
T_7503=$'wy rastratili ws` |nergi` korablq'
# ГЕЛИОС SGOREL W KWADRANTE СВЕРХНОВОЙ
T_7545=$'gelios SGOREL W KWADRANTE swerhnowoj'
# ГЕЛИОС PROWALILSQ W ЧЕРНУЮ ДЫРУ
T_7612=$'gelios PROWALILSQ W ~ernu` dyru'
# ПОЗОР! ВY NEOSTOROVNO WREZALISX W MINU
T_7652=$'pozor! wY NEOSTOROVNO WREZALISX W MINU'
# ВY TRIVDY NEPRAWILXNO WWELI PAROLX
T_7721=$'wY TRIVDY NEPRAWILXNO WWELI PAROLX'
# В REZULXTATE RABOTY \"ЛУЧА СМЕРТИ\"{10,20}ГЕЛИОС RASSYPALSQ NA ATOMY
T_7764=$'w REZULXTATE RABOTY "lu~a smerti"\033Y*4gelios RASSYPALSQ NA ATOMY'
# МOLODEC, KURSANT! ГOTOWX NOWYE POGONY!
T_10064=$'mOLODEC, KURSANT! gOTOWX NOWYE POGONY!'
# НU ^TOV, KAK WSEGDA SDELANO WSE HORO[O I OSNOWATELXNO.
T_10133=$'nU ^TOV, KAK WSEGDA SDELANO WSE HORO[O I OSNOWATELXNO.'
# ПOBEDA NELEGKAQ NO GOTOWTESX K NOWYM PRIKL@^ENIQM.
T_10222=$'pOBEDA NELEGKAQ NO GOTOWTESX K NOWYM PRIKL@^ENIQM.'
# АDMIRAL ! ВY KAK WSEGDA W FORME! ГODY ВAM NE POMEHA!
T_10305=$'aDMIRAL ! wY KAK WSEGDA W FORME! gODY wAM NE POMEHA!'
# КAKOJ ВY KURSANT, ВY SALAGA-NEDOU^KA
T_10372=$'kAKOJ wY KURSANT, wY SALAGA-NEDOU^KA'
# ХORO[O ^TO ВY POGIBLI. ВEK ВAM NE WIDATX POWY[ENIQ.
T_10437=$'hORO[O ^TO wY POGIBLI. wEK wAM NE WIDATX POWY[ENIQ.'
# КAKOJ ВY WOLK, DA WY DALX[E 10 PARSEK OT ЗEMLI NE LETALI!
T_10523=$'kAKOJ wY WOLK, DA WY DALX[E 10 PARSEK OT zEMLI NE LETALI!'
# ВY O[IBLISX, ВY NE ADMIRAL,A VALKIJ STARIKA[KA!
T_10615=$'wY O[IBLISX, wY NE ADMIRAL,A VALKIJ STARIKA[KA!'
# ########################  -ЛОКАТОР БЛИЖНЕГО ОБЗОРА-/#{1,23}#   / *-+-+-+-+-+-+-+-+-* \\/#{2,23}#   1 Э{2,47}Э 1/#{3,23}#   2 Э{3,47}Э 2/#{4,23}#   3 Э{4,47}Э 3/#{5,23}#   4 Э{5,47}Э 4/#{6,23}#   5 Э{6,47}Э 5/#{7,23}#   6 Э{7,47}Э 6/#{8,23}#   7 Э{8,47}Э 7/########################   8 Э{9,47}Э 8/ЭЧЧЧЧЧЧЧЧЧЧЧЧЧЧЧЧЧЧЧЧЧЧЭ   \\ *-+-+-+-+-+-+-+-+-* //Э{11,23}Э    \\  1 2 3 4 5 6 7 8  //Э{12,23}Э/Э{13,23}Э/Э{14,23}Э/Э{15,23}Э/Э______________________Э/{N}  ++++++++++++++++++++/ +{19,22}+/ + - - - - -- - - - - +/ +{21,22}+/ +{22,22}+/  ++++++++++++++++++++{2,5}ВРЕМЯ.....{3,5}ЭНЕРГИЯ...{11,1}=== ЗАЩИТНОЕ  ПОЛЕ ==={12,2}0%......50%.....100% {19,7}КЛИНГОНОВ{21,4}ОСТАЛОСЬ   :{22,4}УНИЧТОЖЕНО :{15,5}ТОРПЕДЫ:
T_10750=$'\016########################  -lokator blivnego obzora-\012\015\017#\033Y!7#   / *-+-+-+-+-+-+-+-+-* \\\012\015#\033Y"7#   1 |\033Y"O| 1\012\015#\033Y#7#   2 |\033Y#O| 2\012\015#\033Y$7#   3 |\033Y$O| 3\012\015#\033Y%7#   4 |\033Y%O| 4\012\015#\033Y&7#   5 |\033Y&O| 5\012\015#\033Y\'7#   6 |\033Y\'O| 6\012\015#\033Y(7#   7 |\033Y(O| 7\012\015########################   8 |\033Y)O| 8\012\015|~~~~~~~~~~~~~~~~~~~~~~|   \\ *-+-+-+-+-+-+-+-+-* /\012\015|\033Y+7|    \\  1 2 3 4 5 6 7 8  /\012\015|\033Y,7|\012\015|\033Y-7|\012\015|\033Y.7|\012\015|\033Y/7|\012\015|______________________|\015\012\012  ++++++++++++++++++++\015\012 +\033Y36+\015\012 + - - - - -- - - - - +\015\012 +\033Y56+\015\012 +\033Y66+\015\012  ++++++++++++++++++++\016\033Y"%wremq.....\033Y#%|nergiq...\033Y+!=== za}itnoe  pole ===\033Y,"0%......50%.....100% \033Y3\'klingonow\033Y5$ostalosx   :\033Y6$uni~toveno :\033Y/%torpedy:\017'
# {0,51}{K}{1,51}{K}    Координаты  ГЕЛИОСА{2,51}{K}   ЧЧЧЧЧЧЧЧЧЧЧЧЧЧЧЧЧЧЧЧЧ{3,51}{K}   Сектор.........{4,51}{K}   Квадрант.......{5,51}{K}___________________________{6,51}{K}! Локатор дальнего обзора !{7,51}{K}ЭЧЧЧЧЧЧЧЧЧЧЧЧЧЧЧЧЧЧЧЧЧЧЧЧЧЭ{8,51}{K} █{8,76}█{9,51}{K} █{9,76}█{10,51}{K} █{10,76}█{11,51}{K}Э_________________________Э
T_12326=$'\033Y S\033K\016\033Y!S\033K    kOORDINATY  geliosa\017\033Y"S\033K   ~~~~~~~~~~~~~~~~~~~~~\016\033Y#S\033K   sEKTOR.........\033Y$S\033K   kWADRANT.......\017\033Y%S\033K___________________________\016\033Y&S\033K! lOKATOR DALXNEGO OBZORA !\017\033Y\'S\033K|~~~~~~~~~~~~~~~~~~~~~~~~~|\033Y(S\033K \177\033Y(l\177\033Y)S\033K \177\033Y)l\177\033Y*S\033K \177\033Y*l\177\033Y+S\033K|_________________________|'
# {5,51}{K}___________________________{6,51}{K}! Локатор дальнего обзора !{7,51}{K}ЭЧЧЧЧЧЧЧЧЧЧЧЧЧЧЧЧЧЧЧЧЧЧЧЧЧЭ{8,51}{K} █{8,76}█{9,51}{K} █{9,76}█{10,51}{K} █{10,76}█{11,51}{K}Э_________________________Э
T_12513=$'\033Y%S\033K___________________________\016\033Y&S\033K! lOKATOR DALXNEGO OBZORA !\017\033Y\'S\033K|~~~~~~~~~~~~~~~~~~~~~~~~~|\033Y(S\033K \177\033Y(l\177\033Y)S\033K \177\033Y)l\177\033Y*S\033K \177\033Y*l\177\033Y+S\033K|_________________________|'
# {11,51}{K} -------------------------{10,51}{K}  дальнего обзора..{9,51}{K}  ближнего обзора..{8,51}{K} ЛОКАТОРЫ:{7,51}{K}  Фотонные торпеды.{6,51}{K}  Фазеры...........{5,51}{K} -------------------------{4,51}{K}  импульсный.......{3,51}{K}  фотонный.........{2,51}{K} ДВИГАТЕЛИ:{1,51}{K}  ЧЧЧЧЧЧЧЧЧЧЧЧЧЧЧЧЧЧЧЧЧЧЧ{0,51}{K}   Д И А Г Н О С Т И К А
T_13214=$'\033Y+S\033K -------------------------\016\033Y*S\033K  DALXNEGO OBZORA..\033Y)S\033K  BLIVNEGO OBZORA..\033Y(S\033K lokatory:\033Y\'S\033K  fOTONNYE TORPEDY.\033Y&S\033K  fAZERY...........\033Y%S\033K -------------------------\033Y$S\033K  IMPULXSNYJ.......\033Y#S\033K  FOTONNYJ.........\033Y"S\033K dwigateli:\017\033Y!S\033K  ~~~~~~~~~~~~~~~~~~~~~~~\016\033Y S\033K   d i a g n o s t i k a\017'
# {H}{J}
T_13716=$'\033H\033J'
# {23,24}{K}{22,24}{K}{21,24}{K}{20,24}{K}{19,24}{K}{18,24}{K}{17,24}{K}{16,24}{K}{15,24}{K}{14,24}{K}{13,24}{K}{13,24}
T_13734=$'\033Y78\033K\033Y68\033K\033Y58\033K\033Y48\033K\033Y38\033K\033Y28\033K\033Y18\033K\033Y08\033K\033Y/8\033K\033Y.8\033K\033Y-8\033K\033Y-8'
# {3,69}
T_14406=$'\033Y#e'
# {6,2}ИМПУЛЬСНЫЙ ДВИГАТЕЛЬ{7,7}НЕИСПРАВЕН
T_14512=$'\033Y&"impulxsnyj dwigatelx\033Y\'\'neisprawen\017'
# {6,3}ФОТОННЫЙ ДВИГАТЕЛЬ{7,7}НЕИСПРАВЕН
T_14562=$'\033Y&#fotonnyj dwigatelx\033Y\'\'neisprawen\017'
# {5,8}ВНИМАНИЕ{7,2}АВАРИЙНОЕ ТОРМОЖЕНИЕ
T_14630=$'\033Y%(wnimanie\033Y\'"awarijnoe tormovenie\017'
# {6,9}ФАЗЕРЫ{7,7}НЕИСПРАВНЫ
T_14676=$'\033Y&)fazery\033Y\'\'neisprawny\017'
# {5,8}ВНИМАНИЕ{6,3}В СЕКТОРЕ КЛИНГОНЫ{7,6}НЕ ОБНАРУЖЕНЫ
T_14730=$'\033Y%(wnimanie\033Y&#w sektore klingony\033Y\'&ne obnaruveny\017'
# {6,4}ФОТОННЫЕ ТОРПЕДЫ{7,7}НЕИСПРАВНЫ
T_15015=$'\033Y&$fotonnye torpedy\033Y\'\'neisprawny\017'
# {5,7}НEISPRAWNYH{7,6}USTROJSTW NET
T_15061=$'\033Y%\'nEISPRAWNYH\033Y\'&USTROJSTW NET\017'
# {5,8}ВНИМАНИЕ{7,2}ПРОИЗВЕДЕНА СТЫКОВКА
T_15123=$'\033Y%(wnimanie\033Y\'"proizwedena stykowka\017'
# {6,3}КОРАБЛЬ ОТСТЫКОВАН
T_15171=$'\033Y&#korablx otstykowan\017'
# {6,6}ГЕЛИОС NA BAZE
T_15221=$'\033Y&&gelios NA BAZE\017'
# {5,8}ВНИМАНИЕ{7,3}БАЗА НЕ ОБНАРУЖЕНА
T_15245=$'\033Y%(wnimanie\033Y\'#baza ne obnaruvena\017'
# {5,8}ОПАСНОСТЬ{7,2}В КВАДРАНТЕ КЛИНГОНЫ
T_15311=$'\033Y%(opasnostx\033Y\'"w kwadrante klingony\017'
# {5,2}ГЕЛИОС НЕ СОСТЫКОВАН{7,8}С БАЗОЙ
T_15360=$'\033Y%"gelios ne sostykowan\033Y\'(s bazoj\017'
# {5,3}ФОТОННЫЕ ТОРПЕДЫ{7,7}ИСЧЕРПАНЫ
T_15425=$'\033Y%#fotonnye torpedy\033Y\'\'is~erpany\017'
# {5,8}ИМПУЛЬСЫ{7,5}ИЗРАСХОДОВАНЫ
T_15470=$'\033Y%(impulxsy\033Y\'%izrashodowany\017'
# {5,3}О П А С Н О С Т Ь{7,2}ОСТАЛОСЬ МАЛО ЭНЕРГИИ
T_15527=$'\033Y%#o p a s n o s t x\033Y\'"ostalosx malo |nergii\017'
# {5,4}В Н И М А Н И Е{7,2}ОСТАЛОСЬ МАЛО ВРЕМЕНИ
T_15607=$'\033Y%$w n i m a n i e\033Y\'"ostalosx malo wremeni\017'
# {5,4}В Н И М А Н И Е{7,2}СОВЕРШЕНО НАПАДЕНИЕ
T_15665=$'\033Y%$w n i m a n i e\033Y\'"sower{eno napadenie\017'
# {6,2}OBSTANOWKA SPOKOJNAQ
T_15741=$'\033Y&"OBSTANOWKA SPOKOJNAQ\017'
# {Y}
T_15773=$'\033Y'
# {2,31}               {3,31} Л О К А Т О Р {4,31}               {5,31}      Н Е      {6,31}               {7,31}Р А Б О Т А Е Т{8,31}               {9,31}               
T_16410=$'\033Y"?               \016\033Y#? l o k a t o r \033Y$?               \033Y%?      n e      \033Y&?               \033Y\'?r a b o t a e t\033Y(?               \033Y)?               \017'
#   
T_17120=$'  '
# {8,60} {8,68} 
T_17130=$'\033Y(\\ \033Y(d '
# {8,55}   Л О К А Т О Р   {9,55}        Н Е        {10,55}  Р А Б О Т А Е Т  
T_17144=$'\033Y(W\016   l o k a t o r   \033Y)W        n e        \033Y*W  r a b o t a e t  \017'
# Э ... 
T_17606=$'| ... '
# {13,35}К А Р Т А   Г А Л А К Т И К И
T_17616=$'\033Y-C\016k a r t a   g a l a k t i k i\017'
# {Y}
T_17662=$'\033Y'
# {Y}
T_17751=$'\033Y'
# [{C}{C}{C}]
T_17766=$'[\033C\033C\033C]'
# {14,27}М - Состояние двигателей{15,27}Ф - Атака фазером         Нажатие клавиш со стрелками{16,27}Т - Фотонные торпеды    включает ИМПУЛЬСНЫЙ ДВИГАТЕЛЬ{17,27}Л - \"Луч смерти\"{18,27}К - Карта галактики        Клавиши от 1 до 9 включают{19,27}З - Защитное поле        ФОТОННЫЙ ДВИГАТЕЛЬ{20,27}Р - Ремонт корабля{21,27}Б - Стыковка с базой{22,27}О - Отстыковка от базы{23,27}Д - Диагностика 
T_20072=$'\016\033Y.;m - sOSTOQNIE DWIGATELEJ\033Y/;f - aTAKA FAZEROM         nAVATIE KLAWI[ SO STRELKAMI\033Y0;t - fOTONNYE TORPEDY    WKL@^AET impulxsnyj dwigatelx\033Y1;l - "lU^ SMERTI"\033Y2;k - kARTA GALAKTIKI        kLAWI[I OT 1 DO 9 WKL@^A@T\033Y3;z - zA]ITNOE POLE        fotonnyj dwigatelx\033Y4;r - rEMONT KORABLQ\033Y5;b - sTYKOWKA S BAZOJ\033Y6;o - oTSTYKOWKA OT BAZY\033Y7;d - dIAGNOSTIKA \010\017'
# {16,30}Стрелка влево  - УМЕНЬШЕНИЕ защитного поля{17,30}Стрелка вправо - УВЕЛИЧЕНИЕ защитного поля{20,31}ВК - выход в основной режим{21,31}З  - возврат в режим защитного поля
T_20644=$'\016\033Y0>sTRELKA WLEWO  - umenx{enie ZA]ITNOGO POLQ\033Y1>sTRELKA WPRAWO - uweli~enie ZA]ITNOGO POLQ\033Y4?wk - WYHOD W OSNOWNOJ REVIM\033Y5?z  - WOZWRAT W REVIM ZA]ITNOGO POLQ\017'
# {16,28}Стрелки вверх-вниз   - выбор ремонтируемого устройства{17,28}Стрелки влево-вправо - выбор скорости ремонта{20,31}ВК - выход в основной режим{21,31}Р  - возврат в ремонт устройств
T_21111=$'\016\033Y0<sTRELKI WWERH-WNIZ   - WYBOR REMONTIRUEMOGO USTROJSTWA\033Y1<sTRELKI WLEWO-WPRAWO - WYBOR SKOROSTI REMONTA\033Y4?wk - WYHOD W OSNOWNOJ REVIM\033Y5?r  - WOZWRAT W REMONT USTROJSTW\017'
# {12,32}{K}{12,40}О С Н О В Н О Й  Р Е Ж И М
T_21426=$'\033Y,@\033K\033Y,H\016o s n o w n o j  r e v i m\017'
# {12,32}{K}{12,45}Ф А З Е Р Ы
T_21475=$'\033Y,@\033K\033Y,M\016f a z e r y\017'
# {12,32}{K}{12,36}Ф О Т О Н Н Ы Е  Т О Р П Е Д Ы
T_21525=$'\033Y,@\033K\033Y,D\016f o t o n n y e  t o r p e d y\017'
# {12,32}{K}{12,38}З А Щ И Т Н О Е  П О Л Е
T_21600=$'\033Y,@\033K\033Y,F\016z a } i t n o e  p o l e\017'
# {12,32}{K}{12,37}Р Е М О Н Т  У С Т Р О Й С Т В
T_21645=$'\033Y,@\033K\033Y,E\016r e m o n t  u s t r o j s t w\017'
#  --- --- -> ***
T_22514=$' --- --- -> ***'
# {0,51}{K} #########################{1,51}{K} #  НАПАДЕНИЕ НА ГЕЛИОС  #{2,51}{K} #{2,76}#{3,51}{K} #   КРД  УДАР ОТР  ДОСТ #{4,51}{K} # 1.{4,76}#{5,51}{K} # 2.{5,76}#{6,51}{K} # 3.{6,76}#{7,51}{K} # 4.{7,76}#{8,51}{K} # 5.{8,76}#{9,51}{K} # 6.{9,76}#{10,51}{K} # 7.{10,76}#{11,51}{K} #########################
T_22534=$'\033Y S\033K #########################\016\033Y!S\033K #  napadenie na gelios  #\033Y"S\033K #\033Y"l#\033Y#S\033K #   krd  udar otr  dost #\017\033Y$S\033K # 1.\033Y$l#\033Y%S\033K # 2.\033Y%l#\033Y&S\033K # 3.\033Y&l#\033Y\'S\033K # 4.\033Y\'l#\033Y(S\033K # 5.\033Y(l#\033Y)S\033K # 6.\033Y)l#\033Y*S\033K # 7.\033Y*l#\033Y+S\033K #########################'
# {5,51}{K}{6,51}{K}    * * * ВНИМАНИЕ * * *{7,51}{K}{8,51}{K} В секторе 1-1 СУПЕРКЛИНГОН{9,51}{K}      уничтожил БАЗУ{10,51}{K}{11,51}{K}
T_23512=$'\033Y%S\033K\016\033Y&S\033K    * * * wnimanie * * *\033Y\'S\033K\033Y(S\033K w SEKTORE 1-1 superklingon\033Y)S\033K      UNI^TOVIL bazu\017\033Y*S\033K\033Y+S\033K'
# {5,51}{K}+ + + + + + + + + + + + + +{6,51}{K}+   * * * ВНИМАНИЕ * * *  +{7,51}{K}+{7,77}+{8,51}{K}+ В секторе 0-0 обнаружена+{9,51}{K}+вспышка сверхновой звезды+{10,51}{K}+ УНИЧТОЖЕНО 0 КЛИНГОНОВ  +{11,51}{K}+ + + + + + + + + + + + + +
T_24066=$'\033Y%S\033K+ + + + + + + + + + + + + +\016\033Y&S\033K+   * * * wnimanie * * *  +\033Y\'S\033K+\033Y\'m+\033Y(S\033K+ w SEKTORE 0-0 OBNARUVENA+\033Y)S\033K+WSPY[KA SWERHNOWOJ ZWEZDY+\033Y*S\033K+ uni~toveno 0 klingonow  +\033Y+S\033K+ + + + + + + + + + + + + +\017'
# {5,51}{K}\$ \$ \$ \$ \$ \$ \$ \$ \$ \$ \$ \$ \$ \${6,51}{K}\$   * * * ВНИМАНИЕ * * *  \${7,51}{K}\$  С клингонами заключено \${8,51}{K}\$   временное перемирие   \${9,51}{K}\$  Все устройства ГЕЛИОСА \${10,51}{K}\$     ОТРЕМОНТИРОВАНЫ     \${11,51}{K}\$ \$ \$ \$ \$ \$ \$ \$ \$ \$ \$ \$ \$ \$
T_24536=$'\033Y%S\033K$ $ $ $ $ $ $ $ $ $ $ $ $ $\016\033Y&S\033K$   * * * wnimanie * * *  $\033Y\'S\033K$  s KLINGONAMI ZAKL@^ENO $\033Y(S\033K$   WREMENNOE PEREMIRIE   $\033Y)S\033K$  wSE USTROJSTWA geliosa $\033Y*S\033K$     otremontirowany     $\033Y+S\033K$ $ $ $ $ $ $ $ $ $ $ $ $ $\017'
# {14,27}ФОТОННЫЙ  ДВИГАТЕЛЬ   *************************{15,26}=====================  * ИМПУЛЬСНЫЙ  ДВИГАТЕЛЬ *{16,29}ЭНЕРГИЯ:            *************************{17,25}----------------------  *{17,73}*{18,25}Э 7    Э 8    Э 9    Э  *{18,73}*{19,25}Э------Э------Э------Э  *{19,73}*{20,25}Э 4    Э 5    Э 6    Э  *{20,73}*{21,25}Э------Э------Э------Э  *{21,73}*{22,25}Э 1    Э 2    Э 3    Э  *  <I>-{22,73}*{23,25}----------------------  *************************{18,52}ИМПУЛЬСЫ :
T_26140=$'\033Y.;\016fotonnyj  dwigatelx   *************************\033Y/:=====================  * impulxsnyj  dwigatelx *\033Y0=|nergiq:            *************************\017\033Y19----------------------  *\033Y1i*\033Y29| 7    | 8    | 9    |  *\033Y2i*\033Y39|------|------|------|  *\033Y3i*\033Y49| 4    | 5    | 6    |  *\033Y4i*\033Y59|------|------|------|  *\033Y5i*\033Y69| 1    | 2    | 3    |  *  <I>-\033Y6i*\033Y79----------------------  *************************\033Y2T\016impulxsy :\017'
# {20,51} Накопитель ВКЛЮЧЕН {22,57}выключить
T_27022=$'\033Y4S\016 nAKOPITELX wkl`~en \033Y6YWYKL@^ITX'
# {21,52}РАСХОД ЭНЕРГИИ: 36
T_27071=$'\033Y5Trashod |nergii: 36\017'
# {21,52}ИMPULXSY NAKOPLENY
T_27121=$'\033Y5TiMPULXSY NAKOPLENY\017'
# {20,51}Накопитель импульсов{21,52}     ВЫКЛЮЧЕН     {22,57}включить 
T_27151=$'\033Y4S\016nAKOPITELX IMPULXSOW\033Y5T     wykl`~en     \033Y6YWKL@^ITX \017'
# {20,36} {Y}
T_27424=$'\033Y4D \033Y'
# {14,38}М Е З О Р А Т   Э Н Е Р Г И И-[    ]{15,28}___________0----20---40---60---80---100_______{16,28}Э 1 Э{17,28}Э 2 Э{18,28}Э 3 Э{19,28}Э 4 Э{20,28}Э 5 Э{21,28}Э 6 Э{22,28}Э 7 Э{23,28}ЧЧЧЧЧЧЧЧЧЧЧ0----20---40---60---80---100ЧЧЧЧЧЧЧ
T_31017=$'\033Y.F\016m e z o r a t   | n e r g i i\017-[    ]\033Y/<___________0----20---40---60---80---100_______\033Y0<| 1 |\033Y1<| 2 |\033Y2<| 3 |\033Y3<| 4 |\033Y4<| 5 |\033Y5<| 6 |\033Y6<| 7 |\033Y7<~~~~~~~~~~~0----20---40---60---80---100~~~~~~~'
#  :{K}
T_31335=$' :\033K'
# {K} КЛИНГОН   У Н И Ч Т О Ж Е Н
T_31342=$'\016\033K klingon   u n i ~ t o v e n\017'
# {K} КЛИНГОН  Н Е Д О Б И Т 
T_31403=$'\016\033K klingon  n e d o b i t \017'
# {K}Отмена атаки
T_31440=$'\016\033KoTMENA ATAKI\017'
# {15,27}КУРС ТОРПЕДНОЙ АТАКИ{19,49}*************************{20,49}*   РЕЗУЛЬТАТ СТРЕЛЬБЫ  *{21,49}*{21,73}*{22,49}*{22,73}*{23,49}*************************{17,29}/ЧЧЧЧЧЧ+ЧЧЧЧЧЧ\\{18,28}/   7   8   9   \\{19,27}Э      \\ Э /      Э{20,28}+ 4 ----+---- 6 +{21,27}Э      / Э \\      Э{22,28}\\   1   2   3   /{23,29}\\______+______/
T_32614=$'\033Y/;\016kurs torpednoj ataki\033Y3Q*************************\033Y4Q*   rezulxtat strelxby  *\033Y5Q*\033Y5i*\033Y6Q*\033Y6i*\033Y7Q*************************\017\033Y1=/~~~~~~+~~~~~~\\\033Y2</   7   8   9   \\\033Y3;|      \\ | /      |\033Y4<+ 4 ----+---- 6 +\033Y5;|      / | \\      |\033Y6<\\   1   2   3   /\033Y7=\\______+______/'
# {15,50}ТОРПЕДА ГОТОВА К ПУСКУ  {16,52}ВВЕДИТЕ КУРС АТАКИ{18,52}<5>- отмена атаки{22,53}                  
T_33245=$'\033Y/R\016torpeda gotowa k pusku  \033Y0Twwedite kurs ataki\033Y2T<5>- OTMENA ATAKI\017\033Y6U                  '
# {15,50}ТОРПЕДНАЯ АТАКА ОТМЕНЕНА{16,52}{K}{18,52}{K}
T_33405=$'\033Y/R\016torpednaq ataka otmenena\017\033Y0T\033K\033Y2T\033K'
# {15,50} # # В Ы С Т Р Е Л # #  {16,52}Торпеда стартовала{18,52}{K}
T_33460=$'\033Y/R\016 # # w y s t r e l # #  \033Y0TtORPEDA STARTOWALA\033Y2T\033K'
# {22,53}ТОРПЕДА  ПРОМАЗАЛА
T_33552=$'\033Y6Utorpeda  promazala\017'
# {22,53}КЛИНГОН  УНИЧТОЖЕН
T_33602=$'\033Y6Uklingon  uni~toven\017'
# {22,54}УНИЧТОЖЕНА БАЗА
T_33632=$'\033Y6Vuni~tovena baza\017'
# {22,53}ПОПАДАНИЕ В ЗВЕЗДУ
T_33657=$'\033Y6Upopadanie w zwezdu\017'
# {22,54}ТОРПЕДА ПОГЛОЩЕНА
T_33707=$'\033Y6Vtorpeda poglo}ena\017'
# {22,53}СУПЕРКЛИНГОН РАНЕН
T_33736=$'\033Y6Usuperklingon ranen\017'
# {22,53}СУПЕРКЛИНГОН УБИТ
T_33766=$'\033Y6Usuperklingon ubit\017'
# {20,25}{K}{Y,52}
T_34366=$'\033Y49\033K\033Y4'
# {14,26}Текущее значение :{15,26}Расход энергии   :{18,26}<- З Н А Ч Е Н И Е  З А Щ И Т Н О Г О  П О Л Я ->{19,25}!====!====!====!====!====!====!====!====!====!====!{21,25}!====!====!====!====!====!====!====!====!====!====!{22,25}0%  10%  20%  30%  40%  50%  60%  70%  80%  90%  100%
T_34402=$'\033Y.:\016tEKU]EE ZNA^ENIE :\033Y/:rASHOD \\NERGII   :\033Y2:<- z n a ~ e n i e  z a } i t n o g o  p o l q ->\017\033Y39!====!====!====!====!====!====!====!====!====!====!\033Y59!====!====!====!====!====!====!====!====!====!====!\033Y690%  10%  20%  30%  40%  50%  60%  70%  80%  90%  100%'
# {15,52}   {14,52}<--{22,29} {22,29}█
T_35624=$'\033Y/T   \033Y.T<--\033Y6= \033Y6=\177'
# {13,58}Скорость Расход{14,27}ЛОКАТОР БЛИЖНЕГО ОБЗОРА:     :{15,27}ЛОКАТОР ДАЛЬНЕГО ОБЗОРА:     :{16,27}ФОТОННЫЕ ТОРПЕДЫ       :     :{17,27}ФАЗЕРЫ                 :     :{18,27}ФОТОННЫЙ ДВИГАТЕЛЬ     :     :{19,27}ИМПУЛЬСНЫЙ ДВИГАТЕЛЬ   :     :{21,31}Скорость ремонта{21,52}РАСХОД ЭНЕРГИИ:{20,66}ЧЧЧЧЧЧЧ{22,27}<-                     ->{23,29}0---1---2---3---4---5
T_35655=$'\033Y-Z\016sKOROSTX rASHOD\033Y.;lokator blivnego obzora:     :\033Y/;lokator dalxnego obzora:     :\033Y0;fotonnye torpedy       :     :\033Y1;fazery                 :     :\033Y2;fotonnyj dwigatelx     :     :\033Y3;impulxsnyj dwigatelx   :     :\033Y5?sKOROSTX REMONTA\033Y5Trashod |nergii:\017\033Y4b~~~~~~~\033Y6;<-                     ->\033Y7=0---1---2---3---4---5'
# {5,51}{K}{6,51}{K} АВТОМАТИЧЕСКИЙ ЗАПРАВЩИК{7,51}{K} =-----------------------={8,51}{K}=  Произведена дозаправка ={9,51}{K}=    ЭНЕРГИЯ : +1000      ={10,51}{K}=    ТОРПЕДЫ : +3         ={11,51}{K} =========================
T_37326=$'\033Y%S\033K\016\033Y&S\033K awtomati~eskij zapraw}ik\033Y\'S\033K =-----------------------=\033Y(S\033K=  pROIZWEDENA DOZAPRAWKA =\033Y)S\033K=    |nergiq : +1000      =\033Y*S\033K=    torpedy : +3         =\033Y+S\033K =========================\017'
# {5,51}{K}{6,51}{K}            БАЗА{7,51}{K} =------------------------={8,51}{K}=     ЭНЕРГИЯ : 4000       ={9,51}{K}=     ТОРПЕДЫ : 10         ={10,51}{K}=  СИСТЕМЫ ОТРЕМОНТИРОВАНЫ ={11,51}{K} ==========================
T_37641=$'\033Y%S\033K\016\033Y&S\033K            baza\033Y\'S\033K =------------------------=\033Y(S\033K=     |nergiq : 4000       =\033Y)S\033K=     torpedy : 10         =\033Y*S\033K=  sistemy otremontirowany =\033Y+S\033K ==========================\017'
# {Y}
T_41344=$'\033Y'
# {17,28}В Н И М А Н И Е ! \"ЛУЧ СМЕРТИ\" не исследован{19,28}Если вы желаете его применить введите ПАРОЛЬ{12,32}{K}{22,34}{K}
T_41716=$'\033Y1<\016w n i m a n i e ! "lu~ smerti" NE ISSLEDOWAN\033Y3<\016eSLI WY VELAETE EGO PRIMENITX WWEDITE parolx\033Y,@\033K\033Y6B\033K\017'
# {22,37}=== ОТМЕНА ВКЛЮЧЕНИЯ ЛУЧА ===
T_42076=$'\033Y6E\016=== otmena wkl`~eniq lu~a ===\017'
# {22,37}=== ПАРОЛЬ  НЕПРАВИЛЬНЫЙ ===
T_42142=$'\033Y6E\016=== parolx  neprawilxnyj ===\017'
# {22,36}=== ЛУЧ СМЕРТИ НЕ ВКЛЮЧИЛСЯ ===
T_42205=$'\033Y6D=== lu~ smerti ne wkl`~ilsq ===\017'
# {15,27}Началась подготовка к применению \"ЛУЧА СМЕРТИ\"
T_42252=$'\033Y/;\016nA^ALASX PODGOTOWKA K PRIMENENI@ "lu~a smerti"'
# {17,33}ЭKIPAV UKRYLSQ W UBEVI]AH
T_42336=$'\033Y1A|KIPAV UKRYLSQ W UBEVI]AH'
# {18,33}ЗA]ITNYE USTROJSTWA PODGOTOWLENY
T_42374=$'\033Y2AzA]ITNYE USTROJSTWA PODGOTOWLENY'
# {19,33}СILOWOE POLE WKL@^ENO
T_42441=$'\033Y3AsILOWOE POLE WKL@^ENO'
# {21,28}ГЕЛИОС GOTOW K PRIMENENI@ \"ЛУЧА СМЕРТИ\"
T_42473=$'\033Y5<gelios GOTOW K PRIMENENI@ "lu~a smerti"'
# {16,69}*****{17,72}*{18,71}**{19,73}*{20,69}****
T_42547=$'\033Y0e*****\033Y1h*\033Y2g**\033Y3i*\033Y4e****'
# {16,69} *** {17,69}*   *{18,71} *{19,70}*   {20,69}*****
T_42611=$'\033Y0e *** \033Y1e*   *\033Y2g *\033Y3f*   \033Y4e*****'
# {16,70} * {17,69} **  {18,71}* {19,70} *{20,69} *** 
T_42663=$'\033Y0f * \033Y1e **  \033Y2g* \033Y3f *\033Y4e *** '
# {16,70}*** {17,69}*   *{18,69}*   *{19,69}*   *{20,70}***
T_42731=$'\033Y0f*** \033Y1e*   *\033Y2e*   *\033Y3e*   *\033Y4f***'
# {14,36}\"ЛУЧ СМЕРТИ\"   ЗАРАБОТАЛ !!
T_43004=$'\033Y.D"lu~ smerti"   zarabotal !!'
# {16,37}*** О П А С Н О С Т Ь ***
T_43044=$'\033Y0E*** o p a s n o s t x ***'
# {16,37}--- O P A S N O S T X ---
T_43102=$'\033Y0E--- O P A S N O S T X ---'
# {18,29}В ГАЛАКТИКЕ ПРОИСХОДЯТ СТРАННЫЕ ЯВЛЕНИЯ
T_43140=$'\033Y2=w galaktike proishodqt strannye qwleniq'
# {19,29}ГЕЛИОС NE WYPOLNQET PRIKAZY KOMP'@TERA!
T_43214=$'\033Y3=gelios NE WYPOLNQET PRIKAZY KOMP\'@TERA!'
# {20,31}\"ЛУЧ СМЕРТИ\" WY[EL IZ POD KONTROLQ
T_43270=$'\033Y4?"lu~ smerti" WY[EL IZ POD KONTROLQ'
# {22,36}ПOHOVE, ^TO MY UVE W RA@...
T_43337=$'\033Y6DpOHOVE, ^TO MY UVE W RA@...'
# {20,30}ВСЕ ЗВЕЗДЫ В СЕКТОРЕ ВСПЫХНУЛИ !!!
T_43377=$'\033Y4>wse zwezdy w sektore wspyhnuli !!!'
# {22,32}ГЕЛИОС WYBRO[EN IZ SEKTORA...
T_43446=$'\033Y6@gelios WYBRO[EN IZ SEKTORA...\017'
# {16,31}\"ЛУЧ СМЕРТИ\" УДАРИЛ ПО КЛИНГОНАМ
T_43511=$'\033Y0?"lu~ smerti" udaril po klingonam'
# {22,31}ВSE KLINGONY W SEKTORE SOVVENY
T_43556=$'\033Y6?wSE KLINGONY W SEKTORE SOVVENY\017'
# {22,36}КAVETSQ NA \\TOT RAZ POWEZLO...
T_43622=$'\033Y6DkAVETSQ NA \\TOT RAZ POWEZLO...\017'

# ---------------------------------------------------------------------- state (the program's addresses)
# GAL: 1000+q, q = x*8+y: bits 0-2 stars-1, 3-5 Klingons, 6 a black hole; SEC: 1100+s, the sectors of the
# quadrant (codes: . # K G $ A B S, space - the black hole); MAPS MAPC MAPK: 1200/1300/1400, the galaxy
# map's three characters (stars, A/B/S/., Klingons; * - a burnt quadrant); MAPC also holds the quadrant's
# special: A - an automatic refueller, B - a base, S - the superklingon.
declare -ia GAL SEC MAPS MAPC MAPK KX KY DMG REP BAR
declare -i SX=0 SY=0 QX=0 QY=0 PX=0 PY=0 TQX=0 TQY=0 TPX=0 TPY=0 VX=0 VY=0 CLS=0
declare -i TIME=1800 ENERGY=4000 TORP=10 IMP=10 SHIELD=0 SHCOST=0 SPEED=0 KLEFT=0 KDEAD=0 KQ=0
declare -i SKX=0 SKY=0 DOCKED=0 ACC=1 ATTACK=0 MODE=255 PANEL=2 HELP=255 SKLIVES=4
declare -i BATCH=6 RA=8#123 RB=8#456 MSG=0 TLIM=600 HELPSHOWN=1 TRIES=3 REPDEV=0 RES2
for ((i = 0; i < 64; i++)); do ((GAL[i] = SEC[i] = 0, MAPS[i] = MAPC[i] = MAPK[i] = 8#56)); done
for ((i = 0; i < 7; i++)); do ((KX[i] = KY[i] = REP[i] = BAR[i] = 0)); done
for ((i = 0; i < 6; i++)); do DMG[i]=0; done   # 1616..1630: SR scanner, LR scanner, torpedoes, phasers,
                                                # photon drive, impulse drive; 10 and more - broken
ARROW_R=0 ARROW_C=0 DRV_R=8#64 DRV_C=8#104       # what the panels drew last (27426, 35626...)

# ---------------------------------------------------------------------- small routines
rnd() { # 2604: RES = a random 0..1023
    ((RES = (RA + RB) & 0x7fff, RA = RB, RB = RES, RES >>= 5))
}
rnd64() { rnd; ((RES &= 63)); }   # 2554
rnd8() { rnd; ((RES &= 7)); }     # 2566

hold() { ((BATCH < 2 && (BATCH = 2))); }  # 2306: a message keeps the next tick at least two batches away

sector_char() { # 2326: x y code - a character in the short range scan, if the scanner works
    ((DMG[0] >= 10)) && return
    cur $(($1 + 8#42)) $(($2 * 2 + 8#77))
    putc $3
}

attacker() { # 2364: the coordinates of Klingon i in the attack table, or XXX
    if (($1 > KQ - 1)); then koi 'XXX'; return; fi
    chr $((KX[$1] + 8#61)); local a=$RES
    chr $((KY[$1] + 8#61))
    koi "$a-$RES"
}

killed() { # 2476: a Klingon of this quadrant destroyed
    local -i q=$((QX * 8 + QY))
    ((GAL[q] -= 8))
    mapcell $q
    ((KQ--, KLEFT--, KDEAD++))
    status
}

mapcell() { # 3014: the galaxy map learns quadrant q
    local -i q=$1
    ((MAPS[q] == 8#52)) && return
    ((MAPS[q] = (GAL[q] & 7) + 8#61, MAPK[q] = (GAL[q] >> 3 & 7) + 8#60))
}

where() { # 3072: TQX TQY TPX TPY from SX SY; RES 1 (carry) outside the galaxy
    ((TPX = SX >> 2 & 7, TPY = SY >> 2 & 7, TQX = SX >> 5, TQY = SY >> 5))
    ((RES = TQX < 0 || TQY < 0 || TQX > 7 || TQY > 7))
}

place() { # 3224: the ship somewhere
    rnd64; ((SX = RES << 2))
    rnd64; ((SY = RES << 2))
    where
    ((QX = TQX, QY = TQY, PX = TPX, PY = TPY))
}

empty_sector() { # 23134: RES = a random empty sector
    local -i y
    while true; do
        rnd8; y=RES
        rnd8
        ((RES = RES * 8 + y))
        ((SEC[RES] == 8#56)) && return
    done
}

# ---------------------------------------------------------------------- the status (left panel)
show_time() { # 14044: a batch of polls: the time goes, faster with the photon drive
    ((TIME -= ((SPEED & 15) >> 2) + 1))
    ((TIME <= 0)) && game_over 2
    cur 8#42 8#57; num $TIME
}

spend() { # 14126: energy
    ((ENERGY -= $1))
    ((ENERGY <= 0)) && game_over 4
    cur 8#43 8#57; num $ENERGY
}

status() { # 14172: Klingons left and destroyed
    ((KLEFT <= 0)) && game_over 0
    cur 8#65 8#61; num $KLEFT
    cur 8#66 8#61; num $KDEAD
}

show_torp() { cur 8#57 8#55; num $TORP; }  # 14260

coords() { # 14306: the quadrant and the sector, in the coordinates panel
    ((PANEL >= 2)) && return
    chr $((QX + 8#61)); local a=$RES
    chr $((QY + 8#61)); local b=$RES
    chr $((PX + 8#61)); local c=$RES
    chr $((PY + 8#61))
    koi $'\eY#e'"$a-$b"$'\eY$e'"$c-$RES"
}

shield_bar() { # 14426
    local -i v=SHIELD k
    local s=''
    for ((k = 0; k < 20; k++)); do
        if (((v -= 5) < 0)); then s+='-'; else s+=$'\177'; fi
    done
    cur 8#55 8#42
    koi "$s"
}

T_MSGS=(0 14512 14562 14630 14676 14730 15015 15061 15123 15171 15221 15245 15311 15360 15425 15470 15527 15607 15665 15741)
status_msg() { # 16104: the situation, once a tick
    if ((TIME <= TLIM)); then
        ((TLIM -= 8#100))
        message 8#42
    elif ((ENERGY <= 8#1356)); then
        message 8#40
    elif ((ATTACK)); then
        ATTACK=0
        message 8#44
    else
        message 8#46
    fi
}

message() { # 16172: R0 - the message's number x2, if it is not the one shown
    (($1 == MSG)) && return
    MSG=$1
    local -i r
    for ((r = 8#45; r < 8#50; r++)); do
        chr $r
        koi $'\eY'"$RES!                      "$'\016'
    done
    local t=T_${T_MSGS[$1 / 2]}
    koi "${!t}"
    hold
}

srs() { # 16254: the short range scan
    if ((DMG[0] >= 10)); then koi "$T_16410"; return; fi
    mapcell $((QX * 8 + QY))
    local -i x y s=0
    local row
    for ((x = 0; x < 8; x++)); do
        cur $((8#42 + x)) 8#77
        row=''
        for ((y = 0; y < 8; y++, s++)); do chr ${SEC[s]}; row+="$RES "; done
        koi "$row"
    done
}

lrs() { # 16644: the long range scan (3x3 quadrants), in the coordinates panel
    if ((DMG[1] >= 10)); then
        ((PANEL == 1)) && koi "$T_17144"
        return
    fi
    ((PANEL == 1)) && koi $'\eY(\\ \eY(d '
    local -i dx dy x y q
    local c
    for ((dx = -1; dx < 2; dx++)); do
        for ((dy = -1; dy < 2; dy++)); do
            cur $((8#51 + dx)) $((dy * 8 + 8#135))
            ((y = QY + dy, x = QX + dx))
            if ((y >= 0 && y <= 7 && x >= 0 && x <= 7)); then
                q=x*8+y
                mapcell $q
                chr ${MAPS[q]}; c=$RES; chr ${MAPC[q]}; c+=$RES; chr ${MAPK[q]}; c+=$RES
            else
                c='   '
            fi
            ((PANEL == 1)) && koi "  $c  "
        done
    done
}

galaxy_map() { # 17266 (K), and 17254: drawn again when shown
    if ((MODE != 6)); then
        MODE=6
        lower
        koi "$T_17616"
        local edge='+- 1 -+- 2 -+- 3 -+- 4 -+- 5 -+- 6 -+- 7 -+- 8 -+'
        koi $'\eY.:'"$edge"
        koi $'\eY7:'"$edge"
        local -i r
        local rr
        for ((r = 0; r < 8; r++)); do
            chr $((8#57 + r)); rr=$RES
            chr $((8#61 + r))
            koi $'\eY'"${rr}9$RES|"$'\eY'"${rr}j|$RES"
        done
    fi
    local -i x y q=0
    local row c
    for ((x = 0; x < 8; x++)); do
        cur $((8#57 + x)) 8#72
        for ((y = 0; y < 8; y++, q++)); do
            chr ${MAPS[q]}; c=$RES; chr ${MAPC[q]}; c+=$RES; chr ${MAPK[q]}; c+=$RES
            koi "| $c "
        done
    done
    cur $((QX + 8#57)) $((QY * 6 + 8#73))
    koi $'[\eC\eC\eC]'
}
map_again() { ((MODE == 6)) && galaxy_map; }   # 17254

lower() { koi "$T_13734"; }   # 13724: the lower right part cleared

# ---------------------------------------------------------------------- the right panel
panel_coords() { # 12170 (D, and at the start): the coordinates and the long range scan
    ((PANEL == 1)) && return
    if ((PANEL > 1)); then
        PANEL=1
        koi "$T_12326"
        coords
        lrs
    else
        PANEL=1
        koi "$T_12513"
        lrs
        hold
    fi
}

panel_top() { # 12272: before a message in the panel: the coordinates' part only
    ((PANEL > 1)) && koi "${T_12326:0:8#12513-8#12326}"
    PANEL=0
    coords
}

panel_diag() { # 12772 (D): the devices' damage
    if ((PANEL != 2)); then
        PANEL=2
        koi "$T_13214"
    fi
    cur 8#43 8#146; num ${DMG[4]}
    cur 8#44 8#146; num ${DMG[5]}
    cur 8#46 8#146; num ${DMG[3]}
    cur 8#47 8#146; num ${DMG[2]}
    cur 8#51 8#146; num ${DMG[0]}
    cur 8#52 8#146; num ${DMG[1]}
    hold
}

T_MODES=(21426 21475 21525 21600 21645)
mode_title() { # 21372: the title of the mode (0 main, 2 phasers, 4 torpedo, 6 shield, 8 repair)
    (($1 == HELP)) && return
    HELP=$1
    local t=T_${T_MODES[$1 / 2]}
    koi "${!t}"
}

help() { # 20000 (space): the keys of the mode
    ((MODE == 1 && HELPSHOWN == HELP)) && return
    lower
    MODE=1
    HELPSHOWN=$HELP
    case $HELP in
        0) koi "$T_20072" ;; 6) koi "$T_20644" ;; 8) koi "$T_21111" ;;
    esac
}

# ---------------------------------------------------------------------- the quadrant
enter_quadrant() { # 21720: the sectors of the quadrant the ship is in
    local -i s q k
    for ((s = 0; s < 64; s++)); do SEC[s]=8#56; done
    ((q = QX * 8 + QY, SEC[PX * 8 + PY] = 8#107))
    empty_sector; ((SEC[RES] = MAPC[q]))
    if ((GAL[q] & 8#100)); then empty_sector; SEC[RES]=8#40; fi
    for ((k = (GAL[q] & 7) + 1; k > 0; k--)); do empty_sector; SEC[RES]=8#43; done
    ((KQ = GAL[q] >> 3 & 7))
    ((KQ)) && message 8#30
}

klingons() { # 22116: the Klingons move in the quadrant and may attack; RES 1 (carry): they attacked
    RES=0
    ((KQ)) || return
    local -i s i r a v
    for ((s = 0; s < 64; s++)); do ((SEC[s] == 8#113 && (SEC[s] = 8#56))); done
    for ((i = 0; i < KQ; i++)); do
        empty_sector; s=RES
        ((SEC[s] = 8#113, KX[i] = s >> 3, KY[i] = s & 7))
        rnd64
        ((RES >= 8#56)) && { empty_sector; SEC[RES]=8#44; }
    done
    srs
    rnd64
    ((RES < 8#24)) && { RES=0; return; }
    PANEL=3
    koi "$T_22534"
    for ((i = 0; i <= 6; i++)); do
        cur $((i + 8#44)) 8#130
        attacker $i
        if ((i >= KQ)); then
            koi "$T_22514"
            continue
        fi
        rnd64
        ((a = (RES + CLS * 2) * 2))
        num $a
        num $SHIELD
        koi ' ->'
        ((v = a - SHIELD, v <= 0 && (v = 0)))
        num $v
        damage $v
        ((ENERGY -= v))      # it was taken twice: SUB and then 14126
        spend $v
    done
    hold
    RES=1
}

superklingon() { # 23166: the superklingon moves to another quadrant and may destroy a base there
    ((SKLIVES)) || return
    rnd64
    ((RES < 8#50)) && return
    local -i q s
    ((q = SKX * 8 + SKY, MAPC[q] = 8#56))
    if ((SKX == QX && SKY == QY)); then
        for ((s = 0; s < 64; s++)); do ((SEC[s] == 8#123 && (SEC[s] = 8#56))); done
        srs
    fi
    while true; do
        rnd8; SKX=RES
        rnd8; SKY=RES
        ((q = SKX * 8 + SKY))
        ((MAPC[q] == 8#52)) && continue
        ((SKX == QX && SKY == QY)) && continue
        break
    done
    if ((MAPC[q] != 8#56)); then
        local a b
        chr $((SKX + 8#61)); a=$RES
        chr $((SKY + 8#61)); b=$RES
        panel_top
        local t=$T_23512
        koi "${t:0:8#23606-8#23512}$a${t:8#23607-8#23512:1}$b${t:8#23611-8#23512}"
    fi
    MAPC[q]=8#123
    lrs
    map_again
}

supernova() { # 23676: a star of a random quadrant explodes and burns it
    rnd64
    ((RES >= 1)) && return
    local -i x y q k
    rnd8; y=RES
    rnd8; x=RES
    ((q = x * 8 + y))
    ((MAPS[q] == 8#52)) && return
    ((MAPS[q] = MAPC[q] = MAPK[q] = 8#52, k = GAL[q] >> 3 & 7, KLEFT -= k, KDEAD += k))
    status
    local t=$T_24066 a b c
    # the count put into the text was R1 after 14172 had printed numbers: the last quotient of 2644, 0
    chr $((KDEAD / 10000 + 8#60)); c=$RES
    chr $((x + 8#61)); a=$RES
    chr $((y + 8#61)); b=$RES
    panel_top
    koi "${t:0:8#24227-8#24066}$a${t:8#24230-8#24066:1}$b${t:8#24232-8#24066:8#24332-8#24232}$c${t:8#24333-8#24066}"
    map_again
}

truce() { # 24414: a truce: everything damaged is repaired
    rnd64
    ((RES > 1)) && return
    local -i i
    for ((i = 0; i < 6; i++)); do ((DMG[i])) && break; done
    ((i == 6)) && return
    panel_top
    koi "$T_24536"
    if ((DMG[0] >= 10)); then DMG[0]=0; srs; fi
    ((DMG[2] = DMG[3] = DMG[4] = DMG[5] = DMG[1] = 0))
    status_msg
}

damage() { # 36560: a hit of v: a device may be damaged by v/8, the shield goes down by v/8+2
    local -i v=$(($1 >> 3)) sr=DMG[0] lr=DMG[1]
    rnd8
    ((RES < 6 && (DMG[RES] += v)))
    ((SHIELD -= v + 2, SHIELD < 0 && (SHIELD = 0)))
    shield_bar
    ((sr < 10 && DMG[0] >= 10)) && srs
    ((lr < 10 && DMG[1] >= 10)) && lrs
    ((PANEL == 2)) && panel_diag
}

repairs() { # 36370: a tick: the devices being repaired get better, the broken ones by their speed
    local -i lr=DMG[1] sr=DMG[0] i
    for ((i = 0; i < 6; i++)); do
        ((REP[i] && DMG[i])) || continue
        if ((DMG[i] < 10)); then
            ((DMG[i]--))
            spend 4
        else
            spend ${REP[i]}
            ((DMG[i] -= REP[i] >> 2))
        fi
        ((DMG[i] < 0 && (DMG[i] = 0)))
    done
    ((sr >= 10 && DMG[0] < 10)) && srs
    ((lr >= 10 && DMG[1] < 10)) && lrs
}

# ---------------------------------------------------------------------- the drives
impulse() { # 25110 (Esc and an arrow): one sector, an impulse
    if ((DMG[5] >= 10)); then message 2; wait_key; return; fi
    if ((DOCKED)); then message 8#24; wait_key; return; fi
    if ((IMP == 0)); then message 8#36; wait_key; return; fi
    local -i sx=SX sy=SY
    wait_key
    case $KEY in
        65) ((SX -= 4)) ;; 66) ((SX += 4)) ;; 67) ((SY += 4)) ;; 68) ((SY -= 4)) ;;
        *) return ;;
    esac
    where
    if ((RES == 0)); then
        move_to
        if ((RES == 0)); then
            ((IMP--))
            status_msg
            drive_panel
            return
        fi
    fi
    ((SX = sx, SY = sy))
}

accumulate() { # 25342: a tick: the accumulator makes an impulse for 36 of energy
    ((IMP == 10 || ACC == 0)) && return
    ((IMP++))
    spend 8#44
    drive_panel
}

accumulator() { ((ACC = !ACC)); drive_panel; }   # 25402 (I)

photon() { # 25430 (1-9): the photon drive's speed changes in the direction of the key
    if ((DMG[4] >= 10)); then message 4; return; fi
    if ((DOCKED)); then message 8#24; return; fi
    case $1 in
        49) ((VX < 3 && VX++, VY > -3 && VY--)) ;;
        50) ((VX < 3 && VX++)) ;;
        51) ((VX < 3 && VX++, VY < 3 && VY++)) ;;
        52) ((VY > -3 && VY--)) ;;
        53) ((VX = VY = 0)) ;;
        54) ((VY < 3 && VY++)) ;;
        55) ((VX > -3 && VX--, VY > -3 && VY--)) ;;
        56) ((VX > -3 && VX--)) ;;
        57) ((VX > -3 && VX--, VY < 3 && VY++)) ;;
    esac
    ((SPEED = (VX < 0 ? -VX : VX) * 2 + (VY < 0 ? -VY : VY) * 2))
    drive_vector
}

drives() { # 25766 (M): the drives' screen
    ((MODE == 2)) && return
    lower
    koi "$T_26140"
    MODE=2
    drive_panel
    drive_vector
}

drive_panel() { # 26030: impulses and the accumulator
    ((MODE == 2)) || return
    cur 8#62 8#136; num $IMP
    if ((ACC == 0)); then koi "$T_27151"
    else
        koi "$T_27022"
        if ((IMP != 10)); then koi "$T_27071"; else koi "$T_27121"; fi
    fi
}

drive_vector() { # 27250: the speed and its direction on the keypad's picture
    ((MODE == 2)) || return
    cur 8#60 8#105; num $SPEED
    local -i r=$((VX < 0 ? 8#62 : VX > 0 ? 8#66 : 8#64)) c=$((VY < 0 ? 8#75 : VY > 0 ? 8#113 : 8#104))
    cur $DRV_R $DRV_C; koi ' '
    cur $r $c; koi $'\177'
    ((DRV_R = r, DRV_C = c))
}

fly() { # 27440: a batch: the photon drive moves the ship by its speed, for its energy
    spend $SPEED
    ((SX += VX, SY += VY))
    where
    if ((RES == 0)); then
        move_to
        ((RES == 0)) && return
    fi
    ((SX -= VX, SY -= VY, VX = 0, VY = 0))
    drive_vector
}

move_to() { # 27532: into the sector TQX TQY TPX TPY; RES 1 (carry): it could not
    local -i s c
    if ((TQX == QX && TQY == QY)); then
        RES=0
        ((TPX == PX && TPY == PY)) && return
        ((s = TPX * 8 + TPY, c = SEC[s]))
        if ((c == 8#56)); then
            ship_char 8#56
            ((PX = TPX, PY = TPY))
            ship_char 8#107
            coords
            RES=0
            return
        fi
        ((c == 8#40)) && game_over 8#10
        ((c == 8#44)) && game_over 8#12
        message 6
        spend 8#17
        damage 8#74
        RES=1
        return
    fi
    ((MAPS[TQX * 8 + TQY] == 8#52)) && game_over 6
    ((PX = TPX, PY = TPY, QX = TQX, QY = TQY))
    enter_quadrant
    klingons
    ((KQ == 0)) && srs
    lrs
    coords
    map_again
    RES=0
}

ship_char() { ((SEC[PX * 8 + PY] = $1)); sector_char $PX $PY $1; }   # 30106

# ---------------------------------------------------------------------- phasers
phasers() { # 30144 (F): every Klingon's bar charges at random, and its number fires at it
    if ((DMG[3] >= 10)); then message 8#10; return; fi
    if ((KQ == 0)); then message 8#12; return; fi
    if ((DOCKED)); then message 8#24; return; fi
    if ((MODE != 3)); then lower; koi "$T_31017"; MODE=3; fi
    mode_title 2
    local -i sh=$((SHIELD >> 2)) n=KQ shots=0 i r b
    cur 8#56 8#145; num $sh
    ((sh >>= 1))
    for ((i = 0; i < 7; i++)); do
        cur $((i + 8#60)) 8#102
        attacker $i
        koi $' :\eK'
        BAR[i]=0
    done
    while true; do
        ((FRAME++))
        marker F
        poll_key
        if ((KEY >= 0)); then
            if ((KEY == 13)); then srs; return; fi
            ((KEY < 49 || KEY > 55)) && continue
            ((r = KEY - 49))
            ((BAR[r] & 128)) && continue
        else
            ((shots == 7)) && { srs; return; }
            rnd8; r=RES
            ((r == 7 || BAR[r] & 128)) && continue
            if ((BAR[r] <= 8#62)); then # (a byte, and not negative here)
                ((BAR[r]++))
                cur $((r + 8#60)) 8#107
                local bar=''
                for ((i = 0, b = BAR[r]; i < 28; i++)); do if (((b -= 2) < 0)); then bar+=' '; else bar+='='; fi; done
                koi "$bar"
                num $((BAR[r] * 2))
                spend 2
                continue
            fi
        fi
        ((shots++))
        cur $((r + 8#60)) 8#107
        if ((r >= n)); then
            ((BAR[r] = -BAR[r] & 255))
            koi "$T_31440"
            continue
        fi
        ((b = (BAR[r] - sh) & 255, b >= 128 && (b -= 256)))
        rnd64
        if ((RES > b)); then
            koi "$T_31403"
            ((BAR[r] = -BAR[r] & 255))
            continue
        fi
        koi "$T_31342"
        ((BAR[r] = -BAR[r] & 255))
        killed
        sector_char ${KX[r]} ${KY[r]} 8#177
        ((SEC[KX[r] * 8 + KY[r]] = 8#56))
        lrs
    done
}

poll_key() { # one poll of the phasers' loop: KEY, -1 if none (a poll's time, and the output's)
    if [[ $TEST == 1 ]]; then
        KEY=-1
        if ((${#SCRIPT[@]})) && [[ ${SCRIPT[0]} == f:* ]]; then
            local it=${SCRIPT[0]#f:}
            if ((${it%%:*} <= FRAME)); then
                SCRIPT=("${SCRIPT[@]:1}")
                script_key "${it#*:}"
            fi
        fi
        return
    fi
    ((INSTR += 150))
    pace
    take_key
    ((KEY >= 0)) && resync
}

# ---------------------------------------------------------------------- torpedoes
TORP_DX=(4 4 4 0 0 0 -4 -4 -4) TORP_DY=(-4 0 4 -4 0 4 -4 0 4)
torpedo() { # 31462 (T): a course 1-9 (5 - no); the torpedo flies sector by sector
    if ((DMG[2] >= 10)); then message 8#14; return; fi
    if ((DOCKED)); then message 8#24; return; fi
    if ((TORP == 0)); then message 8#34; return; fi
    if ((MODE != 4)); then lower; koi "$T_32614"; MODE=4; fi
    mode_title 4
    koi "$T_33245"
    while true; do
        poll
        ((KEY >= 49 && KEY <= 57)) && break
    done
    if ((KEY == 53)); then koi "$T_33405"; return; fi
    local -i dx=${TORP_DX[KEY - 49]} dy=${TORP_DY[KEY - 49]} tx ty x y c
    local t
    koi "$T_33460"
    ((TORP--))
    show_torp
    ((tx = SX & 31, ty = SY & 31, dx += VX, dy += VY))
    while true; do
        ((tx += dx, ty += dy))
        if ((tx >= 32 || tx < 0 || ty >= 32 || ty < 0)); then
            koi "$T_33552"
            srs
            return
        fi
        ((x = tx >> 2, y = ty >> 2))
        sector_char $x $y 8#52
        ((INSTR += 20480))
        pace
        ((c = SEC[x * 8 + y]))
        ((c == 8#56 || c == 8#107)) && continue
        break
    done
    if ((c == 8#113)); then
        ((SEC[x * 8 + y] = 8#56)); killed; t=33602
    elif ((c == 8#43)); then
        star_hit $x $y; t=33657
    elif ((c == 8#101 || c == 8#102)); then
        base_hit $x $y; t=33632
    elif ((c == 8#123)); then
        if ((--SKLIVES)); then superklingon; t=33736; else base_hit $x $y; t=33766; fi
    else
        t=33707
    fi
    t=T_$t
    koi "${!t}"
    srs
    lrs
    klingons
}

star_hit() { # 32514: a star destroyed; the last one of the quadrant burns it
    local -i q=$((QX * 8 + QY))
    ((SEC[$1 * 8 + $2] = 8#56))
    ((GAL[q] & 7)) || game_over 6
    ((GAL[q]--))
    mapcell $q
}

base_hit() { ((SEC[$1 * 8 + $2] = 8#56, MAPC[QX * 8 + QY] = 8#56)); }   # 32552

# ---------------------------------------------------------------------- the shield
shield() { # 34016 (Z): the arrows change it by tens; it costs a quarter of it a tick
    while true; do
        mode_title 6
        if ((MODE != 7)); then lower; koi "$T_34402"; MODE=7; fi
        local -i rem
        while true; do
            cur 8#56 8#114; num $SHIELD
            cur 8#57 8#114; num $SHCOST
            chr $((SHIELD / 2 + 8#71))
            koi $'\eY49\eK\eY4'"$RES"$'\177'
            for ((rem = SHIELD; rem >= 10; rem -= 10)); do :; done
            while true; do
                poll
                if ((KEY == 27)); then
                    poll
                    if ((KEY == 67)); then
                        ((SHIELD >= 100)) && continue
                        ((rem = 10 - rem, SHIELD += rem))
                        break
                    elif ((KEY == 68)); then
                        ((SHIELD <= 0)) && continue
                        ((rem == 0 && (rem = 10), SHIELD -= rem))
                        break
                    fi
                    continue
                fi
                ((KEY == 90)) && continue 3
                ((KEY == 13)) && { shield_bar; return; }
                keys2
            done
            ((SHCOST = SHIELD >> 2))
        done
    done
}

# ---------------------------------------------------------------------- repairs
repair() { # 35034 (R): up/down a device, left/right its speed (energy a tick)
    local -i i
    for ((i = 0; i < 6; i++)); do ((DMG[i])) && break; done
    if ((i == 6)); then message 8#16; return; fi
    while true; do
        mode_title 8
        if ((MODE != 8)); then
            MODE=8
            lower
            koi "$T_35655"
            for ((i = 5; i >= 0; i--)); do rep_row $i; done
            rep_sum
            REPDEV=0
        fi
        while true; do
            rep_arrow $REPDEV
            while true; do
                poll
                ((KEY == 82)) && continue 3
                ((KEY == 13)) && return
                if ((KEY != 27)); then keys2; continue; fi
                poll
                ((MODE == 8)) || continue
                case $KEY in
                    65) ((REPDEV == 0)) && continue; ((REPDEV--)) ;;
                    66) ((REPDEV == 5)) && continue; ((REPDEV++)) ;;
                    67) ((BL_NEW == 8#121)) && continue; ((REP[REPDEV] += 4)); rep_row $REPDEV; rep_sum ;;
                    68) ((BL_NEW == 8#75)) && continue; ((REP[REPDEV] -= 4)); rep_row $REPDEV; rep_sum ;;
                    *) continue ;;
                esac
                break
            done
        done
    done
}

rep_row() { # 35416: a device's speed of repair and its cost
    cur $(($1 + 8#56)) 8#143; num ${REP[$1]}
    cur $(($1 + 8#56)) 8#133; num $((REP[$1] >> 2))
}

rep_sum() { # 35502
    local -i s=0 i
    for ((i = 0; i < 6; i++)); do ((s += REP[i])); done
    cur 8#65 8#143; num $s
}

declare -i AR_OLD=8#57 AR_NEW=8#56 BL_OLD=8#75 BL_NEW=8#75
rep_arrow() { # 35546: the arrow at the device, the block at its speed
    ((AR_OLD = AR_NEW, BL_OLD = BL_NEW, AR_NEW = $1 + 8#56, BL_NEW = REP[$1] + 8#75))
    local a b c d
    chr $AR_OLD; a=$RES; chr $AR_NEW; b=$RES; chr $BL_OLD; c=$RES; chr $BL_NEW; d=$RES
    koi $'\eY'"${a}T   "$'\eY'"${b}T<--"$'\eY6'"$c "$'\eY6'"$d"$'\177'
}

# ---------------------------------------------------------------------- the base
sec_at() { # the byte at 1100+s, as the program read it even outside the quadrant's 64
    local -i s=$1
    if ((s < 0)); then RES=${GAL[64 + s]:-0}; elif ((s >= 64)); then RES=${MAPS[s - 64]:-0}; else RES=${SEC[s]}; fi
}

dock() { # 36726 (B): a refueller or a base next to the ship
    if ((DOCKED)); then message 8#24; return; fi
    local -i dx dy s
    for ((dx = -1; dx <= 1; dx++)); do
        for ((dy = -1; dy <= 1; dy++)); do
            ((s = (PX + dx) * 8 + PY + dy))
            sec_at $s
            if ((RES == 8#101)); then
                sector_char $((PX + dx)) $((PY + dy)) 8#56
                if ((s < 0)); then GAL[64 + s]=8#56; elif ((s >= 64)); then MAPS[s - 64]=8#56; else SEC[s]=8#56; fi
                ((MAPC[QX * 8 + QY] = 8#56))
                panel_top
                koi "$T_37326"
                ((ENERGY += 1000, TORP += 3))
                spend 0
                show_torp
                map_again
                return
            fi
            if ((RES == 8#102)); then
                panel_top
                koi "$T_37641"
                DOCKED=1
                ((ENERGY < 4000)) && { ENERGY=4000; spend 0; }
                ((TORP < 10)) && { TORP=10; show_torp; }
                for ((s = 0; s < 6; s++)); do DMG[s]=0; done
                ((VX = VY = 0))
                return
            fi
        done
    done
    message 8#26
}

undock() { # 40150 (O)
    if ((DOCKED == 0)); then message 8#32; return; fi
    DOCKED=0
    message 8#22
}

diag() { if ((PANEL == 2)); then panel_coords; else panel_diag; fi; }   # 40202 (D)

# ---------------------------------------------------------------------- the death ray
death_ray() { # 40226 (L): a password of five keys, then whatever the ray does
    ((MODE != 5)) && lower
    koi "$T_41716"
    HELP=255
    ray_frame
    MODE=5
    local pw='' i
    while ((${#pw} < 5)); do
        poll
        if ((KEY == 13)); then koi "$T_42076"; return; fi
        chr $KEY; pw+=$RES
    done
    if [[ $pw != HOBOT ]]; then
        ((--TRIES)) || game_over 8#14
        koi "$T_42142"
        return
    fi
    TRIES=3
    MODE=0
    lower
    ray_frame
    for i in 42252 42336 42374 42441 42473 42547 42611 42663 42731; do
        ray_wait
        local t=T_$i
        koi "${!t}"
    done
    ray_wait
    rnd8
    if ((RES == 0)); then koi "$T_42205"; return; fi
    lower
    ray_frame
    spend 8#310
    koi "$T_43004"
    ray_wait
    rnd8
    case $RES in
        0) ray_texts; game_over 8#16 ;;
        1) ray_texts; ray_fill; ray_wait; game_over 6 ;;
        2) ray_out ;;
        3) if ((KQ == 0)); then ray_out; return; fi
           for i in 43511 42547 42611 42663 42731 43556; do
               local t=T_$i
               koi "${!t}"
               ray_wait
           done
           ray_wait   # the seventh "text" is at 54433, past the program: nothing
           ray_kill
           srs ;;
        4) ray_scatter 8#44 ;;
        5) ray_kill; ray_scatter 8#40 ;;
        6) ray_scatter 8#77 ;;
        7) ray_kill; ray_strew 8#44; ray_strew 8#40; ray_scatter 8#77 ;;
    esac
}

ray_out() { # 40632: the quadrant burns, the ship is thrown elsewhere
    ray_fill
    koi "$T_43102"
    local -i q=$((QX * 8 + QY)) k
    ((MAPS[q] = MAPC[q] = MAPK[q] = 8#52, k = GAL[q] >> 3 & 7, KLEFT -= k, KDEAD += k))
    ray_wait
    koi "$T_43140"
    status
    ray_wait
    koi "$T_43377"
    place
    where
    coords
    ray_wait
    koi "$T_43446"
    enter_quadrant
    klingons
    lrs
    srs
    ((VX = VY = 0))
}

ray_scatter() { ray_strew $1; ray_texts; ray_wait; koi "$T_43622"; srs; }   # 41164

ray_frame() { # 41214: the frame of blocks
    local s='' i
    for ((i = 0; i < 54; i++)); do s+=$'\177'; done
    cur 8#55 8#70; koi "$s"
    for ((i = 8#56; i < 8#67; i++)); do
        chr $i
        koi $'\eY'"${RES}8"$'\177\eY'"${RES}m"$'\177'
    done
    cur 8#67 8#70; koi "$s"
}

ray_wait() { # 41360: three times a delay loop and a batch's time
    local -i k
    for ((k = 0; k < 3; k++)); do
        ((INSTR += 57344))
        pace
        show_time
    done
}

ray_kill() { # 41402: the Klingons of the quadrant are destroyed
    ((KQ)) || return
    ((GAL[QX * 8 + QY] &= ~8#70 & 255, KLEFT -= KQ, KDEAD += KQ))
    status
    enter_quadrant
    lrs
}

ray_strew() { # 41464: code $1 into some of the empty sectors
    local -i s
    for ((s = 63; s >= 0; s--)); do
        ((SEC[s] == 8#56)) || continue
        rnd64
        ((RES < 8#16 && (SEC[s] = $1)))
    done
}

ray_texts() { # 41524: the danger, in thirteen texts
    local i
    for i in 43044 43102 43044 43140 43102 43044 43214 43102 43044 43270 43102 43044 43337; do
        local t=T_$i
        koi "${!t}"
        ray_wait
    done
}

ray_fill() { # 41554: the quadrant all blocks
    local -i s
    ((DMG[0] &= ~255))
    for ((s = 0; s < 64; s++)); do SEC[s]=8#177; done
    srs
}

# ---------------------------------------------------------------------- the end
END_TEXT=(7373 7441 7503 7545 7612 7652 7721 7764)
PRAISE=(10064 10133 10222 10305) SCOLD=(10372 10437 10523 10615)
game_over() { # 7166: why, and what the class thinks of you
    cls
    koi "$T_7330"
    local t=T_${END_TEXT[$1 / 2]}
    koi "${!t}"
    cur 8#55 8#60
    if ((KLEFT == 0)); then t=T_${PRAISE[CLS - 1]}; else t=T_${SCOLD[CLS - 1]}; fi
    koi "${!t}"
    koi $'\017'
    marker E
    flush
    exit 0
}

# ---------------------------------------------------------------------- the main loop
declare -i FRAME=0
poll() { # 2040: polls the keyboard in batches of 2048; after every batch the ship flies and the time
    # goes, after every 6 the tick: repairs, the Klingons, the superklingon, the shield's cost, the
    # accumulator; KEY: the key
    while true; do
        ((FRAME++))
        marker F
        if [[ $TEST == 1 ]]; then
            if ((${#SCRIPT[@]})) && [[ ${SCRIPT[0]} == f:* ]]; then
                local it=${SCRIPT[0]#f:}
                if ((${it%%:*} <= FRAME)); then
                    SCRIPT=("${SCRIPT[@]:1}")
                    script_key "${it#*:}"
                    return
                fi
            fi
            [[ -v PATRUL_FRAMES ]] && ((FRAME >= PATRUL_FRAMES)) && exit 0
        else
            pace
            local -i t=$((233472 * 2)) left
            now_us
            local -i end=$((NOW + t))
            while true; do
                take_key
                ((KEY >= 0)) && { resync; return; }
                now_us
                ((left = end - NOW))
                ((left <= 0)) && break
                snore "0.0$(printf '%05d' $((left > 20000 ? 20000 : left)))"
            done
            resync
        fi
        fly
        show_time
        ((--BATCH > 0)) && continue
        repairs
        klingons
        if ((RES == 0)); then
            if ((HELP == 8)); then panel_diag; else panel_coords; superklingon; fi
        fi
        spend $SHCOST
        accumulate
        status_msg
        BATCH=6
    done
}

keys2() { # 2154: the keys of every mode
    case $KEY in
        75) galaxy_map ;; 68) diag ;; 66) dock ;; 79) undock ;;
        49 | 50 | 51 | 52 | 53 | 54 | 55 | 56 | 57) photon $KEY ;;
        73) accumulator ;; 32) help ;;
    esac
}

main_screen() { # 10676
    cls
    koi "$T_10750"
    status_msg
    spend 0
    show_time
    shield_bar
    show_torp
    status
    srs
}

start() { # 3312: the title, the class, the galaxy
    cls
    koi "$T_5070"
    koi "$T_5124"
    if [[ $TEST == 1 ]]; then
        wait_key
    else
        pace
        while true; do # the program printed its title again at every poll
            take_key
            ((KEY >= 0)) && break
            local -i k
            for ((k = 0; k < 50; k++)); do take_key; ((KEY >= 0)) && break 2; snore 0.02; done
            koi "$T_5124"
            pace
        done
        resync
    fi
    cls
    koi "$T_6727"
    local -i polls=0 q n
    if [[ $TEST == 1 ]]; then
        script_next s
        polls=${ITEM%%:*}
        script_key "${ITEM#*:}"
        for ((n = 0; n < polls; n++)); do ((RES = (RA + RB) & 0x7fff, RA = RB, RB = RES)); done
    else
        pace
        local -i t0
        now_us; t0=NOW
        while true; do
            take_key
            if ((KEY >= 0)); then
                now_us
                ((polls = (NOW - t0) / 228))   # a poll was 114 instructions, each turned the random numbers
                for ((n = 0; n < polls; n++)); do ((RES = (RA + RB) & 0x7fff, RA = RB, RB = RES)); done
                ((KEY >= 49 && KEY <= 52)) && break
                now_us; t0=NOW
                continue
            fi
            snore 0.02
        done
        resync
    fi
    ((CLS = KEY - 48))
    for ((q = 63; q > 0; q--)); do
        rnd8; GAL[q]=RES
        rnd64; ((RES < 7 && (MAPC[q] = 8#101)))
        rnd64
        if ((RES < CLS + 10)); then rnd8; ((KLEFT += RES, GAL[q] |= RES << 3)); fi
        rnd64; ((RES <= 4 && (GAL[q] |= 8#100)))
    done
    for ((n = 5 - CLS; n > 0; n--)); do rnd64; MAPC[RES]=8#102; done
    place
    enter_quadrant
    main_screen
    panel_coords
    klingons
    galaxy_map
}

game() {
    start
    while true; do
        mode_title 0
        supernova
        truce
        while true; do
            poll
            case $KEY in
                27) impulse; continue ;;
                77) drives ;; 70) phasers ;; 84) torpedo ;; 76) death_ray ;; 90) shield ;; 82) repair ;;
                *) keys2; continue ;;
            esac
            break
        done
    done
}

# ---------------------------------------------------------------------- terminal
hide_cursor() { printf '\e[?25l'; }
show_cursor() { printf '\e[?25h'; }

on_suspend() {
    flush
    printf '\e[m\e[24;1H\r\n'
    show_cursor
    stty $stty_g
    trap - TSTP
    kill -TSTP $$
}

on_resume() {
    stty -echo -icanon -iexten
    printf '\e[H\e[2J%s' "$SCREEN"
    hide_cursor
    resync
    trap on_suspend TSTP
}

at_exit() {
    flush
    printf '\e[m\e[24;1H\r\n'
    show_cursor
    stty $stty_g
}

main() {
    if [[ $TEST == 1 ]]; then
        read -r -a SCRIPT <<< "${PATRUL_SCRIPT:-}"
        game
        return
    fi
    local -i rows cols
    read -r rows cols < <(stty size 2>/dev/null) || rows=24 cols=80
    ((rows < 24 || cols < 80)) && {
        echo "Terminal should be at least 80x24, current size is ${cols}x${rows}"
        exit 1
    }
    stty_g=$(stty -g)
    trap at_exit EXIT
    trap exit TERM INT
    trap on_suspend TSTP
    trap on_resume CONT
    stty -echo -icanon -iexten
    hide_cursor
    game
}

main
