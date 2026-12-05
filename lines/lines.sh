#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev

# Lines written in pure bash
#
# Color Lines (Цветные линии), Gamos, Moscow, 1992 - credited in the game to Olga Demina
# (programming), Igor Ivkin and Gennady Denisov (graphics); Wikipedia names its author Oleg Demin.
# Not a port of its code: its rules, as Alex Rembish's reconstruction of LINES.EXE gives them
# (https://github.com/rembish/color-lines-game, re/NOTES.md), down to the random numbers.
#
# The board is 9x9, the balls are of seven colours. Five lie on it at the start, and the colours
# of the next three are shown. A move takes a ball to an empty cell it can reach through empty
# cells, up, down, left or right. Five or more of one colour in a row, a column or a diagonal
# vanish and score, and you move again; otherwise the three shown balls land on random empty
# cells (a line they make vanishes and scores nothing) and three new colours are shown. The game
# ends when the board is full. Points for a move: Round(((n - 5)^2 + 5) * f), n the balls of its
# lines (a cross counts its centre once for each line), f = 2 - t / 30000, t the seconds you
# thought over the move: 10 for five, 12 for six, 18 for seven, 28 for eight, 42 for nine, less
# only after 50 minutes. The king is the first of the top ten (~/.lines): beat his score.
#
# Kept as the original had them: the random numbers of Turbo Pascal and where they put a ball
# (the bottom right cell is never drawn, only reached from the cells before it); the clock's
# seconds summed in 16 bits, so a move thought over across 18:12:16 or midnight scores less or
# nothing; the score a 16-bit word; the pretender's rise, score * 20 in 16 bits over the king's.
#
# Keys: the arrows, WASD, HJKL or 8 4 6 2 move the cursor, Space or Enter takes a ball and puts
# it; a mouse click does both. ? (or F1) help, b (F2) the bell on a refused move, n (F3) the next
# balls shown or not, r (F4) a new game (the top ten first), q or Esc twice quits, Ctrl-Z
# suspends.

set -u
export LC_ALL=C # strings are bytes: the board's UTF-8 is printed as it is

usage() {
    echo "usage: $0 [-a] [-n] [-s seed] [-h]"
    echo "  -a       plain ASCII and no colours (a ball is its colour's letter)"
    echo "  -n       no animation: a ball jumps to its cell"
    echo "  -s seed  Turbo Pascal's RandSeed, 0-4294967295; by default from the clock, as Randomize did"
    echo "keys: arrows, WASD, HJKL or 8 4 6 2 - the cursor; Space or Enter - take, put; a mouse click;"
    echo "      ? help, b bell, n next balls shown, r new game, q or Esc twice - quit"
    exit 0
}

