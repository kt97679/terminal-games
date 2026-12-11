#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev

# Tilt: a pinball table, written in pure bash, drawn in braille dots
#
# Not a port: a table of its own, after the electromechanical and early solid-state tables of the 1970s and the
# home-computer pinball games of the early 1980s. Two flippers, a plunger, three pop bumpers, two slingshots,
# three top lanes, a bank of three drop targets and a kickout hole. Three balls (or five); the bonus counts up as
# you hit targets and lanes and is paid at the drain, times the multiplier the top lanes raise. Nudge the table,
# but not too hard: TILT. One player, or two taking turns ball by ball.
#
# The table is 72 by 92 dots, 36x23 characters under the top line, with a panel beside it; from 116x47 on each
# dot is drawn twice as large. 50 frames a second; the ball is a point of the physics, its walls are lines and
# circles thickened by its radius (the mask, worked out at the start), its flippers rotating lines.

set -u
export LC_ALL=C

usage() {
    echo "usage: $0 [-2] [-b balls] [-g] [-s seed] [-h]"
    echo "  -2        two players, taking turns ball by ball"
    echo "  -b balls  3 (the default) or 5"
    echo "  -g        the keys as a terminal sends them: a key counts as held for 0.6 s after it came (by"
    echo "            default the kitty keyboard protocol is used where the terminal has it: held is held)"
    echo "  -s seed   the same demo and nudges for the same keys at the same moments"
    echo "keys: Z or left - left flipper, / or right - right flipper, up - both; Space or down - the plunger"
    echo "(hold, let go); N - nudge; P - stop/continue; Esc - the end"
    exit 0
}

declare -i PLAYERS=1 BALLS=3 LEGACY=0 SEED=0 SEEDSET=0
while getopts ":2b:gs:h" opt; do
    case $opt in
        2) PLAYERS=2 ;;
        b) [[ $OPTARG == 3 || $OPTARG == 5 ]] || usage; BALLS=$OPTARG ;;
        g) LEGACY=1 ;;
        s) [[ $OPTARG =~ ^[0-9]{1,9}$ ]] || usage; SEED=10#$OPTARG SEEDSET=1 ;;
        *) usage ;;
    esac
done

BEST_FILE=${HOME:-.}/.tilt
# For tests: TILT_TEST=1 runs the table on a script from stdin, without a terminal or a clock (see test_main).
TEST=${TILT_TEST:-0}

# ---- numbers --------------------------------------------------------------------------------------------
# Places in 1/256 of a dot (Q), speeds in Q a frame (50 frames a second); angles in degrees (SIN: x4096).
declare -ai SIN=(0 71 143 214 286 357 428 499 570 641 711 782 852 921 991 1060 1129 1198 1266 1334 1401 1468
    1534 1600 1666 1731 1796 1860 1923 1986 2048 2110 2171 2231 2290 2349 2408 2465 2522 2578 2633 2687 2741
    2793 2845 2896 2946 2996 3044 3091 3138 3183 3228 3271 3314 3355 3396 3435 3474 3511 3547 3582 3617 3650
    3681 3712 3742 3770 3798 3824 3849 3873 3896 3917 3937 3956 3974 3991 4006 4021 4034 4046 4056 4065 4074
    4080 4086 4090 4094 4095 4096)
declare -i TW=72 TH=92 Q=256 FRAME=20000
declare -i G=9 VMAX=1024 DW=512 DF=640               # gravity, the speed's limit; the ball's centre kept 2 dots
                                                     # from a wall's line and 2.5 from a flipper's
declare -i FLEN=12 FUP=240 FDOWN=96 FMAX=896         # flipper: length (dots); its lift, up and down, a frame
                                                     # (1/16 degree), and its most (56 degrees)
declare -ai FPX=(18 46) FPY=(81 81)                  # the flippers' pivots (dots)
declare -i PMAX=50 LMIN=420 LMAX=900                 # the plunger: frames to its full pull; the ball's speed
declare -i KICKB=410 KICKS=300 HOLD=30               # bumpers' and slingshots' kick; -g: a key held so long
declare -i SAX=56 SAY=34                             # the kickout hole
# a wall's kind: its bounce (per mille) - 1 wall, 2 rubber post, 3 4 slingshot kickers, 5 guide, 6 drop target,
# 11-13 pop bumpers
declare -ai REST=(0 500 700 600 600 400 300 0 0 0 0 500 500 500)

declare -i RN=0 X=0 C=0 S=0
rnd() { ((SEED = (SEED * 1103515245 + 12345) & 0x7fffffff, RN = SEED >> 8)); }    # RN: 0 to 8388607
fxrnd() { ((FXSEED = (FXSEED * 1103515245 + 12345) & 0x7fffffff, FXR = FXSEED >> 8)); }

sincos() { # C, S: the cosine and sine of $1 degrees (x4096)
    local -i d=$1
    ((d %= 360, d < 0 && (d += 360)))
    if ((d <= 90)); then ((S = SIN[d], C = SIN[90 - d]))
    elif ((d <= 180)); then ((S = SIN[180 - d], C = -SIN[d - 90]))
    elif ((d <= 270)); then ((S = -SIN[d - 180], C = -SIN[270 - d]))
    else ((S = -SIN[360 - d], C = SIN[d - 270])); fi
}

isqrt() { # X: the square root of $1, rounded down
    local -i n=$1 x=1 y
    ((n > 0)) || { X=0; return; }
    while ((x * x < n)); do ((x <<= 1)); done
    while :; do ((y = (x + n / x) >> 1)); ((y >= x)) && break; x=y; done
    X=x
}

# ---- the table: the mask ----------------------------------------------------------------------------------
# MASK[y * TW + x]: the kind of the nearest wall where the ball's centre at dot (x, y) would touch it (0: free),
# MD its distance (Q), MNX, MNY the way out of it (x4096). SEGS, CIRS: the walls as drawn.
declare -ai MASK=() MD=() MNX=() MNY=()
declare -a SEGS=() CIRS=()

wall() { # wall X1 Y1 X2 Y2 KIND: a wall from a dot's centre to another's
    local -i ax=$1*Q+Q/2 ay=$2*Q+Q/2 bx=$3*Q+Q/2 by=$4*Q+Q/2 k=$5 dx dy ll x y x0 x1 y0 y1 px py t ex ey d2 i d
    SEGS+=("$*")
    ((dx = bx - ax, dy = by - ay, ll = dx * dx + dy * dy))
    ((x0 = ($1 < $3 ? $1 : $3) - 3, x1 = ($1 > $3 ? $1 : $3) + 3, y0 = ($2 < $4 ? $2 : $4) - 3, y1 = ($2 > $4 ? $2 : $4) + 3,
      x0 < 0 && (x0 = 0), y0 < 0 && (y0 = 0), x1 >= TW && (x1 = TW - 1), y1 >= TH && (y1 = TH - 1)))
    for ((y = y0; y <= y1; y++)); do
        for ((x = x0; x <= x1; x++)); do
            ((px = x * Q + Q / 2, py = y * Q + Q / 2,
              t = ll ? ((px - ax) * dx + (py - ay) * dy) * 4096 / ll : 0, t < 0 && (t = 0), t > 4096 && (t = 4096),
              ex = px - ax - dx * t / 4096, ey = py - ay - dy * t / 4096, d2 = ex * ex + ey * ey))
            ((d2 < DW * DW)) || continue
            isqrt $d2
            ((d = X, i = y * TW + x))
            ((MASK[i] && MD[i] <= d)) && continue
            if ((d < 16)); then                     # on the line itself: across it
                isqrt $ll
                ((MNX[i] = -dy * 4096 / X, MNY[i] = dx * 4096 / X))
            else
                ((MNX[i] = ex * 4096 / d, MNY[i] = ey * 4096 / d))
            fi
            ((MASK[i] = k, MD[i] = d))
        done
    done
}

