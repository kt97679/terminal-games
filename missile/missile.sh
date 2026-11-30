#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev

# Missile Command game written in pure bash
#
# This is a port of the MISSIL game by Glen Hoffing (RCA Government
# Communications Systems, 1982) written in RATFOR for PDP-11 running RSX-11M
# and distributed on the DECUS RSX83a tape. Original sources are in
# ../ftp.nvg.ntnu.no/pub/mirrors/metalab.unc.edu/computer-science/history/pdp-11/rsx/decus/rsx83a/312354/msl*
#
# Original game switched lines 1-23 of the VT100 to double width, so the
# playing area is 40 columns wide, and line 24 (missiles left) is normal.
# By default every cell is drawn here with two characters. Use -w to get
# real double width lines (works in xterm).
#
# Keys: 1-9 (keypad layout) or cursor keys - start moving the gunsight,
# 5 - stop it, a / s / d - fire missile from left / middle / right base,
# q or 2 escapes - quit.
#
# Original names of variables are kept to simplify comparison with the
# RATFOR code. Please note that like in the original X coordinates are rows
# and Y coordinates are columns.

set -u

usage() {
    echo "usage: $0 [-a] [-w] [-h]"
    echo "  -a  use plain ascii instead of VT100 graphic characters"
    echo "  -w  use VT100 double width lines (xterm) instead of doubled characters"
    exit 0
}

use_ascii=false
use_dwl=false
while getopts ":awh" opt; do
    case $opt in
        a) use_ascii=true ;;
        w) use_dwl=true ;;
        *) usage ;;
    esac
done

# limits of gunsight motion
declare -i LMAR=3 RMAR=38 TMAR=3 BMAR=18
# directionals and firing codes
declare -i HALT=0 UP=1 DOWN=2 LEFT=4 RIGHT=8 UPR=9 UPL=10
declare -i DOWNR=11 DOWNL=12 LFIRE=20 MFIRE=40 RFIRE=60
# missile base locations
declare -i LMSLX=21 LMSLY=4 CMSLX=21 CMSLY=21 RMSLX=21 RMSLY=37
declare -i DW=41 # row stride of dsplay table

# All drawing is done with characters of VT100 special graphics set:
# f - degree sign (smart bomb, missile), ` - diamond, l k m j - corners,
# q - horizontal line, v w - T pointing up and down
if $use_ascii; then
    declare -A ASCII=([f]=o ['`']='#' [l]=+ [k]=+ [m]=+ [j]=+ [q]=- [v]=+ [w]=+)
    G_ON="" G_OFF=""
else
    G_ON='\e(0' G_OFF='\e(B'
fi
if $use_dwl; then
    declare -i CELLW=1
else
    declare -i CELLW=2
fi

# converts string of VT100 graphic characters to string to be printed in
# the current mode (result is in $out): with -a characters are mapped to
# ascii, without -w every cell is two characters wide, second character
# continues the line if character has a segment going to the right
cells() {
    local s=$1 c g
    local -i i
    out=""
    for ((i = 0; i < ${#s}; i++)) {
        c=${s:i:1}
        g=$c
        $use_ascii && g=${ASCII[$c]:-$c}
        if ((CELLW == 1)); then
            out+=$g
        else
            case $c in
                [lmqvw]) $use_ascii && out+="$g-" || out+="${g}q" ;;
                *) out+="$g " ;;
            esac
        fi
    }
}

cells " "; C_SPACE=$out
cells "  "; C_SPACE2=$out
cells "+"; C_GSITE=$out
cells "*"; C_BOMB=$out
cells "f"; C_SMART=$out
cells "=>"; C_AIR=$out
((CELLW == 2)) && C_AIR="==> " # looks better than "= > "
$use_ascii && C_MISSILE=o || C_MISSILE=f # missile on row 24 is single width

declare -i SITENM=(0 0 0 1 1 0 0 2 2 2 0 3 3 3 0 4 4 4 0 0 5 5 0 0 6 6 6 0 7 7 7 0 8 8 8 0 0 9 9 0 0) # 1 based
declare -i SITEY=(0 2 7 11 15 19 24 28 32 36) # 1 based
declare -i WAVTIM=(0 6 6 6 5 5 5 4 4 4 4 4 4 3 3 3 3 3 3 3 3 3 2 2 2) # 1 based
declare -i AIRWVX=(0 7 7 7 7 8 8 8 8 9 9 9 9 10 10 10 10 11 11 11 11 12 12 12 12) # 1 based
declare -i TARGY=(0 4 8 12 16 21 25 29 33 37) # 1 based
# rows 21-23 of the screen: missile bases, cities and ground
ln21=("" " " " " l k " " " " " " " " " " " " " " " " " " " " " " " " " " " " " " l k
      " " " " " " " " " " " " " " " " " " " " " " " " " " " " " " l k " " " ")
ln22=("" " " l j m k " " l w k " " l w k " " l w k " " l j m k " " l w k " " l w k
      " " l w k " " l j m k " ")
