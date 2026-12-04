#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev

# Kalah (КАЛАХ) game written in pure bash
#
# This is a reimplementation of KALAH for soviet PDP-11 clones (DVK, SM-4 with
# RT-11 and a 15IE-00-013 terminal), a Pascal program of 1983 whose author is
# unknown. It is KALAH.SAV of the games disk of the soviet-tetris project; the
# screen, the rules and the computer's play here were taken from its
# disassembly, and the computer chooses the same moves as the original.
#
# Kalah is a game of the mancala family: two rows of six pits with six seeds
# in each, and a store - the kalah - for each player. A move takes all the
# seeds of one of your pits and sows them one by one counterclockwise into
# the next pits, your kalah included and the opponent's skipped. If the last
# seed falls into your kalah, you move again. If it falls into an empty pit of
# yours and the opposite pit is not empty, it takes that pit's seeds to your
# kalah. When the pits of a side are empty, the other side's seeds go to its
# kalah; the game is over then, or when a kalah has more than 36 seeds.
#
# Each side - A at the top, B at the bottom - is played by a person or by the
# computer, which looks the given number of moves ahead (1-10; a move again
# counts as a move). It took about a second for a move at depth 3 on the
# DVK, five at 4, half a minute at 5, and so on; it takes the same time here.
# Answer the questions with a letter and Enter: М (or M) - machine, Ч (or ^)
# - person; A or B goes first (Cyrillic В is not B for the program, Б is).
# A move is the number of a pit, 1-6, and Enter. The program never ends: after
# a game it waits for a key and begins the next one (the original began it a
# second later, which -n does). Ctrl-C quits.

set -u
export LC_ALL=C # bytes: the texts are UTF-8, input is decoded here

usage() {
    echo "usage: $0 [-o] [-n] [-b baud] [-h]"
    echo "  -o       original characters of the 15IE-00-013 terminal: | was shown as Э,"
    echo "           small Latin letters as Cyrillic ones"
    echo "  -n       no key after a game: the next one begins a second later, as in the original"
    echo "  -b baud  speed of the emulated terminal line, 4800 by default"
    echo "answers: М or M - machine, Ч or ^ - person, then A or B; a move: 1-6; ctrl-c quits"
    exit 0
}

use_original=false
wait_end=true
declare -i BAUD=4800
while getopts ":onb:h" opt; do
    case $opt in
        o) use_original=true ;;
        n) wait_end=false ;;
        b) [[ $OPTARG =~ ^[0-9]+$ ]] && ((OPTARG >= 300 && OPTARG <= 1000000)) || usage
           BAUD=$OPTARG ;;
        *) usage ;;
    esac
done

# For tests: KALAH_TEST=1 plays the lines of KALAH_SCRIPT (one a line) instead of the
# keyboard and does not wait. Before every line the game reads it prints \037L, before
# every move \037M, when a game is over \037E. KALAH_GAMES stops it after so many games.
TEST=${KALAH_TEST:-0}

# ---------------------------------------------------------------------- texts
# as the original sent them: Cyrillic between SO and SI; the length is the bytes it sent
T_WHO='КТО ИГРАЕТ ЗА ' T_WHAT='? (М-МАШИНА,Ч-ЧЕЛОВЕК)-' # the second one leaves the terminal in SO
T_DEPTH='ГЛУБИНА ПРОСМОТРА ДЛЯ ' T_FIRST='КТО ХОДИТ ПЕРВЫЙ А ИЛИ В ?'
T_KALAH='КАЛАХ ' T_MOVES='ХОДИТ '
T_BAD='Bad integer'
T_PRESS='НАЖМИТЕ ЛЮБУЮ КЛАВИШУ'
$use_original && T_BAD='BАД ИНТЕГЕР'
# KOI-7 N2: codes 140-176 are capital Cyrillic letters, and 100-136 small ones after SO
KOI7=(Ю А Б Ц Д Е Ф Г Х И Й К Л М Н О П Я Р С Т У Ж В Ь Ы З Ш Э Щ Ч)
koi7=(ю а б ц д е ф г х и й к л м н о п я р с т у ж в ь ы з ш э щ ч ъ)
# Unicode Cyrillic letters (А is 1040) -> KOI-7 codes: А-Я, then а-я as the same capitals
KEYMAP=(97 98 119 103 100 101 118 122 105 106 107 108 109 110 111 112 114 115 116 117 102 104 99 126 123 125
        127 121 120 124 96 113)

