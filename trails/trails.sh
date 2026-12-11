#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev

# Trails: a light-cycle game, written in pure bash, drawn in half blocks
#
# Not a port: written from the genre's rules (the light cycles of the 1982 film and the arcade and home games after
# it); the arena, the numbers and the rest are this game's own. Cycles race over a walled arena, each leaving a solid
# wall of light behind it, and never stopping; a cycle that runs into a wall or a trail - its own or another's - is
# out, and its trail goes with it. The last one riding wins the round; the first to win three rounds wins the match.
# Up to four cycles: you against the computer, two players at one keyboard, the computer's riders added to either.
#
# The arena is 80 by 46 squares, each half a character (a character's upper and lower halves, two colours), so it
# fills an 80x24 terminal; from 160x47 on each square is drawn twice as large. A cycle goes 15 squares a second.
#
# Keys: one player - the arrows or W A S D; two players - W A S D the first, the arrows the second. P stops and goes
# on; Esc ends.

set -u
export LC_ALL=C

usage() {
    echo "usage: $0 [-2 | -0] [-c riders] [-l level] [-r rounds] [-s seed] [-h]"
    echo "  -2          two players at this keyboard (W A S D, and the arrows)"
    echo "  -c riders   the computer's riders, 0-3 (1 by default with one player, 0 with two; 2 with -0)"
    echo "  -0          no players: the computer's riders alone"
    echo "  -l level    the computer's riding: 1 (it looks two squares ahead) to 3 (it fights for room); 2 by default"
    echo "  -r rounds   the rounds to win the match, 1-9 (3 by default)"
    echo "  -s seed     the same riding for the same keys at the same moments"
    echo "keys: one player - arrows or W A S D; two - W A S D and the arrows; P stop/continue; Esc end"
    exit 0
}

declare -i HUMANS=1 RIDERS=-1 LEVEL=2 ROUNDS=3 SEED=0 SEEDSET=0
while getopts ":20c:l:r:s:h" opt; do
    case $opt in
        2) HUMANS=2 ;;
        0) HUMANS=0 ;;
        c) [[ $OPTARG =~ ^[0-3]$ ]] || usage; RIDERS=$OPTARG ;;
        l) [[ $OPTARG =~ ^[1-3]$ ]] || usage; LEVEL=$OPTARG ;;
        r) [[ $OPTARG =~ ^[1-9]$ ]] || usage; ROUNDS=$OPTARG ;;
        s) [[ $OPTARG =~ ^[0-9]{1,9}$ ]] || usage; SEED=10#$OPTARG SEEDSET=1 ;;
        *) usage ;;
    esac
done
((RIDERS < 0)) && RIDERS=$((HUMANS == 1 ? 1 : (HUMANS == 2 ? 0 : 2)))
((HUMANS + RIDERS > 4)) && RIDERS=$((4 - HUMANS))
((HUMANS + RIDERS < 2)) && RIDERS=$((2 - HUMANS))
# For tests: TRAILS_TEST=1 runs the game on a script from stdin, without a terminal or a clock (see test_main).
TEST=${TRAILS_TEST:-0}

# ---- the arena ------------------------------------------------------------------------------------------
# A[y * AW + x]: 0 open, 1-4 a cycle's trail, 9 the wall. Directions 0 up, 1 right, 2 down, 3 left.
declare -i AW=80 AH=46 N=0 FRAME=33333 TICK=2 FADE=29 FLOOD=(0 0 60 260)
declare -ai DX=(0 1 0 -1) DY=(-1 0 1 0) A=()
declare -ai CX=() CY=() CD=() CQ=() CQ2=() ALIVE=() HUMAN=() WINS=() DEAD=() RL=()
# each cycle: its place, its heading, the turns asked for and not yet taken (two at most), alive, a player's (1,
# 2) or the computer's (0), rounds won, frames since it crashed (its trail fades), its riding (the level);
# TRAIL: its squares
declare -a NAME=('' '' '' '') COLOUR=(36 33 35 32) TRAIL=('' '' '' '')
NAMES=(CYAN AMBER VIOLET GREEN)
declare -i MODE=0 FRAMES=0 TICKS=0 WAIT=0 ROUND=0 OVER=0 WINNER=-1 X=0
# MODE 0 before a match, 1 the countdown (WAIT), 2 riding, 3 a round over (WAIT), 4 the match over

declare -i RN=0
rnd() { ((SEED = (SEED * 1103515245 + 12345) & 0x7fffffff, RN = SEED >> 8)); }    # RN: 0 to 8388607