ln23=("" q v q q v q v q v q v q v q v q v q v q q v q v q v q v q v q v q v q q v q)
#
#	bomb and smart bomb database (tables with 2 indices are stored
#	column by column like in fortran, see start)
#
declare -i CIT1Y=(0 8 12 16 0 25 29 33 0  0 18 22 6 0 35 19 23 0  0 30 34 38 0 3 7 11 0)
declare -i CIT1AC=(8 8 8 8 8 8 8 8 8  18 18 18 18 18 18 18 18 18  28 28 28 28 28 28 28 28 28)
declare -i CIT1AG=(0 3 3 3 0 3 3 3 0  0 4 4 2 0 4 2 2 0  0 5 5 5 0 1 1 1 0)
declare -i DBMBY=(
25 14 17 30 16 27 20 33 24 4 27 12 4 20 37 21 31 17 14 4 29 0 0 0
25 14 17 30 16 27 10 20 37 17 21 31 20 37 4 12 27 37 4 24 29 0 0 0
25 14 17 30 16 27 10 24 4 37 8 21 37 4 20 31 17 27 37 14 20 0 0 0
25 14 17 30 16 27 29 33 14 17 37 21 4 20 37 12 8 4 4 10 20 0 0 0
25 14 17 30 16 27 29 14 37 37 8 12 20 37 4 31 27 4 24 33 10 0 0 0
)
declare -i DBMBAC=(
1 2 3 4 13 14 15 16 13 14 15 16 25 26 27 25 26 27 25 26 27 0 0 0
1 2 3 1 2 3 12 13 14 15 12 13 14 15 12 13 14 15 24 25 26 0 0 0
1 2 3 4 1 2 3 4 1 2 3 4 15 16 17 15 16 17 15 16 17 0 0 0
1 2 3 4 1 2 3 4 13 14 15 16 13 14 15 16 24 25 24 25 24 0 0 0
1 2 3 1 2 3 1 2 3 1 12 13 12 13 20 21 22 20 21 22 23 0 0 0
)
declare -i DBMBAG=(
5 4 2 4 1 2 4 5 4 1 3 1 3 3 3 2 3 2 3 2 5 0 0 0
5 4 2 4 1 2 3 4 5 2 2 3 3 3 3 1 3 4 2 4 5 0 0 0
5 4 2 4 1 2 3 4 2 4 1 2 3 3 3 3 2 3 5 3 4 0 0 0
5 4 2 4 1 2 5 5 3 2 4 2 3 3 3 1 1 1 2 3 4 0 0 0
5 4 2 4 1 2 5 3 5 4 1 1 3 3 3 3 3 1 4 5 3 0 0 0
)
declare -i DSMBY=(0 3 38 19 21 17 23 6 27 10 31 14 34) # 1 based
declare -i DSMBAC=(0 4 8 12 16 2 6 10 14 18 20 22 24) # 1 based
declare -i DSMBTA=(0 5 6 7 8 9 9 1 1 2 3 4 5) # 1 based
declare -i NOSMB=(0 0 1 1 2 2 3 3 4 4 5 5 6 6 7 7 8 8 9 9 10 10 11 12 12) # 1 based

declare -i timer=0 gunx=0 guny=0 score=0 fresco=10000 frecty=0 wave=0
declare -i curdir=0 fircod=0 lmslct=0 cmslct=0 rmslct=0
declare -i airact=0 airx=0 airy=0
declare -i mslact=() mslx=() msly=() bmbx=() bmby=() bmbact=() bmbagl=()
declare -i smbx=() smby=() smbact=() smbtar=() dsplay=() dstime=()
declare -i state=(0 1 1 1 1 1 1 1 1 1) # 1 - alive, 2 - exploding, 3 - destroyed; index 0 means no site
ln24=() # row 24: missiles left (single width line)
for ((i = 1; i <= 80; i++)) { ln24[i]=" "; }
for ((i = 1; i <= 30; i++)) { mslact[i]=0; }
for ((i = 1; i <= 24; i++)) { bmbact[i]=0; }
for ((i = 1; i <= 12; i++)) { smbact[i]=0; }
for ((i = 1; i <= 9; i++)) { dstime[i]=0; }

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

# game runs in cycles of fixed length. wait_tick sleeps until the end of
# current cycle, so time spent on processing is not added to cycle length
# (like MARK/WAITFR in the original). tick_reset is called after pauses.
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

# screen_buffer is variable, that accumulates all screen changes
# this variable is printed once per game cycle
screen_buffer=''
puts() {
    screen_buffer+=${1}
}

flush_screen() {
    echo -ne "$screen_buffer"
    screen_buffer=""
}

# move cursor to (row, col) and print string, like UVT100(CUP,ROW,COL)
# (1,1) is upper left corner of the screen, col is in game cells on rows
# 1-23 and in characters on row 24. Like the original, nothing is printed
# outside of the screen.
cup_print() {
    (($1 < 1 || $1 > 24)) && return
    if (($1 == 24)); then
        puts "\e[24;${2}H${3}"
    else
        puts "\e[${1};$((($2 - 1) * CELLW + 1))H${3}"
    fi
}

