#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev

# Breakout game written in pure bash
#
# This is a port of the BRKOUT game by Glen Hoffing (RCA Government
# Communications Systems, 1982) written in RATFOR for PDP-11 running RSX-11M
# and distributed on the DECUS RSX83a tape. Original sources are in
# ../ftp.nvg.ntnu.no/pub/mirrors/metalab.unc.edu/computer-science/history/pdp-11/rsx/decus/rsx83a/312354/bko*
#
# Original game switched every line of the VT100 to double width, so the
# screen is 40 columns wide. By default every cell is drawn here with two
# characters. Use -w to get real double width lines (works in xterm).
#
# Keys: 4 / a / left arrow - move paddle left, 6 / d / right arrow - right,
# q or 2 escapes - quit.
#
# Original names of variables are kept to simplify comparison with the
# RATFOR code. Please note that like in the original BALLX is the row and
# BALLY is the column of the ball.

set -u

usage() {
    echo "usage: $0 [-a] [-o] [-w] [-h]"
    echo "  -a  use plain ascii instead of VT100 line drawing characters"
    echo "  -o  use original VT100 characters, even those missing in many fonts"
    echo "  -w  use VT100 double width lines (xterm) instead of doubled characters"
    echo "keys: 4, a or left arrow - move paddle left, 6, d or right arrow - right, q - quit"
    exit 0
}

use_ascii=false
use_dwl=false
use_vt100_chars=false
while getopts ":aowh" opt; do
    case $opt in
        a) use_ascii=true ;;
        o) use_vt100_chars=true ;;
        w) use_dwl=true ;;
        *) usage ;;
    esac
done

# board boundaries
declare -i LMAR=2 RMAR=32 TMAR=2 BMAR=23
# bit settings for directionals
declare -i HALT=0 UP=1 DOWN=2 LEFT=4 RIGHT=8
declare -i DOWNL=6 DOWNR=10 UPL=5 UPR=9

declare -i BW=40 # row stride of bstate table
declare -i AW=20 # row stride of alive table

if $use_ascii; then
    LRCOR="+" URCOR="+" ULCOR="+" LLCOR="+" CROSS="+" HORIZ="-"
    TRIGHT="+" TLEFT="+" TUP="+" TDOWN="+" VERT="|"
    BALCHR="0" PDLCHR="="
    G_ON="" G_OFF=""
else
    # VT100 special graphics characters
    LRCOR="j" URCOR="k" ULCOR="l" LLCOR="m" CROSS="n" HORIZ="q"
    TRIGHT="t" TLEFT="u" TUP="v" TDOWN="w" VERT="x"
    BALCHR="f" PDLCHR="o" # degree sign and scan line 1
    G_ON='\e(0' G_OFF='\e(B'
fi

#
#	dspchr maps bstate settings into displayable characters
#	(bstate tells in which directions brick segments go from this cell)
#
DSPCHR=(" " " " " " " " " " "$LRCOR" "$URCOR" "$TLEFT" " " "$LLCOR" "$ULCOR"
        "$TRIGHT" "$HORIZ" "$TUP" "$TDOWN" "$CROSS")
dsp=()
if $use_dwl; then
    declare -i CELLW=1
    for ((k = 0; k < 16; k++)) { dsp[k]=${DSPCHR[k]}; }
    BLANK=" " BALL=$BALCHR PDL=$PDLCHR
    TOPBORDER=$ULCOR BOTBORDER=$LLCOR SIDE=$VERT
    for ((k = LMAR; k <= RMAR; k++)) { TOPBORDER+=$HORIZ; BOTBORDER+=$HORIZ; }
    TOPBORDER+=$URCOR BOTBORDER+=$LRCOR
else
    # every cell is 2 characters wide, right half continues the line if
    # there is a segment going to the right
    declare -i CELLW=2
    for ((k = 0; k < 16; k++)) {
        if ((k & RIGHT)); then dsp[k]="${DSPCHR[k]}$HORIZ"; else dsp[k]="${DSPCHR[k]} "; fi
    }
    BLANK="  " BALL="$BALCHR " PDL="$PDLCHR$PDLCHR"
    TOPBORDER="$ULCOR$HORIZ" BOTBORDER="$LLCOR$HORIZ" SIDE="$VERT "
    for ((k = LMAR; k <= RMAR; k++)) { TOPBORDER+="$HORIZ$HORIZ"; BOTBORDER+="$HORIZ$HORIZ"; }
    TOPBORDER+="$URCOR " BOTBORDER+="$LRCOR "
