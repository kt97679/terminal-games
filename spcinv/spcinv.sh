#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev

# SPACE INVADERS written in pure bash
#
# The original is a SPACE INVADERS for RT-11 in MACRO-11; its source names J. C. Venn, 24-MAR-80;
# the VT52 by Mike Brook, 04-JUL-80; the VT100 by Ken Bell, 18-JAN-81; levels of expertise, a new
# random number generator, the fast spaceship and more by Steve Brecher, 09-MAR-82 and 10-MAR-82.
# It came to Soviet PDP-11 clones: SPCINV.SAV, its VT52 build, is on the disk images rk6.dsk and
# rt11_symbol_games.dsk, and the second has its source, SPCINV.MAC. This version is that source
# routine by routine, with its names. With -o the screen goes out as the original's did: a tick's
# output at a time, through the same 4800-baud line and as fast as the line sent it, the program
# held up by the line, the cursor seen. By default it is smoothed: each tick drawn at once, the
# cursor hidden, the ticks evenly spaced at the pace the line gave on the average.
#
# Six rows of eight invaders march and drop bombs; your base fires up at them from behind six
# barriers. 30 points for the top row down to 5 for the bottom one, 50-200 for a spaceship (200
# more for a fast one). A wave shot, the next comes, faster to bomb, and you get a base more.
#
# Keys: , and . (or the left and right arrows) move the base, Space (or the up arrow) stops it
# and fires, another key (or the down arrow) stops it; Q - the sound off and on; Esc - the end.
# After a game Return plays again, Esc quits. Ctrl-Z suspends, Ctrl-C quits.

set -u
export LC_ALL=C

usage() {
    echo "usage: $0 [-o] [-b baud] [-t ticks] [-h]"
    echo "  -o        the original's way: the screen at the line's pace, the cursor seen, the game held up"
    echo "            by the line (by default: each tick drawn at once, smoothly, at the line's average pace)"
    echo "  -b baud   the terminal line's speed: 4800 (the default, the DVK's), 9600, ...; 0 - no limit"
    echo "  -t ticks  the clock's ticks a second: 50 (the default, RT-11 on a DVK) or 60 (DEC's in the US)"
    echo "keys: , . or arrows - move, Space or up - fire, Q - sound, Esc - end; then Return - again, Esc - quit"
    exit 0
}

declare -i BAUD=4800 HZ=50 ORIG=0
while getopts ":b:t:oh" opt; do
    case $opt in
        o) ORIG=1 ;;
        b) [[ $OPTARG =~ ^[0-9]{1,6}$ ]] || usage; BAUD=10#$OPTARG ;;
        t) [[ $OPTARG == 50 || $OPTARG == 60 ]] || usage; HZ=$OPTARG ;;
        *) usage ;;
    esac
done

# For tests: SPCINV_TEST=1 runs the program on a script from stdin instead of the clock and the
# keyboard, and prints its output as the VT52 got it, with \037 at every reading of the clock
# (.GTIM). Lines: "C n" the clock's first reading (ticks); "P n" the highest score on the disk;
# "k c" a character (its code) for the next .TTYIN; "t i c" the character .TTINR gives in the
# loop that reads the clock the i-th time; "e i" stop at the i-th reading. Every reading of the
# clock is one tick later than the one before, so every pass of the loop is a tick. A .TTYIN
# takes the next "k" line, dropping the "t" ones before it; .TTINR looks at the first "t" line
# left (past the "k" ones), dropping it if its time has gone.
TEST=${SPCINV_TEST:-0}
HIGH_FILE=${HOME:-.}/.spcinv

declare -a CHR=()
init_chr() { local -i n; local h; for ((n = 1; n < 256; n++)); do printf -v h '%02x' $n; printf -v 'CHR[n]' "\\x$h"; done; }

# ---------------------------------------------------------------------- the program's data
NBASES=3 CTIME=1 NTIMES=4 BSLEEP=5 WTIME=120 NSHIP=100 SSLEEP=60 NROWS=6 NCOLS=8 TOP=5 # TOP: a row
declare -ia BARR=() ROWY=() COLCNT=() INV=() BOMBX=() BOMBY=() BOMBS=() UPX=() UPY=()
declare -ia PNTS=(30 25 20 15 10 5) SPNTS=(50 100 150 200)
BCHAR=(' ' '-' '+' '*' '#')
STRNG=4
declare -i NMIM1=2 NBOM1=0 SEED=0 PRVMAX=0 POINTS=0 NLIVES=0 FMASK=0 BMASK=0 TWO=0 FOUR=0 DEADB=0 VMOVE=0
declare -i EFLAG=0 BFLAG=0 SHIPX=0 DEAD=-1 OKFIRE=1 SHIPM=0 NUMINV=0 BASEX=0 WLIMIT=0 TROW=0 TCOUNT=0
declare -i SCOUNT=0 HMOVE=0 BELL=7 TIME=4 INSW=0 CLOCK=0 R0=0 R1=0 R2=0 R3=0 R5=0
BSUB=''                    # the base's way: BASEL, BASER or none
IN1='/' IN5='\'
SLOSHP=$'\b -=O=- ' FASSHP=$'\b\b  =*>>>' FASSHPL='<<<*=  '
SHIPIC=$SLOSHP
TITLE1='SPACE INVADERS!       '
TITLE2='Bases:      Score:          Highest: '
AMSG='Press RETURN to play again, ESC to quit:  '
EXPMSG=$'\r\nSPACE INVADERS!  Beginner, Intermediate, or Expert? (B/I/E): '
HLPMSG=$'\r\n\n''The "," (lowercase "<") key moves left;'$'\r\n\n''The "." (lowercase ">") key moves right;'$'\r\n\n'
HLPMSG+='Press the spacebar to stop and fire;'$'\r\n\n''"Q" toggles sound effects off/on (for those late night '
HLPMSG+='sessions);'$'\r\n\n''Press any other key to stop without firing;'$'\r\n\n'
HLPMSG+='Insert quarter in nearest programmer and press RETURN to start game: '
CLRSCR=$'\eH\eJ' CSUP=$'\eA\b' CSDN=$'\n\b'
BASE=$'\b -- -- ' EXPLD='*****' BLNK='     ' MISSLE='!' BOMB='O'
BUF=''                     # BUFF: what the next DISP prints