declare -i ASCII=0 ANIMATE=1 SEED=-1
case ${TERM:-} in linux|vt100|vt220|dumb) ASCII=1 ;; esac
while getopts ":ans:h" opt; do
    case $opt in
        a) ASCII=1 ;;
        n) ANIMATE=0 ;;
        s) [[ $OPTARG =~ ^[0-9]{1,10}$ ]] && ((10#$OPTARG <= 0xffffffff)) || usage
           SEED=10#$OPTARG ;;
        *) usage ;;
    esac
done

# For tests: LINES_TEST=1 reads moves from stdin instead of the keyboard, one a line:
# "FX FY TX TY T0 T1" (columns and rows 1-9; T0, T1 the clock when the turn began and when the
# move was made, in hundredths of a second since midnight) - a legal move; "X FX FY TX TY" - a
# move that must be refused. Before every legal move and at the end it prints the state as
# the reconstruction's tests/replay.c does. LINES_BOARD="C C ... C" (81 colours, row by row)
# replaces the opening board, as there. The top ten is neither read nor kept then.
TEST=${LINES_TEST:-0}
BOARD_GIVEN=${LINES_BOARD:-}
[[ $BOARD_GIVEN =~ ^([0-7]\ ){80}[0-7]$ ]] || BOARD_GIVEN=''
TOP_FILE=${HOME:-.}/.lines

# ---------------------------------------------------------------------- the game
declare -ia B=()           # the board: B[(y - 1) * 9 + x - 1], 0 empty or the colour 1-7
declare -ia NEXT=()        # NEXT[1..NCOUNT]: the colours of the next balls
declare -ia GONE=()        # the cells the last check emptied, for the animation
declare -i FREE=81 BALLS=0 SCORE=0 NCOUNT=0 COLOUR=0 LAST=0 COUNT=0 R=0

rnd() { # rnd N: R = Random(N) of Turbo Pascal: RandSeed * 08088405h + 1, its high word mod N
    ((SEED = (SEED * 0x08088405 + 1) & 0xffffffff, R = (SEED >> 16) % $1))
}

next_colours() {
    local -i i
    ((NCOUNT = FREE < 3 ? FREE : 3))
    for ((i = 1; i <= NCOUNT; i++)); do
        rnd 7; ((COLOUR = R + 1, NEXT[i] = COLOUR))
    done
}

free_cell() { # LAST = Random(80), then the next empty cell (80 is never drawn)
    rnd 80
    LAST=R
    while ((B[LAST])); do ((LAST = (LAST + 1) % 81)); done
}

put() { ((B[LAST] = COLOUR, BALLS++, FREE--)); }

check_lines() { # check_lines CELL: the runs of 5 or more of COLOUR on the 4 lines through it vanish
    local -i x=$(($1 % 9 + 1)) y=$(($1 / 9 + 1)) d k lx ly run i
    local -a got=() cur=()
    COUNT=0 GONE=()
    for ((d = 0; d < 4; d++)); do
        run=0 cur=()
        for ((k = 1; k <= 10; k++)); do
            if ((k <= 9)); then
                case $d in
                    0) ((lx = k, ly = y)) ;;
                    1) ((lx = x, ly = k)) ;;
                    2) ((lx = k, ly = x + y - k)) ;;
                    3) ((lx = k, ly = k + y - x)) ;;
                esac
                if ((ly >= 1 && ly <= 9 && B[(ly - 1) * 9 + lx - 1] == COLOUR)); then
                    cur+=($(((ly - 1) * 9 + lx - 1))); ((run++))
                    continue
                fi
            fi
            ((run > 4)) && got+=(${cur[@]}) && ((COUNT += run))
            run=0 cur=()
        done
    done
    for i in ${got[@]}; do # a cross's centre comes twice: it is emptied once
        if ((B[i])); then
            B[i]=0 GONE+=($i)
            ((FREE++))
        fi
    done
    return 0
}

new_game() {
    local -i i
    for ((i = 0; i < 81; i++)); do B[i]=0; done
    FREE=81 BALLS=0 SCORE=0
    next_colours
    while ((FREE != 76)); do
        free_cell
        rnd 7; COLOUR=R+1
        put
        check_lines $LAST
    done
    if [[ -n $BOARD_GIVEN ]]; then # a test's
        B=($BOARD_GIVEN) BOARD_GIVEN=''
        BALLS=0
        for ((i = 0; i < 81; i++)); do ((B[i])) && ((BALLS++)); done
        FREE=81-BALLS
    fi
}

declare -ia PARENT=()
reachable() { # reachable FROM TO: through empty cells, as find_paths: up, down, left, right
    local -i from=$1 to=$2 c n d x y head=0
    local -ia queue=($from) seen=()
    ((B[from] && !B[to])) || return 1
    seen[from]=1
    while ((head < ${#queue[@]})); do
        ((c = queue[head++], x = c % 9, y = c / 9))
        for d in 0 1 2 3; do
            case $d in
                0) ((y > 0)) || continue; n=c-9 ;;
                1) ((y < 8)) || continue; n=c+9 ;;
                2) ((x > 0)) || continue; n=c-1 ;;
                3) ((x < 8)) || continue; n=c+1 ;;
            esac
            ((seen[n] || B[n])) && continue
            seen[n]=1 PARENT[n]=c
            ((n == to)) && return 0
            queue+=($n)
        done
    done
    return 1
}

clock_value() { # clock_value HUNDREDTHS: V = what the original made of GetTime, in hundredths
    local -i c=$(($1 % 8640000))
    ((V = ((c / 360000 * 3600 + c / 6000 % 60 * 60 + c / 100 % 60) & 0xffff) * 100 + c % 100))
}

