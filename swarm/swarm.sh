#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev

# Swarm: a shooter in the manner of the arcade Galaxian (Namco, 1979), written in pure bash, drawn in braille dots
#
# Not a port: written from the genre's rules; the shapes, the numbers and the name are this game's own. A swarm
# of 36 hangs over the field in formation, swaying, its wings beating; now and then one of them peels off, loops
# over and dives at your ship, firing as it comes - a commander with up to two of its guards - and flies on off
# the bottom to come back into its place from the top. Your ship below moves left and right and has one shot in
# the air at a time. Clear the swarm and a faster one comes. One player, or two at one keyboard side by side.
#
# The field is 160 by 92 dots, 80x23 characters under the top line; from 160x47 on each dot is drawn twice as
# large. 30 frames a second.

set -u
export LC_ALL=C

usage() {
    echo "usage: $0 [-2] [-l level] [-g] [-s seed] [-h]"
    echo "  -2        two players at this keyboard, side by side"
    echo "  -l level  the swarm: 1 (slow to dive, one shot a diver) to 3 (quick, three shots); 2 by default"
    echo "  -g        the keys as a terminal sends them: a press sets the ship gliding until another (by default"
    echo "            the kitty keyboard protocol is used where the terminal has it: the ship moves while a key is"
    echo "            held)"
    echo "  -s seed   the same swarm for the same keys at the same moments"
    echo "keys: one player - left/right or A/D move, Space, up or W fire, down or S stop; two players - A D W S the"
    echo "first, the arrows (and Enter to fire) the second; P stop/continue; Esc end"
    exit 0
}

declare -i PLAYERS=1 LEVEL=2 LEGACY=0 SEED=0 SEEDSET=0
while getopts ":2l:gs:h" opt; do
    case $opt in
        2) PLAYERS=2 ;;
        l) [[ $OPTARG =~ ^[1-3]$ ]] || usage; LEVEL=$OPTARG ;;
        g) LEGACY=1 ;;
        s) [[ $OPTARG =~ ^[0-9]{1,9}$ ]] || usage; SEED=10#$OPTARG SEEDSET=1 ;;
        *) usage ;;
    esac
done

BEST_FILE=${HOME:-.}/.swarm
# For tests: SWARM_TEST=1 runs the game on a script from stdin, without a terminal or a clock (see test_main).
TEST=${SWARM_TEST:-0}

# ---- numbers --------------------------------------------------------------------------------------------
# Places and speeds in 1/16 of a dot (Q); directions in 1/64 of a turn (SIN: x4096).
declare -ai SIN=(0 401 799 1189 1567 1931 2276 2598 2896 3166 3406 3612 3784 3920 4017 4076 4096 4076 4017 3920
    3784 3612 3406 3166 2896 2598 2276 1931 1567 1189 799 401 0 -401 -799 -1189 -1567 -1931 -2276 -2598 -2896
    -3166 -3406 -3612 -3784 -3920 -4017 -4076 -4096 -4076 -4017 -3920 -3784 -3612 -3406 -3166 -2896 -2598 -2276
    -1931 -1567 -1189 -799 -401)
declare -i FW=160 FH=92 Q=16 FRAME=33333
declare -i SW=9 SH=6 SHIPY=85 SHIPV=32 MISV=80 XGAP=14 YGAP=9 TOP=6 LOOPR=10 VXMAX=20 EXTRA=7000
# the swarm at each level: frames between dives (in the first wave), divers at once, shots a diver and the
# frames between them (FSP to twice that), the shots' speed, the divers' speed down, their steering
declare -ai DGAP=(0 120 80 50) MAXD=(0 2 3 4) NSHOT=(0 1 2 3) FSP=(0 12 7 4) BV=(0 32 40 48) DV=(0 18 22 26)
declare -ai STEER=(0 1 2 3)
declare -ai PTSF=(0 30 50 60) PTSD=(0 60 100 150)      # points: in formation, diving (drone, guard, commander)

declare -i RN=0
rnd() { ((SEED = (SEED * 1103515245 + 12345) & 0x7fffffff, RN = SEED >> 8)); }    # RN: 0 to 8388607

# ---- the shapes: 9 by 6 dots, two of each alien (the wings up and down) ------------------------------------
declare -A SHAPE=(
[D0]='.#.....#. ..#.#.#.. .#######. ##.###.## #..###..# ...#.#...'
[D1]='...#.#... #..#.#..# ##.###.## .#######. ..#.#.#.. .#.....#.'
[G0]='#...#...# ##.###.## .#######. ..#.#.#.. .#######. #...#...#'
[G1]='....#.... #..###..# #.#####.# ###.#.### ..#####.. .#.....#.'
[C0]='...###... .#.###.#. ######### #.##.##.# ..#####.. ..#...#..'
[C1]='...###... #..###..# ######### ..##.##.. .#######. .#.....#.'
[S0]='....#.... ....#.... ...###... .#.###.#. ######### ##.#.#.##'
)
KINDS=('' D G C)                                        # 1 drone, 2 guard, 3 commander