fi
# scan line 1 (paddle) is missing in many modern fonts, use upper 1/8 block instead
$use_ascii || $use_vt100_chars || PDL=$'\e(B'${PDL//$PDLCHR/$'\xe2\x96\x94'}$'\e(0'

#
#	ball speed control. intrvl defines how many cycles pass before the
#	ball speeds up (it depends on score), balctl tells on which of the
#	24 cycles ball is moved for each of 7 speeds.
#
declare -i INTRVL=(500 350 300 250 200 150 125 100 75 50)
declare -i BALCTL=(
0 0 0 1 0 0 0 1 0 0 0 1 0 0 0 1 0 0 0 1 0 0 0 1
0 0 0 1 0 0 1 0 0 0 1 0 0 1 0 0 0 1 0 0 1 0 0 1
0 0 1 0 0 1 0 0 1 0 0 1 0 0 1 0 0 1 0 0 1 0 0 1
0 1 0 1 0 0 1 0 0 1 0 1 0 0 1 0 0 1 0 1 0 0 1 0
0 1 0 1 0 0 1 0 1 0 0 1 0 1 0 1 0 0 1 0 1 0 0 1
0 1 0 1 0 1 0 1 0 0 1 0 1 0 1 0 1 0 1 0 1 0 0 1
0 1 0 1 0 1 0 1 0 1 0 1 0 1 0 1 0 1 0 1 0 1 0 1
)
#
#	pref is used by colide to calculate rebound direction,
#	it is indexed by direction of motion (3 entries for each motion)
#
declare -i PREF=(
DOWN DOWN DOWN  UP UP UP  0 0 0  0 0 0  DOWNL UPR DOWNR
UPL DOWNR UPR  0 0 0  0 0 0  DOWNR UPL DOWNL  UPR DOWNL UPL
)

declare -i score=0 timer=0 curtim=0 cycle=0 newdir=0
declare -i ballx bally baldir motion=0 balcyc=0 flag=0
declare -i pdly=13 pdlcnt=3 frstim=1
declare -i oldsco=-1 oldpdl=-1 # score and paddles left as shown on the screen
declare -i bstate=() alive=()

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
# (1,1) is upper left corner of the screen, col is in game cells
cup_print() {
    puts "\e[${1};$((($2 - 1) * CELLW + 1))H${3}"
}

hide_cursor() {
    echo -ne "\e[?25l"
}

show_cursor() {
    echo -ne "\e[?25h"
}

pdlmov() {
#
#	this subroutine controls the motion of the player's paddle.
#
#	newdir is set by key processing code whenever the player hits a key
#	on the keyboard. if nonzero, it indicates the direction the paddle is
#	to be moved.
#
    ((newdir > 0)) || return
    ((newdir == LEFT)) && ((pdly--)) # move to left
    ((newdir == RIGHT)) && ((pdly++)) # move to right
    newdir=0 # clear motion indicator
    if ((pdly < LMAR)); then # do not move out of bounds
        pdly=LMAR
        return
    elif ((pdly + 2 > RMAR)); then
        ((pdly = RMAR - 2))
        return
    fi
#
#	display paddle at new location.  the paddle is three columns wide.
#	to eliminate the need to erase the old paddle location, five
#	characters, including a space on each end, are output. however,
#	if the paddle is at the edge of the playing area, the left or
#	right space cannot be displayed.
#
    draw_paddle
}

draw_paddle() {
    if ((pdly > LMAR && pdly + 2 < RMAR)); then
        cup_print $BMAR $((pdly - 1)) "$BLANK$PDL$PDL$PDL$BLANK"
    elif ((pdly == LMAR)); then
        cup_print $BMAR $LMAR "$PDL$PDL$PDL$BLANK"
    else
        cup_print $BMAR $((RMAR - 3)) "$BLANK$PDL$PDL$PDL"
    fi
}

start() {
#
#	this subroutine is called at the beginning of the game, and each
#	time the bricks are all cleared out, to display a fresh board.
#
    local -i i j b
    local str
    ((frstim == 1)) && { # first time call
        frstim=0
        draw_frame
    }
    #
    # display new board and reset board state table. the board is a grid
    # of 6 horizontal lines (rows 3-8) with junctions on odd columns,
    # each brick is between 2 lines and 2 junctions.
    #
    for ((j = 3; j <= 8; j++)) { # rows
        str=""
        for ((i = 3; i <= 31; i++)) { # columns
            if ((i % 2 == 0)); then
                b=LEFT+RIGHT # horizontal line
            else
                b=LEFT+RIGHT+UP+DOWN # cross
                ((i == 3)) && ((b &= ~LEFT)) # left edge
                ((i == 31)) && ((b &= ~RIGHT)) # right edge
                ((j == 3)) && ((b &= ~UP)) # top edge
                ((j == 8)) && ((b &= ~DOWN)) # bottom edge
            fi
            bstate[j * BW + i]=b
            str+=${dsp[b]}
        }
        cup_print $j 3 "$str"
    }
    for ((i = 1; i <= 5; i++)) { # reset bricks alive table
        for ((j = 1; j <= 14; j++)) {
            alive[(i + 1) * AW + j + 1]=1
        }
    }
    ballx=10 # initial ball coordinates
    bally=LMAR # and direction
    baldir=135
    cup_print $ballx $bally "$BALL" # display ball
    cup_print $BMAR $pdly "$BLANK$BLANK$BLANK" # blank out old paddle
    pdly=13 # initial paddle location
    cup_print $BMAR $((pdly - 1)) "$BLANK$PDL$PDL$PDL$BLANK" # display paddle
}

draw_frame() {
    local -i i
    puts "\e[2J" # erase screen
    $use_dwl && for ((i = 1; i <= 24; i++)) { # set screen to double-width
        puts "\e[${i};1H\e#6"
    }
    cup_print $((TMAR - 1)) $((LMAR - 1)) "$TOPBORDER" # display border around
    cup_print $((BMAR + 1)) $((LMAR - 1)) "$BOTBORDER" # playing area
    for ((i = TMAR; i <= BMAR; i++)) {
        cup_print $i $((LMAR - 1)) "$SIDE"
        cup_print $i $((RMAR + 1)) "$SIDE"
    }
}

# draws everything again (after ctrl-z and fg)
redraw() {
    local -i i j
    local str
    draw_frame
    for ((j = 3; j <= 8; j++)) { # bricks
        str=""
        for ((i = 3; i <= 31; i++)) { str+=${dsp[bstate[j * BW + i]]}; }
        cup_print $j 3 "$str"
    }
    draw_paddle
    ((ballx < BMAR && ballx >= TMAR)) && cup_print $ballx $bally "$BALL"
    oldsco=-1 oldpdl=-1 # main loop shows score and paddles left again
}

colide() {
#
#	this subroutine is called to process a collision between the ball
#	and a brick.  it blanks out the eliminated brick, updates the score,
#	and calculates the new (rebound) direction of motion for the ball.
#	(this code is extensively commented, but you nevertheless will
#	have no prayer of understanding it without taking pencil and graph
#	paper in hand and working out the concepts on paper).
#
    local -i tmp1 tmp2 tmp3 x y alivex alivey ai b=$((ballx * BW + bally))
#
#	calculate rebound direction based on surrounding blocks. the
#	direction the ball can go is based on what bricks are adjacent to
#	the one it hit.  its first choice is to continue along the same
#	horizontal component of motion and 'bounce' along the vertical
#	component. if that motion is blocked, its second choice is to continue
#	along the same vertical component, and 'bounce' along the horizontal.
#	if that is also blocked, its only remaining choice is to bounce back
#	opposite to its current direction (go where it came from).
#
    if ((motion == UP)); then # current direction is up
        baldir=180 # no problem-bounce down.
    elif ((motion == DOWN)); then # current direction is down
        baldir=0 # no problem-bounce up.
    else # current direction is an angle. calculate new one.
        ((tmp1 = bstate[b]))
        ((tmp2 = tmp1 & PREF[(motion - 1) * 3]))
        ((tmp3 = tmp1 & PREF[(motion - 1) * 3 + 1]))
        if ((tmp2 == 0 || tmp2 == UP || tmp2 == DOWN || tmp2 == LEFT || tmp2 == RIGHT)); then # option one is ok
            ((baldir = 180 - baldir))
            ((baldir < 0)) && ((baldir += 360))
        elif ((tmp3 == 0 || tmp3 == UP || tmp3 == DOWN || tmp3 == LEFT || tmp3 == RIGHT)); then # option two is ok
            ((baldir = 360 - baldir))
            ((baldir == 360)) && baldir=0
        else # neither option one or two is available, so option three
            ((baldir += 180))
            ((baldir >= 360)) && ((baldir -= 360))
        fi
    fi
#
#	a collision can only knock out one brick. a collision can be either
#	with a horizontal line, in which case it is unambiguous which brick
#	has been hit, or it can be with a corner, in which case we have to
#	make a decision which brick has been hit based on the angle of motion
#	and which bricks share the corner hit.  each brick consists of six
#	segments, four corners and two horizontal segments.  all six of
#	these can be shared with other bricks, so the decision whether to
#	blank them from the screen is based on whether the segments are
#	needed by other undestroyed bricks.  'alive' is an array containing
#	the status of each brick on the board. it is consulted to determine
#	the status of adjacent bricks.  'bstate' is used to maintain the
#	status of each screen location where bricks can be present.  if we
#	imagine ourselves in the center of a screen location, the up, down,
#	left, and/or right bits of bstate will be set based on whether there
#	still exists a brick segment along that direction.  thus a horizontal
#	line segment will cause bstate to be set to 'left+right', a lower
#	right corner will cause bstate to be set to 'up+left', etc.
#
    if ((bstate[b] == LEFT + RIGHT)); then # collision with horizontal
        x=ballx
        y=bally
    elif ((motion & UP)); then # collision is at a corner-find which block to kill
        if ((bstate[b] & DOWN)); then
            ((x = ballx + 1))
            if ((bstate[x * BW + bally] & LEFT)); then ((y = bally - 1)); else ((y = bally + 1)); fi
        elif ((motion & LEFT)); then
            x=ballx
            if ((bstate[b] & LEFT)); then ((y = bally - 1)); else ((y = bally + 1)); fi
        else
            x=ballx
            if ((bstate[b] & RIGHT)); then ((y = bally + 1)); else ((y = bally - 1)); fi
        fi
    else
        if ((bstate[b] & UP)); then
            ((x = ballx - 1))
            if ((bstate[x * BW + bally] & LEFT)); then ((y = bally - 1)); else ((y = bally + 1)); fi
        elif ((motion & LEFT)); then
            x=ballx
            if ((bstate[b] & LEFT)); then ((y = bally - 1)); else ((y = bally + 1)); fi
        else
            x=ballx
            if ((bstate[b] & RIGHT)); then ((y = bally + 1)); else ((y = bally - 1)); fi
        fi
    fi
#
#	x and y are the 'normalized' coordinates of the brick we hit.
#	thus, regardless of which of the six segments of a brick we
#	hit, x and y are positioned to the same relative location,
#	namely the center horizontal segment on either the top or the
#	bottom of the brick, depending on the ball's direction of motion.
#
    if ((motion & UP)); then ((alivex = x - 3)); else ((alivex = x - 2)); fi # get index to 'alive' table for this brick.
    ((alivey = (y - 2) / 2))
    ((ai = (alivex + 1) * AW + alivey + 1)) # alive(alivex,alivey) is alive[ai]
    ((alive[ai] != 0)) && ((score += 10 * (6 - alivex))) # increment score.
    alive[ai]=0 # this brick is now 'dead'
#
#	for each of the six brick locations, three of which are on this
#	row and three of which are on an adjacent row, calculate the
#	new bstate settings, and redisplay the new settings.
#
    if ((motion & UP)); then # set 3 bstates for this row
        ((alive[ai + AW] == 0)) && {
            bstate[x * BW + y]=0
            ((bstate[x * BW + y + 1] &= ~LEFT))
            ((bstate[x * BW + y - 1] &= ~RIGHT))
        }
        ((alive[ai - 1] == 0)) && ((bstate[x * BW + y - 1] &= ~UP))
        ((alive[ai + 1] == 0)) && ((bstate[x * BW + y + 1] &= ~UP))
    elif ((motion & DOWN)); then
        ((alive[ai - AW] == 0)) && {
            bstate[x * BW + y]=0
            ((bstate[x * BW + y + 1] &= ~LEFT))
            ((bstate[x * BW + y - 1] &= ~RIGHT))
        }
        ((alive[ai - 1] == 0)) && ((bstate[x * BW + y - 1] &= ~DOWN))
        ((alive[ai + 1] == 0)) && ((bstate[x * BW + y + 1] &= ~DOWN))
    fi
    # and display them. 'dsp' maps bstate settings into displayable characters
    cup_print $x $((y - 1)) "${dsp[bstate[x * BW + y - 1]]}${dsp[bstate[x * BW + y]]}${dsp[bstate[x * BW + y + 1]]}"
    if ((motion & UP)); then # same thing for 3 bstates on adjacent row
        ((x--))
        ((alive[ai - AW] == 0)) && {
            ((bstate[x * BW + y - 1] &= ~RIGHT))
            bstate[x * BW + y]=0
            ((bstate[x * BW + y + 1] &= ~LEFT))
        }
        ((alive[ai - 1] == 0)) && ((bstate[x * BW + y - 1] &= ~DOWN))
        ((alive[ai + 1] == 0)) && ((bstate[x * BW + y + 1] &= ~DOWN))
    elif ((motion & DOWN)); then
        ((x++))
        ((alive[ai + AW] == 0)) && {
            ((bstate[x * BW + y - 1] &= ~RIGHT))
            bstate[x * BW + y]=0
            ((bstate[x * BW + y + 1] &= ~LEFT))
        }
        ((alive[ai - 1] == 0)) && ((bstate[x * BW + y - 1] &= ~UP))
        ((alive[ai + 1] == 0)) && ((bstate[x * BW + y + 1] &= ~UP))
    fi
    cup_print $x $((y - 1)) "${dsp[bstate[x * BW + y - 1]]}${dsp[bstate[x * BW + y]]}${dsp[bstate[x * BW + y + 1]]}"
}

skip45() {
    # movements along any 45 degree slope are skipped one quarter of the time
    # Arguments: 1 - iteration number
    (($1 == 1 && balcyc == 2 || $1 == 2 && balcyc == 4))
}

balmov() {
#
#	this subroutine controls the motion of the ball. 'baldir' is the
#	angle of motion as measured from straight up. (45 is up and right,
#	180 is straight down, etc.)  'motion' is set according to which
#	components of motion (up, down, left, and right) are contained in
#	the current angle of motion, and is used for calculating rebounds.
#
    local -i i j olddir oldx oldy rbound pdlhit itmp
    ((++balcyc > 4)) && balcyc=1
    ((itmp = RANDOM * 5 / 32768)) # generate random number 0..4
#
#	clear display of ball at its current location
#
    ((ballx < BMAR && ballx >= TMAR)) && {
        if ((ballx > 2 && ballx < 9)); then
            cup_print $ballx $bally "${dsp[bstate[ballx * BW + bally]]}"
        else
            cup_print $ballx $bally "$BLANK"
        fi
    }
#
#	perform two motions of the ball in this call to balmov.  this
#	is necessary because some motions require the ball to move
#	like a knight in chess, and would appear erratic if displayed
#	at every location.  by only displaying every other location, the
#	motion of the ball always appears straight.  the only exceptions
#	to this are when the ball is at the top of the screen or about
#	to hit the player's paddle.  here we display both motions so the
#	player can 'see' the ball onto his paddle.
#
    for ((i = 1; i <= 2; i++)) {
        ((flag == 1)) && { # if we displayed the ball on first
            flag=0 # iteration of loop, blank it out.
            cup_print $ballx $bally "$BLANK"
        }
        olddir=baldir # remember old direction
        oldx=ballx # and old location
        oldy=bally
#
#	move the ball to its new location based on its current direction
#	of motion.  movements along any 45 degree slope are skipped one
#	quarter of the time, to pay some homage to the pythagorean theorem.
#
        case $baldir in
            0)   ((ballx--))
                 motion=UP ;;
            30)  ((ballx--))
                 ((i == 1)) && ((bally++))
                 motion=UPR ;;
            45)  skip45 $i && continue
                 ((ballx--, bally++))
                 motion=UPR ;;
            60)  ((i == 1)) && ((ballx--))
                 ((bally++))
                 motion=UPR ;;
            120) ((i == 1)) && ((ballx++))
                 ((bally++))
                 motion=DOWNR ;;
            135) skip45 $i && continue
                 ((ballx++, bally++))
                 motion=DOWNR ;;
            150) ((ballx++))
                 ((i == 1 && (ballx != BMAR || bally != pdly + 2))) && ((bally++))
                 motion=DOWNR ;;
            180) ((ballx++))
                 motion=DOWN ;;
            210) ((ballx++))
                 ((i == 1 && (ballx != BMAR || bally != pdly))) && ((bally--))
                 motion=DOWNL ;;
            225) skip45 $i && continue
                 ((ballx++, bally--))
                 motion=DOWNL ;;
            240) ((i == 1)) && ((ballx++))
                 ((bally--))
                 motion=DOWNL ;;
            300) ((i == 1)) && ((ballx--))
                 ((bally--))
                 motion=UPL ;;
            315) skip45 $i && continue
                 ((ballx--, bally--))
                 motion=UPL ;;
            330) ((ballx--))
                 ((i == 1)) && ((bally--))
                 motion=UPL ;;
        esac