points() { # points N T0 T1: P = Round(((N - 5)^2 + 5) * (2 - t / 6000 * 0.2)), 0 if negative
    local -i k=$((($1 - 5) * ($1 - 5) + 5)) t v0
    clock_value $2; v0=V
    clock_value $3
    ((t = V - v0, t < 0 && (t += 8640000)))
    if ((t >= 6000000)); then
        P=0
    else # k * (2 - t / 3000000), rounded half up: the original's Reals differ only at an exact half
        ((P = (2 * k * (6000000 - t) + 3000000) / 6000000))
    fi
}

move() { # move FROM TO T0 T1: 1 if TO cannot be reached
    local -i from=$1 to=$2 i n
    reachable $from $to || return 1
    ((COLOUR = B[from], B[from] = 0, B[to] = COLOUR))
    check_lines $to
    LINE=("${GONE[@]}")
    if ((COUNT < 5)); then
        PLACED=() LINE=()
        n=NCOUNT
        for ((i = 1; i <= n; i++)); do
            if ((FREE)); then
                free_cell
                COLOUR=NEXT[i]
                put
                PLACED+=($LAST)
            fi
            check_lines $LAST # the cell before when none was placed
            LINE+=("${GONE[@]}")
        done
        next_colours
    else
        PLACED=()
        points $COUNT $3 $4
        ((SCORE = (SCORE + P) & 0xffff))
    fi
    return 0
}

declare -a LINE=() PLACED=()

# ---------------------------------------------------------------------- the screen
declare -i ROWS=24 COLS=80 X0 Y0 BX BY SMALL=0 RESIZED=0
declare -i CUR=40 SEL=-1 BOUNCE=0 SHOW_NEXT=1 BELL=1 STEPS=0 CROWNED=0 BEST=100
declare -a TOP_NAME=() FG=() BALL1=() BALL2=() UP1=() UP2=()
declare -ia TOP_SCORE=()
OUT=''
PANEL=''                   # 'help', 'top', 'name': a box over the board
LETTERS=' RGYBCMO'         # a colour's letter in ASCII
CELL_BG=(253 250)          # the checkerboard of the cells
CURSOR_BG=229

layout() {
    IFS=' ' read -r ROWS COLS < <(stty size 2>/dev/null) || ROWS=24 COLS=80
    ((SMALL = ROWS < 23 || COLS < 70))
    ((Y0 = (ROWS - 23) / 2 + 1, X0 = (COLS - 70) / 2 + 1))
    ((Y0 < 1)) && Y0=1
    ((X0 < 1)) && X0=1
    ((BY = Y0 + 3, BX = X0 + 17)) # the first cell's top left corner
}

glyphs() {
    local -i c
    FG=(0 196 34 220 21 45 201 130) # red, green, yellow, blue, cyan, magenta, brown
    for ((c = 1; c <= 7; c++)); do
        if ((ASCII)); then
            BALL1[c]=" ${LETTERS:c:1}${LETTERS:c:1} " BALL2[c]=${BALL1[c]}
            UP1[c]=" ${LETTERS:c:1}${LETTERS:c:1} "; UP1[c]=${UP1[c],,} UP2[c]=${UP1[c]}
        else
            BALL1[c]=$'\xe2\x96\x97\xe2\x96\x88\xe2\x96\x88\xe2\x96\x96'   # a ball: two rows of four
            BALL2[c]=$'\xe2\x96\x9d\xe2\x96\x88\xe2\x96\x88\xe2\x96\x98'
            UP1[c]=$'\xe2\x96\x90\xe2\x96\x88\xe2\x96\x88\xe2\x96\x8c'     # the same a little higher
            UP2[c]=$' \xe2\x96\x80\xe2\x96\x80 '
        fi
    done
}

at() { OUT+="\e[${1};${2}H"; }

