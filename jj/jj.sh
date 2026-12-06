#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev

# JUMPING JACK written in pure bash
#
# The original is JJ.SAV of the disk image rk6.dsk: "HELPFOOL ASSISTANT (nry) invites you to JUMPING JACK
# for PDP-11 computers", a Jumping Jack (after Imagine's ZX Spectrum game of 1983) written in DECUS C for
# RT-11 and a VT52. Its source is lost; this version is its machine code read back function by function
# (jj/tools/README.md), with the original's names of nothing but its numbers. The screen goes out as the
# original's did: a frame of the game a .PRINT, through a 4800-baud line, the program held up by the line;
# the program has no clock, so the line is what paced it.
#
# Jack stands under six floors; gaps run along them. Jump through a gap above you to go up a floor,
# 5 points times the level; bump your head and you are stunned, fall through a gap under you and you go
# a floor down - on the bottom floor either costs one of five lives. Beyond the top floor - the next level,
# with one gap and one hazard more.
#
# Keys: 7 (or the left arrow) - walk left, 8 (or the down arrow) - stop, 9 (or the right arrow) - walk
# right, any other key (or the up arrow) - jump. After a game: the hall of fame (your name, if it is in);
# "Yet another try ?" - N quits, any other key plays again. Ctrl-Z suspends, Ctrl-C quits.

set -u
export LC_ALL=C

usage() {
    echo "usage: $0 [-b baud] [-h]"
    echo "  -b baud   the terminal line's speed: 4800 (the default, the DVK's), 9600, ...; 0 - no limit"
    echo "keys: 7 / left - left, 8 / down - stop, 9 / right - right, any other / up - jump; Ctrl-C quits"
    exit 0
}

declare -i BAUD=4800
while getopts ":b:h" opt; do
    case $opt in
        b) [[ $OPTARG =~ ^[0-9]{1,6}$ ]] || usage; BAUD=10#$OPTARG ;;
        *) usage ;;
    esac
done

# For tests: JJ_TEST=1 runs the program on a script from stdin instead of the keyboard, and prints its
# output as the VT52 got it, with \037 at every look at the keyboard that does not wait (jj/tools/jjorig.py
# runs the original the same way). Lines: "t i c" the character (its code) the i-th look finds; "k c" a
# character for the next .TTYIN that waits; "g v" the stray argument the runtime's rand() takes at its next
# call (see rnd); "H b0 ... b483" jjack.dat's bytes; "e i" stop at the i-th look.
TEST=${JJ_TEST:-0}
HOF_FILE=${HOME:-.}/.jjack

declare -a CHR=()
init_chr() { local -i n; local h; for ((n = 1; n < 256; n++)); do printf -v h '%02x' $n; printf -v 'CHR[n]' "\\x$h"; done; }

# ---------------------------------------------------------------------------------------------------------
# The game's words, by their addresses in JJ.SAV: TOG 1014 (negated every frame), LEVEL 1016, DEATHS 1020,
# SCORE 1022, JX 1024, JFL 1026 (jack's floor, 0 the bottom), JST 1030 (-1 left, 0 still, 1 right, 2 jump),
# UP 1032 (jack just came up through a gap), PH3 1034 (0-2 a frame; 1-6 in a jump), PH36 1036 (0-35),
# STUN 1040, N 1042 (the hazards and gaps, 1..N). By hazard: X 1124, ROW 1174, DX 1244, TYPE 1314 (1 a gap,
# 2-11 the others), CNT 1364 (frames before it moves), W 1434 (its width). TW 1074 the widths by type, TS
# 1044 the stun (frames) by type.
declare -i TOG=-1 LEVEL=0 DEATHS=0 SCORE=0 JX=0 JFL=0 JST=0 UP=0 PH3=0 PH36=0 STUN=0 N=0
declare -ia X=() ROW=() DX=() TYPE=(0) CNT=() W=()
declare -ia TW=(0 3 4 4 4 4 6 6 6 6 5 5) TS=(8 15 4 4 5 5 4 4 4 4 5 5)
declare -i GAPW=3
BUF=''

