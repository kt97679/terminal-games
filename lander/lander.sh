#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev

# Lander: a game in the manner of the 1979 arcade game Lunar Lander, written in pure bash, drawn in braille dots
#
# Not a port: written from the genre's rules; the shapes, the numbers and the rest are this game's own. A lander
# drifts in over a range of jagged mountains; somewhere among them are flat pads, the narrower the more they are
# worth (x2 to x5). Turn it, throttle its engine up and down, and set it down on a pad: upright, both feet on the
# pad, slowly enough. A fine landing scores 50 times the pad's figure and gives back 50 units of fuel; a hard one
# (still in one piece) 15 times; a crash costs 150 units of fuel. The fuel is all there is: each landing is on a
# new range, until the fuel runs out. Close to the ground the view zooms in, three times as large.
#
# The world is 160 units high and 640 wide (it wraps round), shown as tall as the terminal is: the field is the
# whole terminal but its top line, two by four dots to a character. 30 frames a second.
#
# Keys: left and right (or A D) turn the lander, a step a press; up and down (W S) open and close the throttle a
# notch (8 notches); Space shuts the engine; P stops and goes on; Esc ends. The best score is kept in ~/.lander.

set -u
export LC_ALL=C

usage() {
    echo "usage: $0 [-l level] [-s seed] [-h]"
    echo "  -l level  1 (light gravity, a slow start) to 4 (heavy, fast); 2 by default"
    echo "  -s seed   the same mountains for the same keys at the same moments"
    echo "keys: left/right or A/D turn, up/down or W/S throttle, Space engine off; P stop/continue; Esc end"
    exit 0
}

declare -i LEVEL=2 SEED=0 SEEDSET=0
while getopts ":l:s:h" opt; do
    case $opt in
        l) [[ $OPTARG =~ ^[1-4]$ ]] || usage; LEVEL=$OPTARG ;;
        s) [[ $OPTARG =~ ^[0-9]{1,9}$ ]] || usage; SEED=10#$OPTARG SEEDSET=1 ;;
        *) usage ;;
    esac
done

BEST_FILE=${HOME:-.}/.lander
# For tests: LANDER_TEST=1 runs the game on a script from stdin, without a terminal or a clock (see test_main).
TEST=${LANDER_TEST:-0}

# ---- numbers --------------------------------------------------------------------------------------------
# Places in 1/4096 of a unit (F); speeds in F a frame, accelerations in F a frame per frame. The lander's shape in
# half units about its middle, its feet 4.5 units below it; its heading in 24 steps of 15 degrees, clockwise.
declare -i F=4096 WH=160 WWU=640 WWF=640*4096 FRAME=33333
declare -ai SIN=(0 1060 2048 2896 3547 3956 4096 3956 3547 2896 2048 1060 0 -1060 -2048 -2896 -3547 -3956 -4096
    -3956 -3547 -2896 -2048 -1060)
declare -ai GRAV=(0 3 4 5 6) VX0=(0 1100 1500 1900 2400) SAFEV=(0 1000 820 820 680) SAFEH=(0 520 410 410 340)
# gravity a frame per frame (level 1 to 4); the speed it comes in at; the fastest landing that holds, down and
# across (a fine one: half of these). 820 F a frame is 6 units a second.
declare -i THRUST=11 FUEL0=12000 BONUS=400 COST=1200 ZIN=26 ZOUT=34 PADS=4
# full throttle's acceleration (F/frame/frame: 2.75 times the gravity of level 2; a notch an eighth of it); the
# fuel (in eighths of a unit: a notch burns an eighth a frame, full throttle 30 units a second) at the start, given
# back for a fine landing, lost in a crash; zoom in below ZIN units above the ground, out above ZOUT
declare -ai SHAPE=(-8 -9 -5 -9  5 -9 8 -9  -7 -9 -4 -4  7 -9 4 -4  -5 -4 5 -4  5 -4 5 0  5 0 -5 0  -5 0 -5 -4
    -3 0 -4 3  -4 3 -2 6  -2 6 2 6  2 6 4 3  4 3 3 0  -2 -4 -1 -6  -1 -6 1 -6  1 -6 2 -4)
