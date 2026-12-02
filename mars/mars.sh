#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev

# Mars (МАРС) game written in pure bash
#
# This is a reimplementation of MARS for soviet PDP-11 clones (DVK, SM-4 with
# RT-11 and a 15IE-00-013 terminal). The game was known on the DVK by 1988;
# its author is unknown and its source is lost. Several editions survive; this
# is the one on the games disk of the soviet-tetris project (MARS.SAV, 1989),
# the richest of them (it is SMARS.SAV of the DVK archive with the texts in
# small letters). The screen and the rules here were taken from its
# disassembly.
#
# Flying saucers come one at a time, cross the sky and bomb 14 people at the
# bottom of the screen. You drive a rocket launcher (==!==) along the ground
# and shoot the saucers down. A bomb that hits the barrel puts the launcher
# out of action for a while (==O==), longer every time; a person hit by a bomb
# dies and leaves a grave, and a bomb can still destroy the grave. Rockets hit
# bombs too. The round is won when all the saucers of the class are shot down
# (or flew away and came back to be shot), and lost with the last person.
# Results are counted in points: +100 a saucer, +10 an intercepted bomb, -1 a
# rocket, -40 a hit to the launcher, a fine for every person and grave, a
# fine for time and for the computer's services, a prize for the class.
#
# Classes go from 5 (10 saucers, 2 rockets) to 0 (45 saucers, 7 rockets, no
# delay); win with enough people left to be invited to the next one. M at the
# class prompt starts a marathon: classes 5 to 0 one after another, while you
# win. Games: N - normal, K - saucers change course often, O - a saucer is
# destroyed by a bomb of another saucer and a hit saucer may come back to
# life, S - both, W - wild: all of that, more bombs and an autopilot that
# switches itself. Players are known by their password; the best results of
# every player for every game and class are kept in a file.
#
# Keys (as on the original): 1-9 - the launcher's direction and speed
# (7 8 9 fast, 4 5 6 middle, 1 2 3 slow: left, stop, right), space - fire,
# Q - buy a full load of rockets (costs points), ctrl-n - autopilot on/off
# (it fires at bombs over people; costs points), ctrl-c - flee (a fine of
# 10000). Here also: cursor keys (left 4, right 6, up 8, down 2), Home 7,
# End 1, PgUp 9, PgDn 3, a - autopilot, p - pause. An empty password quits.
#
# The original had no timer: a round ran as fast as the terminal line could
# take its output, about 20 cycles a second at 4800 baud. This is emulated
# here for 4800 baud; -b sets another line speed. The random numbers are a
# table of 10000 made at the start of a round from the time you took to
# choose the class, as in the original.

set -u

usage() {
    echo "usage: $0 [-o] [-b baud] [-f file] [-h]"
    echo "  -o       original characters of the 15IE-00-013 terminal: graves are /Ч\\ (~ was shown as Ч)"
    echo "  -b baud  speed of the emulated terminal line, 4800 by default"
    echo "  -f file  file with the players' results, ~/.mars by default"
    echo "keys: 1-9 or cursor keys - direction and speed, space - fire, q - rockets, a or ctrl-n - autopilot,"
    echo "      p - pause, ctrl-c - flee; an empty password quits"
    exit 0
}

use_original=false
declare -i BAUD=4800
DATFILE=${HOME:-.}/.mars
while getopts ":ob:f:h" opt; do
    case $opt in
        o) use_original=true ;;
        b) [[ $OPTARG =~ ^[0-9]+$ ]] && ((OPTARG >= 300 && OPTARG <= 1000000)) || usage
           BAUD=$OPTARG ;;
        f) DATFILE=$OPTARG ;;
        *) usage ;;
    esac
done

# For tests: MARS_TEST=1 plays a script instead of the keyboard and does not wait.
# MARS_SCRIPT is a list of words: k:X - a key when the game waits for one, l:TEXT - a
# line (password), s:N:X - the class key X after N polls (N is the seed), f:F:X - the
# key X when F screens of cycles have been recorded (as tools/marsorig.py counts them,
# through all the rounds); X may be \ooo. Before every cycle the game prints
# \037F, before a key or a line \037K or \037L, at the menu after a round \037R.
# MARS_FRAMES stops the game after so many cycles.
TEST=${MARS_TEST:-0}
[[ $TEST == 1 ]] && DATFILE=${MARS_FILE:-/dev/null}

# ---------------------------------------------------------------------- texts
T_TITLE='Количество марсиан ='
T_MENU=$'\r\n''Во что будем играть [N,O,K,S,W]'
T_PASSWD=$'\r\n''Ваш пароль ? '
T_FIRST='Вы играете впервые ? [Y/N] '
T_FULL='Список играющих переполнен'
T_KLASS='Ваш класс [0-5]'
T_AGAIN=$'\r\n''Повторите еще раз: '
T_INVITE=$'\r\n''Вы приглашаетесь на марафонский забег в классе '
T_DROPPED='Вы показали плохие результаты, за что и сняты с дистанции'
T_MRESULT=$'\r\n''Результат вашего забега '
T_PROMO='Вы прекрасно справились с поставленой задачей'$'\r\n''и за это переведены в класс '
T_MASTER='Вы отточили свое мастерство в этой игре настолько, что можете'$'\r\n''смело уступить место у пульта кому-нибудь другому'
T_BEST=$'\r\n''Ваш лучший результат в этом классе '
T_ABS=$'\r\n''Абсолютный рекорд установил '
T_WITH='со счетом '
# results: one line for each counter (the label of the class line is set at the end)
LABEL=('Вы провели сеанс #             ' 'Затрачено времени' 'Уничтожено марсиан' 'Перехвачено бомб'
    'Пущено ракет' 'Повреждение установки' 'Услуги компьютера                  ' 'Потеряно людей'
    'Сврошено бомб' 'Разрушено захоронений' '' '----------------------------------------'
    'ОБЩИЙ СЧЕТ:                    ')
