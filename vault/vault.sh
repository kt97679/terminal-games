#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev

# Vault: a maze under the ground with a running, climbing, jumping figure in it, written in pure bash, drawn in
# braille dots and block characters
#
# Not a port: the maze, the figures, the numbers and the name are this game's own. You go down into a vault - two
# storeys of a maze on the screen at a time, corridors, ladders, gaps in the floor, spikes - to find the key and the
# gate it opens; on the way there are treasures, weapons (a sword, a bow, an axe) and those who keep them: rats,
# bats, guards, archers, bones that get up again, and from the second vault on its warden. Behind the gate is the
# next vault, deeper and larger. Every vault is made anew.
#
# The figures are not pictures: each is a skeleton - a lean, and the angles of the thighs, knees, arms and elbows
# (POSE) - drawn limb by limb into dots when it is first needed (figure, limb), 24 dots high in a terminal of
# 80x24 and 48 from 160x47 on, with twice the detail. The field is 160 by 92 dots under the top line; walls,
# floors and ladders are block and line characters lit by the torches. 30 frames a second.

set -u
export LC_ALL=C

usage() {
    echo "usage: $0 [-l level] [-v vault] [-g] [-8] [-s seed] [-h]"
    echo "  -l level  the keepers: 1 (few and slow) to 3 (many, quick, parrying); 2 by default"
    echo "  -v vault  start in this vault (1 to 9)"
    echo "  -g        the keys as a terminal sends them: a press sets you running until another (by default the"
    echo "            kitty keyboard protocol is used where the terminal has it: you run while a key is held)"
    echo "  -8        256 colours, even where the terminal says it has more"
    echo "  -s seed   the same vaults, and the same luck for the same keys at the same moments"
    echo "keys: left/right or A/D run; up or W jump, climb up a ladder; down or S duck, climb down (with -g: stop);"
    echo "Space strike; X, F or Enter shoot; 1 2 3 the fists, the sword, the axe; M the map; P stop/continue; Esc end"
    exit 0
}

declare -i LEVEL=2 LEGACY=0 SEED=0 SEED0=0 SEEDSET=0 FIRST=1 TRUE=0
[[ ${COLORTERM:-} == truecolor || ${COLORTERM:-} == 24bit ]] && TRUE=1
while getopts ":l:v:g8s:h" opt; do
    case $opt in
        l) [[ $OPTARG =~ ^[1-3]$ ]] || usage; LEVEL=$OPTARG ;;
        v) [[ $OPTARG =~ ^[1-9]$ ]] || usage; FIRST=$OPTARG ;;
        g) LEGACY=1 ;;
        8) TRUE=0 ;;
        s) [[ $OPTARG =~ ^[0-9]{1,9}$ ]] || usage; SEED=10#$OPTARG SEEDSET=1 ;;
        *) usage ;;
    esac
done

BEST_FILE=${HOME:-.}/.vault
# For tests: VAULT_TEST=1 runs the game on a script from stdin, without a terminal or a clock (see test_main).
TEST=${VAULT_TEST:-0}

# ---- numbers ----------------------------------------------------------------------------------------------
# Places and speeds in 1/16 of a dot (Q). A tile is a character: 2 dots by 4. A room of the maze is 16 tiles by 11:
# a floor (one tile thick) and 10 of open space, 40 dots; the figure is 24 high.
declare -i Q=16 FRAME=33333 RW=16 RH=11
declare -i RUNV=36 JUMPV=73 GRAV=10 FALLV=72 CLIMBV=24 HIGH=22 LOW=13
declare -i RN=0
rnd() { ((SEED = (SEED * 1103515245 + 12345) & 0x7fffffff, RN = SEED >> 8)); }    # RN: 0 to 8388607

# sines, x4096, of 0 to 90 degrees, then SD: of 0 to 449 (the cosine of a is SD[a + 90])
declare -ai S90=(0 71 143 214 286 357 428 499 570 641 711 782 852 921 991 1060 1129 1198 1266 1334 1401 1468 1534
    1600 1666 1731 1796 1860 1923 1986 2048 2110 2171 2231 2290 2349 2408 2465 2522 2578 2633 2687 2741 2793 2845
    2896 2946 2996 3044 3091 3138 3183 3228 3271 3314 3355 3396 3435 3474 3511 3547 3582 3617 3650 3681 3712 3742
    3770 3798 3824 3849 3873 3896 3917 3937 3956 3974 3991 4006 4021 4034 4046 4056 4065 4074 4080 4086 4090 4094
    4095 4096)
declare -ai SD=()
for ((i = 0; i < 450; i++)); do
    ((k = i % 360, SD[i] = k <= 90 ? S90[k] : k <= 180 ? S90[180 - k] : k <= 270 ? -S90[k - 180] : -S90[360 - k]))
done

# ---- the figures ------------------------------------------------------------------------------------------
# A pose seen from the side, facing right, in degrees: the body's lean forward; the near leg - its thigh from
# straight down, forward positive, and the bend of its knee; the far leg; the near arm - its upper arm, and the bend
# of its elbow; the far arm; the height of the lowest foot above the ground in 1/16 of a dot; the direction of the
# weapon in the near hand (0 down, 90 forward, 180 up).
declare -A POSE=(
[stand0]='2 7 5 -9 4 6 18 -10 22 0 40'      [stand1]='3 8 8 -10 7 8 22 -12 26 0 40'
[hold]='4 14 12 -14 8 24 60 -10 40 0 140'   [turn]='-8 30 20 -4 30 -40 70 30 60 0 40'
[jump0]='10 62 78 -18 14 150 25 -50 40 0 190' [jump1]='16 72 70 -42 40 120 20 -70 30 0 160'
[jump2]='6 48 40 -12 42 95 25 -80 -10 0 150'  [fall]='-4 30 45 -8 60 140 15 -130 -15 0 190'
[land]='28 62 95 20 88 40 30 -60 20 0 120'  [crouch]='34 88 128 40 122 50 60 20 70 0 120'
[punch0]='-2 18 16 -22 14 -40 120 40 90 0 0' [punch1]='14 34 34 -28 8 88 4 -30 100 0 0'
[kick0]='-10 40 90 -8 12 -30 100 40 90 0 0' [kick1]='-22 88 4 -6 14 -40 60 60 60 0 0'
[swing0]='-8 14 12 -20 14 -150 -35 40 70 0 215' [swing1]='10 36 36 -28 8 112 12 -20 60 0 125'
[swing2]='18 44 44 -32 8 70 10 -40 50 0 78' [swing3]='20 40 42 -30 10 28 10 -40 50 0 30'
[shoot0]='0 16 10 -18 8 60 60 88 2 0 0'     [shoot1]='-2 18 10 -20 8 -80 165 90 0 0 0'
[hurt]='-24 24 20 -6 30 60 20 -30 30 0 60'  [die1]='-40 50 60 20 70 100 20 -80 10 0 60'
[die2]='-68 80 60 60 80 140 10 -120 0 0 60' [die3]='-89 86 12 74 30 -40 10 -120 10 0 60'
[reach0]='8 16 10 -14 12 82 4 74 8 0 0'     [reach1]='10 -10 12 18 14 78 8 84 0 0 0'
[reach2]='8 -14 12 16 10 74 8 82 4 0 0'     [reach3]='10 18 14 -10 12 84 0 78 8 0 0'
[walk0]='4 22 6 -20 12 -18 20 18 24 0 40'   [walk1]='4 6 10 -4 40 -4 20 6 20 4 40'
[walk2]='4 -20 12 22 6 18 24 -18 20 0 40'   [walk3]='4 -4 40 6 10 6 20 -4 20 4 40'
)
# From behind, on a ladder: the lean; the right leg's thigh (outwards) and knee, the left's; the right arm's upper
# arm (outwards) and elbow, the left's.
declare -A BACK=([climb0]='0 62 74 14 22 64 116 168 14' [climb1]='3 44 56 30 40 110 70 150 36'
[climb2]='0 14 22 62 74 168 14 64 116' [away0]='0 8 20 4 6 14 6 10 14'
[away1]='0 4 6 8 20 10 14 14 6' [climb3]='-3 30 40 44 56 150 36 110 70')
# The run, twelve poses a cycle: the near thigh, its knee, the lift; the far leg is half a cycle behind, the arms
# swing against the legs
run_poses() {
    local -ai t=(35 24 8 -10 -22 -14 6 32 50 55 49 41) k=(15 34 38 24 12 45 88 104 92 62 30 16)
    local -ai u=(8 0 0 0 10 22 8 0 0 0 10 22)
    local -i i j s
    for ((i = 0; i < 12; i++)); do
        ((j = (i + 6) % 12, s = SD[i * 30 + 90]))
        POSE[run$i]="14 ${t[i]} ${k[i]} ${t[j]} ${k[j]} $((-5 - 50 * s / 4096)) $((80 - 20 * s / 4096))"
        POSE[run$i]+=" $((-5 + 50 * s / 4096)) $((80 + 20 * s / 4096)) ${u[i]} 150"
    done
}
run_poses
# The parts, each with its colour (PAL), 16 colours a kind of figure
declare -i P_ARM2=1 P_LEG2=2 P_BOOT=3 P_BODY=4 P_HAIR=5 P_SKIN=6 P_LEG=7 P_ARM=8 P_STEEL=9 P_MORE=10
# The kinds: 1 rat and bat, 2 guard, 3 archer, 4 bones, 5 warden, 6 arrows, 7 you, 8 sparks and words, 9 things
declare -ai SCALE=(0 100 100 98 100 136 100 100 100 100) THICK=(0 100 108 100 62 112 100 100 100 100)
declare -A SMALL=(      # the figures without a skeleton: lines "x1 y1 x2 y2 radius part", 1/16 of a dot, y up is -
[rat0]='-48 -40 32 -38 30 1 60 -34 84 -28 18 1 48 -70 50 -66 12 2 -70 -34 -140 -56 7 2 -40 -14 -56 -4 8 2 30 -14 44 -4 8 2 70 -40 70 -40 6 3'
[rat1]='-48 -44 32 -40 30 1 60 -36 84 -30 18 1 48 -72 50 -68 12 2 -70 -38 -140 -24 7 2 -40 -14 -24 -4 8 2 30 -14 14 -4 8 2 70 -42 70 -42 6 3'
[bat0]='0 -20 0 6 20 1 0 -10 52 -56 10 2 52 -56 108 -34 9 2 40 -44 60 -10 8 2 0 -10 -52 -56 10 2 -52 -56 -108 -34 9 2 -40 -44 -60 -10 8 2 -8 -34 -12 -44 7 1 8 -34 12 -44 7 1'
[bat1]='0 -20 0 6 20 1 0 -14 56 -22 10 2 56 -22 104 8 9 2 40 -20 44 14 8 2 0 -14 -56 -22 10 2 -56 -22 -104 8 9 2 -40 -20 -44 14 8 2 -8 -34 -12 -44 7 1 8 -34 12 -44 7 1'
[bat2]='0 -20 0 6 20 1 0 -10 44 16 10 2 44 16 72 56 9 2 0 -10 -44 16 10 2 -44 16 -72 56 9 2 -8 -34 -12 -44 7 1 8 -34 12 -44 7 1'
[hang]='-10 12 -6 66 14 2 10 12 6 66 14 2 0 60 0 76 16 1 0 0 0 12 7 1'
[arrow]='-72 8 60 8 9 1 56 8 80 8 11 2 -76 -8 -62 8 7 3 -76 24 -62 8 7 3'
[coin]='0 -44 0 -44 40 1 -8 -56 -8 -34 6 2'
[goblet]='-36 -112 36 -112 14 1 -26 -92 26 -92 16 1 0 -80 0 -24 9 1 -30 -8 30 -8 9 1 -20 -108 -14 -96 6 2'
[gem]='-28 -72 28 -72 22 3 0 -64 0 -18 18 3 -14 -46 14 -46 18 3 -20 -80 -6 -80 7 4'
[crown]='-50 -16 50 -16 14 1 -52 -20 -54 -76 11 1 -26 -20 0 -84 10 1 0 -84 26 -20 10 1 52 -20 54 -76 11 1 -20 -30 20 -30 18 1 0 -36 0 -36 10 5'
[potion]='0 -40 0 -36 40 5 0 -72 0 -108 13 2 -16 -112 16 -112 7 6 -16 -52 -14 -34 8 4'
[key]='-26 -138 0 -166 9 1 0 -166 26 -138 9 1 26 -138 0 -110 9 1 0 -110 -26 -138 9 1 0 -106 0 -12 9 1 0 -14 34 -14 9 1 0 -46 28 -46 9 1'
[sword]='0 -8 0 -128 10 2 -42 -128 42 -128 9 1 0 -132 0 -172 9 6'
[axe]='0 -4 0 -190 9 6 -10 -160 50 -176 14 2 54 -196 62 -128 14 2 10 -150 56 -140 12 2'
[bow]='-26 -8 22 -46 9 6 22 -46 30 -92 9 6 30 -92 22 -138 9 6 22 -138 -26 -176 9 6 -26 -10 -26 -174 5 2'
[arrows]='-30 -8 -10 -120 6 6 0 -6 0 -124 6 6 30 -8 10 -120 6 6 -30 -8 -34 -2 9 2 0 -6 0 0 9 2 30 -8 34 -2 9 2 -20 -60 20 -60 9 5'
)

# The colours: "r g b" by kind * 16 + part. SG: each as the terminal takes it.
declare -a PAL=() SG=()
PAL[17]='190 150 130' PAL[18]='150 105 95' PAL[19]='255 80 60'                                       # rat, bat
PAL[33]='90 60 130' PAL[34]='70 60 100' PAL[35]='130 110 100' PAL[36]='130 85 190' PAL[37]='190 195 210'   # guard
PAL[38]='225 180 140' PAL[39]='110 95 160' PAL[40]='160 110 220' PAL[41]='225 230 245' PAL[42]='230 70 70'
PAL[49]='45 95 55' PAL[50]='70 75 45' PAL[51]='130 100 70' PAL[52]='70 150 80' PAL[53]='55 125 65'      # archer
PAL[54]='225 180 140' PAL[55]='115 120 75' PAL[56]='95 180 105' PAL[57]='220 190 120' PAL[58]='190 140 80'
PAL[65]='150 150 135' PAL[66]='150 150 135' PAL[67]='190 190 170' PAL[68]='215 215 195' PAL[69]='235 235 215' # bones
PAL[70]='235 235 215' PAL[71]='215 215 195' PAL[72]='225 225 205' PAL[73]='200 200 190' PAL[74]='255 90 60'
PAL[81]='110 40 30' PAL[82]='85 55 45' PAL[83]='80 60 50' PAL[84]='175 60 40' PAL[85]='95 55 40'       # warden
PAL[86]='205 130 90' PAL[87]='125 80 60' PAL[88]='205 80 55' PAL[89]='215 225 240' PAL[90]='240 230 200'
PAL[97]='215 185 130' PAL[98]='240 245 255' PAL[99]='230 90 90'                                      # arrows
PAL[113]='175 60 50' PAL[114]='60 95 165' PAL[115]='190 140 85' PAL[116]='235 75 65' PAL[117]='150 95 45'  # you
PAL[118]='245 205 165' PAL[119]='100 150 245' PAL[120]='255 115 95' PAL[121]='245 250 255' PAL[122]='255 215 60'
PAL[129]='150 140 125' PAL[130]='255 150 40' PAL[131]='255 225 120' PAL[132]='255 255 255' PAL[133]='225 60 60'
PAL[134]='225 225 205' PAL[135]='120 230 130' PAL[136]='110 170 255'                                   # sparks
PAL[145]='255 205 60' PAL[146]='240 240 250' PAL[147]='90 225 240' PAL[148]='255 255 255' PAL[149]='240 60 80'
PAL[150]='175 115 60'                                                                                # things
rgb() { # rgb R G B: COL, the colour after 38; or 48; - in 24 bits, or the nearest of the 256
    local -i r=$1 g=$2 b=$3 m
    ((r > 255 && (r = 255), g > 255 && (g = 255), b > 255 && (b = 255)))
    if ((TRUE)); then COL="2;$r;$g;$b"; return; fi
    ((m = (r + g + b) / 3))
    if ((r - g < 14 && g - r < 14 && g - b < 14 && b - g < 14 && m > 7 && m < 239)); then COL="5;$((232 + (m - 7) / 10))"
    else COL="5;$((16 + 36 * (r < 48 ? 0 : r < 115 ? 1 : (r - 35) / 40) + 6 * (g < 48 ? 0 : g < 115 ? 1 : (g - 35) / 40) +
                   (b < 48 ? 0 : b < 115 ? 1 : (b - 35) / 40)))"; fi
}
COL=''

