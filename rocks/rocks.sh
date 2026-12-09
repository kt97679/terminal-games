#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev

# Rocks: a game in the manner of the 1979 arcade game Asteroids, written in pure bash, drawn in braille dots
#
# Not a port: written from the genre's rules; the shapes, the numbers and the rest are this game's own. A ship
# in the middle of a field of drifting rocks; space wraps round at the edges. The ship turns (and spins on:
# angular momentum, as in Spacewar!, unless -m), thrusts (and drifts on, slowing a little), fires - four
# shots in flight at most - and jumps through hyperspace to a random place. A shot breaks a large rock into
# two medium ones, a medium one into two small, a small one to dust: 20, 50 and 100 points. Now and then a
# flying saucer crosses, firing: a large one at random (200 points), a small one at the ship, the better the
# higher the score (1000). Rocks, saucers and their shots destroy the ship (and the ship what it hits, for the
# points); three ships, one more every 10000 points. A cleared field brings the next wave, two rocks more each
# time, up to eleven.
#
# The field is the whole terminal, two by four dots to a character; sizes and speeds are reckoned in its
# height, so the game is the same at any size, only finer on a larger one. 30 frames a second.
#
# Keys: the arrows or A D turn, up or W thrusts, Space fires, down or S jumps; P stops and goes on, Esc
# ends. The best score is kept in ~/.rocks.

set -u
export LC_ALL=C

usage() {
    echo "usage: $0 [-l] [-m] [-s seed] [-h]"
    echo "  -l       the keys as a terminal sends them, each press held 4 frames (by default the kitty keyboard"
    echo "           protocol is used where the terminal has it: a key is held as long as it is)"
    echo "  -m       no angular momentum: the ship turns only while a turn key is held, at a steady rate (by"
    echo "           default the turn keys speed its spin up and slow it down, and the spin goes on as it is)"
    echo "  -s seed  the same rocks and saucers for the same keys at the same moments"
    echo "keys: left/right or A/D turn, up or W thrust, Space fire, down or S hyperspace; P stop/continue; Esc end"
    exit 0
}

declare -i LEGACY=0 SEED=0 SEEDSET=0 MOMENTUM=1
while getopts ":lms:h" opt; do
    case $opt in
        l) LEGACY=1 ;;
        m) MOMENTUM=0 ;;
        s) [[ $OPTARG =~ ^[0-9]{1,9}$ ]] || usage; SEED=10#$OPTARG SEEDSET=1 ;;
        *) usage ;;
    esac
done

BEST_FILE=${HOME:-.}/.rocks
# For tests: ROCKS_TEST=1 runs the game on a script from stdin, without a terminal or a clock (see test_main).
TEST=${ROCKS_TEST:-0}

# ---- numbers --------------------------------------------------------------------------------------------
# The world: 768 units high (the field's height, whatever it is in dots), as wide as the field's shape makes
# it; places and speeds in 1/256 of a unit; directions in 1/256 of a turn, drawn in 64 (SIN: x4096).
declare -ai SIN=(0 401 799 1189 1567 1931 2276 2598 2896 3166 3406 3612 3784 3920 4017 4076 4096 4076 4017 3920
    3784 3612 3406 3166 2896 2598 2276 1931 1567 1189 799 401 0 -401 -799 -1189 -1567 -1931 -2276 -2598 -2896
    -3166 -3406 -3612 -3784 -3920 -4017 -4076 -4096 -4076 -4017 -3920 -3784 -3612 -3406 -3166 -2896 -2598 -2276
    -1931 -1567 -1189 -799 -401)
declare -i WH=196608 WW=341906 FRAME=33333
declare -i TURN=6 ACC=64 VMAX=2048 SHOTV=2816 SHOTLIFE=36 SHOTS=4 NOSE=22 SHIPR=11 HYPT=24
# The ship's spin, in 1/65536 of a turn a frame: SPIN more a frame with a turn key, at most TURN/256 of a turn
# (as fast as it turns with -m); nothing slows it but the other key (as with Spacewar!'s sense switch 1).
declare -i SPIN=96 SPINMAX=TURN*256
declare -ai RR=(0 13 26 52) RVMIN=(0 450 300 200) RVMAX=(0 850 600 400) RPTS=(0 100 50 20)
declare -ai UR=(0 18 9) UV=(0 512 768) UPTS=(0 200 1000) UFIRE=(0 36 28)
declare -i UBV=1536 UBLIFE=50 EXTRA=10000

declare -i RN=0
rnd() { ((SEED = (SEED * 1103515245 + 12345) & 0x7fffffff, RN = SEED >> 8)); }    # RN: 0 to 8388607

# ---- the state ------------------------------------------------------------------------------------------
declare -ai RX=() RY=() RVX=() RVY=() RS=() RK=()            # rocks: place, speed, size (3 2 1; 0 a free slot), shape
declare -ai BX=() BY=() BVX=() BVY=() BL=()                  # the ship's shots: place, speed, frames to live
declare -ai QX=() QY=() QVX=() QVY=() QL=()                  # the saucer's shots
declare -ai PX=() PY=() PVX=() PVY=() PL=()                  # sparks
declare -i SX=0 SY=0 SVX=0 SVY=0 SA=0 SAF=0 SW=0 ALIVE=0 HYP=0 DEAD=0 FLAME=0 COOL=0 WAIT=0
# the ship: place, speed, heading (SA in 1/256 of a turn; SAF in 1/65536), spin (SW, 1/65536 of a turn a frame)
declare -i US=0 UX=0 UY=0 UVX=0 UVY=0 UTIME=600 UFT=0 UTURN=0                  # the saucer: size 1, 2 (0 none)
declare -i SCORE=0 BEST=0 SHIPS=0 WAVE=0 NEXT=0 MODE=0 FRAMES=0 CLEAR=0 NROCKS=0 OVERT=0
# MODE: 0 the rocks drifting before a game, 1 a game, 2 a game over
declare -i KTURN=0 KTHRUST=0 KFIRE=0 KHYPER=0                # the keys, as the frame takes them
declare -i NFIRED=0 NJUMPED=0                                # shots fired, jumps (shown with ROCKS_STATS)