L_PRIZE='ПРИЗ за победу в классе' L_PENALTY='ШТРАФ за поражение в классе' L_PANIC='ШТРАФ за паническое бегство    '

# ---------------------------------------------------------------------- pictures
PEOPLE1='        O    O    O    O    O    O    O    O    O    O    O    O    O    O      '
PEOPLE2='       /V\  /V\  /V\  /V\  /V\  /V\  /V\  /V\  /V\  /V\  /V\  /V\  /V\  /V\     '
PEOPLE3='       _M_  _M_  _M_  _M_  _M_  _M_  _M_  _M_  _M_  _M_  _M_  _M_  _M_  _M_ '
# the launcher: autopilot*4 + out of action*2 + rockets loaded
GUN=(' ==#== ' ' ==!== ' ' ==O== ' ' ==O== ' ' $=#=$ ' ' $=!=$ ' ' $=!=$ ' ' $=!=$ ')
SAUCER=' *<O>* ' BLANK='       ' BLINK1=' ***** ' BLINK2=' ----- '
# a shot down saucer: picture for the last 32 cycles of the explosion
EXPL=('' '       ' '   *   ' '  * *  ' ' * * * ' '* * * *' '* * *  ' '* *   *' '*   * *' '  * * *'
    '* * * *' '* * *  ' '* *   *' '*   * *' '  * * *' '* * * *' '* * *  ' '* *   *' '*   * *' '  * * *'
    '* * * *' ' * * * ' ' * * * ' ' * * * ' '  * *  ' '  * *  ' '  * *  ' '   *   ' '   *   ' '   *   '
    '  ***  ' '  ***  ' '  ***  ')
# a dying person, 31 pictures of 3 lines; the last one is the grave
DIE1=('' '   +   ' '   O   ' '   =   ' '   +   ' '   O   ' '   =   ' '   +   ' '   O   ' '   =   ' '   +   '
    '   O   ' '   =   ' '   +   ' '   O   ' '   =   ' '   +   ' '       ' '       ' '       ' '       '
    '       ' '       ' '       ' '       ' ' . . . ' ' . . . ' ' . . . ' ' . . . ' ' . . . ' ' . . . '
    '   +   ')
DIE2=('' ' \ V / ' ' I V I ' ' / V \ ' ' --V-- ' ' \ V / ' ' I V I ' ' / V \ ' ' --V-- ' ' \ V / ' ' I V I '
    ' / V \ ' ' --V-- ' ' \ V / ' ' I V I ' ' / V \ ' '       ' '   O   ' '       ' '       ' '       '
    '       ' '  ...  ' '  ...  ' '  ...  ' '  ...  ' '  ...  ' '  ...  ' '       ' '   I   ' '   I   '
    '   I   ')
DIE3=('' '  _M_  ' '  _M_  ' '  _M_  ' '  _M_  ' '  _M_  ' '  _M_  ' '  _M_  ' '  _M_  ' '  _M_  ' '  _M_  '
    '  _M_  ' '  _M_  ' '  _M_  ' '  _M_  ' '  _M_  ' ' / V \ ' '  _-_  ' '  _-_  ' '   .   ' '   .   '
    '   .   ' '   .   ' '   .   ' '   .   ' '       ' '       ' '  /~\  ' '  /~\  ' '  /~\  ' '  /~\  '
    '  /~\  ')
$use_original && for ((i = 27; i <= 31; i++)); do DIE3[i]='  /Ч\  '; done

# the person under every column (0 - none) and the keypad: direction and speed
PERSON=(0 0 0 0 0 1 1 1 0 0 2 2 2 0 0 3 3 3 0 0 4 4 4 0 0 5 5 5 0 0 6 6 6 0 0 7 7 7 0 0 8 8 8 0 0 9 9 9 0 0
    10 10 10 0 0 11 11 11 0 0 12 12 12 0 0 13 13 13 0 0 14 14 14 0 0 0)
PAD_DIR=(0 -1 0 1 -1 0 1 -1 0 1) PAD_PER=(0 3 4 3 2 4 2 1 4 1)
# classes 0-5: delay loop, saucers, lowest row of a saucer, time out of action,
# rockets, fine for a person, cycles for a rocket to go up a line
K_DELAY=(1 192 384 512 1536 3072) K_TOTAL=(45 35 25 20 15 10) K_MAXROW=(18 17 15 13 11 9)
K_STUN=(50 45 40 35 30 25) K_ROCKETS=(7 6 5 4 3 2) K_PENALTY=(321 250 178 142 107 71) K_RPER=(1 1 1 2 2 2)

# ---------------------------------------------------------------------- state
declare -i MODE=0 OMODE=0 KPAR=2 WMODE=0 MARATH=0 MCLASS=0 MTOTAL=0 WON=0 R2=0
declare -i SEED=0 CLASS=0 MINROW=0 DELAY=0 TOTAL=0 TOCOME=0 MAXROW=0 STUNLEN=0 ROCKETS=0 MAXRK=0
declare -i PENALTY=0 RPER=0 SLOTS=0 ONSCR=0 PEOPLE=0 TIME=0 TP=0 R=0
declare -i PCOL=30 PPER=0 PCNT=0 PDIR=0 AUTO=0 STUN=0 RELOAD=0 BCAP=0 BTMR=0 LASTCNT=0 GUNCOL=0 GUNST=0
declare -a TBL=()                                # random numbers 0..100
declare -a SR=() SX=() SD=() SP=() SC=()          # saucers: row (negative: shot down), column, step, period, counter
declare -a RR=() RT=() BR=() BT=()                # rockets and bombs by column: row and counter (sparse)
declare -a PS=() GR=()                            # people: 0 alive, 1-32 dying, 33 dead; graves: 1, -1 grave, 0 destroyed
declare -a CNT=() PTS=()                          # results: count and points of every line
declare -i SH=0                                   # high word of the computer's services (low word is PTS[6])
L_CLASS=''                                        # label of the class line
declare -a NAMES=() RECS=()                       # players: name and 40 numbers (5 games x sessions, classes 0-5, marathon)
PASS='' ENTRY=-1
OUT='' NCH=0                                      # output of a cycle and its length on the original line
declare -i FRAMES=0 NEXT_TICK=0 INROUND=0 TESTGAME=0
KEYQ=''                                           # keys read but not yet taken
SCRIPT=()