# ---------------------------------------------------------------------- output
cp() { BUF+=$'\eY'${CHR[(($2 & 255) + 31) & 255]}${CHR[(($1 & 255) + 31) & 255]}; } # .CP X,Y

bnw2a() { # BNW2A$ VALUE WIDTH: the value in WIDTH digits, leading ones as spaces (or zeros, WIDTH < 0)
    local -i r0=$1 r3=$2 started=0 r5 r1 i lead=32
    local -ia vals=(10000 1000 100 10 1 0)
    ((r3 < 0)) && ((r3 = -r3, lead = 48))
    ((r3)) || return 0
    for ((i = 5 - r3; ; i++)); do
        r1=vals[i]
        ((r1)) || break
        r5=0
        while ((r0 >= r1)); do ((r0 -= r1, r5++)); done
        if ((started || r5)); then
            started=1 r5+=48
        elif ((r3 == 1 || vals[i + 1] == 0)); then
            r5+=48
        else
            r5=lead
        fi
        BUF+=${CHR[r5 & 255]}
        ((--r3)) || break
    done
}

disp() { # DISP: the cursor on the base, the buffer out
    cp $((BASEX + 2)) 24
    out "$BUF"
    BUF=''
}

score() { cp 43 2; bnw2a $POINTS 5; dlives; }
dlives() { cp 31 2; bnw2a $NLIVES 3; }
blank() { BUF+=$BLNK; }
explod() { BUF+=${CHR[BELL]}$EXPLD; }
dspbas() { cp $BASEX 24; BUF+=$BASE; }
clrbas() { cp $BASEX 24; blank; }

rand() { ((R0 = (SEED * 2053 + 13849) & 0xffff, SEED = R0)); } # 2053 * seed + 13849, mod 2^16

# ---------------------------------------------------------------------- the routines
basel() { ((BASEX <= 8)) && { BSUB=''; return; }; ((BASEX--)); dspbas; }
baser() { ((BASEX >= 71)) && { BSUB=''; return; }; ((BASEX++)); dspbas; }

fire() {
    local -i r5
    ((OKFIRE)) || return 0
    for ((r5 = NMIM1; r5 >= 0; r5--)); do
        ((UPX[r5])) && continue
        ((BASEX < 8)) && return 0
        ((UPX[r5] = (BASEX + 2) & 255, UPY[r5] = 24, OKFIRE = 0))
        return 0
    done
}

cbarr() { # CBARR X LINE: 0 when a barrier there is hit (and worn)
    local -i i=$((($1 - 1) * 2 + $2 - 22))
    ((BARR[i])) || return 1
    ((BARR[i]--))
    cp $1 $2
    BUF+=${BCHAR[BARR[i]]}
    return 0
}

cship() { # CSHIP: the missile at R3 on the spaceship's line; 0 when it hits
    local -i c
    ((((R3 - SHIPX) & 0xffff) > 4)) && return 1
    cp $SHIPX $R0
    explod
    rand
    ((R0 = SPNTS[(R0 >> 14) & 3]))
    ((c = SHIPM & 1, SHIPM >>= 1))
    ((c)) || ((R0 += 200))                   # a fast ship
    ((POINTS = (POINTS + R0) & 0xffff))
    cp $SHIPX 4
    BUF+='('
    bnw2a $R0 3
    BUF+=')'
    score
    ((SHIPX = (SHIPX & 0xff) | 0xff00))
    return 0
}

cbomb() { # CBOMB: the missile at R3, R0 (it was at R1) meets a bomb: 0 then
    local -i r2
    for ((r2 = NBOM1; r2 >= 0; r2--)); do
        (((R3 & 255) == BOMBX[r2] && !(BOMBS[r2] & 128))) || continue
        if (((R1 & 255) != BOMBY[r2])); then
            (((R0 & 255) == BOMBY[r2])) || continue
            BUF+=$CSUP' '                        # the bomb blanked
        fi
        BOMBX[r2]=0
        return 0
    done
    return 1
}