# ---------------------------------------------------------------------- the computer's tables
# T: what a pit adds to its side's sum in the evaluation, by its seeds (mod 13, 0-12) and number (1-6)
T=(7 7 7 7 7 7  8 8 8 8 8 7  9 9 9 9 8 6  10 10 10 9 7 5  11 11 10 8 6 4  12 11 9 7 5 3
   12 10 8 6 4 2  11 9 7 5 3 1  10 8 6 4 2 2  9 7 5 3 3 3  8 6 4 4 4 4  7 5 5 5 5 5  6 6 6 6 6 6)
# The evaluation was in F_floating (24-bit fractions, every result truncated): kalah + 17.3/(37 - kalah)
# - 40/sum for each side, the difference + 1.72. Here those numbers are integers, units of 2^-25.
C_HI=8#41212 C_LO=8#63146 D_HI=8#40334 D_LO=8#24366   # 17.3 and 1.72 as the program had them
declare -ia W P Q A
declare -i CF DF WIN LOSS LOW

t24() { # RES = $1 with its fraction cut to 24 bits, toward 0, as the FIS instructions did
    local -i a=$1 s=0 h n
    ((a < 0 && (s = 1, a = -a), h = a >> 24))
    ((h)) && ((n = h >= 256 ? (h >= 4096 ? (h >= 16384 ? (h >= 32768 ? 16 : 15) : (h >= 8192 ? 14 : 13)) :
        (h >= 1024 ? (h >= 2048 ? 12 : 11) : (h >= 512 ? 10 : 9))) : (h >= 16 ? (h >= 64 ? (h >= 128 ? 8 : 7) :
        (h >= 32 ? 6 : 5)) : (h >= 4 ? (h >= 8 ? 4 : 3) : (h >= 2 ? 2 : 1))), a = a >> n << n))
    ((RES = s ? -a : a))
}

tables() {
    local -i n p k s q
    ((CF = (((C_HI & 0x7f) | 0x80) << 16 | C_LO) << ((C_HI >> 7 & 0xff) - 128 - 24 + 25)))
    ((DF = (((D_HI & 0x7f) | 0x80) << 16 | D_LO) << ((D_HI >> 7 & 0xff) - 128 - 24 + 25)))
    ((WIN = 10000 << 25, LOSS = -WIN, LOW = -20000 << 25))
    for ((n = 0; n <= 72; n++)); do
        for ((p = 0; p < 6; p++)); do ((W[n * 6 + p] = n ? T[n % 13 * 6 + p] : 0)); done
    done
    for ((k = 0; k <= 36; k++)); do
        t24 $((CF / (37 - k)))
        t24 $(((k << 25) + RES))
        P[k]=$RES
    done
    for ((s = 1; s <= 72; s++)); do
        t24 $(((40 << 25) / s))
        Q[s]=$((-RES))
    done
    for ((k = 0; k <= 36; k++)); do # A: a side's part, by its kalah and sum
        for ((s = 1; s <= 72; s++)); do
            t24 $((P[k] + Q[s]))
            A[k * 73 + s]=$RES
        done
    done
}

# ---------------------------------------------------------------------- state
# the board: B[side * 8] is the kalah of the side (0 - A, 1 - B), +1..+6 its pits, +7 the seeds in them
declare -ia B MACH DEPTH
declare -i SIDE MV DRAW=1 SO=0
NAME=(A B)
OUT='' NCH=0 INSTR=0                              # output and its bytes on the line, instructions run
declare -i GAMES=0
SCRIPT=() LINE_CODES=() INPOS=-1                  # the line being read: KOI-7 codes, the place in it
declare -i NODES LEAVES CHILDREN SEEDS NZ         # what a search did, for its time on the original