# ---------------------------------------------------------------------- output
put() { # row col text: as the terminal got ESC Y row col and the text (it wraps at column 80)
    local -i r=$1 c=$2 n=${#3}
    ((NCH += 4 + n, r = r < 0 ? 0 : r > 23 ? 23 : r, c = c < 0 ? 0 : c > 79 ? 79 : c))
    if ((c + n <= 80)); then
        OUT+=$'\e['"$((r + 1));$((c + 1))H$3"
    else
        OUT+=$'\e['"$((r + 1));$((c + 1))H${3:0:80-c}"$'\e['"$((r + 2 > 24 ? 24 : r + 2));1H${3:80-c}"
    fi
}

at() { # cursor only
    local -i r=$1 c=$2
    ((NCH += 4, r = r < 0 ? 0 : r > 23 ? 23 : r, c = c < 0 ? 0 : c > 79 ? 79 : c))
    OUT+=$'\e['"$((r + 1));$((c + 1))H"
}

text() { # text where the cursor is
    OUT+=$1
    ((NCH += ${#1}))
}

flush() {
    printf '%s' "$OUT"
    OUT=''
}

num() { # signed number, as the original printed it
    local -i v=$1
    ((v = (v & 0xffff) >= 0x8000 ? (v & 0xffff) - 0x10000 : v & 0xffff))
    text "$v"
}

marker() {
    [[ $TEST == 1 ]] && { flush; printf '\037%s' "$1"; }
}

# ---------------------------------------------------------------------- time and keys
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
now_us() { # the time in microseconds in NOW
    local t=${EPOCHREALTIME:-}
    if [[ -n $t ]]; then NOW=$((10#${t/[.,]/})); else NOW=$(($(date +%s) * 1000000)); fi
}

# a key from the keyboard as the KOI-7 keyboard sent it (letters as capitals),
# cursor keys as the keypad; nothing if there is none
KEY=''
read_key() {
    local k k2 k3
    KEY=''
    while read -t 0 && IFS= read -r -n1 -d '' k; do
        if [[ $k == $'\x1a' ]]; then # ctrl-z: the terminal does not send signals, ctrl-c is a key of the game
            on_suspend
        elif [[ $k == $'\e' ]]; then
            IFS= read -r -n1 -d '' -t 0.05 k2 || { KEYQ+=$'\e'; continue; }
            if [[ $k2 == [[O] ]]; then
                IFS= read -r -n1 -d '' -t 0.05 k3 || continue
                case $k3 in
                    A) KEYQ+=8 ;; B) KEYQ+=2 ;; C) KEYQ+=6 ;; D) KEYQ+=4 ;; H) KEYQ+=7 ;; F) KEYQ+=1 ;; E) KEYQ+=5 ;;
                    [1-6]) IFS= read -r -n1 -d '' -t 0.05 k2
                        case $k3 in 1) KEYQ+=7 ;; 4) KEYQ+=1 ;; 5) KEYQ+=9 ;; 6) KEYQ+=3 ;; esac ;;
                esac
            elif [[ $k2 == $'\e' ]]; then
                KEYQ+=$'\003' # two escapes: as ctrl-c
            fi
        else
            KEYQ+=$k
        fi
    done
    [[ -n $KEYQ ]] && { KEY=${KEYQ:0:1}; KEYQ=${KEYQ:1}; KEY=${KEY^^}; }
}

drain() { # the original read and dropped the keys typed before a question
    [[ $TEST == 1 ]] && return
    local key=$KEY
    read_key
    KEYQ='' KEY=$key
}