hide_cursor() {
    echo -ne "\e[?25l"
}

show_cursor() {
    echo -ne "\e[?25h"
}

draw_ln24() {
    local s="" c
    for c in "${ln24[@]}"; do s+=$c; done
    cup_print 24 1 "$s"
}

# draws row 21, 22 or 23 from the corresponding array
draw_ground_line() {
    local -n ln=ln$1
    local s="" c
    for c in "${ln[@]}"; do s+=$c; done
    cells "$s"
    cup_print $1 1 "$out"
}

# integer square root
isqrt() {
    local -i n=$1 r=0
    while (((r + 1) * (r + 1) <= n)); do ((r++)); done
    sqrt=r # result is returned in variable sqrt
}

free_city_check() {
    ((score >= fresco)) && { # test for new free city
        ((frecty++))
        ((fresco += 10000))
    }
}

theend() {
#
#	this subroutine is called when the player has lost all his cities.
#
    local -i i
    local s
    local -i circ=(3 37 8 4 32 18 5 28 26 6 25 32 7 24 34 8 22 38 9 21 40 10 20 42 11 20 42 12 19 44
        14 19 44 15 20 42 16 20 42 17 21 40 18 22 38 19 24 34 20 25 32 21 28 26 22 32 18 23 37 8)
    trap - TSTP CONT # nothing to redraw any more
    flush_screen
    snore 1 # wait a second
#
#	display 'the end' inside a big circle (all lines are single width
#	after erasing the screen)
#
    puts "\e[2J"
    printf -v s "%6d" $score
    if $use_dwl; then
        puts "\e[1;1H\e#6\e[1;17H$s"
    else
        puts "\e[1;33H$s"
    fi
    puts "\e[7m"
    for ((i = 0; i < ${#circ[@]}; i += 3)) {
        printf -v s "%*s" ${circ[i + 2]} ""
        puts "\e[${circ[i]};${circ[i + 1]}H$s"
    }
    if $use_dwl; then # middle row is double width
        printf -v s "%22s" ""
        puts "\e[13;1H\e#6\e[13;10H$s\e[13;17HTHE  END"
    else
        printf -v s "%44s" ""
        puts "\e[13;19H$s\e[13;33HT H E     E N D"
    fi
    puts "\e[0m\e[1;1H\a"
    flush_screen
    for ((i = 1; i <= 3; i++)) { # reverse video and beep three times
        echo -ne "\e[?5h"
        snore 0.17
        echo -ne "\e[?5l"
        snore 0.17
    }
    exit
}

start() {
#
#	this subroutine provides the code necessary to begin a new
#	attack wave. it also ends the game if all cities are destroyed.
#
    local -i i j cleft rand1 rand2 citinx
#
#	if not first wave, compute bonus scoring.
#	if no cities left, end the game.
#
    ((wave > 0)) && { # not first wave
        flush_screen # update board display
        snore 2 # wait two seconds
        ((score += (lmslct + cmslct + rmslct) * 10)) # missile bonus
        free_city_check
        cleft=0 # set if any cities left
        for i in 2 3 4 6 7 8; do # check cities
            if ((state[i] == 1)); then # compute bonus for each remaining city
                ((score += 100 * (wave / 2 + 1)))
                free_city_check
                cleft=1
            elif ((frecty > 0)); then # replace city with stored free one
                cleft=1
                state[i]=1
                ((frecty--))
                ln22[SITEY[i]]=l
                ln22[SITEY[i] + 1]=w
                ln22[SITEY[i] + 2]=k
                ln23[SITEY[i]]=v
                ln23[SITEY[i] + 1]=q
                ln23[SITEY[i] + 2]=v
            fi
        done
        ((cleft == 0)) && theend # end game if no cities left
    }
    ((++wave > 24)) && wave=24 # increment wave count, highest wave number is 24
    state[1]=1 # resurrect missile bases
    state[5]=1
    state[9]=1
    lmslct=10 # and arm them
    cmslct=10
    rmslct=10
    for ((i = 2; i <= 11; i++)) { # full complement of missiles on row 24
        ln24[i]=$C_MISSILE
        ln24[i + 34]=$C_MISSILE
        ln24[i + 68]=$C_MISSILE
    }
    puts "\e[2J" # erase screen
    $use_dwl && for ((i = 1; i <= 23; i++)) { # make lines 1-23 double-width
        puts "\e[${i};1H\e#6"
    }
    gunx=12 # reposition gun sight
    guny=20
    cup_print $gunx $guny "$C_GSITE"
    draw_ground_line 21 # redraw rows 21 through 24
    draw_ground_line 22
    draw_ground_line 23
    draw_ln24
#
#	each bomb attack wave is selected randomly from a set of five
#	bomb coordinates and attack angles, and from a set of five
#	delay times. (thus there are 5*5 == 25 different attack patterns)
#
    ((rand1 = RANDOM % 5)) # generate two random numbers
    ((rand2 = RANDOM % 5)) # between zero and four
    for ((i = 1; i <= 24; i++)) { # load bomb coords, delays, and angles
        bmbx[i]=0
        bmby[i]=${DBMBY[i - 1 + rand1 * 24]}
        bmbagl[i]=${DBMBAG[i - 1 + rand1 * 24]}
        bmbact[i]=${DBMBAC[i - 1 + rand2 * 24]}
    }
#
#	eliminate certain bombs from certain waves
#
    for ((i = 6; i >= 1; i--)) { ((wave <= i)) && bmbact[i + 15]=0; }
    for ((i = 12; i >= 7; i--)) { ((wave <= i)) && bmbact[i + 9]=0; }
    for ((i = 18; i >= 13; i--)) { ((wave <= i)) && bmbact[i + 3]=0; }
#
#	if there is only one city left, target some more bombs for it.
#	(if on first eight waves, target one. on next eight,
#	target two, and on final eight, target three).
#
    cleft=0 # determine number of cities left
    for i in 2 3 4 6 7 8; do
        ((state[i] == 1)) && {
            ((cleft++))
            citinx=i
        }
    done
    ((cleft == 1)) && { # if only one city left...
        for ((j = 0; j < 3; j++)) {
            ((j == 1 && wave <= 8 || j == 2 && wave <= 16)) && break
            bmbx[22 + j]=0 # target one more bomb
            bmby[22 + j]=${CIT1Y[citinx - 1 + j * 9]}
            bmbact[22 + j]=${CIT1AC[citinx - 1 + j * 9]}
            bmbagl[22 + j]=${CIT1AG[citinx - 1 + j * 9]}
        }
    }
#
#	load smart bombs. nosmb contains number to be loaded for this wave.
#
    ((rand1 = RANDOM % 12)) # random number from 0-11
    for ((i = 1; i <= NOSMB[wave]; i++)) {
        ((++rand1 > 12)) && rand1=1
        smbx[i]=0
        smby[i]=${DSMBY[rand1]}
        smbact[i]=${DSMBAC[rand1]}
        smbtar[i]=${DSMBTA[rand1]}
    }
    dsplay=() # clear missile display array
    for ((i = 1; i <= 30; i++)) { mslact[i]=0; } # clear active missiles
    for ((i = 1; i <= 9; i++)) { dstime[i]=0; } # clear site destroy times
    tick_reset
}

read_keys() {
    # reads all pending keys, like unsolicited input AST in the original:
    # direction keys set curdir, fire keys set fircod
    local key
    while read -t 0 && IFS= read -r -n1 -d '' key; do
        case "$ka$kb$key" in
            "${esc_ch}"[[O]A) curdir=UP ;; # cursor keys
            "${esc_ch}"[[O]B) curdir=DOWN ;;
            "${esc_ch}"[[O]C) curdir=RIGHT ;;
            "${esc_ch}"[[O]D) curdir=LEFT ;;
            *"${esc_ch}${esc_ch}") exit ;; # exit on 2 escapes
            *"${esc_ch}"|*"${esc_ch}"[[O]) ;; # beginning of escape sequence
            *)
                case "$key" in
                    1) curdir=DOWNL ;;
                    2) curdir=DOWN ;;
                    3) curdir=DOWNR ;;
                    4) curdir=LEFT ;;
                    6) curdir=RIGHT ;;
                    7) curdir=UPL ;;
                    8) curdir=UP ;;
                    9) curdir=UPR ;;
                    a|A) fircod=LFIRE ;;
                    s|S) fircod=MFIRE ;;
                    d|D) fircod=RFIRE ;;
                    q|Q) exit ;;
                    *) curdir=HALT ;; # other keys (including 5) stop the gunsight
                esac
                ;;
        esac
        ka=$kb # preserve previous keys
        kb=$key
    done
}