# ---- the display: braille cells over the background's characters ----------------------------------------------
# CUR and INK: this frame's cells of the field - dots (or, from 1 << 20 on, a character) and their colour; SHOWN:
# the ones the terminal has. BGS: the background's cells, each a string with its colours (none: blank), BGB: their
# background colour where they have one; WALL: 1 where nothing moving is drawn; DIRTY: changed ones.
declare -ai CUR=() INK=() SHOWN=() WALL=() DIRTY=() DOT=(1 8 2 16 4 32 64 128)
declare -a BR=() BGS=() BGB=() CHR=()
declare -A SPD=() SPE=() SPC=() SPB=()
declare -i ROWS=24 COLS=80 Z=1 FC=80 FR=23 OR=0 OC=0
init_glyphs() { # BR[v]: the braille character of dots v (U+2800 + v); CHR: ASCII; SG: the colours
    local -i v
    local c
    for ((v = 0; v < 256; v++)); do
        printf -v c '\\xe2\\x%x\\x%x' $((0xa0 + (v >> 6))) $((0x80 + (v & 63)))
        printf -v 'BR[v]' "$c"
    done
    BR[0]=' '
    for ((v = 32; v < 127; v++)); do printf -v c '\\x%x' $v; printf -v 'CHR[v]' "$c"; done
    for v in ${!PAL[@]}; do rgb ${PAL[v]}; SG[v]=$'\e[0;38;'"${COL}m"; done
}
layout() { # the field in the middle of the terminal under the top line; twice the detail where there is room
    local sz
    sz=$(stty size 2>/dev/null)
    [[ $sz =~ ^([0-9]+)\ ([0-9]+)$ ]] && ROWS=${BASH_REMATCH[1]} COLS=${BASH_REMATCH[2]}
    ((ROWS > 0 && COLS > 0)) || { ROWS=24 COLS=80; }
    local -i z=Z
    ((Z = COLS >= 160 && ROWS >= 47 ? 2 : 1, FC = 80 * Z, FR = 23 * Z))
    ((OR = (ROWS - 1 - FR) / 2, OC = (COLS - FC) / 2, OR < 0 && (OR = 0), OC < 0 && (OC = 0)))
    ((z == Z)) || SPD=() SPE=() SPC=() SPB=()
}

# limb X1 Y1 X2 Y2 R PART HALO: a line with round ends, R from its middle, into RD (dots of the zoom; places in
# 1/16 of one); with HALO, dots of the body, or of the far leg, just beyond its edge are taken out, so that it is
# seen in front of them. RD: (y + 80) * 256 + x + 128: the part. Row by row: the part of the row within the
# circles at the ends and the strip between them is one run of dots.
declare -ai RD=() SQ=()
for ((i = 0, k = 0; i < 110; i++)); do for ((; k < (i + 1) * (i + 1); k++)); do SQ[k]=i; done; done  # square roots
span() { # span R: XA XB, the run of dots of row py within R of the line (XA > XB: none)
    local -i r=$1 q w a b
    ((XA = 9999, XB = -9999, w = r * r - py * py, w >= 0 && (w = SQ[w], XA = -w, XB = w),
      q = py - vy, w = r * r - q * q, w >= 0 && (w = SQ[w], vx - w < XA && (XA = vx - w), vx + w > XB && (XB = vx + w))))
    if ((vy)); then
        ((w = r * len, a = (py * vx - w) / vy, b = (py * vx + w) / vy, a > b && (q = a, a = b, b = q)))
        if ((vx)); then
            ((q = -py * vy / vx, w = (l2 - py * vy) / vx, q > w && (q ^= w, w ^= q, q ^= w), a < q && (a = q), b > w && (b = w)))
        elif ((vy > 0 ? py < 0 || py > vy : py > 0 || py < vy)); then a=1 b=0; fi
        ((a <= b)) && ((a < XA && (XA = a), b > XB && (XB = b)))
    elif ((py <= r && py >= -r)); then ((a = vx < 0 ? vx : 0, b = vx < 0 ? 0 : vx, a < XA && (XA = a), b > XB && (XB = b))); fi
    ((XA = (XA + ax + 7) >> 4, XB = (XB + ax - 8) >> 4))
}
declare -i XA=0 XB=0
limb() {
    local -i ax=$1 ay=$2 vx=$3-$1 vy=$4-$2 r=$5 p=$6 h=$7 y l2 len ya yb py i e o
    ((l2 = vx * vx + vy * vy, len = l2 < 12100 ? SQ[l2] : l2 < 193600 ? SQ[l2 >> 4] * 4 + 2 : SQ[l2 >> 8] * 16 + 8,
      ya = ((vy < 0 ? ay + vy : ay) - r - h) >> 4, yb = ((vy < 0 ? ay : ay + vy) + r + h) >> 4, o = p == 8 ? 4 : 2))
    for ((y = ya; y <= yb; y++)); do
        ((py = y * 16 + 8 - ay, i = (y + 80) * 256 + 128))
        if ((h)); then
            span $((r + h))
            for ((e = i + XB, i += XA; i <= e; i++)); do ((RD[i] == o && (RD[i] = 0))); done
            ((i = (y + 80) * 256 + 128))
        fi
        span $r
        for ((e = i + XB, i += XA; i <= e; i++)); do RD[i]=p; done
    done
}
# point X Y ANGLE LENGTH: TX TY, from there LENGTH that way (0 down, 90 forward)
declare -i TX=0 TY=0
point() { local -i a=$((($3 % 360 + 360) % 360)); ((TX = $1 + $4 * SD[a] / 4096, TY = $2 + $4 * SD[a + 90] / 4096)); }

# figure KIND POSE FLIP WEAPON: SPD of it, its dots - pairs of RD's index and the part; WEAPON: 0 none, 1 a
# sword, 2 an axe, 3 a bow, 4 the warden's axe
figure() {
    local -i kind=$1 flip=$3 w=$4 i x y p s=$((SCALE[$1] * Z)) th=$((THICK[$1] * SCALE[$1] * Z)) h=$((Z == 2 ? 15 : 0))
    local out=''
    local -a L=() v
    RD=()
    if [[ -n ${SMALL[$2]:-} ]]; then
        v=(${SMALL[$2]})
        for ((i = 0; i < ${#v[@]}; i += 6)); do
            limb $((v[i] * Z)) $((v[i + 1] * Z)) $((v[i + 2] * Z)) $((v[i + 3] * Z)) $((v[i + 4] * Z)) ${v[i + 5]} 0
        done
    else
        if [[ -n ${BACK[$2]:-} ]]; then skeleton_back "$2"; else skeleton_side "$2" $kind $w; fi
        # L: the limbs "x1 y1 x2 y2 radius part"; the lowest of them (not the weapon) on the ground
        for ((i = 0; i < ${#L[@]}; i++)); do
            v=(${L[i]})
            limb ${v[0]} $((v[1] + DROP)) ${v[2]} $((v[3] + DROP)) $((v[4] * (v[5] == P_STEEL ? 100 * Z : th) / (v[5] == P_STEEL ? 100 : 10000))) ${v[5]} \
                $((v[5] == P_ARM || v[5] == P_LEG ? h : 0))
        done
    fi
    for i in ${!RD[@]}; do
        ((p = RD[i])) || continue
        ((flip && (i ^= 255)))
        out+="$i $p "
    done
    SPD["$*"]=$out
}
declare -i DROP=0
skeleton_side() { # the pose's limbs into L, from the far ones to the near ones
    local -a a=(${POSE[$1]})
    local -i kind=$2 w=$3 lean=a[0] i t k low=-9999 x y nx ny hx hy sx sy ex ey fx fy wx wy len=$s u q r
    local -i thigh=$((86 * s / 100)) shin=$((86 * s / 100)) uarm=$((64 * s / 100)) farm=$((62 * s / 100))
    local far='' near='' part
    point 0 0 $((180 - lean)) $((115 * s / 100)); nx=TX ny=TY
    point $nx $ny $((180 - lean * 11 / 20)) $((56 * s / 100)); hx=TX+8*s/100 hy=TY
    point $nx $ny $((360 - lean)) $((14 * s / 100)); sx=TX sy=TY
    # the far arm, the far leg
    point $sx $sy ${a[7]} $uarm; ex=TX ey=TY
    point $ex $ey $((a[7] + a[8])) $farm; wx=TX wy=TY
    L+=("$sx $sy $ex $ey 15 1" "$ex $ey $wx $wy 12 6")
    ((w == 3)) && hold_bow $wx $wy
    for i in 3 1; do
        ((t = a[i], k = a[i + 1], part = i == 3 ? P_LEG2 : P_LEG))
        point 0 0 $t $thigh; ex=TX ey=TY
        point $ex $ey $((t - k)) $shin; fx=TX fy=TY
        ((q = t - k + 90, q > 100 && (q = 100)))
        point $fx $fy $q $((29 * s / 100)); x=TX y=TY
        ((ey + 21 * s / 100 > low && (low = ey + 21 * s / 100), fy + 16 * s / 100 > low && (low = fy + 16 * s / 100),
          TY + 13 * s / 100 > low && (low = TY + 13 * s / 100)))
        ((i == 1)) && {
            if ((kind == 7)); then scarf "$1" $nx $ny; fi
            if ((kind == 4)); then # bones: a spine and ribs
                L+=("0 0 $nx $ny 14 4")
                for u in 30 60 90; do
                    point $((nx * u / 100)) $((ny * u / 100)) $((90 - lean)) $((28 * s / 100)); L+=("$((nx * u / 100)) $((ny * u / 100)) $TX $TY 12 4")
                done
                L+=("$nx $ny $hx $hy 12 4")
            else L+=("0 0 $nx $ny 27 4"); fi
            head $kind $hx $hy $lean
        }
        L+=("0 0 $ex $ey 21 $part" "$ex $ey $fx $fy 16 $part" "$fx $fy $x $y 13 3")
    done
    point $sx $sy ${a[5]} $uarm; ex=TX ey=TY
    point $ex $ey $((a[5] + a[6])) $farm; wx=TX wy=TY
    ((ny + 27 * s / 100 > low && (low = ny + 27 * s / 100), 27 * s / 100 > low && (low = 27 * s / 100),
      hy + 32 * s / 100 > low && (low = hy + 32 * s / 100), wy + 12 * s / 100 > low && (low = wy + 12 * s / 100)))
    if ((w == 1)); then # a sword: the blade, the guard
        point $wx $wy ${a[10]} $((168 * Z)); L+=("$wx $wy $TX $TY 9 9")
        point $wx $wy ${a[10]} $((22 * Z)); x=TX y=TY
        point $x $y $((a[10] + 90)) $((26 * Z)); L+=("$x $y $TX $TY 8 9")
        point $x $y $((a[10] - 90)) $((26 * Z)); L+=("$x $y $TX $TY 8 9")
    elif ((w == 2 || w == 4)); then # an axe: the shaft, the head
        ((len = w == 4 ? 230 : 160))
        point $wx $wy ${a[10]} $((len * Z)); L+=("$wx $wy $TX $TY 8 3"); x=TX y=TY
        for u in 20 45 70; do
            point $x $y $((a[10] - u)) $((44 * Z * (w == 4 ? 14 : 10) / 10)); L+=("$x $y $TX $TY 12 9")
        done
    fi
    ((w == 3)) && [[ $1 == shoot0 || $1 == shoot1 ]] && L+=("$wx $wy $((wx + 120 * Z)) $((wy)) 6 9")
    L+=("$sx $sy $ex $ey 15 8" "$ex $ey $wx $wy 12 6")
    DROP=$((-low - a[9] * s / 100))
}
head() { # head KIND X Y LEAN: the face, the hair or a helmet, horns
    local -i x=$2 y=$3 lean=$4 hx hy u
    point $x $y $((215 - lean / 2)) $((18 * s / 100)); hx=TX hy=TY
    L+=("$hx $hy $hx $hy 32 5" "$x $y $x $y 32 6")
    point $hx $hy 200 $((10 * s / 100)); L+=("$TX $TY $TX $TY 24 5")
    case $1 in
        2) point $hx $hy 185 $((34 * s / 100)); x=TX y=TY          # a crest on the helmet
           point $x $y 270 $((44 * s / 100)); L+=("$x $y $TX $TY 12 10") ;;
        3) point $hx $hy 250 $((52 * s / 100)); L+=("$hx $hy $TX $TY 14 5") ;; # a hood
        5) for u in 130 235; do                                      # horns
               point $x $y $u $((40 * s / 100)); hx=TX hy=TY
               point $hx $hy $((u > 180 ? 195 : 165)) $((46 * s / 100)); L+=("$x $y $hx $hy 12 10" "$hx $hy $TX $TY 9 10")
           done ;;
    esac
}
scarf() { # scarf POSE X Y: your scarf, flying behind at a run or a jump, hanging down else
    local -i x=$2 y=$3 i a=-20 b=-10
    case $1 in
        run*) i=${1#run}; ((a = -84 + 16 * SD[i * 60 % 360] / 4096, b = -84 - 34 * SD[(i * 60 + 60) % 360] / 4096)) ;;
        jump0) a=-40 b=-30 ;; jump1) a=-80 b=-96 ;; jump2 | fall) a=-130 b=-150 ;;
        die* | hurt) a=-150 b=-100 ;;
    esac
    point $x $y $a $((58 * s / 100)); i=TX; local -i j=TY
    L+=("$x $y $i $j 13 10")
    point $i $j $b $((62 * s / 100)); L+=("$i $j $TX $TY 10 10")
}
hold_bow() { # hold_bow X Y: a bow in the far hand
    local -i x=$1 y=$2 z=Z
    L+=("$((x - 30 * z)) $((y - 92 * z)) $((x + 4 * z)) $((y - 50 * z)) 8 3" "$((x + 4 * z)) $((y - 50 * z)) $((x + 4 * z)) $((y + 50 * z)) 8 3"
        "$((x + 4 * z)) $((y + 50 * z)) $((x - 30 * z)) $((y + 92 * z)) 8 3")
}
skeleton_back() {
    local -a a=(${BACK[$1]})
    local -i lean=a[0] g i nx ny hx x y ex ey fx fy
    point 0 0 $((180 - lean)) $((115 * s / 100)); nx=TX ny=TY
    L+=("$((-13 * s / 100)) 0 $((nx - 18 * s / 100)) $((ny + 10 * s / 100)) 21 4" "$((13 * s / 100)) 0 $((nx + 18 * s / 100)) $((ny + 10 * s / 100)) 21 4")
    for g in 1 -1; do
        ((i = g == 1 ? 1 : 3, hx = g * 14 * s / 100))
        point $hx 0 $((g * a[i])) $((86 * s / 100)); ex=TX ey=TY
        point $ex $ey $((g * (a[i] - a[i + 1]))) $((86 * s / 100)); fx=TX fy=TY
        L+=("$hx 0 $ex $ey 21 7" "$ex $ey $fx $fy 16 7" "$fx $fy $((fx + g * 10 * s / 100)) $((fy + 6 * s / 100)) 14 3")
        ((i += 4, x = nx + g * 27 * s / 100, y = ny + 13 * s / 100))
        point $x $y $((g * a[i])) $((64 * s / 100)); ex=TX ey=TY
        point $ex $ey $((g * (a[i] + a[i + 1]))) $((62 * s / 100))
        L+=("$x $y $ex $ey 15 8" "$ex $ey $TX $TY 12 6")
    done
    point $nx $ny $((180 - lean)) $((51 * s / 100)); L+=("$TX $TY $TX $TY 35 5")
    L+=("$((nx - 22 * s / 100)) $((ny - 6 * s / 100)) $((nx + 22 * s / 100)) $((ny - 6 * s / 100)) 11 10" "$nx $ny $((nx - 10 * s / 100)) $((ny + 60 * s / 100)) 9 10")
    DROP=$((-186 * s / 100))
}

