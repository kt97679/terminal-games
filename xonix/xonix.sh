#!/bin/bash

# Xonix game written in pure bash
#
# This is a reimplementation of XONIX for soviet PDP-11 clones (DVK, SM-4
# with RT-11 and a 15IE-00-013 terminal) written in 1986 by I.Yu. Nikolaev
# (NICEVT). Its source code is lost, the screen layout and the rules here
# were taken from the disassembled XONIX.SAV:
#
# The whole 80x24 screen is the field, one character per cell. You (@) move
# on the land around the sea. In the sea you leave a trail (*) behind. When
# you get back to the land, the trail and every part of the sea without
# balls become land. Balls (0) bounce around the sea and off each other. If
# a ball touches your trail, you lose an attempt and start again where the
# trail began. You also lose an attempt if you run into your own trail or
# come back to the land at the very cell where you left it. Black bugs are
# holes moving around the land: if one catches you on the land, you lose an
# attempt and start again at the top. Time (61 seconds) runs only while you
# are on the land; when it runs out, one more bug comes out (3 at most, after
# that you lose an attempt). Fill 1000 cells of the sea to get to the next level,
# with one more ball and one more attempt. Every filled cell is a point.
#
# The original had no timer: the game ran as fast as the terminal line could
# take its output, so it was slower with more balls, and the land filled up
# slowly from top to bottom after every trip. This is emulated here for a
# line of 4800 baud; -b sets another line speed (9600 makes everything twice
# as fast). The original counted time in cycles (a unit every 9 of them, 1.2
# to 1.6 units a second at 4800 baud), here time is counted in seconds, as the
# game is remembered.
#
# The terminal showed the land (character 127) as a solid block, here it is
# reverse video. On the 15IE-00-013 the player ($) looked like a small star
# and the balls were small letters o, -o shows them like that.
#
# Keys: 8 4 6 5 (keypad cross), cursor keys, w a s d or k h j l - move,
# space - stop, p - pause, ctrl-l - back to the title, q or 2 escapes - quit.
# On the title: ctrl-o (or enter) - start, ctrl-l or q - quit.
#
# This program is free software. It comes without any warranty, to the extent
# permitted by applicable law. You can redistribute it and/or modify it under
# the terms of the Do What The Fuck You Want To Public License, Version 2, as
# published by Sam Hocevar. See http://www.wtfpl.net/ for more details.

set -u

usage() {
    echo "usage: $0 [-a] [-o] [-b baud] [-h]"
    echo "  -a       plain ascii: land is # instead of reverse video"
    echo "  -o       original characters of the 15IE-00-013 terminal: player is a star, balls are o"
    echo "  -b baud  speed of the emulated terminal line, 4800 by default"
    echo "keys: 8 4 6 5 or cursor keys - move, space - stop, p - pause, ctrl-l - title, q - quit"
    echo "on the title: ctrl-o or enter - start"
    exit 0
}

use_ascii=false
use_original=false
declare -i BAUD=4800
while getopts ":aob:h" opt; do
    case $opt in
        a) use_ascii=true ;;
        o) use_original=true ;;
        b) [[ $OPTARG =~ ^[0-9]+$ ]] && ((OPTARG >= 300 && OPTARG <= 1000000)) || usage
           BAUD=$OPTARG ;;
        *) usage ;;
    esac
done

declare -i W=80 H=23        # size of the field (screen rows 1-23, row 24 is the status line)
declare -i TARGET=1000      # cells to fill to complete the level (of 1406 cells of the sea)
declare -i TIME=61          # seconds for every black bug, counted only while the player is on the land
declare -i MAXEATERS=3      # black bugs (eaters in the code) at most
declare -i MAXBALLS=12
declare -i SEA=0 LAND=1 TRAIL=2 OUT=3          # field cell values (OUT is outside of the screen)
declare -i NONE=0 FILLED=1 DIED=2 TIMEOUT=3 RESET=4 # events of the game cycle
declare -i CHAR_US=$((10000000 / BAUD))        # time to send one character (10 bits) to the terminal
declare -i CPU_US=1500                         # time the PDP-11 spent on one cycle