gunsit() {
#
#	this subroutine controls the positioning of the player's gunsight.
#	this is done by moving the gunsight in the direction specified in
#	the variable 'curdir', which is set by read_keys.
#
    ((curdir > HALT)) && { # motion requested
        cup_print $gunx $guny "$C_SPACE" # blank out current display of gunsight
        if ((curdir == UP)); then # update gunsight x,y coordinates
            ((gunx--))
        elif ((curdir == DOWN)); then
            ((gunx++))
        elif ((curdir == LEFT)); then
            ((guny--))
        elif ((curdir == RIGHT)); then
            ((guny++))
        elif ((curdir == UPL)); then
            ((gunx--, guny--))
        elif ((curdir == UPR)); then
            ((gunx--, guny++))
        elif ((curdir == DOWNL)); then
            ((gunx++, guny--))
        elif ((curdir == DOWNR)); then
            ((gunx++, guny++))
        fi
#
#	  if new position is outside of legal limits,
#	  correct it and adjust direction of motion.
#
        if ((gunx < TMAR)); then # too far to top of screen
            gunx=TMAR
            if ((curdir == UPL)); then
                curdir=LEFT
            elif ((curdir == UPR)); then
                curdir=RIGHT
            elif ((curdir == UP)); then
                curdir=HALT
            fi
        elif ((gunx > BMAR)); then # too far to bottom of screen
            gunx=BMAR
            if ((curdir == DOWNL)); then
                curdir=LEFT
            elif ((curdir == DOWNR)); then
                curdir=RIGHT
            elif ((curdir == DOWN)); then
                curdir=HALT
            fi
        fi
        if ((guny < LMAR)); then # too far to left of screen
            guny=LMAR
            if ((curdir == UPL)); then
                curdir=UP
            elif ((curdir == DOWNL)); then
                curdir=DOWN
            elif ((curdir == LEFT)); then
                curdir=HALT
            fi
        elif ((guny > RMAR)); then # too far to right of screen
            guny=RMAR
            if ((curdir == UPR)); then
                curdir=UP
            elif ((curdir == DOWNR)); then # (the original tested UPL here)
                curdir=DOWN
            elif ((curdir == RIGHT)); then
                curdir=HALT
            fi
        fi
    }
    cup_print $gunx $guny "$C_GSITE"
}

