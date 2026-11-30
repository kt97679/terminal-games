#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev

# Centipede game written in pure bash
#
# This is a port of the CNTPED game by Glen Hoffing (RCA Government
# Communications Systems, 1982) written in RATFOR for PDP-11 running RSX-11M
# and distributed on the DECUS RSX83a tape. Original sources are in
# ../ftp.nvg.ntnu.no/pub/mirrors/metalab.unc.edu/computer-science/history/pdp-11/rsx/decus/rsx83a/312354/cen*
#
# Original game switched every line of the VT100 to double width, so the
# screen is 40 columns wide. By default every cell is drawn here as a
# character followed by a space. Use -w to get real double width lines
# (works in xterm).
#
# Keys: 1-9 (keypad layout) or cursor keys - move the gun, 5 - stop,
# space or any letter - fire, q or 2 escapes - quit.
#
# Original names of variables are kept to simplify comparison with the
# RATFOR code. Please note that like in the original X coordinates are rows
# and Y coordinates are columns.

set -u

usage() {
    echo "usage: $0 [-a] [-o] [-w] [-h]"
    echo "  -a  use plain ascii instead of VT100 graphic characters"
    echo "  -o  use original VT100 characters, even those missing in many fonts"
    echo "  -w  use VT100 double width lines (xterm) instead of spaced characters"
    echo "keys: 1-9 (keypad layout) or arrows - move gun, 5 - stop, space or letter - fire, q - quit"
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

declare -i MAXCNT=24 # maximum number of centipedes
# screen boundaries (gmar is the top of player's zone)
declare -i LMAR=2 RMAR=30 TMAR=2 BMAR=23 GMAR=18
# directionals
declare -i HALT=0 UP=1 DOWN=2 LEFT=4 RIGHT=8
declare -i UPL=10 UPR=9 DOWNL=12 DOWNR=11
declare -i W=32 # row stride of board tables (cntbrd, mshbrd, psnbrd)
declare -i S=13 # stride of centipede tables (cx, cy)

if $use_ascii; then
    GUNCHR="A" CBODY="@" MSHCHR="o" BULCHR="|" SPICHR="X" FLECHR="F"
    SCOCHR="S" PSNCHR="*" CLHEAD="<" CRHEAD=">" CDHEAD="V" DIECHR="+"
    HORIZ="-" VERT="|" URCOR="+" ULCOR="+" LLCOR="+" LRCOR="+" TRIGHT="+" TLEFT="+"
    G_ON="" G_OFF=""
else
    # VT100 special graphics characters: gun is an upside down T, centipede
    # body is a diamond, mushroom is a degree sign, bullet is a vertical line,
    # spider is pi, flea is a pound sign and scorpion is a HT symbol
    GUNCHR="v" CBODY='`' MSHCHR="f" BULCHR="x" SPICHR="{" FLECHR="}"
    SCOCHR="b" PSNCHR="*" CLHEAD="<" CRHEAD=">" CDHEAD="V" DIECHR="g"
    HORIZ="q" VERT="x" URCOR="k" ULCOR="l" LLCOR="m" LRCOR="j" TRIGHT="t" TLEFT="u"
    G_ON='\e(0' G_OFF='\e(B'
    # HT symbol (scorpion) is missing in many modern fonts, so its two
    # letters are printed instead (they fit in a cell 2 characters wide)
    $use_vt100_chars || { $use_dwl && SCOCHR="S" || SCOCHR="HT"; }
fi

if $use_dwl; then
    declare -i CELLW=1
    HORARY=""
    for ((i = LMAR; i <= RMAR; i++)) { HORARY+=$HORIZ; }
else
    declare -i CELLW=2
    HORARY=$HORIZ # line starts in the right half of the corner cell
    for ((i = LMAR; i <= RMAR; i++)) { HORARY+="$HORIZ$HORIZ"; }
fi

declare -i score=0 fresco=12000 timer=0 guncnt=3 board=0 first=0
declare -i oldsco=-1 oldcnt=-1 # score and guns left as shown on the screen
declare -i dircod=0 fircod=0 gunx guny
declare -i bulact=0 bulx=0 buly=0
declare -i fletim=0 fleact=0 flex=0 fley=0
declare -i spitim=0 spiact=0 spix=0 spiy=0 spilr=0
declare -i scotim=0 scoact=0 scox=0 scoy=0 scodir=0
declare -i cnttim=0 cntwav=0 zoncnt=30
declare -i cx=() cy=() clen=() cdir=() crise=() cbot=()
declare -i cntbrd=() mshbrd=() psnbrd=()
for ((i = 1; i <= MAXCNT; i++)) { clen[i]=0; }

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
    local s=$3
    ((CELLW == 2 && ${#s} == 1)) && s+=" " # whole cell is written (scorpion takes both characters)
    puts "\e[${1};$((($2 - 1) * CELLW + 1))H${s}"
}

hide_cursor() {
    echo -ne "\e[?25l"
}

show_cursor() {
    echo -ne "\e[?25h"
}

# character to display at board location (row, col) when nothing moves there
board_chr() {
    local -i b=$(($1 * W + $2))
    if ((mshbrd[b] == 0)); then
        chr=" "
    elif ((psnbrd[b] == 0)); then
        chr=$MSHCHR
    else
        chr=$PSNCHR
    fi
}

# display head of centipede i
show_head() {
    local -i i=$1 h=$(($1 * S + 1))
    if ((cdir[i] == LEFT)); then
        cup_print ${cx[h]} ${cy[h]} "$CLHEAD"
    elif ((cdir[i] == RIGHT)); then
        cup_print ${cx[h]} ${cy[h]} "$CRHEAD"
    else
        cup_print ${cx[h]} ${cy[h]} "$CDHEAD"
    fi
}

start() {
#
#	this subroutine provides the code necessary to begin a new board.
#	the first board consists of a single centipede 12 segments long,
#	the second consists of one 11-segment one and one 1-segment one,
#	the third consists of one 10-segment one and two 1-segment ones,
#	and so on until the twelfth board, which consists of 12 1-segment
#	ones. the twelfth board recycles to the first one.
#
    local -i i randx randy
    ((++board > 12)) && board=1 # set current board number
    ((cntwav = board - 1)) # number of centipedes to release
    if ((cntwav > 0)); then
        ((cnttim = timer + 50)) # next centipede time
    else
        cnttim=0
    fi
    ((spitim = timer + 30)) # initial spider time for this board
    for ((i = 1; i <= MAXCNT; i++)) {
        crise[i]=1 # set all centipedes to 'descend'
        cbot[i]=0 # clear 'hit bottom' flag
    }
    ((first == 0)) && { # first time call...
        first=1
        draw_frame
        gunx=BMAR # reposition gun
        ((guny = RMAR / 2))
        cup_print $gunx $guny "$GUNCHR"
        #
        # generate randomly located initial mushrooms
        #
        for ((i = 1; i <= 40; i++)) {
            ((randx = RANDOM * (GMAR - 1) / 32768 + TMAR))
            ((randy = RANDOM * (RMAR - LMAR + 1) / 32768 + LMAR))
            cup_print $randx $randy "$MSHCHR"
            mshbrd[randx * W + randy]=4
        }
    }
    ((clen[1] = 13 - board)) # initial centipede
    cdir[1]=RIGHT
    for ((i = 1; i <= clen[1]; i++)) {
        cx[S + i]=TMAR
        cy[S + i]=LMAR
    }
    show_head 1 # display him
}

draw_frame() {
    local -i i
    puts "\e[2J" # erase screen
    $use_dwl && for ((i = 1; i <= 24; i++)) { # set screen to double width
        puts "\e[${i};1H\e#6"
    }
    cup_print $((TMAR - 1)) $((LMAR - 1)) "$ULCOR$HORARY$URCOR" # draw lines around playing area
    cup_print $((BMAR + 1)) $((LMAR - 1)) "$LLCOR$HORARY$LRCOR"
    for ((i = TMAR; i <= BMAR; i++)) {
        cup_print $i $((RMAR + 1)) "$VERT"
        cup_print $i $((LMAR - 1)) "$VERT"
    }
    cup_print $((GMAR - 1)) $((LMAR - 1)) "$TRIGHT" # mark player zone boundary
    cup_print $((GMAR - 1)) $((RMAR + 1)) "$TLEFT"
}

# draws everything again (after ctrl-z and fg)
redraw() {
    local -i i j r c
    local chr s
    draw_frame
    for ((r = TMAR; r <= BMAR; r++)) { # mushrooms
        for ((c = LMAR; c <= RMAR; c++)) {
            ((mshbrd[r * W + c] > 0)) && {
                board_chr $r $c
                cup_print $r $c "$chr"
            }
        }
    }
    for ((i = 1; i <= MAXCNT; i++)) { # centipedes
        ((clen[i] == 0)) && continue
        for ((j = clen[i]; j > 1; j--)) {
            cup_print ${cx[i * S + j]} ${cy[i * S + j]} "$CBODY"
        }
        show_head $i
    }
    ((spiact == 1)) && cup_print $spix $spiy "$SPICHR"
    ((fleact == 1)) && cup_print $flex $fley "$FLECHR"
    ((scoact == 1)) && cup_print $scox $scoy "$SCOCHR"
    ((bulact == 1)) && cup_print $bulx $buly "$BULCHR"
    cup_print $gunx $guny "$GUNCHR"
    printf -v s "%7d" $score
    cup_print 2 33 "$s"
    printf -v s "GUNS:%2d" $((guncnt - 1))
    cup_print 24 34 "$s"
    oldsco=score oldcnt=guncnt
}

read_keys() {
    # reads all pending keys, like unsolicited input AST in the original:
    # direction keys set dircod, fire keys set fircod
    local key
    while read -t 0 && IFS= read -r -n1 -d '' key; do
        case "$ka$kb$key" in
            "${esc_ch}"[[O]A) dircod=UP ;; # cursor keys
            "${esc_ch}"[[O]B) dircod=DOWN ;;
            "${esc_ch}"[[O]C) dircod=RIGHT ;;
            "${esc_ch}"[[O]D) dircod=LEFT ;;
            *"${esc_ch}${esc_ch}") exit ;; # exit on 2 escapes
            *"${esc_ch}"|*"${esc_ch}"[[O]) ;; # beginning of escape sequence
            *)
                case "$key" in
                    1) dircod=DOWNL ;;
                    2) dircod=DOWN ;;
                    3) dircod=DOWNR ;;
                    4) dircod=LEFT ;;
                    6) dircod=RIGHT ;;
                    7) dircod=UPL ;;
                    8) dircod=UP ;;
                    9) dircod=UPR ;;
                    q|Q) exit ;;
                    [a-zA-Z\ ]) fircod=5 ;; # any alphabetic key or space fires
                    *) dircod=HALT ;; # other keys (including 5) stop
                esac
                ;;
        esac
        ka=$kb # preserve previous keys
        kb=$key
    done
}