circle() { # circle X Y R KIND: a round wall (a bumper), its centre a dot's centre, its radius in dots
    local -i cx=$1*Q+Q/2 cy=$2*Q+Q/2 r=$3*Q k=$4 x y px py ex ey d i
    CIRS+=("$*")
    for ((y = $2 - $3 - 3; y <= $2 + $3 + 3; y++)); do
        for ((x = $1 - $3 - 3; x <= $1 + $3 + 3; x++)); do
            ((px = x * Q + Q / 2 - cx, py = y * Q + Q / 2 - cy))
            isqrt $((px * px + py * py))
            ((d = X - r)); ((d < DW)) || continue
            ((i = y * TW + x))
            ((MASK[i] && MD[i] <= d)) && continue
            if ((X)); then ((MNX[i] = px * 4096 / X, MNY[i] = py * 4096 / X)); else ((MNX[i] = 0, MNY[i] = -4096)); fi
            ((MASK[i] = k, MD[i] = d))
        done
    done
}

table() { # the walls, the posts, the slingshots, the bumpers
    local -a w=(1 91  1 20  2 13  5 8  10 4  17 2  55 2  62 4  67 8  69 13  70 20  70 91)   # round the edge
    local -i i
    MASK=() MD=() MNX=() MNY=() SEGS=() CIRS=()
    for ((i = 0; i + 3 < ${#w[@]}; i += 2)); do wall ${w[i]} ${w[i + 1]} ${w[i + 2]} ${w[i + 3]} 1; done
    wall 63 16 63 91 1                              # the plunger's lane, its floor the plunger's tip
    wall 64 88 69 88 1
    wall 7 60 7 74 2; wall 7 74 17 80 5             # left: the post between the out- and the inlane, the guide
    wall 57 60 57 74 2; wall 57 74 47 80 5          # down to the flipper; right, the same
    wall 12 60 12 70 1; wall 12 70 17 74 1; wall 12 60 17 74 3     # the slingshots: their kickers face in
    wall 52 60 52 70 1; wall 52 70 47 74 1; wall 52 60 47 74 4
    for i in 22 30 38 46; do wall $i 6 $i 11 2; done # the top lanes' posts
    circle 24 26 4 11; circle 40 26 4 12; circle 32 37 4 13         # the pop bumpers
}
# the drop targets (when up: walls of kind 6, by themselves): X, Y1, Y2 in dots
declare -ai TGX=(4 4 4) TGY1=(34 41 48) TGY2=(38 45 52)

# ---- the game's state -------------------------------------------------------------------------------------
# The ball: its centre BX, BY and speed VX, VY (Q); BS: 0 none, 1 on the plunger, 2 in play, 3 in the kickout
# hole (BT frames left), 4 drained (BT frames to the next). The flippers: their lift FL (1/16 degree; 0 down),
# FW this frame's change, F0 at the frame's start. PULL: the plunger's frames pulled.
declare -i BX=0 BY=0 VX=0 VY=0 BS=0 BT=0 PULL=0 MODE=0 FRAMES=0 CP=0 TILTM=0 TILTED=0 MULT=1 BONUS=0 SPECIAL=0
declare -i INLANE=-1 SCOOL=0 TRESET=0 OVERT=0 BEST=0 DEMOSC=0 EXTRA=0 MSGT=0 DEEP=0 ESCAPED=0 STILL=0
declare -ai FL=(0 0) FW=(0 0) F0=(0 0) LANE=(0 0 0) TGT=(1 1 1) FLASH=() BCOOL=() PSC=(0 0) PBALL=(1 1)
declare -i HL=0 HR=0 HP=0
EV='' MSG1='' MSG2=''
# What only shows: sparks KX KY KVX KVY (Q), KL frames left, KI ink; the ball's trail TRX TRY (dots, the last
# frames'); a bumper's ring RING (frames, growing); a target sinking SINK; the walls lit WFLASH frames (WINK their
# ink: cyan, red after a tilt); the table shaken SHAKE frames; the plunger's snap PSNAP; the scores shown, rolling
# up (DSC); the ticker of the last points (TICK). Their own random numbers (fxrnd): the game's are not touched.
declare -ai KX=() KY=() KVX=() KVY=() KL=() KI=() TRX=() TRY=() RING=() SINK=(0 0 0) DSC=(0 0)
declare -i WFLASH=0 WINK=14 SHAKE=0 PSNAP=0 FXSEED=4242 FXR=0 BCOUNT=0 LBLINK=0
declare -a TICK=('' '')

ball_on_plunger() { ((BS = 1, BX = 66 * Q + Q / 2, BY = 86 * Q + Q / 2, VX = 0, VY = 0, PULL = 0)); }

new_ball() { # the table as at a ball's start, the ball on the plunger
    ((MULT = 1, BONUS = 0, SPECIAL = 0, TILTM = 0, TILTED = 0, INLANE = -1, TRESET = 0, BCOUNT = 0))
    ((WINK == 15)) && ((WFLASH = 0, WINK = 14))
    LANE=(0 0 0) TGT=(1 1 1) FL=(0 0) FW=(0 0)
    ball_on_plunger
}

new_game() { # $1: 1 a game, 0 the demo
    ((MODE = $1, CP = 0, DEMOSC = 0, EXTRA = 0))
    PSC=(0 0) PBALL=(1 1) DSC=(0 0) TICK=('' '')
    MSG1='' MSG2=''
    new_ball
}

points() { # points N: to the player (in the demo: the demo's)
    if ((MODE == 1)); then ((PSC[CP] += $1, PSC[CP] > BEST && (BEST = PSC[CP])))
    else ((DEMOSC += $1)); fi
    EV+=" +$1"
}
message() { MSG1=$1 MSG2=${2:-} MSGT=100; }

sparks() { # sparks X Y N INK SPEED LIFE: sparks flying out from X, Y (Q), upwards more than down
    local -i n=$3 i=0 a v
    for ((; n > 0; n--)); do
        while ((KL[i] + 0)); do ((i++)); done
        ((i >= 48)) && return
        fxrnd; ((a = 180 + FXR % 200 - 10))
        fxrnd; ((v = $5 / 2 + FXR % ($5 / 2 + 1)))
        sincos $a
        fxrnd; ((KX[i] = $1, KY[i] = $2, KVX[i] = v * C / 4096, KVY[i] = v * S / 4096, KL[i] = $6 / 2 + FXR % ($6 / 2 + 1),
                KI[i] = $4))
    done
}
tick() { [[ $MODE == 2 ]] && return; TICK[1]=${TICK[0]}; TICK[0]=$1; }   # tick TEXT: into the panel's ticker
fx() { # fx WHAT [ARG]: what an event shows
    case $1 in
        bumper) RING[$2]=8; sparks $BX $BY 8 16 420 14; tick "+100  BUMPER" ;;
        sling) sparks $BX $BY 5 16 300 10; tick "+10  SLINGSHOT" ;;
        target) SINK[$2]=8; sparks $((TGX[$2] * Q + Q)) $(((TGY1[$2] + TGY2[$2]) * Q / 2)) 6 16 260 12; tick "+500  TARGET" ;;
        targets) WFLASH=60 WINK=14; tick "+5000  ALL TARGETS" ;;
        lane) tick "+$2  LANE" ;;
        lanes) WFLASH=60 WINK=14 LBLINK=60; tick "+3000  ALL LANES" ;;
        hole) tick "+1000  HOLE" ;;
        eject) sparks $BX $BY 8 16 360 14 ;;
        extra) WFLASH=90 WINK=14; tick "EXTRA BALL" ;;
        nudge) SHAKE=8 ;;
        tilt) SHAKE=20 WFLASH=1000000 WINK=15 ;;
        drain) sparks $BX $((TH * Q - Q)) 12 17 380 20 ;;
        launch) PSNAP=4 ;;
        over) WFLASH=120 WINK=14 ;;
    esac
}