up() { # UP: the missiles up, 3 ticks of 4
    local -i r5 c n x
    ((TWO & FOUR)) && return 0
    for ((r5 = NMIM1; r5 >= 0; r5--)); do
        R3=UPX[r5]
        ((R3)) || continue
        OKFIRE=R3
        R0=UPY[r5]
        cp $R3 $R0
        BUF+=' '
        ((R0--))
        if ! (((SHIPX & 0x8000) == 0 && SHIPX > 0)) && (((R0 & 255) <= 4)); then UPX[r5]=0; continue; fi
        (((R0 & 255) == 2)) && { UPX[r5]=0; continue; }
        ((UPY[r5] = R0 & 255))
        if (((R0 & 255) >= 22)) && cbarr $R3 $R0; then UPX[r5]=0; continue; fi
        ((R1 = R0 + 1))
        if (((R0 & 255) == 3 && (SHIPX & 0x8000) == 0 && SHIPX > 0)) && cship; then UPX[r5]=0; continue; fi
        cbomb && { UPX[r5]=0; continue; }
        R2=0
        while :; do                               # the invaders' rows, top to bottom
            ((R0 == ROWY[R2])) && break
            ((R1 < ROWY[R2])) && { R2=-1; break; } # above them
            ((R1 == ROWY[R2])) && break           # an invader moved down onto it
            ((++R2 <= NROWS - 1)) || { R2=-1; break; }
        done
        if ((R2 >= 0)); then
            for ((c = 0, n = NCOLS; n > 0; c++, n--)); do
                ((x = INV[R2 * 8 + c]))
                ((x)) || continue                 # already dead
                if ((x & 0x8000)); then           # a cloud of smoke: the missile cleans the air
                    cp $x ${ROWY[R2]}
                    blank
                    ((INV[R2 * 8 + c] = 0))
                    cp $(((UPX[r5] + 1) & 255)) ${UPY[r5]}
                    continue
                fi
                ((UPX[r5] > ((x + 4) & 255))) && continue  # right of this one
                ((UPX[r5] < (x & 255))) && break           # left of this one
                ((INV[R2 * 8 + c] |= 0x8000))
                DEAD=c
                ((COLCNT[c]--))
                cp $x ${ROWY[R2]}
                explod
                ((POINTS = (POINTS + PNTS[R2]) & 0xffff))
                score
                if ((--NUMINV <= 0)) && ! (((SHIPX & 0x8000) == 0 && SHIPX > 0)); then
                    BSUB='' DEADB=BSLEEP
                fi
                UPX[r5]=0
                continue 2
            done
        fi
        BUF+=$CSUP$MISSLE
    done
}

down() { # DOWN: the bombs down, slow ones 1 tick of 4, fast ones 3
    local -i r2 r3 r0
    for ((r2 = NBOM1; r2 >= 0; r2--)); do
        r3=BOMBX[r2]
        ((r3)) || continue
        if ! ((TWO & FOUR)); then
            ((BOMBS[r2] > 0 && BOMBS[r2] < 128)) || continue
            ((TWO == FOUR)) && continue
        fi
        r0=BOMBY[r2]
        if ((BOMBS[r2] & 128)); then              # its first move
            cp $(((r3 + 1) & 255)) $r0
            ((BOMBS[r2] &= 127))
        else
            cp $r3 $r0
            BUF+=' '
        fi
        ((BOMBY[r2]++, r0++))
        if ((r0 == 25)); then BOMBX[r2]=0; continue; fi
        if ((r0 == 24)); then
            if ((!DEADB && r3 >= BASEX && ((r3 - 4) & 0xffff) <= BASEX)); then
                cp $BASEX 24
                explod
                BSUB='' DEADB=BSLEEP
                ((NLIVES--))
                dlives
                BOMBX[r2]=0
                continue
            fi
        elif ((r0 >= 22)) && cbarr $r3 $r0; then
            BOMBX[r2]=0
            continue
        fi
        BUF+=$CSDN$BOMB
    done
}

wbarr() { # WBARR: an invader on a barrier's lines wipes 7 columns of it
    local -i r3=$((INV[$1] - 1)) k
    ((HMOVE < 0)) || ((r3--))
    ((r3 = r3 * 2 + $2 - 22))
    for ((k = 0; k < 7; k++, r3 += 2)); do BARR[r3]=0; done
}

setin() { # SETIN COUNT: the invader's arms by its column and INSW
    if ((($1 & 1) == 0 && !INSW || ($1 & 1) && INSW)); then IN1='/' IN5='\'; else IN1='\' IN5='/'; fi
}

invadr() { BUF+=$'\b '$IN1'-O-'$IN5' '; }