fire() {
#
#	this subroutine controls the firing of missiles.
#	if fircod is set to 20, it means fire from the left base,
#	if set to 40, fire from center base, and if set to 60, fire
#	from right base.
#
    local -i i itmp jtmp sqrt bx by offset
    if ((fircod == LFIRE)); then # fire from left base
        local -n cnt=lmslct
        bx=LMSLX by=LMSLY offset=1
    elif ((fircod == MFIRE)); then # fire from center base
        local -n cnt=cmslct
        bx=CMSLX by=CMSLY offset=35
    else # fire from right base
        local -n cnt=rmslct
        bx=RMSLX by=RMSLY offset=69
    fi
    fircod=0
    ((cnt == 0)) && { # warn player if no missiles
        puts "\a"
        return
    }
    for ((i = 1; i <= 30; i++)) { # update missile active table
        ((mslact[i] == 0)) || continue
        ln24[cnt + offset]=" "
        draw_ln24
        ((cnt--))
        mslx[i]=gunx
        msly[i]=guny
        ((itmp = (bx - gunx) * (bx - gunx))) # calculate delay to explosion
        ((jtmp = (by - guny) * (by - guny))) # based on distance to site
        isqrt $((itmp + jtmp))
        ((mslact[i] = sqrt / 4))
        ((mslact[i] == 0)) && mslact[i]=1
        break
    }
}