# ---- the ball -------------------------------------------------------------------------------------------
collide() { # the ball's centre in a wall's band (MASK): put out to its edge, the speed into the wall turned
    local -i x=BX y=BY i k nx ny vn e d
    if ((x < 0 || y < 0 || x >= TW * Q)); then
        ((x < 0 && (BX = Q, VX = VX < 0 ? -VX / 2 : VX), x >= TW * Q && (BX = TW * Q - Q, VX = VX > 0 ? -VX / 2 : VX),
          y < 0 && (BY = Q, VY = VY < 0 ? -VY / 2 : VY)))
        return
    fi
    ((y >= TH * Q)) && return
    ((i = (y >> 8) * TW + (x >> 8), k = MASK[i]))
    ((k)) || return
    ((nx = MNX[i], ny = MNY[i], d = MD[i] + ((x & 255) - 128) * nx / 4096 + ((y & 255) - 128) * ny / 4096))
    ((d < DW)) || return
    ((BX += (DW - d) * nx / 4096, BY += (DW - d) * ny / 4096, vn = (VX * nx + VY * ny) / 4096))
    ((vn < 0)) || return
    ((e = -vn < 40 ? 0 : REST[k]))                  # (pressed against it, it rolls)
    ((VX -= (1000 + e) * vn * nx / 4096000, VY -= (1000 + e) * vn * ny / 4096000))
    if ((k >= 11)); then                            # a pop bumper: a kick out (a little askew), 100
        rnd
        ((VX += KICKB * nx / 4096 + RN % 81 - 40, VY += KICKB * ny / 4096))
        if ((BCOOL[k] <= 0 && !TILTED)); then points 100; ((BCOOL[k] = 8, FLASH[k] = 6)); EV+=" bumper$((k - 10))"; fx bumper $k; fi
    elif ((k == 3 || k == 4)) && ((-vn > 64 && !TILTED)); then       # a slingshot, hit hard enough
        ((VX += KICKS * nx / 4096, VY += KICKS * ny / 4096, FLASH[k] = 5))
        points 10
        EV+=" sling$((k - 2))"
        fx sling
    fi
}

flip_hit() { # flip_hit F: the ball against flipper F (a line rotating round its pivot), turned and put out of it
    local -i f=$1 deg t cx cy ex ey d2 nx ny w vsx vsy rx ry vn e px=FPX[$1]*Q+Q/2 py=FPY[$1]*Q+Q/2
    ((deg = f ? 152 + FL[f] / 16 : 28 - FL[f] / 16))
    sincos $deg
    ((t = ((BX - px) * C + (BY - py) * S) / 4096, t < 0 && (t = 0), t > FLEN * Q && (t = FLEN * Q),
      cx = px + t * C / 4096, cy = py + t * S / 4096, ex = BX - cx, ey = BY - cy, d2 = ex * ex + ey * ey))
    ((d2 < DF * DF)) || return 1
    isqrt $d2
    if ((X < 16)); then ((nx = 0, ny = -4096)); else ((nx = ex * 4096 / X, ny = ey * 4096 / X)); fi
    # its turn this frame (1/4096 radian), the speed of its surface where the ball touches it
    ((w = (f ? FW[f] : -FW[f]) * 4468 / 1000, vsx = -w * t / 4096 * S / 4096, vsy = w * t / 4096 * C / 4096,
      rx = VX - vsx, ry = VY - vsy, vn = (rx * nx + ry * ny) / 4096))
    if ((vn < 0)); then
        ((e = -vn < 40 ? 0 : REST[6]))
        ((VX -= (1000 + e) * vn * nx / 4096000, VY -= (1000 + e) * vn * ny / 4096000))
    fi
    ((BX = cx + nx * DF / 4096, BY = cy + ny * DF / 4096))
    return 0
}

target_hit() { # the drop targets that are up, as walls; one hit goes down
    local -i j ax ay by t cy ex ey d2 nx ny vn
    for j in 0 1 2; do
        ((TGT[j])) || continue
        ((ax = TGX[j] * Q + Q / 2, ay = TGY1[j] * Q + Q / 2, by = TGY2[j] * Q + Q / 2,
          t = BY < ay ? ay : (BY > by ? by : BY), ex = BX - ax, ey = BY - t, d2 = ex * ex + ey * ey))
        ((d2 < DW * DW)) || continue
        isqrt $d2
        ((nx = X ? ex * 4096 / X : 4096, ny = X ? ey * 4096 / X : 0, vn = (VX * nx + VY * ny) / 4096))
        ((vn < 0)) || continue
        ((VX -= 1300 * vn * nx / 4096000, VY -= 1300 * vn * ny / 4096000))
        ((-vn > 48 && !TILTED)) && target_down $j
        return 0
    done
    return 1
}

target_down() {
    TGT[$1]=0
    points 500
    ((BONUS += 1000, BONUS > 40000 && (BONUS = 40000)))
    EV+=" target$(($1 + 1))"
    fx target $1
    if ((TGT[0] + TGT[1] + TGT[2] == 0)); then        # all three: 5000, the special lit, up again in a second
        points 5000
        ((TRESET = 50))
        fx targets
        if ((!SPECIAL)); then SPECIAL=1; message 'TARGETS DOWN' 'SPECIAL LIT'; else message 'TARGETS DOWN' '5000'; fi
    fi
}

move_ball() { # a frame of the ball in play: gravity, the walls, the flippers, the targets - in steps of a dot
    local -i n s ax ay f m g
    ((VY += G, VX > VMAX && (VX = VMAX), VX < -VMAX && (VX = -VMAX), VY > VMAX && (VY = VMAX), VY < -VMAX && (VY = -VMAX),
      ax = VX < 0 ? -VX : VX, ay = VY < 0 ? -VY : VY, n = (ax > ay ? ax : ay) / 200 + 1,
      BY > 66 * Q && (FW[0] || FW[1]) && n < 4 && (n = 4)))
    for ((s = 1; s <= n; s++)); do
        for f in 0 1; do ((FW[f] && (FL[f] = F0[f] + FW[f] * s / n))); done
        ((g = BX > 62 * Q && BY < 24 * Q ? ((BX - 63 * Q - Q / 2) * -2666 + (BY - 18 * Q - Q / 2) * -3110) / 4096 : -1))
        ((BX += VX / n, BY += VY / n))
        collide; collide                            # (twice: in a corner, two walls)
        ((g >= 0)) && gate $g
        if ((BY > 70 * Q && BY < 90 * Q)); then
            ((BX < 34 * Q)) && flip_hit 0
            ((BX > 30 * Q)) && flip_hit 1
        fi
        ((BX < 9 * Q && BY > 31 * Q && BY < 55 * Q)) && target_hit
    done
    ((m = (BY >> 8) * TW + (BX >> 8), BX >= 0 && BY >= 0 && BX < TW * Q && BY < TH * Q && MASK[m] && MD[m] < 256 && DEEP++))
    if ((VX * VX + VY * VY < 400)); then           # still too long (on a post's top, say): shaken free
        if ((++STILL > 100)); then rnd; ((VX += RN % 2 ? 80 : -80, STILL = 0)); EV+=' shaken'; fi
    else
        STILL=0
    fi
}

