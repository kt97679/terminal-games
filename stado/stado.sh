#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev

# STADO (СТАДО, "the herd") written in pure bash
#
# The original is STADO.SAV of the disk image rk6.dsk: «Стадо», "АВТОР ИГРЫ - А. Л. ПАЖИТНОВ", "МЕЛКИЕ ДОРАБОТКИ -
# Р. А. БРОНШТЕЙН", 1988 - a puzzle in Russian, written in Pascal for RT-11 and the DVK's terminal, the Elektronika
# 15IE-00-013. Its source is lost; this version is its machine code read back (stado/tools/README.md), the
# program's numbers and texts its own. The terminal is driven in both its command sets: the VT52 one and its own
# (Esc E), whose codes the program uses to slide its two tables across the screen - at the pace of the 4800-baud
# line, the program's only clock; the screen goes out here through such a line too.
#
# Eight electric turtles, A to H, are in a square pen; lure them out through the exit (+) in alphabetical order.
# On each side of the pen are two sources of attracting radiation, 1 to 8: a source switched on moves the four
# turtles it attracts a step towards its side - each one that sees it (no turtle between it and that side). A
# turtle that reaches the fence escapes; one that reaches the exit out of its turn escapes too.
#
# Keys: a source's number and Return; 0 - the end ("ХОТИТЕ ЗАКОНЧИТЬ ПАРТИЮ?[Y]", Y and Return); the lines are typed
# as RT-11 took them, echoed, Delete and Ctrl-U to correct. Ctrl-Z suspends, Ctrl-C quits.

set -u
export LC_ALL=C

usage() {
    echo "usage: $0 [-b baud] [-h]"
    echo "  -b baud   the terminal line's speed: 4800 (the default, the DVK's), 9600, ...; 0 - no limit"
    echo "keys: a source's number 1-8 and Return; 0 and Return - the end; Ctrl-C quits"
    exit 0
}

declare -i BAUD=4800
while getopts ":b:h" opt; do
    case $opt in
        b) [[ $OPTARG =~ ^[0-9]{1,6}$ ]] || usage; BAUD=10#$OPTARG ;;
        *) usage ;;
    esac
done

# For tests: STADO_TEST=1 runs the program on a script from stdin instead of the keyboard, and prints its output
# as the terminal got it, with \037 at every look at the keyboard that does not wait (stado/tools/stadoorig.py
# runs the original the same way). Lines: "t i c" the key (its code, as the KOI-7 keyboard sent it) typed at the
# i-th look; "k c" a key typed when a .TTYIN that waits needs one; "e i" stop at the i-th look.
TEST=${STADO_TEST:-0}

declare -a CHR=()
init_chr() { local -i n; local h; for ((n = 1; n < 256; n++)); do printf -v h '%02x' $n; printf -v 'CHR[n]' "\\x$h"; done; }