gunmov() {
#
#	this subroutine controls the positioning of the player's gun.
#	this is done by moving the gun in the direction specified in
#	the variable 'dircod', which is set by read_keys.
#
    local -i newx newy
    read_keys
    ((dircod > HALT)) || return # motion requested?
    newx=gunx # save old gun coordinates
    newy=guny
    if ((dircod == UP)); then # update gunsight x,y coordinates
        ((newx = gunx - 1))
    elif ((dircod == DOWN)); then
        ((newx = gunx + 1))
    elif ((dircod == LEFT)); then
        ((newy = guny - 1))
    elif ((dircod == RIGHT)); then
        ((newy = guny + 1))
    elif ((dircod == UPL)); then
        ((newx = gunx - 1, newy = guny - 1))
    elif ((dircod == UPR)); then
        ((newx = gunx - 1, newy = guny + 1))
    elif ((dircod == DOWNL)); then
        ((newx = gunx + 1, newy = guny - 1))
    elif ((dircod == DOWNR)); then
        ((newx = gunx + 1, newy = guny + 1))
    fi
#
#	if new position is outside of legal limits, correct it.
#
    if ((newx < GMAR)); then # too far to top of screen
        newx=GMAR
    elif ((newx > BMAR)); then # too far to bottom of screen
        newx=BMAR
    fi
    if ((newy < LMAR)); then # too far to left of screen
        newy=LMAR
    elif ((newy > RMAR)); then # too far to right of screen
        newy=RMAR
    fi
    ((mshbrd[newx * W + newy] == 0)) && { # mushrooms block the gun
        dircod=HALT # clear motion indicator
        cup_print $gunx $guny " " # blank out current display of gunsight
        gunx=newx
        guny=newy
        cup_print $gunx $guny "$GUNCHR" # display gun at new location
        colide # check for collision with gun
    }
}