script_next() { # kind -> the next script item of that kind in ITEM, or exit at the end of the script
    ((${#SCRIPT[@]})) || exit 0
    ITEM=${SCRIPT[0]}
    [[ ${ITEM%%:*} == "$1" ]] || exit 0
    SCRIPT=("${SCRIPT[@]:1}")
    ITEM=${ITEM#*:}
}

unesc() { # \ooo in a script key
    if [[ $1 == \\[0-7][0-7][0-7] ]]; then printf -v KEY "\\${1:1}"; else KEY=$1; fi
}

wait_key() { # a key, waiting for it
    marker K
    if [[ $TEST == 1 ]]; then
        script_next k
        unesc "$ITEM"
        return
    fi
    flush
    KEY=''
    while [[ -z $KEY ]]; do
        read_key
        [[ -z $KEY ]] && snore 0.02
    done
}

read_line() { # a line for the password: echoed in capitals, as the KOI-7 keyboard sent them
    marker L
    if [[ $TEST == 1 ]]; then
        script_next l
        LINE=$ITEM
        text "$LINE"$'\r\n'
        flush
        return
    fi
    flush
    LINE=''
    local k
    while true; do
        IFS= read -r -n1 -d '' k || continue
        case $k in
            $'\r' | $'\n') printf '\r\n'; break ;;
            $'\x7f' | $'\b') [[ -n $LINE ]] && { LINE=${LINE:0:${#LINE}-1}; printf '\b \b'; } ;;
            $'\x15') LINE=''; printf '\r\n' ;;
            $'\x1a') on_suspend ;;
            $'\e') ;;
            *) [[ $k == [[:cntrl:]] && $k != $'\003' ]] && continue
               k=${k^^}; ((${#LINE} < 80)) && { LINE+=$k; printf '%s' "$k"; } ;;
        esac
    done
}

# a cycle took on the original the time its output needed on the line, plus the
# delay loop of the class and the rest of the program: wait for that time
pace() {
    flush
    [[ $TEST == 1 ]] && { NCH=0; return; }
    local -i now d t
    ((t = NCH * 10000000 / BAUD + (2 * DELAY + 2000) * 2, NCH = 0, d = t))
    if [[ -n ${EPOCHREALTIME:-} ]]; then # bash 5: the time spent here is taken off the wait
        now_us
        now=NOW
        ((NEXT_TICK == 0 || now - NEXT_TICK > 500000)) && NEXT_TICK=now
        ((NEXT_TICK += t, d = NEXT_TICK - now))
    fi
    ((d > 0)) && snore "$((d / 1000000)).$(printf '%06d' $((d % 1000000)))"
}

pause() {
    flush
    local k
    until IFS= read -r -n1 -d '' k; do :; done
    while read -t 0 && IFS= read -r -n1 -d '' k; do :; done
    NEXT_TICK=0
}

# ---------------------------------------------------------------------- random numbers
make_table() { # 10000 numbers 0..100 from the seed
    local -i s=SEED i
    for ((i = 0; i < 10000; i++)); do
        ((s = (12869 * s + 6925) & 0x7fff, TBL[i] = (((s >> 8) + 1) * 25) >> 5))
    done
    ((SEED = s, TP = 0))
}

rnd() { # next number of the table in R (the original skipped the first one)
    ((++TP > 9999 && (TP = 1), R = TBL[TP]))
}

# ---------------------------------------------------------------------- records
load_records() {
    NAMES=() RECS=()
    [[ -r $DATFILE ]] || return 1
    local name rest
    while IFS=$'\t' read -r name rest; do
        ((${#NAMES[@]} < 16)) || break
        [[ -n $name ]] || continue
        NAMES+=("$name") RECS+=("$rest")
    done < "$DATFILE"
    return 0
}

save_records() {
    [[ $DATFILE == /dev/null ]] && return
    local i
    {
        for ((i = 0; i < ${#NAMES[@]}; i++)); do
            printf '%s\t%s\n' "${NAMES[i]}" "${RECS[i]}"
        done
    } > "$DATFILE" 2>/dev/null
}

rec_get() { # entry index -> R (index 0..39)
    local -a a=(${RECS[$1]})
    R=${a[$2]:-0}
}

rec_set() { # entry index value
    local -a a=(${RECS[$1]})
    local -i i
    for ((i = 0; i < 40; i++)); do a[i]=${a[i]:-0}; done
    a[$2]=$3
    RECS[$1]="${a[*]}"
}

name_text() { # a name as the original printed it: up to 16 letters, then a new line
    local n=${NAMES[$1]}
    if ((${#n} >= 16)); then # no end of the name: the next byte is the count of sessions of game N
        rec_get $1 0
        local -i c=$((R & 0xff))
        ((c > 0 && c < 32)) && { local ch; printf -v ch "\\$(printf '%03o' $c)"; n+=$ch; }
    fi
    text "$n"$'\r\n'
}

# ---------------------------------------------------------------------- menu and password
menu() { # the game, the records and the password; returns 1 to quit
    local st=menu
    MODE=0
    ((MARATH)) && { ((OMODE && (MODE |= 16), KPAR != 2 && (MODE |= 32), WMODE && (MODE = 64))); st=lookup; }
    while true; do
        case $st in
            menu)
                text "$T_MENU"
                wait_key
                text "$KEY"$'\r\n'
                drain
                case $KEY in
                    $'\003') return 1 ;;
                    N) st=lookup ;;
                    O) OMODE=1 MODE=16 st=lookup ;;
                    K) KPAR=8 MODE=32 st=lookup ;;
                    S) KPAR=8 OMODE=1 MODE=48 st=lookup ;;
                    W) KPAR=21 OMODE=1 WMODE=1 MODE=64 st=lookup ;;
                esac ;;
            lookup)
                st=password
                load_records && ((MARATH)) && st=search ;;
            password)
                text "$T_PASSWD"
                read_line
                [[ -z $LINE ]] && return 1
                [[ ${LINE:0:1} == $'\003' ]] && continue
                PASS=$LINE st=search ;;
            search)
                search
                case $? in
                    0) return 0 ;;
                    1) return 1 ;;
                    2) st=password ;;
                    3) st=menu ;;
                esac ;;
        esac
    done
}

search() { # 0 - found or new player, 1 - quit, 2 - password again, 3 - back to the menu
    local -i i
    local n
    for ((i = 0; i < 16; i++)); do
        n=${NAMES[i]:-}
        if [[ -z $n ]]; then
            text "$PASS"$'\r\n'"$T_FIRST"
            wait_key
            text $'\r\n'
            case $KEY in
                N) return 3 ;;
                Y) NAMES[i]=${PASS:0:16} RECS[i]=''; accept $i; return 0 ;;
                *) return 2 ;;
            esac
        fi
        # the name matches if it begins the password (the original compared up to 16 letters)
        [[ ${PASS:0:16} == "$n"* ]] && { NAMES[i]=${PASS:0:16}; accept $i; return 0; }
    done
    text "$T_FULL"$'\r\n'
    return 1
}

accept() {
    ENTRY=$1
    rec_get $1 $((MODE / 2))
    rec_set $1 $((MODE / 2)) $((R + 1 & 0xffff))
    PTS[0]=$((R + 1 & 0xffff))
}