# ---------------------------------------------------------------------------------------------------------
# The program's texts, here in UTF-8; koi_texts makes them the program's KOI-7 bytes (capital Cyrillic letters
# at 0140-0176) at the start
T_TITLE=$'        АВТОР ИГРЫ              - А. Л. ПАЖИТНОВ        (C)\r\n'
T_TITLE+=$'         МЕЛКИЕ ДОРАБОТКИ        - Р. А. БРОНШТЕЙН\r\n'
T_TITLE+=$'\r\n'
T_TITLE+=$'\r\n'
T_TITLE+=$'\r\n'
T_TITLE+=$'\r\n'
T_TITLE+=$'            ССССССС    ТТТТТТТТТ     ААААААА    ДДДДДДДД    ООООООО\r\n'
T_TITLE+=$'           ССССССССС   ТТТТТТТТТ   ААААААААА   ДДДДДДДДД   ООООООООО\r\n'
T_TITLE+=$'           ССС     С   Т  ТТТ  Т   ААА   ААА   ДДД   ДДД   ООО   ООО\r\n'
T_TITLE+=$'           ССС            ТТТ      ААА   ААА   ДДД   ДДД   ООО   ООО\r\n'
T_TITLE+=$'           ССС            ТТТ      ААААААААА   ДДД   ДДД   ООО   ООО\r\n'
T_TITLE+=$'           ССС     С      ТТТ      ААААААААА   ДДД   ДДД   ООО   ООО\r\n'
T_TITLE+=$'           ССССССССС      ТТТ      ААА   ААА   ДДД   ДДД   ООООООООО\r\n'
T_TITLE+=$'            ССССССС      ТТТТТ     ААА   ААА  ДДДДДДДДДДД   ООООООО\r\n'
T_QUESTION=$'ВАМ НУЖНА ИНСТРУКЦИЯ?[Y]'
T_RULES=$'\r\n'
T_RULES+=$'   ВЫ ПАСЕТЕ ЭЛЕКТРИЧЕСКИХ ЧЕРЕПАХ В КВАДРАТНОМ ЗАГОНЕ.ВАША ЗАДАЧА\r\n'
T_RULES+=$' - ВЫМАНИТЬ ИХ ИЗ ЗАГОНА (ВЫХОД ОТМЕЧЕН ПЛЮСИКОМ) ПО ОЧЕРЕДИ В АЛ-\r\n'
T_RULES+=$'ФАВИТНОМ ПОРЯДКЕ. ДЛЯ ЭТОЙ ЦЕЛИ НА КАЖДОЙ СТОРОНЕ ЗАГОНА ИМЕЕТСЯ ПО\r\n'
T_RULES+=$'ДВА РАЗЛИЧНЫХ ИСТОЧНИКА "ПРИТЯГИВАЮЩЕГО ИЗЛУЧЕНИЯ".\r\n'
T_RULES+=$'   ПРИ ВКЛЮЧЕНИИ КАКОГО-ЛИБО "ИСТОЧНИКА" ЧАСТЬ ЧЕРЕПАХ СДВИГАЕТСЯ НА\r\n'
T_RULES+=$'ОДИН ШАГ В СООТВЕТСТВУЮЩУЮ СТОРОНУ.\r\n'
T_RULES+=$'   КАЖДАЯ ЧЕРЕПАХА МОЖЕТ БЫТЬ СДВИНУТА В ЛЮБУЮ СТОРОНУ (ВМЕСТЕ С НЕ-\r\n'
T_RULES+=$'СКОЛЬКИМИ ДРУГИМИ), НО НАБОР ВОЗДЕЙСТВИЙ У КАЖДОЙ ЧЕРЕПАХИ СВОЙ.\r\n'
T_RULES+=$'   ЕСЛИ ЧЕРЕПАХА НЕ ВИДИТ ИЗЛУЧЕНИЯ (МЕЖДУ НЕЙ И "ИСТОЧНИКОМ" ПО ЛИ-\r\n'
T_RULES+=$'НИИ ДВИЖЕНИЯ ИМЕЕТСЯ ЕЩЕ ЧЕРЕПАХА), ТО ОНА НЕ СДВИГАЕТСЯ.\r\n'
T_RULES+=$'   ЕСЛИ ЧЕРЕПАХА ОКАЗЫВАЕТСЯ НА ГРАНИЦЕ ЗАГОНА, НО НЕ НА ВЫХОДЕ, ОНА\r\n'
T_RULES+=$'УБЕГАЕТ. ЧЕРЕПАХА, ПОПАВШАЯ НА ВЫХОД, НО ВНЕ ОЧЕРЕДИ, ТОЖЕ СЧИТАЕТСЯ \r\n'
T_RULES+=$'УБЕЖАВШЕЙ.\r\n'
T_RULES+=$'   В КАЖДЫЙ МОМЕНТ МОЖНО ВКЛЮЧИТЬ ЛЮБОЙ ИСТОЧНИК.\r\n'
T_RULES+=$'   ИСТОЧНИКИ ПРОНУМЕРОВАНЫ ОТ 1 ДО 8.\r\n'
T_RULES+=$'   ДЛЯ ВЫХОДА ИЗ ИГРЫ УКАЖИТЕ "0" ПРИ ОТВЕТЕ НА ВОПРОС О НОМЕРE ИСТО-\r\n'
T_RULES+=$'ЧНИКА.\r\n'
T_RULES+=$'   РАСПОЛОЖЕНИЕ ИСТОЧНИКОВ И ТАБЛИЦЫ СООТВЕТСТВИЯ ИСТОЧНИКОВ И ЧЕРЕ-\r\n'
T_RULES+=$'ПАХ БУДУТ ВЫВЕДЕНЫ НА ЭКРАН.\r\n'
T_RULES+=$'\r\n'
T_RULES+=$'       ЕСЛИ ГОТОВЫ, НАБЕРИТЕ ЛЮБУЮ ЦИФРУ И <BK>'
T_SOURCES=$'\r\n'
T_SOURCES+=$'ИСТОЧНИКИ ПРИТЯГИВАЮЩЕГО ИЗЛУЧЕНИЯ\r\n'
T_SOURCES+=$'  И ПРИТЯГИВАЕМЫЕ ИМИ ЧЕРЕПАХИ:\r\n'
T_SOURCES+=$'       ABCD     EFGH\r\n'
T_SOURCES+=$'           \\   /\r\n'
T_SOURCES+=$'            1 2\r\n'
T_SOURCES+=$'          . . . .\r\n'
T_SOURCES+=$' ADFG <-7 . . . . 3-> ABEF\r\n'
T_SOURCES+=$' BCEH <-8 . . . . 4-> CDGH\r\n'
T_SOURCES+=$'          . . . .\r\n'
T_SOURCES+=$'            5 6\r\n'
T_SOURCES+=$'           /   \\\r\n'
T_SOURCES+=$'       ACEG     BDFH\r\n'
T_TURTLES=$'\r\n'
T_TURTLES+=$'              ЧЕРЕПАХИ\r\n'
T_TURTLES+=$'     И ПРИТЯГИВАЮЩИЕ ИХ ИСТОЧНИКИ:\r\n'
T_TURTLES+=$'  1                 1                 1  \r\n'
T_TURTLES+=$'7 А 3             8 B 3             8 C 4\r\n'
T_TURTLES+=$'  5        1        6        2        5  \r\n'
T_TURTLES+=$'         7 D 4             8 E 3         \r\n'
T_TURTLES+=$'  2        6        2        5        2  \r\n'
T_TURTLES+=$'7 F 3             7 G 4             8 H 4\r\n'
T_TURTLES+=$'  6                 5                 6  \r\n'
T_PLEASE=$'PLEASE                           '
T_QUIT=$'ХОТИТЕ ЗАКОНЧИТЬ ПАРТИЮ?[Y]'
T_BAD=$'???????'
T_WON=$'ВЫИГРАНО: '
T_MISSED=$'   ПРОПУЩЕНО: '
T_WARN=$'\r\nWARNING: ILLEGAL VALUE FOR INTEGER\r\n PROGRAM COUNTER: '   # the runtime's