fire() {
#
#	this subroutine controls the firing of the gun.
#	if there is not already a bullet on the screen, a new one is fired.
#
    fircod=0 # clear 'fire bullet' code
    ((bulact == 1)) && return # bullet already on screen
    ((bulx = gunx - 1)) # set initial bullet coordinates
    buly=guny
    bulact=1 # bullet on screen
}

bullet() {
#
#	this subroutine controls the motion of a bullet on the screen.
#	it calls bulcol to test for and control collisions with targets.
#
    bulcol # check for collisions
    ((bulact == 0)) && return # bullet has hit something
    cup_print $bulx $buly " " # blank out old bullet location
    ((bulx--)) # and move bullet up one space
    ((bulx < TMAR)) && { # bullet off top of screen
        bulact=0
        return
    }
    bulcol # check for collisions at new loc.
    ((bulact != 0)) && cup_print $bulx $buly "$BULCHR" # display bullet at new location
}

bulcol() {
#
#	this subroutine controls collisions between bullets and targets.
#
    local -i i j k l newlen icount itmp b=$((bulx * W + buly))
    local chr
#
#	check if current bullet location collides with mushroom
#
    ((mshbrd[b] > 0)) && {
        bulact=0
        ((--mshbrd[b] == 0)) && {
            psnbrd[b]=0
            ((score += 1))
        }
    }
#
#	check if current bullet location collides with centipede(s)
#
    for ((i = 1; i <= MAXCNT; i++)) { # loop through centipede table entries
        ((clen[i] == 0)) && continue # unused entry
        for ((j = 1; j <= clen[i]; j++)) { # loop through links for this entry
            ((bulx == cx[i * S + j] && buly == cy[i * S + j])) || continue
            bulact=0 # collision
            mshbrd[b]=4 # create mushroom in mushroom table
            cntbrd[b]=0 # clear centipede board at this loc
            if ((j == 1)); then # collision with centipede head
                ((score += 100)) # increment score
                ((clen[i]--)) # 'shorten' centipede
                ((clen[i] > 0)) && { # if length not zero
                    for ((k = 1; k <= clen[i]; k++)) { # update links in centipede table
                        cx[i * S + k]=${cx[i * S + k + 1]}
                        cy[i * S + k]=${cy[i * S + k + 1]}
                    }
                    show_head $i # display new centipede head
                }
            else # collision with centipede body
                ((score += 10)) # increment score
                ((newlen = clen[i] - j))
                ((clen[i] = j - 1))
                ((newlen > 0)) && {
                    for ((k = 1; k <= MAXCNT; k++)) { # find empty slot in centipede table
                        ((clen[k] > 0)) && continue
                        for ((l = 1; l <= newlen; l++)) { # move new centipede links to this slot
                            cx[k * S + l]=${cx[i * S + l + j]}
                            cy[k * S + l]=${cy[i * S + l + j]}
                        }
                        clen[k]=newlen # new centipede length
                        cdir[k]=${cdir[i]} # new centipede direction of motion
                        crise[k]=${crise[i]} # new centipede ascend or descend
                        cbot[k]=${cbot[i]} # new centipede hit bottom flag
                        show_head $k # display new centipede head
                        break
                    }
                }
            fi
            # the original kept checking the remaining (now stale) links of
            # this centipede, which could make it grow again when several
            # segments shared the square that was hit
            break
        }
    }
#
#	check if current bullet location collides with spider
#
    ((spiact == 1 && bulx == spix && buly == spiy)) && {
        bulact=0
        spiact=0
        ((spitim = timer + 30)) # schedule next spider
        ((itmp = gunx - spix))
        ((itmp < 0)) && itmp=0
        if ((itmp < 2)); then # increment score
            ((score += 900))
            cup_print $bulx $buly "9"
        elif ((itmp < 4)); then
            ((score += 600))
            cup_print $bulx $buly "6"
        else
            ((score += 300))
            cup_print $bulx $buly "3"
        fi
        flush_screen
        snore 0.2 # pause 200 milliseconds
        tick_reset
    }
#
#	check if current bullet location collides with flea
#
    ((fleact == 1 && flex == bulx && fley == buly)) && {
        bulact=0
        fleact=0
        icount=0
        for ((i = GMAR; i <= BMAR; i++)) { # next scheduled flea time depends
            for ((j = LMAR; j <= RMAR; j++)) { # on number of mushrooms in player zone
                ((mshbrd[i * W + j] > 0)) && ((icount++))
            }
        }
        if ((icount < 5)); then # schedule next flea
            ((fletim += 20))
        else
            ((fletim += 200))
        fi
        ((score += 200)) # increment score
    }
#
#	check if current bullet location collides with scorpion
#
    ((scoact == 1 && scox == bulx && scoy == buly)) && {
        bulact=0
        scoact=0
        ((scotim += 200)) # schedule next scorpion
        ((score += 1000)) # increment score
    }
#
#	if bullet hit something, display appropriate character
#
    ((bulact == 0)) && {
        board_chr $bulx $buly
        cup_print $bulx $buly "$chr"
    }
}