# ---------------------------------------------------------------------------------------------------------
# The random numbers: DECUS C's rand(), seed*69069+1 (32 bits, 1234567 first), the bits 8-22 of the seed;
# called with an argument, the remainder by it. JJ calls it with none, so it takes whatever its caller's
# stack slot holds: rnd(n) = (rand(?) - 10) / (32767 / n). What the slot holds the original's own earlier
# calls left there (jj/tools/README.md): always 10356 (a return address in itoa) for a new gap or hazard
# - so a new gap moves left, on the floors 1-2; 1 (an x pushed when the last one was wiped) or 10356 (when
# the score was shown since) for a hazard come round again - then it waits 10 frames, now and then 11.
declare -i SEED=1234567 STRAY_WRAP=1
rand() { # rand STRAY: R (STRAY 0: the result not used); in a test the original's stray (the script's) is used
    ((SEED = (SEED * 69069 + 1) & 0xffffffff, R = (SEED >> 8) & 0x7fff, R0 = R))
    local -i g=$1
    if [[ $TEST == 1 ]]; then script_stray; g=G; fi
    ((g && (R %= g)))
    return 0
}
declare -i R=0 G=0 R0=0 STRAYS=0 STRAYS_OFF=0
rnd() { # rnd N STRAY: R - 0..N-1 (mostly), as the original's
    rand $2
    ((R = (R - 10) / (32767 / $1)))
    if [[ $TEST == 1 ]]; then                      # how the guess at the stray did
        local -i r=R0
        ((r %= $2, STRAYS++, (r - 10) / (32767 / $1) != R && STRAYS_OFF++))
    fi
    return 0
}

# ---------------------------------------------------------------------------------------------------------
# The output: bput puts at (x, y) into the frame's buffer (y counts from the bottom line, 1, upwards), flush
# sends it and the cursor home; gotoxy and print go at once.
bput() { BUF+=$'\eY'${CHR[56 - $2]}${CHR[$1 + 31]}$3; }
flush() { BUF+=$'\eH'; out "$BUF"; BUF=''; }
gotoxy() { out $'\eY'"${CHR[56 - $2]}${CHR[$1 + 31]}"; }
print() { out "$1"; }
cls() { out $'\eH\eJ'; }
floorline() { out '======================================================================'; }
show_score() { gotoxy 74 3; print "$(itoa $SCORE)"; STRAY_WRAP=10356; }
itoa() { # the 7-character field at 1512, right-aligned
    local s
    printf -v s '%7d' "$1"
    echo "${s: -7}"
}

# ---------------------------------------------------------------------------------------------------------
# Jack: by STUN (stunned, dying - TOG) or by JST and PH3
draw_jack() {
    local -i y=$((4 * JFL))
    if ((STUN > 0)); then
        case $TOG in
            1|2) bput $JX $((y + 3)) '     '; bput $JX $((y + 2)) '     '; bput $JX $((y + 1)) ' Q>#^' ;;
            3|4) bput $JX $((y + 2)) '  +   '; bput $JX $((y + 1)) ' Q##=' ;;
            5|7) bput $JX $((y + 2)) '     '; bput $JX $((y + 1)) ' ****' ;;
            6|8) bput $JX $((y + 1)) '* * *' ;;
            9) bput $JX $((y + 1)) ' ....' ;;
            -1) bput $JX $((y + 3)) '     '; bput $JX $((y + 2)) '   //'; bput $JX $((y + 1)) ' Q## ' ;;
        esac
        return
    fi
    case $JST in
        0)  case $((PH36 / 9)) in
                0) bput $JX $((y + 3)) '  Q ' ;;
                1) bput $JX $((y + 3)) '  O-' ;;
                2) bput $JX $((y + 3)) '  Q ' ;;
                3) bput $JX $((y + 3)) ' -O ' ;;
            esac
            bput $JX $((y + 2)) ' /#\ '
            bput $JX $((y + 1)) ' j i ' ;;
        -1) case $PH3 in
                0) bput $JX $((y + 3)) ' -O  '; bput $JX $((y + 2)) ' /#>  '; bput $JX $((y + 1)) ' jj   ' ;;
                1) bput $JX $((y + 3)) ' -O  '; bput $JX $((y + 2)) ' /#\  '; bput $JX $((y + 1)) ' j j  ' ;;
                2) bput $JX $((y + 3)) ' -O  '; bput $JX $((y + 2)) '  #\  '; bput $JX $((y + 1)) '  jj  ' ;;
            esac ;;
        1)  case $PH3 in
                0) bput $JX $((y + 3)) '  O- '; bput $JX $((y + 2)) ' <#\ '; bput $JX $((y + 1)) '  ii ' ;;
                1) bput $JX $((y + 3)) '  O- '; bput $JX $((y + 2)) ' /#\ '; bput $JX $((y + 1)) ' i i ' ;;
                2) bput $JX $((y + 3)) '  O- '; bput $JX $((y + 2)) ' /#l '; bput $JX $((y + 1)) ' ii  ' ;;
            esac ;;
        2)  case $PH3 in
                1) bput $JX $((y + 3)) '     '; bput $JX $((y + 2)) '     '; bput $JX $((y + 1)) 'j\Q/i' ;;
                2) bput $JX $((y + 3)) ' \Q/ '; bput $JX $((y + 2)) '  # '; bput $JX $((y + 1)) ' j i ' ;;
                3) bput $JX $((y + 1)) ' \Q/ '; bput $JX $y '= # ='; bput $JX $((y - 1)) ' j i '
                   bput $JX $((y - 2)) '     '; bput $JX $((y - 3)) '     ' ;;
                4) bput $JX $((y - 1)) '     ' ;;
                5) bput $((JX + 2)) $((y + 4)) 'Q'; bput $JX $((y + 3)) ' /#\ '; bput $JX $((y + 2)) ' j i '
                   bput $JX $((y + 1)) '     ' ;;
                6) bput $((JX + 2)) $((y + 4)) '='; bput $JX $((y + 3)) ' \#/ '; bput $JX $((y + 2)) '  Q  ' ;;
            esac ;;
    esac
}