cell() { # cell N [frame]: draw cell N as it is: 1 - the selected ball up, 2 - the ball vanishing
    local -i n=$1 f=${2:-0} y x c bg
    local a b
    ((y = BY + n / 9 * 2, x = BX + n % 9 * 4, c = B[n]))
    if ((ASCII)); then
        a='    ' b=' .. '
        ((c)) && a=${BALL1[c]} b=${BALL2[c]}
        ((c && f == 1)) && a=${UP1[c]} b=${UP2[c]}
        ((f == 2)) && a=' ** ' b=' ** '
        if ((n == CUR)); then a="[${a:1:2}]" b="[${b:1:2}]"; fi
        OUT+='\e[0m'
    else
        ((bg = n == CUR ? CURSOR_BG : CELL_BG[(n / 9 + n % 9) % 2]))
        a='    ' b='    '
        ((c)) && a=${BALL1[c]} b=${BALL2[c]}
        ((c && f == 1)) && a=${UP1[c]} b=${UP2[c]}
        ((f == 2)) && a=$'\xe2\x96\x91\xe2\x96\x91\xe2\x96\x91\xe2\x96\x91' b=$a
        OUT+="\e[0;38;5;${FG[f == 2 ? GONE_COLOUR : c]};48;5;${bg}m"
    fi
    at $y $x; OUT+=$a
    at $((y + 1)) $x; OUT+=$b
}

frame() {
    local -i y
    local top bottom side
    if ((ASCII)); then
        printf -v top '%36s' ''
        top="+${top// /-}+" bottom=$top side='|'
    else
        printf -v top '%36s' ''
        top=$'\xe2\x94\x8c'"${top// /$'\xe2\x94\x80'}"$'\xe2\x94\x90'
        printf -v bottom '%36s' ''
        bottom=$'\xe2\x94\x94'"${bottom// /$'\xe2\x94\x80'}"$'\xe2\x94\x98'
        side=$'\xe2\x94\x82'
    fi
    OUT+='\e[0m'
    at $((BY - 1)) $((BX - 1)); OUT+=$top
    for ((y = 0; y < 18; y++)); do
        at $((BY + y)) $((BX - 1)); OUT+=$side
        at $((BY + y)) $((BX + 36)); OUT+=$side
    done
    at $((BY + 18)) $((BX - 1)); OUT+=$bottom
}

board() { local -i n; for ((n = 0; n < 81; n++)); do cell $n; done; }

next_balls() { # NEXT and the colours of the next three over the board
    local -i i x=$((X0 + 24)) c
    at $Y0 $X0; OUT+='\e[0m\e[K'
    at $((Y0 + 1)) $X0; OUT+='\e[K'
    at $Y0 $x; OUT+='\e[1mNEXT\e[0m'
    ((SHOW_NEXT)) || { at $Y0 $((x + 6)); OUT+='(n - show)'; return; }
    for ((i = 1; i <= NCOUNT; i++)); do
        c=NEXT[i]
        ((ASCII)) || OUT+="\e[38;5;${FG[c]}m"
        at $Y0 $((x + 6 * i)); OUT+=${BALL1[c]}
        at $((Y0 + 1)) $((x + 6 * i)); OUT+=${BALL2[c]}
    done
    OUT+='\e[0m'
}

bar() { # bar X HALVES COLOUR: a column of 10 rows from the bottom, HALVES of 20 filled
    local -i x=$1 h=$2 y full
    local s
    for ((y = 0; y < 10; y++)); do
        ((full = h - 2 * y))
        if ((full >= 2)); then
            ((ASCII)) && s='####' || s=$'\xe2\x96\x88\xe2\x96\x88\xe2\x96\x88\xe2\x96\x88'
        elif ((full == 1)); then
            ((ASCII)) && s='....' || s=$'\xe2\x96\x84\xe2\x96\x84\xe2\x96\x84\xe2\x96\x84'
        else
            s='    '
        fi
        ((ASCII)) || OUT+="\e[38;5;$3m"
        at $((Y0 + 15 - y)) $x; OUT+=$s
    done
    OUT+='\e[0m'
}

panels() { # the king on the left, you on the right
    local king='KING' you='YOU' s
    ((CROWNED)) && king='EX-KING' you='THE KING'
    OUT+='\e[0m'
    at $((Y0 + 2)) $X0; printf -v s '\e[1m%-14s\e[0m' "$king"; OUT+=$s
    at $((Y0 + 3)) $X0; printf -v s '%-14s' "${TOP_NAME[0]:0:13}"; OUT+=$s
    at $((Y0 + 4)) $X0; printf -v s '%5d%9s' ${TOP_SCORE[0]} ''; OUT+=$s
    at $((Y0 + 2)) $((X0 + 56)); printf -v s '\e[1m%14s\e[0m' "$you"; OUT+=$s
    at $((Y0 + 4)) $((X0 + 56)); printf -v s '%14d' $SCORE; OUT+=$s
    bar $((X0 + 5)) $((STEPS > 20 ? (STEPS > 40 ? 0 : 40 - STEPS) : 20)) 178
    bar $((X0 + 61)) $((STEPS > 20 ? 20 : STEPS)) 39
}

