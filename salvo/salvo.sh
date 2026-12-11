#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev

# Salvo: an artillery duel, written in pure bash, drawn in braille dots
#
# Not a port: written from the genre's rules (the artillery games of the mainframes and of the 1980s); the shapes,
# the numbers and the rest are this game's own. Two guns on a range of hills, the wind blowing across. In turn each
# sets the barrel's elevation and the charge, and fires; the shell flies, the wind carrying it, and blows a crater
# where it falls - a gun within its blast is destroyed, and the round goes to the other. The first to win three
# rounds wins. Play the computer (three levels) or another player at the same keyboard, or watch the computer play
# itself.
#
# The world is 320 units wide and 160 high, drawn as large as the terminal allows, two by four dots to a character,
# under the top line. 30 frames a second.
#
# Keys, for whoever's turn it is: left and right move the barrel's tip that way (a degree a press), up and down the
# charge (PgUp and PgDn ten at a time), Space or Enter fires; P stops and goes on; Esc ends.

set -u
export LC_ALL=C

usage() {
    echo "usage: $0 [-2 | -0] [-l level] [-r rounds] [-s seed] [-h]"
    echo "  -2         two players at this keyboard (by default the computer plays the right-hand gun)"
    echo "  -0         the computer plays both guns"
    echo "  -l level   the computer's aim: 1 (wild, slow to learn) to 3 (close at once); 2 by default"
    echo "  -r rounds  the rounds to win the match, 1-9 (3 by default)"
    echo "  -s seed    the same hills and winds for the same shots"
    echo "keys: left/right the barrel, up/down the charge (PgUp/PgDn by 10), Space or Enter fire; P stop; Esc end"
    exit 0
}

declare -i HUMANS=1 LEVEL=2 ROUNDS=3 SEED=0 SEEDSET=0
while getopts ":20l:r:s:h" opt; do
    case $opt in
        2) HUMANS=2 ;;
        0) HUMANS=0 ;;
        l) [[ $OPTARG =~ ^[1-3]$ ]] || usage; LEVEL=$OPTARG ;;
        r) [[ $OPTARG =~ ^[1-9]$ ]] || usage; ROUNDS=$OPTARG ;;
        s) [[ $OPTARG =~ ^[0-9]{1,9}$ ]] || usage; SEED=10#$OPTARG SEEDSET=1 ;;
        *) usage ;;
    esac
done
# For tests: SALVO_TEST=1 runs the game on a script from stdin, without a terminal or a clock (see test_main).
TEST=${SALVO_TEST:-0}

# ---- numbers --------------------------------------------------------------------------------------------
# Places in 1/256 of a unit (Q); speeds in Q a frame, accelerations in Q a frame per frame. The elevation in
# degrees above the horizontal, towards the other gun; the charge 0-100.
declare -i Q=256 WW=320 WH=160 FRAME=33333
declare -i GRAV=15 SPEED=13 WINDK=3 BLAST=8 HITR=7 MAXW=15
# gravity; a charge's speed (100: 1300 Q a frame, 5 units); the wind's push (a point of it 3/10 Q a frame per frame:
# the strongest a third of the gravity);
# the blast's radius (units); within HITR of a gun the shell bursts on it; the strongest wind
declare -ai SIN=(0 71 143 214 286 357 428 499 570 641 711 782 852 921 991 1060 1129 1198 1266 1334 1401 1468 1534
    1600 1666 1731 1796 1860 1923 1986 2048 2110 2171 2231 2290 2349 2408 2465 2522 2578 2633 2687 2741 2793 2845
    2896 2946 2996 3044 3091 3138 3183 3228 3271 3314 3355 3396 3435 3474 3511 3547 3582 3617 3650 3681 3712 3742
    3770 3798 3824 3849 3873 3896 3917 3937 3956 3974 3991 4006 4021 4034 4046 4056 4065 4074 4080 4086 4090 4094
    4095 4096)
