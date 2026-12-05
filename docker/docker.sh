#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev

# DOCKER (DIG - Docker Game) written in pure bash
#
# The original, "DIG - Docker Game v01.7 by LAS & Co Inc.", is a Sokoban in DECUS C for Soviet
# PDP-11 clones under RT-11 (DOCKER.SAV with DOCKER.DAT, its 54 mazes, DOCKER.HLP and the players'
# list DOCKER.REC). This version follows the program routine by routine; the mazes and the help
# are the original's files, read as they are (tools/fetch.sh takes them from a disk image).
#
# You push the boxes [] onto the places :: - one box at a time, never pulled. A maze done, the
# next one; each player's maze is kept in the players' list. The original's ways are kept: a box
# on its place looks like any other (the count of boxes left is on the bottom line), the players'
# list comes back in the other order every time it is written, a key at the menu begins the maze
# from the start.
#
# Keys: at the menu E - exit (the list is written), H - help, another key - the maze; in the maze
# the arrows (and, not in the original, HJKL) move, E - back to the menu. Ctrl-Z suspends.

set -u
export LC_ALL=C # strings are bytes: the UTF-8 here is printed as it is

usage() {
    echo "usage: $0 [-d dir] [-r file] [-h] [name]"
    echo "  -d dir   where DOCKER.DAT and DOCKER.HLP are (by default the script's folder, then its tools/)"
    echo "  -r file  the players' list (by default ~/.docker-game.rec)"
    echo "  name     the player (asked for when not given, as the original did)"
    echo "keys: at the menu E - exit, H - help, another - play; in the maze arrows or HJKL, E - menu"
    exit 0
}

HERE=$(cd "$(dirname "$0")" && pwd)
DIR='' REC=${HOME:-.}/.docker-game.rec
while getopts ":d:r:h" opt; do
    case $opt in
        d) DIR=$OPTARG ;;
        r) REC=$OPTARG ;;
        *) usage ;;
    esac
done
shift $((OPTIND - 1))
if [[ -z $DIR ]]; then
    DIR=$HERE
    [[ -f $DIR/DOCKER.DAT ]] || DIR=$HERE/tools
fi

# ---------------------------------------------------------------------- the screen
OUT=''
CYR='ЮАБЦДЕФГХИЙКЛМНОПЯРСТУЖВЬЫЗШЭЩЧ' # KOI-7: codes 140-176 after SO, as UTF-8
CYR_SMALL='юабцдефгхийклмнопярстужвьызшэщч'
STATE=''                   # what is on the screen: name, menu, maze, help, players
DOCKER_GLYPH=$'\xd0\xaf'R   # SO q SI R: Я R
WALL=$'\xe2\x96\x88\xe2\x96\x88' # DEL DEL

flush() { printf '%s' "$OUT"; OUT=''; }
at() { OUT+=$'\e['"$(($1 + 1));$(($2 + 1))H"; } # ESC Y row column, 0-based
clear_screen() { OUT+=$'\e[H\e[2J'; }
bell() { OUT+=$'\a'; }