footer() {
    at $((Y0 + 22)) 1; OUT+='\e[0m\e[K'
    at $((Y0 + 22)) $((X0 + 2))
    OUT+='arrows, Space - take, put (or the mouse)   ? help   r new   q quit'
}

box() { # box LINE...: over the board
    local -i w=34 i y x l
    local s t
    ((y = BY, x = BX + 1))
    OUT+='\e[0;1;30;47m'
    ((ASCII)) && OUT+='\e[0m'
    printf -v s '%*s' $w ''
    at $y $x; OUT+=$s
    for ((i = 1; i <= $#; i++)); do
        t=${!i}
        printf -v s ' %-*s ' $((w - 2)) "${t:0:w-2}"
        at $((y + i)) $x; OUT+=$s
    done
    printf -v s '%*s' $w ''
    at $((y + $# + 1)) $x; OUT+=$s
    OUT+='\e[0m'
}

help_box() {
    box 'LINES - Color Lines, Gamos 1992' '' \
        'Move a ball to any cell it can' 'reach through empty cells. Five' \
        'or more of a colour in a row, a' 'column or a diagonal vanish and' \
        'score, and you move again; else' 'the three balls shown come. The' \
        'game ends when the board fills.' 'Points: 5 - 10, 6 - 12, 7 - 18,' \
        '8 - 28, 9 - 42.' '' \
        'arrows, WASD, HJKL - the cursor' 'Space, Enter, click - take, put' \
        'b bell  n next shown  r new game' 'q or Esc twice - quit'
}

top_box() { # top_box [LINE]: the top ten
    local -a lines=('THE TOP TEN' '')
    local -i i
    local s
    for ((i = 0; i < 10; i++)); do
        printf -v s '%2d. %-13s %6d' $((i + 1)) "${TOP_NAME[i]}" ${TOP_SCORE[i]}
        lines+=("$s")
    done
    lines+=('' "${1:-Space - a new game   q - quit}")
    box "${lines[@]}"
}

flush() { printf '%b' "$OUT\e[0m"; OUT=''; }

redraw() {
    layout
    OUT='\e[0m\e[H\e[2J'
    if ((SMALL)); then
        OUT+="The terminal should be at least 70x23, it is ${COLS}x${ROWS}"
        flush
        return
    fi
    next_balls; frame; board; panels; footer
    ((SEL >= 0)) && cell $SEL $BOUNCE
    case $PANEL in
        help) help_box ;;
        top) top_box ;;
        name) top_box 'You are in the top ten!' ;;
    esac
    flush
}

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

declare -i GONE_COLOUR=0

vanish() { # vanish CELL...: the cells of a line, as they go
    local -i n
    (($#)) || return
    if ((ANIMATE)); then
        for n in "$@"; do cell $n 2; done
        flush; snore 0.12
    fi
    for n in "$@"; do cell $n; done
}

walk() { # walk FROM TO: the ball along its way (PARENT, from reachable); the board as it was
    local -i n=$2 c=B[$1] prev=$1 i
    local -a way=()
    ((ANIMATE)) || return 0
    while ((n != $1)); do way=($n "${way[@]}"); n=PARENT[n]; done
    for i in ${way[@]}; do
        B[prev]=0 B[i]=c
        cell $prev; cell $i; flush
        snore 0.03
        prev=i
    done
    B[prev]=0 B[$1]=c
}

# ---------------------------------------------------------------------- the top ten
load_top() {
    local -i i=0
    local s n
    TOP_NAME=('Handicap') TOP_SCORE=(100)
    for ((i = 1; i < 10; i++)); do TOP_NAME[i]='- Empty -' TOP_SCORE[i]=0; done
    [[ -r $TOP_FILE ]] || return 0
    i=0
    while ((i < 10)) && IFS=$'\t' read -r s n; do
        [[ $s =~ ^[0-9]{1,5}$ ]] || continue
        TOP_SCORE[i]=10#$s TOP_NAME[i]=${n:0:13}
        ((i++))
    done < "$TOP_FILE"
}

save_top() {
    local -i i
    for ((i = 0; i < 10; i++)); do printf '%d\t%s\n' ${TOP_SCORE[i]} "${TOP_NAME[i]}"; done > "$TOP_FILE" 2>/dev/null
}

rank() { # RANK: the place a score takes (above the first lower), -1 if none
    local -i i
    RANK=-1
    for ((i = 0; i < 10; i++)); do
        ((SCORE > TOP_SCORE[i])) && { RANK=i; return; }
    done
}

enter_name() { # the name, up to 13 characters, typed into the box
    local name='' k
    local -i i
    PANEL=name
    redraw
    while :; do
        ((RESIZED)) && { RESIZED=0; redraw; }
        at $((BY + 13)) $((BX + 2)); OUT+="\e[0;1;30;47mName: ${name}_\e[0;30;47m              \e[0m"
        flush
        IFS= read -rsn1 -d '' k || { (($? > 128)) && continue; exit 0; } # (a trap; or no terminal left: the end)
        case $k in
            $'\n'|$'\r') break ;;
            $'\x7f'|$'\b') name=${name%?} ;;
            $'\e') read -rsn5 -t 0.05 -d '' k ;;
            [[:print:]]) ((${#name} < 13)) && name+=$k ;;
        esac
    done
    [[ -n ${name// /} ]] || name=${USER:-player}
    for ((i = 9; i > RANK; i--)); do TOP_NAME[i]=${TOP_NAME[i - 1]} TOP_SCORE[i]=${TOP_SCORE[i - 1]}; done
    TOP_NAME[RANK]=${name:0:13} TOP_SCORE[RANK]=SCORE
    save_top
}

game_end() { # the top ten with the score so far; 0 - a new game, 1 - quit
    local k
    load_top # as the file is now
    rank
    ((RANK >= 0 && SCORE > 0)) && enter_name
    PANEL=top
    redraw
    while :; do
        ((RESIZED)) && { RESIZED=0; redraw; }
        read_key || continue
        case $KEY in
            quit|esc) return 1 ;;
            act|new) return 0 ;;
        esac
    done
}

# ---------------------------------------------------------------------- the keyboard
# key_within MS: 0 as soon as a key is waiting, 1 if none came in MS milliseconds (or the window changed). The wait
# is short sleeps and read -t 0, not a timed read: bash's timed read on a terminal loses a key that comes just as
# its time runs out
key_within() {
    local -i ms
    for ((ms = $1; ms > 0; ms -= 20)); do
        read -t 0 <&0 && return 0
        ((RESIZED)) && return 1
        snore 0.02
    done
    read -t 0 <&0
}

read_key() { # read_key [MS]: KEY - up down left right act help bell next new quit esc click, or '' - another key
    local k k2 seq=''
    KEY=''
    key_within ${1:-300} || return 1
    IFS= read -rsn1 -d '' k || { (($? > 128)) && return 1; exit 0; } # (no terminal left: the end)
    if [[ $k == $'\e' ]]; then
        KEY=esc
        IFS= read -rsn1 -d '' -t 0.05 k2 || return 0
        [[ $k2 == [[O] ]] || return 0
        while IFS= read -rsn1 -d '' -t 0.05 k; do
            seq+=$k
            [[ $k == [A-Za-z~] && $seq != '[' ]] && break
        done
        [[ $k2 == O ]] && seq="O$seq"
        case $seq in
            A|OA) KEY=up ;;
            B|OB) KEY=down ;;
            C|OC) KEY=right ;;
            D|OD) KEY=left ;;
            OP|11~|'[A') KEY=help ;;
            OQ|12~|'[B') KEY=bell ;;
            OR|13~|'[C') KEY=next ;;
            OS|14~|'[D') KEY=new ;;
            \<*M) # a mouse button pressed: <button;column;row
                local -a m
                IFS=';' read -ra m <<< "${seq:1:${#seq}-2}"
                ((${#m[@]} == 3 && m[0] == 0)) || { KEY=''; return 0; }
                KEY=click CLICK_X=$((10#${m[1]})) CLICK_Y=$((10#${m[2]})) ;;
            *) KEY='' ;;
        esac
        return 0
    fi
    case $k in
        w|W|k|K|8) KEY=up ;;
        s|S|j|J|2) KEY=down ;;
        a|A|h|H|4) KEY=left ;;
        d|D|l|L|6) KEY=right ;;
        ' '|$'\n'|$'\r') KEY=act ;;
        '?') KEY=help ;;
        b|B) KEY=bell ;;
        n|N) KEY=next ;;
        r|R) KEY=new ;;
        q|Q) KEY=quit ;;
    esac
    return 0
}