#
#	if the ball comes to the paddle row from above the paddle, don't move
#	it sideways off the paddle. the original does this only for 150 and
#	210 degrees, so a ball at other angles could be shown right over the
#	edge of the paddle and then miss it.
#
        ((ballx == BMAR && oldx == BMAR - 1 && oldy >= pdly && oldy <= pdly + 2 &&
          (bally < pdly || bally > pdly + 2))) && bally=oldy
#
#	if the ball's new location coincides with a brick location,
#	call colide to perform the collision and calculate the rebound.
#
        ((ballx > 2 && ballx < 9 && bstate[ballx * BW + bally] != 0)) && {
            colide
            ((score % 2100 == 0)) && { # if we just killed last brick
                curtim=timer # on board, reset new board
                flush_screen
                snore 1
                start
                tick_reset
                return
            }
            break
        }
        rbound=0 # set if rebound required
        ((ballx <= TMAR && (baldir < 90 || baldir > 270))) && rbound=1 # rebound off top wall
        if ((bally <= LMAR)); then # rebound off left wall
            ((baldir > 180)) && rbound=2
        elif ((bally >= RMAR)); then # rebound off right wall
            ((baldir < 180)) && rbound=2
        fi
        pdlhit=0 # set if ball hits paddle.
        ((ballx == BMAR)) && { # ball is on paddle row.
            if ((bally <= LMAR)); then # force it within bounds
                ((bally = LMAR + 1))
            elif ((bally >= RMAR)); then
                ((bally = RMAR - 1))
            fi
            for ((j = 0; j <= 2; j++)) { # check if ball hits any of
                ((bally == pdly + j)) && { # the three paddle locations
                    ((pdlhit = j + 1))
                    ((baldir > 90 && baldir < 270)) && rbound=1 # if so, set rebound flag
                }
            }
        }
        ((ballx > BMAR)) && { # if ball has gone off bottom..
            ((pdlcnt--)) # decrement paddle count.
            curtim=timer # reset timer (used for calculating ball speed).
            puts "\a" # ring bell.
            ((pdlcnt == 0)) && { # if no paddles left, game over
                cup_print $((BMAR - 1)) 36 "GAME"
                cup_print $BMAR 36 "OVER"
                exit
            }
            ballx=10 # reset ball to initial loc.
            bally=LMAR
            baldir=135
            flush_screen
            snore 1
            tick_reset
            return
        }
        if ((rbound == 1)); then # if rebound off top or bottom
            ((baldir = 180 - baldir)) # calculate new direction
            ((baldir < 0)) && ((baldir += 360))