koi7() { # koi7 TEXT: TEXT_OUT - the bytes as the terminal showed them, SO/SI kept in SO_STATE
    local s=$1 c
    local -i i n
    TEXT_OUT=''
    for ((i = 0; i < ${#s}; i++)); do
        c=${s:i:1}
        printf -v n '%d' "'$c"
        if ((n == 14)); then SO_STATE=1
        elif ((n == 15)); then SO_STATE=0
        elif ((n == 127)); then ((SO_STATE)) && TEXT_OUT+=$'\xd0\xaa' || TEXT_OUT+=$'\xe2\x96\x88'
        elif ((SO_STATE && n >= 96 && n < 127)); then TEXT_OUT+=${CYR:(n - 96) * 2:2}
        elif ((SO_STATE && n >= 64 && n < 96)); then
            if ((n == 95)); then TEXT_OUT+=$'\xd1\x8a'; else TEXT_OUT+=${CYR_SMALL:(n - 64) * 2:2}; fi
        elif ((n >= 32 || n == 9 || n == 10 || n == 7)); then TEXT_OUT+=$c
        fi
    done
}
declare -i SO_STATE=0

# ---------------------------------------------------------------------- the files
declare -a P_NAME=()
declare -ia P_LEVEL=() # the players' list, its head first
declare -i PLAYER=-1
declare -a MAZE_FIRST=() MAZE_LAST=() MAZE_ROWS=() # the mazes of DOCKER.DAT, as fscanf and fgets read them
declare -i MAZES=0

read_mazes() { # the file read once; the original read it on as it went
    local line
    local -a rows=()
    local -i n=0 inmaze=0 first last k
    while IFS= read -r line || [[ -n $line ]]; do
        line=${line%$'\r'}
        if ((inmaze)); then
            rows+=("$line")
            if ((${#rows[@]} == last - first + 1)); then
                MAZE_FIRST[n]=$first MAZE_LAST[n]=$last
                MAZE_ROWS[n]=$(printf '%s\n' "${rows[@]}")
                ((n++)); inmaze=0 rows=()
            fi
            continue
        fi
        [[ $line =~ ^S\ *([0-9]+)\ +([0-9]+) ]] || break # not 'S': no more mazes
        first=10#${BASH_REMATCH[1]} last=10#${BASH_REMATCH[2]}
        ((last >= first)) || break
        inmaze=1
    done < "$DIR/DOCKER.DAT"
    MAZES=n
}

read_players() { # fscanf "%s%d" until "<"; each node goes to the head
    local -a w=()
    local name level
    P_NAME=() P_LEVEL=()
    if [[ ! -r $REC ]]; then
        [[ -r $DIR/DOCKER.REC ]] || return 0 # (the original stopped: No data file on volume)
        read -d '' -ra w < "$DIR/DOCKER.REC"   # the disk's players, the first time
    else
        read -d '' -ra w < "$REC"
    fi
    local -i i=0
    while ((i + 1 < ${#w[@]})) && [[ ${w[i]%$'\r'} != '<'* ]]; do
        name=${w[i]%$'\r'} level=${w[i + 1]%$'\r'}
        [[ $level =~ ^[0-9]+$ ]] || break
        P_NAME=("$name" "${P_NAME[@]}") P_LEVEL=("$((10#$level))" "${P_LEVEL[@]}")
        ((i += 2))
    done
}

write_players() { # "%s %2d" for each, then "<"
    local -i i
    ((PLAYER >= 0)) || return 0
    P_LEVEL[PLAYER]=$LEVEL
    {
        for ((i = 0; i < ${#P_NAME[@]}; i++)); do printf '%s %2d\n' "${P_NAME[i]}" "${P_LEVEL[i]}"; done
        printf '<\n'
    } > "$REC" 2>/dev/null || { printf "Can't write records list (%s)\n" "$REC" >&2; exit 1; }
}

# ---------------------------------------------------------------------- the game
declare -a ORIG=() WORK=() # the maze's rows as read, and as played; by screen row
declare -i FIRST=0 LAST=0 LEVEL=0 SKIP=0 OFFSET=0 BOXES=0 SX=0 SY=0 X=0 Y=0 DX=0 DY=0 NOMORE=0

next_maze() { # the next maze of the file: LEVEL + 1; at the end, no more mazes
    local -a rows
    local -i r c w=0 k
    local row
    ((LEVEL++))
    if ((LEVEL > MAZES)); then NOMORE=1; finish; fi
    k=LEVEL-1
    FIRST=MAZE_FIRST[k] LAST=MAZE_LAST[k]
    mapfile -t rows <<< "${MAZE_ROWS[k]}"
    for ((r = FIRST; r <= LAST; r++)); do
        row=${rows[r - FIRST]:0:38}                      # fgets of 40, the newline kept
        for ((c = 0; c < ${#row}; c++)); do
            [[ ${row:c:1} == I ]] && SX=c SY=r && row=${row:0:c}' '${row:c+1}
        done
        ORIG[r]=$row
        ((${#row} + 1 > w)) && w=${#row}+1
    done
    ((OFFSET = (40 - w) / 2))
}

cell() { # cell COLUMN ROW CHAR: drawn at ESC Y ROW, 2 * COLUMN + OFFSET, as the original drew it
    at $2 $((2 * $1 + OFFSET))
    case $3 in
        ' ') OUT+='  ' ;;
        '#') OUT+='[]' ;;
        :) OUT+='::' ;;
        I) OUT+=$DOCKER_GLYPH ;;
        *) OUT+=$WALL ;;
    esac
}

status() {
    local s
    printf -v s '  Player : %s ; Level : %d ; Boxes : %3d' "${P_NAME[PLAYER]}" $LEVEL $BOXES
    at 23 $OFFSET; OUT+=$s
}

draw_maze() { # COUNT=1: the boxes counted, as at the start of a maze
    local -i r c
    local row ch
    clear_screen
    ((${1:-0})) && BOXES=0
    for ((r = FIRST; r <= LAST; r++)); do
        row=${WORK[r]}
        for ((c = 0; c < ${#row}; c++)); do
            ch=${row:c:1}
            [[ $ch == ' ' ]] || cell $c $r "$ch"
            [[ $ch == '#' ]] && ((${1:-0})) && ((BOXES++))
        done
    done
    cell $X $Y I
    status
}

work_at() { # W: the maze's character as played, '\n' past a row's end
    local row=${WORK[$2]-}
    W=$'\n'
    (($1 >= 0 && $1 < ${#row})) && W=${row:$1:1}
    return 0
}
orig_at() { # O: the character as the maze began, a box's start as floor
    local row=${ORIG[$2]-}
    O=' '
    (($1 >= 0 && $1 < ${#row})) && O=${row:$1:1}
    [[ $O == '#' ]] && O=' '
    return 0
}
set_work() { local row=${WORK[$2]-}; WORK[$2]=${row:0:$1}$3${row:$1+1}; }

step() { # the docker's cell as the maze had it, the docker one further
    orig_at $X $Y; cell $X $Y "$O"
    ((X += DX, Y += DY))
    cell $X $Y I
}

move() { # move DX DY: a step, or a box pushed
    DX=$1 DY=$2
    work_at $((X + DX)) $((Y + DY))
    case $W in
        ' '|:) step ;;
        '#')
            work_at $((X + 2 * DX)) $((Y + 2 * DY))
            case $W in
                ' ') ;;
                :) ((BOXES--)) ;;
                *) bell; return ;;
            esac
            step
            orig_at $X $Y
            set_work $X $Y "$O"
            [[ $O == : ]] && ((BOXES++))
            cell $((X + DX)) $((Y + DY)) '#'
            set_work $((X + DX)) $((Y + DY)) '#'
            status ;;
        *) bell ;;
    esac
}

menu() {
    STATE=menu
    P_LEVEL[PLAYER]=$LEVEL
    clear_screen
    OUT+=$'DIG - Docker Game v01.7 by LAS & Co Inc.\n\nControl keys :\n\t\'E\' - Exit game\n\t\'H\' - Help\n\tAnother - game'
}

play() { # the maze from its start
    local -i r
    for ((r = FIRST; r <= LAST; r++)); do WORK[r]=${ORIG[r]}; done
    X=SX Y=SY
    STATE=maze
    draw_maze 1
}

help_screen() {
    local line
    STATE=help
    clear_screen
    if [[ ! -r $DIR/DOCKER.HLP ]]; then
        OUT+=$'\nNo help file (DOCKER.HLP)\n'
    else
        SO_STATE=0
        while IFS= read -r line || [[ -n $line ]]; do
            koi7 "${line%$'\r'}"
            OUT+=$TEXT_OUT$'\n'
        done < "$DIR/DOCKER.HLP"
    fi
    koi7 $'\x0fPress any key to continue ...'
    OUT+=$TEXT_OUT
}

players_screen() {
    local s
    local -i i
    STATE=players
    printf -v s '\e[H\e[2JMy players :\n\t| %12s | Maze |\n\n' 'Name      '
    OUT+=$s
    for ((i = 0; i < ${#P_NAME[@]}; i++)); do
        printf -v s '\t| %12s | %4d |\n' "${P_NAME[i]}" "${P_LEVEL[i]}"
        OUT+=$s
    done
}

redraw() { # after fg or a resize: the screen as it was
    local IFS=$' \t\n'
    case $STATE in
        menu) menu ;;
        maze) draw_maze ;;
        help) help_screen ;;
        players) players_screen ;;
    esac
    flush
}

finish() { # the menu's E, or no more mazes: the screen cleared, the list written
    OUT+=$'\e[H\e[2J'
    ((NOMORE)) && OUT+=$'No more mazes ...\n'
    flush
    write_players
    PLAYER=-1
    exit 0
}

# ---------------------------------------------------------------------- the keyboard
getkey() { # K: a key as the program read it; in the maze (with an argument) an arrow of today comes as the
    local k2 k3 # VT52's ESC A-D; at the menu Esc is a key of its own, as there. Return (CR) is no key:
    K=$'\r'    # the C library's getchar() let it go by (bash's read may make it a new line)
    while [[ $K == [$'\r\n'] ]]; do IFS= read -rsn1 -d '' K || exit 0; done   # (no terminal left: the end)
    if [[ $K == $'\e' && -n ${1:-} ]]; then
        IFS= read -rsn1 -d '' -t 0.05 k2 || return 0
        case $k2 in
            [ABCD]) K=$'\e'$k2 ;;
            '['|O)
                while IFS= read -rsn1 -d '' -t 0.05 k3; do [[ $k3 == [A-Za-z~] ]] && break; done
                K=$'\e'${k3:-} ;;
            *) K=$'\e'$k2 ;;
        esac
    fi
}

maze_loop() {
    while :; do
        getkey maze
        case $K in
            $'\eA'|[Kk]) move 0 -1 ;;
            $'\eB'|[Jj]) move 0 1 ;;
            $'\eC'|[Ll]) move 1 0 ;;
            $'\eD'|[Hh]) move -1 0 ;;
            [Ee]) flush; ((BOXES)) && return 0 ;;     # back to the menu, or (no boxes left) the next maze
            *) bell ;;
        esac
        flush
        ((BOXES)) || return 1
    done
}

game() {
    while :; do
        menu
        flush
        getkey
        case $K in
            [Ee]) finish ;;
            [Hh])
                help_screen; flush; getkey
                players_screen; flush; getkey
                continue ;;
        esac
        play
        flush
        maze_loop && continue
        next_maze
    done
}

# ---------------------------------------------------------------------- start
ask_name() { # the C runtime's prompt for the command line
    local line
    printf 'NAME: '
    IFS= read -r line || exit 0
    read -ra NAME_WORDS <<< "$line"
}

on_suspend() {
    printf '\e[0m\e[24;1H\r\n'
    stty $stty_g
    trap - TSTP
    kill -TSTP $$
}

on_resume() { # (IFS may be read's empty one: a trap runs inside it)
    local IFS=$' \t\n'
    stty -echo -icanon -iexten
    redraw
    trap on_suspend TSTP
}

at_exit() {
    write_players
    printf '\e[0m'
    stty $stty_g 2>/dev/null
}

main() {
    local answer
    local -i i
    local -a NAME_WORDS=("$@")
    [[ -t 0 && -t 1 ]] || { echo "docker needs a terminal"; exit 1; }
    local rows cols
    IFS=' ' read -r rows cols < <(stty size 2>/dev/null)
    ((${rows:-24} >= 24 && ${cols:-80} >= 80)) ||
        { echo "Terminal should be at least 80x24, current size is ${cols}x${rows}"; exit 1; }
    stty_g=$(stty -g)
    trap at_exit EXIT
    trap exit TERM INT
    ((${#NAME_WORDS[@]})) || ask_name
    ((${#NAME_WORDS[@]} == 1)) || { echo 'Illegal player name ...'; exit 1; }
    NAME=${NAME_WORDS[0]:0:11}
    [[ -r $DIR/DOCKER.DAT ]] || { echo "No mazes file : DOCKER.DAT"; echo "(sh $HERE/tools/fetch.sh fetches it)"; exit 1; }
    read_mazes
    read_players
    for ((i = 0; i < ${#P_NAME[@]}; i++)); do [[ ${P_NAME[i]} == "$NAME" ]] && PLAYER=i; done
    if ((PLAYER < 0)); then
        printf 'Create new player [Y/N] ?-'
        IFS= read -r answer || exit 0
        [[ ${answer:0:1} == [Yy] ]] || exit 0
        P_NAME=("$NAME" "${P_NAME[@]}") P_LEVEL=(1 "${P_LEVEL[@]}")
        PLAYER=0
    fi
    SKIP=P_LEVEL[PLAYER]
    ((SKIP > 0)) || SKIP=MAZES+1 # (the original counted down past 0: every maze, then no more)
    LEVEL=0
    while ((SKIP-- > 0)); do next_maze; done
    trap on_suspend TSTP
    trap on_resume CONT
    trap 'redraw' WINCH
    stty -echo -icanon -iexten
    game
}

main "$@"