move() { # MOVE: a row of invaders a step, when TCOUNT runs out; then DBOMB
    local -i r5=0 r0 r3 i l0=${#BUF}
    if ((--TCOUNT == 0)); then
        TCOUNT=TIME
        while :; do
            r0=ROWY[TROW]
            if ((r0)); then
                if ((VMOVE)); then
                    for ((r3 = 8, i = TROW * 8; r3 > 0; r3--, i++)); do
                        ((INV[i])) || continue
                        cp ${INV[i]} $r0
                        blank
                        ((INV[i] & 0x8000)) && INV[i]=0
                    done
                    ((ROWY[TROW]++, r0++))
                fi
                for ((r3 = 8, i = TROW * 8; r3 > 0; r3--, i++)); do
                    if ((INV[i] == 0 || INV[i] & 0x8000)); then
                        if ((INV[i] & 0x8000 && !VMOVE)); then
                            cp ${INV[i]} $r0
                            blank
                            INV[i]=0
                        fi
                        continue
                    fi
                    ((INV[i] = (INV[i] + HMOVE) & 0xffff))
                    ((INV[i] <= 8 || INV[i] >= 72)) && EFLAG=1
                    ((r0 == 23)) && BFLAG=1
                    ((r0 >= 22)) && wbarr $i $r0
                    ((r5++))
                    cp ${INV[i]} $r0
                    setin $r3
                    invadr
                done
                ((r5)) || ROWY[TROW]=0
            fi
            if ((--TROW < 0)); then
                TROW=TOP
                ((INSW = ~INSW & 0xffff))
                if ((VMOVE)); then
                    VMOVE=0
                elif ((EFLAG)); then
                    ((HMOVE = -HMOVE))
                    ((BFLAG)) || VMOVE=1
                fi
                EFLAG=0 BFLAG=0
                break
            fi
            ((r5)) && { TIME=r5; break; }
        done
    fi
    ((ROW_OUT = ${#BUF} - l0))                     # (the row's output, for the smoothed pace)
    dbomb
}

dbomb() { # DBOMB: a bomb from the bottom invader of a column, 1 tick of 4, if a slot is free
    local -i r2 r1 k x
    ((NUMINV)) || return 0
    ((TWO & FOUR)) || return 0
    for ((r2 = NBOM1; r2 >= 0; r2--)); do ((BOMBX[r2])) || break; done
    ((r2 >= 0)) || return 0
    while :; do
        rand
        ((BMASK & R0)) && return 0
        rand
        r1=DEAD
        if ((r1 >= 0 && COLCNT[r1] > 0)); then
            ((R0 & 0x8000)) && { ((R0 = (R0 << 1) & 0xffff)); break; } # the column of the last kill
            ((R0 = (R0 << 1) & 0xffff))
        fi
        ((r1 = R0 >> 13))                          # the high 3 bits: a column
        ((COLCNT[r1] > 0)) && break
    done
    for ((k = 5; k >= 0; k--)); do                 # its bottom invader
        ((x = INV[k * 8 + r1]))
        ((x && !(x & 0x8000))) && break
    done
    ((BOMBX[r2] = ((x & 255) + 2) & 255, BOMBY[r2] = ROWY[k], BOMBS[r2] = 128))
    if ((k != 0)); then                            # the top row always drops fast bombs
        rand
        ((FMASK & R0)) && return 0
    fi
    ((BOMBS[r2]++))
}

ship() { # SHIP: a spaceship every NSHIP ticks, a step 1 tick of 4
    local -i r2=SHIPX r1=0
    if ! (((r2 & 0x8000) == 0 && r2 > 0)); then
        if ((--SCOUNT)); then
            ((r2)) || return 0
            ((SCOUNT > NSHIP - SSLEEP)) && return 0
            remove_ship $r2
            return 0
        fi
        SCOUNT=NSHIP
        r2=1 SHIPM=1 SHIPIC=$SLOSHP
        rand
        if ((R0 & 0x8000)) && ((R0 = (R0 << 1) & 0xffff, R0 & 0x8000)); then
            ((R0 = (R0 << 1) & 0xffff))
            SHIPM=2 SHIPIC=$FASSHP r1=1               # 25%: a fast ship
        else
            ((R0 = (R0 << 1) & 0xffff))
        fi
        if ((R0 & 0x8000)); then                   # 50%: right to left
            ((SHIPM = -SHIPM))
            ((r1)) && SHIPIC=$FASSHPL
            r2=74
        fi
    fi
    if ((TWO == 0 && FOUR == 0)); then
        if ((SHIPM >= 0 && (r2 & 255) == 73 || SHIPM < 0 && (r2 & 255) == 2)); then
            remove_ship $r2
            return 0
        fi
        ((r2 += SHIPM))
        cp $r2 3
        BUF+=$SHIPIC
    fi
    SHIPX=r2
}

remove_ship() {
    cp $1 3; blank
    cp $1 4; blank
    SHIPX=0
    ((NUMINV > 0)) || { BSUB='' DEADB=BSLEEP; }
}

# ---------------------------------------------------------------------- start, the loop, the end
init0() {
    local -i r0 r2 i=22
    NLIVES=NBASES POINTS=0 FMASK=0174000 BMASK=0160000
    for ((r0 = 0; r0 < 6; r0++, i += 10)); do
        for ((r2 = 0; r2 < 10; r2++, i++)); do BARR[i]=STRNG; done
    done
    gtim; CLOCK=GT NEXT_ABS=ABS NEXT_US=NOW
}

init() {
    local -i k c
    for ((k = 0; k < NROWS; k++)); do ROWY[k]=$((5 + 2 * k)); done
    for ((c = 0; c < NCOLS; c++)); do
        for ((k = 0; k < NROWS; k++)); do ((INV[k * 8 + c] = 11 + 8 * c)); done
        COLCNT[c]=NROWS
    done
    BOMBX=(0 0 0) BOMBY=(0 0 0) BOMBS=(0 0 0) UPX=(0 0 0) UPY=(0 0 0)
    TWO=0 FOUR=0 BSUB='' DEADB=0 VMOVE=0 EFLAG=0 BFLAG=0 SHIPX=0
    DEAD=-1 NUMINV=NROWS*NCOLS BASEX=2 WLIMIT=WTIME TROW=TOP TCOUNT=NTIMES TIME=NTIMES SCOUNT=NSHIP HMOVE=1
    ((FMASK = (FMASK << 1) & 0xffff, BMASK = (BMASK << 1) & 0xffff)) # more fast bombs, more bombs
    PACED=0                                        # (the wave's screen: not in the smoothed pace)
    hide_cursor
    BUF=$CLRSCR
    cp 2 24; BUF+=$BASE
    cp 2 2; BUF+=$TITLE1$TITLE2
    BUF=${BUF%?}
    disp
    cp 1 22
    for ((k = 0; k < 140; k += 2)); do BUF+=${BCHAR[BARR[k]]}; done
    cp 1 23
    for ((k = 1; k < 140; k += 2)); do BUF+=${BCHAR[BARR[k]]}; done
    disp
    score
    cp 62 2; bnw2a $PRVMAX 5
    disp
    for ((k = 0; k < NROWS; k++)); do
        OKFIRE=8
        for ((c = 0; c < NCOLS; c++)); do
            cp ${INV[k * 8 + c]} ${ROWY[k]}
            setin $((8 - c))
            invadr
        done
        disp
    done
    ((INSW = ~INSW & 0xffff))
    PACED=1 PACE_S=0 PACE_I=0 PACE_K=0 PACE_N=(0 0 0 0) ROW_OUT=0 ROW_SHARE=0 # the pace anew with each wave
}

tick() { # COMMON, when the clock has come: one tick of everything
    ((TWO = ~TWO & 0xffff)) || ((FOUR = ~FOUR & 0xffff))
    if ((DEADB)); then
        if ((--DEADB == 0)); then
            ((NLIVES)) || return 1
            clrbas
            BASEX=2
            dspbas
            WLIMIT=WTIME
            base_way
        fi
    else
        base_way
    fi
    up; down; move; ship
    if [[ -n $BUF ]]; then
        disp
    elif ((NUMINV == 0 && SHIPX == 0)); then
        ((NLIVES > 0)) || return 1
        ((NLIVES++))
        init                                       # NEXT: some more invaders
    fi
    return 0
}

base_way() {
    if [[ -z $BSUB ]]; then
        ((BASEX >= 8)) && return
        ((--WLIMIT > 0)) && return
        BSUB=baser                                 # forced out into the open
    fi
    $BSUB
}

key() { # a key read in the loop: KTAB
    ((DEADB)) && return 0
    case $1 in
        ,) BSUB=basel ;;
        .) BSUB=baser ;;
        ' ') BSUB=''; fire ;;
        Q) ((BELL = BELL == 7 ? 4 : 7)) ;;
        $'\e') return 1 ;;
        *) BSUB='' ;;
    esac
    return 0
}