#
#	    if this is a rebound off a paddle, we occasionally select other
#	    than a 'true' rebound.  in general, a hit on the center of the
#	    paddle will lend itself to bouncing more vertically, and a hit
#	    on either edge of the paddle will lend itself to skewing in
#	    that direction.  we also occasionally skew straight up and down
#	    bouncing to keep ball from bouncing that way indefinitely.
#
            ((pdlhit > 0 && itmp > 1)) && { # if paddle hit...
                if ((pdlhit == 1 || (pdlhit == 2 && baldir > 0 && baldir < 90))); then
                    ((baldir -= 15)) # skew 15 degrees counterclockwise
                    case $baldir in
                        15) baldir=0 ;;
                        -15) baldir=330 ;;
                        285) baldir=300 ;;
                    esac
                elif ((pdlhit == 3 || (pdlhit == 2 && baldir > 270))); then
                    ((baldir += 15)) # skew 15 degrees clockwise
                    case $baldir in
                        15) baldir=30 ;;
                        75) baldir=60 ;;
                        345) baldir=0 ;;
                    esac
                fi
            }
        elif ((rbound == 2)); then # rebound off a side wall
            ((baldir = 360 - baldir)) # calculate new direction
            ((baldir == 360)) && baldir=0
        fi
        ((baldir == 0 && olddir == 180)) && { # this is the random skewing
            ((itmp = RANDOM * 4 / 32768)) # of straight up and down
            ((itmp == 2)) && baldir=30 # bouncing of the ball
            ((itmp == 3)) && baldir=330
        }
        ((i == 1 && (ballx == BMAR - 1 || ballx == TMAR))) && { # special case--
            cup_print $ballx $bally "$BALL" # display ball on first
            flag=1 # iteration of loop. mark special case.
            # on a VT100 at 9600 baud this position was visible while the
            # rest of the output was sent, a modern terminal would get it
            # erased in the same write, so show it for a moment (this does
            # not change cycle length, see wait_tick)
            flush_screen
            snore 0.03
        }
    }
    ((ballx < BMAR && ballx >= TMAR)) && cup_print $ballx $bally "$BALL" # if new ball location in range, display it.
}