# ---------------------------------------------------------------------- output
code() { # row or column as the original sent it (+31, 7 bits on the line) -> the terminal's 0-based one
    local -i v=$(((($1 + 31) & 127) - 32))
    ((RES = v < 0 ? 0 : v > $2 ? $2 : v))
}

at() { # ESC Y row column, 1-based as in the program
    local -i r c
    code $1 23; r=RES
    code $2 79; c=RES
    OUT+=$'\e['"$((r + 1));$((c + 1))H"
    ((NCH += 4))
}

text() { # text as is, and the bytes it took on the line
    OUT+=$1
    ((NCH += ${2:-${#1}}))
}

cyr() { # Cyrillic text and the bytes it took: SO text SI, or SO text (so: 1)
    OUT+=$1
    ((NCH += $2, SO = ${3:-0}))
}

ch() { # a character of the KOI-7 code $1, as the terminal showed it
    local -i c=$1
    if ((c >= 0x60 && c < 0x7f)); then
        if ((c == 0x7c)) && ! $use_original; then OUT+='|'; else OUT+=${KOI7[c - 0x60]}; fi
    elif ((c >= 0x40 && c < 0x60 && SO)) && $use_original; then
        OUT+=${koi7[c - 0x40]}
    else
        printf -v RES "\\$(printf '%03o' $c)"
        OUT+=$RES
    fi
    ((NCH++))
}

num() { # write(n:width)
    local s
    printf -v s "%${2}d" $1
    OUT+=$s
    ((NCH += ${#s}))
}

SCREEN=''                                         # what was written since the screen was cleared
flush() {
    printf '%s' "$OUT"
    SCREEN+=$OUT
    OUT=''
}

cls() {
    flush
    SCREEN=''
    text $'\e[H\e[2J' 4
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

# The time of the original: the program ran 500000 instructions a second (a DVK) and the
# line took 10 bits a character; RT-11 kept 64 characters of output, so the program waited
# only when they were more. MT: the program's time, LF: when the line has sent everything,
# LAST: the time shown so far (microseconds of the model, from T0 of the real clock).
declare -i MT=0 LF=0 LAST=0 T0=0
pace() {
    flush
    [[ $TEST == 1 ]] && { NCH=0 INSTR=0; return; }
    local -i ct=$((10000000 / BAUD)) target d
    ((MT += INSTR * 2, INSTR = 0))
    ((NCH)) && ((LF = (LF > MT ? LF : MT) + NCH * ct, NCH = 0, MT = MT > LF - 65 * ct ? MT : LF - 65 * ct))
    ((target = MT > LF ? MT : LF, d = target - LAST))
    if [[ -n ${EPOCHREALTIME:-} ]]; then # bash 5: the time spent here is taken off the wait
        now_us
        ((T0 == 0 || NOW - T0 - LAST > 500000)) && T0=$((NOW - LAST))
        ((d = T0 + target - NOW))
    fi
    LAST=$target
    ((d > 0)) && snore "$((d / 1000000)).$(printf '%06d' $((d % 1000000)))"
}

resync() { # after a line was typed: the time goes on from now
    ((MT = LF = LAST = T0 = 0))
}

delay() { # the program's delay loop: 2000 times n empty turns
    ((INSTR += 26012 + 8000 * $1))
    pace
}

# ---------------------------------------------------------------------- input
# A line, read as RT-11 read it: echoed, BS or DEL erases, ctrl-u starts again; the program
# gets it at Enter. Keys as the KOI-7 keyboard sent them: Latin letters as capitals, Cyrillic
# letters as the codes 140-177 (Ъ was DEL).
# a key: its UTF-8 bytes -> RES, the code the KOI-7 keyboard sent (0: none)
key_code() {
    local -i b0 b1 cp
    printf -v b0 '%d' "'${1:0:1}"
    if ((b0 < 0x80)); then
        ((RES = b0 >= 0x61 && b0 <= 0x7a ? b0 - 32 : b0 >= 32 && b0 < 127 ? b0 : 0))
    elif ((${#1} == 2 && (b0 == 0xd0 || b0 == 0xd1))); then
        printf -v b1 '%d' "'${1:1:1}"
        ((cp = (b0 & 0x1f) << 6 | (b1 & 0x3f), cp == 0x401 || cp == 0x451 ? (cp = 0x415) : 0,
          cp >= 0x430 && cp < 0x450 ? (cp -= 0x20) : 0))
        ((RES = cp >= 0x410 && cp < 0x430 ? KEYMAP[cp - 0x410] : 0))
    else
        RES=0
    fi
}

utf8_len() { # the length of the UTF-8 character that begins with the byte $1
    local -i b
    printf -v b '%d' "'$1"
    ((RES = b < 0xc0 ? 1 : b < 0xe0 ? 2 : b < 0xf0 ? 3 : 4))
}

read_line() { # LINE_CODES: the codes of a line
    marker L
    LINE_CODES=()
    local k k2
    local -i i n
    if [[ $TEST == 1 ]]; then
        ((${#SCRIPT[@]})) || exit 0
        local line=${SCRIPT[0]}
        SCRIPT=("${SCRIPT[@]:1}")
        for ((i = 0; i < ${#line}; i += n)); do
            utf8_len "${line:i:1}"
            n=RES
            key_code "${line:i:n}"
            ((RES)) && { LINE_CODES+=($RES); ch $RES; }
        done
        text $'\r\n'
        flush
        return
    fi
    flush
    while true; do
        IFS= read -r -n1 -d '' k || exit 0
        utf8_len "$k"
        for ((n = RES; n > 1; n--)); do IFS= read -r -n1 -d '' -t 0.05 k2 && k+=$k2; done
        key_code "$k"
        case $k in
            $'\r' | $'\n') text $'\r\n'; flush; break ;;
            $'\x15') LINE_CODES=(); text $'\r\n'; flush ;;
            $'\e') while IFS= read -r -n1 -d '' -t 0.05 k && [[ $k != [A-Za-z~] ]]; do :; done ;;
            *) if ((RES == 127)) || [[ $k == $'\x7f' || $k == $'\b' ]]; then # Ъ was DEL on the KOI-7 keyboard
                   ((${#LINE_CODES[@]})) && { unset 'LINE_CODES[-1]'; text $'\b \b'; flush; }
               elif ((RES && ${#LINE_CODES[@]} < 80)); then
                   LINE_CODES+=($RES); ch $RES; flush
               fi ;;
        esac
    done
    resync
}

# The Pascal runtime's input: get the next character of the line, ' ' at its end (EOLN);
# a new line is read when the old one was passed.
getc() { # RES: a code, or -1 at the end of the line
    ((INPOS < 0)) && { read_line; INPOS=0; }
    ((RES = INPOS < ${#LINE_CODES[@]} ? LINE_CODES[INPOS] : -1))
}

read_char() { # read(c): the character, a space at the end of the line
    getc
    ((RES < 0 && (RES = 32)))
}

readln() {
    ((INPOS = -1))
}

read_int() { # read(n): blanks, ends of lines, + and , skipped, a - makes it negative; RES: the number
    local -i c neg=0 n=0 bad=0 d
    while true; do
        getc
        c=RES
        if ((c < 0)); then # the end of the line is skipped as a blank: the next line is read
            readln
            continue
        fi
        if ((c <= 32 || c == 43 || c == 44)); then
            ((INPOS++))
        elif ((c == 45)); then
            ((INPOS++, neg = 1))
        else
            break
        fi
    done
    if ((c >= 48 && c <= 57)); then
        ((n = c - 48, INPOS++))
        while true; do
            getc
            c=RES
            ((c >= 48 && c <= 57)) || break
            ((d = (n << 1) & 0xffff, n = ((d << 2) & 0xffff) + d, n > 0xffff && (bad = 1), n = (n + c - 48) & 0xffff, INPOS++))
        done
    else
        bad=1
    fi
    ((neg && (n = -n & 0xffff), n = n >= 0x8000 ? n - 0x10000 : n))
    ((bad)) && text "$T_BAD" 11
    RES=$n
}

# ---------------------------------------------------------------------- the board on the screen
seed_at() { # side pit delta: the star of a seed put (1) or taken (-1), and the number in the pit
    local -i s=$1 p=$2 d=$3 n x y=22
    ((n = B[s * 8 + p] - (d < 0)))
    if ((p == 0)); then ((x = s * 70 + 2)); elif ((s == 0)); then ((x = (7 - p) * 10 + 2, y = 12)); else ((x = p * 10 + 2)); fi
    if ((n < 21 || p == 0)); then
        at $((y - n / 3)) $((x + n % 3 * 3))
        if ((d > 0)); then text '*'; else text ' '; fi
    fi
    ((p == 0 && (y -= 10)))
    at $((y - 7)) $((x + 6))
    num $((B[s * 8 + p] + d)) 2
    ((INSTR += 820))
}

add_seed() { # side pit
    ((DRAW)) && seed_at $1 $2 1
    ((B[$1 * 8 + $2]++, $2 && B[$1 * 8 + 7]++))
    ((DRAW)) && pace
}

take_seed() {
    ((DRAW)) && seed_at $1 $2 -1
    ((B[$1 * 8 + $2]--, $2 && B[$1 * 8 + 7]--))
    ((DRAW)) && pace
}

# a move on the screen, seed by seed, as the original made it; NEXT: the side to move, -1 - the end
move() { # side pit
    local -i s=$1 p=$2 n k cs cp m q
    ((n = B[s * 8 + p]))
    for ((k = 1; k <= n; k++)); do
        take_seed $s $p
        at 3 $((k * 3)); text '*'
    done
    ((cs = s, cp = p))
    for ((k = 1; k <= n; k++)); do
        ((cp = (cp + 1) % 7, cp == 0 && cs != s && (cp = 1), cp == 1 && (cs = 1 - cs)))
        at 3 $((k * 3)); text ' '
        add_seed $cs $cp
    done
    if ((cp == 0)); then
        NEXT=$s
    else
        NEXT=$((1 - s))
        if ((cs == s && B[cs * 8 + cp] == 1 && B[(1 - cs) * 8 + 7 - cp] > 0)); then
            take_seed $cs $cp; add_seed $cs 0
            ((m = B[(1 - cs) * 8 + 7 - cp]))
            for ((k = 1; k <= m; k++)); do take_seed $((1 - cs)) $((7 - cp)); add_seed $cs 0; done
        fi
    fi
    for ((q = 0; q <= 1; q++)); do
        if ((B[q * 8 + 7] == 0)); then
            NEXT=-1
            for ((p = 1; p <= 6; p++)); do
                ((m = B[(1 - q) * 8 + p]))
                for ((k = 1; k <= m; k++)); do take_seed $((1 - q)) $p; add_seed $((1 - q)) 0; done
            done
        fi
        ((B[q * 8] > 36 && (NEXT = -1)))
    done
}

# ---------------------------------------------------------------------- the computer
# The same move in a search, on the copy of the board in B, without the screen; it counts seeds.
sow() { # side pit -> NEXT
    local -i s=$1 p=$2 n cs cp m q
    ((n = B[s * 8 + p], B[s * 8 + p] = 0, B[s * 8 + 7] -= n, SEEDS += n, cs = s, cp = p))
    while ((n--)); do
        ((cp = (cp + 1) % 7, cp == 0 && cs != s && (cp = 1), cp == 1 && (cs = 1 - cs), B[cs * 8 + cp]++, cp && B[cs * 8 + 7]++))
    done
    if ((cp == 0)); then
        NEXT=$s
    else
        NEXT=$((1 - s))
        if ((cs == s && B[cs * 8 + cp] == 1 && (m = B[(1 - cs) * 8 + 7 - cp]) > 0)); then
            ((B[cs * 8 + cp] = 0, B[cs * 8 + 7]--, B[cs * 8] += m + 1, B[(1 - cs) * 8 + 7 - cp] = 0,
              B[(1 - cs) * 8 + 7] -= m, SEEDS += m + 1))
        fi
    fi
    for ((q = 0; q <= 1; q++)); do
        if ((B[q * 8 + 7] == 0)); then
            NEXT=-1
            ((m = B[(1 - q) * 8 + 7], B[(1 - q) * 8] += m, B[(1 - q) * 8 + 7] = 0, SEEDS += m))
            for ((p = 1; p <= 6; p++)); do B[(1 - q) * 8 + p]=0; done
        fi
        ((B[q * 8] > 36 && (NEXT = -1)))
    done
}

# search side depth -> RV: the value of the board B for the side (units of 2^-25), RM: its move (-1: none).
# Every pit with seeds is tried in turn, 1 to 6; the first best one is taken.
search() {
    local -i s=$1 depth=$2 p best=LOW mv=-1 a b o s0 s1 h n x
    if ((depth <= 0)); then # the evaluation
        ((LEAVES++, o = (1 - s) * 8,
          s0 = W[B[s * 8 + 1] * 6] + W[B[s * 8 + 2] * 6 + 1] + W[B[s * 8 + 3] * 6 + 2] + W[B[s * 8 + 4] * 6 + 3] +
               W[B[s * 8 + 5] * 6 + 4] + W[B[s * 8 + 6] * 6 + 5],
          s1 = W[B[o + 1] * 6] + W[B[o + 2] * 6 + 1] + W[B[o + 3] * 6 + 2] + W[B[o + 4] * 6 + 3] +
               W[B[o + 5] * 6 + 4] + W[B[o + 6] * 6 + 5],
          NZ += (B[s * 8 + 1] > 0) + (B[s * 8 + 2] > 0) + (B[s * 8 + 3] > 0) + (B[s * 8 + 4] > 0) +
                (B[s * 8 + 5] > 0) + (B[s * 8 + 6] > 0) + (B[o + 1] > 0) + (B[o + 2] > 0) + (B[o + 3] > 0) +
                (B[o + 4] > 0) + (B[o + 5] > 0) + (B[o + 6] > 0),
          x = A[B[s * 8] * 73 + s0] - A[B[o] * 73 + s1]))
        for b in 1 2; do # truncate x, then x + 1.72, truncated
            ((a = x < 0 ? -x : x, h = a >> 24))
            ((h)) && ((n = h >= 256 ? (h >= 4096 ? (h >= 16384 ? (h >= 32768 ? 16 : 15) : (h >= 8192 ? 14 : 13)) :
                (h >= 1024 ? (h >= 2048 ? 12 : 11) : (h >= 512 ? 10 : 9))) : (h >= 16 ? (h >= 64 ? (h >= 128 ? 8 : 7) :
                (h >= 32 ? 6 : 5)) : (h >= 4 ? (h >= 8 ? 4 : 3) : (h >= 2 ? 2 : 1))), a = a >> n << n))
            ((x = x < 0 ? -a : a))
            ((b == 1 && (x += DF)))
        done
        RV=$x
        return
    fi
    ((NODES++))
    for ((p = 1; p <= 6; p++)); do
        ((B[s * 8 + p] > 0)) || continue
        child $s $p $depth
        ((RV > best && (best = RV, mv = p)))
    done
    RV=$best RM=$mv
}

child() { # side pit depth -> RV: the value of the move for the side
    local -a B=("${B[@]}")
    local -i s=$1 next
    ((CHILDREN++))
    sow $s $2
    next=NEXT
    if ((next == -1)); then
        ((RV = B[s * 8] > 36 ? WIN : B[(1 - s) * 8] > 36 ? LOSS : 0))
    else
        search $next $(($3 - 1))
        ((next != s && (RV = -RV)))
    fi
}

# ---------------------------------------------------------------------- the game
prompt() { # side: "A ХОДИТ :" in the line of the side
    local -i c=$((($1 + 1) * 20))
    at 2 $c; text '                   '
    at 2 $c; text "${NAME[$1]} "; cyr "$T_MOVES" 7; text ':'
}

get_move() { # side -> MV
    local -i s=$1
    if ((MACH[s])); then
        prompt $s
        flush
        ((DRAW = 0, NODES = LEAVES = CHILDREN = SEEDS = NZ = 0))
        search $s ${DEPTH[s]}
        ((DRAW = 1, MV = RM))
        ((INSTR += NODES * 876 + LEAVES * 386 + CHILDREN * 241 + SEEDS * 148 + NZ * 168))
        pace
        num $MV 1; text $'\r\n'
        delay 1
    else
        while true; do
            prompt $s
            read_int
            ((MV = RES))
            readln
            ((MV > 0 && MV < 7 && B[s * 8 + MV] > 0)) && break
        done
    fi
}

ask() { # the question to repeat until one of the answers (codes, capitals) -> RES
    local -i c
    while true; do
        "$@"
        read_char
        c=RES
        readln
        ((c >= 0x60 && (c -= 32)))
        [[ " $ANSWERS " == *" $c "* ]] && break
    done
    RES=$c
}

q_who() { cyr "$T_WHO" 16; text "${NAME[S]}"; cyr "$T_WHAT" 24 1; }
q_first() { cyr "$T_FIRST" 28; }

frame() { # the board, empty
    local -i r j i
    cls
    at 4 1; text '-------------------------------------------------------------------------------'
    for ((r = 5; r <= 13; r++)); do for ((j = 1; j <= 7; j++)); do at $r $((j * 10)); ch 124; done; done
    at 14 10; text '-------------------------------------------------------------'
    for ((r = 15; r <= 23; r++)); do for ((j = 1; j <= 7; j++)); do at $r $((j * 10)); ch 124; done; done
    at 24 1; text '-------------------------------------------------------------------------------'
    for ((i = 2; i <= 7; i++)); do
        at 5 $((i * 10 - 1)); text 0
        at 15 $((i * 10 - 1)); text 0
        at 5 $((i * 10 - 9)); text A
        at 15 $((i * 10 - 9)); text B
        at 5 $((i * 10 - 7)); text $((8 - i))
        at 15 $((i * 10 - 7)); text $((i - 1))
    done
    at 5 1; cyr "$T_KALAH" 8; text 'A 0'
    at 5 71; cyr "$T_KALAH" 8; text 'B 0'
}

setup() {
    local -i s p k
    cls
    DRAW=1
    for ((S = 0; S <= 1; S++)); do
        ANSWERS='77 94' # M ^
        ask q_who
        ((MACH[S] = RES == 77))
        if ((MACH[S])); then
            cyr "$T_DEPTH" 24; text "${NAME[S]}"; text ' -'
            read_int
            ((DEPTH[S] = RES < 1 ? 1 : RES > 10 ? 10 : RES))
            readln
        fi
    done
    ANSWERS='65 66' # A B
    ask q_first
    ((SIDE = RES == 65 ? 0 : 1))
    frame
    for ((k = 0; k < 16; k++)); do B[k]=0; done
    pace
    for ((s = 0; s <= 1; s++)); do
        for ((p = 1; p <= 6; p++)); do
            for ((k = 1; k <= 6; k++)); do add_seed $s $p; done
        done
    done
}

game() {
    while true; do
        setup
        while true; do
            marker M
            get_move $SIDE
            move $SIDE $MV
            SIDE=$NEXT
            ((SIDE == -1)) && break
        done
        marker E
        ((++GAMES >= ${KALAH_GAMES:-0} && ${KALAH_GAMES:-0} > 0)) && exit 0
        delay 47
        if $wait_end && [[ $TEST != 1 ]]; then # not in the original: it went on to the questions
            local k
            at 1 30; text "$T_PRESS"
            flush
            while read -t 0 && IFS= read -r -n1 -d '' k; do :; done
            IFS= read -r -n1 -d '' k
            resync
        fi
    done
}

# ---------------------------------------------------------------------- terminal
hide_cursor() { printf '\e[?25l'; }
show_cursor() { printf '\e[?25h'; }

on_suspend() {
    flush
    printf '\e[m\e[24;1H\r\n'
    stty $stty_g
    trap - TSTP
    kill -TSTP $$
}

on_resume() { # the screen is written again
    stty -echo -icanon -iexten
    printf '\e[H\e[2J%s' "$SCREEN"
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
    tables
    if [[ $TEST == 1 ]]; then
        [[ -v KALAH_SCRIPT ]] && mapfile -t SCRIPT <<< "$KALAH_SCRIPT"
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
    game
}

main