arena() { # the walls round the edge, the rest open
    local -i x y
    A=()
    for ((y = 0; y < AH; y++)); do
        for ((x = 0; x < AW; x++)); do ((A[y * AW + x] = (x == 0 || y == 0 || x == AW - 1 || y == AH - 1) ? 9 : 0)); done
    done
    DIRTYALL=1
}

new_round() { # the cycles at their places, facing the middle
    local -i i
    arena
    local -ai sx=(10 69 40 40) sy=(23 22 4 41) sd=(1 3 2 0)
    if ((N == 2)); then sx=(10 69) sy=(23 22) sd=(1 3); fi
    if ((N == 3)); then sx=(10 69 40) sy=(23 22 4) sd=(1 3 2); fi
    for ((i = 0; i < N; i++)); do
        ((CX[i] = sx[i], CY[i] = sy[i], CD[i] = sd[i], CQ[i] = CQ2[i] = -1, ALIVE[i] = 1, DEAD[i] = 0))
        ((A[CY[i] * AW + CX[i]] = i + 1))
        TRAIL[i]=$((CY[i] * AW + CX[i]))
    done
    ((ROUND++, MODE = 1, WAIT = 75, WINNER = -1))
}
new_match() {
    local -i i
    ((N = HUMANS + RIDERS, ROUND = 0, OVER = 0))
    for ((i = 0; i < N; i++)); do
        ((WINS[i] = 0, HUMAN[i] = i < HUMANS ? i + 1 : 0, RL[i] = LEVEL))
        NAME[i]=${NAMES[i]}
    done
    new_round
}

turn() { # turn CYCLE DIRECTION: asked for (a turn back the way it came is no turn)
    local -i i=$1 d=$2 last
    ((last = CQ[i] >= 0 ? (CQ2[i] >= 0 ? CQ2[i] : CQ[i]) : CD[i]))
    ((d == last || d == (last + 2) % 4)) && return
    if ((CQ[i] < 0)); then CQ[i]=d; elif ((CQ2[i] < 0)); then CQ2[i]=d; fi
}

# ---- the computer's riders ------------------------------------------------------------------------------
open_from() { # X: the open squares reachable from square $1, counting up to $2 (a flood, four ways); SEEN: them
    local -i lim=$2 h=0 t=1 c n
    local -ai q=($1)
    SEEN=() SEEN[$1]=1 X=0
    while ((h < t && X < lim)); do
        ((c = q[h++], X++,
          n = c - 1, A[n] || SEEN[n] || (SEEN[n] = 1, q[t++] = n),
          n = c + 1, A[n] || SEEN[n] || (SEEN[n] = 1, q[t++] = n),
          n = c - AW, A[n] || SEEN[n] || (SEEN[n] = 1, q[t++] = n),
          n = c + AW, A[n] || SEEN[n] || (SEEN[n] = 1, q[t++] = n)))
    done
}
declare -ai SEEN=()

think() { # think CYCLE: the computer's rider chooses its heading for the next step
    local -i i=$1 d best=-1 bs=-999999 s c n o j m lv=RL[i] lim=FLOOD[RL[i]] room=-1
    for d in ${CD[i]} $(((CD[i] + 1) % 4)) $(((CD[i] + 3) % 4)); do
        ((c = (CY[i] + DY[d]) * AW + CX[i] + DX[d]))
        ((A[c])) && continue
        s=1000
        if ((lv >= 2)); then                                # the room there, as far as it looks (a square the
            if ((room < 0 || !SEEN[c])); then               # last flood reached has as much)
                open_from $c $lim
                room=X
            fi
            ((X = room, s = X * 10))
        else                                                # (level 1: only not to crash at once)
            for ((n = 1; n < 3; n++)); do ((A[(CY[i] + n * DY[d]) * AW + CX[i] + n * DX[d]])) && break; done
            ((s = n * 100))
        fi
        for ((j = 0; j < N; j++)); do                       # a square another cycle could reach next: risky
            ((j == i || !ALIVE[j])) && continue
            for o in 0 1 2 3; do
                (((CY[j] + DY[o]) * AW + CX[j] + DX[o] == c)) && ((s -= lv == 3 ? 300 : 120))
            done
            if ((lv == 3 && X >= lim)); then             # and, in the open, for the way ahead of the others: to
                ((m = (CX[j] + 5 * DX[CD[j]] - CX[i] - DX[d]) ** 2 + (CY[j] + 5 * DY[CD[j]] - CY[i] - DY[d]) ** 2))
                ((m < 900 && (s += 30 - m / 30)))           # cut them off
            fi
        done
        ((d == CD[i] && (s += 5)))
        rnd
        ((d != CD[i] && RN % (lv == 1 ? 12 : 32) == 0 && (s += lv == 1 ? 250 : 8), s += RN % 4))    # now and then a turn
        ((s > bs)) && ((bs = s, best = d))
    done
    ((best >= 0)) && CD[i]=best
}

