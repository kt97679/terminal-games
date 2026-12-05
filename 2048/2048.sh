#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev

# 2048 game written in pure bash
#
# Not a port: the puzzle of Gabriele Cirulli (2014), with its rules. Tiles
# with numbers lie on a 4x4 board. A move - an arrow - slides every tile as
# far as it goes that way; two tiles of the same number that run into each
# other merge into one with their sum, and the sum is added to the score. A
# tile made by a merge does not merge again in the same move: 2 2 2 2 moved
# left gives 4 4, and 4 2 2 gives 4 4. After every move that changes the
# board a new tile appears on an empty cell: a 2, or a 4 one time in ten.
# The game begins with two such tiles. Make a 2048 tile and you win; you may
# go on for a bigger one. When no move changes the board, the game is over.
#
# Keys: the arrows, WASD, HJKL (vi) or 8 4 6 2 move; n begins a new game, q
# or Esc twice quits, Ctrl-Z suspends (fg brings the game back). The best
# score is kept in ~/.2048. The same -s number deals the same tiles for the
# same moves.

set -u
export LC_ALL=C # every text here is ASCII

usage() {
    echo "usage: $0 [-a] [-c colours] [-n] [-s seed] [-h]"
    echo "  -a          plain ASCII and no colours"
    echo "  -c colours  256, or 24 for the original's palette in 24-bit colour (the default"
    echo "              when COLORTERM says truecolor)"
    echo "  -n          no animation"
    echo "  -s seed     a number: the same seed and the same moves give the same game"
    echo "keys: arrows, WASD, HJKL or 8 4 6 2 move; n - new game; q or Esc twice - quit"
    exit 0
}

declare -i COLOURS=256 ANIMATE=1 SEED=-1
case ${COLORTERM:-} in truecolor|24bit) COLOURS=24 ;; esac
case ${TERM:-} in linux|vt100|vt220|dumb) COLOURS=0 ;; esac
while getopts ":ac:ns:h" opt; do
    case $opt in
        a) COLOURS=0 ;;
        c) [[ $OPTARG == 256 || $OPTARG == 24 ]] || usage
           COLOURS=$OPTARG ;;
        n) ANIMATE=0 ;;
        s) [[ $OPTARG =~ ^[0-9]{1,10}$ ]] || usage
           SEED=10#$OPTARG ;;
        *) usage ;;
    esac
done

# For tests: GAME2048_TEST=1 reads commands from stdin instead of the keyboard, one a
# character: U D L R move, N - new game, K - keep going after a win; newlines are skipped.
# After the start and after every command it prints the state (see dump) instead of
# drawing the screen. The best score is neither read nor kept then.
# GAME2048_BOARD="N N ... N" (16 numbers, row by row) is the first game's board instead of
# two random tiles, in a test or not.
TEST=${GAME2048_TEST:-0}
BOARD=${GAME2048_BOARD:-}
[[ $BOARD =~ ^([0-9]{1,6}\ ){15}[0-9]{1,6}$ ]] || BOARD=''
BEST_FILE=${HOME:-.}/.2048

# ---------------------------------------------------------------------- the game
declare -i SIZE=4 CELLS=16
declare -ia B=()           # the board, row by row: 0 - an empty cell, or the tile's number
declare -i SCORE=0 BEST=0 GAINED=0 MOVED=0 WON=0 KEEP=0 OVER=0 NEW=-1
declare -ia FROM=() TO=() VAL=() # what the last move did, for the animation
declare -a WAYS=()         # WAYS[dir*4+k]: the cells of line k, from the edge the tiles go to (not LINES: bash sets that)
declare -i RNG=0 R=0

lines() { # dir: 0 up, 1 right, 2 down, 3 left
    local -i k j
    local s
    for ((k = 0; k < SIZE; k++)); do
        s=''; for ((j = 0; j < SIZE; j++)); do s+=" $((j * SIZE + k))"; done; WAYS[k]=$s
        s=''; for ((j = 0; j < SIZE; j++)); do s+=" $((k * SIZE + SIZE - 1 - j))"; done; WAYS[SIZE + k]=$s
        s=''; for ((j = 0; j < SIZE; j++)); do s+=" $(((SIZE - 1 - j) * SIZE + k))"; done; WAYS[2 * SIZE + k]=$s
        s=''; for ((j = 0; j < SIZE; j++)); do s+=" $((k * SIZE + j))"; done; WAYS[3 * SIZE + k]=$s
    done
}