# ---- shapes: turned and scaled to dots when the field's size is known ---------------------------------------
# A shape is the dots of its outline about its centre, NAMEX/NAMEY from NAMES[i], NAMEN[i] of them. Drawn,
# they wrap round the field's edges.
declare -i FW=160 FH=92 COLS=80 ROWS=24
declare -ai SHX=() SHY=() SHS=() SHN=() FLX=() FLY=() FLS=() FLN=() RKX=() RKY=() RKS=() RKN=()
declare -ai UFX=() UFY=() UFS=() UFN=() LX=() LY=() SHR=() FLR=() RKR=() UFR=()
declare -a SHE=() FLE=() RKE=() UFE=()
declare -A SEEN=()
# the ship (pointing up), its flame (two lengths), the saucer, four rocks (angle in 64ths, radius in percent)
SHIP='0 -22 13 17 0 10 -13 17'
FLAME1='-5 13 0 24 5 13' FLAME2='-5 13 0 31 5 13'
SAUCER1='-22 0 -10 -6 10 -6 22 0 10 6 -10 6' SAUCER2='-8 -6 -5 -12 5 -12 8 -6' SAUCER3='-22 0 22 0'
ROCK0='0 100 6 84 11 100 17 76 23 95 29 100 35 70 41 92 47 100 53 80 58 95'
ROCK1='0 88 5 100 11 74 16 95 22 100 28 84 34 100 40 72 46 95 52 100 58 80'
ROCK2='0 100 6 92 12 64 17 95 23 100 29 90 35 100 40 84 46 70 52 100 58 90'
ROCK3='0 80 6 100 12 95 18 100 24 74 30 95 36 100 42 88 48 100 54 70 59 95'