step_cycles() { # a step for every cycle: they turn, move, crash
    local -i i j c
    local -ai nc=()
    for ((i = 0; i < N; i++)); do
        ((ALIVE[i])) || continue
        if ((HUMAN[i])); then
            if ((CQ[i] >= 0)); then ((CD[i] = CQ[i], CQ[i] = CQ2[i], CQ2[i] = -1)); fi
        else
            think $i
        fi
        ((nc[i] = (CY[i] + DY[CD[i]]) * AW + CX[i] + DX[CD[i]]))
    done
    for ((i = 0; i < N; i++)); do                           # into a wall or a trail; two into the same square
        ((ALIVE[i])) || continue
        ((A[nc[i]])) && DEAD[i]=1
        for ((j = 0; j < N; j++)); do ((j != i && ALIVE[j] && nc[j] == nc[i])) && DEAD[i]=1; done
    done
    for ((i = 0; i < N; i++)); do
        ((ALIVE[i])) || continue
        if ((DEAD[i])); then
            ((ALIVE[i] = 0, DEAD[i] = 1))
        else
            ((CHANGED[CY[i] * AW + CX[i]] = 1, c = nc[i], CX[i] = c % AW, CY[i] = c / AW, A[c] = i + 1, CHANGED[c] = 1))
            TRAIL[i]+=" $c"
        fi
    done
}

fade() { # the trails of crashed cycles flash, then go
    local -i i c
    for ((i = 0; i < N; i++)); do
        ((!ALIVE[i] && DEAD[i] > 0)) || continue
        if ((++DEAD[i] == FADE)); then
            for c in ${TRAIL[i]}; do ((A[c] = 0, CHANGED[c] = 1)); done
            TRAIL[i]='' DEAD[i]=-1
        elif ((DEAD[i] % 4 == 0)); then
            for c in ${TRAIL[i]}; do CHANGED[c]=1; done
        fi
    done
}

step() { # a frame of the game
    local -i i alive last
    ((FRAMES++))
    case $MODE in
        1) ((--WAIT <= 0)) && MODE=2 ;;
        2) if ((FRAMES % TICK == 0)); then
               ((TICKS++))
               step_cycles
               alive=0
               for ((i = 0; i < N; i++)); do ((ALIVE[i] && (alive++, last = i))); done
               if ((alive <= 1)); then
                   ((WINNER = alive ? last : -1, MODE = 3, WAIT = 75))
                   if ((WINNER >= 0)); then ((WINS[WINNER]++, WINS[WINNER] >= ROUNDS && (OVER = 1))); fi
               fi
           fi
           fade ;;
        3) fade
           if ((--WAIT <= 0)); then if ((OVER)); then MODE=4; else new_round; fi; fi ;;
    esac
}

# ---- the display: half blocks, two squares a character ---------------------------------------------------
declare -ai SHOWN=() CHANGED=()
declare -i ROWS=24 COLS=80 S=1 OR=0 OC=0 DIRTYALL=1
UPPER=$'\xe2\x96\x80' LOWER=$'\xe2\x96\x84' FULL=$'\xe2\x96\x88'
layout() { # the arena in the middle of the terminal, under the top line; each square doubled where there is room
    local sz
    sz=$(stty size 2>/dev/null)
    [[ $sz =~ ^([0-9]+)\ ([0-9]+)$ ]] && ROWS=${BASH_REMATCH[1]} COLS=${BASH_REMATCH[2]}
    ((ROWS > 0 && COLS > 0)) || { ROWS=24 COLS=80; }
    ((S = COLS >= 2 * AW && ROWS - 1 >= AH ? 2 : 1))
    ((OR = (ROWS - 1 - AH * S / 2) / 2, OC = (COLS - AW * S) / 2, OR < 0 && (OR = 0), OC < 0 && (OC = 0)))
    DIRTYALL=1
}