the_end() { # EXIT: the highest score kept; RETURN - 0, a new game; ESC - the screen cleared, 1
    local k
    PACED=0
    if ((POINTS > PRVMAX)); then
        PRVMAX=POINTS
        [[ $TEST == 1 ]] || echo $PRVMAX > "$HIGH_FILE" 2>/dev/null
    fi
    clrbas
    cp 1 24
    BUF+=$AMSG
    ((BASEX = ${#AMSG} - 2))
    disp
    show_cursor
    while :; do
        ttyin; k=$KEY
        [[ $k == $'\e' ]] && break
        [[ $k == $'\r' ]] && return 0
    done
    BUF=$CLRSCR
    disp
    return 1
}

game() { # START: the level of expertise asked, then games till ESC
    local r1
    local -i r2 r3
    while :; do
        r2=2 r3=0
        out "$EXPMSG"
        ttyin; r1=$KEY; ttyin; ttyin                # the answer, then the CR/LF soaked up
        [[ $r1 == B ]] && { out "$HLPMSG"; ttyin; break; }
        ((r2--, r3++))
        [[ $r1 == I ]] && break
        ((r2--, r3++))
        [[ $r1 == E ]] && break
    done
    NMIM1=r2 NBOM1=r3
    special_mode
    gtim; SEED=GT
    while :; do
        init0                                      # RESTRT
        init
        while :; do
            poll && if ! key "$KEY"; then the_end && continue 2; return 0; fi
            if gtim_tick; then
                tick || { the_end && continue 2; return 0; }
            elif [[ -n $BUF ]]; then
                disp
            fi
        done
    done
}

# ---------------------------------------------------------------------- the machine: clock, keys, screen
declare -i GTIMS=0 TICKS=0 STOP_AT=-1 LF=0 MT=0 CT=0 T0=0
declare -a SCRIPT=()
declare -i SP=0
KEY=''

now_us() { local t=${EPOCHREALTIME/[.,]/}; NOW=$((10#$t)); }
declare -i NOW=0

gtim() { # .GTIM: GT - the clock's ticks since midnight, their low word as TBLK+2 had it; ABS - all of them
    if [[ $TEST == 1 ]]; then
        ((GTIMS++))
        printf '\037'
        ((STOP_AT >= 0 && GTIMS > STOP_AT)) && exit 0
        ((ABS = TICKS + GTIMS - 1))
    else
        now_us
        ((ABS = (NOW - T0) * HZ / 1000000 + TICKS))
    fi
    ((GT = ABS & 0xffff))
    return 0
}
declare -i GT=0 ABS=0 NEXT_ABS=0 NEXT_US=0 TICK_US=0 SMOOTH=0 PACED=0 PACE_S=0 PACE_I=0 PACE_K=0 ROW_OUT=0 ROW_SHARE=0
declare -ia PACE_N=()

gtim_tick() { # COMMON's check: the clock past CLOCK - a tick, and CLOCK one further
    gtim
    if ((SMOOTH)); then                            # smoothed: a tick 1/HZ after the last one, or later as the
        ((NOW < NEXT_US)) && return 1              # line's pace has it (out), not on the clock's grid
        ((TICK_US = NOW - NEXT_US < CTIME * 1000000 / HZ ? NEXT_US : NOW, NEXT_US = TICK_US + CTIME * 1000000 / HZ))
        return 0
    fi
    (((GT - CLOCK) & 0x8000)) && return 1
    ((CLOCK = (GT + CTIME) & 0xffff, NEXT_ABS = ABS + CTIME))
    return 0
}

out() { # the program's output: to the VT52 (a test) or through the line to today's terminal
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
    if ((SMOOTH)); then
        # Smoothed: drawn at once, and the next tick put off by the line's time for this output - spread out.
        # In the original a row of invaders moving, about 100 characters, held all else up for 0.2 s; here
        # its time is paid in equal parts by the ticks till the next row moves; the rest of the output, which
        # comes in steps of 2 and 4 ticks (bombs, the spaceship), by the average of the last 4 ticks.
        ((PACED)) && gun
        printf '%s' "${U_TEXT[@]}"
        ((PACED)) || return 0
        ((ROW_OUT && (ROW_SHARE = ROW_OUT * CT / (TCOUNT > 0 ? TCOUNT : 1)),
          i = ${#1} - ROW_OUT, ROW_OUT = 0,
          PACE_S += i - PACE_N[PACE_I], PACE_N[PACE_I] = i, PACE_I = (PACE_I + 1) % 4, PACE_K < 4 && PACE_K++,
          t = TICK_US + ROW_SHARE + PACE_S * CT / PACE_K, t > NEXT_US && (NEXT_US = t)))
        return 0
    fi
    now_us                                         # each piece goes when the line has sent it
    ((t = LF > NOW ? LF : NOW))
    for ((i = 0; i < ${#U_TEXT[@]}; i++)); do
        ((t += U_LEN[i] * CT, Q_DUE[QT] = t))
        Q_TEXT[QT++]=${U_TEXT[i]}
    done
    LF=t
    line_wait $((LF - 64 * CT))                    # RT-11's buffer full: the program waits for the line
    return 0
}

gun() { # smoothed: a missile ! in the gap of the base while it can fire, or one fired is still there (the VT52's
    local -i g=BASEX+1 r5 # cursor stood in the gap); after a tick's output, the cursor parked in the gap
    local row=${SCREEN[23]} want=' '
    ((CR == 23 && CC == g)) || return 0
    [[ ${row:g-2:2} == -- && ${row:g+1:2} == -- && ${row:g:1} == [' !'] ]] || return 0 # the base there, whole
    for ((r5 = NMIM1; r5 >= 0; r5--)); do
        ((UPX[r5] == BASEX + 2 && UPY[r5] == 24)) && want='!' # fired, not yet on its way
        ((UPX[r5] == 0 && OKFIRE && BASEX >= 8 && !DEADB)) && want='!' # FIRE would fire
    done
    [[ ${row:g:1} == "$want" ]] && return 0
    SCREEN[23]=${row:0:g}$want${row:g+1}
    U_TEXT+=("$want"$'\b') U_LEN+=(0)
}

# the line: what the program printed goes out a piece at a time, as the line would have sent it
declare -a Q_TEXT=() U_TEXT=()
declare -ia Q_DUE=() U_LEN=()
declare -i QH=0 QT=0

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
        ((d = $1 - NOW))
        ((QH < QT && Q_DUE[QH] - NOW < d)) && ((d = Q_DUE[QH] - NOW))
        snore_us $((d < 1000 ? 1000 : d))
    done
}

line_drop() { # Ctrl-Z, the end: what the line has not sent yet goes at once
    flush_line
    ((QH < QT)) && printf '%s' "${Q_TEXT[@]:QH}"
    Q_TEXT=() Q_DUE=() QH=0 QT=0
    return 0
}

ttyin() { # .TTYIN: waits for a character
    if [[ $TEST == 1 ]]; then
        script_key k || exit 0
        return
    fi
    if [[ $MODE == line ]]; then
        while [[ -z $LINE_BUF ]]; do
            local l
            line_wait $LF                          # the question all out first
            IFS= read -r l || exit 0
            LINE_BUF=$l$'\r\n'
        done
        KEY=${LINE_BUF:0:1} LINE_BUF=${LINE_BUF:1}
        [[ $KEY == [a-z] ]] && KEY=${KEY^}          # the N2 keyboard sends capitals
        return
    fi
    local -i d
    while :; do                                    # a key, the line sending meanwhile
        flush_line
        key_there && { read_key; return 0; }
        ((d = QH < QT ? Q_DUE[QH] - NOW : 20000, d > 20000 && (d = 20000), d < 500 && (d = 500)))
        snore_us $d
    done
}
LINE_BUF='' MODE=line

poll() { # .TTINR in the loop: a key if one is there, at once
    if [[ $TEST == 1 ]]; then                  # the first "t" line: too late - dropped, now - the key
        local -a it
        local -i j
        while ((SP < ${#SCRIPT[@]})) && [[ -z ${SCRIPT[SP]} ]]; do ((SP++)); done
        for ((j = SP; j < ${#SCRIPT[@]}; j++)); do
            it=(${SCRIPT[j]})
            [[ ${it[0]-} == t ]] || continue
            ((it[1] > GTIMS + 1)) && return 1
            SCRIPT[j]=''
            ((it[1] == GTIMS + 1)) || continue
            printf -v KEY "\\x$(printf %02x ${it[2]})"
            return 0
        done
        return 1
    fi
    local -i next d
    if ((SMOOTH)); then
        next=NEXT_US                               # the next tick
    else
        ((next = T0 + ((NEXT_ABS - TICKS) * 1000000 + HZ - 1) / HZ))
    fi
    while :; do
        flush_line
        key_there && { read_key; return 0; }       # a key typed: taken at once, even behind time
        ((NOW >= next)) && return 1
        ((d = next - NOW, d > 3000 && (d = 3000)))
        ((QH < QT && Q_DUE[QH] - NOW < d)) && ((d = Q_DUE[QH] - NOW))
        snore_us $((d < 500 ? 500 : d))
    done
}

script_key() { # the next "k c" of the script into KEY ("t" ones before it dropped)
    local -a it=(${SCRIPT[SP]-})
    while ((SP < ${#SCRIPT[@]})) && [[ ${it[0]-} != k ]]; do ((SP++)); it=(${SCRIPT[SP]-}); done
    [[ ${it[0]-} == k ]] || return 1
    SCRIPT[SP]=''
    ((SP++))
    printf -v KEY "\\x$(printf %02x ${it[1]})"
}

# The keyboard. bash's read -t on a terminal loses a key now and then (one in twenty or so, when the time runs out
# as the key comes), so it is never used on it: read -t 0 says whether a key is there, read takes it, and the
# waiting is done in short sleeps.
key_there() { # is a key waiting?
    read -t 0 <&0
}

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

read_key() { # a key that is there: KEY as the program would have it; arrows as , . Space and a stop
    local k k2 seq=''
    IFS= read -rsn1 -d '' k || exit 0             # no terminal left: the end
    if [[ $k == $'\e' ]]; then
        if key_within_us 20000; then
            IFS= read -rsn1 -d '' k2 || exit 0
            if [[ $k2 == [[O] ]]; then
                while key_within_us 20000 && IFS= read -rsn1 -d '' k; do seq+=$k; [[ $k == [A-Za-z~] ]] && break; done
                case $seq in
                    *D) KEY=, ;;
                    *C) KEY=. ;;
                    *A) KEY=' ' ;;
                    *) KEY=$'\x01' ;;
                esac
                return 0
            fi
            KEY=$'\e'                              # Esc, then another key: Esc
            return 0
        fi
        KEY=$'\e'
        return 0
    fi
    [[ $k == $'\n' ]] && k=$'\r'
    [[ $k == [a-z] ]] && k=${k^}
    KEY=$k
    return 0
}

special_mode() {
    MODE=special
    [[ $TEST == 1 ]] || stty -echo -icanon -iexten
    hide_cursor
}
# smoothed, today's cursor is hidden in the game (the VT52 could not hide it: it stood in the gap of the base) and
# seen at the question after it
hide_cursor() { ((SMOOTH)) || return 0; HIDDEN=1; printf '\e[?25l'; }
show_cursor() { ((SMOOTH)) || return 0; HIDDEN=0; printf '\e[?25h'; }
declare -i HIDDEN=0

# the screen as the VT52 has it, for Ctrl-Z and fg: SCREEN[row], the cursor at CR, CC
declare -a SCREEN=()
declare -i CR=0 CC=0
clear_shadow() { local -i r; local s; printf -v s '%80s' ''; for ((r = 0; r < 24; r++)); do SCREEN[r]=$s; done; }

vt52() { # VT52 codes in $1 to today's ANSI: U_TEXT[i] - a piece, U_LEN[i] - its characters on the line; the
    local s=$1 run c a # shadow screen kept
    local -i n k
    U_TEXT=() U_LEN=()
    while [[ -n $s ]]; do
        run=${s%%[$'\e\b\n\r\a\x04']*}
        if [[ -n $run ]]; then
            for ((k = 0; k < ${#run}; k += 4)); do U_TEXT+=("${run:k:4}") U_LEN+=(${#U_TEXT[-1]}); done
            n=${#run}
            ((CC + n > 80)) && n=80-CC
            ((n > 0)) && SCREEN[CR]=${SCREEN[CR]:0:CC}${run:0:n}${SCREEN[CR]:CC+n}
            ((CC = CC + ${#run} > 79 ? 79 : CC + ${#run}))
            s=${s:${#run}}
            continue
        fi
        c=${s:0:1} s=${s:1}
        a='' n=1
        case $c in
            $'\e')
                c=${s:0:1} s=${s:1} n=2
                case $c in
                    Y)  printf -v n '%d' "'${s:0:1}"; CR=n-32
                        printf -v n '%d' "'${s:1:1}"; CC=n-32
                        ((CR < 0)) && CR=0; ((CR > 23)) && CR=23
                        ((CC < 0)) && CC=0; ((CC > 79)) && CC=79
                        s=${s:2} n=4
                        a=$'\e['"$((CR + 1));$((CC + 1))H" ;;
                    H) CR=0 CC=0 a=$'\e[H' ;;
                    J) clear_from; a=$'\e[J' ;;
                    A) ((CR > 0 && CR--)); a=$'\e[A' ;;
                esac ;;
            $'\b') ((CC > 0 && CC--)); a=$'\b' ;;
            $'\n') ((CR < 23)) && ((CR++)); a=$'\e[B' ;;
            $'\r') CC=0 a=$'\r' ;;
            $'\a') a=$'\a' ;;
        esac
        U_TEXT+=("$a") U_LEN+=($n)
    done
}

clear_from() { # ESC J: from the cursor to the end of the screen
    local -i r
    local s
    printf -v s '%80s' ''
    SCREEN[CR]=${SCREEN[CR]:0:CC}${s:CC}
    for ((r = CR + 1; r < 24; r++)); do SCREEN[r]=$s; done
}

redraw() {
    local -i r
    local s=$'\e[H\e[2J'
    for ((r = 0; r < 24; r++)); do s+=$'\e['"$((r + 1));1H${SCREEN[r]%"${SCREEN[r]##*[! ]}"}"; done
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
    printf '\e[?25h\e[24;1H\r\n'
    stty $stty_g
    trap - TSTP
    kill -TSTP $$
}

on_resume() { # (IFS may be read's empty one: a trap runs inside it)
    local IFS=$' \t\n'
    [[ $MODE == special ]] && stty -echo -icanon -iexten
    ((HIDDEN)) && printf '\e[?25l'
    Q_TEXT=() Q_DUE=() QH=0 QT=0                   # the screen as it is to be, at once
    now_us; LF=NOW
    redraw
    trap on_suspend TSTP
}

at_exit() {
    line_drop
    printf '\e[0m\e[?25h\e[24;1H\r\n'
    stty $stty_g 2>/dev/null
}

main() {
    init_chr
    if [[ $TEST == 1 ]]; then
        local l
        while IFS= read -r l; do
            case $l in
                C\ *) TICKS=10#${l#C } ;;
                P\ *) PRVMAX=10#${l#P } ;;
                e\ *) STOP_AT=10#${l#e } ;;
                *) [[ -n $l ]] && SCRIPT+=("$l") ;;
            esac
        done
        game
        exit 0
    fi
    [[ -t 0 && -t 1 ]] || { echo "spcinv needs a terminal"; exit 1; }
    local rows cols
    IFS=' ' read -r rows cols < <(stty size 2>/dev/null)
    ((${rows:-24} >= 24 && ${cols:-80} >= 80)) ||
        { echo "Terminal should be at least 80x24, current size is ${cols}x${rows}"; exit 1; }
    [[ -n ${EPOCHREALTIME:-} ]] || { echo "bash 5 or newer is needed (EPOCHREALTIME)"; exit 1; }
    local h=''
    [[ -r $HIGH_FILE ]] && read -r h < "$HIGH_FILE"
    [[ $h =~ ^[0-9]{1,5}$ ]] && ((10#$h <= 65535)) && PRVMAX=10#$h
    ((BAUD)) && CT=10000000/BAUD
    ((ORIG)) || SMOOTH=1
    local hms
    now_us; T0=NOW
    printf -v hms '%(%H %M %S)T' $((NOW / 1000000))
    set -- $hms
    ((TICKS = (10#$1 * 3600 + 10#$2 * 60 + 10#$3) * HZ + (NOW % 1000000) * HZ / 1000000))
    clear_shadow
    stty_g=$(stty -g)
    trap at_exit EXIT
    trap exit TERM INT
    trap on_suspend TSTP
    trap on_resume CONT
    game
}

main "$@"