# ---------------------------------------------------------------------- a round
clear_round() {
    local -i i
    SR=() SX=() SD=() SP=() SC=() RR=() RT=() BR=() BT=()
    for ((i = 0; i < 6; i++)); do ((SR[i] = SX[i] = SD[i] = SP[i] = SC[i] = 0)); done
    for ((i = 0; i < 14; i++)); do ((PS[i] = 0, GR[i] = 1)); done
    ((ONSCR = GUNCOL = BTMR = BCAP = ROCKETS = MAXRK = RELOAD = RPER = AUTO = 0, PEOPLE = 14))
}

start_round() { # class
    CLASS=$1
    ((MINROW = CLASS + 2, DELAY = K_DELAY[CLASS], TOTAL = TOCOME = K_TOTAL[CLASS], MAXROW = K_MAXROW[CLASS]))
    ((STUNLEN = K_STUN[CLASS], ROCKETS = MAXRK = K_ROCKETS[CLASS], PENALTY = K_PENALTY[CLASS], RPER = K_RPER[CLASS]))
    ((SLOTS = MAXROW - MINROW))
    ((MARATH)) || drain
    ((++SLOTS > 6 && (SLOTS = 6)))
    make_table
    [[ $TEST == 1 ]] || hide_cursor
    INROUND=1
    OUT+=$'\e[H\e[2J'"$T_TITLE"
    ((NCH += 27))
    ((PPER = 4, PDIR = 0, PCOL = 32))
    put 21 0 "$PEOPLE1"   # the original sent the three lines as one, the terminal wrapped them
    OUT+=$'\e[23;1H'"$PEOPLE2"$'\e[24;1H'"$PEOPLE3"
    ((NCH += 156))
    gun
    NEXT_TICK=0
    local -i r
    while true; do
        marker F
        [[ ${MARS_DUMP:-} == 1 ]] && dump_state >&2
        if [[ $TEST == 1 ]]; then
            ((TESTGAME && FRAMES++, TESTGAME = 1)) # as the tools count: the screens recorded
            ((${MARS_FRAMES:-0} && FRAMES >= MARS_FRAMES)) && exit 0
            while ((${#SCRIPT[@]})) && [[ ${SCRIPT[0]} == f:* ]]; do
                local it=${SCRIPT[0]#f:}
                ((${it%%:*} <= FRAMES)) || break
                unesc "${it#*:}"
                KEYQ+=$KEY
                SCRIPT=("${SCRIPT[@]:1}")
            done
        fi
        cycle
        r=$?
        ((r)) && break
        pace
    done
    INROUND=0
    [[ $TEST == 1 ]] || { flush; show_cursor; }
    results $r
}

dump_state() { # for the tools: the state at the start of a cycle
    local -i i
    local l="tp=$TP tocome=$TOCOME onscr=$ONSCR bcap=$BCAP btmr=$BTMR pcol=$PCOL pdir=$PDIR pper=$PPER pcnt=$PCNT"
    l+=" auto=$AUTO stun=$STUN rockets=$ROCKETS reload=$RELOAD people=$PEOPLE class=$CLASS kpar=$KPAR omode=$OMODE"
    l+=" wmode=$WMODE mode=$MODE"
    for ((i = 0; i < SLOTS; i++)); do l+=" s$i=${SR[i]},${SX[i]},${SD[i]},${SP[i]},${SC[i]}"; done
    echo "$l"
}

cycle() { # one cycle of the round: 0 - go on, 1 - won, 2 - lost, 3 - fled
    if ((WMODE)); then
        rnd
        ((R < 3)) && { rnd; ((R < 3 && (AUTO = ~AUTO))); }
    fi
    at 0 0
    if [[ $TEST == 1 ]]; then
        KEY=${KEYQ:0:1} KEYQ=${KEYQ:1}
    else
        read_key
    fi
    if [[ -n $KEY ]]; then
        case $KEY in
            Q) ((ROCKETS += MAXRK, PTS[4] -= MAXRK)) ;;
            $'\x0e' | A) ((AUTO = ~AUTO)) ;;
            $'\003') return 3 ;;
            ' ') fire ;;
            [1-9]) ((PDIR = PAD_DIR[KEY], PPER = PAD_PER[KEY])) ;;
            P) [[ $TEST == 1 ]] || pause ;;
        esac
    fi
    ((ONSCR && (TIME = (TIME + 4 - PPER) & 0xffff)))
    ((AUTO)) && serv 1
    autopilot
    count || return $?
    course
    move_saucers
    move_rockets
    rocket_saucer
    rocket_bomb
    bombing
    bombs_fall
    bomb_saucer
    rocket_bomb
    bomb_launcher
    bomb_person
    bomb_grave
    people
    while true; do
        spawn
        explosions
        ((TOCOME == 0 || ONSCR != 0)) && break
    done
    launcher
    return 0
}

serv() { # the computer's services: a 32-bit counter
    ((PTS[6] += $1, PTS[6] > 0xffff && (PTS[6] &= 0xffff, SH = (SH + 1) & 0xffff)))
}

fire() {
    ((STUN || ROCKETS == 0)) && return
    ((RR[PCOL])) && return
    ((RR[PCOL] = 20, RT[PCOL] = 0, CNT[4]++, PTS[4]--, ROCKETS--))
}

autopilot() { # with a bomb over the barrel and a live person under it: repair, load and fire
    ((AUTO)) || return
    local -i c=PCOL+1 p
    ((BR[c])) || return
    ((p = PERSON[c]))
    ((p && PS[p - 1] == 0)) || return
    ((STUN)) && { STUN=0; serv 50; }
    ((ROCKETS == 0)) && { ROCKETS=1; serv 5; }
    fire
}

count() { # the number of saucers on the screen; end of the round
    local -i n=TOCOME+ONSCR
    if ((n != LASTCNT)); then
        LASTCNT=n
        ((n == 0)) && return 1
        WON=0
        at 0 24
        num $n
        ((n == 9)) && text ' '
    fi
    ((PEOPLE == 0)) && return 2
    return 0
}