# phase KEY PX PY: the figure's cells when its place is at dot (PX, PY) of a cell: SPE the arithmetic that puts them
# into CUR and INK from cell b on, SPB how far they reach, SPC "row column dots colour" of each (for the edges)
phase() {
    local key=$1 e='' cells=''
    local -i o=$2+$3*256 i j c x y p n kind=$((${1%% *} * 16)) l=99 r=-99 t=99 b=-99
    local -ai v=(${SPD[$key]}) bits=() cnt=() mx=() ik=()
    for ((i = 0; i < ${#v[@]}; i += 2)); do
        ((j = v[i] + o, p = v[i + 1], c = j >> 10 << 8 | (j & 254) >> 1, bits[c] |= DOT[j >> 7 & 6 | j & 1],
          (n = ++cnt[c << 4 | p]) >= mx[c] && (mx[c] = n, ik[c] = p)))
    done
    for c in ${!bits[@]}; do
        ((y = (c >> 8) - 20, x = (c & 255) - 64, p = kind + ik[c], y < t && (t = y), y > b && (b = y), x < l && (l = x), x > r && (r = x),
          n = y * FC + x))
        cells+="$y $x ${bits[c]} $p "
        e+=",CUR[b+$n]|=${bits[c]},INK[b+$n]<$p&&(INK[b+$n]=$p)"
    done
    SPC["$key $2 $3"]=$cells SPE["$key $2 $3"]=${e#,} SPB["$key $2 $3"]="$t $b $l $r"
}
# draw KIND POSE FLIP WEAPON X Y: a figure, its feet's middle at X, Y (Q, in the vault); an arm, a blade that
# would reach through a wall ends at it
draw() {
    local key="$1 $2 $3 $4" k
    local -i lo=-1 hi=FC m n s
    local -i px=$((($5 - CX0 >> 4) * Z)) py=$((($6 - CY0 >> 4) * Z)) b r=0 c i
    local -a v
    [[ -n ${SPD[$key]+x} ]] || figure $key
    k="$key $((px & 1)) $((py & 3))"
    [[ -n ${SPE[$k]+x} ]] || phase "$key" $((px & 1)) $((py & 3))
    ((r = py >> 2, c = px >> 1, b = r * FC + c))
    v=(${SPB[$k]})
    if (($4)); then # a wall within the weapon's reach
        ((m = ((($6 >> 4) - 14) >> 2) * W, s = $5 >> 5))
        for ((n = 2; n < 14; n++)); do
            ((MAP[m + s + n] & 1)) && { ((hi = (s + n - SX * 80) * Z)); break; }
        done
        for ((n = 2; n < 14; n++)); do
            ((s < n || MAP[m + s - n] & 1)) && { ((lo = (s - n - SX * 80 + 1) * Z - 1)); break; }
        done
    fi
    if ((r + v[0] >= 0 && r + v[1] < FR && c + v[2] > lo && c + v[2] >= 0 && c + v[3] < hi && c + v[3] < FC)); then
        ((${SPE[$k]:-0}))
    else
        v=(${SPC[$k]})
        for ((i = 0; i < ${#v[@]}; i += 4)); do
            ((r + v[i] >= 0 && r + v[i] < FR && c + v[i + 1] >= 0 && c + v[i + 1] < FC && c + v[i + 1] > lo && c + v[i + 1] < hi && (b = (r + v[i]) * FC + c + v[i + 1],
              CUR[b] |= v[i + 2], INK[b] < v[i + 3] && (INK[b] = v[i + 3]))))
        done
    fi
}
plot() { # plot X Y INK: a dot at X, Y (Q, in the vault)
    local -i x=$((($1 - CX0) * Z >> 4)) y=$((($2 - CY0) * Z >> 4)) c
    ((x < 0 || y < 0 || x >= FC * 2 || y >= FR * 4)) && return
    ((c = (y >> 2) * FC + (x >> 1), CUR[c] |= DOT[(y & 3) * 2 + (x & 1)], INK[c] < $3 && (INK[c] = $3)))
}
words() { # words TEXT X Y INK: characters at X, Y (Q)
    local -i r=$((($3 - CY0) * Z >> 6)) c=$((($2 - CX0) * Z >> 5)) i b k
    ((c -= ${#1} / 2, c < Z && (c = Z), c + ${#1} > FC - Z && (c = FC - Z - ${#1})))
    ((r < 0 || r >= FR)) && return
    for ((i = 0; i < ${#1}; i++, c++)); do
        printf -v k %d "'${1:i:1}"
        ((b = r * FC + c, CUR[b] = 1 << 20 | k, INK[b] = $4))
    done
}

# ---- the vault --------------------------------------------------------------------------------------------
# NX by NY rooms (NX a multiple of 5, NY even: the screen shows 5 by 2), W by H tiles. MAP: a tile's 1 solid,
# 2 a ladder, 4 a top to stand on (a shelf, a ladder's end), 8 spikes; DECO: what is drawn on empty ones. OPENR:
# 1 where the wall to the right is open; DOWN: 1 where a ladder goes down. DIST: rooms from the entrance. FEAT:
# what is in the room - 0 nothing, 1 spikes, 2 spikes that come and go, 3 a gap in the floor, 4 a block, 5 a shelf.
declare -ai MAP=() OPENR=() DOWN=() DIST=() FEAT=() SEEN=() TORCH=() RES=()
declare -i NX=10 NY=4 W=160 H=45 DEPTH=1 GATE=0 KEYAT=0 START=0 GOPEN=0 TREASURES=0 FOUND=0
# The things: IK kind (0 taken), IX IY the middle of its foot (Q); THING the kinds' names, WORTH their points
declare -ai IK=() IX=() IY=()
THING=('' coin goblet gem crown potion key sword bow axe arrows)
declare -ai WORTH=(0 10 25 50 100 0 0 0 0 0 0)
# The keepers: EK kind (1 rat, 2 guard, 3 archer, 4 bones, 5 warden, 6 bat; 0 gone), EX EY (Q, the feet), ED the way
# it faces, EH its strength, ES what it does (0 walks its beat, 1 comes for you, 2 raises its weapon, 3 has struck,
# 4 is hit, 5 falls, 6 lies - bones, 7 gets up; a bat: 0 hangs, 1 flies, 2 flies up), ET the frames of it so far,
# EA EB the ends of its beat (Q), EC its screen, EM the distance it has walked, EW the frames before it may strike,
# EN the times it has got up
declare -ai EK=() EX=() EY=() ED=() EH=() ES=() ET=() EA=() EB=() EC=() EM=() EW=() EN=()
declare -ai STRONG=(0 1 4 3 4 14 1) PTS=(0 20 100 120 80 500 30)
declare -a KINDFIG=('' 1 2 3 4 5 1)

room_dist() { # room_dist FROM: DIST of every room, FAR the farthest
    local -i i n q=0 r
    local -a list=($1)
    DIST=(); for ((i = 0; i < NX * NY; i++)); do DIST[i]=-1; done
    DIST[$1]=0
    while ((q < ${#list[@]})); do
        ((r = list[q++], n = DIST[r] + 1, FAR = r))
        ((r % NX < NX - 1 && OPENR[r] && DIST[r + 1] < 0)) && { DIST[r + 1]=n; list+=($((r + 1))); }
        ((r % NX > 0 && OPENR[r - 1] && DIST[r - 1] < 0)) && { DIST[r - 1]=n; list+=($((r - 1))); }
        ((DOWN[r] && DIST[r + NX] < 0)) && { DIST[r + NX]=n; list+=($((r + NX))); }
        ((r >= NX && DOWN[r - NX] && DIST[r - NX] < 0)) && { DIST[r - NX]=n; list+=($((r - NX))); }
    done
}
declare -i FAR=0
ladder_col() { LC=$(($1 % NX * RW + ($1 / NX & 1 ? 9 : 3))); } # the first of the four tiles of the ladder down from room $1
declare -i LC=0

make_maze() { # a tree over all the rooms - grown from the newest, sometimes from an old one - and a few more ways
    local -i i r n k d
    local -a list=($((START))) ways
    local -ai in=()
    OPENR=() DOWN=()
    for ((i = 0; i < NX * NY; i++)); do OPENR[i]=0 DOWN[i]=0; done
    in[START]=1
    while ((${#list[@]})); do
        rnd; ((k = RN % 4 ? ${#list[@]} - 1 : (RN >> 3) % ${#list[@]}, r = list[k]))
        ways=()
        ((r % NX < NX - 1 && !in[r + 1])) && ways+=(1 1 1 1 1)
        ((r % NX > 0 && !in[r - 1])) && ways+=(-1 -1 -1 -1 -1)
        ((r / NX < NY - 1 && !in[r + NX])) && ways+=($NX)
        ((r >= NX && !in[r - NX])) && ways+=(-$NX)
        if ((${#ways[@]} == 0)); then unset "list[$k]"; list=("${list[@]}"); continue; fi
        rnd; ((d = ways[RN % ${#ways[@]}], n = r + d, in[n] = 1))
        case $d in 1) OPENR[r]=1 ;; -1) OPENR[n]=1 ;; $NX) DOWN[r]=1 ;; *) DOWN[n]=1 ;; esac
        list+=($n)
    done
    for ((i = 0; i < NX * NY; i++)); do
        rnd; ((i % NX < NX - 1 && !OPENR[i] && RN % 100 < 14 && (OPENR[i] = 1)))
        rnd; ((i / NX < NY - 1 && !DOWN[i] && RN % 100 < 5 && (DOWN[i] = 1)))
    done
}
through() { # status 0: room $1 is a plain piece of a corridor: open to both sides, no ladder
    (($1 % NX > 0 && $1 % NX < NX - 1 && OPENR[$1] && OPENR[$1 - 1] && !DOWN[$1] && ($1 < NX || !DOWN[$1 - NX])))
}
lone() { # status 0: room $1 is a dead end (one way in)
    (((OPENR[$1] + 0) + ($1 % NX ? OPENR[$1 - 1] : 0) + DOWN[$1] + ($1 >= NX ? DOWN[$1 - NX] : 0) == 1))
}
features() {
    local -i r
    FEAT=() RES=()
    for ((r = 0; r < NX * NY; r++)); do FEAT[r]=0; done
    RES[START]=1 RES[GATE]=1 RES[KEYAT]=1
    for ((r = 0; r < NX * NY; r++)); do
        ((RES[r] || DIST[r] < 2)) && continue
        through $r || continue
        rnd
        if ((FEAT[r - 1] > 0 && FEAT[r - 1] < 4 || RN % 100 >= 72)); then continue; fi
        rnd
        case $((RN % 10)) in
            0 | 1) FEAT[r]=1 ;;
            2 | 3) FEAT[r]=2 ;;
            4 | 5 | 6) # a gap: the room below is left plain
                ((r + NX < NX * NY && !RES[r + NX] && !DOWN[r + NX] && (r < NX || FEAT[r - NX] != 3))) && ((FEAT[r] = 3, RES[r + NX] = 1)) ;;
            7) FEAT[r]=4 ;;
            *) FEAT[r]=5 ;;
        esac
    done
}
build_map() { # MAP from the rooms
    local -i r c x y i t
    MAP=()
    for ((y = 0; y < H; y++)); do ((MAP[y * W] = 1, MAP[y * W + W - 1] = 1)); done
    for ((y = 0; y < H; y += RH)); do for ((i = y * W, x = i + W; i < x; i++)); do MAP[i]=1; done; done
    for ((r = 0; r < NX * NY; r++)); do
        ((x = r % NX * RW, y = r / NX * RH + RH)) # its floor's row
        if ((r % NX < NX - 1 && !OPENR[r])); then
            for ((i = 1; i < RH; i++)); do ((MAP[(y - i) * W + x + 15] = 1, MAP[(y - i) * W + x + 16] = 1)); done
        fi
        if ((DOWN[r])); then
            ladder_col $r
            for ((c = LC; c < LC + 4; c++)); do
                MAP[y*W+c]=6
                for ((i = 1; i < RH; i++)); do MAP[(y+i)*W+c]=2; done
            done
        fi
        case ${FEAT[r]} in
            1) for ((c = 5; c < 11; c++)); do MAP[(y-1)*W+x+c]=8; done ;;
            3) for ((c = 5; c < 11; c++)); do MAP[y*W+x+c]=0; done ;;
            4) for ((c = 6; c < 10; c++)); do ((MAP[(y - 1) * W + x + c] = 1, MAP[(y - 2) * W + x + c] = 1)); done ;;
            5) for ((c = 4; c < 12; c++)); do MAP[(y-3)*W+x+c]=4; done ;;
        esac
    done
}
thing() { # thing KIND ROOM HEIGHT [ASIDE]: a thing in the room, HEIGHT dots above its floor
    local -i i=${#IK[@]}
    ((IK[i] = $1, IX[i] = ($2 % NX * RW * 2 + 16 + ${4:-0}) * Q, IY[i] = ($2 / NX * RH + RH) * 4 * Q - $3 * Q))
    (($1 < 5 && TREASURES++))
    return 0
}
clear_spot() { # SPOT: a place in room $1 (dots from its middle) with a floor under it and no ladder
    local -i r=$1
    SPOT=0
    if ((DOWN[r])); then ((SPOT = r / NX & 1 ? -9 : 9)); fi
    if ((r >= NX && DOWN[r - NX])); then ((SPOT = DOWN[r] ? 0 : r / NX & 1 ? 9 : -9)); fi
}
declare -i SPOT=0
furnish() { # the things
    local -i r k
    IK=() IX=() IY=(); TREASURES=0 FOUND=0
    thing 6 $KEYAT 0
    for ((r = 0; r < NX * NY; r++)); do
        ((r == START || r == GATE || r == KEYAT)) && continue
        clear_spot $r
        rnd; k=RN%100
        case ${FEAT[r]} in
            5) thing $((k < 45 ? 2 : k < 85 ? 3 : 4)) $r 12 ;;
            4) ((k < 60)) && thing $((k < 40 ? 1 : 2)) $r 8 ;;
            1 | 2) ((k < 45)) && thing 1 $r 16 ;;
            3) ((k < 50)) && thing 1 $r 14 ;;
            *) if lone $r; then thing $((k < 20 ? 5 : k < 60 ? 3 : k < 85 ? 4 : 2)) $r 0 $SPOT
               elif ((k < 26)); then thing 1 $r 0 $SPOT; ((DOWN[r] && SPOT == 0)) || thing 1 $r 0 $((SPOT > 0 ? SPOT - 7 : SPOT + 7))
               elif ((k < 34)); then thing 5 $r 0 $SPOT; fi ;;
        esac
    done
    # the vault's weapon, not far from the entrance: the sword in the first, the bow in the second, then arrows
    local -i want=0 best=-1 d
    if ((!HAVE[2])); then want=7; elif ((DEPTH >= 2 && !BOW)); then want=8; elif ((BOW)); then want=10; fi
    for ((r = 0; want && r < NX * NY; r++)); do
        ((r == START || r == GATE || r == KEYAT || FEAT[r] || DIST[r] < 2)) && continue
        ((d = DIST[r] > 4 ? DIST[r] - 4 : 4 - DIST[r]))
        ((best < 0 || d < best)) && best=d k=r
    done
    if ((want)); then
        for r in ${!IK[@]}; do ((IK[r] && IX[r] / (RW * 2 * Q) + IY[r] / (RH * 4 * Q + 1) * NX == k && (IK[r] < 5 && TREASURES--, IK[r] = 0))); done
        clear_spot $k; thing $want $k 0 $SPOT
    fi
}
walkable() { # status 0: a walker can stand at tile $1 of the floor at row $2
    ((MAP[$2 * W + $1] & 5 && !(MAP[($2 - 1) * W + $1] & 9) && !(MAP[($2 - 2) * W + $1] & 1) && FEAT[($2 / RH - 1) * NX + $1 / RW] != 2))
}
beat() { # beat X Y: BA BB, the tiles a walker standing at tile X on the floor at row Y can walk to, on its screen; at
    local -i x=$1 y=$2 lo hi        # a gap or at spikes it stops 9 tiles short, so that there is room to land
    ((lo = x / 80 * 80 + 4, hi = lo + 71))
    for ((BA = x; BA > lo; BA--)); do walkable $((BA - 1)) $y || break; done
    for ((BB = x; BB < hi; BB++)); do walkable $((BB + 1)) $y || break; done
    ((BA > lo && !(MAP[(y - 1) * W + BA - 1] & 1) && (BA += 9), BB < hi && !(MAP[(y - 1) * W + BB + 1] & 1) && (BB -= 9)))
}
keeper() { # keeper KIND ROOM: a keeper there, if there is room for its beat
    local -i k=$1 r=$2 i=${#EK[@]} x y=$2/NX*RH+RH
    clear_spot $r
    ((x = r % NX * RW + 8 + SPOT / 2))
    ((MAP[y * W + x] & 5)) || return 1
    beat $x $y
    ((BB - BA >= (k == 1 ? 10 : k == 3 ? 3 : 8))) || return 1
    ((x < BA + 3 && (x = BA + 3), x > BB - 2 && (x = BB - 2)))
    ((EK[i] = k, EX[i] = x * 2 * Q, EY[i] = y * 4 * Q, ED[i] = RN & 1 ? 1 : -1, EH[i] = STRONG[k] + (k > 1 && k < 6 ? (DEPTH - 1) / 2 : 0),
      ES[i] = 0, ET[i] = 0, EA[i] = (BA * 2 + 5) * Q, EB[i] = (BB * 2 - 3) * Q, EC[i] = (y - 1) / (2 * RH) * (NX / 5) + x / 80, EM[i] = 0, EW[i] = 0, EN[i] = 0))
    ((k == 6 && (EY[i] -= 39 * Q)))
    return 0
}
keepers() {
    local -i r k n
    EK=() EX=() EY=() ED=() EH=() ES=() ET=() EA=() EB=() EC=() EM=() EW=() EN=()
    ((n = LEVEL == 1 ? 30 : LEVEL == 2 ? 44 : 60, n += DEPTH * 3))
    ((DEPTH > 1)) && { keeper 5 $KEYAT || keeper 2 $KEYAT; }
    for ((r = 0; r < NX * NY; r++)); do
        ((DIST[r] < 3 || r == GATE || r == KEYAT || FEAT[r] == 3)) && continue
        rnd; ((RN % 100 < n)) || continue
        rnd; ((k = RN % 100))
        if ((DEPTH == 1)); then ((k = k < 34 ? 1 : k < 58 ? 6 : k < 86 ? 2 : 4))
        else ((k = k < 20 ? 1 : k < 38 ? 6 : k < 64 ? 2 : k < 80 ? 3 : 4)); fi
        ((FEAT[r] && FEAT[r] != 5 && k != 6)) && continue
        keeper $k $r || { ((k != 1)) && keeper 1 $r; }
    done
}
new_vault() { # vault DEPTH, made anew
    local -i r best=-1 d
    ((NX = DEPTH < 2 ? 10 : DEPTH < 5 ? 15 : 20, NY = DEPTH < 3 ? 4 : 6, W = NX * RW, H = NY * RH + 1, START = 0, GOPEN = 0, HASKEY = 0))
    make_maze
    room_dist 0; GATE=FAR
    # the key: the dead end farthest from both the gate and the entrance
    local -ai from=("${DIST[@]}")
    room_dist $GATE
    KEYAT=-1
    for ((r = 1; r < NX * NY; r++)); do
        ((r == GATE)) && continue
        ((d = from[r] < DIST[r] ? from[r] : DIST[r], d = d * 2 + (from[r] + DIST[r]) / 4))
        lone $r && ((d += 4))
        ((DOWN[r] && r >= NX && DOWN[r - NX])) && continue
        ((d > best && (best = d, KEYAT = r)))
    done
    DIST=("${from[@]}")
    features
    build_map
    furnish
    keepers
    TORCH=()
    for ((r = 0; r < NX * NY; r++)); do
        rnd; ((r % 5 == 2 || RN % 100 < 40)) && TORCH[r]=1
        ((r == GATE)) && TORCH[r]=0
    done
    SEEN=() AK=() SL=() FL=()
    gate_place
    ((HX = 11 * Q, HY = RH * 4 * Q, HD = 1, HS = 0, VX = 0, VY = 0, INV = 30, AT = 0, CKX = HX, CKY = HY, CKS = 0, CKN = 0, SCR = -1))
    say "vault $DEPTH - find the key, then the gate"
    camera
}
gate_place() { clear_spot $GATE; ((GX = (GATE % NX * RW + 8 + (SPOT > 0 ? 3 : SPOT < 0 ? -3 : 0)) * 2 * Q, GY = (GATE / NX * RH + RH) * 4 * Q)); }
declare -i GX=0 GY=0

# ---- you ----------------------------------------------------------------------------------------------------
# HX HY your feet's middle (Q), HD the way you face, VX VY; HS 0 on the ground, 1 in the air, 2 on a ladder, 3
# falling dead, 4 going through the gate; HP hearts, LIVES; AT the frames of a strike so far (0: none), AW its
# weapon, AHIT whom it has hit; WEAPON 1 fists, 2 the sword, 3 the axe; HAVE those you have; BOW, ARROWS; INV
# frames you cannot be hurt; DUCK; CKX CKY CKS where you came onto this screen (there you start again)
declare -i HX=0 HY=0 HD=1 VX=0 VY=0 HS=0 HT=0 HP=6 LIVES=3 AT=0 AW=1 AHIT=0 WEAPON=1 BOW=0 ARROWS=0 INV=0 DUCK=0 HASKEY=0
declare -i CKX=0 CKY=0 CKS=0 CKN=0 RUNP=0 LANDT=0 TURNT=0 STRIKES=0
declare -ai HAVE=(0 1 0 0)
declare -i SCORE=0 BEST=0 MODE=0 FRAMES=0 OVERT=0 CX0=0 CY0=0 SCR=-1 SX=0 SY=0
# frames of a strike, the frame it hits, its reach in dots, its harm, by weapon
declare -ai SLEN=(0 9 12 17) SHIT=(0 4 5 9) SREACH=(0 13 21 21) SHARM=(0 1 2 4)
# arrows in the air: AK 1 yours, 2 theirs; AX AY AV; sparks: SPX SPY SVX SVY SL (frames left) SI (ink) SF (1: they
# fall); words floating up: FX FY FL (frames left) FI (ink) FT; TICK: the traps' time
declare -ai AK=() AX=() AY=() AV=() SPX=() SPY=() SVX=() SVY=() SL=() SI=() SF=() FX=() FY=() FL=() FI=()
declare -a FT=()
declare -i TICK=0 SAYT=0 PARRIED=0
SAY=''
say() { SAY=$1 SAYT=${2:-75}; }
points() { ((SCORE += $1, SCORE > BEST && (BEST = SCORE))); return 0; }
float() { # float TEXT X Y INK
    local -i i=0
    while ((FL[i] + 0)); do ((i++)); done
    ((FX[i] = $2, FY[i] = $3, FL[i] = 24, FI[i] = $4)); FT[i]=$1
}
sparks() { # sparks X Y N INK LIFE FALL SPEED
    local -i n=$3 i=0 v k
    ((${#SL[@]} > 90)) && return
    for ((; n > 0; n--)); do
        while ((SL[i] + 0)); do ((i++)); done
        rnd; k=RN%360; rnd; ((v = $7 / 2 + RN % ($7 + 1)))
        rnd; ((SPX[i] = $1, SPY[i] = $2, SVX[i] = v * SD[k] / 4096, SVY[i] = -v * SD[k + 90] / 4096, SL[i] = $5 / 2 + RN % ($5 / 2 + 1), SI[i] = $4, SF[i] = $6))
    done
}
camera() { # the screen you are on; status 0 if it is another than before
    local -i sx sy s
    ((sx = HX / (160 * Q), sy = (HY / Q - 12) / 88, sy < 0 && (sy = 0), sy >= NY / 2 && (sy = NY / 2 - 1), s = sy * (NX / 5) + sx, s == SCR)) && return 1
    ((SCR = s, SX = sx, SY = sy, CX0 = sx * 160 * Q, CY0 = sy * 88 * Q, CKN = 1))
    local -i i
    for ((i = 0; i < 5; i++)); do ((SEEN[sy * 2 * NX + sx * 5 + i] = 1, SEEN[(sy * 2 + 1) * NX + sx * 5 + i] = 1)); done
    for i in ${!EK[@]}; do ((EC[i] == SCR && EW[i] < 14 && (EW[i] = 14))); done
    AK=() SL=() FL=()
    REDRAW=1
}
declare -i REDRAW=1

wall_at() { # status 0: standing at X (Q) with the feet at Y dots and HIGH dots tall, the side towards DIR is in a wall
    local -i c=$((((($1) >> 4) + $4 * 4) >> 1)) r=$((($2 - 1) >> 2)) t=$((($2 - $3) >> 2))
    for ((; r >= t; r--)); do ((MAP[r * W + c] & 1)) && return 0; done
    return 1
}
floor_at() { # status 0: something to stand on under X (Q) at row $2
    ((((MAP[$2 * W + ((($1 >> 4) - 2) >> 1)] | MAP[$2 * W + ((($1 >> 4) + 1) >> 1)]) & 5) != 0))
}
ladder_near() { # ladder_near UP|DOWN: LX, the middle of a ladder within 8 dots going that way from your feet
    local -i r=$(((HY / Q - 1) / 44 * NX + HX / (RW * 2 * Q))) q
    if [[ $1 == up ]]; then ((r -= NX)); fi
    for q in $r $((r - 1)) $((r + 1)); do
        ((q >= 0 && DOWN[q])) || continue
        ladder_col $q
        ((LX = (LC + 2) * 2 * Q, HX - LX <= 8 * Q && LX - HX <= 8 * Q)) && return 0
    done
    return 1
}
declare -i LX=0

hurt() { # hurt N FROM: N hearts, knocked away from X FROM
    ((INV > 0 || HS >= 3 || MODE != 1)) && return
    ((HP -= $1, INV = 48, AT = 0))
    sparks $HX $((HY - 14 * Q)) 8 133 12 1 26
    if ((HP <= 0)); then
        ((HP = 0, HS = 3, HT = 0, VX = 0))
        say 'you fall'
    elif ((HS != 2)); then ((HS = 1, VX = HX >= $2 ? 30 : -30, VY = -34)); fi
}
again() { # after a fall: another life, where you came onto this screen; or the end
    if ((--LIVES <= 0)); then ((LIVES = 0, MODE = 2, OVERT = 60)); return; fi
    ((HP = 6, HX = CKX, HY = CKY, HS = CKS, VX = 0, VY = 0, INV = 75, AT = 0))
    ((HS == 2)) || HS=1
    camera
    if ((LIVES == 1)); then say 'the last life'; else say "$LIVES lives left"; fi
}
strike() { # a strike begins
    ((AT = 1, AW = WEAPON, AHIT = 0, STRIKES++))
}
hit_them() { # the frame a strike lands: the keepers in its reach
    local -i i d hy n=0 far=$((SREACH[AW] * Q)) harm=SHARM[AW]
    for i in ${!EK[@]}; do
        ((EK[i] && EC[i] == SCR && ES[i] < 5 || EK[i] == 6 && EC[i] == SCR && ES[i] < 5)) || continue
        ((d = (EX[i] - HX) * HD, hy = HY - EY[i], EK[i] == 5 && (d -= 3 * Q)))
        ((d >= -5 * Q && d <= far + 4 * Q && hy < 26 * Q && hy > -(EK[i] == 6 ? 8 : 20) * Q)) || continue
        harm_it $i $harm $HD; n=1
    done
    for i in ${!AK[@]}; do # an arrow struck out of the air
        ((AK[i] == 2 && (AX[i] - HX) * HD >= 0 && (AX[i] - HX) * HD <= far && HY - AY[i] < 26 * Q && HY > AY[i])) && { AK[i]=0; sparks ${AX[i]} ${AY[i]} 5 132 8 0 24; }
    done
    return 0
}
harm_it() { # harm_it I N DIR: keeper I struck, from the side it is pushed to
    local -i i=$1 k=EK[$1]
    if ((k == 2 && (ES[i] == 1 || ES[i] == 3 || ES[i] == 4 && ET[i] > 4) && ED[i] == -$3)); then # a guard parries
        rnd
        if ((RN % 100 < (LEVEL - 1) * 22)); then
            sparks $((EX[i] - 9 * Q * $3)) $((EY[i] - 15 * Q)) 9 131 8 1 30
            ((PARRIED++, ES[i] = 1, ET[i] = 0, EX[i] += 3 * Q * $3, EX[i] < EA[i] && (EX[i] = EA[i]), EX[i] > EB[i] && (EX[i] = EB[i])))
            return
        fi
    fi
    ((EH[i] -= $2))
    sparks ${EX[i]} $((EY[i] - (k == 1 ? 3 : k == 6 ? 0 : 14) * Q)) 7 $((k == 4 ? 134 : 133)) 12 1 26
    if ((EH[i] <= 0)); then
        if ((k == 4 && EN[i] < 1)); then ((ES[i] = 6, ET[i] = 0, EN[i]++)); sparks ${EX[i]} $((EY[i] - 10 * Q)) 14 134 16 1 24; return; fi
        ((ES[i] = 5, ET[i] = 0))
        points ${PTS[k]}
        float "+${PTS[k]}" ${EX[i]} $((EY[i] - 26 * Q)) 131
        case $k in
            1 | 6) ES[i]=0 EK[i]=0; sparks ${EX[i]} $((EY[i] - 3 * Q)) 8 129 12 1 20 ;;
            5) if ((HAVE[3])); then drop_thing 4 $i; say 'the warden is down'; else drop_thing 9 $i; say 'the warden drops his axe'; fi ;;
            3) if ((BOW)); then drop_thing 10 $i; else drop_thing 8 $i; fi ;;
            *) rnd; ((RN % 100 < 55)) && drop_thing $((RN % 5 ? 1 : 5)) $i ;;
        esac
        return
    fi
    ((ED[i] = -$3))
    # a blow stops what it was doing - not the warden's
    if ((k != 5)); then ((ES[i] = 4, ET[i] = 0, EX[i] += 2 * Q * $3, EX[i] < EA[i] && (EX[i] = EA[i]), EX[i] > EB[i] && (EX[i] = EB[i])))
    elif ((ES[i] == 0)); then ES[i]=1; fi
}
drop_thing() { # drop_thing KIND I: where keeper I fell
    local -i n=${#IK[@]}
    ((IK[n] = $1, IX[n] = EX[$2], IY[n] = EY[$2]))
    (($1 < 5 && TREASURES++))
    put_thing $n
}
take() { # take I: the thing I
    local -i i=$1 k=IK[$1]
    ((IK[i] = 0))
    unput_thing $i
    sparks ${IX[i]} $((IY[i] - 5 * Q)) 7 $((k == 5 ? 133 : 131)) 12 0 18
    if ((k < 5)); then points ${WORTH[k]}; FOUND+=1; float "+${WORTH[k]}" ${IX[i]} $((IY[i] - 10 * Q)) 131; return; fi
    case $k in
        5) ((HP += 2, HP > 6 && (HP = 6))); float '+2 hearts' ${IX[i]} $((IY[i] - 10 * Q)) 133 ;;
        6) HASKEY=1; say 'the key! now the gate'; points 50 ;;
        7) HAVE[2]=1 WEAPON=2; say 'a sword' ;;
        8) BOW=1 ARROWS=ARROWS+6; say 'a bow and 6 arrows - X shoots' ;;
        9) HAVE[3]=1 WEAPON=3; say "the warden's axe - slow, heavy (1 2 3: change)" ;;
        10) ARROWS=ARROWS+5; float '+5 arrows' ${IX[i]} $((IY[i] - 10 * Q)) 135 ;;
    esac
}
# KX: -1, 0, 1 the way you run; KU, KD up and down held; KUE, KXE: up, a side just pressed; KA, KB: strike, shoot
declare -i KX=0 KU=0 KD=0 KUE=0 KXE=0 KA=0 KB=0
step_you() {
    local -i move=KX r row i y d x
    ((INV > 0 && INV--, LANDT > 0 && LANDT--, TURNT > 0 && TURNT--))
    case $HS in
        3) HT+=1
           { ((!(HY & 63))) && floor_at $HX $((HY >> 6)); } || fall_dead
           ((HT > 50)) && again
           return ;;
        4) ((HT++))
           ((HT > 40)) && { ((DEPTH++, HP < 6 && HP++)); new_vault; }
           return ;;
    esac
    if ((AT)); then
        ((AT++))
        ((AW <= 3 && AT == SHIT[AW])) && hit_them
        ((AW == 4 && AT == 6)) && loose $HX $((HY - 16 * Q)) $HD 1
        ((AT > (AW == 4 ? 10 : SLEN[AW]))) && AT=0
    elif ((HS != 2)); then
        if ((KA)); then strike
        elif ((KB && BOW)); then
            if ((ARROWS > 0)); then ((AT = 1, AW = 4, ARROWS--)); else say 'no arrows' 40; fi
        fi
    fi
    if ((HS == 2)); then
        ladder_near up || ladder_near down
        ((d = LX - HX, d > 48 && (d = 48), d < -48 && (d = -48), HX += d))
        if ((KXE)); then ((HS = 1, VX = KXE * RUNV, VY = -24, HD = KXE)); return; fi
        ((y = HY + (KU ? -CLIMBV : KD ? CLIMBV : 0), RUNP += y - HY))
        r=$(((HY - 1) >> 6))
        if ((KU)); then # to the top: the row where the ladder ends
            row=$(((y - 1) >> 6))
            ((!(MAP[row * W + (LX >> 5)] & 2))) && ((y = (row + 1) << 6, HS = 0, VX = 0))
        elif ((KD)); then
            row=$((y >> 6))
            ((MAP[row * W + (LX >> 5)] & 1)) && ((y = row << 6, HS = 0, VX = 0))
        fi
        HY=y
        return
    fi
    if ((HS == 0)); then
        ((AT && (move = 0)))
        DUCK=0
        if ((KD && !AT)); then
            if ladder_near down; then ((HS = 2, HY += CLIMBV, RUNP = 0, VX = 0)); return; fi
            DUCK=1 move=0
        fi
        if ((KUE && !AT)); then
            if ladder_near up; then ((HS = 2, HY -= CLIMBV, RUNP = 0, VX = 0)); return; fi
            ((HS = 1, VY = -JUMPV, VX = move * RUNV, DUCK = 0))
        elif ((KU && !move)) && ladder_near up; then ((HS = 2, HY -= CLIMBV, RUNP = 0, VX = 0)); return; fi
    fi
    if ((move && !AT)); then ((move != HD && (TURNT = 3), HD = move)); fi
    # to the side: quickly up to speed on the ground, slower in the air
    ((d = move * RUNV - VX, i = HS ? 5 : 14, INV > 40 && (d = 0), VX += d > i ? i : d < -i ? -i : d))
    ((AT && !HS && (VX = 0)))
    if ((VX)); then
        ((x = HX + VX, d = VX > 0 ? 1 : -1))
        if in_the_way; then ((VX = 0, HS == 0 && BLOCKED++))
        elif wall_at $x $((HY >> 4)) $((DUCK ? LOW : HIGH)) $d; then
            ((VX = 0, HX = d > 0 ? ((((x >> 4) + 4) >> 1) * 2 - 4) * Q - 1 : ((((x >> 4) - 4) >> 1) * 2 + 6) * Q)) # up to it
            ((HS == 0 && BLOCKED++))
        else ((HX = x, BLOCKED = 0, HS == 0 && (RUNP += VX * d))); fi
    fi
    if ((HS == 0)); then
        floor_at $HX $((HY >> 6)) || ((HS = 1, VY = 0))
        return
    fi
    ((VY += GRAV, VY > FALLV && (VY = FALLV), y = HY + VY))
    if ((VY < 0)); then # the head against a ceiling
        ((row = ((y >> 4) - HIGH) >> 2))
        ((MAP[row * W + (((HX >> 4) - 2) >> 1)] & 1 || MAP[row * W + (((HX >> 4) + 1) >> 1)] & 1)) && ((y = (row * 4 + 4 + HIGH) * Q, VY = 0))
    else
        for ((row = (HY + 63) >> 6; row << 6 <= y; row++)); do
            if floor_at $HX $row; then
                ((y = row << 6, HS = 0, LANDT = 4, VY > 60)) && sparks $HX $y 5 129 8 0 12
                VY=0; break
            fi
        done
    fi
    HY=y
}
declare -i BLOCKED=0
fall_dead() { # killed in the air: down to the floor
    local -i y=HY+48 row
    row=$((y >> 6))
    if ((row > (HY - 1) >> 6)) && floor_at $HX $row; then HY=$((row << 6)); else HY=y; fi
}
loose() { # loose X Y DIR WHOSE: an arrow
    local -i i=0
    while ((AK[i] + 0)); do ((i++)); done
    ((AK[i] = $4, AX[i] = $1 + $3 * 9 * Q, AY[i] = $2, AV[i] = $3 * ($4 == 1 ? 88 : 48 + 8 * LEVEL)))
}
around() { # the things and the traps where you are, the gate
    local -i i d r y
    for i in ${!IK[@]}; do
        ((IK[i])) || continue
        ((d = IX[i] - HX, d < 9 * Q && d > -9 * Q && IY[i] <= HY + 6 * Q && IY[i] > HY - 26 * Q)) && take $i
    done
    ((INV)) || {
        r=$(((HY - 1) >> 6))
        if ((MAP[r * W + (((HX >> 4) - 2) >> 1)] & 8 || MAP[r * W + (((HX >> 4) + 1) >> 1)] & 8)) && ((HY - (r << 6) > 12)); then
            hurt 2 $((HX + VX * 4 + HD))
        fi
    }
    if ((GOPEN < 24)); then
        ((d = GX - HX, d < 24 * Q && d > -24 * Q && HY == GY)) || return
        if ((HASKEY)); then ((GOPEN++ == 0)) && say 'the gate opens'; gate_draw
        elif ((SAYT == 0)); then say 'the gate is locked: it needs its key' 60; fi
    else
        ((d = GX - HX, HS == 0 && d < 3 * Q && d > -3 * Q && HY == GY)) || return
        ((HS = 4, HT = 0, AT = 0, VX = 0)); points $((100 * DEPTH))
        if ((FOUND == TREASURES)); then points $((250 * DEPTH)); say "all the treasures of vault $DEPTH: +$((250 * DEPTH))"; else say "through the gate: +$((100 * DEPTH))"; fi
    fi
}
trap_state() { # TRAP: 0 the spikes that come and go are in, 1 their tips show, 2 they are out
    local -i t=TICK%96
    ((TRAP = t < 44 ? 0 : t < 56 ? 1 : t < 92 ? 2 : 1))
}
declare -i TRAP=0 TRAPWAS=-1
traps() {
    local -i r c x y i
    ((TICK++))
    trap_state
    ((TRAP == TRAPWAS)) && return
    TRAPWAS=TRAP
    for ((i = 0; i < 10; i++)); do
        ((r = (SY * 2 + i / 5) * NX + SX * 5 + i % 5, FEAT[r] == 2)) || continue
        ((x = r % NX * RW, y = r / NX * RH + RH - 1))
        for ((c = 6; c < 10; c++)); do MAP[y*W+x+c]=$((TRAP == 2 ? 8 : 0)); done
        spikes_draw $r
    done
}

# ---- the keepers' ways ------------------------------------------------------------------------------------------
declare -ai ACT=()                                      # those on your screen
declare -ai WALKV=(0 0 9 0 7 8 0) CHASEV=(0 0 17 0 11 13 0) REACH=(0 0 17 0 11 25 0) RAISE=(0 0 14 0 15 20 0) HARM=(0 1 1 1 1 2 1)
sees() { # status 0: keeper I has you before it on its floor, no further than N dots, no wall between
    local -i i=$1 d=HX-EX[$1] c e r
    ((HS < 3 && HY - EY[i] < 18 * Q && EY[i] - HY < 18 * Q && d < $2 * Q && d > -$2 * Q && (ES[i] || d * ED[i] >= 0 || d < 22 * Q && d > -22 * Q))) || return 1
    ((r = ((EY[i] - 1) >> 6) - 1, c = (d > 0 ? EX[i] : HX) >> 5, e = (d > 0 ? HX : EX[i]) >> 5))
    for ((; c <= e; c++)); do ((MAP[r * W + c] & 1)) && return 1; done
    return 0
}
step_keepers() {
    local -i i k d v t
    ACT=()
    for i in ${!EK[@]}; do ((EK[i] && EC[i] == SCR)) && ACT+=($i); done
    for i in ${ACT[@]+"${ACT[@]}"}; do
        ((k = EK[i], ET[i]++, EW[i] > 0 && EW[i]--, d = HX - EX[i]))
        case $k in
            1) ((v = 16 + 2 * LEVEL, EX[i] += ED[i] * v, EM[i] += v))
               ((EX[i] < EA[i])) && ((EX[i] = EA[i], ED[i] = 1)); ((EX[i] > EB[i])) && ((EX[i] = EB[i], ED[i] = -1))
               ((d < 8 * Q && d > -8 * Q && HY - EY[i] < 5 * Q && EY[i] - HY < 5 * Q && HS < 2)) && hurt 1 ${EX[i]}
               continue ;;
            6) bat $i $d; continue ;;
        esac
        case ${ES[i]} in
            4) ((ET[i] > 8)) && ((ES[i] = 1, ET[i] = 0, EW[i] < 5 && (EW[i] = 5))); continue ;;
            5) ((ET[i] > 26)) && ((EK[i] = 0)) && continue; continue ;;
            6) ((ET[i] > 120 - 15 * LEVEL)) && ((ES[i] = 7, ET[i] = 0)); continue ;;
            7) ((ET[i] > 16)) && ((ES[i] = 1, ET[i] = 0, EH[i] = 2)); continue ;;
        esac
        ((k == 3)) && { archer $i $d; continue; }
        case ${ES[i]} in
            0) if sees $i 60; then ((ES[i] = 1, ET[i] = 0, EM[i] < 0 && (EM[i] = 0)))
               elif ((EM[i] < 0)); then ((++EM[i] == 0)) && ((ED[i] = -ED[i]))      # a pause at the end of its beat
               else
                   ((v = WALKV[k], EX[i] += ED[i] * v, EM[i] += v))
                   ((ED[i] < 0 && EX[i] <= EA[i])) && ((EX[i] = EA[i], EM[i] = -18))
                   ((ED[i] > 0 && EX[i] >= EB[i])) && ((EX[i] = EB[i], EM[i] = -18))
               fi ;;
            1) if sees $i 76; then
                   ((ET[i] = 0, d && (ED[i] = d > 0 ? 1 : -1), t = d < 0 ? -d : d, EM[i] < 0 && (EM[i] = 0)))
                   if ((t <= REACH[k] * Q && EW[i] == 0)); then ((ES[i] = 2, ET[i] = 0))
                   elif ((t > (REACH[k] - 5) * Q)); then
                       ((v = CHASEV[k] + LEVEL * 2, EX[i] += ED[i] * v, EM[i] += v, EX[i] < EA[i] && (EX[i] = EA[i]), EX[i] > EB[i] && (EX[i] = EB[i])))
                   fi
               elif ((ET[i] > 40)); then ((ES[i] = 0, ET[i] = 0)); fi ;;
            2) ((ET[i] > RAISE[k] - LEVEL * 2)) && ((ES[i] = 3, ET[i] = 0)) ;;
            3) if ((ET[i] == 2)); then
                   ((t = d * ED[i]))
                   ((t > -4 * Q && t <= (REACH[k] + 4) * Q && HY - EY[i] < 20 * Q && EY[i] - HY < 20 * Q)) && hurt ${HARM[k]} ${EX[i]}
               elif ((ET[i] > 10)); then rnd; ((ES[i] = 1, ET[i] = 0, EW[i] = 24 - 5 * LEVEL + RN % 14)); fi ;;
        esac
    done
}
archer() { # archer I D
    local -i i=$1 d=$2
    case ${ES[i]} in
        0) if ((EW[i] == 0)) && sees $i 135; then ((ES[i] = 2, ET[i] = 0, ED[i] = d > 0 ? 1 : -1))
           elif ((ET[i] > 70)); then ((ET[i] = 0, ED[i] = -ED[i])); fi ;;
        1) ((ES[i] = 0, ET[i] = 0)) ;;
        2) if ((ET[i] > 28 - 4 * LEVEL)); then ((ES[i] = 3, ET[i] = 0)); loose ${EX[i]} $((EY[i] - 16 * Q)) ${ED[i]} 2; fi ;;
        3) ((ET[i] > 12)) && ((ES[i] = 0, ET[i] = 0, EW[i] = 44 - 8 * LEVEL)) ;;
    esac
}
bat() { # bat I D: it hangs from the ceiling until you come near, then swoops over the floor and up again
    local -i i=$1 d=$2 v a
    if ((ES[i] == 0)); then
        ((EN[i] = EY[i]))
        ((EW[i] == 0 && HS < 3 && d < 46 * Q && d > -46 * Q && HY - EY[i] > 0 && HY - EY[i] < 42 * Q)) && ((ES[i] = 1, ET[i] = 0, ED[i] = d > 0 ? 1 : -1))
        return
    fi
    ((ES[i] == 5)) && { EK[i]=0; return; }
    ((v = 17 + 3 * LEVEL, a = ET[i] * 4, EX[i] += ED[i] * v, EM[i] += v))
    ((EX[i] < EA[i])) && ((EX[i] = EA[i], ED[i] = 1)); ((EX[i] > EB[i])) && ((EX[i] = EB[i], ED[i] = -1))
    ((a > 180 && (a = 180), EY[i] = EN[i] + (3 + 20 * SD[a] / 4096) * Q))
    if ((ET[i] >= 45)); then
        ((ET[i] = 0, EY[i] = EN[i]))
        if ((HS < 3 && d < 60 * Q && d > -60 * Q && HY - EN[i] > 0 && HY - EN[i] < 42 * Q)); then ED[i]=$((d > 0 ? 1 : -1))
        else ((ES[i] = 0, EW[i] = 20)); fi
    fi
    ((d < 7 * Q && d > -7 * Q && EY[i] > HY - (DUCK ? LOW : HIGH) * Q && EY[i] < HY)) && hurt 1 ${EX[i]}
}
step_arrows() {
    local -i i j d
    for i in ${!AK[@]}; do
        ((AK[i])) || continue
        ((AX[i] += AV[i]))
        if ((AX[i] <= CX0 || AX[i] >= CX0 + 160 * Q || MAP[(AY[i] >> 6) * W + (AX[i] >> 5)] & 1)); then
            sparks $((AX[i] - AV[i])) ${AY[i]} 3 129 6 1 16; AK[i]=0; continue
        fi
        if ((AK[i] == 2)); then
            ((d = AX[i] - HX, !INV && d < 5 * Q && d > -5 * Q && AY[i] < HY && AY[i] > HY - (DUCK ? LOW : HIGH) * Q)) && { AK[i]=0; hurt 1 $((HX - AV[i])); }
        else
            for j in ${ACT[@]+"${ACT[@]}"}; do
                ((EK[j] && ES[j] < 5 && (d = AX[i] - EX[j], d < 6 * Q && d > -6 * Q) && AY[i] < EY[j] + 8 * Q && AY[i] > EY[j] - (EK[j] == 5 ? 34 : 26) * Q && EK[j] != 1)) &&
                    { AK[i]=0; harm_it $j 2 $((AV[i] > 0 ? 1 : -1)); break; }
            done
        fi
    done
}
in_the_way() { # a guard, bones or the warden stands in your way: you do not run through
    local -i i d
    for i in ${ACT[@]+"${ACT[@]}"}; do
        ((EK[i] > 1 && EK[i] < 6 && ES[i] < 5 && HY - EY[i] < 20 * Q && EY[i] - HY < 20 * Q)) || continue
        ((d = (EX[i] - HX) * (VX > 0 ? 1 : -1), d > 0 && d < 8 * Q)) && return 0
    done
    return 1
}
step_fx() {
    local -i i
    for i in ${!SL[@]}; do
        if ((--SL[i] <= 0)); then unset "SL[$i]"; continue; fi
        ((SPX[i] += SVX[i], SPY[i] += SVY[i], SF[i] && (SVY[i] += 3)))
    done
    for i in ${!FL[@]}; do
        if ((--FL[i] <= 0)); then unset "FL[$i]"; continue; fi
        ((FY[i] -= 6))
    done
}
step() { # a frame
    ((FRAMES++, SAYT > 0 && SAYT--))
    ((MODE == 2)) && { ((OVERT > 0)) && OVERT=OVERT-1; step_fx; return; }
    step_you
    ((HS < 3)) && around
    camera
    ((CKN && (HS == 0 || HS == 2) && (CKX = HX, CKY = HY, CKS = HS, CKN = 0)))
    traps
    step_keepers
    step_arrows
    step_fx
}