declare -ai DEPTH=(8 8 8 8 7 6 5 4 0)                     # the crater's depth DEPTH[|dx|] (a circle of BLAST)
declare -ai NOISE=(0 70 40 18) LEARN=(0 75 60 45)         # the computer's error (units off) and its shrinking a shot

declare -i RN=0
rnd() { ((SEED = (SEED * 1103515245 + 12345) & 0x7fffffff, RN = SEED >> 8)); }    # RN: 0 to 8388607

sinq() { local -i a=$1; ((a < 0 && (a += 360), a %= 360,
    X = a <= 90 ? SIN[a] : (a <= 180 ? SIN[180 - a] : (a <= 270 ? -SIN[a - 180] : -SIN[360 - a])))); }

# ---- the state ------------------------------------------------------------------------------------------
declare -ai H=() GX=(0 0) GY=(0 0) ANG=(45 45) POW=(50 50) WINS=(0 0) ALIVE=(1 1) TRAIL=() SHOTS=(0 0)
declare -ai TRX=() TRY=()                                  # the flying shell's trail (units)
declare -a LAST=('' '')                                     # each gun's last shot's trail, "x y x y ..."
declare -i WACC=0 TURN=0 MODE=0 WIND=0 SX=0 SY=0 SVX=0 SVY=0 BX=0 BY=0 BT=0 WAIT=0 FRAMES=0 ROUND=0 OVER=0 X=0 LOSER=-1
# MODE 0 before a match, 1 aiming, 2 the shell flying, 3 the blast, 4 a round won (WAIT frames), 5 the match over
declare -i AIA=0 AIP=0 AIT=0 DIRTYG=1
# the computer's aim: where it is turning the barrel and setting the charge to; its next step's frame

hills() { # H: the ground's height at each unit - three waves of random phase and height, and a little roughness
    local -i x a1 a2 a3 p1 p2 p3 h
    rnd; ((a1 = 18 + RN % 22, p1 = RN % 360)); rnd; ((a2 = 8 + RN % 14, p2 = RN % 360))
    rnd; ((a3 = 3 + RN % 5, p3 = RN % 360))
    H=()
    for ((x = 0; x < WW; x++)); do
        sinq $((x * 360 / 320 + p1)); ((h = 55 + a1 * X / 4096))
        sinq $((x * 3 * 360 / 320 + p2)); ((h += a2 * X / 4096))
        sinq $((x * 7 * 360 / 320 + p3)); ((h += a3 * X / 4096))
        ((H[x] = h < 8 ? 8 : (h > 115 ? 115 : h)))
    done
}

place_guns() { # each gun on a flat stretch it is given, somewhere in its fifth of the range
    local -i g x c h
    for g in 0 1; do
        rnd; ((x = g ? 230 + RN % 60 : 30 + RN % 60))
        ((h = 0)); for ((c = x - 6; c <= x + 6; c++)); do ((h += H[c])); done; ((h /= 13))
        for ((c = x - 6; c <= x + 6; c++)); do H[c]=h; done
        ((GX[g] = x, GY[g] = h))
    done
}

new_round() {
    hills
    place_guns
    rnd; ((WIND = RN % (2 * MAXW + 1) - MAXW))
    ((ALIVE[0] = ALIVE[1] = 1, SHOTS[0] = SHOTS[1] = 0, ROUND++, DIRTYG = 1))
    ((ANG[0] = ANG[1] = 45, POW[0] = POW[1] = 50))
    LAST=('' '')
    ((TURN = LOSER >= 0 ? LOSER : (ROUND - 1) % 2))
    start_turn
}
next_wind() { rnd; ((WIND += RN % 7 - 3, WIND > MAXW && (WIND = MAXW), WIND < -MAXW && (WIND = -MAXW))); }  # a turn's
new_match() { ((WINS[0] = WINS[1] = 0, ROUND = 0, LOSER = -1, OVER = 0)); names; new_round; }
human() { (($1 == 0 && HUMANS >= 1 || $1 == 1 && HUMANS == 2)); }
start_turn() {
    ((MODE = 1))
    human $TURN || ai_aim
}