colour_of() { # X: the colour code of square $1 (the heads brighter): 0 open
    local -i v=${A[$1]} i
    if ((v == 0)); then X=0; return; fi
    if ((v == 9)); then X=37; return; fi
    ((i = v - 1, X = COLOUR[i] + 60 * (ALIVE[i] && CY[i] * AW + CX[i] == $1)))
    ((ALIVE[i] == 0 && DEAD[i] > 0 && DEAD[i] % 8 < 4)) && X=97          # crashed: its trail flashing white
}

render() { # the characters whose squares changed, to the terminal (two squares a character, or one with S 2)
    local out='' ch
    local -i c x y r up lo key code
    if ((DIRTYALL)); then
        SHOWN=() CHANGED=()
        for ((c = 0; c < AW * AH; c++)); do CHANGED[c]=1; done
        DIRTYALL=0
        printf '\e[0m\e[H\e[2J'
        STATUS=''
    fi
    for ((c = 0; c < N; c++)); do CHANGED[CY[c] * AW + CX[c]]=1; done     # the heads: brighter
    for c in ${!CHANGED[@]}; do
        ((x = c % AW, y = c / AW))
        if ((S == 1)); then
            ((r = y & ~1))
            colour_of $((r * AW + x)); up=X
            colour_of $(((r + 1) * AW + x)); lo=X
            ((key = up * 128 + lo))
            ((${SHOWN[r * AW + x]:--1} == key)) && continue
            SHOWN[r * AW + x]=key
            out+=$'\e['"$((r / 2 + 2 + OR));$((x + 1 + OC))H"
            if ((up == 0 && lo == 0)); then out+=$'\e[0m '
            elif ((up == lo)); then out+=$'\e[0;'"${up}m$FULL"
            elif ((lo == 0)); then out+=$'\e[0;'"${up}m$UPPER"
            elif ((up == 0)); then out+=$'\e[0;'"${lo}m$LOWER"
            else out+=$'\e[0;'"${up};$((lo + 10))m$UPPER"; fi
        else
            colour_of $c; code=X
            ((${SHOWN[c]:--1} == code)) && continue
            SHOWN[c]=code
            out+=$'\e['"$((y + 2 + OR));$((2 * x + 1 + OC))H"
            if ((code)); then out+=$'\e[0;'"${code}m$FULL$FULL"; else out+=$'\e[0m  '; fi
        fi
    done
    CHANGED=()
    [[ -n $out ]] && printf '%s\e[0m' "$out"
    status
    [[ -n $MSG ]] && message "$MSG"
}

STATUS=''
status() { # the top line: each cycle's rounds won, in its colour; the round
    local s='' t
    local -i i
    for ((i = 0; i < N; i++)); do
        t="${NAME[i]} ${WINS[i]}"
        if ((HUMANS == 1 && HUMAN[i])); then t+=' (YOU)'; elif ((HUMAN[i])); then t+=" (P${HUMAN[i]})"; fi
        s+=$'\e[0;7;'"${COLOUR[i]}m $t "$'\e[0m  '
    done
    s+="ROUND $ROUND   first to $ROUNDS"
    [[ $s == "$STATUS" ]] && return
    STATUS=$s
    printf '\e[1;1H\e[2K%s\e[0m' "$s"
}