declare -ai TOUCH=(-8 -9 8 -9 -5 -4 5 -4 -5 0 5 0 -4 3 4 3 -2 6 2 6)      # where it can touch the ground
declare -ai PADW=(0 0 28 20 14 10)                                         # a pad's width by its figure

declare -i RN=0
rnd() { ((SEED = (SEED * 1103515245 + 12345) & 0x7fffffff, RN = SEED >> 8)); }    # RN: 0 to 8388607

# ---- the state ------------------------------------------------------------------------------------------
declare -ai TH=() VXS=() VYS=() PX=() PW=() PM=() PY=()     # the ground: its height at each unit; corners; pads
declare -ai SPX=() SPY=() SPVX=() SPVY=() SPL=()           # sparks of a crash
declare -i LX=0 LY=0 LVX=0 LVY=0 LA=0 THR=0 FUEL=0 SCORE=0 BEST=0 MODE=0 FRAMES=0 TICKS=0 WAIT=0 LANDED=0
declare -i ZOOM=0 X0=0 Y0=0 RLAST=-9 RESULT=0 GAINED=0 ROUNDS=0
# LX LY the lander's middle (F), LVX LVY its speed, LA its heading, THR the throttle (0-8); MODE 0 before a game,
# 1 flying, 2 a landing or crash being shown (WAIT frames), 3 the game over; LANDED 1 fine, 2 hard, 3 crashed
declare -i KTURN=0 KTHR=0 KOFF=0