erase_jack() { # 15640
    local -i y=$((4 * JFL))
    bput $JX $((y + 3)) '     '; bput $JX $((y + 2)) '      '; bput $JX $((y + 1)) '     '
}

draw_obj() { # 15776: a gap or a hazard i
    local -i i=$1 x=${X[$1]} y=$((4 * ROW[$1]))
    case ${TYPE[i]} in
        1)  bput $x $y '=   =' ;;
        2)  if ((TOG > 0)); then bput $x $((y + 3)) '   o-'; else bput $x $((y + 3)) '  o-'; fi
            bput $x $((y + 2)) ' >()'; bput $x $((y + 1)) '  ii' ;;
        3)  if ((TOG > 0)); then bput $x $((y + 3)) ' -o  '; else bput $x $((y + 3)) '  -o '; fi
            bput $x $((y + 2)) '  ()< '; bput $x $((y + 1)) '  jj ' ;;
        4)  if ((TOG > 0)); then bput $x $((y + 3)) ' # W'; else bput $x $((y + 3)) ' # v'; fi
            bput $x $((y + 2)) ' ###>'; bput $x $((y + 1)) ' o o' ;;
        5)  if ((TOG > 0)); then bput $x $((y + 3)) ' W # '; else bput $x $((y + 3)) ' v # '; fi
            bput $x $((y + 2)) '<### '; bput $x $((y + 1)) ' o o ' ;;
        6)  if ((TOG > 0)); then bput $x $((y + 2)) '  <+>--'; bput $x $((y + 1)) ' oOoOo'
            else bput $x $((y + 2)) ' <+>--='; bput $x $((y + 1)) ' OoOoO'; fi ;;
        7)  if ((TOG > 0)); then bput $x $((y + 2)) ' --<+>  '; bput $x $((y + 1)) '  oOoOo '
            else bput $x $((y + 2)) ' =--<+> '; bput $x $((y + 1)) '  OoOoO '; fi ;;
        8)  if ((TOG > 0)); then bput $x $((y + 3)) '  _  /'; bput $x $((y + 2)) ' |_|/__'
            else bput $x $((y + 3)) '  _  '; bput $x $((y + 2)) ' |_|==='; fi
            bput $x $((y + 1)) '   =\_/ ' ;;
        9)  if ((TOG > 0)); then bput $x $((y + 3)) '  \  _ '; bput $x $((y + 2)) ' __\|_| '
            else bput $x $((y + 3)) '     _  '; bput $x $((y + 2)) ' ===|_| '; fi
            bput $x $((y + 1)) ' \_/= ' ;;
        10|11)
            if ((TOG > 0)); then bput $x $((y + 3)) '  O<o '; bput $x $((y + 2)) ' //w\\ '; bput $x $((y + 1)) ' || || '
            else bput $x $((y + 3)) '  o>O '; bput $x $((y + 2)) ' //m\\ '; bput $x $((y + 1)) ' \\ // '; fi ;;
    esac
}