# KOI-7 N2: the codes 0140-0176 are the capital Cyrillic letters
KOI7=(Ю А Б Ц Д Е Ф Г Х И Й К Л М Н О П Я Р С Т У Ж В Ь Ы З Ш Э Щ Ч)
koi_texts() { # NAME...: the texts as the program's bytes
    local v s
    local -i i
    for v; do
        s=${!v}
        for ((i = 0; i < 31; i++)); do s=${s//${KOI7[i]}/${CHR[0x60 + i]}}; done
        printf -v "$v" '%s' "$s"
    done
}

# ---------------------------------------------------------------------------------------------------------
# The program's variables, by their offsets from its globals' base: X[t] 0 and Y[t] 20 (turtle t's column and
# row in the pen, 1-16; X -1: gone), S0 40 and S1 60 (where they start), F 100 (the pen, F[17x+y]: 0 empty, 1 the
# fence, 2 the exit, -t turtle t), T 1112 (T[4k+i]: the four turtles source k attracts), D 1225 (the way source k
# moves them: 0 down, 1 up, 2 left, 3 right; DX 1236, DY 1246), WON 1102, MISSED 1104, REMAIN 1106, NEXT 1114
# (the turtle whose turn it is), SEED 1274.
declare -ia X=() Y=() S0=() S1=() F=() T=() D=(0 1 1 3 3 0 0 2 2) DX=(0 0 -1 1) DY=(1 -1 0 0)
declare -i WON=0 MISSED=0 REMAIN=0 NEXT=0 SEED=0 R=0 V=0

random3() { # 3440: seed := (seed x 13077 + 6925) and 077777; R := trunc(seed / 32768.0 x 2.5): 0-2
    ((SEED = (SEED * 13077 + 6925) & 0x7fff, R = SEED * 5 >> 16))
}

writeln() { out $'\r\n'; }
letter() { out "${CHR[64 + $1]}"; }               # a turtle: A-H
cell() { # the pen's character for F's value $1 (1270: . ! + and the letters before them)
    case $1 in
        0) out '.' ;; 1) out '!' ;; 2) out '+' ;; *) letter $((-$1)) ;;
    esac
}

sees() { # 1310 T D: no turtle between turtle t and the fence the way d goes
    local -i t=$1 k s=0
    case $2 in
        0) for ((k = Y[t] + 1; k <= 15; k++)); do ((s += F[17 * X[t] + k])); done ;;
        1) for ((k = 2; k <= Y[t] - 1; k++)); do ((s += F[17 * X[t] + k])); done ;;
        2) for ((k = 2; k <= X[t] - 1; k++)); do ((s += F[17 * k + Y[t]])); done ;;
        3) for ((k = X[t] + 1; k <= 15; k++)); do ((s += F[17 * k + Y[t]])); done ;;
    esac
    ((s == 0))
}

move() { # 2664 T D: the turtle's place emptied and shown so, the cursor at its next one
    local -i t=$1 d=$2
    F[17 * X[t] + Y[t]]=0
    out $'\eY'"${CHR[Y[t] + 32]}${CHR[2 * X[t] + 30]}."$'\eY'"${CHR[Y[t] + DY[d] + 32]}${CHR[2 * (X[t] + DX[d]) + 30]}"
}