cntmov() {
#
#	this subroutine controls the motion of centipedes. centipedes
#	move across the screen until they hit either the edge or a
#	mushroom. at this point they drop down a row and reverse direction,
#	unless the mushroom is poisoned. a poison mushroom causes them
#	to drop straight down until the next to the last row of the display,
#	at which point they resume normal motion.
#
    local -i i j newx newy tmpx tmpy n
    local chr
    for ((i = 1; i <= MAXCNT; i++)) { # search centipede table
        ((clen[i] == 0)) && continue # not an active centipede
        newx=${cx[i * S + 1]} # current coordinates of head
        newy=${cy[i * S + 1]} # of centipede
        ((clen[i] > 1)) && cup_print $newx $newy "$CBODY" # replace centipede head with centipede body
#
#	  blank out old tail of centipede
#
        tmpx=${cx[i * S + clen[i]]}
        tmpy=${cy[i * S + clen[i]]}
        ((n = tmpx * W + tmpy))
        ((cntbrd[n] > 0)) && ((cntbrd[n]--)) # decrement centipede count
        ((cntbrd[n] == 0)) && { # if no other centipede here...
            board_chr $tmpx $tmpy
            cup_print $tmpx $tmpy "$chr"
        }
#
#	  advance head of centipede
#
        if ((cdir[i] == LEFT)); then # motion is to left
            ((newy--)) # check for bumping into something
            ((n = newx * W + newy))
            ((newy < LMAR || mshbrd[n] > 0 || cntbrd[n] > 0)) && {
                cdir[i]=RIGHT # new motion is to right
                ((psnbrd[n] == 1 && newy >= LMAR)) && {
                    cdir[i]=DOWN # hit poison mushroom
                    crise[i]=1 # descend
                    psnbrd[n]=0 # 'unpoison' mushroom
                    cup_print $newx $newy "$MSHCHR"
                }
                ((newy++)) # restore y-coordinate
                ((newx += crise[i])) # ascend or descend one row
            }
        elif ((cdir[i] == RIGHT)); then # motion is to right
            ((newy++)) # check for bumping into something
            ((n = newx * W + newy))
            ((newy > RMAR || mshbrd[n] > 0 || cntbrd[n] > 0)) && {
                cdir[i]=LEFT # new motion is to left
                ((psnbrd[n] == 1 && newy <= RMAR)) && {
                    cdir[i]=DOWN # hit poison mushroom
                    crise[i]=1 # descend
                    psnbrd[n]=0 # 'unpoison' mushroom
                    cup_print $newx $newy "$MSHCHR"
                }
                ((newy--)) # restore y-coordinate
                ((newx += crise[i])) # ascend or descend one row
            }
        elif ((cdir[i] == DOWN)); then # motion is down
            ((newx++))
            if ((newx > BMAR)); then # revert to normal motion
                if ((newy < 20)); then # left half of board - right motion
                    ((newy++))
                    cdir[i]=RIGHT
                else # right half of board - left motion
                    ((newy--))
                    cdir[i]=LEFT
                fi
            else # zigzag between two columns
                if ((newy % 2 == 0)); then
                    ((newy--))
                else
                    ((newy++))
                fi
                if ((newy < LMAR)); then
                    newy=LMAR
                elif ((newy > RMAR)); then
                    newy=RMAR
                fi
            fi
        fi
        if ((newx > BMAR)); then # if we have descended off bottom
            ((newx = BMAR - 1)) # of board, start ascending
            crise[i]=-1
            cbot[i]=1
        elif ((newx < GMAR && crise[i] == -1)); then # if ascended to top
            ((newx = GMAR + 1)) # of player zone, start descending
            crise[i]=1
        fi
#
#	  update centipede coordinates and centipede board
#
        for ((j = clen[i]; j > 1; j--)) {
            cx[i * S + j]=${cx[i * S + j - 1]}
            cy[i * S + j]=${cy[i * S + j - 1]}
        }
        cx[i * S + 1]=newx
        cy[i * S + 1]=newy
        ((cntbrd[newx * W + newy]++))
        show_head $i # display new centipede head
        gunmov # check for player's gun motion
        ((fircod > 0)) && fire # check for fired bullet
        ((bulact == 1)) && bullet # process bullet motion
    }
}