MSG='' MSGSHOWN=''
message() { # lines over the middle of the arena, | between them; the squares under them drawn again after
    local IFS='|' l w
    local -a ls=($1)
    local -i r=$((ROWS / 2 - 1))
    for l in "${ls[@]}"; do
        w=${l//[$'\x80'-$'\xbf']/}
        printf '\e[%d;%dH\e[0;1m %s \e[0m' $((r++)) $(((COLS - ${#w}) / 2)) "$l"
    done
}
set_msg() { # a new message: the rows of the old one drawn again
    local -i c y0 y1
    [[ $MSG == "$1" ]] && return
    ((y0 = (ROWS / 2 - 1 - 2 - OR) * 2 / S, y1 = (ROWS / 2 + 3 - 2 - OR) * 2 / S, y0 < 0 && (y0 = 0), y1 > AH && (y1 = AH)))
    for ((c = y0 * AW; c < y1 * AW; c++)); do CHANGED[c]=1; unset 'SHOWN[c]'; done
    MSG=$1
    printf '\e[0m'
    for ((c = ROWS / 2 - 1; c < ROWS / 2 + 3; c++)); do printf '\e[%d;1H\e[2K' $c; done
}

# ---- the keys -------------------------------------------------------------------------------------------
declare -i PAUSED=0 GO=0 QUIT=0 NOW=0
now_us() { local t=${EPOCHREALTIME/[.,]/}; NOW=$((10#$t)); }
key_there() { read -t 0 <&0; }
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
key_within_us() { # 0 as soon as a key is there, 1 if none came in $1 microseconds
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
player_turn() { # player_turn PLAYER DIRECTION
    local -i i
    for ((i = 0; i < N; i++)); do ((HUMAN[i] == $1 && ALIVE[i] && MODE == 2)) && turn $i $2; done
    return 0
}
key_event() { # key_event KEY: one player has both sets of keys; with two, W A S D the first, the arrows the second
    local -i arrows=$((HUMANS == 2 ? 2 : 1))
    case $1 in
        up) player_turn $arrows 0 ;; right) player_turn $arrows 1 ;; down) player_turn $arrows 2 ;; left) player_turn $arrows 3 ;;
        w) player_turn 1 0 ;; d) player_turn 1 1 ;; s) player_turn 1 2 ;; a) player_turn 1 3 ;;
        ' '|enter) GO=1 ;;
        p) PAUSED=1 GO=1 ;;
        esc) QUIT=1 ;;
    esac
}
read_keys() { # all the keys there are
    local k seq
    while key_there; do
        IFS= read -rsn1 -d '' k || { QUIT=1; return; }
        if [[ $k == $'\e' ]]; then
            if ! key_within_us 20000; then key_event esc; continue; fi
            IFS= read -rsn1 -d '' k || { QUIT=1; return; }
            if [[ $k == O ]]; then
                key_within_us 20000 && IFS= read -rsn1 -d '' k && seq=$k || continue
            elif [[ $k == '[' ]]; then
                seq=''
                while key_within_us 20000 && IFS= read -rsn1 -d '' k; do seq+=$k; [[ $k == [A-Za-z~] ]] && break; done
            else
                key_event esc; continue
            fi
            case $seq in
                *A) key_event up ;; *B) key_event down ;; *C) key_event right ;; *D) key_event left ;;
            esac
        elif [[ $k == $'\x03' ]]; then QUIT=1
        elif [[ $k == [$'\r\n'] ]]; then key_event enter
        else
            key_event "${k,}"
        fi
    done
}
clear_keys() { ((PAUSED = GO = 0)); }
wait_go() {
    clear_keys
    while ((!QUIT)); do
        key_within_us 200000 || continue
        read_keys
        ((GO)) && break
    done
    clear_keys
    ((QUIT)) && exit 0
}

terminal_on() { stty -echo -icanon -iexten; printf '\e[?1049h\e[?25l'; }
terminal_off() { printf '\e[0m\e[?25h\e[?1049l'; stty $stty_g 2>/dev/null; }
at_exit() {
    terminal_off
    ((STATS && NF)) && echo "frames $NF, bash's own time $((BUSY / NF)) us a frame"
    return 0
}
on_suspend() { terminal_off; trap - TSTP; kill -TSTP $$; }
on_resume() { local IFS=$' \t\n'; terminal_on; DIRTYALL=1; MSGSHOWN=''; trap on_suspend TSTP; now_us; NEXTF=NOW; }
declare -i RESIZED=0 NEXTF=0 T0=0 BUSY=0 NF=0 STATS=${TRAILS_STATS:-0}
stty_g=''

title() {
    local k
    if ((HUMANS == 2)); then k=$'W A S D - CYAN   arrows - AMBER'
    elif ((HUMANS == 1)); then k=$'\xe2\x86\x90\xe2\x86\x91\xe2\x86\x92\xe2\x86\x93 or W A S D'
    else k='the computer against itself'; fi
    set_msg "T R A I L S|$k   P stop|first to win $ROUNDS rounds|Space - play   Esc - the end"
}

round_msg() {
    local w
    case $MODE in
        1) set_msg "ROUND $ROUND|$(( (WAIT + 24) / 25 ))" ;;
        2) set_msg '' ;;
        3) if ((WINNER < 0)); then w='NO ONE'; else w=${NAME[WINNER]}; fi
           if ((OVER)); then set_msg "$w WINS THE MATCH"; else set_msg "$w WINS ROUND $ROUND"; fi ;;
        4) set_msg "${NAME[WINNER]} WINS THE MATCH|Space - again   Esc - the end" ;;
    esac
}