score() { # 1000: the next turtle in turn (past those gone); the score at the top
    while ((X[NEXT] == -1 && NEXT < 8)); do ((NEXT++)); done
    out $'\a\eH'"$T_WON$WON$T_MISSED$MISSED"$'\r\n'
}

setup() { # 4166-7002: the sources' turtles; the pen and the turtles in it
    local -i i j k
    for ((i = 1; i <= 4; i++)); do ((T[4 + i] = i, T[20 + i] = 2 * i - 1)); done
    T[13]=1 T[14]=2 T[15]=5 T[16]=6 T[29]=1 T[30]=4 T[31]=6 T[32]=7
    for ((i = 1; i <= 4; i++)); do
        for ((j = 1; j <= 4; j++)); do ((T[8 * i + j] = 9 - T[8 * i - 4 + j])); done
    done
    for ((i = 1; i <= 4; i++)); do
        random3; S1[i]=$((2 * R + 4))
        random3; S0[i + 4]=$((2 * R + 4))
        S0[i]=$((2 * i + 3)) S1[i + 4]=$((2 * i + 3))
    done
    for ((i = 2; i <= 15; i++)); do
        for ((j = 2; j <= 15; j++)); do F[17 * i + j]=0; done
    done
    for ((i = 1; i <= 16; i++)); do F[17 + i]=1 F[17 * i + 1]=1 F[17 * 16 + i]=1 F[17 * i + 16]=1; done
    F[17 * 15 + 16]=2
    WON=0 MISSED=0 NEXT=1 REMAIN=8
    for ((i = 1; i <= 8; i++)); do ((X[i] = S0[i], Y[i] = S1[i], F[17 * X[i] + Y[i]] = -i)); done
}

screen() { # 7006-10436: the two tables, slid to the right by the terminal's own commands; the pen
    local -i i j
    local s
    out $'\eE\f'"$T_SOURCES"                      # Esc E: the 15IE-00-013's command set; FF: the screen cleared
    printf -v s '%12s' ''; s=${s// /$'\x15\x13'}   # (NAK: a new line, DC3: a space put in at the cursor)
    for ((i = 1; i <= 45; i++)); do out $'\b'"$s"; done      # BS: the cursor home - the rows 1-12 slide right
    writeln
    out "$T_TURTLES"
    s=${s:0:18}
    for ((i = 1; i <= 38; i++)); do out $'\x17\eY- \eE'"$s"; done   # (ETB: the VT52's command set)
    printf -v s '%31s' ''
    out $'\x17\eH\r\n'"${s// /=}"
    for ((j = 2; j <= 15; j++)); do
        s=$'\r\n'
        for ((i = 1; i <= 16; i++)); do
            case ${F[17 * i + j]} in
                0) s+='.' ;; 1) s+='!' ;; 2) s+='+' ;; *) s+=${CHR[64 - F[17 * i + j]]} ;;
            esac
            s+=$'\eC'                              # the cursor right: every other column left as it was
        done
        out "$s"
    done
    printf -v s '%28s' ''
    out $'\r\n'"${s// /=}+=="
    writeln
}

turn() { # 10706-12342: source K
    local -i k=$1 d i t xs
    d=D[k]
    for ((i = 1; i <= 4; i++)); do
        ((t = T[4 * k + i]))
        ((X[t] >= 0)) || continue
        sees $t $d || continue
        move $t $d
        ((X[t] += DX[d], Y[t] += DY[d]))
        if ((F[17 * X[t] + Y[t]] == 0)); then
            F[17 * X[t] + Y[t]]=-t
            letter $t
        else
            ((xs = X[t], X[t] = -1, REMAIN--))
            out $'\a'
            if ((F[17 * xs + Y[t]] != 2 || t != NEXT)); then ((MISSED++)); else ((WON++)); fi
            score
        fi
    done
}

game() { # 3534
    out $'\x17\eH\eJ\r\n\r\n\r\n\r\n'"$T_TITLE"$'\r\n'"$T_QUESTION"
    first_key
    if [[ $KEY == Y ]]; then
        out $'\eH\eJ'"$T_RULES"$'\r\n'
        read_int 4156; readln
    fi
    setup
    screen
    score
    while ((REMAIN > 0)); do
        out $'\eY3 '"$T_PLEASE"$'\eY3\x27'
        read_int 10624; readln
        if ((V >= 1 && V <= 8)); then
            turn $V
        elif ((V == 0)); then
            out $'\eY3 '"$T_QUIT"
            read_char; readln
            [[ $KEY == Y ]] && break
        else
            out "$T_BAD"
        fi
    done
}