flea() {
#
#	this subroutine controls the actions of a flea. the flea drops
#	straight down and randomly leaves behind mushrooms.
#
    local -i itmp i j icount b=$((flex * W + fley))
    local chr
    ((RANDOM % 2 == 1)) && return # return without motion half the time
    ((itmp = RANDOM * 5 / 32768)) # itmp is in range 0-4
#
#	drop mushroom 20% of the time if above player's zone,
#	and 40% of the time if in his zone.
#
    if ((itmp == 0 && flex < BMAR)); then
        mshbrd[b]=4 # set mushroom board
        if ((psnbrd[b] == 1)); then
            cup_print $flex $fley "$PSNCHR"
        else
            cup_print $flex $fley "$MSHCHR"
        fi
    elif ((itmp == 1 && flex < BMAR && flex > GMAR)); then
        mshbrd[b]=4 # set mushroom board
        cup_print $flex $fley "$MSHCHR"
    else # redisplay what was here before...
        board_chr $flex $fley
        cup_print $flex $fley "$chr"
    fi
    ((flex++)) # drop flea one row
    ((flex > BMAR)) && { # disappear if at bottom of screen
        fleact=0
        icount=0
        for ((i = GMAR; i <= BMAR; i++)) { # if less than five mushrooms in player
            for ((j = LMAR; j <= RMAR; j++)) { # zone, next flea will appear in 20
                ((mshbrd[i * W + j] > 0)) && ((icount++)) # cycles, else in 200 cycles.
            }
        }
        if ((icount < 5)); then
            ((fletim = timer + 20))
        else
            ((fletim = timer + 200))
        fi
        return
    }
    cup_print $flex $fley "$FLECHR" # display flea at new location
}