course() { # one saucer may change its course and speed
    local -i i
    for ((i = 0; i < SLOTS; i++)); do
        ((SR[i] > 0)) || continue
        rnd; ((R > 27)) && continue
        rnd; ((R > KPAR)) && continue
        rnd; ((R <= 50 && (SD[i] = -SD[i])))
        rnd; ((SP[i] = (R >> 4) + 3))
        return
    done
}

move_saucers() {
    local -i i
    for ((i = 0; i < SLOTS; i++)); do
        ((SR[i] > 0)) || continue
        ((++SC[i] < SP[i])) && continue
        ((SC[i] = 0, SX[i] += SD[i]))
        if ((SX[i] < 0 || SX[i] > 73)); then # flew away: it will come again
            put ${SR[i]} ${SX[i]} "$BLANK"
            ((SR[i] = 0, TOCOME++, ONSCR--))
        else
            put ${SR[i]} ${SX[i]} "$SAUCER"
        fi
    done
}

move_rockets() {
    local -i k i
    local -a ks=(${!RR[@]})
    for ((i = ${#ks[@]} - 1; i >= 0; i--)); do
        ((k = ks[i]))
        ((RR[k])) || continue
        ((RPER > RT[k])) && { ((RT[k]++)); continue; }
        RT[k]=0
        put ${RR[k]} $((k + 3)) ' '
        if ((--RR[k] <= 1)); then
            unset 'RR[k]' 'RT[k]'
        else
            put ${RR[k]} $((k + 3)) '!'
        fi
    done
    ((MAXRK > ROCKETS && --RELOAD < 0 && (RELOAD = STUNLEN, ROCKETS++)))
}

rocket_saucer() {
    local -i i j
    for ((i = 0; i < SLOTS; i++)); do
        ((SR[i] > 0)) || continue
        for ((j = SX[i] - 2; j <= SX[i] + 2; j++)); do
            ((j >= 0 && RR[j] == SR[i])) || continue
            ((SR[i] = -SR[i], SP[i] = 176, CNT[2]++, PTS[2] += 100))
            unset 'RR[j]' 'RT[j]'
            break
        done
    done
}

rocket_bomb() {
    local -i k i
    local -a ks=(${!RR[@]})
    for ((i = ${#ks[@]} - 1; i >= 0; i--)); do
        ((k = ks[i]))
        ((RR[k] && RR[k] == BR[k + 1])) || continue
        put ${RR[k]} $((k + 3)) ' '
        unset 'RR[k]' 'RT[k]' 'BR[k + 1]'
        ((CNT[3]++, PTS[3] += 10))
    done
}

people_byte() { # the byte the original looked at before bombing: its people, then code
    local -i x=$1
    if ((x < 14)); then R=${PS[x]}
    elif ((x == 14)); then R=PEOPLE
    elif ((x == 15 || x == 19 || x == 29 || x == 37 || x == 71)); then R=0
    else R=1
    fi
}

bombing() {
    local -i i r3 r4 x
    ((--BTMR <= 0 && (BTMR = 20, BCAP < 10 && BCAP++)))
    ((BCAP)) || return
    for ((i = 0; i < SLOTS; i++)); do
        ((SR[i] > 0)) || continue
        ((r4 = (CNT[7] + CNT[2]) >> 1, r3 = CNT[4] - CNT[8]))
        if ((CNT[2] >= r3)); then
            ((r3 = (r3 >> 1) + r4, r3 = (STUNLEN >> 4) + r3, r4 = 0))
            ((ONSCR)) && while :; do ((r4++, r3 -= ONSCR, r3 > 0)) || break; done
            if ((MAXRK != 1)); then
                ((WMODE && (r4 <<= 1)))
                rnd; ((r4 < R)) && continue
            fi
            rnd; ((30 < R)) && continue
        fi
        ((r4 = (50 - ONSCR - TOCOME) >> 1))
        rnd; ((r4 < R)) && continue
        ((x = SX[i]))
        people_byte $x
        ((R == 0)) && { rnd; ((50 < R)) && continue; }
        ((BR[x])) && continue
        ((BR[x] = SR[i], BT[x] = 0, CNT[8]++, BCAP--, PTS[8]++))
    done
}

bombs_fall() {
    local -i c
    for c in ${!BR[@]}; do
        ((BR[c])) || continue
        ((BT[c] > 0)) && { ((BT[c]--)); continue; }
        BT[c]=20
        put ${BR[c]} $((c + 2)) ' '
        if ((++BR[c] > 23)); then
            unset 'BR[c]' 'BT[c]'
        else
            put ${BR[c]} $((c + 2)) 'O'
        fi
    done
}

bomb_saucer() {
    local -i i j
    for ((i = 0; i < SLOTS; i++)); do
        ((SR[i] > 0)) || continue
        for ((j = SX[i] - 2; j <= SX[i] + 2; j++)); do
            ((j >= 0 && BR[j] == SR[i])) || continue
            ((OMODE && (SR[i] = -SR[i]), SP[i] = 176, BR[j] = 0))
            break
        done
    done
}

bomb_launcher() {
    local -i k=PCOL+1
    if ((BR[k] == 20)); then
        ((STUN == 0 && (BR[k] = 0)))
        if ((AUTO)); then
            ((CNT[4]++, PTS[4]--))
            serv 15
        else
            ((STUN = STUNLEN, CNT[5]++, STUNLEN += 5, PTS[5] -= 40))
        fi
    fi
    ((STUN && STUN--))
}

erase_person() {
    local -i c=$(($1 * 5 + 5))
    put 21 $c "$BLANK"
    put 22 $c "$BLANK"
    put 23 $c "$BLANK"
}

bomb_person() {
    local -i k p i
    local -a ks=(${!BR[@]})
    for ((i = ${#ks[@]} - 1; i >= 0; i--)); do
        ((k = ks[i], BR[k] == 21 && (p = PERSON[k]))) || continue
        ((PS[p - 1] == 0)) || continue
        ((PS[p - 1] = 1, BR[k] = 0, PEOPLE--, CNT[7]++, PTS[7] -= PENALTY))
        erase_person $((p - 1))
    done
}

bomb_grave() {
    local -i k p i
    local -a ks=(${!BR[@]})
    for ((i = ${#ks[@]} - 1; i >= 0; i--)); do
        ((k = ks[i], BR[k] == 22 && (p = PERSON[k]))) || continue
        ((GR[p - 1] < 0)) || continue
        ((GR[p - 1] = 0, BR[k] = 0, CNT[9]++, PTS[9] -= 20))
        erase_person $((p - 1))
    done
}

people() { # dying people
    local -i i s c
    for ((i = 13; i >= 0; i--)); do
        ((s = PS[i]))
        ((s == 0 || s > 32)) && continue
        if ((s == 32)); then
            ((GR[i] = -GR[i], PS[i] = 33))
            continue
        fi
        ((c = i * 5 + 5))
        put 21 $c "${DIE1[s]}"
        put 22 $c "${DIE2[s]}"
        put 23 $c "${DIE3[s]}"
        ((PS[i] = s + 1))
    done
}

spawn() { # a new saucer, from one of the sides
    local -i i row slot=-1 r
    ((TOCOME)) || return
    if ((ONSCR > 0)); then rnd; ((8 < R)) && return; fi
    rnd
    ((MAXROW < R || MINROW > R)) && return
    for ((i = 0; i < SLOTS; i++)); do
        ((r = SR[i] < 0 ? -SR[i] : SR[i]))
        if ((SR[i] == 0)); then slot=i
        elif ((r == R)); then return
        fi
    done
    ((slot < 0)) && return
    SR[slot]=$R
    rnd
    if ((R >= 50)); then ((SX[slot] = 73, SD[slot] = -1)); else ((SX[slot] = 0, SD[slot] = 1)); fi
    rnd
    ((SP[slot] = (R >> 4) + 3, SC[slot] = 0, TOCOME--, ONSCR++))
}

explosions() { # shot down saucers blink, may come back to life (games O, S, W) and explode
    local -i i r
    for ((i = 0; i < SLOTS; i++)); do
        ((SR[i] < 0)) || continue
        if ((SP[i] <= 32)); then
            put $((-SR[i])) ${SX[i]} "${EXPL[SP[i]]}"
        elif ((SP[i] & 15)); then
            :
        else
            ((SR[i] = -SR[i]))
            if ((OMODE)); then
                rnd
                ((r = R, WMODE && (r >>= 1)))
                ((r = r + CLASS - (TOTAL - TOCOME - ONSCR - CNT[2]) - 10))
                ((r <= 0)) && continue # alive again
            fi
            if ((SP[i] & 16)); then put ${SR[i]} ${SX[i]} "$BLINK2"; else put ${SR[i]} ${SX[i]} "$BLINK1"; fi
            ((SR[i] = -SR[i]))
        fi
        ((--SP[i] == 0 && (ONSCR--, SR[i] = 0)))
    done
}

launcher() { # moves, turns back at the sides
    local -i edge
    if ((PDIR)); then
        ((edge = PDIR < 0 ? 0 : 73))
        ((--PCNT > 0)) && return
        PCNT=PPER
        ((edge == PCOL)) && { PDIR=-PDIR; return; }
        ((PCOL += PDIR))
    fi
    gun
}

gun() {
    local -i st
    at 20 $PCOL
    ((st = (AUTO ? 4 : 0) | (STUN ? 2 : 0) | (ROCKETS ? 1 : 0)))
    ((PCOL == GUNCOL && st == GUNST)) && return
    ((GUNST = st, GUNCOL = PCOL))
    text "${GUN[st]}"
}

# ---------------------------------------------------------------------- results
results() { # 1 - won, 2 - lost, 3 - fled
    local -i r i c row1=5 row2=5 row3=5 v carry t2 k
    case $1 in
        1) L_CLASS=$L_PRIZE; ((PTS[10] = (6 - CLASS) * 128)) ;;
        3) L_CLASS=$L_PANIC; ((PTS[10] = -10000)) ;;
        2) L_CLASS=$L_PENALTY; ((PTS[10] = -(6 - CLASS) * 128)) ;;
    esac
    OUT+=$'\e[H\e[2J'
    # time and the computer's services, shifted as the original did it (with its carries)
    ((carry = TIME & 1, TIME = TIME >> 1, t2 = (TIME & 0xffff) >= 0x8000 ? (TIME - 0x10000) >> 3 : TIME >> 3))
    ((PTS[1] = -t2 & 0xffff, CNT[1] = TIME, carry = t2 != 0))
    for ((k = 0; k < 3; k++)); do
        ((v = SH & 1, SH = SH >> 1 | carry << 15, carry = v))
        ((v = PTS[6] & 1, PTS[6] = PTS[6] >> 1 | carry << 15, carry = v))
    done
    ((PTS[6] = -PTS[6] & 0xffff, CNT[6] = SH, SH = 0))
    c=$CLASS
    ((CNT[10] = CLASS, PTS[11]++))
    LABEL[10]=$L_CLASS
    for ((i = 0; i < 13; i++)); do
        ((row1++))
        at $row1 29
        num ${CNT[i]:-0}
        CNT[i]=0
        ((row2++))
        at $row2 35
        ((v = ${PTS[i]:-0}))
        if ((v == 0)); then
            ((row1--, row2--))
            continue
        fi
        PTS[i]=0
        ((i != 0 && (PTS[12] = (PTS[12] + v) & 0xffff)))
        num $v
        ((row3++))
        at $row3 0
        text "${LABEL[i]}"
    done
    ((R2 = PTS[12] >= 0x8000 ? PTS[12] - 0x10000 : PTS[12], PTS[12] = 0))
    CLASS=0
    text $'\r\n'
    if (((c >> 1) + 11 <= PEOPLE && R2 >= 0)); then
        WON=1
        if ((c == 0)); then
            text "$T_MASTER"$'\r\n'
            drain
        else
            text "$T_PROMO$((c - 1))"$'\r\n'
        fi
    fi
    records $c
}

records() { # class (6 - marathon): the best result of the player and of all
    local -i off=$((MODE / 2 + 1 + $1)) i best=0 holder=-1
    rec_get $ENTRY $off
    ((R <= R2 && (R = R2)))
    rec_set $ENTRY $off $R
    text "$T_BEST"
    num $R
    text "$T_ABS"
    for ((i = 0; i < ${#NAMES[@]}; i++)); do
        rec_get $i $off
        ((R >= best)) && { best=R; holder=i; }
    done
    ((holder >= 0)) && name_text $holder
    text "$T_WITH"
    num $best
    text $'\r\n'
    save_records
}

# ---------------------------------------------------------------------- the game
marathon() { # the next class of the marathon; 1 - over
    drain
    ((MTOTAL += R2))
    menu || exit 0
    if ((!WON)); then
        text "$T_DROPPED"$'\r\n'
        MARATH=0
        return 1
    fi
    if ((--MCLASS < 0)); then
        text "$T_MRESULT"
        num $MTOTAL
        R2=MTOTAL
        records 6
        MARATH=0
        return 1
    fi
    text "$T_INVITE"
    num $MCLASS
    wait_key
    start_round $MCLASS
    return 0
}

game() {
    local -i polls t0 t
    local first=1
    while true; do
        TIME=0
        clear_round
        if ((MARATH)); then
            marathon
            continue
        fi
        ((first)) || { marker R; TESTGAME=0; [[ $TEST == 1 ]] && ((${#SCRIPT[@]} == 0)) && exit 0; }
        first=0
        OMODE=0 WMODE=0 KPAR=2
        drain
        menu || return
        # the class: the original counted its polls of the keyboard while waiting,
        # that count seeds the random numbers; a key typed ahead made it 0
        polls=0
        text "$T_KLASS"
        while true; do
            if [[ $TEST == 1 ]]; then
                script_next s
                ((polls += ${ITEM%%:*}))
                unesc "${ITEM#*:}"
            else
                flush
                now_us
                t0=NOW
                read_key
                while [[ -z $KEY ]]; do
                    snore 0.01
                    read_key
                done
                now_us
                ((polls += (NOW - t0) / 200))
            fi
            ((SEED = polls & 0xffff))
            if ((SEED == 0)); then
                text "$T_AGAIN$T_KLASS"
                continue
            fi
            text "$KEY"
            case $KEY in
                $'\003') return ;;
                M)
                    save_records
                    ((MCLASS = 6, MTOTAL = 0, R2 = 0, WON = 1, MARATH = 1))
                    marathon
                    break ;;
                [0-5]) start_round $KEY; break ;;
            esac
            text "$T_AGAIN$T_KLASS"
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
    stty -echo -icanon -iexten -isig
    NEXT_TICK=0
    trap on_suspend TSTP
    ((INROUND)) && { hide_cursor; draw_game; }
}

draw_game() { # the screen of the round from its state, after fg (the original only drew changes)
    local -i i s c k
    OUT+=$'\e[H\e[2J'"$T_TITLE"
    ((LASTCNT)) && { at 0 24; num $LASTCNT; }
    for ((i = 0; i < 14; i++)); do
        ((c = i * 5 + 5, s = PS[i]))
        if ((s == 0)); then
            put 21 $c "  ${PEOPLE1:c+2:3}  "; put 22 $c "  ${PEOPLE2:c+2:3}  "; put 23 $c "  ${PEOPLE3:c+2:3}  "
        else
            ((s = s - 1 > 31 ? 31 : s - 1, s < 1 && (s = 1))) # PS is the picture to come
            ((s == 31 && GR[i] == 0)) && { erase_person $i; continue; }
            put 21 $c "${DIE1[s]}"; put 22 $c "${DIE2[s]}"; put 23 $c "${DIE3[s]}"
        fi
    done
    for ((i = 0; i < SLOTS; i++)); do
        ((SR[i] > 0)) && put ${SR[i]} ${SX[i]} "$SAUCER"
        ((SR[i] < 0)) && put $((-SR[i])) ${SX[i]} "${EXPL[SP[i] < 33 ? SP[i] : 2]}"
    done
    for k in ${!BR[@]}; do ((BR[k])) && put ${BR[k]} $((k + 2)) 'O'; done
    for k in ${!RR[@]}; do ((RR[k])) && put ${RR[k]} $((k + 3)) '!'; done
    GUNCOL=-1
    gun
    flush
    NCH=0
}

at_exit() {
    flush
    printf '\e[m\r\n'
    show_cursor
    stty $stty_g
}

main() {
    for ((i = 0; i < 13; i++)); do ((CNT[i] = PTS[i] = 0)); done
    PTS[11]=1 # the original began with 1 here and added one at every result: the first total is one more
    if [[ $TEST == 1 ]]; then
        read -r -a SCRIPT <<< "${MARS_SCRIPT:-}"
        game
        flush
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
    trap exit TERM
    trap on_suspend TSTP
    trap on_resume CONT
    stty -echo -icanon -iexten -isig # ctrl-c is a key of the game
    printf '\e[H\e[2J'
    game
    exit 0
}

main