# ---------------------------------------------------------------------------------------------------------
# The runtime's reading of the terminal: a line at a time (26624), RLINE; the window on it at RPOS, a new line
# read only when the window must go past the old one's end (LAZY: after readln)
RLINE='' W=''
declare -i RPOS=0 LAZY=1

fill() { # the runtime's .TTYIN, that waits, till LF
    RLINE=''
    while :; do
        ttyin
        RLINE+=$KEY
        [[ $KEY == $'\n' ]] && break
    done
    RPOS=0 LAZY=0
}
window() { ((LAZY)) && fill; W=${RLINE:RPOS:1}; }
next() { ((++RPOS >= ${#RLINE})) && LAZY=1; window; }   # (past the line's end: the next line)

readln() { # 21152: the rest of the line read away
    window
    while [[ $W != $'\n' ]]; do ((RPOS++)); W=${RLINE:RPOS:1}; done
    LAZY=1
}

read_char() { window; KEY=$W; } # 21042

read_int() { # 20566 PC: V - an integer: blanks and empty lines skipped, a comma, a sign, digits; none, or too
    local -i r1=0 r2=0 c d o    # many: the runtime's warning with the reading's place in the program, and -32768
    window
    printf -v c '%d' "'$W"
    while ((c <= 32)); do next; printf -v c '%d' "'$W"; done
    if ((c == 44)); then
        next; printf -v c '%d' "'$W"
        while ((c <= 32)); do next; printf -v c '%d' "'$W"; done
    fi
    if ((c == 43 || c == 45)); then
        ((c == 45 && (r2 |= 0x8000)))
        next; printf -v c '%d' "'$W"
    fi
    while ((d = c - 48, d >= 0 && d < 10)); do
        ((r2 |= 1, r2 & 0x8000 && (d = -d & 0xffff)))
        # r1 x 10 + d as the PDP-11 did it, overflow noted (ASL, ADD, ASL, ASL, ADD)
        ((o = r1, r1 = r1 << 1 & 0xffff, (o ^ r1) & 0x8000 && (r2 |= 0x80)))
        ((d = (d + r1) & 0xffff))
        ((o = r1, r1 = r1 << 1 & 0xffff, (o ^ r1) & 0x8000 && (r2 |= 0x80)))
        ((o = r1, r1 = r1 << 1 & 0xffff, (o ^ r1) & 0x8000 && (r2 |= 0x80)))
        ((o = r1, r1 = (r1 + d) & 0xffff, ~(o ^ d) & (o ^ r1) & 0x8000 && (r2 |= 0x80)))
        next; printf -v c '%d' "'$W"
    done
    if (((r2 & 0xff) == 1)); then
        ((V = r1 > 32767 ? r1 - 65536 : r1))
    else
        out "$T_WARN$1"$'\r\n'
        V=-32768
    fi
}

# ---------------------------------------------------------------------------------------------------------
# The line: what the program writes goes out at BAUD (CT microseconds a character, 10 bits); the program
# runs on (its time PT) till RT-11's ring of 64 characters is full
declare -i CT=0 PT=0 LF=0

out() {
    local -i i t
    if [[ $TEST == 1 ]]; then
        printf '%s' "$1"
        return
    fi
    vt52 "$1"
    if ((CT == 0)); then
        printf '%s' "${U_TEXT[@]}"
        return 0
    fi
    now_us                                         # (bash's own time is not the program's: PT may lag
    ((PT < NOW - 200000 && (PT = NOW - 200000), t = LF > PT ? LF : PT))   # behind now, a little)
    for ((i = 0; i < ${#U_TEXT[@]}; i++)); do
        ((t += U_LEN[i] * CT, Q_DUE[QT] = t))
        Q_TEXT[QT++]=${U_TEXT[i]}
    done
    ((LF = t, LF - 64 * CT > PT && (PT = LF - 64 * CT)))
    return 0
}

declare -a Q_TEXT=() U_TEXT=() SCRIPT=()
declare -ia Q_DUE=() U_LEN=() T_KEY=()
declare -i QH=0 QT=0 SP=0 LOOKS=0 STOP_AT=-1

flush_line() { # what the line has sent by now (NOW is now after it)
    local s=''
    now_us
    while ((QH < QT && Q_DUE[QH] <= NOW)); do s+=${Q_TEXT[QH++]}; done
    [[ -n $s ]] && printf '%s' "$s"
    ((QH == QT && QH)) && { Q_TEXT=() Q_DUE=() QH=0 QT=0; }
    return 0
}

line_wait() { # line_wait TIME: the program waits till then (microseconds), the line sending meanwhile
    local -i d
    while :; do
        flush_line
        ((NOW >= $1)) && return 0
        ((d = $1 - NOW, d > 3000 && (d = 3000)))
        ((QH < QT && Q_DUE[QH] - NOW < d)) && ((d = Q_DUE[QH] - NOW))
        snore_us $((d < 500 ? 500 : d))
    done
}

line_drop() { # Ctrl-Z, the end: what the line has not sent yet goes at once
    flush_line
    ((QH < QT)) && printf '%s' "${Q_TEXT[@]:QH}"
    Q_TEXT=() Q_DUE=() QH=0 QT=0
    return 0
}

# ---------------------------------------------------------------------------------------------------------
# The keyboard, as RT-11 had it with the job status word's special mode off: the keys typed go into its ring as
# a line, echoed and edited (Delete, Ctrl-U), that the program gets after Return, with CR LF. Small letters stay
# small (the program sets TTLC$); the KOI-7 keyboard sent Latin letters as capitals and the Cyrillic ones as the
# codes 0140-0176 (and here so do the keys of a Latin or a Russian layout).
RING=''
declare -i RLINES=0

typed() { # typed KEY: a key into the ring
    local k=$1 tail
    tail=${RING##*$'\n'}
    case $k in
        $'\r'|$'\n') RING+=$'\r\n'; ((RLINES++)); out $'\r\n' ;;
        $'\x7f'|$'\b') [[ -n $tail ]] && { RING=${RING%?}; out $'\b \b'; } ;;
        $'\x15') RING=${RING:0:${#RING}-${#tail}}; out $'^U\r\n' ;;
        *) [[ $k > $'\x1f' ]] && { RING+=$k; out "$k"; } ;;
    esac
    return 0
}

take() { # what .TTYIN gets from the ring: KEY; 1 if nothing
    [[ -n $RING ]] && ((RLINES)) || return 1
    KEY=${RING:0:1} RING=${RING:1}
    [[ $KEY == $'\n' ]] && ((RLINES--))
    return 0
}

poll() { # .TTYIN that does not wait: KEY, 1 if nothing
    if [[ $TEST == 1 ]]; then
        ((++LOOKS))
        printf '\037'
        ((STOP_AT >= 0 && LOOKS > STOP_AT)) && exit 0
        ((T_KEY[LOOKS])) && typed "${CHR[T_KEY[LOOKS]]}"
        take
        return
    fi
    line_wait $PT
    feed
    take
}

first_key() { # 4012: a look till a key - in line mode till Return - the looks counted into SEED (one a 114
    local -i n=1 t0      # instructions: 228 microseconds); the rest of the line read away
    if [[ $TEST == 1 ]]; then
        until poll; do ((n++)); done
    else
        line_wait $PT
        t0=PT
        feed
        until take; do
            while ! key_within_us 20000; do flush_line; done
            now_us; PT=NOW
            feed
        done
        now_us
        ((n = (NOW - t0) / 228 + 1, PT = NOW))
    fi
    ((SEED = n & 0xffff))
    local k=$KEY
    while poll; do :; done
    KEY=$k
}

ttyin() { # the runtime's .TTYIN, that waits: KEY
    if [[ $TEST == 1 ]]; then
        until take; do
            ((SP < ${#SCRIPT[@]})) || exit 0
            typed "${CHR[SCRIPT[SP++]]}"
        done
        return
    fi
    line_wait $PT
    feed
    until take; do
        while ! key_within_us 20000; do flush_line; done
        now_us; PT=NOW
        feed
    done
    now_us; PT=NOW
}

feed() { # the keys typed by now into the ring
    while key_there; do
        read_key
        [[ -n $KEY ]] && typed "$KEY"
    done
    return 0
}

# (see spcinv.sh: bash's timed read on a terminal loses keys, so it is never used on one)
key_there() { read -t 0 <&0; }

key_within_us() { # key_within_us MICROSECONDS: 0 as soon as a key is there, 1 if none came in that time
    local -i end d
    now_us
    ((end = NOW + $1))
    while ! key_there; do
        now_us
        ((NOW >= end)) && return 1
        ((d = end - NOW, d > 3000 && (d = 3000)))
        snore_us $d
    done
}

# Cyrillic letters typed (UTF-8: 0320 0220-0257 А-Я, 0320 0260-0277 а-п, 0321 0200-0217 р-я; Ё ё as Е) ->
# KOI-7: the capital letters' codes
KEYMAP=(97 98 119 103 100 101 118 122 105 106 107 108 109 110 111 112 114 115 116 117 102 104 99 126 123 125
        127 121 120 124 96 113)

read_key() { # a key that is there: KEY as the KOI-7 keyboard sent it ('' none: an arrow, a key it had not)
    local k k2 seq=''
    local -i b c
    IFS= read -rsn1 -d '' k || exit 0             # no terminal left: the end
    KEY=''
    case $k in
        $'\e')
            if key_within_us 20000; then
                IFS= read -rsn1 -d '' k2 || exit 0
                if [[ $k2 == [[O] ]]; then
                    while key_within_us 20000 && IFS= read -rsn1 -d '' k; do seq+=$k; [[ $k == [A-Za-z~] ]] && break; done
                fi
            fi ;;
        $'\n') KEY=$'\r' ;;
        [a-z]) printf -v c '%d' "'$k"; KEY=${CHR[c - 32]} ;;
        $'\xd0'|$'\xd1')
            key_within_us 20000 && IFS= read -rsn1 -d '' k2 || return 0
            printf -v b '%d' "'$k2"
            if [[ $k == $'\xd0' ]]; then
                ((b == 0x81)) && b=0x95
                ((b >= 0x90 && b <= 0xbf)) && KEY=${CHR[KEYMAP[(b - 0x90) % 32]]}
            else
                ((b == 0x91)) && b=0xb5
                ((b >= 0x80 && b <= 0x8f)) && KEY=${CHR[KEYMAP[b - 0x80 + 16]]}
                ((b == 0xb5)) && KEY=${CHR[KEYMAP[5]]}
            fi ;;
        *) printf -v c '%d' "'$k"; ((c < 128)) && KEY=$k ;;
    esac
    return 0
}

now_us() { local t=${EPOCHREALTIME/[.,]/}; NOW=$((10#$t)); }
declare -i NOW=0

# The screen as the terminal has it, for Ctrl-Z and fg: SCREEN[row] (KOI-7 codes), the cursor at CR, CC; M15 the
# command set (0: the VT52's, 1: the 15IE-00-013's own, after Esc E; ETB goes back)
declare -a SCREEN=()
declare -i CR=0 CC=0 M15=0
clear_shadow() { local -i r; for ((r = 0; r < 24; r++)); do SCREEN[r]=$BLANKS; done; }

koi() { # koi TEXT: KT - as the terminal showed it: 0140-0176 the capital Cyrillic letters
    local s=$1 c
    local -i i n
    if [[ $s != *[$'\x60'-$'\x7e']* ]]; then KT=$s; return; fi
    KT=''
    for ((i = 0; i < ${#s}; i++)); do
        c=${s:i:1}
        printf -v n '%d' "'$c"
        if ((n >= 0x60 && n < 0x7f)); then KT+=${KOI7[n - 0x60]}; else KT+=$c; fi
    done
}
KT=''

vt52() { # the codes in $1 to today's ANSI: U_TEXT[i] - a piece, U_LEN[i] - its characters on the line; the shadow
    local s=$1 run c a    # screen kept. A line address past the screen leaves the cursor on its line, a column
    local -i n k r        # past 79 puts it at 79 (the VT52's way)
    U_TEXT=() U_LEN=()
    while [[ -n $s ]]; do
        run=${s%%[$'\e\b\n\r\a\x0c\x13\x15\x17']*}
        if [[ -n $run ]]; then
            n=${#run}
            koi "$run"; U_TEXT+=("$KT") U_LEN+=($n)
            if ((CC + n > 80)); then               # the terminal stays at 79: the last character is what shows
                SCREEN[CR]=${SCREEN[CR]:0:CC}${run:0:80-CC-1}${run: -1}
            else
                SCREEN[CR]=${SCREEN[CR]:0:CC}$run${SCREEN[CR]:CC+n}
            fi
            ((CC = CC + n > 79 ? 79 : CC + n))
            s=${s:n}
            continue
        fi
        c=${s:0:1} s=${s:1}
        a='' n=1
        case $c in
            $'\e')
                c=${s:0:1} s=${s:1} n=2
                case $c in
                    Y)  printf -v r '%d' "'${s:0:1}"; ((r -= 32))
                        printf -v k '%d' "'${s:1:1}"; ((k -= 32))
                        ((r >= 0 && r <= 23)) && CR=r
                        ((k < 0)) && k=0; ((k > 79)) && k=79
                        CC=k
                        s=${s:2} n=4
                        a=$'\e['"$((CR + 1));$((CC + 1))H" ;;
                    H) CR=0 CC=0 a=$'\e[H' ;;
                    J) clear_from; a=$'\e[J' ;;
                    K) SCREEN[CR]=${SCREEN[CR]:0:CC}${BLANKS:CC}; a=$'\e[K' ;;
                    A) ((CR > 0 && CR--)); a=$'\e[A' ;;
                    B) ((CR < 23 && CR++)); a=$'\e[B' ;;
                    C) ((CC < 79 && CC++)); a=$'\e[C' ;;
                    D) ((CC > 0 && CC--)); a=$'\e[D' ;;
                    E) M15=1 ;;
                esac ;;
            $'\x17') M15=0 ;;
            $'\b') if ((M15)); then CR=0 CC=0 a=$'\e[H'; else ((CC > 0 && CC--)); a=$'\b'; fi ;;
            $'\f') ((M15)) && { CR=0 CC=0; clear_shadow; a=$'\e[H\e[2J'; } ;;
            $'\x13') ((M15)) && { SCREEN[CR]=${SCREEN[CR]:0:CC}' '${SCREEN[CR]:CC:79-CC}; a=$'\e[@'; } ;;
            $'\x15') if ((M15)); then CC=0; line_down; a=$'\r'$A; fi ;;
            $'\n') line_down; a=$A ;;
            $'\r') CC=0 a=$'\r' ;;
            $'\a') a=$'\a' ;;
        esac
        U_TEXT+=("$a") U_LEN+=($n)
    done
}
printf -v BLANKS '%80s' ''
A=''
line_down() { if ((CR < 23)); then ((CR++)); A=$'\e[B'; else SCREEN=("${SCREEN[@]:1}" "$BLANKS"); A=$'\n'; fi; }