erase_obj() { # 21730
    local -i i=$1 x=${X[$1]} y=$((4 * ROW[$1]))
    if ((TYPE[i] == 1)); then
        bput $x $y '====='
    else
        bput $x $((y + 3)) '        '; bput $x $((y + 2)) '         '; bput $x $((y + 1)) '        '
    fi
}

# ---------------------------------------------------------------------------------------------------------
add_gap() { # 6512
    ((++N >= 19)) && { ((N--)); return; }
    rnd 4 10356; ((R > 2)) && { ((N--)); return; }
    rnd 6 10356; ROW[N]=$((R + 1))
    rnd 2 10356; DX[N]=$((R * 2 - 1))
    TYPE[N]=1
    X[N]=$(((1 - DX[N]) * (70 - GAPW) / 2))
    rnd 35 10356; CNT[N]=$R
    W[N]=$GAPW
}

add_hazard() { # 7036
    ((++N < 17)) || { ((N--)); return; }
    rnd 5 10356; ROW[N]=$((R + 1))
    rnd 10 10356; TYPE[N]=$((R + 2))
    DX[N]=$((1 - (TYPE[N] & 1) * 2))
    W[N]=${TW[TYPE[N]]}
    X[N]=$(((1 - DX[N]) * (70 - W[N]) / 2))
    rnd 35 10356; CNT[N]=$R
}

wrap() { # 10604: off one side, back on the other a floor lower, after a while
    local -i i=$1
    rnd 5 $STRAY_WRAP; STRAY_WRAP=1
    CNT[i]=$((R + 10))
    ((X[i] -= DX[i]))
    erase_obj $i
    X[i]=$(((1 - DX[i]) * (70 - W[i] - 1) / 2 + 1))
    if ((--ROW[i] < 1)); then
        if ((TYPE[i] == 1)); then ROW[i]=6; else ROW[i]=5; fi
    fi
}

hit() { # 10176: stunned, through a gap a floor down; on the bottom floor - a life
    local -i i=$1 x
    ((STUN += TS[TYPE[i]]))
    erase_jack
    ((TYPE[i] == 1)) && ((JFL--))
    if ((JFL == 0)); then
        if ((++DEATHS < 5)); then
            for ((TOG = 1; TOG <= 9; TOG++)); do draw_jack; flush; done
            TOG=1 STUN=0 JST=0 x=JX JX=74
            for ((JFL = DEATHS + 1; JFL > 0; JFL--)); do draw_jack; erase_jack; done
            flush
            JFL=0 JST=-1
            for ((JX = 74; JX >= x; JX--)); do
                ((++PH3 > 2)) && PH3=0
                draw_jack
                ((JX % 4)) || flush
            done
            JX=x
            show_score
        fi
    fi
    JST=0
}

move() { # 7422: hazard i a step
    local -i i=$1
    ((--CNT[i] > 0)) && return
    if ((TYPE[i] == 1)); then
        ((X[i] == JX && ROW[i] == JFL && !UP)) && hit $i
    elif ((ROW[i] == JFL && X[i] > JX - W[i] && X[i] < JX + 3)); then
        hit $i
    fi
    ((X[i] += DX[i]))
    if ((DX[i] < 0)); then
        if ((X[i] > 0)); then draw_obj $i; else wrap $i; fi
    else
        if ((X[i] < 70 - W[i])); then draw_obj $i; else wrap $i; fi
    fi
    ((TYPE[i] == 1 && X[i] == JX && ROW[i] == JFL && CNT[i] <= 0)) && hit $i
    return 0
}

keys() { # 11130
    poll || return 0
    local -i c
    printf -v c '%d' "'$KEY"
    ((c > 0)) || return 0
    case $c in
        55) JST=-1 ;;
        56) JST=0 ;;
        57) JST=1 ;;
        *) JST=2 ;;
    esac
}

gap_above() { # 11744
    local -i i
    for ((i = 1; i <= N; i++)); do
        ((ROW[i] == JFL + 1 && X[i] == JX)) && return 0
    done
    return 1
}