line() { # line X0 Y0 X1 Y1: its dots into LX, LY, each once
    local -i x0=$1 y0=$2 x1=$3 y1=$4 dx dy sx sy e e2
    ((dx = x1 > x0 ? x1 - x0 : x0 - x1, dy = y1 > y0 ? y0 - y1 : y1 - y0, sx = x0 < x1 ? 1 : -1,
      sy = y0 < y1 ? 1 : -1, e = dx + dy))
    while :; do
        [[ -n ${SEEN[$x0,$y0]:-} ]] || { SEEN[$x0,$y0]=1; LX+=($x0); LY+=($y0); }
        ((x0 == x1 && y0 == y1)) && break
        ((e2 = 2 * e))
        ((e2 >= dy)) && ((e += dy, x0 += sx))
        ((e2 <= dx)) && ((e += dx, y0 += sy))
    done
}
declare -i PFH=92
poly() { # poly ANGLE CLOSED X Y ...: a line through the points (units, turned ANGLE/64 clockwise), in dots of
    local -i a=$1 closed=$2 s c x y k n      # a field PFH dots high
    local -ai vx=() vy=()
    shift 2
    ((s = SIN[a & 63], c = SIN[(a + 16) & 63]))
    while (($# >= 2)); do
        ((x = $1 * c - $2 * s, y = $1 * s + $2 * c))
        ((vx[${#vx[@]}] = (x * PFH + (x < 0 ? -1572864 : 1572864)) / 3145728,
          vy[${#vy[@]}] = (y * PFH + (y < 0 ? -1572864 : 1572864)) / 3145728))   # / 4096 / 768, rounded
        shift 2
    done
    ((n = ${#vx[@]}))
    for ((k = 0; k < n - 1; k++)); do line ${vx[k]} ${vy[k]} ${vx[k + 1]} ${vy[k + 1]}; done
    ((closed && n > 2)) && line ${vx[n - 1]} ${vy[n - 1]} ${vx[0]} ${vy[0]}
    ((n == 1)) && line ${vx[0]} ${vy[0]} ${vx[0]} ${vy[0]}
}
shape_begin() { LX=() LY=() SEEN=(); }
shape_end() { # shape_end NAME INDEX (NAMER: how far its dots reach from the centre, and one)
    local -n ox=${1}X oy=${1}Y os=${1}S on=${1}N or=${1}R
    local -i k r=0
    os[$2]=${#ox[@]} on[$2]=${#LX[@]}
    ox+=("${LX[@]}") oy+=("${LY[@]}")
    for ((k = 0; k < ${#LX[@]}; k++)); do
        ((LX[k] >= r ? (r = LX[k] + 1) : (-LX[k] >= r ? (r = 1 - LX[k]) : 0),
          LY[k] >= r ? (r = LY[k] + 1) : (-LY[k] >= r ? (r = 1 - LY[k]) : 0)))
    done
    or[$2]=r
}
cells() { # cells NAME INDEX PX PY: NAMEE[INDEX * 8 + PY * 2 + PX], the shape drawn as whole cells, in one
    local -n ox=${1}X oy=${1}Y os=${1}S on=${1}N oe=${1}E    # arithmetic: CUR[b + cell] |= dots, for a centre
    local -i k=${os[$2]} e x y                               # PX, PY dots into the cell b
    local -A bits=()
    local c out=''
    for ((e = k + on[$2]; k < e; k++)); do
        ((x = $3 + ox[k], y = $4 + oy[k]))
        c=$(((y >> 2) * COLS + (x >> 1)))
        bits[$c]=$((${bits[$c]:-0} | DOT[(y & 3) * 2 + (x & 1)]))
    done
    for c in "${!bits[@]}"; do out+=",CUR[b+$c]|=${bits[$c]}"; done
    oe[$2 * 8 + $4 * 2 + $3]=${out#,}
}

make_shapes() {
    local -i a k s r i
    local pts
    SHX=() SHY=() SHS=() SHN=() FLX=() FLY=() FLS=() FLN=() RKX=() RKY=() RKS=() RKN=() UFX=() UFY=() UFS=() UFN=()
    SHR=() FLR=() RKR=() UFR=() SHE=() FLE=() RKE=() UFE=()
    ((PFH = FH < 160 ? 160 : FH))                    # the ship at least 8 dots long, to see where it points
    for ((a = 0; a < 64; a++)); do
        shape_begin; poly $a 1 $SHIP; shape_end SH $a
        shape_begin; poly $a 0 $FLAME1; shape_end FL $((a * 2))
        shape_begin; poly $a 0 $FLAME2; shape_end FL $((a * 2 + 1))
    done
    PFH=FH
    for ((s = 1; s <= 2; s++)); do                   # the large saucer, the small (half its size)
        shape_begin
        for pts in "$SAUCER1" "$SAUCER2" "$SAUCER3"; do
            local -a v=($pts)
            ((s == 2)) && for ((i = 0; i < ${#v[@]}; i++)); do ((v[i] /= 2)); done
            if [[ $pts == "$SAUCER1" ]]; then poly 0 1 "${v[@]}"; else poly 0 0 "${v[@]}"; fi
        done
        shape_end UF $s
    done
    for ((s = 1; s <= 3; s++)); do                   # rocks: radius 15, 30, 60 units
        for ((k = 0; k < 4; k++)); do
            local -n tpl=ROCK$k
            local -a v=($tpl) p=()
            for ((i = 0; i < ${#v[@]}; i += 2)); do
                ((r = 15 * (1 << (s - 1)) * v[i + 1] / 100))
                p+=($((r * SIN[v[i]] / 4096)) $((-r * SIN[(v[i] + 16) & 63] / 4096)))
            done
            shape_begin; poly 0 1 "${p[@]}"; shape_end RK $((s * 4 + k))
        done
    done
}

# ---- the display: braille cells, CUR this frame's, SHOWN what the terminal has ------------------------------
declare -ai CUR=() SHOWN=() DOT=(1 8 2 16 4 32 64 128)
declare -a BR=()
init_braille() { # BR[v]: the braille character of dots v, as UTF-8 bytes (U+2800 + v)
    local -i v
    for ((v = 1; v < 256; v++)); do
        printf -v 'BR[v]' "\\xe2\\x$(printf %x $((0xa0 + (v >> 6))))\\x$(printf %x $((0x80 + (v & 63))))"
    done
    BR[0]=' '
}

draw() { # draw NAME INDEX X Y: a shape about the world's (X, Y)
    local -n or=${1}R oe=${1}E
    local -i cx cy b p r
    ((cx = $3 * FH / WH, cy = $4 * FH / WH, r = or[$2]))
    if ((cx >= r && cx + r <= FW && cy >= r && cy + r <= FH)); then    # clear of the edges: by whole cells
        ((p = $2 * 8 + (cy & 3) * 2 + (cx & 1)))
        [[ -n ${oe[p]:-} ]] || cells $1 $2 $((cx & 1)) $((cy & 3))
        ((b = (cy >> 2) * COLS + (cx >> 1), ${oe[p]}))
    else
        draw_across $1 $2 $cx $cy
    fi
}
draw_across() { # draw_across NAME INDEX CX CY: a shape about the dot (CX, CY), across an edge: dot by dot,
    local -n ox=${1}X oy=${1}Y os=${1}S on=${1}N      # round to the other side
    local -i k=${os[$2]} e cx=$3 cy=$4 x y
    for ((e = k + on[$2]; k < e; k++)); do
        ((x = cx + ox[k], y = cy + oy[k], x < 0 ? (x += FW) : (x >= FW ? (x -= FW) : 0),
          y < 0 ? (y += FH) : (y >= FH ? (y -= FH) : 0), CUR[(y >> 2) * COLS + (x >> 1)] |= DOT[(y & 3) * 2 + (x & 1)]))
    done
}
spot() { # spot X Y: a dot at the world's (X, Y)
    local -i x y
    ((x = $1 * FH / WH, y = $2 * FH / WH, x >= FW && (x = FW - 1), y >= FH && (y = FH - 1),
      CUR[(y >> 2) * COLS + (x >> 1)] |= DOT[(y & 3) * 2 + (x & 1)]))
}

picture() { # this frame's dots into CUR
    local -i i
    CUR=()
    for i in ${!RS[@]}; do ((RS[i])) && draw RK $((RS[i] * 4 + RK[i])) ${RX[i]} ${RY[i]}; done
    if ((ALIVE && !HYP)); then
        draw SH $((SA >> 2)) $SX $SY
        ((FLAME)) && draw FL $(((SA >> 2) * 2 + (FRAMES & 1))) $SX $SY
    fi
    ((US)) && draw UF $US $UX $UY
    for i in ${!BL[@]}; do ((BL[i])) && spot ${BX[i]} ${BY[i]}; done
    for i in ${!QL[@]}; do ((QL[i])) && spot ${QX[i]} ${QY[i]}; done
    for i in ${!PL[@]}; do ((PL[i])) && spot ${PX[i]} ${PY[i]}; done
}

# ---- the game ---------------------------------------------------------------------------------------------
wrap() { # wrap NAMEX NAMEY: a place back into the world
    local -n x=$1 y=$2
    ((x < 0 ? (x += WW) : (x >= WW ? (x -= WW) : 0), y < 0 ? (y += WH) : (y >= WH ? (y -= WH) : 0)))
}
declare -i DX=0 DY=0
apart() { # apart X1 Y1 X2 Y2: DX, DY from the second to the first, the short way round, in units
    ((DX = $1 - $3, DY = $2 - $4, DX > WW / 2 ? (DX -= WW) : (DX < -WW / 2 ? (DX += WW) : 0),
      DY > WH / 2 ? (DY -= WH) : (DY < -WH / 2 ? (DY += WH) : 0), DX >>= 8, DY >>= 8))
}

declare -i HIT=-1
hit_rock() { # hit_rock X Y R: HIT, a rock nearer (X, Y) than its radius and R units; status 1 if none
    local -i j dx dy r x=$1 y=$2 add=$3            # (no $ in the arithmetic: bash 5.2 would quote RS[j] in it)
    for j in ${!RS[@]}; do
        ((RS[j] && (dx = x - RX[j], dx < 0 && (dx = -dx), dx > WW / 2 && (dx = WW - dx), dy = y - RY[j],
                    dy < 0 && (dy = -dy), dy > WH / 2 && (dy = WH - dy), r = RR[RS[j]] + add,
                    dx < r << 8 && dy < r << 8 && (dx >>= 8, dy >>= 8, dx * dx + dy * dy < r * r)))) &&
            { HIT=j; return 0; }
    done
    return 1
}
new_rock() { # new_rock SIZE X Y: a rock flying off in a random direction
    local -i i=0 v k
    while ((RS[i] + 0)); do ((i++)); done
    rnd; ((k = RN & 63)); rnd; ((v = RVMIN[$1] + RN % (RVMAX[$1] - RVMIN[$1] + 1)))
    rnd
    ((RS[i] = $1, RK[i] = RN & 3, RX[i] = $2, RY[i] = $3, RVX[i] = v * SIN[k] / 4096,
      RVY[i] = -v * SIN[(k + 16) & 63] / 4096, NROCKS++))
}
break_rock() { # break_rock I: two smaller rocks where it was, or dust; the sparks
    local -i i=$1 s=${RS[$1]}
    ((RS[i] = 0, NROCKS--))
    ((s > 1)) && { new_rock $((s - 1)) ${RX[i]} ${RY[i]}; new_rock $((s - 1)) ${RX[i]} ${RY[i]}; }
    sparks ${RX[i]} ${RY[i]} $((4 + 2 * s))
}
sparks() { # sparks X Y N
    local -i n=$3 i=0 v k
    for ((; n > 0; n--)); do
        while ((PL[i] + 0)); do ((i++)); done
        rnd; ((k = RN & 63)); rnd; ((v = 128 + RN % 640))
        rnd; ((PX[i] = $1, PY[i] = $2, PVX[i] = v * SIN[k] / 4096, PVY[i] = -v * SIN[(k + 16) & 63] / 4096,
               PL[i] = 10 + RN % 13))
    done
}
points() { # points N: the score, a ship more every 10000
    ((MODE == 1)) || return
    ((SCORE += $1, SCORE > BEST && (BEST = SCORE)))
    while ((SCORE >= NEXT)); do ((SHIPS++, NEXT += EXTRA)); done
}
lose_ship() {
    sparks $SX $SY 24
    ((ALIVE = 0, FLAME = 0, SHIPS--, DEAD = 75, WAIT = 0))
    ((SHIPS > 0)) || ((MODE = 2, OVERT = 60))
}

wave() { # the next wave: rocks along the edges, away from the ship
    local -i n k x y tries
    ((WAVE++, n = 2 + 2 * WAVE, n > 11 && (n = 11)))
    for ((k = 0; k < n; k++)); do
        for ((tries = 0; tries < 20; tries++)); do
            rnd
            if ((RN & 1)); then ((x = 0)); rnd; ((y = RN % WH)); else ((y = 0)); rnd; ((x = RN % WW)); fi
            ((ALIVE && MODE == 1)) || break
            apart $x $y $SX $SY
            ((DX * DX + DY * DY >= 200 * 200)) && break
        done
        new_rock 3 $x $y
    done
}

new_game() {
    RX=() RY=() RVX=() RVY=() RS=() RK=() BL=() QL=() PL=()
    ((SCORE = 0, SHIPS = 3, WAVE = 0, NEXT = EXTRA, MODE = 1, NROCKS = 0, US = 0, UTIME = 600, CLEAR = 0))
    ((SX = WW / 2, SY = WH / 2, SVX = 0, SVY = 0, SA = 0, SAF = 0, SW = 0, ALIVE = 1, HYP = 0, DEAD = 0))
    wave
}

step() { # a frame of the game
    local -i i j k d dx dy r hit
    ((FRAMES++))
    # the ship
    if ((ALIVE && HYP)); then
        if ((--HYP == 0)); then rnd; ((SX = RN % WW)); rnd; ((SY = RN % WH, SVX = 0, SVY = 0, SW = 0)); fi
    elif ((ALIVE)); then
        if ((MOMENTUM)); then                      # the spin: sped up or slowed by the keys, else going on
            ((SW += KTURN * SPIN, SW > SPINMAX && (SW = SPINMAX), SW < -SPINMAX && (SW = -SPINMAX)))
        else
            ((SW = KTURN * SPINMAX))
        fi
        ((SAF = (SAF + SW) & 65535, SA = SAF >> 8, k = SA >> 2, FLAME = KTHRUST))
        ((KTHRUST)) && ((SVX += ACC * SIN[k] / 4096, SVY -= ACC * SIN[(k + 16) & 63] / 4096))
        ((SVX -= SVX / 64, SVY -= SVY / 64))
        ((d = (SVX < 0 ? -SVX : SVX) > (SVY < 0 ? -SVY : SVY) ? (SVX < 0 ? -SVX : SVX) + (SVY < 0 ? -SVY : SVY) * 3 / 8
              : (SVY < 0 ? -SVY : SVY) + (SVX < 0 ? -SVX : SVX) * 3 / 8))
        ((d > VMAX)) && ((SVX = SVX * VMAX / d, SVY = SVY * VMAX / d))
        ((SX += SVX, SY += SVY)); wrap SX SY
        ((COOL)) && ((COOL--))
        if ((KFIRE && !COOL)); then
            for ((i = 0; i < SHOTS; i++)); do ((BL[i] + 0)) || break; done
            if ((i < SHOTS)); then
                ((BX[i] = SX + NOSE * 256 * SIN[k] / 4096, BY[i] = SY - NOSE * 256 * SIN[(k + 16) & 63] / 4096,
                  BVX[i] = SVX + SHOTV * SIN[k] / 4096, BVY[i] = SVY - SHOTV * SIN[(k + 16) & 63] / 4096,
                  BL[i] = SHOTLIFE, COOL = 3, NFIRED++))
                wrap "BX[i]" "BY[i]"
            fi
        fi
        ((KHYPER)) && ((HYP = HYPT, FLAME = 0, NJUMPED++))
    elif ((MODE == 1 && SHIPS > 0)); then         # a new ship in the middle, when it is clear there
        if ((DEAD > 0)); then ((DEAD--))
        else
            hit=0
            for i in ${!RS[@]}; do
                ((RS[i])) || continue
                apart ${RX[i]} ${RY[i]} $((WW / 2)) $((WH / 2))
                ((DX * DX + DY * DY < 150 * 150)) && { hit=1; break; }
            done
            if ((US)); then apart $UX $UY $((WW / 2)) $((WH / 2)); ((DX * DX + DY * DY < 150 * 150)) && hit=1; fi
            if ((!hit || ++WAIT > 300)); then
                ((SX = WW / 2, SY = WH / 2, SVX = 0, SVY = 0, SA = 0, SAF = 0, SW = 0, ALIVE = 1, HYP = 0, COOL = 0))
            fi
        fi
    fi
    ((MODE == 2 && OVERT > 0)) && ((OVERT--))
    # the rest moves
    for i in ${!RS[@]}; do
        ((RS[i] && (RX[i] += RVX[i], RY[i] += RVY[i],
                    RX[i] < 0 ? (RX[i] += WW) : (RX[i] >= WW ? (RX[i] -= WW) : 0),
                    RY[i] < 0 ? (RY[i] += WH) : (RY[i] >= WH ? (RY[i] -= WH) : 0))))
    done
    for i in ${!BL[@]}; do
        ((BL[i] && (BX[i] += BVX[i], BY[i] += BVY[i], BL[i]--,
                    BX[i] < 0 ? (BX[i] += WW) : (BX[i] >= WW ? (BX[i] -= WW) : 0),
                    BY[i] < 0 ? (BY[i] += WH) : (BY[i] >= WH ? (BY[i] -= WH) : 0))))
    done
    for i in ${!QL[@]}; do
        ((QL[i] && (QX[i] += QVX[i], QY[i] += QVY[i], QL[i]--,
                    QX[i] < 0 ? (QX[i] += WW) : (QX[i] >= WW ? (QX[i] -= WW) : 0),
                    QY[i] < 0 ? (QY[i] += WH) : (QY[i] >= WH ? (QY[i] -= WH) : 0))))
    done
    for i in ${!PL[@]}; do
        ((PL[i] && (PX[i] += PVX[i], PY[i] += PVY[i], PL[i]--,
                    PX[i] < 0 ? (PX[i] += WW) : (PX[i] >= WW ? (PX[i] -= WW) : 0),
                    PY[i] < 0 ? (PY[i] += WH) : (PY[i] >= WH ? (PY[i] -= WH) : 0))))
    done
    saucer
    # what hits what
    for i in ${!BL[@]}; do                         # the ship's shots
        ((BL[i])) || continue
        hit_rock ${BX[i]} ${BY[i]} 0 && { points ${RPTS[RS[HIT]]}; break_rock $HIT; BL[i]=0; }
        if ((BL[i] && US)); then
            apart ${BX[i]} ${BY[i]} $UX $UY
            ((DX * DX + DY * DY < UR[US] * UR[US])) &&
                { points ${UPTS[US]}; sparks $UX $UY 16; US=0; BL[i]=0; next_saucer; }
        fi
    done
    for i in ${!QL[@]}; do                         # the saucer's
        ((QL[i])) || continue
        hit_rock ${QX[i]} ${QY[i]} 0 && { break_rock $HIT; QL[i]=0; }
        if ((QL[i] && ALIVE && !HYP)); then
            apart ${QX[i]} ${QY[i]} $SX $SY
            ((DX * DX + DY * DY < SHIPR * SHIPR)) && { QL[i]=0; lose_ship; }
        fi
    done
    if ((ALIVE && !HYP)); then                     # the ship
        hit_rock $SX $SY $SHIPR && { points ${RPTS[RS[HIT]]}; break_rock $HIT; lose_ship; }
        if ((ALIVE && US)); then
            apart $SX $SY $UX $UY
            ((r = UR[US] + SHIPR, DX * DX + DY * DY < r * r)) &&
                { points ${UPTS[US]}; sparks $UX $UY 16; US=0; next_saucer; lose_ship; }
        fi
    fi
    if ((US)) && hit_rock $UX $UY ${UR[US]}; then  # the saucer and a rock
        break_rock $HIT; sparks $UX $UY 16; US=0; next_saucer
    fi
    # a cleared field: the next wave, a moment later
    if ((NROCKS == 0 && MODE != 2)); then
        if ((++CLEAR >= 90)); then CLEAR=0; ((MODE == 1)) && wave || { WAVE=0; wave; WAVE=0; }; fi
    fi
}

next_saucer() { # the time to the next saucer
    rnd; ((UTIME = 400 + RN % 500 - 40 * WAVE, UTIME < 150 && (UTIME = 150)))
}
saucer() { # a saucer comes, crosses and goes, turning up or down now and then, firing
    local -i k best d i dx dy err
    if ((!US)); then
        ((MODE == 1 && ALIVE)) || return
        ((--UTIME > 0)) && return
        rnd
        if ((SCORE >= 40000)); then US=2
        elif ((SCORE >= 10000)); then ((US = RN % 4 ? 2 : 1))
        else ((US = RN % 4 ? 1 : 2)); fi
        rnd; ((UY = RN % WH))
        rnd
        if ((RN & 1)); then ((UX = 0, UVX = UV[US])); else ((UX = WW - 1, UVX = -UV[US])); fi
        ((UVY = 0, UFT = UFIRE[US], UTURN = 40))
        return
    fi
    ((UX += UVX, UY += UVY, UY < 0 ? (UY += WH) : (UY >= WH ? (UY -= WH) : 0)))
    if ((UX < 0 || UX >= WW)); then US=0; next_saucer; return; fi
    if ((--UTURN <= 0)); then rnd; ((UVY = (RN % 3 - 1) * 384, UTURN = 40)); fi
    if ((--UFT <= 0)); then
        ((UFT = UFIRE[US]))
        if ((US == 2 && ALIVE && !HYP)); then       # the small one aims: the direction nearest the ship's
            apart $SX $SY $UX $UY
            best=-1
            for ((i = 0; i < 64; i++)); do
                ((d = DX * SIN[i] - DY * SIN[(i + 16) & 63], best < 0 || d > dx)) && ((best = i, dx = d))
            done
            ((err = 6 - SCORE / 8000, err < 1 && (err = 1)))
            rnd; ((k = (best + RN % (2 * err + 1) - err) & 63))
        else
            rnd; ((k = RN & 63))
        fi
        for ((i = 0; i < 2; i++)); do ((QL[i] + 0)) || break; done
        ((i < 2)) && ((QX[i] = UX, QY[i] = UY, QVX[i] = UBV * SIN[k] / 4096, QVY[i] = -UBV * SIN[(k + 16) & 63] / 4096,
                       QL[i] = UBLIFE))
    fi
}

# ---- the terminal ------------------------------------------------------------------------------------------
layout() { # the field: the whole terminal but the top line; the world as wide as that makes it
    local -i oldw=WW
    IFS=' ' read -r ROWS COLS < <(stty size 2>/dev/null)
    ((ROWS > 0 && COLS > 0)) || { ROWS=24 COLS=80; }
    ((FW = 2 * COLS, FH = 4 * (ROWS - 1), WW = WH * FW / FH))
    local -i i
    if ((oldw != WW)); then                        # the world reshaped: places along it kept in proportion
        for i in ${!RS[@]}; do ((RX[i] = RX[i] * WW / oldw)); done
        for i in ${!BL[@]}; do ((BX[i] = BX[i] * WW / oldw)); done
        for i in ${!QL[@]}; do ((QX[i] = QX[i] * WW / oldw)); done
        for i in ${!PL[@]}; do ((PX[i] = PX[i] * WW / oldw)); done
        ((SX = SX * WW / oldw, UX = UX * WW / oldw))
    fi
    make_shapes
}

STATUS=''
KEYHINT=$'\xe2\x86\x90\xe2\x86\x92 turn  \xe2\x86\x91 thrust  Space fire  \xe2\x86\x93 jump  P stop'
status() { # the top line (with ROCKS_STATS: the frame, the keys taken, the shots fired and the jumps)
    local s k=-
    printf -v s 'SCORE %-7d SHIPS %-2d WAVE %-3d BEST %d' $SCORE $SHIPS $WAVE $BEST
    if ((STATS)); then
        ((KTURN < 0)) && k=L; ((KTURN > 0)) && k=R; ((KTHRUST)) && k+=T || k+=-
        s+="  F$FRAMES $k a$SA fired $NFIRED jumped $NJUMPED"
    fi
    ((COLS >= ${#s} + 48)) && s+="$(printf '%*s' $((COLS - ${#s} - 45)) '')$KEYHINT"
    [[ $s == "$STATUS" ]] && return
    STATUS=$s
    printf '\e[1;1H\e[2K\e[7m%s\e[0m' "$s"
}

MSG='' MSGSHOWN=''
render() { # the frame's dots to the terminal: only the cells that changed; a message over them
    local out='' c
    local -i v col last=-2
    for c in ${!CUR[@]} ${!SHOWN[@]}; do
        ((v = ${CUR[c]:-0}, v == ${SHOWN[c]:--1})) && continue
        if ((v)); then SHOWN[c]=v; else unset 'SHOWN[c]'; fi
        ((c == last + 1 && c % COLS)) || out+=$'\e['"$((c / COLS + 2));$((c % COLS + 1))H"
        out+=${BR[v]}
        last=c
    done
    if [[ $MSGSHOWN != "$MSG" ]]; then             # the old message's cells drawn again
        for ((c = (ROWS / 2 - 3) * COLS; c < (ROWS / 2 + 1) * COLS; c++)); do SHOWN[c]=-1; done
        MSGSHOWN=$MSG
    fi
    [[ -n $out ]] && printf '%s' "$out"
    status
    [[ -n $MSG ]] && message "$MSG"
}
message() { # lines over the middle of the field, | between them
    local IFS='|' l w
    local -a ls=($1)
    local -i r=$((ROWS / 2 - 1))
    for l in "${ls[@]}"; do                       # (the width in characters: UTF-8's continuation bytes not counted)
        w=${l//[$'\x80'-$'\xbf']/}
        printf '\e[%d;%dH\e[1m%s\e[0m' $((r++)) $(((COLS - ${#w}) / 2 + 1)) "$l"
    done
}
redraw() { SHOWN=(); STATUS=''; MSGSHOWN=''; printf '\e[0m\e[H\e[2J'; }

# ---- the keys ---------------------------------------------------------------------------------------------
# With the kitty keyboard protocol a key is down from its press to its release (and for a frame at least);
# without it each key counts as down for the HOLD frames after it came (its auto-repeat keeps it down): so many
# frames, not so long, that a press turns or spins the ship the same each time. Fire and hyperspace go by presses.
declare -A KEYS=([left]=left [a]=left [right]=right [d]=right [up]=thrust [w]=thrust [space]=fire [f]=fire
                 [down]=hyper [s]=hyper)
declare -Ai DOWN=() UNTIL=() TAPPED=()
declare -i KITTY=0 HOLD=4 PAUSED=0 GO=0 QUIT=0 PFIRE=0 PHYPER=0 NOW=0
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
    local k=$1 what
    [[ $k == ' ' ]] && k=space
    what=${KEYS[$k]:-}
    if [[ -n $what ]]; then
        (($2 != 3)) && [[ $what == fire ]] && PFIRE=1       # a shot a press, or as the key repeats
        if (($2 == 1)) || ((!KITTY && $2 != 3)); then
            [[ $what == hyper ]] && PHYPER=1
            [[ $what == left ]] && { unset 'DOWN[right]' 'UNTIL[right]' 'TAPPED[right]'; }
            [[ $what == right ]] && { unset 'DOWN[left]' 'UNTIL[left]' 'TAPPED[left]'; }
        fi
        if ((KITTY)); then
            if (($2 == 3)); then unset "DOWN[$what]"; else DOWN[$what]=1 TAPPED[$what]=1; fi
        else
            UNTIL[$what]=FRAMES+HOLD
        fi
        [[ $what == fire ]] && (($2 == 1)) && GO=1
        return
    fi
    case $k in
        p) (($2 == 1)) && PAUSED=1 GO=1 ;;
        enter) (($2 == 1)) && GO=1 ;;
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
take_keys() { # KTURN, KTHRUST, KFIRE, KHYPER for this frame
    local k
    local -A on=()
    if ((KITTY)); then
        for k in "${!DOWN[@]}" "${!TAPPED[@]}"; do on[$k]=1; done
        TAPPED=()
    else
        for k in "${!UNTIL[@]}"; do if ((UNTIL[$k] > FRAMES)); then on[$k]=1; else unset "UNTIL[$k]"; fi; done
    fi
    ((KTURN = ${on[right]:-0} - ${on[left]:-0}, KTHRUST = ${on[thrust]:-0}, KFIRE = PFIRE, KHYPER = PHYPER,
      PFIRE = 0, PHYPER = 0))
}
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
    DOWN=() UNTIL=() TAPPED=()
    GO=0
    while ((!QUIT)); do
        key_within_us 200000 || continue
        read_keys
        ((GO)) && break
    done
    PAUSED=0 GO=0 PFIRE=0 PHYPER=0 DOWN=() UNTIL=() TAPPED=()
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
declare -i RESIZED=0 NEXTF=0 T0=0 BUSY=0 NF=0 STATS=${ROCKS_STATS:-0}
stty_g=''

play() {
    local -i behind
    init_braille
    load_best
    layout
    redraw
    ((MODE = 0)); WAVE=0; wave; WAVE=0
    MSG="R O C K S|$KEYHINT|Space - play   Esc - the end"
    now_us; NEXTF=NOW
    while ((!QUIT)); do
        if ((RESIZED)); then RESIZED=0; layout; redraw; fi
        read_keys
        if ((PAUSED)); then
            ((MODE == 1)) && { message 'stopped - P goes on'; wait_go; redraw; now_us; NEXTF=NOW; continue; }
            PAUSED=0
        fi
        if ((MODE != 1 && GO && (MODE == 0 || OVERT == 0))); then
            GO=0; save_best; new_game; MSG=''; DOWN=() UNTIL=() TAPPED=(); PFIRE=0
        fi
        GO=0
        take_keys
        ((MODE == 1)) || ((KTURN = KTHRUST = KFIRE = KHYPER = 0))
        ((STATS)) && now_us && ((T0 = NOW))
        step
        if ((MODE == 2)); then
            ((OVERT == 59)) && save_best
            MSG="G A M E   O V E R|score $SCORE|"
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
# ROCKS_TEST=1: the game on a script, a line a command: "size COLSxROWS", "seed n", "new" (a game), "clear"
# (no rocks, shots, sparks or saucer), "rock size x y vx vy", "ship x y angle", "saucer size x y vx vy",
# "set name value", "f n keys" (n frames with keys: l r t (held), f h (pressed every frame)), "draw" (the
# dots of the frame as cells: "D" and "cell value" pairs). After each frame: "F frame mode score ships wave
# best | ship alive hyp x y angle vx vy spin | rocks n size x y ... | shots n x y ... | saucer size x y | its
# shots n". Places in units, speeds in 1/256, the angle in 1/256 of a turn, the spin in 1/65536 a frame.
test_state() {
    local s i
    printf -v s 'F %d %d %d %d %d %d | ship %d %d %d %d %d %d %d %d | rocks %d' $FRAMES $MODE $SCORE $SHIPS $WAVE \
        $BEST $ALIVE $HYP $((SX >> 8)) $((SY >> 8)) $SA $SVX $SVY $SW $NROCKS
    for i in ${!RS[@]}; do ((RS[i])) && s+=" ${RS[i]} $((RX[i] >> 8)) $((RY[i] >> 8))"; done
    local -i n=0
    for i in ${!BL[@]}; do ((BL[i])) && ((n++)); done
    s+=" | shots $n"
    for i in ${!BL[@]}; do ((BL[i])) && s+=" $((BX[i] >> 8)) $((BY[i] >> 8))"; done
    s+=" | saucer $US $((UX >> 8)) $((UY >> 8))"
    n=0
    for i in ${!QL[@]}; do ((QL[i])) && ((n++)); done
    echo "$s | its shots $n"
}
test_main() {
    local l w keys
    local -i n i
    stty() { echo "$ROWS $COLS"; }
    layout
    while IFS= read -r l; do
        set -- $l
        case ${1:-} in
            size) COLS=${2%x*} ROWS=${2#*x}; layout ;;
            seed) SEED=$2 ;;
            new) new_game ;;
            clear) RX=() RY=() RVX=() RVY=() RS=() RK=() BL=() QL=() PL=(); US=0 NROCKS=0 ;;
            rock) for ((i = 0; ${RS[i]:-0}; i++)); do :; done
                  ((RS[i] = $2, RK[i] = 0, RX[i] = $3 * 256, RY[i] = $4 * 256, RVX[i] = $5, RVY[i] = $6, NROCKS++)) ;;
            ship) ((SX = $2 * 256, SY = $3 * 256, SA = $4, SAF = SA << 8, SW = 0, SVX = 0, SVY = 0, ALIVE = 1, HYP = 0,
                    COOL = 0)) ;;
            saucer) ((US = $2, UX = $3 * 256, UY = $4 * 256, UVX = $5, UVY = $6, UFT = UFIRE[US], UTURN = 40)) ;;
            set) printf -v "$2" '%d' "$3" ;;
            f) n=$2 keys=${3:-}
               while ((n-- > 0)); do
                   ((KTURN = 0, KTHRUST = 0, KFIRE = 0, KHYPER = 0))
                   [[ $keys == *l* ]] && ((KTURN--)); [[ $keys == *r* ]] && ((KTURN++))
                   [[ $keys == *t* ]] && KTHRUST=1; [[ $keys == *f* ]] && KFIRE=1; [[ $keys == *h* ]] && KHYPER=1
                   step
                   test_state
               done ;;
            draw) picture; w='D'; for i in ${!CUR[@]}; do w+=" $i ${CUR[i]}"; done; echo "$w" ;;
        esac
    done
}

main() {
    if ((TEST)); then test_main; exit 0; fi
    [[ -t 0 && -t 1 ]] || { echo "rocks needs a terminal"; exit 1; }
    [[ -n ${EPOCHREALTIME:-} ]] || { echo "bash 5 or newer is needed (EPOCHREALTIME)"; exit 1; }
    local rows cols
    IFS=' ' read -r rows cols < <(stty size 2>/dev/null)
    ((${rows:-24} >= 24 && ${cols:-80} >= 80)) ||
        { echo "Terminal should be at least 80x24, current size is ${cols}x${rows}"; exit 1; }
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