# spider motion tables (index is random number 0-3)
declare -i XLADD=(-1 -1 1 1) YLADD=(0 -1 -1 0) XRADD=(-1 -1 1 1) YRADD=(0 1 1 0)

spider() {
#
#	this subroutine controls the actions of a spider
#
#	randomly select new spider motion. if spider unable to move to
#	that location return.  clear out any mushroom at that location.
#
    local -i randx randy newx newy b
    ((randx = RANDOM % 4)) # random number in range 0-3
    ((randy = RANDOM % 4)) # random number in range 0-3
    if ((spilr == LEFT)); then # spider is travelling to left...
        ((newx = spix + XLADD[randx]))
        ((newy = spiy + YLADD[randy])) # select a random motion
    else # spider is travelling right...
        ((newx = spix + XRADD[randx]))
        ((newy = spiy + YRADD[randy])) # select a random motion
    fi
    ((newy < LMAR || newy > RMAR)) && { # if off edge of screen, end of spider
        cup_print $spix $spiy " "
        spiact=0
        ((spitim = timer + 30)) # next spider in 30 cycles
        return
    }
#
#	test if legal for spider to move to new location
#
    ((newx < GMAR || newx > BMAR)) && return # can't move out of player's zone
    ((b = newx * W + newy))
    ((cntbrd[b] > 0)) && return # can't move into centipede
    ((mshbrd[b] > 0)) && { # can't move into mushroom
        mshbrd[b]=0 # clear mushroom at this location
        cup_print $newx $newy " "
        return
    }
#
#	erase spider at old location and display spider at new location.
#
    cup_print $spix $spiy " "
    spix=newx
    spiy=newy
    cup_print $spix $spiy "$SPICHR"
}

scorpi() {
#
#	this subroutine controls the actions of a scorpion. the scorpion
#	moves across the screen and poisons those mushrooms he contacts.
#
    local -i b=$((scox * W + scoy))
    if ((mshbrd[b] > 0)); then # mushroom is here
        psnbrd[b]=1 # poison it.
        cup_print $scox $scoy "$PSNCHR"
    else
        cup_print $scox $scoy " "
    fi
    if ((scodir == LEFT)); then # move scorpion one square
        ((scoy--)) # left or right, depending
    else # on his direction of travel
        ((scoy++))
    fi
    ((scoy < LMAR || scoy > RMAR)) && { # if off side of board, it
        scoact=0 # is the end of scorpion.
        ((scotim = timer + 200)) # next scorpion in 200 cycles
        return
    }
    cup_print $scox $scoy "$SCOCHR" # display scorpion on screen
}