jack() { # 11242: jack's part of a frame
    UP=0
    if ((--STUN > 0)); then
        draw_jack; flush; return
    fi
    STUN=0
    case $JST in
        -1) if ((--JX < 1)); then ((JX++)); erase_jack; JX=66; fi; draw_jack ;;
        0) draw_jack ;;
        1) if ((++JX > 66)); then ((JX--)); erase_jack; JX=1; fi; draw_jack ;;
        2) PH3=1; draw_jack; flush
           PH3=2; draw_jack; flush
           if gap_above; then
               ((JFL++, SCORE += (LEVEL + 1) * 5))
               show_score
               UP=1
               PH3=3; draw_jack; flush
               PH3=4; draw_jack
               add_gap
           else
               PH3=5; draw_jack; flush
               PH3=6; draw_jack; flush
               hit 0
           fi
           JST=0 ;;
    esac
    flush
}

setup() { # 6176: a level's screen
    local -i k
    cls
    for ((k = 1; k <= 6; k++)); do gotoxy 1 $((4 * k)); floorline; done
    JX=74 PH36=0 STUN=-1
    for ((k = 1; k <= 5 - DEATHS - 1; k++)); do JFL=$((6 - k)); draw_jack; done
    show_score
    JFL=0 JX=35 JST=0 STUN=-1 UP=0
    draw_jack
    N=LEVEL
    ((LEVEL)) && add_hazard
    while ((LEVEL + 2 > N)); do
        add_gap
        ((LEVEL + 1 < N && ROW[N] > 2)) && ((N--))
    done
}

# ---------------------------------------------------------------------------------------------------------
# The hall of fame: jjack.dat's 484 bytes at 3626 (a head: count at +18, the lowest score at +20; then 21
# records of 22: the name, 17 bytes, the level at +18, the score at +20), and the new one's 22 at 3600 -
# all kept as the original's bytes, HOF[k] at 3600+k, for the original wrote past the name's end at times.
declare -ia HOF=()
hof_word() { # hof_word K: V - the signed word at 3600+K
    ((V = HOF[$1] | HOF[$1 + 1] << 8, V > 32767 && (V -= 65536)))
}
declare -i V=0
hof_set() { ((HOF[$1] = $2 & 255, HOF[$1 + 1] = ($2 >> 8) & 255)); }
hof_str() { # hof_str K: S - the bytes from 3600+K to a 0
    local -i k=$1
    S=''
    while ((k < 506 && HOF[k])); do S+=${CHR[HOF[k++] & 127]}; done
}
S=''