gate() { # the one-way gate over the plunger's lane, from (63, 18) up to (70, 12): out, but not back in from above
    local -i g vn
    ((BX > 63 * Q + Q / 2 && BX < 70 * Q + Q / 2)) || return
    ((g = ((BX - 63 * Q - Q / 2) * -2666 + (BY - 18 * Q - Q / 2) * -3110) / 4096))
    (($1 >= 0 && g < DW)) || return
    ((BX += (DW - g) * -2666 / 4096, BY += (DW - g) * -3110 / 4096, vn = (VX * -2666 + VY * -3110) / 4096))
    ((vn < 0)) && ((VX -= 1500 * vn * -2666 / 4096000, VY -= 1500 * vn * -3110 / 4096000))
}

zones() { # where the ball is: a top lane, the kickout hole, the plunger, the drain
    local -i l dx dy
    if ((BY > 5 * Q && BY < 12 * Q && BX > 22 * Q && BX < 46 * Q)); then
        ((l = (BX - 22 * Q) / (8 * Q)))
        if ((l != INLANE)); then
            INLANE=l
            if ((!TILTED)); then
                if ((LANE[l])); then points 100; fx lane 100; else points 300; LANE[l]=1; ((BONUS += 1000)); fx lane 300; fi
                EV+=" lane$((l + 1))"
                if ((LANE[0] && LANE[1] && LANE[2])); then
                    LANE=(0 0 0)
                    points 3000
                    fx lanes
                    if ((MULT < 5)); then ((MULT++)); message "BONUS x$MULT"; else message 'LANES' '3000'; fi
                fi
            fi
        fi
    elif ((BY > 13 * Q || BY < 4 * Q)); then
        INLANE=-1
    fi
    ((dx = BX - SAX * Q - Q / 2, dy = BY - SAY * Q - Q / 2))
    if ((SCOOL <= 0 && dx * dx + dy * dy < 640 * 640 && VX * VX + VY * VY < 768 * 768)); then
        ((BS = 3, BT = 50, BX = SAX * Q + Q / 2, BY = SAY * Q + Q / 2, VX = 0, VY = 0))
        EV+=' hole'
        if ((!TILTED)); then
            points 1000
            fx hole
            ((BONUS += 1000, BONUS > 40000 && (BONUS = 40000)))
            if ((SPECIAL)); then ((SPECIAL = 0, EXTRA++)); message 'EXTRA BALL'; EV+=' extra'; fx extra; fi
        fi
    fi
    ((BX > 63 * Q + Q / 2 && BY > 84 * Q && VY > -64 && VY < 64)) && { ball_on_plunger; EV+=' back'; }
    if ((BY >= TH * Q)); then drain; fi
    if ((BX < 0 || BY < -4 * Q || BX >= TW * Q)); then ((ESCAPED++)); ball_on_plunger; EV+=' escaped'; fi
}

drain() { # the ball gone: the bonus counted into the score, times the multiplier (none after a tilt)
    ((BS = 4, BT = 60, BCOUNT = TILTED ? 0 : BONUS))
    EV+=' drain'
    fx drain
    if ((TILTED)); then message 'TILT'
    elif ((MULT > 1)); then message "BONUS $BONUS x$MULT" "$((BONUS * MULT))"
    else message "BONUS $BONUS"; fi
}
count_bonus() { # a frame of the bonus counted: 1000 (times the multiplier) every third frame; 0 while there is more
    local -i b
    ((BCOUNT > 0)) || return 0
    ((FRAMES % 3)) && return 1
    ((b = BCOUNT < 1000 ? BCOUNT : 1000, BCOUNT -= b, BONUS -= b))
    points $((b * MULT))
    ((BCOUNT > 0)) && return 1
    return 0
}

next_ball() { # after a drain: the same player again for an extra ball, else the next; the game over after all
    if ((EXTRA)); then ((EXTRA--)); message 'SHOOT AGAIN'; new_ball; return; fi
    ((PBALL[CP]++))
    ((MODE == 1 && PLAYERS == 2)) && ((CP = 1 - CP))
    if ((PBALL[CP] > BALLS)); then
        if ((MODE == 1)); then
            ((MODE = 2, OVERT = 150, BS = 0, PSC[0] > BEST && (BEST = PSC[0]), PSC[1] > BEST && (BEST = PSC[1])))
            message 'GAME OVER'; EV+=' over'; fx over
        else new_game 0; fi
        return
    fi
    ((MODE == 1 && PLAYERS == 2)) && message "PLAYER $((CP + 1))"
    new_ball
}

flippers() { # the flippers' lift this frame, as the keys hold them (none after a tilt)
    local -i f h
    for f in 0 1; do
        ((h = f ? HR : HL, h = h && !TILTED && BS != 4, F0[f] = FL[f]))
        if ((h)); then ((FW[f] = FL[f] + FUP > FMAX ? FMAX - FL[f] : FUP))
        else ((FW[f] = FL[f] - FDOWN < 0 ? -FL[f] : -FDOWN)); fi
    done
}

nudge() { # the table bumped: the ball kicked a little; too often, TILT
    ((BS == 2 && !TILTED)) || return 0
    rnd
    ((VY -= 150, VX += RN % 161 - 80, TILTM += 35))
    EV+=' nudge'
    fx nudge
    if ((TILTM >= 80)); then ((TILTED = 1)); message 'T I L T'; EV+=' tilt'; fx tilt
    elif ((TILTM >= 50)); then message 'DANGER'; fi
}

lanes_turn() { # a flipper's key: the top lanes' lights moved round, left or right
    local -i a=${LANE[0]} b=${LANE[1]} c=${LANE[2]}
    ((BS == 1 || BS == 2)) || return 0
    if (($1 < 0)); then LANE=($b $c $a); else LANE=($c $a $b); fi
}

effects() { # a frame of what only shows: sparks fly and fade, rings grow, flashes and shakes run down
    local -i k
    for k in ${!KL[@]}; do ((KL[k])) && ((KX[k] += KVX[k], KY[k] += KVY[k], KVY[k] += 6, KL[k]--)); done
    for k in ${!RING[@]}; do ((RING[k] > 0 && RING[k]--)); done
    for k in 0 1 2; do ((SINK[k] > 0 && SINK[k]--)); done
    ((WFLASH > 0 && WFLASH--, SHAKE > 0 && SHAKE--, PSNAP > 0 && PSNAP--, LBLINK > 0 && LBLINK--))
    ((TILTED || WINK != 15)) || WFLASH=0
    for k in 0 1; do                                # the scores shown roll up to the scores
        ((DSC[k] < PSC[k] && (DSC[k] += (PSC[k] - DSC[k]) / 5 > 10 ? (PSC[k] - DSC[k]) / 5 : (PSC[k] - DSC[k] < 10 ? PSC[k] - DSC[k] : 10)),
          DSC[k] > PSC[k] && (DSC[k] = PSC[k])))
    done
    if ((BS == 2 || BS == 3)); then                 # the ball's trail: where it was the last three frames
        TRX=("$((BX >> 8))" "${TRX[@]:0:3}") TRY=("$((BY >> 8))" "${TRY[@]:0:3}")
    else
        TRX=() TRY=()
    fi
}

step() { # a frame of the table
    local -i k
    ((FRAMES++))
    for k in ${!FLASH[@]}; do ((FLASH[k] > 0 && FLASH[k]--)); done
    effects
    for k in ${!BCOOL[@]}; do ((BCOOL[k] > 0 && BCOOL[k]--)); done
    ((TILTM > 0 && TILTM--, SCOOL > 0 && SCOOL--, MSGT > 0 && --MSGT == 0 && MODE != 2)) && MSG1='' MSG2=''
    if ((TRESET > 0 && --TRESET == 0)); then TGT=(1 1 1); fi
    ((MODE == 0)) && ai
    flippers
    case $BS in
        1) if ((HP)); then ((PULL < PMAX && PULL++))
           elif ((PULL > 0)); then
               ((BS = 2, VY = -(LMIN + (LMAX - LMIN) * PULL / PMAX), VX = 0, PULL = 0))
               EV+=' launch'; fx launch
           fi ;;
        2) move_ball; zones ;;
        3) ((--BT <= 0)) && { ((BS = 2, BX -= 3 * Q, VX = -560, VY = -120, SCOOL = 30)); fx eject; } ;;
        4) count_bonus && ((--BT <= 0)) && next_ball ;;
    esac
    for k in 0 1; do ((FW[k] && BS != 2)) && ((FL[k] = F0[k] + FW[k])); done
    ((MODE == 2 && OVERT > 0 && --OVERT == 0)) && { new_game 0; message 'GAME OVER'; MSGT=250; }
    return 0
}