# ---- the display: braille cells; CUR and INK this frame's, SHOWN what the terminal has ---------------------
declare -ai CUR=() INK=() SHOWN=() DOT=(1 8 2 16 4 32 64 128)
declare -a BR=() SG=()
declare -A EXPR=()
declare -i ROWS=24 COLS=80 Z=1 OR=0 OC=0 K=0
# inks: 1 stars, 2 drones, 3 guards, 4 commanders, 5 their shots, 6 your shot, 7 ship 1, 8 ship 2, 9 sparks
SGC=('' '0;2;37' '0;96' '0;95' '0;93' '0;1;91' '0;1;97' '0;1;97' '0;1;92' '0;1;93')
init_braille() { # BR[v]: the braille character of dots v, as UTF-8 bytes (U+2800 + v)
    local -i v
    for ((v = 1; v < 256; v++)); do
        printf -v 'BR[v]' "\\xe2\\x$(printf %x $((0xa0 + (v >> 6))))\\x$(printf %x $((0x80 + (v & 63))))"
    done
    BR[0]=' '
    for v in ${!SGC[@]}; do SG[v]=$'\e['"${SGC[v]}m"; done
}

layout() { # the field in the middle of the terminal under the top line; each dot doubled where there is room
    local sz
    sz=$(stty size 2>/dev/null)
    [[ $sz =~ ^([0-9]+)\ ([0-9]+)$ ]] && ROWS=${BASH_REMATCH[1]} COLS=${BASH_REMATCH[2]}
    ((ROWS > 0 && COLS > 0)) || { ROWS=24 COLS=80; }
    ((Z = COLS >= FW && ROWS - 1 >= FH / 2 ? 2 : 1))
    ((OR = (ROWS - 1 - Z * FH / 4) / 2, OC = (COLS - Z * FW / 2) / 2, OR < 0 && (OR = 0), OC < 0 && (OC = 0)))
    EXPR=()
}