rnd() { # rnd N: R = a number 0..N-1 from a 31-bit LCG, its high 15 bits
    ((RNG = (RNG * 1103515245 + 12345) & 0x7fffffff, R = (RNG >> 16) % $1))
}

add_tile() { # a 2 (nine times in ten) or a 4 on a random empty cell: NEW is the cell
    local -i i v
    local -a empty=()
    for ((i = 0; i < CELLS; i++)); do ((B[i])) || empty+=($i); done
    NEW=-1
    ((${#empty[@]})) || return 1
    rnd 10; ((v = R ? 2 : 4)) # the number first, then the cell, as in the original
    rnd ${#empty[@]}
    NEW=${empty[R]}
    B[NEW]=v
}

new_game() {
    local -i i
    for ((i = 0; i < CELLS; i++)); do B[i]=0; done
    SCORE=0 GAINED=0 WON=0 KEEP=0 OVER=0
    if [[ -n ${BOARD:-} ]]; then # a test's
        B=($BOARD) BOARD=''
        moves_left || OVER=1
        return
    fi
    add_tile; add_tile
}

move() { # move dir: MOVED=1 if the board changed; GAINED - the merges' sum
    local -i d=$1 k i p n
    local -a idx vals src
    local -ia out
    MOVED=0 GAINED=0 FROM=() TO=() VAL=()
    for ((k = 0; k < SIZE; k++)); do
        idx=(${WAYS[d * SIZE + k]})
        vals=() src=()
        for ((i = 0; i < SIZE; i++)); do
            ((B[idx[i]])) && vals+=(${B[idx[i]]}) src+=(${idx[i]})
        done
        out=() n=${#vals[@]} p=0
        for ((i = 0; i < SIZE; i++)); do out[i]=0; done
        for ((i = 0; i < n; i++, p++)); do
            FROM+=(${src[i]}) TO+=(${idx[p]}) VAL+=(${vals[i]})
            if ((i + 1 < n && vals[i] == vals[i + 1])); then # a merged tile goes no further
                ((out[p] = 2 * vals[i], GAINED += out[p]))
                ((out[p] == 2048)) && WON=1
                ((i++))
                FROM+=(${src[i]}) TO+=(${idx[p]}) VAL+=(${vals[i]})
            else
                out[p]=vals[i]
            fi
        done
        for ((i = 0; i < SIZE; i++)); do
            ((B[idx[i]] != out[i])) && ((B[idx[i]] = out[i], MOVED = 1))
        done
    done
    ((SCORE += GAINED))
}

moves_left() { # an empty cell, or two equal neighbours
    local -i i r c
    for ((i = 0; i < CELLS; i++)); do
        ((B[i])) || return 0
        ((r = i / SIZE, c = i % SIZE))
        ((c + 1 < SIZE && B[i] == B[i + 1])) && return 0
        ((r + 1 < SIZE && B[i] == B[i + SIZE])) && return 0
    done
    return 1
}

terminated() { ((OVER || (WON && !KEEP))); }

play() { # play dir: the move, unless the game has stopped; 1 if it changed nothing
    terminated && return 1
    move $1
    ((MOVED)) || return 1
    ((SCORE > BEST)) && BEST=SCORE
    return 0
}

after_move() {
    add_tile
    moves_left || OVER=1
}

# ---------------------------------------------------------------------- the screen
declare -i ROWS=24 COLS=80 TOP X0 Y0 TW=7 TH=3 GX=2 GY=1 BW BH SMALL=0 RESIZED=0
declare -A FG=() BG=()     # the colours of a tile by its number: escape sequences
OUT=''                     # what is drawn next, written at once
PROMPT=''                  # 'win', 'over' or 'new': a question over the board

colours() { # the original's palette, or its nearest in 256 colours
    local -a hex=(0 cdc1b4 2 eee4da 4 ede0c8 8 f2b179 16 f59563 32 f67c5f 64 f65e3b 128 edcf72
                  256 edcc61 512 edc850 1024 edc53f 2048 edc22e 4096 3c3a32 board bbada0 box eee4da)
    local -a x256=(0 250 2 255 4 187 8 216 16 209 32 203 64 202 128 222 256 221 512 220 1024 214
                   2048 208 4096 237 board 246 box 255)
    local -i i
    local dark light
    if ((COLOURS == 24)); then
        for ((i = 0; i < ${#hex[@]}; i += 2)); do
            BG[${hex[i]}]="48;2;$((16#${hex[i + 1]:0:2}));$((16#${hex[i + 1]:2:2}));$((16#${hex[i + 1]:4:2}))"
        done
        dark='38;2;119;110;101' light='38;2;249;246;242'
    else
        for ((i = 0; i < ${#x256[@]}; i += 2)); do BG[${x256[i]}]="48;5;${x256[i + 1]}"; done
        dark='38;5;241' light='38;5;231'
    fi
    for i in 0 2 4 8 16 32 64 128 256 512 1024 2048 4096; do
        FG[$i]=$light
        ((i <= 4)) && FG[$i]=$dark
        ((COLOURS == 256 && i >= 128 && i <= 2048)) && FG[$i]=$dark # on its brighter yellows
    done
    FG[board]=$dark FG[box]=$dark
}

layout() { # where the board goes: in the middle of the terminal
    IFS=' ' read -r ROWS COLS < <(stty size 2>/dev/null) || ROWS=24 COLS=80
    ((COLOURS)) || GX=1
    ((BW = GX + SIZE * (TW + GX), BH = GY + SIZE * (TH + GY)))
    ((SMALL = ROWS < BH + 5 || COLS < 42))
    ((TOP = (ROWS - BH - 5) / 2 + 1, Y0 = TOP + 2, X0 = (COLS - BW) / 2 + 1))
    ((TOP < 1)) && TOP=1
    ((X0 < 1)) && X0=1
}

at() { OUT+="\e[${1};${2}H"; }

colour_of() { # colour_of N: the attributes of a tile of number N
    local k=$1
    ((k > 2048)) && k=4096
    C="\e[0;1;${FG[$k]};${BG[$k]}m"
}

tile() { # tile N Y X: the tile of number N (0 - an empty cell), its top left corner at Y X
    local -i v=$1 y=$2 x=$3 l
    local t=$v blank s
    ((v)) || t=''
    ((COLOURS == 0 && v == 0)) && t='.'
    printf -v blank '%*s' $TW ''
    ((l = (TW - ${#t}) / 2))
    printf -v s '%*s%s%*s' $l '' "$t" $((TW - ${#t} - l)) ''
    if ((COLOURS)); then
        colour_of $v
        OUT+="$C"
    fi
    at $y $x; OUT+=$blank
    at $((y + 1)) $x; OUT+=$s
    at $((y + 2)) $x; OUT+=$blank
}

cell_y() { CY=$((Y0 + GY + $1 / SIZE * (TH + GY))); }
cell_x() { CX=$((X0 + GX + $1 % SIZE * (TW + GX))); }

ground() { # the board with empty cells
    local -i i y
    local s
    if ((COLOURS)); then
        OUT+="\e[0;${BG[board]}m"
        printf -v s '%*s' $BW ''
        for ((y = 0; y < BH; y++)); do at $((Y0 + y)) $X0; OUT+=$s; done
    else
        local line='+' bar='|' cell row
        printf -v cell '%*s' $TW ''
        for ((i = 0; i < SIZE; i++)); do line+="${cell// /-}+" bar+="$cell|"; done
        OUT+="\e[0m"
        for ((y = 0; y < BH; y++)); do
            row=$bar; ((y % (TH + GY))) || row=$line
            at $((Y0 + y)) $X0; OUT+=$row
        done
    fi
    for ((i = 0; i < CELLS; i++)); do cell_y $i; cell_x $i; tile 0 $CY $CX; done
}

tiles() { # the tiles on the board; with an argument, all but that cell
    local -i i skip=${1:--1}
    for ((i = 0; i < CELLS; i++)); do
        ((B[i] && i != skip)) || continue
        cell_y $i; cell_x $i; tile ${B[i]} $CY $CX
    done
}

centre() { # centre ROW TEXT: a line over the board's middle
    local -i x
    ((x = X0 + (BW - ${#2}) / 2))
    ((x < 1)) && x=1
    at $1 $x; OUT+=$2
}

header() {
    local s gained=''
    ((GAINED)) && gained="+$GAINED"
    printf -v s 'SCORE %d %-6s BEST %d' $SCORE "$gained" $BEST
    at $TOP 1; OUT+="\e[0m\e[K"
    at $TOP $X0; OUT+="\e[1m2048\e[0m"
    at $TOP $((X0 + BW - ${#s})); OUT+=$s
}

footer() {
    local -i y=$((Y0 + BH + 1))
    at $y 1; OUT+="\e[0m\e[K"
    centre $y 'Join the numbers and get to the 2048 tile!'
    at $((y + 1)) 1; OUT+="\e[K"
    centre $((y + 1)) 'arrows/WASD/HJKL - move, n - new, q - quit'
}

box() { # a question over the middle of the board: box LINE...
    local -i w=32 y x i
    local s
    ((y = Y0 + BH / 2 - 2, x = X0 + (BW - w) / 2))
    if ((COLOURS)); then
        OUT+="\e[0;1;${FG[box]};${BG[box]}m"
        printf -v s '%*s' $w ''
    else
        OUT+="\e[0m"
        printf -v s '+%*s+' $((w - 2)) ''; s=${s// /-}
    fi
    at $y $x; OUT+=$s
    for ((i = 1; i <= $#; i++)); do
        local t=${!i} l
        ((l = (w - 2 - ${#t}) / 2))
        printf -v s '%*s%s%*s' $l '' "$t" $((w - 2 - ${#t} - l)) ''
        ((COLOURS)) && s=" $s " || s="|$s|"
        at $((y + i)) $x; OUT+=$s
    done
    if ((COLOURS)); then printf -v s '%*s' $w ''; else printf -v s '+%*s+' $((w - 2)) ''; s=${s// /-}; fi
    at $((y + $# + 1)) $x; OUT+=$s
}

prompt() {
    case $PROMPT in
        win) box 'You win!' '' 'space - keep going   n - new' ;;
        over) box 'Game over!' '' 'n - try again   q - quit' ;;
        new) box 'Start a new game?' '' 'y - yes   n - no' ;;
    esac
}

flush() { printf '%b' "$OUT\e[0m"; OUT=''; }

redraw() { # the whole screen
    layout
    OUT='\e[0m\e[H\e[2J'
    if ((SMALL)); then
        OUT+="The terminal should be at least 42x$((BH + 5)), it is ${COLS}x${ROWS}"
        flush
        return
    fi
    header; ground; tiles; prompt; footer
    flush
}

pause() { # pause SECONDS: unless keys are waiting
    read -t 0 <&0 && return
    snore $1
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

slide() { # the tiles of the last move on their way, then where they stopped
    local -i f k i ys yd xs xd
    if ((ANIMATE && COLOURS)) && ! read -t 0 <&0; then
        for ((f = 1; f < 4; f++)); do
            ground
            for ((k = 0; k < ${#FROM[@]}; k++)); do
                cell_y ${FROM[k]}; ys=CY; cell_x ${FROM[k]}; xs=CX
                cell_y ${TO[k]}; yd=CY; cell_x ${TO[k]}; xd=CX
                tile ${VAL[k]} $((ys + (yd - ys) * f / 4)) $((xs + (xd - xs) * f / 4))
            done
            flush
            snore 0.025
        done
    fi
    ground; tiles $NEW; header
    flush
    ((NEW >= 0)) && {
        ((ANIMATE)) && pause 0.05
        cell_y $NEW; cell_x $NEW; tile ${B[NEW]} $CY $CX
    }
    ((OVER)) && { PROMPT=over; save_best; }
    ((WON && !KEEP && !OVER)) && PROMPT=win
    prompt
    flush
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

read_key() { # KEY: up down left right new quit keep yes no esc, or '' for another key
    local k k2 seq=''
    KEY=''
    key_within 300 || return 1
    IFS= read -rsn1 -d '' k || { (($? > 128)) && return 1; exit 0; } # (no terminal left: the end)
    if [[ $k == $'\e' ]]; then
        KEY=esc
        IFS= read -rsn1 -d '' -t 0.05 k2 || return 0
        [[ $k2 == [[O] ]] || return 0
        while IFS= read -rsn1 -d '' -t 0.05 k2; do
            seq+=$k2
            [[ $k2 == [A-Za-z~] ]] && break
        done
        case $seq in
            *A) KEY=up ;;
            *B) KEY=down ;;
            *C) KEY=right ;;
            *D) KEY=left ;;
            *) KEY='' ;;
        esac
        return 0
    fi
    case $k in
        w|W|k|K|8) KEY=up ;;
        s|S|j|J|2) KEY=down ;;
        a|A|h|H|4) KEY=left ;;
        d|D|l|L|6) KEY=right ;;
        n|N|r|R) KEY=new ;;
        y|Y) KEY=yes ;;
        q|Q) KEY=quit ;;
        ' '|$'\n'|$'\r'|c|C) KEY=keep ;;
    esac
    return 0
}

save_best() {
    [[ $TEST == 1 ]] && return
    local old=''
    [[ -r $BEST_FILE ]] && read -r old < "$BEST_FILE"
    [[ $old =~ ^[0-9]{1,9}$ ]] || old=0
    ((BEST > 10#$old)) && echo $BEST 2>/dev/null > "$BEST_FILE"
    return 0
}

load_best() {
    local s=''
    [[ -r $BEST_FILE ]] && read -r s < "$BEST_FILE"
    [[ $s =~ ^[0-9]{1,9}$ ]] && BEST=10#$s
}

declare -A DIR=([up]=0 [right]=1 [down]=2 [left]=3)

game() {
    local last=''
    new_game
    redraw
    while :; do
        if ((RESIZED)); then
            RESIZED=0
            redraw
        fi
        read_key || continue
        [[ $KEY == esc && $last == esc ]] && exit 0
        last=$KEY
        ((SMALL)) && { [[ $KEY == quit ]] && exit 0; continue; }
        case $PROMPT/$KEY in
            */quit) exit 0 ;;
            new/yes) PROMPT=''; save_best; new_game; redraw ;;
            new/new) PROMPT=''; redraw ;;
            new/*) ;;
            win/keep) PROMPT=''; KEEP=1; redraw ;;
            */new)
                if [[ -z $PROMPT ]] && ((SCORE)); then
                    PROMPT=new
                    prompt; flush
                else
                    PROMPT=''; save_best; new_game; redraw
                fi ;;
            over/keep) PROMPT=''; save_best; new_game; redraw ;;
            /up|/down|/left|/right)
                play ${DIR[$KEY]} || continue
                after_move
                slide ;;
        esac
    done
}

# ---------------------------------------------------------------------- tests
dump() { # the state: a line \037 SCORE GAINED MOVED WON KEEP OVER NEW, then the board
    local -i r c
    local s
    printf '\037 %d %d %d %d %d %d %d\n' $SCORE $GAINED $MOVED $WON $KEEP $OVER $NEW
    for ((r = 0; r < SIZE; r++)); do
        s=''
        for ((c = 0; c < SIZE; c++)); do s+=" ${B[r * SIZE + c]}"; done
        echo "${s:1}"
    done
}

test_game() {
    local k
    new_game; MOVED=0 NEW=-1; dump
    while IFS= read -r -n1 -d '' k; do
        case $k in
            U) MOVED=0; play 0 && after_move ;;
            R) MOVED=0; play 1 && after_move ;;
            D) MOVED=0; play 2 && after_move ;;
            L) MOVED=0; play 3 && after_move ;;
            N) new_game; MOVED=0 ;;
            K) terminated && ((WON && !OVER)) && KEEP=1; MOVED=0 ;;
            *) continue ;;
        esac
        ((MOVED)) || NEW=-1 GAINED=0
        dump
    done
}

# ---------------------------------------------------------------------- terminal
hide_cursor() { printf '\e[?25l'; }
show_cursor() { printf '\e[?25h'; }

on_suspend() {
    printf '\e[0m\e[%d;1H\r\n' $ROWS
    show_cursor
    stty $stty_g
    trap - TSTP
    kill -TSTP $$
}

on_resume() { # (IFS may be read's empty one: a trap runs inside it)
    local IFS=$' \t\n'
    stty -echo -icanon -iexten
    hide_cursor
    # the loop draws the screen again: this trap comes while bash's timed read (a sleep) waits, and a read or
    # a $(...) here would make that read wait for ever, or make bash drop the rest of the trap
    RESIZED=1
    trap on_suspend TSTP
}

at_exit() {
    save_best
    printf '\e[0m\e[%d;1H\r\n' $ROWS
    show_cursor
    stty $stty_g
}

main() {
    lines
    if ((SEED >= 0)); then
        ((RNG = SEED & 0x7fffffff))
    else
        ((RNG = (RANDOM << 16 ^ RANDOM << 8 ^ RANDOM ^ $$) & 0x7fffffff))
    fi
    if [[ $TEST == 1 ]]; then
        test_game
        return
    fi
    ((BASH_VERSINFO[0] >= 4)) || { echo "bash 4 or newer is needed"; exit 1; }
    [[ -t 0 && -t 1 ]] || { echo "2048 needs a terminal"; exit 1; }
    colours
    layout
    ((SMALL)) && {
        echo "Terminal should be at least 42x$((BH + 5)), current size is ${COLS}x${ROWS}"
        exit 1
    }
    load_best
    stty_g=$(stty -g)
    trap at_exit EXIT
    trap exit TERM INT
    trap on_suspend TSTP
    trap on_resume CONT
    trap 'RESIZED=1' WINCH
    stty -echo -icanon -iexten
    hide_cursor
    game
}

main