explod() {
#
#	this subroutine controls the display of exploding missiles on the
#	screen. it also updates 'dsplay', a 21 by 40 array each of whose
#	entries is set to one if a missile is currently exploded at that
#	location. this array is used to test for the destruction of attacking
#	forces. there are five cycles to an explosion, looking as follows:
#
#	                             *
#	             *              ***           *
#	*           ***            *****         ***          *
#	             *              ***           *
#	                             *
#
#	the first, second and third states last two cycles, and the fourth
#	and fifth states last four cycles. the explosions are displayed
#	as spaces written in reverse video mode.
#
    local -i x=$1 y=$2 code=$3 i off=()
    local s1 s3 s5
    s1=$C_SPACE s3=$C_SPACE$C_SPACE$C_SPACE s5=$s3$C_SPACE$C_SPACE
    if ((code == -1)); then # first state
        puts "\e[7m"
        cup_print $x $y "$s1"
        dsplay[x * DW + y]=1
    elif ((code == -3)); then # second state
        puts "\e[7m"
        cup_print $((x - 1)) $y "$s1"
        dsplay[(x - 1) * DW + y]=1
        cup_print $x $((y - 1)) "$s3"
        for ((i = -1; i <= 1; i++)) { dsplay[x * DW + y + i]=1; }
        cup_print $((x + 1)) $y "$s1"
        dsplay[(x + 1) * DW + y]=1
    elif ((code == -5)); then # third state
        puts "\e[7m"
        cup_print $((x - 2)) $y "$s1"
        dsplay[(x - 2) * DW + y]=1
        cup_print $((x - 1)) $((y - 1)) "$s3"
        for ((i = -1; i <= 1; i++)) { dsplay[(x - 1) * DW + y + i]=1; }
        cup_print $x $((y - 2)) "$s5"
        for ((i = -2; i <= 2; i++)) { dsplay[x * DW + y + i]=1; }
        cup_print $((x + 1)) $((y - 1)) "$s3"
        for ((i = -1; i <= 1; i++)) { dsplay[(x + 1) * DW + y + i]=1; }
        cup_print $((x + 2)) $y "$s1"
        dsplay[(x + 2) * DW + y]=1
    elif ((code == -7 || code == -11)); then # fourth and fifth states
        if ((code == -7)); then
            off=(-2 0 -1 -1 -1 1 0 -2 0 2 1 -1 1 1 2 0) # pairs of row and column offsets
        else
            off=(0 -1 0 1 -1 0 1 0)
        fi
        for ((i = 0; i < ${#off[@]}; i += 2)) {
            cup_print $((x + off[i])) $((y + off[i + 1])) "$s1"
            dsplay[(x + off[i]) * DW + y + off[i + 1]]=0
        }
    elif ((code == -15)); then # final state. (disappear)
        cup_print $x $y "$s1"
        dsplay[x * DW + y]=0
    fi
    puts "\e[0m" # clear reverse video mode
}

airpln() {
#
#	this subroutine is called to control the airplane. ( => )
#
    local -i i
    cup_print $airx $airy "$C_SPACE2" # blank out where airplane was
    ((airy++)) # move it one to the right
    ((airy > 39)) && { # test if off edge of screen
        airact=0
        return
    }
    ((dsplay[airx * DW + airy] == 1 && dsplay[airx * DW + airy + 1] == 1)) && {
        airact=0 # airplane destroyed by missile
        ((score += 100 * (wave / 2 + 1))) # increment score
        free_city_check
        return
    }
    ((airy == 21)) && { # drop airplane's bomb
        for ((i = 1; i <= 24; i++)) { # if there is an open entry in
            ((bmbact[i] == 0)) || continue # bomb table---
            bmbx[i]=airx # x-coordinate
            ((bmby[i] = airy + 1)) # y-coordinate
            bmbact[i]=1 # bomb active next cycle
            ((bmbagl[i] = RANDOM % 5 + 1)) # angle of bomb fall
            break
        }
    }
    cup_print $airx $airy "$C_AIR" # display new airplane location
}

bomb() {
#
#	this subroutine is called to update the status of attacking bombs
#
    local -i i
    for ((i = 1; i <= 24; i++)) { # loop through each entry in bomb table
        ((bmbact[i] == 0)) && continue # if zero, entry is inactive
        ((bmbact[i] > 0)) && { # if positive, entry is delay time.
            ((--bmbact[i] == 0)) && bmbact[i]=-1 # decrement it. if decremented to zero, set it to
        } # negative, meaning active bomb
        ((bmbact[i] < 0)) || continue # if active bomb, process motion
        cup_print ${bmbx[i]} ${bmby[i]} "$C_SPACE"
        ((bmbx[i]++)) # increment x-coordinate
        #
        # calculate new y-coordinate based on angle of fall
        #
        case ${bmbagl[i]} in
            1) ((bmby[i]++)) ;; # 45 degrees to the right
            2) ((bmbx[i] % 2 == 0)) && ((bmby[i]++)) ;; # 30 degrees to the right
            3) ;; # straight down
            4) ((bmbx[i] % 2 == 0)) && ((bmby[i]--)) ;; # 30 degrees to the left
            5) ((bmby[i]--)) ;; # 45 degrees to the left
        esac
        if ((bmby[i] < 1)); then # make sure y-coordinate is in range
            bmby[i]=1
        elif ((bmby[i] > 40)); then
            bmby[i]=40
        fi
        #
        # if we are about to be on line #21, we become 'smart'.
        # if our intended move will not hit anything, we move left
        # or right one square to hit something. (the sites are
        # placed such that there are no three consecutive empty sites).
        #
        ((bmbx[i] == 21 && bmby[i] > 1 && bmby[i] < 40 && SITENM[bmby[i]] == 0)) && {
            if ((state[SITENM[bmby[i] + 1]] == 1)); then # if site to right alive,
                ((bmby[i]++)) # hit it, else hit site to left
            else
                ((bmby[i]--))
            fi
        }
        #
        # if bomb has moved into active missile explosion,
        # delete it and increment the score.
        #
        ((dsplay[bmbx[i] * DW + bmby[i]] == 1)) && {
            bmbact[i]=0
            ((score += 25 * (wave / 2 + 1)))
            free_city_check
        }
        #
        # if the bomb is still active, display its new location.
        #
        ((bmbact[i] != 0)) && {
            cup_print ${bmbx[i]} ${bmby[i]} "$C_BOMB"
            ((bmbx[i] == 21)) && { # if on line 21, blank it out
                bmbact[i]=0
                cup_print ${bmbx[i]} ${bmby[i]} "$C_SPACE"
                dstroy ${SITENM[bmby[i]]} # and see if it hit anything
            }
        }
    }
}