shape_expr() { # shape_expr NAME PHASE: EXPR[NAME PHASE], the arithmetic that draws the shape's dots into CUR (the
    local rows=${SHAPE[$1]} row c                  # cells from b on) and its ink K into INK, for its top left at
    local -i px py x y dx dy cell                  # phase PHASE of a cell (Z 1: (y & 3) * 2 + (x & 1); Z 2: y & 1)
    local -A bits=()
    local out=''
    if ((Z == 1)); then ((py = $2 >> 1, px = $2 & 1)); else ((py = $2, px = 0)); fi
    dy=0
    for row in $rows; do
        for ((dx = 0; dx < ${#row}; dx++)); do
            [[ ${row:dx:1} == '#' ]] || continue
            if ((Z == 1)); then
                ((x = px + dx, y = py + dy, cell = (y >> 2) * COLS + (x >> 1)))
                bits[$cell]=$((${bits[$cell]:-0} | DOT[(y & 3) * 2 + (x & 1)]))
            else
                ((y = py + dy, cell = (y >> 1) * COLS + dx))
                bits[$cell]=$((${bits[$cell]:-0} | ((y & 1) ? 228 : 27)))
            fi
        done
        ((dy++))
    done
    for c in "${!bits[@]}"; do out+=",CUR[b+$c]|=${bits[$c]},INK[b+$c]<K&&(INK[b+$c]=K)"; done
    EXPR[$1 $2]=${out#,}
}

plot() { # plot X Y INK: a dot of the field (dots), if it is on it
    local -i x=$1 y=$2 c
    ((x < 0 || x >= FW || y < 0 || y >= FH)) && return
    if ((Z == 1)); then
        ((c = (OR + (y >> 2)) * COLS + OC + (x >> 1), CUR[c] |= DOT[(y & 3) * 2 + (x & 1)]))
    else
        ((c = (OR + (y >> 1)) * COLS + OC + x, CUR[c] |= (y & 1) ? 228 : 27))
    fi
    (($3 > INK[c])) && INK[c]=$3
}

draw() { # draw NAME X Y INK: a shape, its top left at the field's dot (X, Y); dot by dot where it is not all on it
    local -i x=$2 y=$3 b p dx dy
    local row
    K=$4
    ((x + SW <= 0 || x >= FW || y + SH <= 0 || y >= FH)) && return
    if ((x >= 0 && x + SW <= FW && y >= 0 && y + SH <= FH)); then
        if ((Z == 1)); then ((p = (y & 3) * 2 + (x & 1), b = (OR + (y >> 2)) * COLS + OC + (x >> 1)))
        else ((p = y & 1, b = (OR + (y >> 1)) * COLS + OC + x)); fi
        [[ -n ${EXPR[$1 $p]:-} ]] || shape_expr $1 $p
        ((${EXPR[$1 $p]}))
    else
        dy=0
        for row in ${SHAPE[$1]}; do
            for ((dx = 0; dx < ${#row}; dx++)); do [[ ${row:dx:1} == '#' ]] && plot $((x + dx)) $((y + dy)) $4; done
            ((dy++))
        done
    fi
}

# ---- the game ---------------------------------------------------------------------------------------------
# The swarm: slot s (0-35) in row SR (0 the commanders' - 2 of them, 1 the guards' - 6, 2-4 the drones' - 8, 10,
# 10) and column SC (0-9). Each alien: its kind AK (0 none), its mode AM (0 in formation, 1 looping out, 2 diving,
# 3 coming back from the top, 4 a guard flying with its commander AL at AOX, AOY from it), its top left AX, AY
# (Q), its loop's angle AA, side AS (-1 left, 1 right) and centre ACX, ACY; its speed AVX, AVY; its shots left AF
# and the frames to the next AFT; the player it dives at AT; for a commander, the guards with it shot down AB.
declare -ai SR=() SC=() AK=() AM=() AX=() AY=() AA=() AS=() ACX=() ACY=() AVX=() AVY=() AF=() AFT=() AT=() AL=()
declare -ai AOX=() AOY=() AB=()
declare -i FX=0 FV=5 NALIVE=0 DIVET=0 WAVE=0 WT=0 MODE=0 FRAMES=0 OVERT=0 BEST=0
# The players: the ship's middle PX (Q); PA 1 in play, 0 lost and waiting (PT frames), -1 out; ships PL (the one
# in play too), score PS, the extra ship given PE; the shot MY (Q, its tip; -1 not in the air) at MX
declare -ai PX=(0 0) PA=(-1 -1) PL=(3 3) PS=(0 0) PE=(0 0) PT=(0 0) MX=(0 0) MY=(-1 -1)
# Their shots: BX BY BVX BVY (Q), BL in the air; the sparks: KX KY KVX KVY (Q), KL frames left, KI ink
declare -ai BX=() BY=() BVX=() BVY=() BL=() KX=() KY=() KVX=() KVY=() KL=() KI=()
# The stars: TX TY (dots), drifting down
declare -ai TX=() TY=()

slot_x() { X=$((FX + SC[$1] * XGAP * Q)); }
declare -i X=0
formation() { # a new swarm in its slots
    local -i s=0 r c
    local -ai first=(3 2 1 0 0) last=(6 7 8 9 9)
    for ((r = 0; r < 5; r++)); do
        for ((c = first[r]; c <= last[r]; c++)); do
            ((r == 0 && c != 3 && c != 6)) && continue
            ((SR[s] = r, SC[s] = c, AK[s] = r == 0 ? 3 : (r == 1 ? 2 : 1), AM[s] = 0, AY[s] = (TOP + r * YGAP) * Q))
            ((s++))
        done
    done
    ((NALIVE = s, FX = (FW - 9 * XGAP - SW) / 2 * Q))
    for ((s = 0; s < NALIVE; s++)); do ((AX[s] = FX + SC[s] * XGAP * Q)); done
    BL=()
}

new_wave() {
    ((WAVE++, WT = 75))
    formation
    gap
}
gap() { # DIVET: the frames to the next dive, fewer as the waves go on
    local -i g=$((DGAP[LEVEL] * 8 / (7 + WAVE)))
    ((NALIVE <= 5 && (g /= 3), g < 12 && (g = 12)))
    rnd
    ((DIVET = g / 2 + RN % (g + 1)))
}

spawn() { # spawn P: the player's ship into play at its place
    ((PA[$1] = 1, PX[$1] = (PLAYERS == 1 ? FW / 2 : ($1 == 0 ? FW / 3 : 2 * FW / 3)) * Q, MY[$1] = -1))
}
new_game() {
    local -i p
    AK=() AM=() BL=() KL=()
    ((WAVE = 0, MODE = 1))
    for ((p = 0; p < 2; p++)); do
        ((PL[p] = 3, PS[p] = 0, PE[p] = 0, PT[p] = 0, MY[p] = -1))
        if ((p < PLAYERS)); then spawn $p; else PA[p]=-1; fi
    done
    new_wave
}

points() { # points P N
    ((MODE == 1)) || return
    ((PS[$1] += $2, PS[$1] > BEST && (BEST = PS[$1])))
    ((!PE[$1] && PS[$1] >= EXTRA)) && ((PE[$1] = 1, PL[$1]++))
}

sparks() { # sparks X Y N INK LIFE: X Y in Q
    local -i n=$3 i=0 v k
    for ((; n > 0; n--)); do
        while ((KL[i] + 0)); do ((i++)); done
        rnd; ((k = RN & 63)); rnd; ((v = 8 + RN % 24))
        rnd; ((KX[i] = $1, KY[i] = $2, KVX[i] = v * SIN[k] / 4096, KVY[i] = -v * SIN[(k + 16) & 63] / 4096,
               KL[i] = $5 / 2 + RN % ($5 / 2 + 1), KI[i] = $4))
    done
}

kill_alien() { # kill_alien S P: shot down by player P (-1: by a collision with no one's shot)
    local -i s=$1 p=$2 pts j
    if ((AM[s] == 0 || AM[s] == 3)); then pts=${PTSF[AK[s]]}; else pts=${PTSD[AK[s]]}; fi
    ((AK[s] == 3 && AM[s] != 0 && AM[s] != 3 && (pts += 100 * AB[s])))      # a commander after its guards: more
    ((AM[s] == 4 && AK[AL[s]] && AM[AL[s]] != 0 && (AB[AL[s]]++)))
    ((p >= 0)) && points $p $pts
    sparks $((AX[s] + SW * Q / 2)) $((AY[s] + SH * Q / 2)) 10 9 14
    for j in ${!AL[@]}; do                                  # its guards fly on by themselves
        ((AM[j] == 4 && AL[j] == s && AK[j])) && ((AM[j] = 2, AVY[j] = DV[LEVEL], AVX[j] = 0))
    done
    ((AK[s] = 0, NALIVE--))
    LASTPTS=$pts
}
declare -i LASTPTS=0

dive() { # dive S: the alien loops out of the formation, a commander with up to two guards beside it below
    local -i s=$1 j n=0 best d
    local -ai near=()
    ((AM[s] = 1, AA[s] = 0, AB[s] = 0, AS[s] = SC[s] < 5 ? -1 : 1, ACX[s] = AX[s] + AS[s] * LOOPR * Q, ACY[s] = AY[s],
      AF[s] = NSHOT[LEVEL]))
    rnd; ((AFT[s] = RN % FSP[LEVEL]))
    target $s
    if ((AK[s] == 3)); then
        for j in ${!AK[@]}; do
            ((AK[j] == 2 && AM[j] == 0 && SC[j] - SC[s] <= 1 && SC[s] - SC[j] <= 1)) && near+=($j)
        done
        for j in "${near[@]}"; do
            ((n == 2)) && break
            ((AM[j] = 4, AL[j] = s, AOX[j] = AX[j] - AX[s], AOY[j] = AY[j] - AY[s], AF[j] = NSHOT[LEVEL], n++))
            rnd; ((AFT[j] = RN % FSP[LEVEL]))
        done
    fi
}
target() { # AT[S]: a player in play to dive at
    local -i s=$1
    rnd
    if ((PLAYERS == 2 && PA[0] == 1 && PA[1] == 1)); then AT[s]=$((RN & 1))
    elif ((PA[1] == 1)); then AT[s]=1
    else AT[s]=0; fi
}

choose_diver() { # a dive now and then: from the ends of the rows, sometimes a commander with its guards
    local -i s d=0 n=0 max=MAXD[LEVEL]+WAVE/2
    local -ai cand=() cmd=()
    ((PA[0] == 1 || PA[1] == 1)) || return
    for s in ${!AK[@]}; do
        ((AK[s])) || continue
        ((AM[s] == 1 || AM[s] == 2)) && ((d++))
        ((AM[s] == 0)) || continue
        ((AK[s] == 3)) && cmd+=($s)
    done
    ((NALIVE <= 5 && (max = NALIVE)))
    ((d >= max)) && return
    for s in ${!AK[@]}; do
        ((AK[s] && AM[s] == 0)) || continue
        open_side $s && cand+=($s)
    done
    ((${#cand[@]})) || return
    rnd
    if ((${#cmd[@]} && RN % 5 < 1 + (WAVE > 2))); then dive ${cmd[RN % ${#cmd[@]}]}; return; fi
    rnd
    dive ${cand[RN % ${#cand[@]}]}
}
open_side() { # status 0: alien S has no one in formation beside it on one side or the other (it can get out)
    local -i s=$1 j l=1 r=1
    for j in ${!AK[@]}; do
        ((AK[j] && AM[j] == 0 && SR[j] == SR[s])) || continue
        ((SC[j] == SC[s] - 1)) && l=0
        ((SC[j] == SC[s] + 1)) && r=0
    done
    ((l || r))
}

fire_at() { # fire_at S: the alien's shot, down towards its player
    local -i s=$1 bx by tx i=0 vx t
    ((bx = AX[s] + SW * Q / 2, by = AY[s] + SH * Q, tx = PX[AT[s]], t = (SHIPY * Q - by) / BV[LEVEL], t < 1 && (t = 1),
      vx = (tx - bx) / t, vx > 12 && (vx = 12), vx < -12 && (vx = -12)))
    while ((BL[i] + 0)); do ((i++)); done
    ((BX[i] = bx, BY[i] = by, BVX[i] = vx, BVY[i] = BV[LEVEL], BL[i] = 1))
}

move_alien() { # a frame of an alien out of formation
    local -i s=$1 l tx a
    case ${AM[s]} in
        1) ((a = ++AA[s], AX[s] = ACX[s] - AS[s] * LOOPR * Q * SIN[(a + 16) & 63] / 4096,
             AY[s] = ACY[s] - LOOPR * Q * SIN[a & 63] / 4096))
           ((a >= 32)) && ((AM[s] = 2, AVY[s] = DV[LEVEL], AVX[s] = AS[s] * 6)) ;;
        2) ((PA[AT[s]] == 1)) || target $s
           ((tx = PX[AT[s]] - SW * Q / 2, AVX[s] += tx > AX[s] ? STEER[LEVEL] : -STEER[LEVEL],
             AVX[s] > VXMAX && (AVX[s] = VXMAX), AVX[s] < -VXMAX && (AVX[s] = -VXMAX),
             AX[s] += AVX[s], AY[s] += AVY[s]))
           shoot $s
           ((AY[s] > FH * Q)) && ((AM[s] = 3, AY[s] = -8 * Q)) ;;
        3) slot_x $s
           ((AX[s] = X, AY[s] += 24, AY[s] >= (TOP + SR[s] * YGAP) * Q && (AM[s] = 0, AY[s] = (TOP + SR[s] * YGAP) * Q))) ;;
        4) ((l = AL[s], AX[s] = AX[l] + AOX[s], AY[s] = AY[l] + AOY[s]))
           ((AM[l] == 1)) || shoot $s
           ((AY[s] > FH * Q)) && ((AM[s] = 3, AY[s] = -8 * Q)) ;;
    esac
}
shoot() { # the diver's shots: between 14 and 72 dots down the field, a few frames apart
    local -i s=$1
    ((AF[s] > 0 && AY[s] > 14 * Q && AY[s] < 72 * Q && --AFT[s] <= 0)) || return
    fire_at $s
    rnd
    ((AF[s]--, AFT[s] = FSP[LEVEL] + RN % FSP[LEVEL]))
}

lose_ship() { # lose_ship P
    local -i p=$1
    sparks ${PX[p]} $(((SHIPY + 3) * Q)) 24 9 30
    ((PA[p] = 0, PT[p] = 75, PL[p]--, MY[p] = -1))
    ((PL[p] > 0)) || PA[p]=-1
    if ((PA[0] < 0 && PA[1] < 0)); then ((MODE = 2, OVERT = 90)); fi
}

clear_at() { # status 0: nothing of the swarm's near where player P's ship comes back
    local -i p=$1 x i
    ((x = (PLAYERS == 1 ? FW / 2 : (p == 0 ? FW / 3 : 2 * FW / 3)) * Q))
    for i in ${!AK[@]}; do
        ((AK[i] && (AM[i] == 2 || AM[i] == 4) && AY[i] > 40 * Q && AX[i] > x - 30 * Q && AX[i] < x + 20 * Q)) && return 1
    done
    for i in ${!BL[@]}; do
        ((BL[i] && BX[i] > x - 20 * Q && BX[i] < x + 20 * Q)) && return 1
    done
    return 0
}

step() { # a frame of the game
    local -i p s i n x y hit
    ((FRAMES++))
    for i in ${!TX[@]}; do ((FRAMES % 4 == i % 4 && ++TY[i] >= FH && (TY[i] = 0))); done
    ((FX += FV, FX < 4 * Q && (FV = -FV), FX > (FW - 9 * XGAP - SW - 4) * Q && (FV = -FV)))
    for s in ${!AK[@]}; do ((AK[s] && AM[s] == 0)) && ((AX[s] = FX + SC[s] * XGAP * Q)); done
    for i in ${!KL[@]}; do
        ((KL[i])) && ((KX[i] += KVX[i], KY[i] += KVY[i], KL[i]--))
    done
    ((MODE == 1)) || { ((MODE == 2 && OVERT > 0 && OVERT--)); return; }

    for ((p = 0; p < PLAYERS; p++)); do                     # the ships, their shots
        if ((PA[p] == 1)); then
            ((PX[p] += KM[p] * SHIPV, PX[p] < 5 * Q && (PX[p] = 5 * Q), PX[p] > (FW - 5) * Q && (PX[p] = (FW - 5) * Q)))
            ((KF[p] && MY[p] < 0)) && ((MX[p] = PX[p], MY[p] = SHIPY * Q - Q))
        elif ((PA[p] == 0 && --PT[p] <= 0)); then
            ((WT == 0)) && clear_at $p && spawn $p
        fi
        ((MY[p] >= 0)) || continue
        for n in 1 2; do                                    # in two steps: no alien jumped over
            ((MY[p] -= MISV / 2))
            if ((MY[p] < 0)); then MY[p]=-1; break; fi
            hit=-1
            for s in ${!AK[@]}; do
                ((AK[s] && MX[p] >= AX[s] && MX[p] < AX[s] + SW * Q && MY[p] >= AY[s] && MY[p] < AY[s] + SH * Q + 2 * Q)) &&
                    { hit=s; break; }
            done
            if ((hit >= 0)); then kill_alien $hit $p; MY[p]=-1; break; fi
        done
    done

    for s in ${!AK[@]}; do                                  # the swarm
        ((AK[s] && AM[s])) || continue
        move_alien $s
        for ((p = 0; p < PLAYERS; p++)); do                 # into a ship
            ((PA[p] == 1 && AK[s] && AY[s] + SH * Q > (SHIPY + 1) * Q && AY[s] < (SHIPY + SH - 1) * Q &&
              AX[s] + SW * Q > PX[p] - 3 * Q && AX[s] < PX[p] + 3 * Q)) || continue
            kill_alien $s $p
            lose_ship $p
        done
    done
    for i in ${!BL[@]}; do                                  # its shots
        ((BL[i])) || continue
        ((BX[i] += BVX[i], BY[i] += BVY[i]))
        if ((BY[i] >= FH * Q)); then unset 'BL[i]'; continue; fi
        for ((p = 0; p < PLAYERS; p++)); do
            ((PA[p] == 1 && BY[i] >= (SHIPY + 1) * Q && BY[i] < (SHIPY + SH) * Q && BX[i] >= PX[p] - 4 * Q &&
              BX[i] < PX[p] + 5 * Q)) || continue
            unset 'BL[i]'
            lose_ship $p
            break
        done
    done
    ((MODE == 1)) || return

    if ((WT > 0)); then ((WT--))
    elif ((--DIVET <= 0)); then choose_diver; gap
    fi
    if ((NALIVE == 0)); then                                # the swarm gone: the next, when its sparks are
        n=0
        for i in ${!KL[@]}; do ((KL[i] && n++)); done
        ((n == 0)) && new_wave
    fi
}

# ---- the picture ------------------------------------------------------------------------------------------
picture() { # this frame's dots
    local -i s i p f
    CUR=() INK=()
    for i in ${!TX[@]}; do plot ${TX[i]} ${TY[i]} 1; done
    for s in ${!AK[@]}; do
        ((AK[s])) || continue
        ((f = AM[s] == 0 || AM[s] == 3 ? (FRAMES >> 4) & 1 : (FRAMES >> 2) & 1))
        draw ${KINDS[AK[s]]}$f $((AX[s] >> 4)) $((AY[s] >> 4)) $((AK[s] + 1))
    done
    for i in ${!BL[@]}; do ((BL[i])) && { plot $((BX[i] >> 4)) $((BY[i] >> 4)) 5; plot $((BX[i] >> 4)) $(((BY[i] >> 4) + 1)) 5; }; done
    for ((p = 0; p < PLAYERS; p++)); do
        ((PA[p] == 1)) || continue
        draw S0 $(((PX[p] >> 4) - 4)) $SHIPY $((7 + p))
        if ((MY[p] >= 0)); then
            for i in 0 1 2; do plot $((MX[p] >> 4)) $(((MY[p] >> 4) + i)) 6; done
        else
            plot $((PX[p] >> 4)) $((SHIPY - 1)) 6                      # the shot ready on the nose
        fi
    done
    for i in ${!KL[@]}; do ((KL[i])) && plot $((KX[i] >> 4)) $((KY[i] >> 4)) ${KI[i]}; done
}

STATUS=''
status() { # the top line: each player's score and ships, the wave, the best
    local s t
    if ((PLAYERS == 1)); then
        printf -v s ' SCORE %-7d SHIPS %d   WAVE %-3d BEST %d' ${PS[0]} $((PL[0] < 0 ? 0 : PL[0])) $WAVE $BEST
    else
        printf -v s ' 1UP %-7d SHIPS %d   2UP %-7d SHIPS %d   WAVE %-3d BEST %d' ${PS[0]} ${PL[0]} ${PS[1]} ${PL[1]} \
            $WAVE $BEST
    fi
    ((STATS)) && s+="  F$FRAMES D$DIVET N$NALIVE X$((PX[0] >> 4)),$((PX[1] >> 4)) M$((MY[0] < 0 ? -1 : MY[0] >> 4)),$((MY[1] < 0 ? -1 : MY[1] >> 4))"
    s=${s:0:COLS}
    [[ $s == "$STATUS" ]] && return
    STATUS=$s
    printf '\e[1;1H\e[2K\e[7m%s\e[K\e[0m' "$s"
}

MSG='' MSGSHOWN=''
render() { # the cells that changed to the terminal; a message over them
    local out='' c
    local -i v last=-2 sg=-1 lines=0
    if [[ $MSGSHOWN != "$MSG" ]]; then              # the old message's rows cleared, their cells drawn again
        for ((c = ROWS / 2 - 2; c < ROWS / 2 + 3; c++)); do out+=$'\e['"$c;1H"$'\e[2K'; done
        for ((c = (ROWS / 2 - 4) * COLS; c < (ROWS / 2 + 1) * COLS; c++)); do SHOWN[c]=-1; done
        MSGSHOWN=$MSG lines=1
    fi
    for c in ${!CUR[@]} ${!SHOWN[@]}; do
        ((v = ${CUR[c]:-0}, v && (v |= INK[c] << 8), v == ${SHOWN[c]:--1})) && continue
        if ((v)); then SHOWN[c]=v; else unset 'SHOWN[c]'; fi
        ((c == last + 1 && c % COLS)) || out+=$'\e['"$((c / COLS + 2));$((c % COLS + 1))H"
        ((v >> 8 == sg)) || { out+=${SG[v >> 8]:-$'\e[0m'}; ((sg = v >> 8)); }
        out+=${BR[v & 255]}
        last=c
    done
    [[ -n $out ]] && printf '%s\e[0m' "$out"
    ((lines)) && borders
    status
    [[ -n $MSG ]] && message "$MSG"
}
message() { # lines over the middle of the field, | between them
    local IFS='|' l w
    local -a ls=($1)
    local -i r=$((ROWS / 2 - 1))
    for l in "${ls[@]}"; do
        w=${l//[$'\x80'-$'\xbf']/}
        printf '\e[%d;%dH\e[0;1m %s \e[0m' $((r++)) $(((COLS - ${#w}) / 2)) "$l"
    done
}
borders() { # thin lines either side of the field, where the terminal is wider than it
    local -i r
    ((OC > 0)) || return
    for ((r = 0; r < Z * FH / 4; r++)); do
        printf '\e[%d;%dH\e[2m\xe2\x94\x82\e[%d;%dH\xe2\x94\x82\e[0m' $((r + 2 + OR)) $OC $((r + 2 + OR)) $((OC + Z * FW / 2 + 1))
    done
}
redraw() { SHOWN=() STATUS='' MSGSHOWN='-'; printf '\e[0m\e[H\e[2J'; }

# ---- the keys ---------------------------------------------------------------------------------------------
# Each key is a player's (0 or 1) and an action. With the kitty keyboard protocol a ship moves while its key is
# down; without it (-g, or a terminal without the protocol) a press sets it gliding that way until the other
# way, the stop key or the edge. Fire goes by presses.
declare -A KEYS=()
set_keys() {
    if ((PLAYERS == 1)); then
        KEYS=([left]='0 left' [a]='0 left' [right]='0 right' [d]='0 right' [up]='0 fire' [w]='0 fire'
              [space]='0 fire' [down]='0 stop' [s]='0 stop')
    else
        KEYS=([a]='0 left' [d]='0 right' [w]='0 fire' [space]='0 fire' [s]='0 stop'
              [left]='1 left' [right]='1 right' [up]='1 fire' [enter]='1 fire' [down]='1 stop')
    fi
}
declare -A DOWN=() TAPPED=()
declare -ai GL=(0 0) PF=(0 0) KM=(0 0) KF=(0 0)
declare -i KITTY=0 PAUSED=0 GO=0 QUIT=0 NOW=0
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
key_event() { # key_event KEY KIND: KIND 1 down, 2 repeat, 3 up
    local k=$1 what p a
    [[ $k == ' ' ]] && k=space
    [[ $k == space || $k == enter ]] && (($2 == 1)) && GO=1
    what=${KEYS[$k]:-}
    if [[ -n $what ]]; then
        p=${what% *} a=${what#* }
        if [[ $a == fire ]]; then (($2 != 3)) && PF[p]=1; return; fi
        if ((KITTY)); then
            if (($2 == 3)); then unset "DOWN[$what]"; else DOWN[$what]=1 TAPPED[$what]=1; fi
            [[ $a == left ]] && (($2 == 1)) && unset "DOWN[$p right]" "TAPPED[$p right]"
            [[ $a == right ]] && (($2 == 1)) && unset "DOWN[$p left]" "TAPPED[$p left]"
        elif (($2 != 3)); then
            case $a in left) GL[p]=-1 ;; right) GL[p]=1 ;; stop) GL[p]=0 ;; esac
        fi
        return
    fi
    case $k in
        p) (($2 == 1)) && PAUSED=1 GO=1 ;;
        esc) (($2 == 1)) && QUIT=1 ;;
    esac
}
arrow() { # arrow A|B|C|D KIND
    case $1 in A) key_event up $2 ;; B) key_event down $2 ;; C) key_event right $2 ;; D) key_event left $2 ;; esac
}
read_keys() { # all the keys there are
    local k seq
    local -i code kind
    while key_there; do
        IFS= read -rsn1 -d '' k || { QUIT=1; return; }
        if [[ $k == $'\e' ]]; then
            if ! key_within_us 20000; then key_event esc 1; continue; fi
            IFS= read -rsn1 -d '' k || { QUIT=1; return; }
            if [[ $k == O ]]; then                 # SS3: the arrows in the application mode
                key_within_us 20000 && IFS= read -rsn1 -d '' k && arrow "$k" 1
                continue
            fi
            if [[ $k != '[' ]]; then key_event esc 1; continue; fi
            seq=''
            while key_within_us 20000 && IFS= read -rsn1 -d '' k; do seq+=$k; [[ $k == [A-Za-z~] ]] && break; done
            if [[ $seq =~ ^([0-9]*)(;([0-9]*)(:([0-9]+))?)?([ABCD])$ ]]; then   # an arrow: [1;mods[:kind]]
                arrow "${BASH_REMATCH[6]}" "${BASH_REMATCH[5]:-1}"
                continue
            fi
            [[ $seq == *u ]] || continue           # kitty: code[:shifted];mods[:kind]u
            seq=${seq%u}
            [[ $seq =~ ^([0-9]+)(:[0-9]*)*(;([0-9]+)?(:([0-9]+))?)? ]] || continue
            code=${BASH_REMATCH[1]} kind=${BASH_REMATCH[6]:-1}
            if ((code == 27)); then key_event esc $kind
            elif ((code == 13)); then key_event enter $kind
            elif ((code == 99 && ${BASH_REMATCH[4]:-1} == 5)); then QUIT=1    # Ctrl-C
            elif ((code >= 32 && code < 127)); then
                printf -v k "\\x$(printf %x $code)"; key_event "${k,}" $kind
            fi
        elif [[ $k == $'\x03' ]]; then QUIT=1
        elif [[ $k == [$'\r\n'] ]]; then key_event enter 1
        else
            key_event "${k,}" 1
        fi
    done
}
take_keys() { # KM: each ship's move this frame (-1, 0, 1); KF: its fire
    local -i p l r
    for p in 0 1; do
        if ((KITTY)); then
            ((l = ${DOWN[$p left]:-0} || ${TAPPED[$p left]:-0}, r = ${DOWN[$p right]:-0} || ${TAPPED[$p right]:-0},
              KM[p] = r - l))
        else
            ((KM[p] = GL[p]))
            ((PA[p] == 1 && (PX[p] <= 5 * Q && GL[p] < 0 || PX[p] >= (FW - 5) * Q && GL[p] > 0) && (GL[p] = 0)))
        fi
        ((KF[p] = PF[p], PF[p] = 0))
    done
    TAPPED=()
}
clear_keys() { DOWN=() TAPPED=(); GL=(0 0) PF=(0 0) KM=(0 0) KF=(0 0); PAUSED=0 GO=0; }
kitty_probe() { # does the terminal speak the kitty keyboard protocol? (half a second for its answers)
    local r='' k
    local -i end
    printf '\e[?u\e[c'
    now_us; ((end = NOW + 500000))
    while ((NOW < end)) && key_within_us $((end - NOW)) && IFS= read -rsn1 -d '' k; do
        r+=$k
        [[ $r =~ $'\e'\[\?[0-9\;]*c$ ]] && break
        now_us
    done
    [[ $r =~ $'\e'\[\?[0-9]+u ]]
}
wait_go() { # until Space, Enter or P (or Esc)
    clear_keys
    while ((!QUIT)); do
        key_within_us 200000 || continue
        read_keys
        ((GO)) && break
    done
    clear_keys
    ((QUIT)) && exit 0
}

save_best() {
    local old=0
    [[ -r $BEST_FILE ]] && read -r old < "$BEST_FILE"
    [[ $old =~ ^[0-9]{1,9}$ ]] || old=0
    ((BEST > 10#$old)) && echo $BEST 2>/dev/null > "$BEST_FILE"
    return 0
}
load_best() {
    local s=''
    [[ -r $BEST_FILE ]] && read -r s < "$BEST_FILE"
    [[ $s =~ ^[0-9]{1,9}$ ]] && BEST=10#$s
    return 0
}

terminal_on() {
    stty -echo -icanon -iexten
    printf '\e[?1049h\e[?25l'
    ((KITTY)) && printf '\e[>11u'
}
terminal_off() {
    ((KITTY)) && printf '\e[<u'
    printf '\e[0m\e[?25h\e[?1049l'
    stty $stty_g 2>/dev/null
}
at_exit() {
    terminal_off
    ((TEST)) || save_best
    ((STATS && NF)) && echo "frames $NF, bash's own time $((BUSY / NF)) us a frame"
    return 0
}
on_suspend() { terminal_off; trap - TSTP; kill -TSTP $$; }
on_resume() { local IFS=$' \t\n'; terminal_on; redraw; trap on_suspend TSTP; now_us; NEXTF=NOW; }
declare -i RESIZED=0 NEXTF=0 T0=0 BUSY=0 NF=0 STATS=${SWARM_STATS:-0}
stty_g=''

stars() { local -i i; for ((i = 0; i < 24; i++)); do rnd; TX[i]=$((RN % FW)); rnd; TY[i]=$((RN % FH)); done; }

title() {
    local k
    if ((PLAYERS == 1)); then k=$'\xe2\x86\x90 \xe2\x86\x92 move   Space fire'
    else k=$'A D move, W fire   \xe2\x86\x90 \xe2\x86\x92 move, \xe2\x86\x91 fire'; fi
    ((KITTY)) || k+=$'   \xe2\x86\x93 stop'
    MSG="S W A R M|$k   P stop|Space - play   Esc - the end"
}

play() {
    local -i behind
    init_braille
    load_best
    set_keys
    layout
    redraw
    stars
    formation
    title
    now_us; NEXTF=NOW
    while ((!QUIT)); do
        if ((RESIZED)); then RESIZED=0; layout; redraw; fi
        read_keys
        if ((PAUSED)); then
            ((MODE == 1)) && { message 'stopped - P goes on'; wait_go; redraw; now_us; NEXTF=NOW; continue; }
            PAUSED=0
        fi
        if ((MODE != 1 && GO && (MODE == 0 || OVERT == 0))); then
            GO=0; save_best; new_game; MSG=''; clear_keys
        fi
        GO=0
        take_keys
        ((MODE == 1)) || KM=(0 0) KF=(0 0)
        ((STATS)) && now_us && ((T0 = NOW))
        step
        if ((MODE == 1)); then
            if ((WT > 0)); then MSG="WAVE $WAVE"; else MSG=''; fi
        elif ((MODE == 2)); then
            ((OVERT == 89)) && save_best
            if ((PLAYERS == 1)); then MSG="G A M E   O V E R|score ${PS[0]}|"
            else MSG="G A M E   O V E R|1UP ${PS[0]}   2UP ${PS[1]}|"; fi
            ((OVERT == 0)) && MSG+='Space - again   Esc - the end'
        fi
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
# SWARM_TEST=1: the game on a script, a line a command: "seed N", "players N", "level N", "new" (a game),
# "clear" (no swarm, no shots), "alien S KIND MODE X Y" (slot S's alien: X Y its top left in dots), "dive S",
# "kill S P" (alien S shot down by player P),
# "ship P X" (in play, at X dots), "set NAME VALUE", "f N KEYS" (N frames; KEYS: l r f for player 1, L R F for
# player 2 - held, fire pressed every frame), "draw" (the cells: "D" and "cell value" pairs). After each frame:
# "F frame mode wave nalive divet fx | p0 state ships score x shot_y | p1 ... | divers s mode x y ... | shots
# n x y ... | formation s ...". Places in dots (fx: the formation's left, column 0's alien's left edge).
test_state() {
    local s
    local -i i p
    s="F $FRAMES $MODE $WAVE $NALIVE $DIVET $((FX >> 4))"
    for p in 0 1; do s+=" | p$p ${PA[p]} ${PL[p]} ${PS[p]} $((PX[p] >> 4)) $((MY[p] < 0 ? -1 : MY[p] >> 4))"; done
    s+=' | divers'
    for i in ${!AK[@]}; do ((AK[i] && AM[i])) && s+=" $i ${AM[i]} $((AX[i] >> 4)) $((AY[i] >> 4))"; done
    local -i n=0
    for i in ${!BL[@]}; do ((BL[i])) && ((n++)); done
    s+=" | shots $n"
    for i in ${!BL[@]}; do ((BL[i])) && s+=" $((BX[i] >> 4)) $((BY[i] >> 4))"; done
    s+=' | formation'
    for i in ${!AK[@]}; do ((AK[i] && !AM[i])) && s+=" $i"; done
    echo "$s"
}
test_main() {
    local l keys w
    local -i n i s
    stty() { echo "24 80"; }
    layout
    set_keys
    while IFS= read -r l; do
        set -- $l
        case ${1:-} in
            seed) SEED=$2 ;;
            players) PLAYERS=$2; set_keys ;;
            level) LEVEL=$2 ;;
            new) new_game ;;
            clear) AK=() AM=() BL=() KL=(); NALIVE=0 ;;
            alien) s=$2
                   ((AK[s] == 0 && NALIVE++, AK[s] = $3, AM[s] = $4, AX[s] = $5 * Q, AY[s] = $6 * Q, AVX[s] = 0,
                     AVY[s] = DV[LEVEL], AF[s] = 0)) ;;
            dive) dive $2 ;;
            kill) kill_alien $2 $3 ;;
            ship) ((PA[$2] = 1, PX[$2] = $3 * Q, MY[$2] = -1)) ;;
            set) printf -v "$2" '%d' "$3" ;;
            f) n=$2 keys=${3:-}
               while ((n-- > 0)); do
                   ((KM[0] = 0, KM[1] = 0, KF[0] = 0, KF[1] = 0))
                   [[ $keys == *l* ]] && ((KM[0]--)); [[ $keys == *r* ]] && ((KM[0]++)); [[ $keys == *f* ]] && KF[0]=1
                   [[ $keys == *L* ]] && ((KM[1]--)); [[ $keys == *R* ]] && ((KM[1]++)); [[ $keys == *F* ]] && KF[1]=1
                   step
                   test_state
               done ;;
            draw) picture; w='D'; for i in ${!CUR[@]}; do w+=" $i ${CUR[i]}"; done; echo "$w" ;;
        esac
    done
}

main() {
    if ((TEST)); then test_main; exit 0; fi
    [[ -t 0 && -t 1 ]] || { echo "swarm needs a terminal"; exit 1; }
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
    stty -echo -icanon -iexten
    ((LEGACY)) || { kitty_probe && KITTY=1; }
    terminal_on
    play
}

main "$@"