# ---- the picture ---------------------------------------------------------------------------------------------
pose_you() { # P: your pose now, WP: the weapon in your hand
    ((WP = WEAPON == 1 ? 0 : WEAPON - 1))
    case $HS in
        2) P=climb$((((RUNP % 640 + 640) % 640) / 160)) WP=0; return ;;
        3) P=die$((HT < 6 ? 1 : HT < 12 ? 2 : 3)); return ;;
        4) P=away$((HT / 6 & 1)) WP=0; return ;;
    esac
    if ((AT)); then
        case $AW in
            1) if ((STRIKES & 1)); then P=punch$((AT > 2 && AT < 8)); else P=kick$((AT > 2 && AT < 8)); fi ;;
            4) P=shoot$((AT < 4 ? 0 : AT < 7)) WP=3 ;;
            2) P=swing$((AT < 3 ? 0 : AT < 5 ? 1 : AT < 9 ? 2 : 3)) ;;
            3) P=swing$((AT < 8 ? 0 : AT < 9 ? 1 : AT < 13 ? 2 : 3)) ;;
        esac
        return
    fi
    if ((HS == 1)); then
        ((INV > 40)) && { P=hurt; return; }
        if ((VY < -26)); then P=jump0; elif ((VY < 24)); then P=jump1; elif ((VY < 60)); then P=jump2; else P=fall; fi
        return
    fi
    if ((DUCK)); then P=crouch
    elif ((VX > 4 || VX < -4)); then P=run$(((RUNP / 36 % 12 + 12) % 12))
    elif ((LANDT)); then P=land
    elif ((TURNT)); then P=turn
    elif ((WP)); then P=hold
    else P=stand$((FRAMES / 18 & 1)); fi
}
P='' ; declare -i WP=0
pose_keeper() { # P, WP of keeper I
    local -i i=$1 k=EK[$1] t=ET[$1]
    ((WP = k == 2 ? 1 : k == 3 ? 3 : k == 5 ? 4 : 0))
    case ${ES[i]} in
        5 | 6) P=die$((t < 5 ? 1 : t < 10 ? 2 : 3)); return ;;
        7) P=die$((t < 6 ? 3 : t < 12 ? 2 : 1)); return ;;
        4) P=hurt; return ;;
    esac
    case $k in
        3) case ${ES[i]} in 2) P=shoot0 ;; 3) P=shoot1 ;; *) P=stand$((FRAMES / 20 + i & 1)) ;; esac ;;
        4) case ${ES[i]} in 2) P=reach0 ;; 3) P=punch1 ;; 0) P=walk$((EM[i] < 0 ? 1 : EM[i] / 72 & 3)) ;; *) P=reach$((EM[i] / 72 & 3)) ;; esac ;;
        *) case ${ES[i]} in
               0) if ((EM[i] < 0)); then P=hold; else P=walk$((EM[i] / 72 & 3)); fi ;;
               1) if ((EW[i])); then P=hold; elif ((k == 5)); then P=walk$((EM[i] / 80 & 3)); else P=run$((EM[i] / 60 % 6 * 2)); fi ;;
               2) P=swing0 ;;
               3) P=swing$((t < 2 ? 1 : t < 7 ? 2 : 3)) ;;
           esac ;;
    esac
}
picture() { # everything that moves into CUR and INK
    local -i i k
    CUR=() INK=()
    for i in ${!EK[@]}; do
        ((EK[i] && EC[i] == SCR)) || continue
        k=EK[i]
        case $k in
            1) draw 1 rat$((EM[i] / 40 & 1)) $((ED[i] < 0)) 0 ${EX[i]} ${EY[i]} ;;
            6) if ((ES[i])); then draw 1 bat$((ET[i] / 3 % 3)) 0 0 ${EX[i]} ${EY[i]}; else draw 1 hang 0 0 ${EX[i]} ${EY[i]}; fi ;;
            *) ((ES[i] == 5 && ET[i] > 16 && ET[i] & 2)) || { pose_keeper $i; draw $k $P $((ED[i] < 0)) $WP ${EX[i]} ${EY[i]}; } ;;
        esac
    done
    for i in ${!AK[@]}; do ((AK[i])) && draw 6 arrow $((AV[i] < 0)) 0 ${AX[i]} ${AY[i]}; done
    if ((MODE != 2 && (INV == 0 || INV > 44 || INV & 4) && (HS != 4 || HT < 30))); then
        pose_you
        draw 7 $P $((HD < 0 && HS != 4 && HS != 2)) $WP $HX $HY
    fi
    for i in ${!SL[@]}; do plot ${SPX[i]} ${SPY[i]} ${SI[i]}; done
    for i in ${!FL[@]}; do words "${FT[i]}" ${FX[i]} ${FY[i]} ${FI[i]}; done
}