hof_load() { # 23262
    local -i k
    print $'\x0f\eY7 \eK\eY70'
    for ((k = 0; k < 506; k++)); do HOF[k]=0; done
    local l=''
    if [[ $TEST == 1 ]]; then
        l=$HOF_LINE
    elif [[ -r $HOF_FILE ]]; then
        read -r l < "$HOF_FILE" || l=''
    fi
    local -a b=($l)
    if ((${#b[@]} == 484)); then
        for ((k = 0; k < 484; k++)); do [[ ${b[k]} =~ ^[0-9]{1,3}$ ]] && HOF[22 + k]=$((10#${b[k]} & 255)); done
    fi                                             # (no file: the original cleared 440 bytes at an address it
}                                                  # had not set - at 0, under the emulator: see the README)

hof_save() {
    local s=''
    local -i k
    for ((k = 22; k < 506; k++)); do s+=" ${HOF[k]}"; done
    if [[ $TEST == 1 ]]; then
        printf '\036H%s\n' "$s"
        HOF_LINE=${s# }                            # the file as it is now, for the next game
    else
        printf '%s\n' "${s# }" > "$HOF_FILE" 2>/dev/null
    fi
}

ask_name() { # 23446: 1 if a name was typed
    local -i k
    print $'\eY70What\'s your name? '
    for ((k = 0; k < 16; k++)); do HOF[k]=32; done
    HOF[16]=0
    getline 0 16
    ((R)) && HOF[R]=0
    ((HOF[0] != 32))
}

hof_insert() { # 23600
    local -i count l8 k t r
    hof_word 40; count=V
    ((count < 20)) && hof_set 40 $((++count))
    hof_set 18 $((LEVEL - 1)); hof_set 20 $SCORE
    for ((l8 = 0, r = 22; l8 < count; l8++)); do
        ((r += 22))
        hof_word $((r + 20)); t=V; hof_word 20
        ((t < V)) || continue
        for ((k = 0; k < 22; k++)); do ((t = HOF[r + k], HOF[r + k] = HOF[k], HOF[k] = t)); done
    done
    hof_word $((r + 20)); hof_set 42 $V
    hof_save
}

hall() { # 22730
    local -i i r
    hof_load
    hof_word 42; local -i low=V
    hof_word 40
    if ((low < SCORE || V < 20)); then
        ask_name && hof_insert
    fi
    cls
    hof_word 40; local -i count=V
    for ((i = 1, r = 44; i <= count; i++, r += 22)); do
        gotoxy 10 $((24 - i)); print "$(itoa $i)"
        gotoxy 20 $((24 - i)); hof_str $r; print "$S"
        gotoxy 40 $((24 - i)); print $'\x0f'
        gotoxy 40 $((24 - i)); hof_word $((r + 18)); print "$(itoa $V)"
        gotoxy 50 $((24 - i)); hof_word $((r + 20)); print "$(itoa $V)"
    done
}

# 35122: up to n characters, echoed; Return ends it, and the character after it is read too (unechoed):
# R - the last character read, GL_CR - 1 if Return ended it. The characters go to HOF from K (the name) or
# to GL_C (K -1: the question's one)
getline() {
    local -i k=$1 n=$2 c
    GL_CR=0
    while :; do
        ttyin; printf -v c '%d' "'$KEY"
        out "$KEY"
        if ((c == 13)); then ttyin; printf -v R '%d' "'$KEY"; GL_CR=1; return; fi
        if ((k >= 0)); then HOF[k++]=$c; else GL_C=c; fi
        R=c
        ((--n)) || return
    done
}
declare -i GL_CR=0 GL_C=0

ask() { # 22266: the first character typed, 0 if none came; after Return, the low byte of the slot csv$
    print "$1"          # left there (0262, signed: -78)
    getline -1 1
    if ((R == 0)); then :; elif ((GL_CR)); then R=-78; else R=GL_C; fi
}

game() { # 5340
    local -i k
    cls
    for ((k = 1; k <= 23; k++)); do print $'HELPFOOL ASSISTANT (nry)\r\n'; done
    gotoxy 27 15; print 'invites you to JUMPING JACK'
    gotoxy 30 14; print 'for PDP-11 computers.'
    gotoxy 33 8; print 'Control: 7 - left,'
    gotoxy 42 7; print '8 - stop,'
    gotoxy 42 6; print '9 - right,'
    gotoxy 42 5; print 'all other - JUMP !'
    intro_wait
    while :; do
        TYPE[0]=0 DEATHS=0 LEVEL=0 SCORE=0
        while ((DEATHS < 5)); do
            setup
            while ((DEATHS < 5 && JFL < 6)); do
                for ((k = 1; k <= N; k++)); do cpu 600; move $k; keys; done
                cpu 26
                jack
                ((TOG = -TOG))
                ((++PH3 > 2)) && PH3=0
                ((++PH36 > 35)) && PH36=0
            done
            ((LEVEL++))
            ((DEATHS < 5)) && add_hazard
        done
        hall
        gotoxy 40 1
        ask 'Yet another try ?'
        ((R == 78 || R == 110)) && break
    done
    cls
    print $'\r\n'                                  # the C runtime's exit: an empty .PRINT
}

# ---------------------------------------------------------------------------------------------------------
# The machine's time (not in a test): PT - the program's own, in microseconds: its instructions at a DVK's
# 500000 a second (cpu), and the line's: a .PRINT waits while RT-11's output ring (64 characters) is full.
# A look at the keyboard happens at PT, so the program waits for it there.
declare -i PT=0 LF=0 CT=0 LOOKS=0 STOP_AT=-1
cpu() { ((PT += $1 * 2)); }

out() {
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
    now_us
    ((PT < NOW && (PT = NOW), t = LF > PT ? LF : PT))
    for ((i = 0; i < ${#U_TEXT[@]}; i++)); do
        ((t += U_LEN[i] * CT, Q_DUE[QT] = t))
        Q_TEXT[QT++]=${U_TEXT[i]}
    done
    ((LF = t, LF - 64 * CT > PT && (PT = LF - 64 * CT)))
    return 0
}

declare -a Q_TEXT=() U_TEXT=() SCRIPT=()
declare -ia Q_DUE=() U_LEN=() T_KEY=()
declare -i QH=0 QT=0 SP=0
HOF_LINE=''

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
        ((d = $1 - NOW, d > 3000 && (d = 3000)))
        ((QH < QT && Q_DUE[QH] - NOW < d)) && ((d = Q_DUE[QH] - NOW))
        snore_us $((d < 500 ? 500 : d))
    done
}

line_drop() { # Ctrl-Z, the end: what the line has not sent yet goes at once
    flush_line
    ((QH < QT)) && printf '%s' "${Q_TEXT[@]:QH}"
    Q_TEXT=() Q_DUE=() QH=0 QT=0
    return 0
}

poll() { # .TTYIN that does not wait (inkey, 35044): 0 and KEY if a key is there
    if [[ $TEST == 1 ]]; then
        ((++LOOKS))
        printf '\037'
        ((STOP_AT >= 0 && LOOKS > STOP_AT)) && exit 0
        ((T_KEY[LOOKS])) || return 1
        KEY=${CHR[T_KEY[LOOKS]]}
        return 0
    fi
    line_wait $PT
    key_there || return 1
    read_key
}

intro_wait() { # the first key, the random numbers drawn meanwhile: one a look (486 instructions a turn)
    if [[ $TEST == 1 ]]; then
        while ! poll; do rand 0; done
        return
    fi
    local -i t0 n
    now_us; t0=NOW
    while ! key_within_us 20000; do flush_line; done
    read_key
    now_us
    for ((n = (NOW - t0) / 972; n > 0; n--)); do ((SEED = (SEED * 69069 + 1) & 0xffffffff)); done
    PT=NOW
}

ttyin() { # .TTYIN that waits: KEY
    if [[ $TEST == 1 ]]; then
        ((SP < ${#SCRIPT[@]})) || exit 0
        KEY=${CHR[SCRIPT[SP++]]}
        return
    fi
    if [[ -n $PENDING ]]; then KEY=$PENDING PENDING=''; return; fi
    line_wait $PT
    while ! key_within_us 20000; do flush_line; done
    read_key
    [[ $KEY == $'\r' ]] && PENDING=$'\n'           # Return: CR and LF, as RT-11 gave them
    now_us; PT=NOW
}
PENDING=''

script_stray() { # the next "g v" of the script into G
    if ((GP < ${#GS[@]})); then G=GS[GP++]; else G=0; fi
}
declare -ia GS=()
declare -i GP=0

# The keyboard (see spcinv.sh: bash's timed read on a terminal loses keys, so it is never used on one)
key_there() { read -t 0 <&0; }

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

read_key() { # a key that is there: KEY as the program would have it; the arrows as 7 8 9 and a jump
    local k k2 seq=''
    IFS= read -rsn1 -d '' k || exit 0             # no terminal left: the end
    if [[ $k == $'\e' ]]; then
        if key_within_us 20000; then
            IFS= read -rsn1 -d '' k2 || exit 0
            if [[ $k2 == [[O] ]]; then
                while key_within_us 20000 && IFS= read -rsn1 -d '' k; do seq+=$k; [[ $k == [A-Za-z~] ]] && break; done
                case $seq in
                    *D) KEY=7 ;;
                    *C) KEY=9 ;;
                    *B) KEY=8 ;;
                    *) KEY=' ' ;;
                esac
                return 0
            fi
        fi
        KEY=$'\e'
        return 0
    fi
    [[ $k == $'\n' ]] && k=$'\r'
    KEY=$k
    return 0
}

now_us() { local t=${EPOCHREALTIME/[.,]/}; NOW=$((10#$t)); }
declare -i NOW=0

# The screen as the VT52 has it, for Ctrl-Z and fg: SCREEN[row], the cursor at CR, CC
declare -a SCREEN=()
declare -i CR=0 CC=0
clear_shadow() { local -i r; local s; printf -v s '%80s' ''; for ((r = 0; r < 24; r++)); do SCREEN[r]=$s; done; }

vt52() { # VT52 codes in $1 to today's ANSI: U_TEXT[i] - a piece, U_LEN[i] - its characters on the line; the
    local s=$1 run c a # shadow screen kept. A line address past the screen leaves the cursor on its line,
    local -i n k r      # a column past 79 puts it at 79 (the VT52's way); the program's SI/SO do nothing here
    U_TEXT=() U_LEN=()
    while [[ -n $s ]]; do
        run=${s%%[$'\e\b\n\r\a\x0e\x0f']*}
        if [[ -n $run ]]; then
            for ((k = 0; k < ${#run}; k += 4)); do U_TEXT+=("${run:k:4}") U_LEN+=(${#U_TEXT[-1]}); done
            n=${#run}
            if ((CC + n > 80)); then               # the VT52 stays at 79: the last character is what shows
                SCREEN[CR]=${SCREEN[CR]:0:CC}${run:0:80-CC-1}${run: -1}
            else
                SCREEN[CR]=${SCREEN[CR]:0:CC}$run${SCREEN[CR]:CC+n}
            fi
            ((CC = CC + n > 79 ? 79 : CC + n))
            s=${s:n}
            continue
        fi
        c=${s:0:1} s=${s:1}
        a='' n=1
        case $c in
            $'\e')
                c=${s:0:1} s=${s:1} n=2
                case $c in
                    Y)  printf -v r '%d' "'${s:0:1}"; ((r -= 32))
                        printf -v k '%d' "'${s:1:1}"; ((k -= 32))
                        ((r >= 0 && r <= 23)) && CR=r
                        ((k < 0)) && k=0; ((k > 79)) && k=79
                        CC=k
                        s=${s:2} n=4
                        a=$'\e['"$((CR + 1));$((CC + 1))H" ;;
                    H) CR=0 CC=0 a=$'\e[H' ;;
                    J) clear_from; a=$'\e[J' ;;
                    K) SCREEN[CR]=${SCREEN[CR]:0:CC}${BLANKS:CC}; a=$'\e[K' ;;
                    A) ((CR > 0 && CR--)); a=$'\e[A' ;;
                esac ;;
            $'\b') ((CC > 0 && CC--)); a=$'\b' ;;
            $'\n') if ((CR < 23)); then ((CR++)); a=$'\e[B'; else SCREEN=("${SCREEN[@]:1}" "$BLANKS"); a=$'\n'; fi ;;
            $'\r') CC=0 a=$'\r' ;;
            $'\a') a=$'\a' ;;
        esac
        U_TEXT+=("$a") U_LEN+=($n)
    done
}
printf -v BLANKS '%80s' ''

clear_from() { # ESC J: from the cursor to the end of the screen
    local -i r
    SCREEN[CR]=${SCREEN[CR]:0:CC}${BLANKS:CC}
    for ((r = CR + 1; r < 24; r++)); do SCREEN[r]=$BLANKS; done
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
    printf '\e[?7h\e[24;1H\r\n'
    stty $stty_g
    trap - TSTP
    kill -TSTP $$
}

on_resume() { # (IFS may be read's empty one: a trap runs inside it; no read or $(...) in it - see GOALS)
    local IFS=$' \t\n'
    stty -echo -icanon -iexten
    printf '\e[?7l'
    Q_TEXT=() Q_DUE=() QH=0 QT=0                   # the screen as it is to be, at once
    now_us; LF=NOW PT=NOW
    redraw
    trap on_suspend TSTP
}

at_exit() {
    line_drop
    printf '\e[0m\e[?7h\e[24;1H\r\n'
    stty $stty_g 2>/dev/null
}

main() {
    init_chr
    if [[ $TEST == 1 ]]; then
        local l
        while IFS= read -r l; do
            case $l in
                t\ *) l=${l#t }; T_KEY[10#${l% *}]=10#${l#* } ;;
                k\ *) SCRIPT+=($((10#${l#k }))) ;;
                g\ *) l=$((10#${l#g })); ((l > 32767 && (l -= 65536))); GS+=($l) ;;
                H\ *) HOF_LINE=${l#H } ;;
                e\ *) STOP_AT=10#${l#e } ;;
            esac
        done
        trap 'echo "strays: $STRAYS, guessed wrong for $STRAYS_OFF" >&2' EXIT
        game
        exit 0
    fi
    [[ -t 0 && -t 1 ]] || { echo "jj needs a terminal"; exit 1; }
    local rows cols
    IFS=' ' read -r rows cols < <(stty size 2>/dev/null)
    ((${rows:-24} >= 24 && ${cols:-80} >= 80)) ||
        { echo "Terminal should be at least 80x24, current size is ${cols}x${rows}"; exit 1; }
    [[ -n ${EPOCHREALTIME:-} ]] || { echo "bash 5 or newer is needed (EPOCHREALTIME)"; exit 1; }
    ((BAUD)) && CT=10000000/BAUD
    clear_shadow
    stty_g=$(stty -g)
    trap at_exit EXIT
    trap exit TERM INT
    trap on_suspend TSTP
    trap on_resume CONT
    stty -echo -icanon -iexten
    printf '\e[?7l'                                # no wrapping at the last column, as on the VT52
    now_us; PT=NOW
    game
}

main "$@"