# ---- the demo: the computer at the flippers ------------------------------------------------------------------
declare -i AIT0=0 AIT1=0 AIPULL=0
ai() { # flip when the ball comes down over a flipper's outer two thirds; the plunger pulled 30-50 frames
    local -i f px py lo hi
    HL=0 HR=0 HP=0
    if ((BS == 1)); then
        ((AIPULL == 0)) && { rnd; AIPULL=$((30 + RN % 21)); }
        ((PULL < AIPULL)) && HP=1 || AIPULL=0
        return
    fi
    for f in 0 1; do
        ((px = FPX[f] * Q, py = FPY[f] * Q))
        if ((f == 0)); then ((lo = px + 4 * Q, hi = px + 13 * Q)); else ((lo = px - 13 * Q, hi = px - 4 * Q)); fi
        if ((BS == 2 && BX > lo && BX < hi && BY > py - 7 * Q && BY < py + 4 * Q && VY > -100)); then
            rnd
            ((RN % 4)) && { ((f)) && AIT1=8 || AIT0=8; }
        fi
    done
    ((AIT0 > 0 && (HL = 1, AIT0--), AIT1 > 0 && (HR = 1, AIT1--)))
}

# ---- the display: braille cells; CUR and INK this frame's, SHOWN what the terminal has ---------------------
declare -ai CUR=() INK=() SHOWN=() DOT=(1 8 2 16 4 32 64 128)
declare -a BR=() SG=()
declare -A EXPR=()
declare -i ROWS=24 COLS=80 Z=1 OR=0 OC=0 PC=40 K=0
# inks: 1 walls, 2 posts, 3 slingshots, 4 bumpers, 5 targets, 6 lamps, 7 the hole, 8 the plunger, 9 flippers,
# 10 a slingshot lit, 11 a bumper lit, 12 a lamp lit, 13 the ball's trail, 14 the walls lit, 15 the walls after a
# tilt, 16 sparks, 17 the drain's sparks, 18 a bumper's ring, 20 the ball
SGC=('' '0;36' '0;37' '0;35' '0;33' '0;32' '0;2;33' '0;34' '0;37' '0;1;91' '0;1;95' '0;1;93' '0;1;93' '0;2;37'
     '0;1;96' '0;1;91' '0;1;93' '0;1;91' '0;93' '' '0;1;97')
BASE='' BASEINK='' BASEINK14='' BASEINK15=''
init_braille() { # BR[v]: the braille character of dots v, as UTF-8 bytes (U+2800 + v)
    local -i v
    for ((v = 1; v < 256; v++)); do
        printf -v 'BR[v]' "\\xe2\\x$(printf %x $((0xa0 + (v >> 6))))\\x$(printf %x $((0x80 + (v & 63))))"
    done
    BR[0]=' '
    for v in ${!SGC[@]}; do SG[v]=$'\e['"${SGC[v]}m"; done
}

layout() { # the table at the left of the middle under the top line, the panel beside it; dots doubled if room
    local sz
    sz=$(stty size 2>/dev/null)
    [[ $sz =~ ^([0-9]+)\ ([0-9]+)$ ]] && ROWS=${BASH_REMATCH[1]} COLS=${BASH_REMATCH[2]}
    ((ROWS > 0 && COLS > 0)) || { ROWS=24 COLS=80; }
    ((Z = COLS >= 116 && ROWS >= 47 ? 2 : 1))
    ((OR = (ROWS - 1 - Z * TH / 4) / 2, OC = (COLS - Z * TW / 2 - 43) / 2, OR < 0 && (OR = 0), OC < 0 && (OC = 0),
      PC = OC + Z * TW / 2 + 4))
    EXPR=()
    base
}

plot() { # plot X Y INK: a dot of the table, if it is on it
    local -i x=$1 y=$2 c
    ((x < 0 || x >= TW || y < 0 || y >= TH)) && return
    if ((Z == 1)); then
        ((c = (OR + (y >> 2)) * COLS + OC + (x >> 1), CUR[c] |= DOT[(y & 3) * 2 + (x & 1)]))
    else
        ((c = (OR + (y >> 1)) * COLS + OC + x, CUR[c] |= (y & 1) ? 228 : 27))
    fi
    (($3 > INK[c])) && INK[c]=$3
}
line() { # line X1 Y1 X2 Y2 INK: dots from one to the other
    local -i n i dx=$3-$1 dy=$4-$2
    ((n = (dx < 0 ? -dx : dx) > (dy < 0 ? -dy : dy) ? (dx < 0 ? -dx : dx) : (dy < 0 ? -dy : dy)))
    ((n)) || { plot $1 $2 $5; return; }
    for ((i = 0; i <= n; i++)); do
        plot $(($1 + (2 * dx * i + (dx < 0 ? -n : n)) / (2 * n))) $(($2 + (2 * dy * i + (dy < 0 ? -n : n)) / (2 * n))) $5
    done
}
ring() { # ring X Y R INK: a circle's dots
    local -i a x y
    for ((a = 0; a < 360; a += 10)); do
        sincos $a
        plot $(($1 + ($3 * C + (C < 0 ? -2048 : 2048)) / 4096)) $(($2 + ($3 * S + (S < 0 ? -2048 : 2048)) / 4096)) $4
    done
}

base() { # the table's walls, posts, slingshots and bumpers: drawn once (BASE, BASEINK)
    local s i
    local -a w
    CUR=() INK=()
    for s in "${SEGS[@]}"; do
        w=($s)
        case ${w[4]} in 1|5) i=1 ;; 2) i=2 ;; *) i=3 ;; esac
        line ${w[0]} ${w[1]} ${w[2]} ${w[3]} $i
    done
    for s in "${CIRS[@]}"; do                       # the bumpers: a ring, a cap in the middle
        w=($s)
        ring ${w[0]} ${w[1]} ${w[2]} 4
        for i in -1 0 1; do plot $((w[0] + i)) ${w[1]} 4; plot ${w[0]} $((w[1] + i)) 4; done
    done
    line 63 18 70 12 2                              # the one-way gate
    plot $((SAX - 2)) $((SAY - 1)) 7; plot $((SAX - 2)) $SAY 7; plot $((SAX - 1)) $((SAY + 1)) 7
    plot $SAX $((SAY + 1)) 7; plot $((SAX + 1)) $((SAY + 1)) 7; plot $((SAX + 2)) $SAY 7; plot $((SAX + 2)) $((SAY - 1)) 7
    BASE='' BASEINK='' BASEINK14='' BASEINK15=''
    for i in ${!CUR[@]}; do
        BASE+=" [$i]=${CUR[i]}" BASEINK+=" [$i]=${INK[i]}"
        if ((INK[i] == 1)); then BASEINK14+=" [$i]=14" BASEINK15+=" [$i]=15"; else BASEINK14+=" [$i]=${INK[i]}" BASEINK15+=" [$i]=${INK[i]}"; fi
    done
}