releas() {
#
#	this subroutine controls the release of new centipedes,
#	fleas, spiders, and scorpions onto the screen.
#
    local -i i rand h
#
#	centipedes (the first centipede of a board is released by subroutine
#	'start'.  all centipedes after the first are one segment long)
#
    ((cnttim > 0 && cnttim <= timer)) && {
        ((rand = RANDOM % 2))
        for ((i = 1; i <= MAXCNT; i++)) { # search centipede table for empty slot
            ((clen[i] != 0)) && continue # this slot in use
            ((h = i * S + 1))
            if ((cntwav > 0)); then
                cx[h]=TMAR # centipede starts at top of screen
            else
                cx[h]=GMAR # centipede starts at top of playerzone
            fi
            clen[i]=1 # centipede is one segment long
            crise[i]=1 # and descending
            if ((rand == 0)); then # start at right or left edge (random)
                cy[h]=LMAR
                cdir[i]=RIGHT
            else
                cy[h]=RMAR
                cdir[i]=LEFT
            fi
            show_head $i # display it
            break
        }
        if ((cntwav > 0)); then # release another centipede
            if ((score > 40000)); then # from top of screen.
                zoncnt=10 # zoncnt is used to time releases
            elif ((score > 30000)); then # based on the player's score.
                zoncnt=15 # when all centipedes of this board
            elif ((score > 20000)); then # have been released and reached bottom
                zoncnt=20 # of player's zone, new ones are
            elif ((score > 10000)); then # released from the top of the zone.
                zoncnt=25
            else
                zoncnt=30
            fi
            ((cntwav--)) # cntwav is the number of centipedes
            if ((cntwav > 0)); then # left to be released from screen top.
                ((cnttim = timer + zoncnt - 5))
            else
                cnttim=0 # last centipede from top of screen
            fi
        else # all centipedes have been released.
            ((zoncnt > 0)) && ((zoncnt--)) # calculate release time for next
            ((cnttim = timer + (zoncnt / 5 + 1) * 10)) # centipede in player's zone.
        fi
    }
#
#	flea
#
    ((fletim > 0 && fleact == 0 && fletim <= timer)) && {
        flex=TMAR # start at top of screen
        ((fley = RANDOM * (RMAR - LMAR + 1) / 32768 + LMAR)) # random column
        fleact=1
        cup_print $flex $fley "$FLECHR" # display him
    }
#
#	spider
#
    ((spitim > 0 && spiact == 0 && spitim <= timer)) && {
        spix=GMAR
        if ((RANDOM % 2 == 0)); then # moves right to left or left to right
            spiy=LMAR # (random)
            spilr=RIGHT
        else
            spiy=RMAR
            spilr=LEFT
        fi
        spiact=1
        cup_print $spix $spiy "$SPICHR" # display him
    }
#
#	scorpion
#
    ((scotim > 0 && scoact == 0 && scotim <= timer)) && {
        ((scox = RANDOM * 9 / 32768 + TMAR + 1)) # scorpion appears on top ten rows
        if ((RANDOM % 2 == 0)); then # (except not on very top row)
            scoy=LMAR # moves right to left or left to right
            scodir=RIGHT # (random)
        else
            scoy=RMAR
            scodir=LEFT
        fi
        cup_print $scox $scoy "$SCOCHR" # display him
        scoact=1
    }
}

game_over() {
    local s
    printf -v s "%7d" $score
    cup_print 2 33 "$s"
    cup_print $gunx $guny "$DIECHR"
    cup_print 24 32 "GAME OVER"
    puts "\a\a\a"
    exit
}