clear_from() { # ESC J: from the cursor to the end of the screen
    local -i r
    SCREEN[CR]=${SCREEN[CR]:0:CC}${BLANKS:CC}
    for ((r = CR + 1; r < 24; r++)); do SCREEN[r]=$BLANKS; done
}

redraw() {
    local -i r
    local s=$'\e[H\e[2J'
    for ((r = 0; r < 24; r++)); do koi "${SCREEN[r]%"${SCREEN[r]##*[! ]}"}"; s+=$'\e['"$((r + 1));1H$KT"; done
    printf '%s\e[%d;%dH' "$s" $((CR + 1)) $((CC + 1))
}

snore_us() { # sleeps $1 microseconds
    local t
    printf -v t '%d.%06d' $(($1 / 1000000)) $(($1 % 1000000))
    [[ -n "${_snore_fd:-}" ]] || { exec {_snore_fd}<> <(:); } 2>/dev/null ||
    {
        local fifo
        fifo=$(mktemp -u)
        mkfifo -m 700 "$fifo"
        exec {_snore_fd}<>"$fifo"
        rm "$fifo"
    }
    read -t "$t" -u $_snore_fd || :
}

on_suspend() {
    line_drop
    printf '\e[?7h\e[24;1H\r\n'
    stty $stty_g
    trap - TSTP
    kill -TSTP $$
}

on_resume() { # (IFS may be read's empty one: a trap runs inside it; no read or $(...) in it - see GOALS)
    local IFS=$' \t\n'
    stty -echo -icanon -iexten
    printf '\e[?7l'
    Q_TEXT=() Q_DUE=() QH=0 QT=0                   # the screen as it is to be, at once
    now_us; LF=NOW PT=NOW
    redraw
    trap on_suspend TSTP
}

at_exit() {
    line_drop
    printf '\e[0m\e[?7h\e[24;1H\r\n'
    stty $stty_g 2>/dev/null
}

main() {
    init_chr
    koi_texts T_TITLE T_QUESTION T_RULES T_SOURCES T_TURTLES T_PLEASE T_QUIT T_BAD T_WON T_MISSED
    if [[ $TEST == 1 ]]; then
        local l
        while IFS= read -r l; do
            case $l in
                t\ *) l=${l#t }; T_KEY[10#${l% *}]=10#${l#* } ;;
                k\ *) SCRIPT+=($((10#${l#k }))) ;;
                e\ *) STOP_AT=10#${l#e } ;;
            esac
        done
        game
        exit 0
    fi
    [[ -t 0 && -t 1 ]] || { echo "stado needs a terminal"; exit 1; }
    local rows cols
    IFS=' ' read -r rows cols < <(stty size 2>/dev/null)
    ((${rows:-24} >= 24 && ${cols:-80} >= 80)) ||
        { echo "Terminal should be at least 80x24, current size is ${cols}x${rows}"; exit 1; }
    [[ -n ${EPOCHREALTIME:-} ]] || { echo "bash 5 or newer is needed (EPOCHREALTIME)"; exit 1; }
    ((BAUD)) && CT=10000000/BAUD
    clear_shadow
    stty_g=$(stty -g)
    trap at_exit EXIT
    trap exit TERM INT
    trap on_suspend TSTP
    trap on_resume CONT
    stty -echo -icanon -iexten
    printf '\e[?7l'                                # no wrapping at the last column, as on the terminal
    now_us; PT=NOW
    game
}

main "$@"