# starting places (row column) of the balls, from the original
BALL_START=(17 28 3 20 12 42 5 54 19 22 15 74 11 21 3 44 15 53 10 9 15 69 10 17 4 34 19 41
    7 25 17 66 5 13 11 57 15 32 3 68 10 32 19 58 17 7 7 47 6 74 13 25 7 61 18 49 19 73 10 69 15 17 4 6)

# title of the original, W is the letter Ш of the 15IE-00-013 terminal
TITLE=(
"                     W.    W.  WWW.   W.    W. WWW. W.    W."
"                      W.  W.  W.  W.  WW.   W.  W.   W.  W."
"                       W.W.  W.    W. W.W.  W.  W.    W.W."
"                        W.   W.    W. W. W. W.  W.     W."
"                       W.W.  W.    W. W.  W.W.  W.    W.W."
"                      W.  W.  W.  W.  W.   WW.  W.   W.  W."
"                     W.    W.  WWW.   W.    W. WWW. W.    W."
)

if $use_ascii; then
    LAND_ON='' LAND_OFF='' C_LAND='#' C_TITLE='#'
else
    LAND_ON=$'\e[7m' LAND_OFF=$'\e[27m' C_LAND=' ' C_TITLE=$'\xd0\xa8' # Ш
fi
C_LAND1="${LAND_ON}${C_LAND}${LAND_OFF}" # one land cell
C_PLAYER='@' C_BALL='0' C_TRAIL='*' C_EATER=' ' C_SEA=' '
$use_original && C_PLAYER=$'\xc2\xa4' C_BALL='o' # ¤ - the way 15IE-00-013 showed $

declare -i f=()                              # field: SEA, LAND or TRAIL for every cell (index is y * W + x)
declare -i trail=()                          # trail cells, in order
declare -i bx=() by=() bdx=() bdy=() nballs=0 # balls
declare -i ex=() ey=() edx=() edy=() neaters=0 # eaters
declare -i px=0 py=0 pdx=0 pdy=0 ts=-1        # player: place, direction, cell where the trail began (-1 on the land)
declare -i level=1 attempts=0 score=0 game=0 best=0 played=0
declare -i timer=0 tclock=0 phase=1 evb=0 event=0 bytes=0 paused=0
declare -i bpos=$((RANDOM % 32))             # next place in BALL_START
screen=first # first, title or game: which screen to redraw after ctrl-z and fg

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

# the game runs in cycles, the length of a cycle is the time the original
# would need to send its output to the terminal. wait_tick sleeps until the
# end of the current cycle, so time spent on processing is not added to it.
declare -i next_tick=0
tick_reset() {
    next_tick=0
}

wait_tick() {
    # Arguments: 1 - cycle length in microseconds
    local -i now d=$1
    local t
    [[ -n "${EPOCHREALTIME:-}" ]] && {
        now=${EPOCHREALTIME/[.,]/}
        ((next_tick == 0 || now - next_tick > 500000)) && next_tick=now
        ((next_tick += $1, d = next_tick - now))
    }
    ((d > 0)) && {
        printf -v t "%d.%06d" $((d / 1000000)) $((d % 1000000))
        snore $t
    }
}

# wait for the time the original needed to send the characters counted in bytes
pace() {
    flush_screen
    wait_tick $((bytes * CHAR_US + CPU_US))
    bytes=0
}

# screen_buffer is variable, that accumulates all screen changes
# this variable is printed once per game cycle
screen_buffer=''
puts() {
    screen_buffer+=${1}
}

flush_screen() {
    printf '%s' "$screen_buffer"
    screen_buffer=""
}

# print string at field location (x, y), (0, 0) is upper left corner of the screen
xyprint() {
    puts $'\e['"$(($2 + 1));$(($1 + 1))H${3}"
}