smart() {
#
#	this subroutine is called to control smart bombs
#
    local -i i a b newx newy
#
#	loop through each entry of smart bomb table
#
    for ((i = 1; i <= 12; i++)) {
        ((smbact[i] == 0)) && continue # this smart bomb not active
        ((smbact[i] > 0)) && { # positive number is delay time
            ((--smbact[i] == 0)) && smbact[i]=-1 # decrement it. if zero, set it negative (means active)
        }
        ((smbact[i] < 0)) || continue # if this smart bomb is active
        ((state[smbtar[i]] != 1)) && { # if its target is destroyed...
            a=${smbtar[i]}
            b=${smbtar[i]}
            while ((a > 1 || b < 9)); do # find target's closest living
                ((--a < 1)) && a=1 # neighbor as the new target
                ((state[a] == 1)) && {
                    smbtar[i]=a # neighbor to left is alive
                    break
                }
                ((++b > 9)) && b=9
                ((state[b] == 1)) && {
                    smbtar[i]=b # neighbor to right is alive
                    break
                }
            done
        }
        ((newx = smbx[i] + 1)) # new x-coordinate
        ((a = 21 - smbx[i]))
        ((b = TARGY[smbtar[i]] - smby[i]))
        ((b < 0)) && ((b = -b))
        if ((a == b)); then # if we are at 45 degree angle
            if ((TARGY[smbtar[i]] > smby[i])); then # to target, home in on it.
                ((newy = smby[i] + 1))
            else
                ((newy = smby[i] - 1))
            fi
        else # else fall straight down
            newy=${smby[i]}
        fi
        ((dsplay[newx * DW + newy] != 1)) && { # don't move into location
            cup_print ${smbx[i]} ${smby[i]} "$C_SPACE" # where we would be destroyed
            cup_print $newx $newy "$C_SMART" # ('bounce') off the top of a missile cloud)
            smbx[i]=newx # display smart bomb at new loc
            smby[i]=newy
        }
        ((smbx[i] == 21)) && { # if on line 21
            smbact[i]=0 # deactivate it,
            cup_print ${smbx[i]} ${smby[i]} "$C_SPACE"
            dstroy ${SITENM[smby[i]]} # see if it destroyed anything
        }
    }
}

dstroy() {
#
#	this subroutine is called when a bomb reaches the 21st row.
#	it determines the state of the site at that location, and
#	destroys it if still alive. destruction is displayed in two phases.
#	the first is an explosion, and the second is the destroyed site.
#
    local -i indx=$1 i y
    ((indx == 0)) && return # there is no site at this location
    ((y = SITEY[indx]))
#
#	if the site is 'alive', set it to 'explode', and set a counter to
#	tell when to set it to 'destroyed'. display the explosion.
#
    if ((state[indx] == 1)); then # site is alive
        state[indx]=2 # set it to 'explode'
        if ((indx == 1 || indx == 5 || indx == 9)); then # site is missile base
            ((dstime[indx] = timer + 1)) # set 'destroy' display time
            cells ' `` '
            cup_print 21 $y "$out"
            cells "lqqk" # display explosion
            cup_print 22 $y "$out"
            cells "vqqv"
            cup_print 23 $y "$out"
            if ((indx == 1)); then # delete remaining missiles
                lmslct=0 # at this missile base
                for ((i = 2; i <= 11; i++)) { ln24[i]=" "; }
            elif ((indx == 5)); then
                cmslct=0
                for ((i = 36; i <= 45; i++)) { ln24[i]=" "; }
            else
                rmslct=0
                for ((i = 70; i <= 79; i++)) { ln24[i]=" "; }
            fi
            draw_ln24
        else # site is a city
            ((dstime[indx] = timer + 3)) # set 'destroy' display time
            cells ' ` '
            cup_print 21 $y "$out" # display explosion
            cells '```'
            cup_print 22 $y "$out"
            cells "qvq"
            cup_print 23 $y "$out"
            for ((i = 0; i <= 2; i++)) {
                ln21[y + i]=" "
                ln22[y + i]=" "
                ln23[y + i]=v
            }
        fi
    elif ((state[indx] == 2)); then # state is 'explode'
        state[indx]=3 # set state to 'destroyed'
        dstime[indx]=0 # clear 'destroy display time
        if ((indx == 1 || indx == 5 || indx == 9)); then # site is missile base
            cells "    "
            cup_print 21 $y "$out"
            cells "lqqk" # display destroyed
            cup_print 22 $y "$out"
            cells "vqqv"
            cup_print 23 $y "$out"
        else # site is a city
            cells "   " # display destroyed
            cup_print 21 $y "$out"
            cup_print 22 $y "$out"
            cells "vvv"
            cup_print 23 $y "$out"
        fi
    fi
}

# draws a missile base that is exploding or destroyed
draw_base() {
    local -i indx=$1 y=${SITEY[$1]}
    ((state[indx] == 2)) && cells ' `` ' || cells "    "
    cup_print 21 $y "$out"
    cells "lqqk"
    cup_print 22 $y "$out"
    cells "vqqv"
    cup_print 23 $y "$out"
}

# draws everything again (after ctrl-z and fg)
redraw() {
    local -i i k
    local s
    puts "\e[2J"
    $use_dwl && for ((i = 1; i <= 23; i++)) { # make lines 1-23 double-width
        puts "\e[${i};1H\e#6"
    }
    draw_ground_line 21 # cities are kept in ln21-ln23
    draw_ground_line 22
    draw_ground_line 23
    for i in 1 5 9; do # missile bases are not
        ((state[i] > 1)) && draw_base $i
    done
    draw_ln24
    for k in "${!dsplay[@]}"; do # missile explosions
        ((dsplay[k] == 1)) && { puts "\e[7m"; cup_print $((k / DW)) $((k % DW)) "$C_SPACE"; puts "\e[0m"; }
    done
    for ((i = 1; i <= 24; i++)) { ((bmbact[i] < 0)) && cup_print ${bmbx[i]} ${bmby[i]} "$C_BOMB"; }
    for ((i = 1; i <= 12; i++)) { ((smbact[i] < 0)) && cup_print ${smbx[i]} ${smby[i]} "$C_SMART"; }
    ((airact == 1)) && cup_print $airx $airy "$C_AIR"
    cup_print $gunx $guny "$C_GSITE"
    printf -v s "%6d" $score
    cup_print 1 18 "$s"
}