ground() { # a new range: corners every 16 units, the pads flat among them; TH, the height at each unit
    local -i i j k x h p w n d
    local -ai cx=() cy=()
    PX=() PW=() PM=() PY=() TH=()
    for ((p = 0; p < PADS; p++)); do                      # x5 to x2, each in its own quarter of the world
        ((k = 5 - p, w = PADW[k]))
        rnd; ((x = p * WWU / PADS + 24 + RN % (WWU / PADS - 48 - w)))
        rnd; ((h = 10 + RN % 60))
        PX+=($x) PW+=($w) PM+=($k) PY+=($h)
    done
    rnd; ((h = 20 + RN % 50))
    for ((x = 0; x < WWU; x += 16)); do                    # corners, a random walk, not too near a pad
        rnd; ((h += RN % 41 - 20, h < 6 && (h = 6 + RN % 10), h > 95 && (h = 95 - RN % 10)))
        for ((p = 0; p < PADS; p++)); do ((x > PX[p] - 10 && x < PX[p] + PW[p] + 10)) && break; done
        if ((p == PADS)); then
            for ((p = 0; p < PADS; p++)); do           # near a pad, not too steep to it: 2 units a unit at most
                ((d = x < PX[p] ? PX[p] - x : x - PX[p] - PW[p], d < 0 && (d = -d)))
                ((d < 60 && h > PY[p] + 2 * d && (h = PY[p] + 2 * d), d < 60 && h < PY[p] - 2 * d && (h = PY[p] - 2 * d)))
            done
            ((h < 6 && (h = 6)))
            cx[x]=$h
        fi
        for ((p = 0; p < PADS; p++)); do ((x <= PX[p] && x + 16 > PX[p])) && cx[PX[p]]=PY[p] cx[PX[p] + PW[p]]=PY[p]; done
    done
    VXS=(${!cx[@]}) VYS=()
    for x in ${VXS[@]}; do VYS+=(${cx[x]}); done
    ((n = ${#VXS[@]}))
    for ((k = 0; k < 2 * n; k++)); do                      # backwards, twice: 2 units a unit at most to the next
        ((i = n - 1 - k % n, j = (i + 1) % n, w = (VXS[j] - VXS[i] + WWU) % WWU))
        for ((p = 0; p < PADS; p++)); do ((VXS[i] == PX[p] || VXS[i] == PX[p] + PW[p])) && break; done
        ((p == PADS)) && ((VYS[i] > VYS[j] + 2 * w && (VYS[i] = VYS[j] + 2 * w),
                           VYS[i] < VYS[j] - 2 * w && (VYS[i] = VYS[j] - 2 * w)))
    done
    for ((i = 0; i < n; i++)); do                          # the heights between the corners (the last to the first)
        ((j = (i + 1) % n, w = (VXS[j] - VXS[i] + WWU) % WWU))
        for ((k = 0; k < w; k++)); do ((TH[(VXS[i] + k) % WWU] = VYS[i] + (VYS[j] - VYS[i]) * k / w)); done
    done
}

new_round() { # the lander coming in at the top left of the view, drifting right
    ground
    ((LX = (X0 + FW * WH * F / FH * 3 / 10) % WWF, LY = 148 * F, LVX = VX0[LEVEL], LVY = 0, LA = 0, THR = 0, ZOOM = 0))
    ((Y0 = 0))
    ((LANDED = 0, MODE == 2 && (MODE = 1), ROUNDS++))
    SPX=() SPY=() SPVX=() SPVY=() SPL=()
}
new_game() { ((SCORE = 0, FUEL = FUEL0, TICKS = 0, MODE = 1, ROUNDS = 0)); new_round; }

declare -i P=-1
pad_under() { # the pad both feet are on (P), or -1
    local -i a=$1 b=$2 p
    for ((p = 0; p < PADS; p++)); do
        ((a >= PX[p] && b < PX[p] + PW[p])) && { ((P = p)); return; }
    done
    P=-1
}

touchdown() { # it touched the ground: a fine landing, a hard one, or a crash
    local -i fx1 fx2 vy=$((LVY < 0 ? -LVY : LVY)) vx=$((LVX < 0 ? -LVX : LVX)) m
    ((fx1 = ((LX >> 12) - 4 + WWU) % WWU, fx2 = ((LX >> 12) + 4) % WWU))
    pad_under $fx1 $fx2
    if ((LA == 0 && P >= 0 && vy <= SAFEV[LEVEL] && vx <= SAFEH[LEVEL] && fx1 < fx2)); then
        ((m = PM[P], LY = (PY[P] << 12) + 9 * F / 2, LVX = LVY = 0, THR = 0))
        if ((vy <= SAFEV[LEVEL] / 2 && vx <= SAFEH[LEVEL] / 2)); then
            ((LANDED = 1, GAINED = 50 * m, FUEL += BONUS))
        else
            ((LANDED = 2, GAINED = 15 * m))
        fi
        ((SCORE += GAINED, SCORE > BEST && (BEST = SCORE), RESULT = m))
    else
        ((LANDED = 3, GAINED = FUEL < COST ? FUEL : COST, FUEL -= GAINED, THR = 0))
        explode
    fi
    ((MODE = 2, WAIT = 105))
}

explode() {
    local -i i
    for ((i = 0; i < 24; i++)); do
        rnd; SPX[i]=LX SPY[i]=LY+F; ((SPVX[i] = RN % 1601 - 800 + LVX / 3))
        rnd; ((SPVY[i] = RN % 1300 + 100, SPL[i] = 40 + RN % 50))
    done
}

hit() { # 0 if a point of the lander is at or below the ground
    local -i i px py c=${SIN[(LA + 6) % 24]} s=${SIN[LA]} x y
    for ((i = 0; i < ${#TOUCH[@]}; i += 2)); do
        ((px = TOUCH[i], py = TOUCH[i + 1]))
        ((x = (LX + (px * c + py * s) / 2 + WWF) % WWF >> 12, y = (LY + (py * c - px * s) / 2) >> 12))
        ((y <= TH[x])) && return 0
    done
    return 1
}

step() { # a frame of the game
    local -i a i
    ((FRAMES++))
    if ((MODE == 1)); then
        ((TICKS++))
        if ((KTURN && FRAMES - RLAST >= 2)); then ((LA = (LA + KTURN + 24) % 24, RLAST = FRAMES)); fi
        ((THR += KTHR, THR < 0 && (THR = 0), THR > 8 && (THR = 8), KOFF && (THR = 0), FUEL <= 0 && (THR = 0)))
        ((a = THRUST * THR, LVX += a * SIN[LA] / 32768, LVY += a * SIN[(LA + 6) % 24] / 32768 - GRAV[LEVEL]))
        ((LX = (LX + LVX + WWF) % WWF, LY += LVY, FUEL -= THR, FUEL < 0 && (FUEL = 0)))
        ((LY > 175 * F && (LY = 175 * F, LVY > 0 && (LVY = 0))))
        hit && touchdown
    elif ((MODE == 2)); then
        if ((--WAIT <= 0)); then
            if ((FUEL <= 0)); then ((MODE = 3, WAIT = 90)); else new_round; fi
        fi
    elif ((MODE == 3 && WAIT > 0)); then
        ((WAIT--))
    fi
    for i in ${!SPL[@]}; do                                # sparks fly, fall, go
        ((SPX[i] = (SPX[i] + SPVX[i] + WWF) % WWF, SPY[i] += SPVY[i], SPVY[i] -= GRAV[LEVEL] * 2))
        ((--SPL[i] <= 0 || SPY[i] >> 12 < TH[SPX[i] >> 12])) && unset 'SPX[i]' 'SPY[i]' 'SPVX[i]' 'SPVY[i]' 'SPL[i]'
    done
    view
}

view() { # where the view looks: zoomed in close to the ground, on the lander; scrolled when it nears an edge
    local -i alt=$(((LY >> 12) - TH[LX >> 12])) vw t
    ((MODE == 1 && alt < ZIN && (ZOOM = 1), (MODE == 1 && alt > ZOUT) && (ZOOM = 0), MODE == 0 && (ZOOM = 0)))
    ((vw = FW * WH * F / FH / (ZOOM ? 3 : 1)))           # the view's width, F
    if ((ZOOM)); then
        ((X0 = (LX - vw / 2 + WWF) % WWF, t = TH[LX >> 12] * F - 14 * F, t < 0 && (t = 0)))
        ((Y0 += (t - Y0) / 6))
    else
        ((Y0 = 0, t = (LX - X0 + WWF) % WWF))
        ((t < vw / 5 || t > vw * 4 / 5)) && ((X0 = (LX - vw / 2 + WWF) % WWF))
    fi
}

# ---- the display: braille cells, CUR this frame's, SHOWN what the terminal has ------------------------------
declare -ai CUR=() INK=() SHOWN=() DOT=(1 8 2 16 4 32 64 128)
declare -a BR=() SG=() TXT=()
declare -i ROWS=24 COLS=80 FW=160 FH=92 SC=0
SGC=('' '0;2' '0;1' '0;1;97' '0;1;93' '0;1;91')            # inks: the ground, pads, the lander, the flame, sparks
init_braille() { # BR[v]: the braille character of dots v, as UTF-8 bytes (U+2800 + v)
    local -i v
    for ((v = 1; v < 256; v++)); do
        printf -v 'BR[v]' "\\xe2\\x$(printf %x $((0xa0 + (v >> 6))))\\x$(printf %x $((0x80 + (v & 63))))"
    done
    BR[0]=' '
    for v in 1 2 3 4 5; do SG[v]=$'\e['"${SGC[v]}m"; done
}
layout() { # the field: the whole terminal but the top line
    local sz
    sz=$(stty size 2>/dev/null)
    [[ $sz =~ ^([0-9]+)\ ([0-9]+)$ ]] && ROWS=${BASH_REMATCH[1]} COLS=${BASH_REMATCH[2]}
    ((ROWS > 0 && COLS > 0)) || { ROWS=24 COLS=80; }
    ((FW = 2 * COLS, FH = 4 * (ROWS - 1), SC = FH * 4096 / WH))
}

plot() { # plot X Y INK: a dot of the field (Y from the top)
    local -i c
    (($1 < 0 || $1 >= FW || $2 < 0 || $2 >= FH)) && return
    ((c = ($2 >> 2) * COLS + ($1 >> 1), CUR[c] |= DOT[($2 & 3) * 2 + ($1 & 1)], $3 > INK[c] && (INK[c] = $3)))
}
line() { # line X0 Y0 X1 Y1 INK (dots)
    local -i x0=$1 y0=$2 x1=$3 y1=$4 dx dy sx sy e e2 n=0
    ((dx = x1 > x0 ? x1 - x0 : x0 - x1, dy = y1 > y0 ? y0 - y1 : y1 - y0, sx = x0 < x1 ? 1 : -1, sy = y0 < y1 ? 1 : -1,
      e = dx + dy))
    (((x0 < 0 && x1 < 0) || (x0 >= FW && x1 >= FW) || (y0 < 0 && y1 < 0) || (y0 >= FH && y1 >= FH))) && return
    while ((n++ < 4000)); do
        plot $x0 $y0 $5
        ((x0 == x1 && y0 == y1)) && break
        ((e2 = 2 * e, e2 >= dy && (e += dy, x0 += sx), e2 <= dx && (e += dx, y0 += sy)))
    done
}
dx_of() { # X: the dot column of world place $1 (F)
    local -i d=$((($1 - X0 + WWF) % WWF))
    ((d > WWF * 3 / 4 && (d -= WWF), X = d * SC * (ZOOM ? 3 : 1) >> 24))
}
dy_of() { ((X = FH - 1 - (($1 - Y0) * SC * (ZOOM ? 3 : 1) >> 24))); }      # X: the dot row of height $1 (F)

picture() { # this frame's dots: the ground, the pads and their figures, the lander, its flame, sparks
    local -i i n=${#VXS[@]} x0 y0 x1 y1 z=$((ZOOM ? 3 : 1)) vw c s px py ax ay bx by k r col fl
    CUR=() INK=() TXT=()
    ((vw = FW * WH * F / FH / z))
    for ((i = 0; i < n; i++)); do                           # the ground's corners in view, and the lines between
        ((k = (i + 1) % n, ax = VXS[i] * F, bx = VXS[k] * F, bx < ax && (bx += WWF)))
        dx_of $ax; x0=X; ((x1 = x0 + (bx - ax) * SC * z / F / 4096))
        ((x1 < -2 || x0 > FW + 2)) && continue
        dy_of $((VYS[i] * F)); y0=X; dy_of $((VYS[k] * F)); y1=X
        line $x0 $y0 $x1 $y1 1
    done
    for ((i = 0; i < PADS; i++)); do                       # the pads brighter, their figures under them
        dx_of $((PX[i] * F)); x0=X; ((x1 = x0 + PW[i] * SC * z / 4096))
        ((x1 < 0 || x0 >= FW)) && continue
        dy_of $((PY[i] * F)); y0=X
        line $x0 $y0 $x1 $y0 2
        line $x0 $((y0 + 1)) $x1 $((y0 + 1)) 2
        ((r = (y0 + 1) / 4 + 1, col = (x0 + x1) / 4 - 1))
        ((r < ROWS - 1 && col >= 0 && col < COLS - 1)) && TXT[r * COLS + col]="x${PM[i]}"
    done
    if ((MODE == 1 || MODE == 2 && LANDED < 3 || MODE == 0)); then
        ((c = SIN[(LA + 6) % 24], s = SIN[LA]))
        for ((i = 0; i < ${#SHAPE[@]}; i += 4)); do
            ((ax = SHAPE[i], ay = SHAPE[i + 1], bx = SHAPE[i + 2], by = SHAPE[i + 3]))
            dx_of $((LX + (ax * c + ay * s) / 2)); x0=X; dy_of $((LY + (ay * c - ax * s) / 2)); y0=X
            dx_of $((LX + (bx * c + by * s) / 2)); x1=X; dy_of $((LY + (by * c - bx * s) / 2)); y1=X
            line $x0 $y0 $x1 $y1 3
        done
        if ((MODE == 1 && THR)); then                      # the flame, flickering, as long as the throttle is open
            ((fl = 6 + THR * 3 / 2 + FRAMES % 3))
            for k in -1 1; do
                dx_of $((LX + (k * c - 6 * s) / 2)); x0=X; dy_of $((LY + (-6 * c - k * s) / 2)); y0=X
                dx_of $((LX + (-(6 + fl) * s) / 2)); x1=X; dy_of $((LY + (-(6 + fl) * c) / 2)); y1=X
                line $x0 $y0 $x1 $y1 4
            done
        fi
    fi
    for i in ${!SPL[@]}; do
        dx_of ${SPX[i]}; x0=X; dy_of ${SPY[i]}; y0=X
        plot $x0 $y0 5
    done
}

STATUS=''
status() { # the top line: the score, the fuel, the time; the height over the ground, the speeds, the throttle
    local s bar='' h v w
    local -i alt=$(((LY >> 12) - TH[LX >> 12])) vx=$((LVX * 30 / F)) vy=$((LVY * 30 / F)) i
    for ((i = 1; i <= 8; i++)); do ((i <= THR)) && bar+='#' || bar+='-'; done
    if ((vx < 0)); then h=$'\xe2\x86\x90'"$((-vx))"; else h=$'\xe2\x86\x92'"$vx"; fi
    if ((vy > 0)); then v=$'\xe2\x86\x91'"$vy"; else v=$'\xe2\x86\x93'"$((-vy))"; fi
    printf -v s 'SCORE %-5d FUEL %-4d TIME %d:%02d  ALTITUDE %-4d %-4s %-4s [%s]' $SCORE $((FUEL / 8)) \
        $((TICKS / 1800)) $((TICKS / 30 % 60)) $alt "$h" "$v" "$bar"
    w=${s//[$'\x80'-$'\xbf']/}
    if ((!STATS)); then
        ((COLS >= ${#w} + 12)) && s+="$(printf '%*s' $((COLS - ${#w} - 11)) '')BEST $BEST"
    else                                  # for tools/bot.py: the state, the pads
        s+=" | $MODE $LANDED $LX $LY $LVX $LVY $LA $THR $LEVEL |"
        for ((i = 0; i < PADS; i++)); do s+=" ${PX[i]} ${PW[i]} ${PY[i]} ${PM[i]}"; done
    fi
    [[ $s == "$STATUS" ]] && return
    STATUS=$s
    printf '\e[1;1H\e[2K\e[7m%s\e[0m' "$s"
}

MSG='' MSGSHOWN=''
render() { # the cells that changed to the terminal; the pads' figures and a message over them
    local out='' c t
    local -i v ink last=-2 sg=-1
    if [[ $MSGSHOWN != "$MSG" ]]; then
        for ((c = (ROWS / 2 - 3) * COLS; c < (ROWS / 2 + 2) * COLS; c++)); do SHOWN[c]=-1; done
        MSGSHOWN=$MSG
    fi
    for c in ${!TXT[@]}; do CUR[c]=-2 CUR[c + 1]=-2; done
    for c in ${!CUR[@]} ${!SHOWN[@]}; do
        ((v = ${CUR[c]:-0}, ink = ${INK[c]:-0}, v > 0 && (v |= ink << 8)))
        ((v == ${SHOWN[c]:--1})) && continue
        if ((v)); then SHOWN[c]=v; else unset 'SHOWN[c]'; fi
        ((v == -2)) && [[ -z ${TXT[c]:-} ]] && continue
        ((c == last + 1 && c % COLS)) || out+=$'\e['"$((c / COLS + 2));$((c % COLS + 1))H"
        if ((v == -2)); then
            t=${TXT[c]}; out+=$'\e[0;1m'"$t"; sg=-1; last=$((c + ${#t} - 1)); continue
        fi
        ((v >> 8 == sg)) || { out+=${SG[v >> 8]:-$'\e[0m'}; ((sg = v >> 8)); }
        out+=${BR[v & 255]}
        last=c
    done
    [[ -n $out ]] && printf '%s\e[0m' "$out"
    status
    [[ -n $MSG ]] && message "$MSG"
}
message() { # lines over the middle of the field, | between them
    local IFS='|' l w
    local -a ls=($1)
    local -i r=$((ROWS / 2 - 1))
    for l in "${ls[@]}"; do
        w=${l//[$'\x80'-$'\xbf']/}
        printf '\e[%d;%dH\e[1m%s\e[0m' $((r++)) $(((COLS - ${#w}) / 2 + 1)) "$l"
    done
}
redraw() { SHOWN=() STATUS='' MSGSHOWN=''; printf '\e[0m\e[H\e[2J'; }

# ---- the keys -------------------------------------------------------------------------------------------
declare -i PAUSED=0 GO=0 QUIT=0 NOW=0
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
        left|a) KTURN=-1 ;;
        right|d) KTURN=1 ;;
        up|w) ((KTHR++)) ;;
        down|s) ((KTHR--)) ;;
        ' ') KOFF=1 GO=1 ;;
        p) PAUSED=1 GO=1 ;;
        enter) GO=1 ;;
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
            esac
        elif [[ $k == $'\x03' ]]; then QUIT=1
        elif [[ $k == [$'\r\n'] ]]; then key_event enter
        else
            key_event "${k,}"
        fi
    done
}
clear_keys() { ((KTURN = KTHR = KOFF = PAUSED = GO = 0)); }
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

terminal_on() { stty -echo -icanon -iexten; printf '\e[?1049h\e[?25l'; }
terminal_off() { printf '\e[0m\e[?25h\e[?1049l'; stty $stty_g 2>/dev/null; }
at_exit() {
    terminal_off
    ((TEST)) || save_best
    ((STATS && NF)) && echo "frames $NF, bash's own time $((BUSY / NF)) us a frame"
    return 0
}
on_suspend() { terminal_off; trap - TSTP; kill -TSTP $$; }
on_resume() { local IFS=$' \t\n'; terminal_on; redraw; trap on_suspend TSTP; now_us; NEXTF=NOW; }
declare -i RESIZED=0 NEXTF=0 T0=0 BUSY=0 NF=0 STATS=${LANDER_STATS:-0}
stty_g=''
KEYHINT=$'\xe2\x86\x90\xe2\x86\x92 turn   \xe2\x86\x91\xe2\x86\x93 throttle   Space engine off   P stop'
TITLE="L A N D E R|$KEYHINT|Space - play   Esc - the end"

result_message() {
    case $LANDED in
        1) MSG="A FINE LANDING|50 x $RESULT = $GAINED POINTS   +$((BONUS / 8)) FUEL" ;;
        2) MSG="A HARD LANDING|15 x $RESULT = $GAINED POINTS" ;;
        3) MSG='CRASHED'; ((GAINED >= 8)) && MSG+="|$((GAINED / 8)) UNITS OF FUEL LOST" ;;
    esac
}

play() {
    local -i behind
    init_braille
    load_best
    layout
    ((MODE = 0, FUEL = FUEL0)); ground; ((LX = 60 * F, LY = 120 * F, LA = 0))
    MSG=$TITLE
    redraw
    now_us; NEXTF=NOW
    while ((!QUIT)); do
        if ((RESIZED)); then RESIZED=0; layout; redraw; fi
        read_keys
        if ((PAUSED)); then
            if ((MODE == 1)); then message 'paused - P goes on'; wait_go; redraw; now_us; NEXTF=NOW; continue; fi
            PAUSED=0
        fi
        if ((MODE != 1 && MODE != 2 && GO && (MODE == 0 || WAIT == 0))); then
            save_best; clear_keys; new_game; MSG=''
        fi
        GO=0
        ((STATS)) && now_us && ((T0 = NOW))
        step
        ((KTURN = KTHR = KOFF = 0))
        if ((MODE == 2)); then result_message
        elif ((MODE == 3)); then
            ((WAIT == 89)) && save_best
            MSG="G A M E   O V E R|score $SCORE|"
            ((WAIT == 0)) && MSG+='Space - again   Esc - the end'
        elif ((MODE == 1)); then
            MSG=''
            ((FUEL == 0 && FRAMES % 30 < 20)) && MSG='OUT OF FUEL'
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
# LANDER_TEST=1: commands from stdin: "size COLSxROWS", "seed N", "level N", "new" (a game), "flat H" (the ground
# all at H units, one x5 pad at 300), "lander X Y VX VY HEADING" (X Y in units, speeds in F a frame), "set NAME
# VALUE", "f N [KEYS]" (N frames with those keys: l r turn, u d throttle a notch, o engine off; each a frame),
# "ground X" (prints "G X height"), "draw" (prints "D" and "cell value" pairs, the frame's dots and inks). After
# each frame: "F frame mode score fuel landed | x y vx vy heading throttle | zoom x0 y0 | sparks n".
test_state() {
    echo "F $FRAMES $MODE $SCORE $FUEL $LANDED | $((LX >> 12)) $((LY >> 12)) $LVX $LVY $LA $THR |" \
        "$ZOOM $((X0 >> 12)) $((Y0 >> 12)) | sparks ${#SPL[@]}"
}
test_main() {
    local l keys
    local -i n x
    stty() { echo "$ROWS $COLS"; }
    layout
    while IFS= read -r l; do
        set -- $l
        case ${1:-} in
            size) COLS=${2%x*} ROWS=${2#*x}; ((FW = 2 * COLS, FH = 4 * (ROWS - 1), SC = FH * 4096 / WH)) ;;
            seed) SEED=$2 ;;
            level) LEVEL=$2 ;;
            new) new_game ;;
            flat) for ((x = 0; x < WWU; x++)); do TH[x]=$2; done
                  VXS=(0) VYS=($2) PX=(300 0 0 0) PW=(10 0 0 0) PM=(5 0 0 0) PY=($2 0 0 0) ;;
            lander) ((LX = $2 * F, LY = $3 * F, LVX = $4, LVY = $5, LA = $6)) ;;
            set) printf -v "$2" '%d' "$3" ;;
            f) n=$2 keys=${3:-}
               while ((n-- > 0)); do
                   ((KTURN = KTHR = KOFF = 0))
                   [[ $keys == *l* ]] && KTURN=-1; [[ $keys == *r* ]] && KTURN=1
                   [[ $keys == *u* ]] && KTHR=1; [[ $keys == *d* ]] && KTHR=-1; [[ $keys == *o* ]] && KOFF=1
                   step
                   test_state
               done ;;
            ground) echo "G $2 ${TH[$2]}" ;;
            draw) picture; l='D'
                  for x in ${!CUR[@]}; do l+=" $x $((CUR[x] | ${INK[x]:-0} << 8))"; done
                  echo "$l" ;;
        esac
    done
}

main() {
    if ((TEST)); then test_main; exit 0; fi
    [[ -t 0 && -t 1 ]] || { echo "lander needs a terminal"; exit 1; }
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