hide_cursor() {
    printf '\e[?25l'
}

show_cursor() {
    printf '\e[?25h'
}

beep() {
    puts $'\a'
    ((bytes++))
}

# draws one row of the field (without balls, eaters and player)
draw_row() {
    # Arguments: 1 - row
    local -i x c inl=0 n=$(($1 * W))
    local s=''
    for ((x = 0; x < W; x++, n++)) {
        c=f[n]
        if ((c == LAND)); then
            ((inl)) || s+=$LAND_ON
            s+=$C_LAND
            inl=1
        else
            ((inl)) && s+=$LAND_OFF
            inl=0
            if ((c == TRAIL)); then s+=$C_TRAIL; else s+=$C_SEA; fi
        fi
    }
    ((inl)) && s+=$LAND_OFF
    xyprint 0 $1 "$s"
}

# draws balls, eaters and player that are on the row (all of them without argument)
draw_objects() {
    # Arguments: 1 - row (optional)
    local -i i all=$((!$#)) row=${1:-0}
    for ((i = 0; i < nballs; i++)) {
        ((all || by[i] == row)) && xyprint ${bx[i]} ${by[i]} "$C_BALL"
    }
    for ((i = 0; i < neaters; i++)) {
        ((all || ey[i] == row)) && xyprint ${ex[i]} ${ey[i]} "$C_EATER"
    }
    ((all || py == row)) && xyprint $px $py "$C_PLAYER"
}

redraw_row() {
    # Arguments: 1 - row
    draw_row $1
    draw_objects $1
}

# status line, labels and values are where the original had them
draw_labels() {
    puts $'\e[24;1HResult:\e[24;30HG a m e:\e[24;51HAttempts:\e[24;70HTime:'
    ((bytes += 50))
}

show_result() {
    puts $'\e[24;13H'"$score"
    ((bytes += 4 + ${#score}))
}

show_game() {
    puts $'\e[24;41H'"$game"
    ((bytes += 4 + ${#game}))
}

show_attempts() {
    local s
    printf -v s "%-3d" $attempts
    puts $'\e[24;66H'"$s"
    ((bytes += 5))
}

show_time() {
    # Arguments: 1 - value (timer by default)
    local -i t=${1:-$timer}
    puts $'\e[24;77H'"$t"$'\e[K'
    ((bytes += 6 + ${#t}))
}

show_status() {
    draw_labels
    show_result
    show_game
    show_attempts
    show_time
}

draw_game() {
    local -i y
    puts $'\e[m\e[2J'
    for ((y = 0; y < H; y++)) {
        draw_row $y
    }
    draw_objects
    show_status
    ((paused)) && puts $'\e[13;33HPause - P  '
}

draw_first() {
    puts $'\e[m\e[2J\e[2;19H  P r e s s   a n y   k e y'
}

draw_title() {
    local -i i
    puts $'\e[m\e[2J\e[22;1HReset game - FF\e[23;1HStart - Ctrl-O\e[21;63HNEW-YORK 1986'
    for ((i = 0; i < ${#TITLE[@]}; i++)) {
        puts $'\e['"$((i + 9));1H${TITLE[i]//W/$C_TITLE}"
    }
    ((played)) && puts $'\e[2;1HYour rezult:  '"$score"$'\e[2;57HBest rezult:  '"$best"
}

cell() {
    # Arguments: 1 - x, 2 - y; sets c to the value of the cell
    if (($1 < 0 || $1 >= W || $2 < 0 || $2 >= H)); then
        c=OUT
    else
        c=$((f[$2 * W + $1]))
    fi
}

ball_at() {
    # Arguments: 1 - x, 2 - y; succeeds if there is a ball at this place
    local -i i
    for ((i = 0; i < nballs; i++)) {
        ((bx[i] == $1 && by[i] == $2)) && return 0
    }
    return 1
}

eater_at() {
    # Arguments: 1 - x, 2 - y; succeeds if there is an eater at this place
    local -i i
    for ((i = 0; i < neaters; i++)) {
        ((ex[i] == $1 && ey[i] == $2)) && return 0
    }
    return 1
}

add_eater() {
    # new eater comes out at the bottom in the middle and goes up
    local -i i dx=1
    ((neaters >= MAXEATERS)) && return
    ((RANDOM % 2)) && dx=-1
    for ((i = 0; i < neaters; i++)) { # if one is still there, the new one goes the other way
        ((ex[i] == W / 2 - 1 && ey[i] == H - 1)) && dx=-edx[i]
    }
    ((ex[neaters] = W / 2 - 1, ey[neaters] = H - 1, edx[neaters] = dx, edy[neaters] = -1))
    xyprint $((W / 2 - 1)) $((H - 1)) "$C_EATER"
    ((neaters++, bytes += 5))
}

start_level() {
    local -i x y i
    f=()
    for ((y = 0; y < H; y++)) {
        for ((x = 0; x < W; x++)) {
            if ((y < 2 || y > 20 || x < 3 || x > 76)); then f[y * W + x]=LAND; else f[y * W + x]=SEA; fi
        }
    }
    for ((i = 0; i < nballs; i++)) {
        ((by[i] = BALL_START[bpos * 2], bx[i] = BALL_START[bpos * 2 + 1], bpos = (bpos + 1) % 32))
        ((bdx[i] = RANDOM % 2 ? 1 : -1, bdy[i] = RANDOM % 2 ? 1 : -1))
    }
    neaters=0
    trail=()
    ((px = W / 2, py = 0, pdx = pdy = 0, ts = -1, game = 0, timer = TIME, tclock = 0, evb = 0))
    # the original drew the field row by row as fast as the line allowed
    puts $'\e[m\e[2J'
    for ((y = 0; y < H; y++)) {
        draw_row $y
        ((bytes += W))
        pace
    }
    add_eater
    draw_objects
    show_status
    if ((level > 1)); then
        puts $'\e[13;33HPrize  game'
        ((bytes += 2000)) # the original sent 2000 NUL characters to wait
        pace
        redraw_row 12
    fi
    pace
}

new_game() {
    ((level = 1, attempts = 9, score = 0, nballs = 3, played = 1))
    start_level
}

next_level() {
    ((level++, attempts++))
    ((nballs < MAXBALLS)) && ((nballs++))
    start_level
}

# a ball touched the trail (or the player ran into it): the trail is gone,
# the player starts again where the trail began
sea_death() {
    local -i n
    beep
    for n in ${trail[@]+"${trail[@]}"}; do
        f[n]=SEA
        xyprint $((n % W)) $((n / W)) "$C_SEA"
        ((bytes += 5))
    done
    trail=()
    ((ts >= 0)) && ((px = ts % W, py = ts / W))
    xyprint $px $py "$C_PLAYER"
    ((pdx = pdy = 0, ts = -1, bytes += 5, event = DIED))
}

# an eater got the player (or the time ran out with all eaters out):
# the player starts again at the top
eaten() {
    beep
    xyprint $px $py "$C_LAND1" # the original left a letter S here
    ((px = W / 2, py = 0, pdx = pdy = 0))
    xyprint $px $py "$C_PLAYER"
    ((bytes += 10, event = DIED))
}

capture() {
#
#   player got back to the land: trail becomes land, then all the sea that
#   can't be reached by balls becomes land too. The original showed the
#   new land going down the screen row by row, as it went through the field
#   moving the cursor over the cells that did not change.
#
    local -i i p x y n x0 cnt=0 changed sp=0
    local -i mark=() stack=()
    local s
    ((pdx = pdy = 0))
    for ((i = 0; i < nballs; i++)) {
        stack[sp++]=by[i]*W+bx[i]
    }
    while ((sp > 0)); do
        ((p = stack[--sp]))
        ((mark[p] || f[p] != SEA)) && continue
        mark[p]=1
        ((f[p - 1] == SEA && !mark[p - 1])) && stack[sp++]=p-1
        ((f[p + 1] == SEA && !mark[p + 1])) && stack[sp++]=p+1
        ((f[p - W] == SEA && !mark[p - W])) && stack[sp++]=p-W
        ((f[p + W] == SEA && !mark[p + W])) && stack[sp++]=p+W
    done
    for ((y = 2; y <= 20; y++)) {
        changed=0
        x0=-1
        for ((x = 0; x <= W; x++)) {
            ((n = y * W + x))
            if ((x < W && (f[n] == TRAIL || (f[n] == SEA && !mark[n])))); then
                f[n]=LAND
                ((changed++, x0 < 0)) && x0=x
            elif ((x0 >= 0)); then # draw the run of new land
                printf -v s "%*s" $((x - x0)) ''
                xyprint $x0 $y "${LAND_ON}${s// /$C_LAND}${LAND_OFF}"
                x0=-1
            fi
        }
        ((cnt += changed, bytes += 2 * W - changed))
        pace
    }
    trail=()
    ((score += cnt, game += cnt, event = FILLED))
    show_result
    show_game
}

move_player() {
    local -i nx=px ny=py n c
    ((pdx == 0 && pdy == 0)) && return
    if ((pdy)); then ((ny += pdy)); else ((nx += pdx)); fi
    cell $nx $ny
    ((n = ny * W + nx))
    if ((ts >= 0)); then # in the sea
        if ((c == SEA)); then
            ball_at $nx $ny && {
                sea_death
                return
            }
            f[n]=TRAIL
            trail+=($n)
            step "$C_TRAIL"
        elif ((c == TRAIL)); then
            sea_death
            return
        else # back on the land
            step "$C_TRAIL"
            ((n == ts)) && { # at the same place where the trip began
                sea_death
                return
            }
            ts=-1
            capture
            eater_at $px $py && eaten
        fi
    else # on the land
        if ((c == SEA)); then
            ball_at $nx $ny && {
                sea_death
                return
            }
            ((ts = py * W + px))
            f[n]=TRAIL
            trail+=($n)
            step "$C_LAND1"
        elif ((c == LAND)); then
            eater_at $nx $ny && {
                eaten
                return
            }
            step "$C_LAND1"
        else
            ((pdx = pdy = 0)) # edge of the screen
        fi
    fi
}

step() {
    # Arguments: 1 - what is left in the cell; uses nx and ny of move_player
    xyprint $px $py "$1"
    ((px = nx, py = ny, bytes += 10))
    xyprint $px $py "$C_PLAYER"
}

move_balls() {
#
#   balls move diagonally. A ball looks at the cells next to it in its
#   direction: it bounces off land and other balls, and if one of them is
#   the trail, the player loses an attempt. A ball that bounced waits.
#
    local -i i x y dx dy b nx ny c
    for ((i = 0; i < nballs; i++)) {
        ((x = bx[i], y = by[i], dx = bdx[i], dy = bdy[i], b = 0, nx = x + dx, ny = y + dy))
        if ball_at $x $ny; then
            ((b = 1, dy = -dy))
        else
            cell $x $ny
            ((c == TRAIL)) && {
                sea_death
                return
            }
            ((c != SEA)) && ((b = 1, dy = -dy))
        fi
        if ball_at $nx $y; then
            ((b = 1, dx = -dx))
        else
            cell $nx $y
            ((c == TRAIL)) && {
                sea_death
                return
            }
            ((c != SEA)) && ((b = 1, dx = -dx))
        fi
        if ball_at $nx $ny; then
            ((b)) || ((b = 1, dx = -dx, dy = -dy))
        else
            cell $nx $ny
            ((c == TRAIL)) && {
                sea_death
                return
            }
            ((c != SEA && !b)) && ((b = 1, dx = -dx, dy = -dy))
        fi
        ((bdx[i] = dx, bdy[i] = dy))
        ((b)) && continue
        xyprint $x $y "$C_SEA"
        ((bx[i] = nx, by[i] = ny, bytes += 10))
        xyprint $nx $ny "$C_BALL"
    }
}

move_eaters() {
#
#   eaters move diagonally on the land, like balls in the sea. If the player
#   is on the land next to an eater in its direction, the player is eaten.
#
    local -i i x y dx dy b nx ny c onland
    ((onland = f[py * W + px] != TRAIL))
    for ((i = 0; i < neaters; i++)) {
        ((x = ex[i], y = ey[i], dx = edx[i], dy = edy[i], b = 0, nx = x + dx, ny = y + dy))
        ((onland && x == px && ny == py)) && {
            eaten
            return
        }
        if eater_at $x $ny; then
            ((b = 1, dy = -dy))
        else
            cell $x $ny
            ((c != LAND)) && ((b = 1, dy = -dy))
        fi
        evb=b # an eater that bounced up or down makes them all move in the next cycle too
        ((onland && nx == px && y == py)) && {
            eaten
            return
        }
        if eater_at $nx $y; then
            ((b = 1, dx = -dx))
        else
            cell $nx $y
            ((c != LAND)) && ((b = 1, dx = -dx))
        fi
        ((onland && nx == px && ny == py)) && {
            eaten
            return
        }
        if eater_at $nx $ny; then
            ((dx = -dx))
            ((b)) || ((b = 1, dy = -dy))
        else
            cell $nx $ny
            ((c != LAND && !b)) && ((b = 1, dy = -dy))
        fi
        ((edx[i] = dx, edy[i] = dy))
        ((b)) && continue
        xyprint $x $y "$C_LAND1"
        ((ex[i] = nx, ey[i] = ny, bytes += 10))
        xyprint $nx $ny "$C_EATER"
    }
}

run_timer() {
    # Arguments: 1 - length of this cycle in microseconds
    # the 1986 program counted a unit of time every 9 cycles, the game is
    # remembered with units of about a second, so here they are seconds
    ((tclock += $1, tclock >= 1000000)) || return
    ((tclock -= 1000000))
    if ((--timer > 0)); then
        show_time
    else
        show_time 0
        timer=TIME
        beep
        show_time
        event=TIMEOUT
    fi
}

lose_attempt() {
    local -i i
    ((attempts--))
    show_attempts
    ((attempts == 0)) && return
    for ((i = 0; i < neaters; i++)) { # eaters go away, one comes out again
        xyprint ${ex[i]} ${ey[i]} "$C_LAND1"
        ((bytes += 5))
    }
    neaters=0
    add_eater
    reset_timer
}

reset_timer() {
    show_time 0
    ((timer = TIME, tclock = 0))
    beep
    show_time
}

pause() {
    local key
    paused=1
    puts $'\e[13;33HPause - P  '
    flush_screen
    while true; do
        IFS= read -r -n1 -d '' key || continue # read is interrupted by ctrl-z and fg
        case "$key" in
            p|P) break ;;
            q|Q) exit ;;
        esac
    done
    paused=0
    redraw_row 12
    tick_reset
}

read_keys() {
    # reads all pending keys
    local key
    while read -t 0 && IFS= read -r -n1 -d '' key; do
        case "$ka$kb$key" in
            "${esc_ch}"[[O]A) ((pdx = 0, pdy = -1)) ;; # cursor keys
            "${esc_ch}"[[O]B) ((pdx = 0, pdy = 1)) ;;
            "${esc_ch}"[[O]C) ((pdx = 1, pdy = 0)) ;;
            "${esc_ch}"[[O]D) ((pdx = -1, pdy = 0)) ;;
            *"${esc_ch}${esc_ch}") exit ;; # exit on 2 escapes
            *"${esc_ch}"|*"${esc_ch}"[[O]) ;; # beginning of escape sequence
            *)
                case "$key" in
                    8|w|W|k|K) ((pdx = 0, pdy = -1)) ;;
                    5|2|s|S|j|J) ((pdx = 0, pdy = 1)) ;;
                    4|a|A|h|H) ((pdx = -1, pdy = 0)) ;;
                    6|d|D|l|L) ((pdx = 1, pdy = 0)) ;;
                    " ") ((pdx = 0, pdy = 0)) ;;
                    p|P) pause ;;
                    q|Q) exit ;;
                    $'\f') event=RESET ;;
                esac
                ;;
        esac
        ka=$kb # preserve previous keys
        kb=$key
    done
}

run_game() {
    screen=game
    new_game
    while true; do
        event=NONE
        move_balls
        ((event)) || {
            if ((evb)); then
                move_eaters
            else
                ((phase = -phase))
                ((phase > 0)) && move_eaters
            fi
        }
        ((event)) || read_keys
        ((event)) || {
            ((pdy == 0 || phase < 0)) && move_player # up and down at half speed
        }
        ((event || ts >= 0)) || run_timer $((bytes * CHAR_US + CPU_US))
        if ((event == TIMEOUT)); then
            event=NONE
            if ((neaters < MAXEATERS)); then
                add_eater
                reset_timer
            else
                eaten
            fi
        fi
        if ((event == FILLED && game >= TARGET)); then
            next_level
        elif ((event == DIED)); then
            lose_attempt
            ((attempts == 0)) && {
                bytes+=1000 # the original waited a second with NUL characters
                pace
                return
            }
        elif ((event == RESET)); then
            return
        fi
        pace
    done
}

wait_key() {
    # Arguments: 1 - keys that go on (any key without it)
    local key
    while read -t 0 && IFS= read -r -n1 -d '' key; do :; done # keys pressed before the screen came
    while true; do
        until IFS= read -r -n1 -d '' key; do :; done # read is interrupted by ctrl-z and fg
        case "$key" in
            $'\f'|q|Q) exit ;;
        esac
        [[ -z "${1:-}" || "$1" == *"$key"* ]] && break # like the original, other keys do nothing
    done
    while read -t 0 && IFS= read -r -n1 -d '' key; do :; done # rest of escape sequence
}