declare -i CLICK_X=0 CLICK_Y=0

clock_now() { # NOW: the clock in hundredths since midnight, as DOS's GetTime gave it
    local t=${EPOCHREALTIME:-}
    local -i s hs
    local hms
    if [[ -n $t ]]; then
        s=${t%[.,]*}; hs=10#${t#*[.,]}; hs=hs/10000
    else
        s=$(date +%s); hs=0
    fi
    printf -v hms '%(%H %M %S)T' $s
    set -- $hms
    ((NOW = (10#$1 * 3600 + 10#$2 * 60 + 10#$3) * 100 + hs))
}

act() { # Space or a click at the cursor: take a ball, or put the one taken
    local -i from=$SEL t1
    if ((B[CUR])); then # (re)select
        ((SEL >= 0)) && cell $SEL
        SEL=CUR BOUNCE=1
        cell $SEL 1
        return
    fi
    ((SEL >= 0)) || return
    if ! reachable $SEL $CUR; then
        ((BELL)) && OUT+='\a'
        return
    fi
    clock_now; t1=NOW
    walk $from $CUR
    SEL=-1
    move $from $CUR $T0 $t1
    cell $from; cell $CUR
    if ((${#LINE[@]} && ${#PLACED[@]} == 0)); then # the player's line
        GONE_COLOUR=COLOUR
        vanish ${LINE[@]}
        kings
    else
        local -i n
        for n in ${PLACED[@]}; do cell $n; done
        if ((${#LINE[@]})); then
            flush
            ((ANIMATE)) && snore 0.15
            GONE_COLOUR=0
            vanish ${LINE[@]}
        fi
        next_balls
    fi
    panels
    flush
    clock_now; T0=NOW # the top of the next turn
}

kings() { # the pretender's steps: score * 20 (16 bits) over the king's score
    local -i target=0
    ((BEST)) && ((target = ((SCORE * 20) & 0xffff) / BEST))
    while ((STEPS < target)); do
        ((STEPS++))
        ((STEPS > 19 && BEST < SCORE && !CROWNED)) && CROWNED=1
    done
}

start() {
    new_game
    CUR=40 SEL=-1 STEPS=0 CROWNED=0 PANEL=''
    load_top
    BEST=TOP_SCORE[0]
    redraw
    clock_now; T0=NOW
}

declare -i T0=0 NOW=0 V=0 P=0 RANK=-1

game() {
    local last='' t
    start
    while :; do
        ((RESIZED)) && { RESIZED=0; redraw; }
        t=300
        ((SEL >= 0 && ANIMATE)) && t=150
        if ! read_key $t; then
            if ((SEL >= 0 && ANIMATE && !SMALL)) && [[ -z $PANEL ]]; then
                ((BOUNCE = !BOUNCE)); cell $SEL $BOUNCE; flush
            fi
            continue
        fi
        [[ $KEY == esc && $last == esc ]] && exit 0
        last=$KEY
        ((SMALL)) && { [[ $KEY == quit ]] && exit 0; continue; }
        if [[ $PANEL == help ]]; then
            PANEL=''; redraw; continue
        fi
        local -i was=CUR
        case $KEY in
            up) ((CUR >= 9 && (CUR -= 9))) ;;
            down) ((CUR < 72 && (CUR += 9))) ;;
            left) ((CUR % 9 && CUR--)) ;;
            right) ((CUR % 9 < 8 && CUR++)) ;;
            click)
                local -i cx=$((CLICK_X - BX)) cy=$((CLICK_Y - BY))
                ((cx >= 0 && cx < 36 && cy >= 0 && cy < 18)) || continue
                CUR=$((cy / 2 * 9 + cx / 4))
                cell $was; cell $CUR
                act ;;
            act) act ;;
            help) PANEL=help; help_box ;;
            bell) ((BELL = !BELL)) ;;
            next) ((SHOW_NEXT = !SHOW_NEXT)); next_balls ;;
            new) game_end || exit 0; start; continue ;;
            quit) exit 0 ;;
        esac
        if ((was != CUR)) && [[ $KEY != click ]]; then
            cell $was; cell $CUR
            ((SEL == was)) && cell $SEL $BOUNCE
        fi
        flush
        if ((FREE == 0)); then
            game_end || exit 0
            start
        fi
    done
}