read_keys() {
    # reads all pending keys, last direction key wins (like input AST in the original).
    # read -t 0 says a key is there, then read takes it: bash's timed read (-t 0.001) on a
    # terminal loses a key that comes just as its time runs out - about one in a hundred here
    local key
    while read -t 0 && IFS= read -r -s -n1 -d '' key; do
        case "$ka$kb$key" in
            "${esc_ch}"[[O]D) newdir=LEFT ;; # cursor key left
            "${esc_ch}"[[O]C) newdir=RIGHT ;; # cursor key right
            "${esc_ch}"[[O][AB]) ;; # other cursor keys are ignored
            *"${esc_ch}${esc_ch}") exit ;; # exit on 2 escapes
            *)
                case "$key" in
                    4|a|A|h|H) newdir=LEFT ;;
                    6|d|D|l|L) newdir=RIGHT ;;
                    q|Q) exit ;;
                esac
                ;;
        esac
        ka=$kb # preserve previous keys
        kb=$key
    done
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
    flush_screen # final screen is left as is (new lines scrolled in are single width)
    echo -ne "${G_OFF}\e[24;1H"
    show_cursor
    stty $stty_g # let's restore terminal state
    echo
}

main() {
    local -i itmp4 balidx
    local s pdldsp
    esc_ch=$'\x1b' ka='' kb=''
    stty_g=$(stty -g) # let's save terminal state
    trap at_exit EXIT
    trap exit INT TERM
    trap on_suspend TSTP
    trap on_resume CONT
    stty -echo -icanon
    hide_cursor
    echo -ne "$G_ON" # select graphics character set
    start # draw initial board
#
#	main control loop. only exit from this loop is
#	game ending or player typing q.
#
    while true; do # loop every cyctim clock ticks (4/60 sec)
        ((++cycle > 24)) && cycle=1 # (used to control ball speed)
        ((timer++))
        read_keys
        pdlmov # test for paddle motion
        ((itmp4 = score / 2100 + 1)) # speed of ball is based on
        ((itmp4 > 10)) && itmp4=10 # player's score and elapsed
        ((balidx = (timer - curtim) / INTRVL[itmp4 - 1] + 1)) # time since last speed change
        ((balidx > 7)) && balidx=7
        ((BALCTL[cycle - 1 + (balidx - 1) * 24] == 1)) && balmov # if ok on this cycle, move the ball.
        read_keys
        pdlmov # test for paddle motion.
        ((score != oldsco)) && { # display score if changed
            printf -v s "%6d" $score # from last display.
            cup_print 2 34 "$s"
            oldsco=score
        }
        ((pdlcnt != oldpdl)) && { # display number of paddles
            pdldsp="$BALL$BLANK$BALL" # if changed from last display
            ((pdlcnt == 2)) && pdldsp="$BALL$BLANK$BLANK"
            ((pdlcnt == 1)) && pdldsp="$BLANK$BLANK$BLANK"
            cup_print $BMAR 37 "$pdldsp"
            oldpdl=pdlcnt
        }
        flush_screen
        wait_tick 66667 # wait for end of this cycle
    done
}

main