# ctrl-z: give the terminal back to the shell in a usable state, then stop
on_suspend() {
    flush_screen
    printf '\e[m\e[24;1H'
    show_cursor
    stty $stty_g
    trap - TSTP
    kill -TSTP $$
}

# fg: set the terminal up for the game again and redraw the screen
on_resume() {
    stty -echo -icanon -iexten
    hide_cursor
    case $screen in
        first) draw_first ;;
        title) draw_title ;;
        *) draw_game ;;
    esac
    flush_screen
    tick_reset
    trap on_suspend TSTP
}

at_exit() {
    flush_screen # final screen is left as is
    printf '\e[m\e[24;1H'
    show_cursor
    stty $stty_g # let's restore terminal state
    echo
}

main() {
    local -i rows cols
    esc_ch=$'\x1b' ka='' kb=''
    read -r rows cols < <(stty size 2>/dev/null) || rows=24 cols=80
    ((rows < 24 || cols < 80)) && {
        echo "Terminal should be at least 80x24, current size is ${cols}x${rows}"
        exit 1
    }
    stty_g=$(stty -g) # let's save terminal state
    trap at_exit EXIT
    trap exit INT TERM
    trap on_suspend TSTP
    trap on_resume CONT
    stty -echo -icanon -iexten # -iexten: ctrl-o is a key, not "discard output" (BSD, macOS)
    hide_cursor
    screen=first
    draw_first
    flush_screen
    wait_key
    while true; do
        screen=title
        draw_title
        flush_screen
        wait_key $'\x0f\r\n' # ctrl-o or enter
        run_game
        ((score > best)) && best=score
    done
}

main