dots_expr() { # dots_expr KEY "X Y ...": EXPR[KEY], the arithmetic that draws those dots (ink K)
    local -a d=($2)
    local -A bits=()
    local -i i x y c
    local out=''
    for ((i = 0; i < ${#d[@]}; i += 2)); do
        ((x = d[i], y = d[i + 1]))
        ((x < 0 || x >= TW || y < 0 || y >= TH)) && continue
        if ((Z == 1)); then
            ((c = (OR + (y >> 2)) * COLS + OC + (x >> 1)))
            bits[$c]=$((${bits[$c]:-0} | DOT[(y & 3) * 2 + (x & 1)]))
        else
            ((c = (OR + (y >> 1)) * COLS + OC + x))
            bits[$c]=$((${bits[$c]:-0} | ((y & 1) ? 228 : 27)))
        fi
    done
    for c in "${!bits[@]}"; do out+=",CUR[$c]|=${bits[$c]},INK[$c]<K&&(INK[$c]=K)"; done
    EXPR[$1]=${out#,}
    [[ -n ${EXPR[$1]} ]] || EXPR[$1]='0'
}
draw() { # draw KEY INK: what dots_expr made for KEY
    K=$2
    ((${EXPR[$1]}))
}

flipper_dots() { # flipper_dots F DEG: EXPR["f F DEG"], its dots - thicker at the pivot
    local -i f=$1 x y t ex ey d2 w px=FPX[$1]*Q+Q/2 py=FPY[$1]*Q+Q/2
    local d=''
    sincos $2
    for ((y = FPY[f] - 13; y <= FPY[f] + 13; y++)); do
        for ((x = FPX[f] - 13; x <= FPX[f] + 13; x++)); do
            ((t = ((x * Q + Q / 2 - px) * C + (y * Q + Q / 2 - py) * S) / 4096))
            ((t < -Q / 2 || t > FLEN * Q)) && continue
            ((t < 0 && (t = 0), ex = x * Q + Q / 2 - px - t * C / 4096, ey = y * Q + Q / 2 - py - t * S / 4096,
              d2 = ex * ex + ey * ey, w = 330 - 200 * t / (FLEN * Q)))
            ((d2 < w * w)) && d+=" $x $y"
        done
    done
    dots_expr "f $1 $2" "$d"
}

ball_dots() { # EXPR["ball P"]: the ball's 3x3 dots at a cell's phase P (b: its top left's cell)
    local -i p=$1 px py x y c
    local -A bits=()
    local out=''
    if ((Z == 1)); then ((py = p >> 1, px = p & 1)); else ((py = p, px = 0)); fi
    for ((y = 0; y < 3; y++)); do
        for ((x = 0; x < 3; x++)); do
            if ((Z == 1)); then
                ((c = ((py + y) >> 2) * COLS + ((px + x) >> 1)))
                bits[$c]=$((${bits[$c]:-0} | DOT[((py + y) & 3) * 2 + ((px + x) & 1)]))
            else
                ((c = ((py + y) >> 1) * COLS + x))
                bits[$c]=$((${bits[$c]:-0} | (((py + y) & 1) ? 228 : 27)))
            fi
        done
    done
    for c in "${!bits[@]}"; do out+=",CUR[b+$c]|=${bits[$c]},INK[b+$c]<K&&(INK[b+$c]=K)"; done
    EXPR[ball $1]=${out#,}
}

picture() { # this frame's dots: the table, then what moves and what lights
    local -i i x y b p d j k
    local key
    eval "CUR=($BASE)"
    if ((WFLASH > 0 && (WFLASH / 6) % 2 == 0)); then  # the walls lit, blinking
        if ((WINK == 15)); then eval "INK=($BASEINK15)"; else eval "INK=($BASEINK14)"; fi
    else
        eval "INK=($BASEINK)"
    fi
    for k in 11 12 13; do                               # a bumper lit as it kicks
        ((FLASH[k] > 0)) || continue
        key="b $k"; [[ -n ${EXPR[$key]:-} ]] || { local -a c=(${CIRS[k - 11]}); bump_dots "$key" ${c[0]} ${c[1]} ${c[2]}; }
        draw "$key" 11
    done
    for k in 11 12 13; do                               # its ring, growing out from it
        ((RING[k] > 0)) || continue
        ((d = 5 + (8 - RING[k]) / 2))
        key="r $k $d"; [[ -n ${EXPR[$key]:-} ]] || { local -a c=(${CIRS[k - 11]}); ring_dots "$key" ${c[0]} ${c[1]} $d; }
        draw "$key" 18
    done
    for k in 3 4; do                                    # a slingshot lit
        ((FLASH[k] > 0)) || continue
        key="s $k"; [[ -n ${EXPR[$key]:-} ]] || sling_dots $k
        draw "$key" 10
    done
    for j in 0 1 2; do                                  # the drop targets up; the top lanes' lamps
        if ((TGT[j])); then key="t $j"; [[ -n ${EXPR[$key]:-} ]] || dots_expr "$key" "$(tdots $j)"; draw "$key" 5
        elif ((SINK[j] > 0)); then                      # going down, lit
            key="t $j ${SINK[j]}"; [[ -n ${EXPR[$key]:-} ]] || dots_expr "$key" "$(tdots $j ${SINK[j]})"; draw "$key" 12
        fi
        key="l $j"; [[ -n ${EXPR[$key]:-} ]] || dots_expr "$key" "$((25 + 8 * j)) 13 $((26 + 8 * j)) 13 $((27 + 8 * j)) 13"
        if ((LBLINK > 0)); then (((LBLINK / 4) % 2)) && draw "$key" 12 || draw "$key" 6
        elif ((LANE[j] && !TILTED)); then draw "$key" 12; else draw "$key" 6; fi
    done
    key='sp'; [[ -n ${EXPR[$key]:-} ]] || dots_expr sp "$((SAX - 1)) $((SAY + 3)) $SAX $((SAY + 3)) $((SAX + 1)) $((SAY + 3))"
    if ((SPECIAL && FRAMES % 30 < 15 || BS == 3 && FRAMES % 6 < 3)); then draw sp 12; else draw sp 6; fi
    key='sa'; [[ -n ${EXPR[$key]:-} ]] || dots_expr sa "31 89 32 89 33 89 32 90"   # the shoot-again lamp
    if ((EXTRA && FRAMES % 20 < 10)); then draw sa 12; else draw sa 6; fi
    ((p = PSNAP > 0 ? -1 : PULL * 4 / PMAX))         # the plunger, pulled down (snapped up as it shoots)
    key="p $p"; [[ -n ${EXPR[$key]:-} ]] || dots_expr "$key" "65 $((88 + p)) 66 $((88 + p)) 67 $((88 + p)) 68 $((88 + p)) 66 $((89 + p)) 67 $((89 + p))"
    draw "$key" 8
    for i in 0 1; do                                    # the flippers
        ((d = i ? 152 + FL[i] / 16 : 28 - FL[i] / 16))
        key="f $i $d"; [[ -n ${EXPR[$key]:-} ]] || flipper_dots $i $d
        draw "$key" 9
    done
    for i in ${!KL[@]}; do ((KL[i])) && plot $((KX[i] >> 8)) $((KY[i] >> 8)) ${KI[i]}; done      # sparks
    for ((i = 1; i < ${#TRX[@]}; i++)); do                # the trail, where the ball has moved far enough
        ((x = TRX[i] - (BX >> 8), y = TRY[i] - (BY >> 8), x * x + y * y >= 4)) && plot ${TRX[i]} ${TRY[i]} 13
    done
    if ((BS == 1 || BS == 2 || BS == 3)); then          # the ball
        ((x = (BX >> 8) - 1, y = (BY >> 8) - 1))
        if ((x >= 0 && y >= 0 && x + 3 <= TW && y + 3 <= TH)); then
            if ((Z == 1)); then ((p = (y & 3) * 2 + (x & 1), b = (OR + (y >> 2)) * COLS + OC + (x >> 1)))
            else ((p = y & 1, b = (OR + (y >> 1)) * COLS + OC + x)); fi
            [[ -n ${EXPR[ball $p]:-} ]] || ball_dots $p
            K=20; ((${EXPR[ball $p]}))
        fi
    fi
}
tdots() { # tdots J [SINK]: a drop target's dots (sinking: its lower part, less of it as SINK runs down)
    local -i y y0=TGY1[$1]
    local d=''
    (($# > 1)) && ((y0 = TGY2[$1] - (TGY2[$1] - TGY1[$1]) * $2 / 8))
    for ((y = y0; y <= TGY2[$1]; y++)); do d+=" ${TGX[$1]} $y $((TGX[$1] + 1)) $y"; done
    echo "$d"
}
ring_dots() { # ring_dots KEY X Y R: a circle's dots
    local -i a
    local d=''
    for ((a = 0; a < 360; a += 8)); do
        sincos $a
        d+=" $(($2 + ($4 * C + (C < 0 ? -2048 : 2048)) / 4096)) $(($3 + ($4 * S + (S < 0 ? -2048 : 2048)) / 4096))"
    done
    dots_expr "$1" "$d"
}
bump_dots() { # bump_dots KEY X Y R: a bumper lit - filled
    local -i x y r=$4
    local d=''
    for ((y = $3 - r; y <= $3 + r; y++)); do
        for ((x = $2 - r; x <= $2 + r; x++)); do (((x - $2) ** 2 + (y - $3) ** 2 <= r * r)) && d+=" $x $y"; done
    done
    dots_expr "$1" "$d"
}
sling_dots() { # sling_dots K: a slingshot's kicker face, thick
    local -i i a=12 m=1
    local d=''
    (($1 == 4)) && ((a = 52, m = -1))
    for ((i = 0; i <= 14; i++)); do d+=" $((a + m * (5 * i + 7) / 14)) $((60 + i)) $((a + m * (5 * i + 7) / 14 - m)) $((60 + i))"; done
    dots_expr "s $1" "$d"
}

declare -i OFFC=0 SHOWNOFF=0
render() { # the cells that changed, to the terminal (the table a column to the right while it shakes); the panel
    local out='' c blank
    local -i v last=-2 sg=-1 r
    ((OFFC = SHAKE > 0 && (SHAKE >> 1) % 2 ? 1 : 0))
    if ((OFFC != SHOWNOFF)); then                    # shaken (or back): the table's place cleared, all of it again
        printf -v blank '%*s' $((Z * TW / 2 + 2)) ''
        for ((r = 0; r < Z * TH / 4; r++)); do out+=$'\e['"$((r + 2 + OR));$((OC + 1))H$blank"; done
        SHOWN=() SHOWNOFF=OFFC
    fi
    for c in ${!CUR[@]} ${!SHOWN[@]}; do
        ((v = ${CUR[c]:-0}, v && (v |= INK[c] << 8), v == ${SHOWN[c]:--1})) && continue
        if ((v)); then SHOWN[c]=v; else unset 'SHOWN[c]'; fi
        ((c == last + 1 && c % COLS)) || out+=$'\e['"$((c / COLS + 2));$((c % COLS + 1 + OFFC))H"
        ((v >> 8 == sg)) || { out+=${SG[v >> 8]:-$'\e[0m'}; ((sg = v >> 8)); }
        out+=${BR[v & 255]}
        last=c
    done
    [[ -n $out ]] && printf '%s\e[0m' "$out"
    panel
}

declare -a PSHOWN=()
pline() { # pline ROW TEXT [SGR]: a line of the panel, if it changed
    local s=$'\e['"${3:-0}m$2"
    [[ ${PSHOWN[$1]-} == "$s" ]] && return
    PSHOWN[$1]=$s
    printf '\e[%d;%dH\e[0m%-40s\e[%d;%dH%s\e[0m' $(($1 + 2 + OR)) $PC '' $(($1 + 2 + OR)) $PC "$s"
}
TOPSHOWN=''
panel() { # the top line: the name and the best; beside the table: scores, ball, bonus, lamps, messages, keys
    local s m='' l
    local -i i
    s=' T I L T'
    ((STATS)) && s=" F$FRAMES B$BS X$((BX >> 8)) Y$((BY >> 8)) VX$VX VY$VY L${FL[0]} R${FL[1]} H$HL$HR$HP P$PULL D$DEEP"
    if [[ $s != "$TOPSHOWN" ]]; then TOPSHOWN=$s; printf '\e[1;1H\e[2K\e[7m%s\e[K\e[0m' "${s:0:COLS}"; fi
    if ((MODE == 0)); then
        pline 0 'A PINBALL TABLE' '1;93'
        pline 1 "the demo  $DEMOSC"
        pline 3 'Space - play' 1
    elif ((PLAYERS == 1)); then
        pline 0 "SCORE  ${DSC[0]}" 1
        pline 1 ''
        if ((MODE == 1)); then pline 3 "BALL $((PBALL[0] > BALLS ? BALLS : PBALL[0])) OF $BALLS"; else pline 3 'Space - again' 1; fi
    else
        for i in 0 1; do
            if ((CP == i && MODE == 1)); then pline $i "> PLAYER $((i + 1))   ${DSC[i]}" 1; else pline $i "  PLAYER $((i + 1))   ${DSC[i]}"; fi
        done
        if ((MODE == 1)); then pline 3 "BALL $((PBALL[CP] > BALLS ? BALLS : PBALL[CP])) OF $BALLS"; else pline 3 'Space - again' 1; fi
    fi
    for ((i = 1; i <= 5; i++)); do ((i == MULT)) && m+=$'\e[1;93m'"x$i"$'\e[0m ' || m+="x$i "; done
    pline 4 "BEST   $BEST"
    pline 5 "BONUS $BONUS"
    pline 6 "$m"
    l="LANES   "; for i in 0 1 2; do ((LANE[i])) && l+='* ' || l+='. '; done
    l+="  TARGETS "; for i in 0 1 2; do ((TGT[i])) && l+='| ' || l+='_ '; done
    pline 7 "$l"
    ((SPECIAL)) && pline 8 'SPECIAL LIT AT THE HOLE' '1;94' || pline 8 ''
    if ((MSGT > 0 && MSGT % 20 >= 16)); then pline 10 "$MSG1" '1;93'; else pline 10 "$MSG1" '1;97'; fi   # (a glint)
    pline 11 "$MSG2" '1;97'
    pline 12 "${TICK[0]}" '0;93'
    pline 13 "${TICK[1]}" 2
    pline 14 "$KEYS1" 2
    pline 15 "$KEYS2" 2
    pline 16 "$KEYS3" 2
    pline 17 "$KEYS4" 2
    pline 18 "$KEYS5" 2
}
KEYS1=$'Z or \xe2\x86\x90   left flipper'
KEYS2=$'/ or \xe2\x86\x92   right flipper'
KEYS3=$'\xe2\x86\x91        both'
KEYS4=$'Space or \xe2\x86\x93   the plunger: hold'
KEYS5='N  nudge   P  stop   Esc  the end'
redraw() { SHOWN=() PSHOWN=() TOPSHOWN=''; printf '\e[0m\e[H\e[2J'; }

# ---- the keys -------------------------------------------------------------------------------------------
# With the kitty keyboard protocol a key is held from its press to its release; without it (-g, or a terminal
# without the protocol) for HOLD frames after the last press or repeat the terminal sent.
declare -A KEYS=([z]=left [left]=left [a]=left [/]=right [right]=right [l]=right [up]=both [space]=plunger
                 [down]=plunger [enter]=plunger [n]=nudge)
declare -A DOWN=() TAPPED=() LASTK=()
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
    local k=$1 a
    [[ $k == ' ' ]] && k=space
    [[ $k == space || $k == enter || $k == down ]] && (($2 == 1)) && GO=1
    a=${KEYS[$k]:-}
    if [[ -n $a ]]; then
        if [[ $a == nudge ]]; then (($2 == 1)) && NUDGE=1; return; fi
        if (($2 == 1)) && ((MODE == 1)); then
            [[ $a == left ]] && lanes_turn -1
            [[ $a == right ]] && lanes_turn 1
        fi
        if ((KITTY)); then
            if (($2 == 3)); then unset "DOWN[$a]"; else DOWN[$a]=1 TAPPED[$a]=1; fi
        elif (($2 != 3)); then
            LASTK[$a]=$FRAMES
        fi
        return
    fi
    case $k in
        p) (($2 == 1)) && PAUSED=1 GO=1 ;;
        esc) (($2 == 1)) && QUIT=1 ;;
    esac
}
declare -i NUDGE=0
held() { # held ACTION: 0 if its key is held
    if ((KITTY)); then [[ -n ${DOWN[$1]:-}${TAPPED[$1]:-} ]]
    else [[ -n ${LASTK[$1]:-} ]] && ((FRAMES - LASTK[$1] < HOLD)); fi
}
take_keys() { # HL, HR, HP: the flippers' and the plunger's keys held this frame
    HL=0 HR=0 HP=0
    { held left || held both; } && HL=1
    { held right || held both; } && HR=1
    held plunger && HP=1
    TAPPED=()
}
arrow() { case $1 in A) key_event up $2 ;; B) key_event down $2 ;; C) key_event right $2 ;; D) key_event left $2 ;; esac; }
read_keys() { # all the keys there are
    local k seq
    local -i code kind
    while key_there; do
        IFS= read -rsn1 -d '' k || { QUIT=1; return; }
        if [[ $k == $'\e' ]]; then
            if ! key_within_us 20000; then key_event esc 1; continue; fi
            IFS= read -rsn1 -d '' k || { QUIT=1; return; }
            if [[ $k == O ]]; then
                key_within_us 20000 && IFS= read -rsn1 -d '' k && arrow "$k" 1
                continue
            fi
            if [[ $k != '[' ]]; then key_event esc 1; continue; fi
            seq=''
            while key_within_us 20000 && IFS= read -rsn1 -d '' k; do seq+=$k; [[ $k == [A-Za-z~] ]] && break; done
            if [[ $seq =~ ^([0-9]*)(;([0-9]*)(:([0-9]+))?)?([ABCD])$ ]]; then
                arrow "${BASH_REMATCH[6]}" "${BASH_REMATCH[5]:-1}"
                continue
            fi
            [[ $seq == *u ]] || continue
            seq=${seq%u}
            [[ $seq =~ ^([0-9]+)(:[0-9]*)*(;([0-9]+)?(:([0-9]+))?)? ]] || continue
            code=${BASH_REMATCH[1]} kind=${BASH_REMATCH[6]:-1}
            if ((code == 27)); then key_event esc $kind
            elif ((code == 13)); then key_event enter $kind
            elif ((code == 99 && ${BASH_REMATCH[4]:-1} == 5)); then QUIT=1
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
clear_keys() { DOWN=() TAPPED=() LASTK=(); NUDGE=0 PAUSED=0 GO=0; }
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

terminal_on() { stty -echo -icanon -iexten; printf '\e[?1049h\e[?25l'; ((KITTY)) && printf '\e[>11u'; }
terminal_off() { ((KITTY)) && printf '\e[<u'; printf '\e[0m\e[?25h\e[?1049l'; stty $stty_g 2>/dev/null; }
at_exit() {
    terminal_off
    ((TEST)) || save_best
    ((STATS && NF)) && echo "frames $NF, bash's own time $((BUSY / NF)) us a frame"
    return 0
}
on_suspend() { terminal_off; trap - TSTP; kill -TSTP $$; }
on_resume() { local IFS=$' \t\n'; terminal_on; redraw; trap on_suspend TSTP; now_us; NEXTF=NOW; }
declare -i RESIZED=0 NEXTF=0 T0=0 BUSY=0 NF=0 STATS=${TILT_STATS:-0}
stty_g=''

play() {
    local -i behind
    init_braille
    load_best
    table
    layout
    redraw
    new_game 0
    now_us; NEXTF=NOW
    while ((!QUIT)); do
        if ((RESIZED)); then RESIZED=0; layout; redraw; fi
        read_keys
        if ((PAUSED)); then
            if ((MODE == 1)); then
                pline 10 'stopped - P goes on' '1;97'; pline 11 ''
                wait_go; PSHOWN=(); now_us; NEXTF=NOW; continue
            fi
            PAUSED=0
        fi
        if ((MODE != 1 && GO)); then save_best; clear_keys; new_game 1; fi
        GO=0
        ((STATS)) && now_us && ((T0 = NOW))
        if ((MODE != 0)); then take_keys; ((NUDGE && MODE == 1)) && nudge; fi
        NUDGE=0
        EV=''
        step
        ((MODE == 2 && OVERT == 149)) && save_best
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
# TILT_TEST=1: the table on a script, a line a command: "seed N", "players N", "balls N", "new" (a game: ball 1
# on the plunger), "demo" (the demo: the computer at the flippers), "ball X Y VX VY" (in play there: X Y in
# hundredths of a dot, VX VY in Q a frame), "set NAME VALUE", "turn -1|1" (a flipper's key pressed: the
# lanes' lights moved round), "f N KEYS" (N frames; KEYS held: l r the
# flippers, p the plunger; n a nudge pressed in the first), "mask X Y" (prints "M kind distance nx ny"). After
# each frame: "F frame mode player ballno bs score | x y vx vy | fl fr pull | mult bonus lanes targets special
# tilted extra | deep escaped | events", x y in hundredths of a dot.
test_state() {
    echo "F $FRAMES $MODE $CP ${PBALL[CP]} $BS $((MODE == 0 ? DEMOSC : PSC[CP])) | $((BX * 100 / Q)) $((BY * 100 / Q)) $VX $VY |" \
        "${FL[0]} ${FL[1]} $PULL | $MULT $BONUS ${LANE[0]}${LANE[1]}${LANE[2]} ${TGT[0]}${TGT[1]}${TGT[2]} $SPECIAL $TILTED $EXTRA |" \
        "$DEEP $ESCAPED |$EV"
}
test_main() {
    local l keys
    local -i n i
    table
    while IFS= read -r l; do
        set -- $l
        case ${1:-} in
            seed) SEED=$2 ;;
            players) PLAYERS=$2 ;;
            balls) BALLS=$2 ;;
            new) new_game 1 ;;
            demo) new_game 0 ;;
            ball) ((BS = 2, BX = $2 * Q / 100, BY = $3 * Q / 100, VX = $4, VY = $5)) ;;
            set) printf -v "$2" '%d' "$3" ;;
            turn) lanes_turn $2 ;;
            mask) i=$(($3 * TW + $2)); echo "M ${MASK[i]:-0} ${MD[i]:-0} ${MNX[i]:-0} ${MNY[i]:-0}" ;;
            f) n=$2 keys=${3:-} i=0
               while ((n-- > 0)); do
                   EV=''
                   if ((MODE != 0)); then
                       HL=0 HR=0 HP=0
                       [[ $keys == *l* ]] && HL=1; [[ $keys == *r* ]] && HR=1; [[ $keys == *p* ]] && HP=1
                       [[ $keys == *n* ]] && ((i == 0)) && nudge
                   fi
                   ((i++))
                   step
                   test_state
               done ;;
        esac
    done
}

main() {
    if ((TEST)); then test_main; exit 0; fi
    [[ -t 0 && -t 1 ]] || { echo "tilt needs a terminal"; exit 1; }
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