# ---- the shell ------------------------------------------------------------------------------------------
fire() { # the shell leaves the barrel's tip
    local -i d=$((TURN ? -1 : 1)) c s v=$((POW[TURN] * SPEED))
    sinq $((90 - ANG[TURN])); c=X; sinq ${ANG[TURN]}; s=X
    ((SX = (GX[TURN] << 8) + d * c * 11 * Q / 4096, SY = ((GY[TURN] + 6) << 8) + s * 11 * Q / 4096))
    ((SVX = d * v * c / 4096, SVY = v * s / 4096, WACC = 0, MODE = 2, SHOTS[TURN]++))
    TRX=() TRY=()
}

shell_step() { # a frame of flight, in four steps: 0 still flying; 1 burst (BX BY), 2 gone off the side
    local -i i x y g
    for ((i = 0; i < 4; i++)); do
        ((SX += SVX / 4, SY += SVY / 4))
        ((x = SX >> 8, y = SY >> 8))
        ((x < 0 || x >= WW)) && return 2
        for g in 0 1; do
            ((ALIVE[g] && (x - GX[g]) * (x - GX[g]) + (y - GY[g] - 3) * (y - GY[g] - 3) <= HITR * HITR)) &&
                { ((BX = x, BY = y)); return 1; }
        done
        ((y <= H[x])) && { ((BX = x, BY = y > H[x] ? H[x] : y)); return 1; }
    done
    ((SVY -= GRAV, WACC += WIND * WINDK, SVX += WACC / 10, WACC %= 10))
    ((TRX[${#TRX[@]}] = x, TRY[${#TRY[@]}] = y))
    return 0
}

declare -i SIMX=0
simulate() { # where a shot of elevation $1 and charge $2 from the gun TURN ends: X (units across, -1 off the side;
             # SIMX where it was then)
    local -i sx=$SX sy=$SY svx=$SVX svy=$SVY a=${ANG[TURN]} p=${POW[TURN]} r n=0 tx=${#TRX[@]}
    local -ai trx=("${TRX[@]}") try=("${TRY[@]}")
    ((ANG[TURN] = $1, POW[TURN] = $2))
    fire
    ((SHOTS[TURN]--, MODE = 1))
    while ((n++ < 600)); do
        shell_step; r=$?
        ((r == 0)) && continue
        ((X = r == 1 ? BX : -1))
        break
    done
    ((r == 0)) && X=-1
    ((SIMX = SX >> 8, SX = sx, SY = sy, SVX = svx, SVY = svy, ANG[TURN] = a, POW[TURN] = p))
    TRX=("${trx[@]}") TRY=("${try[@]}")
}

blast() { # the crater, the guns in it destroyed, the guns settling on the ground left
    local -i x d g
    for ((x = BX - BLAST; x <= BX + BLAST; x++)); do
        ((x < 0 || x >= WW)) && continue
        ((d = BY - DEPTH[x < BX ? BX - x : x - BX], d < 0 && (d = 0)))
        ((H[x] > d && (H[x] = d)))
    done
    for g in 0 1; do
        ((ALIVE[g] && (BX - GX[g]) ** 2 + (BY - GY[g] - 3) ** 2 <= (BLAST + 3) ** 2)) && ALIVE[g]=0
        ((GY[g] = H[GX[g]]))
    done
    DIRTYG=1
}

next_turn() { # the other gun's turn, the wind changing; after forty shots and neither gun hit, the round again
    if ((SHOTS[0] + SHOTS[1] >= 40)); then
        MSG='A STALEMATE: FORTY SHOTS|the round again'
        ((MODE = 4, WAIT = 90))
        return
    fi
    ((TURN = 1 - TURN))
    next_wind
    start_turn
}

end_blast() { # the next turn; or the round to whoever is left (to neither: both destroyed)
    local -i w
    if ((ALIVE[0] && ALIVE[1])); then next_turn; return; fi
    if ((ALIVE[0] || ALIVE[1])); then
        ((w = ALIVE[0] ? 0 : 1, WINS[w]++, LOSER = 1 - w))
        ((WINS[w] >= ROUNDS)) && OVER=1
        if ((w)); then MSG=$NAME1; else MSG=$NAME0; fi
        if ((HUMANS == 1 && w == 0)); then MSG+=' WIN'; else MSG+=' WINS'; fi
        MSG+=" THE $( ((OVER)) && echo MATCH || echo ROUND)|${WINS[0]} : ${WINS[1]}"
    else
        MSG='BOTH GUNS DESTROYED|the round again'
    fi
    ((MODE = 4, WAIT = OVER ? 60 : 90))
}

# ---- the computer ---------------------------------------------------------------------------------------
ai_aim() { # the computer's aim: off the other gun by an error (less, shot by shot), the charge that lands there, at
    #        the first elevation it can be found for (by halving: the more charge, the farther)
    local -i e a lo hi mid t d=$((TURN ? -1 : 1)) bp=50 ba=45 err berr=9999 n
    rnd
    ((e = NOISE[LEVEL] * (RN % 201 - 100) / 100))
    for ((n = 0; n < SHOTS[TURN]; n++)); do ((e = e * LEARN[LEVEL] / 100)); done
    ((t = GX[1 - TURN] + e, t < 0 && (t = 0), t >= WW && (t = WW - 1)))
    for a in 45 55 35 65 28 72 20 80 86; do
        ((lo = 5, hi = 100))
        for ((n = 0; n < 9; n++)); do
            ((mid = (lo + hi) / 2))
            simulate $a $mid
            if ((X < 0)); then
                ((err = 999))
                if (((SIMX - t) * d > 0)); then hi=mid; else lo=mid; fi
            else
                ((err = (X - t) * d))
                if ((err > 0)); then hi=mid; else lo=mid; fi
                ((err < 0 && (err = -err)))
            fi
            ((err < berr)) && ((berr = err, bp = mid, ba = a))
            ((hi - lo <= 1)) && break
        done
        ((berr <= 3)) && break
    done
    ((AIA = ba, AIP = bp, AIT = FRAMES + 20))
}

ai_step() { # a step of the computer's aiming a few frames apart, as a player would, then fire
    ((FRAMES < AIT)) && return
    if ((ANG[TURN] != AIA)); then ((ANG[TURN] += ANG[TURN] < AIA ? 1 : -1, AIT = FRAMES + 1))
    elif ((POW[TURN] != AIP)); then ((POW[TURN] += POW[TURN] < AIP ? 1 : -1, AIT = FRAMES + 1))
    else fire; fi
}

step() { # a frame of the game
    local -i r
    ((FRAMES++))
    case $MODE in
        1) human $TURN || ai_step ;;
        2) shell_step; r=$?
           if ((r)); then
               LAST[TURN]="${TRX[*]}|${TRY[*]}"
               if ((r == 1)); then ((MODE = 3, BT = 0)); else next_turn; fi
           fi ;;
        3) if ((++BT == 6)); then blast; elif ((BT >= 14)); then end_blast; fi ;;
        4) if ((--WAIT <= 0)); then if ((OVER)); then MODE=5; MSG+='|Space - again   Esc - the end'; else new_round; MSG=''; fi; fi ;;
    esac
}

# ---- the display ----------------------------------------------------------------------------------------
declare -ai CUR=() INK=() SHOWN=() GROUND=() DOT=(1 8 2 16 4 32 64 128)
declare -a BR=() SG=()
declare -i ROWS=24 COLS=80 S=0 GW=0 GH=0 OR=0 OC=0
SGC=('' '0;33' '0;1;96' '0;1;95' '0;36' '0;35' '0;1;97' '0;1;91' '0;1;93')
# inks: the ground, gun 1, gun 2, gun 1's last shot, gun 2's, the shell, the blast, its flash
init_braille() {
    local -i v
    for ((v = 1; v < 256; v++)); do
        printf -v 'BR[v]' "\\xe2\\x$(printf %x $((0xa0 + (v >> 6))))\\x$(printf %x $((0x80 + (v & 63))))"
    done
    BR[0]=' '
    for v in 1 2 3 4 5 6 7 8; do SG[v]=$'\e['"${SGC[v]}m"; done
}
layout() { # the world as large as the terminal allows under the top line, in the middle of it
    local sz
    sz=$(stty size 2>/dev/null)
    [[ $sz =~ ^([0-9]+)\ ([0-9]+)$ ]] && ROWS=${BASH_REMATCH[1]} COLS=${BASH_REMATCH[2]}
    ((ROWS > 0 && COLS > 0)) || { ROWS=24 COLS=80; }
    ((S = 2 * COLS * 256 / WW, S > 4 * (ROWS - 1) * 256 / WH && (S = 4 * (ROWS - 1) * 256 / WH)))
    ((GW = WW * S / 256, GH = WH * S / 256, OR = ((ROWS - 1) * 4 - GH) / 8, OC = (COLS - (GW + 1) / 2) / 2))
    DIRTYG=1
}

plot() { # plot X Y INK: a dot (in dots, Y from the top of the world's picture)
    local -i c
    (($1 < 0 || $1 >= GW || $2 < 0 || $2 >= GH)) && return
    ((c = ($2 >> 2) * COLS + ($1 >> 1), CUR[c] |= DOT[($2 & 3) * 2 + ($1 & 1)], $3 > INK[c] && (INK[c] = $3)))
}
wplot() { plot $(($1 * S >> 8)) $((GH - 1 - ($2 * S >> 8))) $3; }       # wplot X Y INK: at a place in units
wline() { # wline X0 Y0 X1 Y1 INK (units)
    local -i x0=$(($1 * S >> 8)) y0=$((GH - 1 - ($2 * S >> 8))) x1=$(($3 * S >> 8)) y1=$((GH - 1 - ($4 * S >> 8)))
    local -i dx dy sx sy e e2 n=0
    ((dx = x1 > x0 ? x1 - x0 : x0 - x1, dy = y1 > y0 ? y0 - y1 : y1 - y0, sx = x0 < x1 ? 1 : -1, sy = y0 < y1 ? 1 : -1,
      e = dx + dy))
    while ((n++ < 2000)); do
        plot $x0 $y0 $5
        ((x0 == x1 && y0 == y1)) && break
        ((e2 = 2 * e, e2 >= dy && (e += dy, x0 += sx), e2 <= dx && (e += dx, y0 += sy)))
    done
}

ground_cells() { # GROUND: the cells of the ground, the dots under its surface (made again after a crater)
    local -i dx top c r y v
    local -ai tops=()
    GROUND=()
    for ((dx = 0; dx < GW; dx++)); do ((tops[dx] = GH - 1 - (H[dx * 256 / S] * S >> 8))); done
    for ((dx = 0; dx < GW; dx++)); do
        top=${tops[dx]}
        for ((r = (top > 0 ? top : 0) >> 2; r < (GH + 3) >> 2; r++)); do
            ((c = r * COLS + (dx >> 1), v = 0))
            for ((y = 0; y < 4; y++)); do ((r * 4 + y >= top && r * 4 + y < GH && (v |= DOT[y * 2 + (dx & 1)]))); done
            ((GROUND[c] |= v))
        done
    done
    DIRTYG=0
}

gun() { # gun G: its body on the ground, its turret, its barrel at its elevation; or its wreck
    local -i g=$1 x=${GX[$1]} y=${GY[$1]} d=$(($1 ? -1 : 1)) c s i j k=$((2 + $1))
    if ((!ALIVE[g])); then
        for i in -7 -4 -2 1 3 6; do wplot $((x + i)) $((y + 1 + (i & 3))) 7; done
        return
    fi
    for ((j = 1; j <= 4; j++)); do
        for ((i = -7 + (j == 1); i <= 7 - (j == 1); i += 1)); do wplot $((x + i)) $((y + j)) $k; done
    done
    for ((j = 5; j <= 6; j++)); do for ((i = -3; i <= 3; i++)); do wplot $((x + i)) $((y + j)) $k; done; done
    sinq $((90 - ANG[g])); c=X; sinq ${ANG[g]}; s=X
    wline $x $((y + 6)) $((x + d * c * 11 / 4096)) $((y + 6 + s * 11 / 4096)) $k
}

picture() { # this frame's dots: the ground, the guns, the last shots' trails, the shell, the blast
    local -i g i n a b r k
    local -a xs ys
    ((DIRTYG)) && ground_cells
    CUR=() INK=()
    for i in ${!GROUND[@]}; do CUR[i]=${GROUND[i]} INK[i]=1; done
    for g in 0 1; do                                         # each gun's last shot, dotted
        [[ -n ${LAST[g]} ]] || continue
        xs=(${LAST[g]%|*}) ys=(${LAST[g]#*|})
        for ((i = 0; i < ${#xs[@]}; i += 2)); do wplot ${xs[i]} ${ys[i]} $((4 + g)); done
    done
    for g in 0 1; do gun $g; done
    if ((MODE == 2)); then
        n=${#TRX[@]}
        for ((i = 0; i < n; i++)); do wplot ${TRX[i]} ${TRY[i]} $((4 + TURN)); done
        wplot $((SX >> 8)) $((SY >> 8)) 6; wplot $(((SX >> 8) + 1)) $((SY >> 8)) 6
        wplot $((SX >> 8)) $(((SY >> 8) + 1)) 6; wplot $(((SX >> 8) + 1)) $(((SY >> 8) + 1)) 6
    elif ((MODE == 3)); then                                 # the blast: a growing ball, a flash in it
        ((r = BT < 6 ? BLAST * BT / 6 + 2 : BLAST + 2 - (BT - 6), k = BT < 6 ? 8 : 7))
        for ((a = -r; a <= r; a++)); do
            for ((b = -r; b <= r; b += 1)); do
                ((a * a + b * b <= r * r && (a * 7 + b * 13 + BT) % 3 != 0)) && wplot $((BX + a)) $((BY + b)) $k
            done
        done
    fi
}

STATUS=''
status() { # the top line: each gun's elevation and charge, the wind, the score; the gun whose turn it is lit
    local s l r w
    local -i i
    printf -v l 'ANGLE %2d  CHARGE %3d' ${ANG[0]} ${POW[0]}
    printf -v r 'ANGLE %2d  CHARGE %3d' ${ANG[1]} ${POW[1]}
    if ((WIND < 0)); then w=$'\xe2\x86\x90'" $((-WIND))"; elif ((WIND > 0)); then w="$WIND "$'\xe2\x86\x92'; else w='calm'; fi
    s=" $l   WIND $w   ${WINS[0]} : ${WINS[1]}   $r"
    printf -v s '%s' "$s"
    i=$(((COLS - ${#s} + 4) / 2)); ((i < 0 && (i = 0)))
    s="$(printf '%*s' $i '')$s"
    [[ "$TURN$MODE$s" == "$STATUS" ]] && return
    STATUS=$TURN$MODE$s
    if ((MODE == 1 || MODE == 2)); then
        if ((TURN == 0)); then s=${s/"$l"/$'\e[1;96m'"$l"$'\e[0;7m'}; else s=${s/"$r"/$'\e[1;95m'"$r"$'\e[0;7m'}; fi
    fi
    printf '\e[1;1H\e[2K\e[7m%s\e[K\e[0m' "$s"
}

MSG='' MSGSHOWN=''
render() { # the cells that changed to the terminal; a message over them
    local out='' c
    local -i v last=-2 sg=-1 cc
    if [[ $MSGSHOWN != "$MSG" ]]; then              # the old message's rows cleared, their cells drawn again
        for ((c = ROWS / 2 - 3; c < ROWS / 2 + 3; c++)); do out+=$'\e['"$c;1H"$'\e[2K'; done
        for ((c = (ROWS / 2 - 5 - OR) * COLS; c < (ROWS / 2 + 1 - OR) * COLS; c++)); do SHOWN[c]=-1; done
        MSGSHOWN=$MSG
    fi
    for c in ${!CUR[@]} ${!SHOWN[@]}; do
        ((v = ${CUR[c]:-0}, v && (v |= ${INK[c]:-0} << 8), v == ${SHOWN[c]:--1})) && continue
        if ((v)); then SHOWN[c]=v; else unset 'SHOWN[c]'; fi
        ((cc = c % COLS + OC, cc >= COLS)) && continue
        ((c == last + 1 && c % COLS)) || out+=$'\e['"$((c / COLS + 2 + OR));$((cc + 1))H"
        ((v >> 8 == sg)) || { out+=${SG[v >> 8]:-$'\e[0m'}; ((sg = v >> 8)); }
        out+=${BR[v & 255]}
        last=c
    done
    [[ -n $out ]] && printf '%s\e[0m' "$out"
    status
    [[ -n $MSG ]] && message "$MSG"
}
message() { # lines over the upper middle of the field, | between them
    local IFS='|' l w
    local -a ls=($1)
    local -i r=$((ROWS / 2 - 3))
    for l in "${ls[@]}"; do
        w=${l//[$'\x80'-$'\xbf']/}
        printf '\e[%d;%dH\e[1m%s\e[0m' $((r++)) $(((COLS - ${#w}) / 2 + 1)) "$l"
    done
}
redraw() { SHOWN=() STATUS='' MSGSHOWN=''; printf '\e[0m\e[H\e[2J'; }

# ---- the keys -------------------------------------------------------------------------------------------
declare -i PAUSED=0 GO=0 QUIT=0 NOW=0 KANG=0 KPOW=0 KFIRE=0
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
key_event() { # key_event KEY
    case $1 in
        left|a) ((KANG += TURN ? -1 : 1)) ;;                # the barrel's tip goes the arrow's way
        right|d) ((KANG += TURN ? 1 : -1)) ;;
        up|w) ((KPOW++)) ;;
        down|s) ((KPOW--)) ;;
        pgup) ((KPOW += 10)) ;;
        pgdn) ((KPOW -= 10)) ;;
        ' '|enter) KFIRE=1 GO=1 ;;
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
                5~) key_event pgup ;; 6~) key_event pgdn ;;
            esac
        elif [[ $k == $'\x03' ]]; then QUIT=1
        elif [[ $k == [$'\r\n'] ]]; then key_event enter
        else
            key_event "${k,}"
        fi
    done
}
take_keys() { # the keys to the gun whose turn it is, if a player's
    if ((MODE == 1)) && human $TURN; then
        ((ANG[TURN] += KANG, ANG[TURN] < 0 && (ANG[TURN] = 0), ANG[TURN] > 90 && (ANG[TURN] = 90)))
        ((POW[TURN] += KPOW, POW[TURN] < 1 && (POW[TURN] = 1), POW[TURN] > 100 && (POW[TURN] = 100)))
        ((KFIRE)) && fire
    fi
    ((KANG = KPOW = KFIRE = 0))
}
clear_keys() { ((KANG = KPOW = KFIRE = PAUSED = GO = 0)); }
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
on_resume() { local IFS=$' \t\n'; terminal_on; redraw; trap on_suspend TSTP; now_us; NEXTF=NOW; }
declare -i RESIZED=0 NEXTF=0 T0=0 BUSY=0 NF=0 STATS=${SALVO_STATS:-0}
stty_g=''
KEYHINT=$'\xe2\x86\x90\xe2\x86\x92 barrel   \xe2\x86\x91\xe2\x86\x93 charge   Space fire   P stop'

names() { # NAME0 NAME1: who plays each gun
    case $HUMANS in
        0) NAME0='THE COMPUTER (LEFT)' NAME1='THE COMPUTER (RIGHT)' ;;
        1) NAME0='YOU' NAME1='THE COMPUTER' ;;
        2) NAME0='THE LEFT GUN' NAME1='THE RIGHT GUN' ;;
    esac
}

play() {
    local -i behind
    init_braille
    layout
    names
    ((MODE = 0)); hills; place_guns
    MSG="S A L V O|$KEYHINT|first to win $ROUNDS rounds|Space - play   Esc - the end"
    redraw
    now_us; NEXTF=NOW
    while ((!QUIT)); do
        if ((RESIZED)); then RESIZED=0; layout; redraw; fi
        read_keys
        if ((PAUSED)); then
            if ((MODE >= 1 && MODE <= 4)); then message 'paused - P goes on'; wait_go; redraw; now_us; NEXTF=NOW; continue; fi
            PAUSED=0
        fi
        if ((GO && (MODE == 0 || MODE == 5))); then clear_keys; new_match; MSG=''; fi
        take_keys
        GO=0
        ((STATS)) && now_us && ((T0 = NOW))
        step
        picture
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
# SALVO_TEST=1: commands from stdin: "seed N", "humans N", "level N", "new" (a match), "flat H" (the ground flat at
# H, the guns at 60 and 260 on it), "wind N", "turn G", "aim ANGLE CHARGE" (the gun whose turn it is), "fire",
# "f N" (N frames), "sim ANGLE CHARGE" (prints "S x": where that shot would end, -1 off the side), "ground X"
# (prints "G X height"), "ai" (prints "A angle charge": the computer's aim), "set NAME VALUE". After each frame: "F frame mode turn
# | wins w0 w1 | alive a0 a1 | guns x0 y0 x1 y1 | shell x y | angle a0 a1 charge c0 c1 | wind w | shots s0 s1".
test_state() {
    echo "F $FRAMES $MODE $TURN | wins ${WINS[0]} ${WINS[1]} | alive ${ALIVE[0]} ${ALIVE[1]} |" \
        "guns ${GX[0]} ${GY[0]} ${GX[1]} ${GY[1]} | shell $((SX >> 8)) $((SY >> 8)) |" \
        "angle ${ANG[0]} ${ANG[1]} charge ${POW[0]} ${POW[1]} | wind $WIND | shots ${SHOTS[0]} ${SHOTS[1]}"
}
test_main() {
    local l
    local -i n x
    names
    while IFS= read -r l; do
        set -- $l
        case ${1:-} in
            seed) SEED=$2 ;;
            humans) HUMANS=$2 ;;
            level) LEVEL=$2 ;;
            new) new_match ;;
            flat) for ((x = 0; x < WW; x++)); do H[x]=$2; done; ((GX[0] = 60, GX[1] = 260, GY[0] = GY[1] = $2)) ;;
            wind) WIND=$2 ;;
            turn) TURN=$2; MODE=1 ;;
            aim) ((ANG[TURN] = $2, POW[TURN] = $3)) ;;
            fire) fire ;;
            f) n=$2; while ((n-- > 0)); do step; test_state; done ;;
            sim) simulate $2 $3; echo "S $X" ;;
            ground) echo "G $2 ${H[$2]}" ;;
            ai) ai_aim; echo "A $AIA $AIP" ;;
            set) printf -v "$2" '%d' "$3" ;;
        esac
    done
}

main() {
    if ((TEST)); then test_main; exit 0; fi
    [[ -t 0 && -t 1 ]] || { echo "salvo needs a terminal"; exit 1; }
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