play() {
    local -i behind
    layout
    ((N = HUMANS + RIDERS))
    new_match; MODE=0
    title
    now_us; NEXTF=NOW
    while ((!QUIT)); do
        if ((RESIZED)); then RESIZED=0; layout; MSGSHOWN=''; fi
        read_keys
        if ((PAUSED)); then
            if ((MODE >= 1 && MODE <= 3)); then message 'paused - P goes on'; wait_go; DIRTYALL=1; now_us; NEXTF=NOW; continue; fi
            PAUSED=0
        fi
        if ((GO && (MODE == 0 || MODE == 4))); then clear_keys; new_match; fi
        GO=0
        ((STATS)) && now_us && ((T0 = NOW))
        step
        ((MODE)) && round_msg
        render
        ((STATS)) && now_us && ((BUSY += NOW - T0, NF++))
        ((NEXTF += FRAME))
        now_us
        ((NOW > NEXTF + 250000)) && NEXTF=NOW
        while ((NOW < NEXTF)); do
            ((behind = NEXTF - NOW, behind > 3000 && (behind = 3000)))
            snore_us $behind
            read_keys
            now_us
        done
    done
}

# ---- tests ------------------------------------------------------------------------------------------------
# TRAILS_TEST=1: commands from stdin: "seed N", "humans N", "riders N", "level N", "new" (a match), "go" (the
# countdown over), "cycle I X Y D" (cycle I there, heading D), "block X Y" (a wall square), "turn I D" (cycle I's
# turn asked for, as by a key), "set NAME VALUE",
# "t N [KEYS]" (N ticks; KEYS: a letter a cycle's turn, u r d l for cycle 0, U R D L for cycle 1, one each tick),
# "open X Y LIMIT" (prints "O n": open squares from there), "square X Y" (prints "Q X Y value"). After each tick:
# "T tick mode round winner | wins w... | c0 x y d alive | c1 ...".
test_state() {
    local s="T $TICKS $MODE $ROUND $WINNER | wins"
    local -i i
    for ((i = 0; i < N; i++)); do s+=" ${WINS[i]}"; done
    for ((i = 0; i < N; i++)); do s+=" | c$i ${CX[i]} ${CY[i]} ${CD[i]} ${ALIVE[i]}"; done
    echo "$s"
}
test_main() {
    local l keys k
    local -i n i x y
    while IFS= read -r l; do
        set -- $l
        case ${1:-} in
            seed) SEED=$2 ;;
            humans) HUMANS=$2 ;;
            riders) RIDERS=$2 ;;
            level) LEVEL=$2 ;;
            new) new_match ;;
            go) MODE=2 ;;
            cycle) i=$2 x=$3 y=$4 n=$5
                   ((A[CY[i] * AW + CX[i]] = 0, CX[i] = x, CY[i] = y, CD[i] = n, A[y * AW + x] = i + 1))
                   TRAIL[i]=$((y * AW + x)) ;;
            block) ((A[$3 * AW + $2] = 9)) ;;
            turn) turn $2 $3 ;;
            set) printf -v "$2" '%d' "$3" ;;
            t) n=$2 keys=${3:-} i=0
               while ((n-- > 0)); do
                   k=${keys:i++:1}
                   case $k in u) turn 0 0 ;; r) turn 0 1 ;; d) turn 0 2 ;; l) turn 0 3 ;;
                       U) turn 1 0 ;; R) turn 1 1 ;; D) turn 1 2 ;; L) turn 1 3 ;; esac
                   while :; do step; ((MODE != 2 || FRAMES % TICK == 0)) && break; done
                   test_state
               done ;;
            open) open_from $(($3 * AW + $2)) $4; echo "O $X" ;;
            square) echo "Q $2 $3 ${A[$3 * AW + $2]}" ;;
        esac
    done
}

main() {
    if ((TEST)); then test_main; exit 0; fi
    [[ -t 0 && -t 1 ]] || { echo "trails needs a terminal"; exit 1; }
    [[ -n ${EPOCHREALTIME:-} ]] || { echo "bash 5 or newer is needed (EPOCHREALTIME)"; exit 1; }
    local sz rows=24 cols=80
    sz=$(stty size 2>/dev/null)
    [[ $sz =~ ^([0-9]+)\ ([0-9]+)$ ]] && rows=${BASH_REMATCH[1]} cols=${BASH_REMATCH[2]}
    ((rows >= 24 && cols >= 80)) || { echo "Terminal should be at least 80x24, current size is ${cols}x${rows}"; exit 1; }
    ((SEEDSET)) || { now_us; ((SEED = NOW & 0x7fffffff)); }
    stty_g=$(stty -g)
    trap at_exit EXIT
    trap exit TERM INT HUP
    trap on_suspend TSTP
    trap on_resume CONT
    trap 'RESIZED=1' WINCH
    terminal_on
    play
}

main "$@"