# The background: the stone lit by the torches, ladders, shelves, spikes, the gate, the things
declare -ai THEME=(168 142 110 116 146 164 130 154 102 176 116 98 140 124 176)
declare -i TR=0 TG=0 TB=0
declare -ai TORX=() TORY=() LEV=()
cell() { # cell C GLYPH R G B [R G B]: the background's cell: a character, its colour, the colour behind it
    local s
    rgb $3 $4 $5; s=$'\e[0;38;'$COL
    if (($# > 5)); then rgb $6 $7 $8; s+=";48;$COL"; BGB[$1]=$'\e[48;'"${COL}m"; fi
    BGS[$1]=$s"m$2"
}
# The stone's cells come in 16 levels of light, 4 shades of brick and a few kinds: STONE[light * 64 + shade * 16 +
# kind], each made (stone) when it is first needed: 0 brick, 1 its joint, 2 its upper edge, 3 a pilaster of the wall
# behind (STONEB: its colour behind), 4 a course of that wall, 5 a shelf, 6 to 11 a ladder's pieces
declare -a STONE=() STONEB=() LADDER=($'\xe2\x94\x9c' $'\xe2\x94\x80' $'\xe2\x94\xa4' $'\xe2\x94\x82' ' ' $'\xe2\x94\x82')
declare -i STONED=-1
stone() {
    local -i k=$1 t=$(($1 & 15)) l=$((84 + ($1 >> 6) * 15)) v n=$((FC * FR)) # n: a cell off the field, to make it in
    ((v = l * (118 + ($1 >> 4 & 3) * 9) >> 7))
    case $t in
        0 | 1 | 2) ((v = v * 138 >> 8))
            local -a b=($((TR * v >> 8)) $((TG * v >> 8)) $((TB * v >> 8)))
            case $t in
                0) cell $n ' ' 0 0 0 ${b[@]} ;;
                1) cell $n $'\xe2\x96\x8f' $((b[0] / 2)) $((b[1] / 2)) $((b[2] / 2)) ${b[@]} ;;
                2) cell $n $'\xe2\x96\x94' $((TR * (l + 60) >> 8)) $((TG * (l + 60) >> 8)) $((TB * (l + 50) >> 8)) ${b[@]} ;;
            esac ;;
        3) ((v = 14 + l / 6)); cell $n ' ' 0 0 0 $((TR * v >> 8)) $((TG * v >> 8)) $((TB * v >> 8)); STONEB[k]=${BGB[n]} ;;
        4) ((v = l * 2 / 5)); cell $n $'\xe2\x96\x81' $((TR * v >> 8)) $((TG * v >> 8)) $((TB * v >> 8)) ;;
        5) cell $n $'\xe2\x96\x80' $((190 * l >> 8)) $((130 * l >> 8)) $((72 * l >> 8)) ;;
        *) cell $n "${LADDER[t - 6]}" $((200 * (l + 40) >> 8)) $((146 * (l + 40) >> 8)) $((88 * (l + 40) >> 8)) ;;
    esac
    STONE[k]=${BGS[n]}
    unset 'BGS[n]' 'BGB[n]'
}
background() { # BGS, BGB, WALL of the whole screen
    local -i fr fc r c m c0=SX*80 r0=SY*22 h i j u l st d k kk y a
    BGS=() BGB=() WALL=() DIRTY=() TORX=() TORY=() LEV=() ICELLS=()
    ((TRAPWAS = -1, i = (DEPTH + 4) % 5))
    ((i == STONED)) || { STONE=() STONEB=(); ((STONED = i, TR = THEME[i * 3], TG = THEME[i * 3 + 1], TB = THEME[i * 3 + 2])); }
    for ((i = 0; i < 10; i++)); do
        ((r = (SY * 2 + i / 5) * NX + SX * 5 + i % 5, TORCH[r])) && ((TORX[i] = i % 5 * RW + 8, TORY[i] = i / 5 * RH + 4))
    done
    # LEV: the light at a column of the two storeys, 0 to 224; a row's share of it by its distance from the torches'
    for ((st = 0; st < 2; st++)); do for ((c = 0; c < 80; c++)); do
        l=34
        for i in ${!TORX[@]}; do ((i / 5 == st && (d = c - TORX[i], d < 0 && (d = -d), d < 22 && (l += (22 - d) * 9)))); done
        LEV[st*80+c]=$((l > 240 ? 240 : l))
    done; done
    for ((r = 0; r < 23; r++)); do
        ((st = r >= 11, y = r - st * 11 - 4, y < 0 && (y = -y), a = 16 - y, kk = (r0 + r) * W + c0))
        for ((c = 0; c < 80; c++)); do
            ((m = MAP[kk + c], h = (r0 + r) * 7349 + (c0 + c >> 1) * 9151 ^ (c0 + c >> 1) * (r0 + r) * 31, u = (c + 1) & 15,
              m == 0 && u > 1 && (h & 63) > 4 || m == 8)) && continue
            ((l = LEV[st * 80 + c], r == 11 && LEV[c] > l && (l = LEV[c]), l = l * a >> 8 << 6))
            if ((m == 0)); then
                # the wall behind: pilasters between the rooms, a course of bricks here and there
                if ((u < 2)); then
                    ((c > 0 && c < 79 && MODE)) || continue
                    ((k = l | 3)); [[ -n ${STONE[k]:-} ]] || stone $k
                    for ((fr = r * Z; fr < r * Z + Z; fr++)); do for ((i = fr * FC + c * Z, j = i + Z; i < j; i++)); do BGS[i]=${STONE[k]} BGB[i]=${STONEB[k]}; done; done
                else
                    ((k = l | 4)); [[ -n ${STONE[k]:-} ]] || stone $k
                    for ((i = (r * Z + Z - 1) * FC + c * Z, j = i + Z; i < j; i++)); do BGS[i]=${STONE[k]}; done
                fi
                continue
            fi
            for ((fr = r * Z; fr < r * Z + Z; fr++)); do for ((fc = c * Z; fc < c * Z + Z; fc++)); do
                i=fr*FC+fc
                if ((m & 1)); then
                    # bricks of four, each course shifted by half of one, each brick of its own shade
                    ((u = fc + (fr + SY * 22 * Z & 1) * 2 + c0 * Z, h = (u >> 2) * 7919 + (fr + r0 * Z) * 104729 >> 3 & 3, WALL[i] = 1,
                      k = l | h << 4 | (fr == r * Z && r > 0 && !(MAP[kk + c - W] & 1) ? 2 : (u & 3) == 0)))
                elif ((m & 2)); then
                    ((d = fc - ((c & 15) < 8 ? (c & ~15) + 3 : (c & ~15) + 9) * Z, k = l | (d == 0 ? 6 : d == 4 * Z - 1 ? 8 : 7) + (Z == 2 && fr & 1 ? 3 : 0)))
                else ((fr == r * Z)) || continue; ((k = l | 5)); fi
                [[ -n ${STONE[k]:-} ]] || stone $k
                BGS[i]=${STONE[k]}
            done; done
        done
    done
    for ((i = 0; i < 10; i++)); do
        ((r = (SY * 2 + i / 5) * NX + SX * 5 + i % 5))
        ((FEAT[r] == 1 || FEAT[r] == 2)) && { trap_state; spikes_draw $r; }
    done
    ((GATE >= 0 && GATE / (2 * NX) == SY && GATE % NX / 5 == SX)) && gate_draw
    for i in ${!IK[@]}; do ((IK[i])) && put_thing $i; done
}
spikes_draw() { # the spikes of room R, by TRAP where they come and go
    local -i r=$1 row c i s=2 b a=5
    ((FEAT[r] == 2)) && ((s = TRAP, a = 6))
    row=$(((r / NX * RH + RH - SY * 22) * Z - 1))
    for ((c = a * Z; c < (16 - a) * Z; c++)); do
        ((i = row * FC + (r % NX - SX * 5) * RW * Z + c, b = c & 1 ? (s == 2 ? 198 : 192) : (s == 2 ? 252 : s ? 224 : 192)))
        if ((s)); then cell $i "${BR[b]}" 225 230 240; else cell $i "${BR[b]}" 95 90 85; fi
        DIRTY[i]=1
        ((Z == 2)) || continue
        ((i -= FC, DIRTY[i] = 1))
        if ((s == 2 && !(c & 1))); then cell $i "${BR[184]}" 225 230 240; else BGS[i]=''; fi
    done
}
gate_draw() { # the gate: a frame, bars that rise as it opens (GOPEN), light behind
    local -i cx=$(((GX - CX0 >> 5) * Z)) fy=$(((GY - CY0 >> 6) * Z)) r c i up=$((GOPEN * 9 * Z / 24)) hh=$((9 * Z)) w=$((4 * Z)) g
    for ((r = 1; r <= hh; r++)); do
        for ((c = -w; c < w; c++)); do
            ((i = (fy - r) * FC + cx + c))
            if ((r == hh)); then cell $i $'\xe2\x96\x84' 190 170 120
            elif ((c == -w)); then cell $i $'\xe2\x96\x90' 190 170 120
            elif ((c == w - 1)); then cell $i $'\xe2\x96\x8c' 190 170 120
            elif ((r > up)); then
                if ((c + w & 1)); then cell $i $'\xe2\x94\x82' 170 170 185 26 22 16; else cell $i ' ' 0 0 0 26 22 16; fi
            else ((g = 60 + (hh - r) * 90 / hh)); cell $i ' ' 0 0 0 $((g * 5 / 4)) $g $((g / 2)); fi
            DIRTY[i]=1
        done
    done
}
# the things stand in the background: ICELLS their cells, BGO what was there before
declare -a ICELLS=() BGO=()
put_thing() { # put_thing I [WHITE]
    local -i i=$1 r c b k q
    ((IX[i] >= CX0 && IX[i] < CX0 + 160 * Q && IY[i] > CY0 && IY[i] <= CY0 + 92 * Q)) || return
    local key="9 ${THING[IK[i]]} 0 0" pk
    ((r = (IX[i] - CX0 >> 4) * Z, c = (IY[i] - CY0 >> 4) * Z))
    [[ -n ${SPD[$key]+x} ]] || figure $key
    pk="$key $((r & 1)) $((c & 3))"
    [[ -n ${SPE[$pk]+x} ]] || phase "$key" $((r & 1)) $((c & 3))
    local -a v=(${SPC[$pk]})
    local cells=''
    ((b = (c >> 2) * FC + (r >> 1)))
    for ((k = 0; k < ${#v[@]}; k += 4)); do
        ((q = b + v[k] * FC + v[k + 1]))
        [[ -n ${2:-} ]] || BGO[q]=${BGS[q]:-}
        if [[ ${2:-} == white ]]; then BGS[q]=$'\e[0;1;97m'${BR[v[k + 2]]}; else BGS[q]=${SG[v[k + 3]]}${BR[v[k + 2]]}; fi
        DIRTY[q]=1 cells+="$q "
    done
    ICELLS[i]=$cells
}
unput_thing() {
    local c
    for c in ${ICELLS[$1]:-}; do BGS[c]=${BGO[c]:-}; DIRTY[c]=1; done
    unset "ICELLS[$1]"
}
declare -i GLINT=-1 GLINTT=0
torches() { # the flames, and a glint on one of the things now and then
    local -i i r c k
    if ((TICK % 4 == 0)); then
        for i in ${!TORX[@]}; do
            ((r = TORY[i] * Z, c = TORX[i] * Z - (Z == 1)))
            # two cells (four, twice as large) of flame over the holder (RANDOM: the game's luck is not the flames')
            local -a a=($((RANDOM & 3)) $((RANDOM & 3)))
            if ((Z == 1)); then
                case ${a[0]} in 0) flame $(((r - 1) * FC + c)) 160 80 ;; 1) flame $(((r - 1) * FC + c)) 192 84 ;; 2) flame $(((r - 1) * FC + c)) 176 64 ;; 3) flame $(((r - 1) * FC + c)) 128 88 ;; esac
                case ${a[1]} in 0 | 1) flame $((r * FC + c)) 184 71 1 ;; 2) flame $((r * FC + c)) 176 199 1 ;; 3) flame $((r * FC + c)) 248 70 1 ;; esac
            else
                flame $(((r - 2) * FC + c - 1)) $((a[0] & 1 ? 128 : 160)) $((a[0] & 2 ? 64 : 80))
                flame $(((r - 1) * FC + c - 1)) $((a[1] & 1 ? 184 : 176)) $((a[1] & 2 ? 71 : 199))
                flame $((r * FC + c - 1)) 255 255 1
                flame $(((r + 1) * FC + c - 1)) 187 95 1
            fi
        done
    fi
    ((GLINT >= 0 && --GLINTT <= 0)) && { ((IK[GLINT])) && [[ -n ${ICELLS[GLINT]:-} ]] && put_thing $GLINT color; GLINT=-1; }
    if ((GLINT < 0 && TICK % 37 == 0 && ${#ICELLS[@]})); then
        local -a a=(${!ICELLS[@]})
        ((GLINT = a[RANDOM % ${#a[@]}], GLINTT = 4))
        ((IK[GLINT])) && put_thing $GLINT white
    fi
}
flame() { # flame CELL DOTS DOTS [1]: two cells of a flame, 1: its bright heart
    if (($# > 3)); then BGS[$1]=$FLAME1${BR[$2]} BGS[$1+1]=$FLAME1${BR[$3]}; else BGS[$1]=$FLAME0${BR[$2]} BGS[$1+1]=$FLAME0${BR[$3]}; fi
    DIRTY[$1]=1 DIRTY[$1+1]=1
}
FLAME0='' FLAME1=''

MSG='' STATUS=''
status() { # the top line: 80 characters at most (without the best score where there is no room for it)
    local s h='' w t
    local -i i n
    for ((i = 1; i <= 6; i++)); do ((i == HP + 1)) && h+=$'\e[0;90m'; h+=$'\xe2\x99\xa5'; done
    case $WEAPON in 2) w=sword ;; 3) w=axe ;; *) w=fists ;; esac
    ((BOW)) && w+="  arrows $ARROWS"
    s=$'\e[0;1;91m'" $h"$'\e[0;1;92m'" x$LIVES"$'\e[0m'"  $w"
    n=$((11 + ${#w} + ${#LIVES}))
    ((HASKEY)) && s+=$'\e[1;93m  key\e[0m' n+=5
    if ((SAYT > 0)); then s+=$'  \e[1m'"$SAY"$'\e[0m'
    else
        t="  treasures $FOUND/$TREASURES  vault $DEPTH  "
        n+=${#t}+6+${#SCORE}
        s+=$t$'\e[1m'"score $SCORE"$'\e[0m'
        ((n + 7 + ${#BEST} <= 80)) && s+="  best $BEST"
    fi
    ((MODE == 0)) && s=$'\e[0;1m'" best $BEST"$'\e[0m'
    ((STATS)) && s+="  F$FRAMES S$HS X$((HX / Q)) Y$((HY / Q)) D$HD H$HP A$ARROWS W$WEAPON R$SCR P$P L$SEED"
    [[ $s == "$STATUS" ]] && return
    STATUS=$s
    printf '\e[1;%dH\e[0m%s\e[K' $((OC + 1)) "$s"
}
render() { # what has changed since the frame before
    local out='' s
    local -i c v last=-2 sg=-1
    if ((REDRAW)); then
        REDRAW=0
        background
        ((MODE == 0)) && title_words
        out=$'\e[0m\e[2;1H\e[J'
        for c in ${!BGS[@]}; do
            [[ -n ${BGS[c]} ]] || continue
            ((c == last + 1 && c % FC)) || out+=$'\e['"$((c / FC + OR + 2));$((c % FC + OC + 1))H"
            out+=${BGS[c]}; last=c
        done
        SHOWN=() DIRTY=() STATUS='' last=-2
    fi
    for c in ${!DIRTY[@]}; do ((SHOWN[c] || (SHOWN[c] = -1))); done
    DIRTY=()
    for c in ${!SHOWN[@]}; do
        ((CUR[c] && !WALL[c])) && continue
        ((c == last + 1 && c % FC)) || out+=$'\e['"$((c / FC + OR + 2));$((c % FC + OC + 1))H"
        s=${BGS[c]:-}
        if [[ -n $s ]]; then out+=$s sg=-1; elif ((sg)); then out+=$'\e[0m ' sg=0; else out+=' '; fi
        last=c
        unset 'SHOWN[c]'
    done
    for c in ${!CUR[@]}; do
        ((WALL[c] || (v = CUR[c] | INK[c] << 8, v == ${SHOWN[c]:-0}))) && continue
        SHOWN[c]=v
        ((c == last + 1 && c % FC)) || out+=$'\e['"$((c / FC + OR + 2));$((c % FC + OC + 1))H"
        if [[ -n ${BGB[c]:-} ]]; then out+=${SG[INK[c]]}${BGB[c]} sg=-1
        elif ((INK[c] != sg)); then ((sg = INK[c])); out+=${SG[sg]}; fi
        if ((v >> 20)); then out+=${CHR[v & 255]}; else out+=${BR[v & 255]}; fi
        last=c
    done
    [[ -n $out ]] && printf '%s\e[0m' "$out"
    status
    [[ -n $MSG ]] && message "$MSG"
}
message() { # lines over the middle of the field, | between them
    local IFS='|' l w
    local -a ls=($1)
    local -i r=$((ROWS / 2 - 2))
    for l in "${ls[@]}"; do
        w=${l//[$'\x80'-$'\xbf']/}
        printf '\e[%d;%dH\e[0;1;97;44m  %s  \e[0m' $((r++)) $(((COLS - ${#w}) / 2 - 1)) "$l"
    done
}
redraw() { STATUS='' REDRAW=1; printf '\e[0m\e[H\e[2J'; }

show_map() { # the map of what you have seen, over the field: four characters by two a room
    local -i x y r top=$((OR + 2 + (FR - 2 * NY - 3) / 2)) left=$((OC + 1 + (FC - 4 * NX - 1) / 2)) s
    local l a b
    printf '\e[0m\e[2;1H\e[J\e[%d;%dH\e[1mvault %d\e[0m   \e[1;93m@\e[0m you   \e[1;93mk\e[0m the key   \e[1;93mG\e[0m the gate   \e[93mH\e[0m a ladder' $((top - 2)) $((left)) $DEPTH
    for ((y = 0; y <= NY; y++)); do
        a='' b=''
        for ((x = 0; x < NX; x++)); do
            ((r = y * NX + x, s = (y < NY && SEEN[r]) || (y > 0 && SEEN[r - NX])))
            if ((s)); then
                if ((y > 0 && DOWN[r - NX])); then a+=$'\xe2\x94\x80\xe2\x94\x80\e[93mH\e[36m\xe2\x94\x80'
                elif ((y > 0 && FEAT[r - NX] == 3)); then a+=$'\xe2\x94\x80   '
                else a+=$'\xe2\x94\x80\xe2\x94\x80\xe2\x94\x80\xe2\x94\x80'; fi
            else a+='    '; fi
            ((y < NY)) || continue
            if ((SEEN[r])); then
                if ((x == 0 || !OPENR[r - 1])); then b+=$'\xe2\x94\x82'; else b+=' '; fi
                l=' '
                ((DOWN[r])) && l=$'\e[93mH\e[36m'
                ((r == GATE)) && l=$'\e[1;93mG\e[0;36m'
                ((r == KEYAT && !HASKEY)) && l=$'\e[1;93mk\e[0;36m'
                ((HX / (RW * 2 * Q) == x && (HY / Q - 1) / 44 == y)) && l=$'\e[1;5;93m@\e[0;36m'
                b+=" $l "
            elif ((x > 0 && SEEN[r - 1] && !OPENR[r - 1])); then b+=$'\xe2\x94\x82   '
            else b+='    '; fi
        done
        ((y < NY && SEEN[y * NX + NX - 1])) && b+=$'\xe2\x94\x82'
        printf '\e[%d;%dH\e[36m%s' $((top + 2 * y)) $left "$a"
        ((y < NY)) && printf '\e[%d;%dH%s' $((top + 2 * y + 1)) $left "$b"
    done
    printf '\e[0m\e[%d;%dHM or Space - back' $((top + 2 * NY + 2)) $left
}

# ---- the title: a small vault with you running round it, the name on its wall ------------------------------------
title_vault() {
    local -i r
    ((MODE = 0, DEPTH = 1, NX = 5, NY = 2, W = 80, H = 23, GATE = -1, KEYAT = -1, HP = 6, LIVES = 3, SCORE = 0, HASKEY = 0, GOPEN = 0,
      TREASURES = 0, FOUND = 0, WEAPON = 2, BOW = 0, ARROWS = 0, STEPDEMO = 0, GX = -999999, TICK = 0, SAYT = 0))
    HAVE=(0 1 0 0) OPENR=() DOWN=() FEAT=() RES=() SEEN=() TORCH=()
    for ((r = 0; r < 10; r++)); do OPENR[r]=1 DOWN[r]=0 FEAT[r]=0 TORCH[r]=0; done
    ((OPENR[4] = 0, OPENR[9] = 0, DOWN[0] = 1, DOWN[4] = 1, FEAT[6] = 4, FEAT[8] = 1, TORCH[0] = 1, TORCH[4] = 1, TORCH[5] = 1, TORCH[9] = 1))
    build_map
    IK=() IX=() IY=() EK=() AK=() SL=() FL=() ACT=()
    ((HX = 20 * Q, HY = 88 * Q, HD = 1, HS = 0, VX = 0, VY = 0, AT = 0, INV = 0, SCR = 0, SX = 0, SY = 0, CX0 = 0, CY0 = 0, REDRAW = 1))
}
LETTERS=('X...X .XXX. X...X X.... XXXXX' 'X...X X...X X...X X.... ..X..' 'X...X XXXXX X...X X.... ..X..' '.X.X. X...X X...X X.... ..X..'
    '..X.. X...X .XXX. XXXXX ..X..')
title_words() { # the name over the upper corridor, the keys over the lower one, on the wall behind
    local -i r c i k x l0
    local l t
    for ((r = 0; r < 5; r++)); do
        l=${LETTERS[r]// /..}
        for ((c = 0; c < ${#l}; c++)); do
            [[ ${l:c:1} == X ]] || continue
            for ((k = 0; k < Z * Z; k++)); do
                ((i = ((r + 3) * Z + k / 2) * FC + (23 + c) * Z + k % 2, l0 = 256 - r * 24))
                cell $i $'\xe2\x96\x93' $((255 * l0 >> 8)) $((190 * l0 >> 8)) $((90 * l0 >> 8)) $((120 * l0 >> 8)) $((70 * l0 >> 8)) $((30 * l0 >> 8))
            done
        done
    done
    # { } ^ _ stand for the arrows
    local -a ls=('{} run   ^ jump, climb   _ duck   Space strike   X shoot' 'M the map   P stop   Esc the end' 'Space - go down into the vault')
    local -a rows=(12 13 14)
    ((KITTY)) || ls[0]='{} run   ^ jump, climb   _ stop, duck   Space strike   X shoot'
    for ((r = 0; r < 3; r++)); do
        t=${ls[r]}
        ((x = (FC - ${#t}) / 2))
        for ((c = 0; c < ${#t}; c++)); do
            l=${t:c:1}
            case $l in ' ') BGS[rows[r]*Z*FC+x+c]=''; continue ;; '{') l=$'\xe2\x86\x90' ;; '}') l=$'\xe2\x86\x92' ;; '^') l=$'\xe2\x86\x91' ;; _) l=$'\xe2\x86\x93' ;; esac
            ((i = rows[r] * Z * FC + x + c))
            if ((r == 2)); then cell $i "$l" 255 215 90; else cell $i "$l" 205 200 190; fi
        done
    done
}
declare -i STEPDEMO=0
demo_keys() { # the keys of the one who runs in the title: right along the lower corridor, up, left, down
    local -i x=HX/Q r
    ((KX = 0, KU = 0, KD = 0, KUE = 0, KXE = 0, KA = 0, KB = 0, INV = 0))
    case $STEPDEMO in
        0) KX=1
           ((HS == 0 && (x > 28 && x < 32 || x > 97 && x < 101))) && KUE=1
           ((HS == 0 && x > 70 && x < 73 && !AT)) && KA=1
           ((HS == 0 && BLOCKED > 3)) && KUE=1
           ((HX >= 138 * Q)) && STEPDEMO=1 ;;
        1) ((x < 137)) && KX=1; ((x > 139)) && KX=-1
           ((HS == 0 && HY > 44 * Q && !KX)) && KUE=1
           ((HS == 2)) && KU=1
           ((HS == 0 && HY <= 44 * Q)) && STEPDEMO=2 ;;
        2) KX=-1
           ((HS == 0 && x < 118 && x > 115 || HS == 0 && x < 60 && x > 57)) && KUE=1
           ((HS == 0 && x < 84 && x > 80)) && KA=1
           ((x <= 11)) && STEPDEMO=3 ;;
        3) ((HS == 0 && HY <= 44 * Q)) && KD=1
           ((HS == 2)) && KD=1
           ((HS == 0 && HY > 44 * Q)) && STEPDEMO=0 ;;
    esac
}

new_game() {
    ((MODE = 1, DEPTH = FIRST, HP = 6, LIVES = 3, SCORE = 0, WEAPON = 1, BOW = 0, ARROWS = 0, TICK = 0, OVERT = 0))
    HAVE=(0 1 0 0)
    ((SEEDSET)) && SEED=SEED0
    if ((FIRST > 1)); then HAVE=(0 1 1 0) WEAPON=2; fi
    ((FIRST > 2)) && ((BOW = 1, ARROWS = 6))
    new_vault
}

# ---- the figures made ready -----------------------------------------------------------------------------------
# A figure is made when it is first drawn: some milliseconds, and as many again for its place within a character.
# To spare the game those, the ones it will need are made while it waits for the next frame.
declare -a WARM=()
declare -i WARMI=0
warm_list() {
    local p f w
    WARM=()
    for w in 1 0; do
        for f in 0 1; do
            for p in {0..11}; do WARM+=("7 run$p $f $w"); done
            for p in jump0 jump1 jump2 fall land turn hold crouch swing0 swing1 swing2 swing3; do WARM+=("7 $p $f $w"); done
        done
    done
    for p in {0..3}; do WARM+=("7 climb$p 0 0"); done
    for f in 0 1; do
        for p in stand0 stand1 punch0 punch1 kick0 kick1 hurt; do WARM+=("7 $p $f 0"); done
        for p in walk0 walk1 walk2 walk3 hold swing0 swing1 swing2 swing3 hurt run0 run2 run4 run6 run8 run10; do WARM+=("2 $p $f 1"); done
        for p in walk0 walk1 walk2 walk3 reach0 reach1 reach2 reach3 punch1 hurt die1 die2 die3; do WARM+=("4 $p $f 0"); done
        WARM+=("1 rat0 $f 0" "1 rat1 $f 0")
        for p in stand0 stand1 shoot0 shoot1 hurt; do WARM+=("3 $p $f 3"); done
        for p in walk0 walk1 walk2 walk3 hold swing0 swing1 swing2 swing3; do WARM+=("5 $p $f 4"); done
    done
    for p in 0 1 2; do WARM+=("1 bat$p 0 0"); done
    WARMI=0
}
warm() { # one more of them
    local k
    while ((WARMI < ${#WARM[@]})); do
        k=${WARM[WARMI++]}
        [[ -n ${SPD[$k]+x} ]] && { [[ -n ${SPE[$k 0 0]+x} ]] || phase "$k" 0 0; continue; }
        figure $k
        ((WARMI--))
        return
    done
}

# ---- the keys ---------------------------------------------------------------------------------------------------
# With the kitty keyboard protocol a key acts while it is held; without it (-g, or a terminal without the protocol)
# a press sets you running, or climbing, until another key or something in the way, and down stops you.
declare -A KEYS=([left]=left [a]=left [right]=right [d]=right [up]=up [w]=up [down]=down [s]=down
    [space]=strike [x]=shoot [f]=shoot [enter]=shoot)
declare -A HELD=() TAP=()
declare -i KITTY=0 PAUSED=0 GO=0 QUIT=0 NOW=0 GLX=0 GLY=0 DUCKT=0 WANTMAP=0 ONLADDER=0 LASTV=0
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
    local k=$1 a
    [[ $k == ' ' ]] && k=space
    [[ $k == space || $k == enter ]] && (($2 == 1)) && GO=1
    a=${KEYS[$k]:-}
    if [[ -n $a ]]; then
        case $a in strike | shoot) (($2 != 3)) && TAP[$a]=1; return ;; esac
        if ((KITTY)); then
            if (($2 == 3)); then unset "HELD[$a]"; elif (($2 == 1)); then HELD[$a]=1 TAP[$a]=1; fi
            [[ $a == left ]] && (($2 == 1)) && unset 'HELD[right]'
            [[ $a == right ]] && (($2 == 1)) && unset 'HELD[left]'
        elif (($2 != 3)); then TAP[$a]=1; fi
        return
    fi
    (($2 == 1)) || return
    case $k in
        1) WEAPON=1 ;;
        2) ((HAVE[2])) && WEAPON=2 ;;
        3) ((HAVE[3])) && WEAPON=3 ;;
        m) WANTMAP=1 GO=1 ;;
        p) PAUSED=1 GO=1 ;;
        esc) QUIT=1 ;;
    esac
    return 0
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
take_keys() { # KX KU KD held, KUE KXE just pressed, KA KB strike and shoot
    local -i l=${TAP[left]:-0} r=${TAP[right]:-0} u=${TAP[up]:-0} d=${TAP[down]:-0}
    ((KUE = u, KXE = r - l, KA = ${TAP[strike]:-0}, KB = ${TAP[shoot]:-0}))
    if ((KITTY)); then
        ((KX = (${HELD[right]:-0} || r) - (${HELD[left]:-0} || l), KU = ${HELD[up]:-0} || u, KD = ${HELD[down]:-0} || d))
    else
        ((KXE)) && ((GLX = KXE, DUCKT = 0, BLOCKED = 0))
        if ((HS == 2)); then # on a ladder: on the way that the key that took you there goes, or the last one since
            ((ONLADDER || (ONLADDER = 1, GLY = LASTV, GLX = 0, DUCKT = 0), u && (GLY = -1), d && (GLY = 1)))
        else
            ((ONLADDER && (ONLADDER = 0, GLY = 0, KXE || (GLX = 0)), u && (LASTV = -1, DUCKT = 0), d && (LASTV = 1)))
            if ((d)); then
                if ((GLX && HS == 0)) && ! ladder_near down; then GLX=0; else ((DUCKT = 24, GLX = 0)); fi
            fi
            ((BLOCKED > 2 && !HS)) && GLX=0
            (((KA || KB) && !HS)) && GLX=0
        fi
        ((KX = GLX, KU = GLY < 0 || u, KD = GLY > 0 || DUCKT > 0, DUCKT > 0 && DUCKT--))
    fi
    TAP=()
}
# keys_from KEYS FIRST: a frame's keys from letters - l r u d held (pressed now if they were not in the frame before),
# a A strike, b shoot (a, b: only in the FIRST frame of a command)
WAS=''
keys_from() {
    local k=$1
    ((KX = 0, KU = 0, KD = 0, KUE = 0, KXE = 0, KA = 0, KB = 0))
    [[ $k == *l* ]] && { KX=-1; [[ $WAS == *l* ]] || KXE=-1; }
    [[ $k == *r* ]] && { KX=1; [[ $WAS == *r* ]] || KXE=1; }
    [[ $k == *u* ]] && { KU=1; [[ $WAS == *u* ]] || KUE=1; }
    [[ $k == *d* ]] && KD=1
    [[ $k == *A* || $2 -eq 1 && $k == *a* ]] && KA=1
    [[ $2 -eq 1 && $k == *b* ]] && KB=1
    WAS=$k
}
# VAULT_KEYS: a file of such keys, a line a frame, played instead of the keyboard's once a game is begun, which
# ends with them
declare -a REPLAY=()
declare -i PLAYED=0
clear_keys() { HELD=() TAP=(); ((GLX = 0, GLY = 0, ONLADDER = 0, LASTV = 0, DUCKT = 0, KX = 0, KU = 0, KD = 0, KUE = 0, KXE = 0, KA = 0, KB = 0, PAUSED = 0, WANTMAP = 0, GO = 0)); }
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
wait_go() { # until Space, Enter, P or M (or Esc)
    clear_keys
    while ((!QUIT)); do
        if ((RESIZED)); then RESIZED=0; layout; break; fi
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
    ((STATS && NF)) && echo "frames $NF, bash's own time $((BUSY / NF)) us a frame, the longest $WORST, late $LATE"
    return 0
}
on_suspend() { terminal_off; trap - TSTP; kill -TSTP $$; }
on_resume() { local IFS=$' \t\n'; terminal_on; redraw; trap on_suspend TSTP; now_us; NEXTF=NOW; }
declare -i RESIZED=0 NEXTF=0 T0=0 BUSY=0 NF=0 WORST=0 LATE=0 STATS=${VAULT_STATS:-0}
stty_g=''

play() {
    local -i left
    init_glyphs
    rgb 255 140 40; FLAME0=$'\e[0;38;'"${COL}m"
    rgb 255 225 110; FLAME1=$'\e[0;38;'"${COL}m"
    load_best
    [[ -r ${VAULT_KEYS:-} ]] && mapfile -t REPLAY < "$VAULT_KEYS"
    layout
    redraw
    title_vault
    warm_list
    now_us; NEXTF=NOW
    while ((!QUIT)); do
        if ((RESIZED)); then RESIZED=0; layout; redraw; warm_list; fi
        read_keys
        if ((PAUSED || WANTMAP)); then
            if ((MODE == 1)); then
                if ((WANTMAP)); then show_map; else message 'stopped - P goes on'; fi
                wait_go; redraw; now_us; NEXTF=NOW; continue
            fi
            PAUSED=0 WANTMAP=0
        fi
        if ((MODE != 1 && GO && (MODE == 0 || OVERT == 0))); then
            save_best; new_game; MSG=''; clear_keys; redraw
        fi
        GO=0
        ((STATS)) && now_us && ((T0 = NOW))
        if ((MODE == 0)); then TAP=(); demo_keys
        elif ((${#REPLAY[@]})); then TAP=(); keys_from "${REPLAY[PLAYED]:-}" 1; ((++PLAYED >= ${#REPLAY[@]})) && QUIT=1
        else take_keys; fi
        step
        if ((MODE == 2)); then
            ((OVERT == 59)) && save_best
            MSG="T H E   E N D|vault $DEPTH   score $SCORE   best $BEST"
            ((OVERT == 0)) && MSG+='|Space - again   Esc - the end'
        fi
        torches
        picture
        render
        ((STATS)) && now_us && ((T0 = NOW - T0, BUSY += T0, NF++, T0 > WORST && (WORST = T0), T0 > FRAME && LATE++))
        ((NEXTF += FRAME))
        now_us
        ((NOW > NEXTF + 250000)) && NEXTF=NOW
        while ((NOW < NEXTF)); do
            ((left = NEXTF - NOW))
            if ((WARMI < ${#WARM[@]} && left > (Z == 1 ? 9000 : 20000))); then warm
            else ((left > 3000 && (left = 3000))); snore_us $left; fi
            read_keys
            now_us
        done
    done
}

# ---- tests --------------------------------------------------------------------------------------------------------
# VAULT_TEST=1: the game on a script, a line a command: "seed N", "level N", "new N" (a game from vault N), "flat"
# (one screen of ten open rooms, nothing in them), "way R 0|1" (room R's wall to the right open or not), "ladder R"
# (one down from room R), "feat R F" (F as in FEAT), "keeper K R", "thing K R [HEIGHT ASIDE]", "gate R", "at X Y"
# (you: dots), "set NAME VALUE", "get NAME", "f N KEYS" (N frames; KEYS: see keys_from), "quiet 0|1" (1: only the last frame of an f is
# told), "map" (the tiles, a line a row), "rooms", "things", "figures", "corners", "draw" (the cells: "D", then "cell dots colour"). After each frame:
# "F frame mode vault screen | x y way vx vy state hearts lives inv at weapon bow arrows key score found treasures
# gate trap pose | keeper kind x y way strength state time ... | arrow whose x y v ... | words" (x, y, v in Q).
test_state() {
    local s
    local -i i
    pose_you
    trap_state
    s="F $FRAMES $MODE $DEPTH $SCR | $HX $HY $HD $VX $VY $HS $HP $LIVES $INV $AT $WEAPON $BOW $ARROWS $HASKEY $SCORE $FOUND $TREASURES $GOPEN $TRAP $P |"
    for i in ${!EK[@]}; do ((EK[i])) && s+=" $i ${EK[i]} ${EX[i]} ${EY[i]} ${ED[i]} ${EH[i]} ${ES[i]} ${ET[i]}"; done
    s+=' |'
    for i in ${!AK[@]}; do ((AK[i])) && s+=" ${AK[i]} ${AX[i]} ${AY[i]} ${AV[i]}"; done
    s+=" | "
    ((SAYT)) && s+=$SAY
    echo "$s"
}
flat() { # ten rooms open to each other, two rows not joined
    local -i r
    ((MODE = 1, NX = 5, NY = 2, W = 80, H = 23, GATE = -1, KEYAT = -1, GX = -999999, GOPEN = 0, SCR = 0, SX = 0, SY = 0, CX0 = 0, CY0 = 0, TREASURES = 0, FOUND = 0))
    OPENR=() DOWN=() FEAT=() TORCH=() IK=() IX=() IY=() EK=() AK=() SL=() FL=() SEEN=()
    for ((r = 0; r < 10; r++)); do OPENR[r]=1 DOWN[r]=0 FEAT[r]=0 TORCH[r]=0; done
    ((OPENR[4] = 0, OPENR[9] = 0, HX = 16 * Q, HY = 88 * Q, HS = 0, VX = 0, VY = 0, INV = 0, AT = 0, HP = 6, LIVES = 3, CKX = HX, CKY = HY, CKS = 0, CKN = 0))
    build_map
}
test_main() {
    local l keys s
    local -i n i x y quiet=0
    stty() { echo "${VAULT_SIZE:-24 80}"; }
    init_glyphs
    layout
    while IFS= read -r l; do
        set -- $l
        case ${1:-} in
            seed) SEED=$2 ;;
            level) LEVEL=$2 ;;
            new) FIRST=$2; new_game ;;
            flat) flat ;;
            way) OPENR[$2]=$3; build_map ;;
            ladder) DOWN[$2]=1; build_map ;;
            feat) FEAT[$2]=$3; build_map; TRAPWAS=-1 ;;
            keeper) keeper $2 $3 || echo "no room for it" ;;
            thing) thing $2 $3 ${4:-0} ${5:-0} ;;
            gate) GATE=$2 GOPEN=0; gate_place ;;
            at) ((HX = $2 * Q, HY = $3 * Q)) ;;
            set) printf -v "$2" '%d' "$3" ;;
            get) echo "$2 ${!2}" ;;
            quiet) quiet=$2 ;;
            f) keys=${3:-}
               for ((n = 1; n <= $2; n++)); do
                   keys_from "$keys" $((n == 1))
                   step
                   ((quiet && n < $2)) || test_state
               done ;;
            map) for ((y = 0; y < H; y++)); do s=''; for ((x = 0; x < W; x++)); do ((i = MAP[y * W + x])); s+=${i/10/A}; done; echo "$s"; done ;;
            rooms) echo "R $NX $NY $GATE $KEYAT $GX $GY | ${OPENR[*]} | ${DOWN[*]} | ${FEAT[*]} | ${DIST[*]:-}" ;;
            things) s='T'; for i in ${!IK[@]}; do s+=" $i ${IK[i]} ${IX[i]} ${IY[i]}"; done; echo "$s" ;;
            figures) # every figure there is, facing both ways: "P kind pose dots"
                for y in 2 3 4 5 7; do for s in "${!POSE[@]}"; do for x in 0 1; do figure $y $s $x 1; set -- ${SPD["$y $s $x 1"]}; echo "P $y $s $(($# / 2))"; done; done; done
                for s in "${!BACK[@]}"; do figure 7 $s 0 0; set -- ${SPD["7 $s 0 0"]}; echo "P 7 $s $(($# / 2))"; done
                for s in "${!SMALL[@]}"; do figure 9 $s 0 0; set -- ${SPD["9 $s 0 0"]}; echo "P 9 $s $(($# / 2))"; done
                echo "P end" ;;
            corners) # every screen's background drawn: "C screen", then the four corners of each, 1 stone, 0 not
                s=C
                for ((SY = 0; SY < NY / 2; SY++)); do for ((SX = 0; SX < NX / 5; SX++)); do
                    ((CX0 = SX * 160 * Q, CY0 = SY * 88 * Q)); background; s+=' '
                    for i in 0 $((FC - 1)) $(((FR - 1) * FC)) $((FR * FC - 1)); do [[ ${BGS[i]:-} == *'48;2;'* || ${BGS[i]:-} == *'48;5;'* ]] && s+=1 || s+=0; done
                done; done
                echo "$s ${#STONE[@]}" ;;
            draw) picture; s='D'; for i in ${!CUR[@]}; do ((WALL[i])) || s+=" $i ${CUR[i]} ${INK[i]}"; done; echo "$s" ;;
        esac
    done
}

main() {
    if ((TEST)); then test_main; exit 0; fi
    [[ -t 0 && -t 1 ]] || { echo "vault needs a terminal"; exit 1; }
    [[ -n ${EPOCHREALTIME:-} ]] || { echo "bash 5 or newer is needed (EPOCHREALTIME)"; exit 1; }
    local sz rows=24 cols=80
    sz=$(stty size 2>/dev/null)
    [[ $sz =~ ^([0-9]+)\ ([0-9]+)$ ]] && rows=${BASH_REMATCH[1]} cols=${BASH_REMATCH[2]}
    ((rows >= 24 && cols >= 80)) || { echo "Terminal should be at least 80x24, current size is ${cols}x${rows}"; exit 1; }
    ((SEEDSET)) || { now_us; ((SEED = NOW & 0x7fffffff)); }
    SEED0=SEED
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