# ---------------------------------------------------------------------- tests
state() { # as tests/replay.c prints it
    local -i x y
    local s="{\"seed\":$SEED,\"board\":["
    for ((y = 0; y < 9; y++)); do
        ((y)) && s+=','
        s+='['
        for ((x = 0; x < 9; x++)); do ((x)) && s+=','; s+=${B[y * 9 + x]}; done
        s+=']'
    done
    s+='],"next":['
    for ((x = 1; x <= NCOUNT; x++)); do ((x > 1)) && s+=','; s+=${NEXT[x]}; done
    echo "$s],\"score\":$SCORE,\"free\":$FREE,\"balls\":$BALLS}"
}

test_game() {
    local -a w
    new_game
    while read -ra w; do
        ((${#w[@]})) || continue
        if [[ ${w[0]} == X ]]; then
            local before="${B[*]} $FREE $SEED $SCORE"
            if reachable $(((w[2] - 1) * 9 + w[1] - 1)) $(((w[4] - 1) * 9 + w[3] - 1)) ||
                [[ "${B[*]} $FREE $SEED $SCORE" != "$before" ]]; then
                echo "a refused move was taken: ${w[*]}" >&2; exit 4
            fi
            continue
        fi
        state
        move $(((w[1] - 1) * 9 + w[0] - 1)) $(((w[3] - 1) * 9 + w[2] - 1)) ${w[4]} ${w[5]} ||
            { echo "illegal move ${w[*]}" >&2; exit 3; }
    done
    state
}

# ---------------------------------------------------------------------- terminal
mouse_on() { ((ASCII)) || printf '\e[?1000h\e[?1006h'; }
mouse_off() { printf '\e[?1000l\e[?1006l'; }

on_suspend() {
    printf '\e[0m\e[%d;1H\r\n' $ROWS
    mouse_off
    printf '\e[?25h'
    stty $stty_g
    trap - TSTP
    kill -TSTP $$
}

on_resume() { # (IFS may be read's empty one: a trap runs inside it)
    local IFS=$' \t\n'
    stty -echo -icanon -iexten
    printf '\e[?25l'
    mouse_on
    # the loops draw the screen again: this trap comes while bash's timed read (a sleep) waits, and a read or
    # a $(...) here would make that read wait for ever, or make bash drop the rest of the trap
    RESIZED=1
    trap on_suspend TSTP
}

at_exit() {
    printf '\e[0m\e[%d;1H\r\n' $ROWS
    mouse_off
    printf '\e[?25h'
    stty $stty_g
}

main() {
    if ((SEED < 0)); then # Randomize: RandSeed from GetTime, hour:minute:second:hundredths
        clock_now
        ((SEED = NOW / 360000 << 24 | NOW / 6000 % 60 << 16 | NOW / 100 % 60 << 8 | NOW % 100))
    fi
    if [[ $TEST == 1 ]]; then
        test_game
        return
    fi
    ((BASH_VERSINFO[0] >= 4)) || { echo "bash 4 or newer is needed"; exit 1; }
    [[ -t 0 && -t 1 ]] || { echo "lines needs a terminal"; exit 1; }
    layout
    ((SMALL)) && { echo "Terminal should be at least 70x23, current size is ${COLS}x${ROWS}"; exit 1; }
    glyphs
    stty_g=$(stty -g)
    trap at_exit EXIT
    trap exit TERM INT
    trap on_suspend TSTP
    trap on_resume CONT
    trap 'RESIZED=1' WINCH
    stty -echo -icanon -iexten
    printf '\e[?25l'
    mouse_on
    game
}

main