# ctrl-z: give the terminal back to the shell in a usable state, then stop
on_suspend() {
    flush_screen
    echo -ne "${G_OFF}\e[24;1H"
    show_cursor
    stty $stty_g
    trap - TSTP
    kill -TSTP $$
}

# fg: set the terminal up for the game again and redraw the screen
on_resume() {
    stty -echo -icanon
    hide_cursor
    echo -ne "$G_ON"
    redraw
    flush_screen
    tick_reset
    trap on_suspend TSTP
}

at_exit() {
    flush_screen
    echo -ne "${G_OFF}\e[24;1H"
    show_cursor
    stty $stty_g # let's restore terminal state
    echo
}

main() {
    local -i i itmp
    local s
    esc_ch=$'\x1b' ka='' kb=''
    stty_g=$(stty -g) # let's save terminal state
    trap at_exit EXIT
    trap exit INT TERM
    trap on_suspend TSTP
    trap on_resume CONT
    stty -echo -icanon
    hide_cursor
    echo -ne "$G_ON" # select graphics character set
#
#	main control loop. only exit from this loop is game
#	ending or player typing q.
#
    while true; do # loop every cyctim clock ticks (8/60 sec)
        ((timer++))
#
#	  check to see if current wave is still active
#
        itmp=0 # will be set if wave still active
        for ((i = 1; i <= 24 && itmp == 0; i++)) { ((bmbact[i] != 0)) && itmp=1; } # check for active bombs
        for ((i = 1; i <= 12 && itmp == 0; i++)) { ((smbact[i] != 0)) && itmp=1; } # check for active smart bombs
        ((airact == 1)) && itmp=1 # check for airplane
        for ((i = 1; i <= 30 && itmp == 0; i++)) { ((mslact[i] != 0)) && itmp=1; } # check for exploding missiles
        for ((i = 1; i <= 9 && itmp == 0; i++)) { ((state[i] == 2)) && itmp=1; } # check for exploding sites
        ((itmp == 0)) && start # all fires are out. start new wave (or end game)
#
#	  check for and process gunsight motion
#
        read_keys
        gunsit
#
#	  check for and process a fired missile
#
        ((fircod > 0)) && fire
#
#	  check if time to display final destruction of a site
#
        for ((i = 1; i <= 9; i++)) {
            ((timer == dstime[i])) && dstroy $i
        }
#
#	  control active fired missiles
#
        for ((i = 1; i <= 30; i++)) {
            ((mslact[i] == 0)) && continue
            ((mslact[i] > 0)) && ((mslact[i]--))
            ((mslact[i] <= 0)) && {
                ((mslact[i]--))
                explod ${mslx[i]} ${msly[i]} ${mslact[i]}
            }
            ((mslact[i] == -15)) && mslact[i]=0
        }
#
#	  check if we have destroyed any attackers with our missiles
#
        for ((i = 1; i <= 24; i++)) { # check active bombs
            ((bmbact[i] < 0 && dsplay[bmbx[i] * DW + bmby[i]] == 1)) && {
                cup_print ${bmbx[i]} ${bmby[i]} "$C_SPACE"
                bmbact[i]=0
                ((score += 25 * (wave / 2 + 1))) # increment score
                free_city_check
            }
        }
        for ((i = 1; i <= 12; i++)) { # check active smart bombs
            ((smbact[i] < 0 && dsplay[smbx[i] * DW + smby[i]] == 1)) && {
                cup_print ${smbx[i]} ${smby[i]} "$C_SPACE"
                smbact[i]=0
                ((score += 50 * (wave / 2 + 1))) # increment score
                free_city_check
            }
        }
#
#	  control falling smart bombs
#
        ((timer % WAVTIM[wave] == 0)) && smart # test for motion on this cycle
#
#	  control airplane
#
        ((timer % 200 == 0)) && { # new airplane on this cycle ?
            airact=1
            airx=${AIRWVX[wave]}
            airy=1
        }
        ((timer % 2 == 0 && airact == 1)) && airpln # if motion this cycle, process active airplane
#
#	  control falling bombs
#
        ((timer % WAVTIM[wave] == 0)) && bomb # test for motion on this cycle
#
#	  display updated score
#
        ((timer % 10 == 0)) && { # display every tenth cycle
            printf -v s "%6d" $score
            cup_print 1 18 "$s"
        }
        flush_screen
        wait_tick 133333 # wait for end of this cycle
    done
}

main