colide() {
#
#	this subroutine processes collisions between the player's gun
#	and centipedes, mushrooms, spiders, fleas, and/or scorpions.
#
    local -i i j die=0 b
    local chr
#
#	test for collision with centipede
#
    for ((i = 1; i <= MAXCNT && die == 0; i++)) {
        ((clen[i] == 0)) && continue
        for ((j = 1; j <= clen[i]; j++)) {
            ((cx[i * S + j] == gunx && cy[i * S + j] == guny)) && {
                die=1
                break
            }
        }
    }
#
#	test for collision with spider or flea
#
    ((spiact == 1 && spix == gunx && spiy == guny)) && die=1
    ((fleact == 1 && flex == gunx && fley == guny)) && die=1
#
#	if collision has occurred, show collision, repair mushrooms,
#	clear centipedes from board, and restart if guns remain.
#
    ((die == 0)) && return
    ((guncnt--))
    for ((i = 1; i <= BMAR; i++)) { # repair damaged mushrooms
        for ((j = 1; j <= RMAR; j++)) {
            ((b = i * W + j))
            ((mshbrd[b] > 0)) && {
                ((mshbrd[b] < 4)) && {
                    mshbrd[b]=4
                    ((score += 5))
                }
                ((psnbrd[b] == 1)) && {
                    psnbrd[b]=0
                    cup_print $i $j "$MSHCHR"
                }
            }
        }
    }
    ((score >= fresco)) && {
        ((guncnt++))
        ((fresco += 12000))
    }
    ((guncnt == 0)) && game_over # out of guns - game over
    for ((i = 1; i <= MAXCNT; i++)) { # clear board of centipedes
        ((clen[i] == 0)) && continue
        for ((j = 1; j <= clen[i]; j++)) {
            cntbrd[cx[i * S + j] * W + cy[i * S + j]]=0
            # the original checked mshbrd(i,j) here instead of mushroom
            # at location of the segment
            board_chr ${cx[i * S + j]} ${cy[i * S + j]}
            cup_print ${cx[i * S + j]} ${cy[i * S + j]} "$chr"
        }
        clen[i]=0
    }
    ((spiact == 1)) && { # clear spider
        spiact=0
        cup_print $spix $spiy " "
    }
    ((fleact == 1)) && { # clear flea
        fleact=0
        cup_print $flex $fley " "
    }
    cup_print $gunx $guny "$DIECHR"
    puts "\a\a\a"
    flush_screen
    snore 2
    cup_print $gunx $guny " "
    mshbrd[gunx * W + guny]=0
    gunx=BMAR
    ((guny = RMAR / 2))
    cup_print $gunx $guny "$GUNCHR"
    start # start new board
    tick_reset
}

# true if attacking creatures move during this cycle (depends on difficulty)
creatures_move() {
    ((diff == 1 && timer % 3 == 0 || diff == 2 && timer % 2 == 0 ||
      diff == 3 && timer % 3 != 0 || diff == 4 && timer % 6 != 0 || diff > 4))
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
    local -i i itmp jtmp diff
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
    start
#
#	main control loop. only exit from this loop
#	is game ending or player typing q.
#
    while true; do # loop every cyctim clock ticks (6/60 sec)
        ((timer++))
        ((fletim == 0 && score > 5000)) && ((fletim = timer + 10)) # schedule first flea
        ((scotim == 0 && score > 10000)) && ((scotim = timer + 10)) # schedule first scorpion
        gunmov # move gun as directed
        ((fircod > 0)) && fire # fire gun as directed
        ((bulact == 1)) && bullet # control fired bullet
#
#	  set difficulty level based on current score
#
        ((diff = score / 12000 + 1))
#
#	  control attacking creatures
#
        creatures_move && {
            cntmov # centipedes
            ((fircod > 0)) && fire
            ((bulact == 1)) && bullet
        }
        ((fleact == 1)) && {
            flea # flea
            ((fircod > 0)) && fire
            ((bulact == 1)) && bullet
        }
        ((spiact == 1)) && creatures_move && {
            spider # spider
            ((fircod > 0)) && fire
            ((bulact == 1)) && bullet
        }
        ((scoact == 1 && timer % 2 == 0)) && {
            scorpi # scorpion
            ((fircod > 0)) && fire
            ((bulact == 1)) && bullet
        }
#
#	  check for collision with gun
#
        colide
#
#	  release any new creatures whose time has come
#
        releas
#
#	  check for all centipedes destroyed or reached bottom of screen
#
        itmp=0
        jtmp=0
        for ((i = 1; i <= MAXCNT; i++)) { # search centipede table
            ((clen[i] == 0)) && continue # inactive
            itmp=1 # active
            ((cbot[i] == 0)) && jtmp=1 # has not reached bottom of screen
        }
        ((itmp == 0 && cntwav == 0)) && { # all centipedes are destroyed
            start # new board
            flush_screen
            wait_tick 100000
            continue
        }
        ((jtmp == 0 && cnttim == 0)) && ((cnttim = timer + 20)) # start new centipede timer
#
#	  display updated score
#
        ((timer % 10 == 0)) && { # display every tenth cycle
            ((score != oldsco)) && {
                printf -v s "%7d" $score
                cup_print 2 33 "$s"
                oldsco=score
                ((score >= fresco)) && { # check if time for a free gun
                    ((fresco += 12000))
                    ((guncnt++))
                }
            }
            ((guncnt != oldcnt)) && { # display number of guns remaining
                printf -v s "GUNS:%2d" $((guncnt - 1))
                cup_print 24 34 "$s"
                oldcnt=guncnt
            }
        }
        flush_screen
        wait_tick 100000 # wait for end of this cycle
    done
}

main
