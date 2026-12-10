#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev

# Corral: a game in the manner of the 1981 arcade game Qix, written in pure bash, drawn in braille dots
#
# Not a port: written from the genre's rules; the numbers and the rest are this game's own. A field, empty but
# for a tangle of lines whirling about in it. The marker runs along the field's edges; with a draw key held it
# leaves them and draws a line across the field, and when the line reaches an edge again, the part of the field
# without the tangle in it is claimed - drawn fast, a point a dot; drawn slow (at half the speed), two. The
# tangle touching the line being drawn, a spark running along the edges reaching the marker, or the fuse that
# burns along the line while the marker stands still reaching it, costs a life. A level is done with 75% of the
# field claimed (1000 points for each percent more), or when a line parts two tangles (10000). Three lives; two
# tangles from the third level; a spark more every 20 seconds of a level, up to six, and all faster each level.
#
# The field is 160 by 92 dots, two by four to a character: 80x24 characters, or twice as many with each dot
# drawn as four. 30 frames a second.
#
# Keys: the arrows or W A S D move, Space draws fast, Z draws slow; P stops and goes on, Esc ends. The best score
# is kept in ~/.corral.

set -u
export LC_ALL=C

usage() {
    echo "usage: $0 [-l] [-s seed] [-h]"
    echo "  -l       the keys as a terminal sends them (by default the kitty keyboard protocol is used where the"
    echo "           terminal has it: a key is held as long as it is). Then on an edge a direction key moves the"
    echo "           marker for 4 frames, its auto-repeat on; a draw key readies a line; and off the edges the"
    echo "           marker goes on the way it was sent until it reaches one"
    echo "  -s seed  the same tangles and sparks for the same keys at the same moments"
    echo "  -h       this"
    echo "keys: the arrows or W A S D move, Space draws fast, Z draws slow (two points a dot); P stops and goes on;"
    echo "      Space or Enter begins a game; Esc or Ctrl-C ends it; Ctrl-Z suspends it"
    exit 0
}

declare -i LEGACY=0 SEED=0 SEEDSET=0
while getopts ":ls:h" opt; do
    case $opt in
        l) LEGACY=1 ;;
        s) [[ $OPTARG =~ ^[0-9]{1,9}$ ]] || usage; SEED=10#$OPTARG SEEDSET=1 ;;
        *) usage ;;
    esac
done

BEST_FILE=${HOME:-.}/.corral
# For tests: CORRAL_TEST=1 runs the game on a script from stdin, without a terminal or a clock (see test_main).
TEST=${CORRAL_TEST:-0}

# ---- numbers --------------------------------------------------------------------------------------------
# The field: GW x GH dots, its rim an edge. Speeds in 1/256 of a dot a frame.
declare -i GW=160 GH=92 AREA TARGET=75 FRAME=33333
((AREA = (GW - 2) * (GH - 2)))
declare -i MFAST=320 MSLOW=160                  # the marker: on an edge or drawing fast; drawing slow
declare -i STILLT=12 FUSEV=96                   # the fuse: lit after so many frames standing still; its speed
declare -i NSEG=6 TSAMPLE=3 QMAX=30             # a tangle: its lines shown, one every TSAMPLE frames; its longest
declare -i TV0=192 TVSTEP=16                    # its ends' top speed (each way), on the first level; more a level
declare -i SPV0=208 SPVSTEP=16 SPVMAX=320       # sparks' speed
declare -i SPARKT=600 SPARKMAX=6 SPLITBONUS=10000 LIVES0=3
declare -i DEADT=45 CLEART=90                   # frames: a lost life, a level done

declare -i RN=0
rnd() { ((SEED = (SEED * 1103515245 + 12345) & 0x7fffffff, RN = SEED >> 8)); }    # RN: 0 to 8388607

# ---- the state ------------------------------------------------------------------------------------------
declare -a ROW=()                               # the field, a string a row (see init_field)
declare -ai PXS=() PYS=()                       # the line being drawn: where it left the edge, then its dots
declare -i MX=0 MY=0 MACC=0 DRAWING=0 SLOWLINE=0 STILL=0 FUSE=-1 FUSEACC=0 KILL=0 XX=0 XY=0
declare -i SCORE=0 BEST=0 LIVES=0 LEVEL=1 OPEN=0 PCT=0 MODE=0 FRAMES=0 DEAD=0 CLEAR=0 OVERT=0 LTIME=0 MSGT=0
declare -i NT=1 TVMAX=128 TSTEPS=1 SPV=208 PENDING=0 SPWAIT=0 HANDNEXT=1 TFROZEN=0 SFROZEN=0
declare -ai TX=() TY=() TVX=() TVY=()           # the tangles' ends (tangle t's: 2t, 2t + 1), in 1/256 of a dot
declare -a TRG=() TRP=()                        # their last lines (tangle t's at t * NSEG ...): the dots (y * GW
declare -ai THEAD=() QSET=()                    # + x), the cells ("cell:dots"); the newest's slot; lines a dot
declare -ai KX=() KY=() KD=() KH=() KACC=() KON=()  # sparks: place, heading (1 up, 2 right, 3 down, 4 left),
declare -ai DX=(0 0 1 0 -1) DY=(0 -1 0 1 0)         # hand (1: keeps the open field to its right, -1 left), on
declare -i KDIR=0 KDRAW=0                       # the keys as the frame takes them: a direction; 1 fast, 2 slow
declare -i EX=0 EY=0 EHIT=0 RHIT=0 PA=0
RG='' RP=''
QS=''
printf -v QS '%*s' $GW ''; QS=${QS// /q}

init_field() { # O open, L an edge (a line by the open field), l a line no more by it, F S claimed (fast,
    local open line                             # slow), D E the line being drawn (fast, slow; q: filling)
    local -i y
    printf -v line '%*s' $GW ''; line=${line// /L}
    printf -v open '%*s' $((GW - 2)) ''; open=L${open// /O}L
    ROW=()
    for ((y = 0; y < GH; y++)); do ROW[y]=$open; done
    ROW[0]=$line ROW[GH-1]=$line
    ((OPEN = AREA, PCT = 0))
}
setc() { local r=${ROW[$2]}; ROW[$2]=${r:0:$1}$3${r:$1+1}; }    # setc X Y CHARACTER
CH=''
chr() { CH=''; (($1 >= 0 && $1 < GW && $2 >= 0 && $2 < GH)) && CH=${ROW[$2]:$1:1}; return 0; }  # chr X Y: CH

# ---- drawing --------------------------------------------------------------------------------------------
# A cell's attribute: its dots | a colour << 8 | a background << 12. The field's own dots (lines, claimed
# ground) are STATIC, made again where the field changes; the tangles, sparks, marker and fuse are drawn anew
# each frame (DYN, their colour DYNF: the highest wins the cell). Only the cells that changed are sent.
declare -ai DOT=(1 8 2 16 4 32 64 128) PB=() STATIC=() SHOWN=() DYN=() DYNF=() PREV=() DIRTY=()
declare -a BR=() SG=()
declare -A PAT=()
declare -i ROWS=24 COLS=80 S=1 BASE=0 FR=23 FC=80
# colours: 1 a slow line being drawn, 2 a fast one, 3-5 tangles, 6 the fuse, 7 sparks, 8 the marker, 9 a loss;
# backgrounds: 1 claimed fast, 2 slow
FGC=('' 31 36 95 92 96 91 93 97 93)
BGC=('' 44 41)
init_braille() { # BR[v]: the braille character of dots v, as UTF-8 bytes (U+2800 + v); SG: the colours
    local -i v f b
    local s
    for ((v = 1; v < 256; v++)); do
        printf -v 'BR[v]' "\\xe2\\x$(printf %x $((0xa0 + (v >> 6))))\\x$(printf %x $((0x80 + (v & 63))))"
    done
    BR[0]=' '
    for ((b = 0; b < 3; b++)); do
        for ((f = 0; f < 10; f++)); do
            s=$'\e[0'; ((f)) && s+=";${FGC[f]}"; ((b)) && s+=";${BGC[b]}"
            SG[f + 16 * b]=${s}m
        done
    done
}

layout() { # the field in the middle of the terminal, under the top line; each dot as four where room
    IFS=' ' read -r ROWS COLS < <(stty size 2>/dev/null)
    ((ROWS > 0 && COLS > 0)) || { ROWS=24 COLS=80; }
    ((S = COLS >= GW && 4 * (ROWS - 1) >= 2 * GH ? 2 : 1))
    ((FC = GW * S / 2, FR = GH * S / 4))
    local -i r=$(((ROWS - 1 - FR) / 2)) c=$(((COLS - FC) / 2))
    ((BASE = (r > 0 ? r : 0) * COLS + (c > 0 ? c : 0)))
    if ((S == 1)); then PB=("${DOT[@]}"); else PB=(27 0 0 0 228 0 0 0); fi
    PAT=() STATIC=() DIRTY=()
    replot
    [[ ${#ROW[@]} -eq GH ]] && static_rows 0 $((GH - 1))
    return 0
}

pattern() { # PA: the attribute of a cell whose dots are the characters $1 (S 1: four rows of two; S 2: two of one)
    local p=$1 ch
    local -i k n=${#1} dots=0 fg=0 bits fill=0 slow=0 open=0
    for ((k = 0; k < n; k++)); do
        ch=${p:k:1}
        ((bits = S == 1 ? DOT[k] : (k ? 228 : 27)))
        case $ch in
            L|l) ((dots |= bits)) ;;
            D) ((dots |= bits, fg = 2)) ;;
            E) ((dots |= bits, fg < 1 && (fg = 1))) ;;
            F) ((fill++)) ;;
            S) ((slow++)) ;;
            O) ((open++)) ;;
        esac
    done
    ((PA = dots | fg << 8))
    ((fill + slow && fill + slow >= open)) && ((PA |= (fill >= slow ? 1 : 2) << 12))
    PAT[$p]=$PA
}
static_cell() { # static_cell R C: the cell in the field's row R, column C made again
    local -i r=$1 c=$2 i y a
    local p
    if ((S == 1)); then
        ((y = 4 * r)); p=${ROW[y]:2*c:2}${ROW[y+1]:2*c:2}${ROW[y+2]:2*c:2}${ROW[y+3]:2*c:2}
    else
        ((y = 2 * r)); p=${ROW[y]:c:1}${ROW[y+1]:c:1}
    fi
    a=${PAT[$p]:--1}; ((a < 0)) && { pattern "$p"; a=PA; }
    ((i = BASE + r * COLS + c))
    ((a == ${STATIC[i]:-0})) && return 0
    if ((a)); then STATIC[i]=a; else unset 'STATIC[i]'; fi
    DIRTY[i]=1
}
static_dot() { static_cell $(($2 * S >> 2)) $(($1 * S >> 1)); }   # static_dot X Y: the cell of a dot
static_rows() { # static_rows Y0 Y1 [X0 X1]: the cells over the field's rows Y0 to Y1 (columns X0 to X1) made again
    local -i r r1 c c0 c1 y i a
    local p s0 s1 s2 s3
    ((r = $1 * S >> 2, r1 = $2 * S >> 2, c0 = ${3:-0} * S >> 1, c1 = ${4:-$((GW - 1))} * S >> 1))
    for ((; r <= r1; r++)); do
        if ((S == 1)); then ((y = 4 * r)); s0=${ROW[y]} s1=${ROW[y+1]} s2=${ROW[y+2]} s3=${ROW[y+3]}
        else ((y = 2 * r)); s0=${ROW[y]} s1=${ROW[y+1]}; fi
        for ((c = c0; c <= c1; c++)); do
            if ((S == 1)); then p=${s0:2*c:2}${s1:2*c:2}${s2:2*c:2}${s3:2*c:2}; else p=${s0:c:1}${s1:c:1}; fi
            a=${PAT[$p]:--1}; ((a < 0)) && { pattern "$p"; a=PA; }
            ((i = BASE + r * COLS + c))
            ((a == ${STATIC[i]:-0})) && continue
            if ((a)); then STATIC[i]=a; else unset 'STATIC[i]'; fi
            DIRTY[i]=1
        done
    done
}
static_all() { # the whole field made again (the cells that had anything drawn again too)
    local c
    for c in ${!STATIC[@]}; do DIRTY[c]=1; done
    STATIC=()
    static_rows 0 $((GH - 1))
}

plot() { # plot X Y COLOUR: a dot of this frame's tangles, sparks, marker, fuse
    local -i x=$1 y=$2 k=$3 c
    ((x >= 0 && x < GW && y >= 0 && y < GH)) || return 0
    ((c = BASE + (y * S >> 2) * COLS + (x * S >> 1), DYN[c] |= PB[(y * S & 3) * 2 + (x * S & 1)],
      DYNF[c] < k && (DYNF[c] = k)))
}
raster() { # raster X0 Y0 X1 Y1: a line's dots: RG (y * GW + x), RP (cell:dots); RHIT 0 all open, 1 a line or
    local -i x=$1 y=$2 x1=$3 y1=$4 dx dy sx sy err e2 c   # claimed ground on it, 2 the line being drawn
    local ch
    RG='' RP='' RHIT=0
    ((dx = x1 - x, dx < 0 && (dx = -dx), sx = x < x1 ? 1 : -1, dy = y1 - y, dy > 0 && (dy = -dy),
      sy = y < y1 ? 1 : -1, err = dx + dy))
    while :; do
        ch=${ROW[y]:x:1}
        if [[ $ch != O ]]; then if [[ $ch == [DE] ]]; then RHIT=2; elif ((RHIT == 0)); then RHIT=1; fi; fi
        ((c = BASE + (y * S >> 2) * COLS + (x * S >> 1)))
        RG+=" $((y * GW + x))" RP+=" $c:${PB[(y * S & 3) * 2 + (x * S & 1)]}"
        ((x == x1 && y == y1)) && break
        ((e2 = 2 * err, e2 >= dy && (err += dy, x += sx), e2 <= dx && (err += dx, y += sy)))
    done
}
replot() { # the tangles' lines' cells again, for a new layout
    local -i i g c x y
    local out
    for i in ${!TRG[@]}; do
        out=''
        for g in ${TRG[i]}; do
            ((x = g % GW, y = g / GW, c = BASE + (y * S >> 2) * COLS + (x * S >> 1)))
            out+=" $c:${PB[(y * S & 3) * 2 + (x * S & 1)]}"
        done
        TRP[i]=$out
    done
}

picture() { # this frame's tangles, sparks, fuse and marker
    local -i t k i c b col r
    local it
    DYN=() DYNF=()
    for ((t = 0; t < NT; t++)); do
        for ((k = 0; k < NSEG; k++)); do
            ((i = t * NSEG + (THEAD[t] - k + NSEG) % NSEG, col = 3 + (k + FRAMES / 2) % 3))
            for it in ${TRP[i]:-}; do
                ((c = ${it%:*}, DYN[c] |= ${it#*:}, DYNF[c] < col && (DYNF[c] = col)))
            done
        done
    done
    for i in ${!KON[@]}; do
        ((KON[i])) || continue
        plot ${KX[i]} ${KY[i]} 7
        if ((FRAMES & 2)); then
            plot $((KX[i] - 1)) $((KY[i] - 1)) 7; plot $((KX[i] + 1)) $((KY[i] + 1)) 7
            plot $((KX[i] - 1)) $((KY[i] + 1)) 7; plot $((KX[i] + 1)) $((KY[i] - 1)) 7
        else
            plot $((KX[i] - 1)) ${KY[i]} 7; plot $((KX[i] + 1)) ${KY[i]} 7
            plot ${KX[i]} $((KY[i] - 1)) 7; plot ${KX[i]} $((KY[i] + 1)) 7
        fi
    done
    ((MODE == 1)) || return 0
    if ((DEAD)); then                           # a life lost: eight rays flying out
        for ((r = (DEADT - DEAD) / 2 + 1, i = r - 4; r > 0 && r > i; r -= 2)); do
            for k in 1 2 3 4; do
                plot $((XX + DX[k] * r)) $((XY + DY[k] * r)) 9
                plot $((XX + (DX[k] + DX[k % 4 + 1]) * r * 2 / 3)) $((XY + (DY[k] + DY[k % 4 + 1]) * r * 2 / 3)) 9
            done
        done
        return 0
    fi
    if ((DRAWING && FUSE > 0 && FUSE < ${#PXS[@]})); then
        ((i = FUSE)); plot ${PXS[i]} ${PYS[i]} 6
        for k in 1 2 3 4; do plot $((PXS[i] + DX[k])) $((PYS[i] + DY[k])) 6; done
    fi
    plot $MX $MY 8
    for k in 1 2 3 4; do plot $((MX + DX[k])) $((MY + DY[k])) 8; done
}

STATUS=''
KEYHINT=$'\xe2\x86\x90\xe2\x86\x91\xe2\x86\x92\xe2\x86\x93 move  Space draw  Z slow draw  P stop'
status() { # the top line (with CORRAL_STATS: the frame, the keys taken, the line's length, the fuse)
    local s
    printf -v s 'SCORE %-7d LIVES %d  LEVEL %-2d %3d%% of %d%%  BEST %d' $SCORE $LIVES $LEVEL $PCT $TARGET $BEST
    if ((!KITTY && LDRAW && !DRAWING && MODE == 1)); then ((LDRAW == 1)) && s+='  DRAW' || s+='  DRAW SLOW'; fi
    ((STATS)) && s+="  F$FRAMES d$KDIR k$KDRAW n${#PXS[@]} f$FUSE x$MX y$MY"
    if ((COLS >= ${#s} + 46)); then s+="$(printf '%*s' $((COLS - ${#s} - 42)) '')$KEYHINT"; else s=${s:0:COLS-1}; fi
    [[ $s == "$STATUS" ]] && return
    STATUS=$s
    printf '\e[1;1H\e[2K\e[7m%s\e[0m' "$s"
}

MSG='' MSGSHOWN=''
render() { # the cells that changed to the terminal; a message over them
    local out='' c
    local -i v d last=-2 sg=-1
    if [[ $MSGSHOWN != "$MSG" ]]; then          # the old message's cells drawn again
        for ((c = (ROWS / 2 - 3) * COLS; c < (ROWS / 2 + 1) * COLS; c++)); do SHOWN[c]=-1 DIRTY[c]=1; done
        MSGSHOWN=$MSG
    fi
    for c in ${!DIRTY[@]} ${!DYN[@]} ${!PREV[@]}; do
        ((v = ${STATIC[c]:-0}, d = ${DYN[c]:-0}, d && (v = (v & ~0xfff) | d | DYNF[c] << 8 | (v & 0xff)),
          v == ${SHOWN[c]:-0})) && continue
        if ((v)); then SHOWN[c]=v; else unset 'SHOWN[c]'; fi
        ((c == last + 1 && c % COLS)) || out+=$'\e['"$((c / COLS + 2));$((c % COLS + 1))H"
        ((v >> 8 == sg)) || { out+=${SG[v >> 8]}; ((sg = v >> 8)); }
        out+=${BR[v & 255]}
        last=c
    done
    DIRTY=() PREV=()
    for c in ${!DYN[@]}; do PREV[c]=1; done
    [[ -n $out ]] && printf '%s\e[0m' "$out"
    status
    [[ -n $MSG ]] && message "$MSG"
}
message() { # lines over the middle of the field, | between them
    local IFS='|' l w
    local -a ls=($1)
    local -i r=$((ROWS / 2 - 1))
    for l in "${ls[@]}"; do                     # (the width in characters: UTF-8's continuation bytes not counted)
        w=${l//[$'\x80'-$'\xbf']/}
        printf '\e[%d;%dH\e[1m%s\e[0m' $((r++)) $(((COLS - ${#w}) / 2 + 1)) "$l"
    done
}
redraw() { # the screen cleared, everything sent again
    local c
    SHOWN=() STATUS='' MSGSHOWN=''
    for c in ${!STATIC[@]}; do DIRTY[c]=1; done
    printf '\e[0m\e[H\e[2J'
}

# ---- the game -------------------------------------------------------------------------------------------
points() { ((MODE == 1)) && ((SCORE += $1, SCORE > BEST && (BEST = SCORE))); return 0; }

fill() { # fill X Y: the open dots reachable from (X, Y), four ways, marked q (a row's run at a time)
    local -ai sx=($1) sy=($2)
    local row seg pre run t
    local -i n=1 x y l r ny i
    while ((n > 0)); do
        ((n--, x = sx[n], y = sy[n]))
        row=${ROW[y]}
        [[ ${row:x:1} == O ]] || continue
        t=${row:0:x}; t=${t##*[^O]}; ((l = x - ${#t}))
        t=${row:x}; t=${t%%[^O]*}; ((r = x + ${#t}))
        ROW[y]=${row:0:l}${QS:0:r-l}${row:r}
        for ny in $((y - 1)) $((y + 1)); do
            seg=${ROW[ny]:l:r-l} i=l
            while [[ $seg == *O* ]]; do
                pre=${seg%%O*}; ((i += ${#pre})); seg=${seg:${#pre}}
                ((sx[n] = i, sy[n] = ny, n++))
                run=${seg%%[^O]*}; ((i += ${#run})); seg=${seg:${#run}}
            done
        done
    done
}
edges() { # edges Y0 Y1: lines in those rows no longer by the open field (eight ways) are edges no more
    local -i y=$1 y1=$2 x x0 w
    local row up down rest pre
    ((y < 0 && (y = 0), y1 > GH - 1 && (y1 = GH - 1)))
    for ((; y <= y1; y++)); do
        row=${ROW[y]}
        [[ $row == *L* ]] || continue
        up='' down=''
        ((y > 0)) && up=${ROW[y-1]}
        ((y < GH - 1)) && down=${ROW[y+1]}
        x=0
        while :; do
            rest=${row:x}
            [[ $rest == *L* ]] || break
            pre=${rest%%L*}; ((x += ${#pre}, x0 = x > 0 ? x - 1 : 0, w = x + 2 - x0))
            [[ ${up:x0:w}${row:x0:w}${down:x0:w} == *O* ]] || row=${row:0:x}l${row:x+1}
            ((x++))
        done
        ROW[y]=$row
    done
}
to_edge() { # the marker, if not on an edge, to the nearest one
    local -i r x y
    [[ ${ROW[MY]:MX:1} == L ]] && return 0
    for ((r = 1; r < GW; r++)); do
        for ((y = MY - r; y <= MY + r; y++)); do
            ((y < 0 || y >= GH)) && continue
            for ((x = MX - r; x <= MX + r; x++)); do
                ((x < 0 || x >= GW)) && continue
                [[ ${ROW[y]:x:1} == L ]] && { MX=x MY=y; return 0; }
            done
        done
    done
}

complete() { # the line drawn reached an edge: it is one; the part of the field without the tangle is claimed
    local -i n=${#PXS[@]} k y y0=GH y1=0 x0=GW x1=0 was=OPEN split=0 i g
    local row t fillc=F
    ((SLOWLINE)) && fillc=S
    for ((k = 1; k < n; k++)); do
        setc ${PXS[k]} ${PYS[k]} L
        ((PYS[k] < y0 && (y0 = PYS[k]), PYS[k] > y1 && (y1 = PYS[k]), PXS[k] < x0 && (x0 = PXS[k]),
          PXS[k] > x1 && (x1 = PXS[k])))
    done
    for g in $((TY[0] >> 8 << 16 | TX[0] >> 8)) $((TY[1] >> 8 << 16 | TX[1] >> 8)); do   # from an open end of
        [[ ${ROW[g >> 16]:g & 65535:1} == O ]] && { fill $((g & 65535)) $((g >> 16)); break; }    # the first tangle
    done
    ((NT > 1)) && [[ ${ROW[TY[2] >> 8]:TX[2] >> 8:1} != q ]] && split=1
    OPEN=0
    for ((y = 1; y < GH - 1; y++)); do
        row=${ROW[y]}
        if ((!split)) && [[ $row == *O* ]]; then  # (the claimed rows and columns: their cells to make again)
            t=${row%%O*}; ((${#t} < x0 && (x0 = ${#t})))
            t=${row%O*}; ((${#t} > x1 && (x1 = ${#t})))
            ((y < y0 && (y0 = y), y > y1 && (y1 = y)))
            row=${row//O/$fillc}
        fi
        row=${row//q/O}
        ROW[y]=$row
        t=${row//[^O]/}; ((OPEN += ${#t}))
    done
    ((y0 > y1 && (y0 = y1 = MY), x0 > x1 && (x0 = x1 = MX)))
    edges $((y0 - 1)) $((y1 + 1))
    static_rows $((y0 > 0 ? y0 - 1 : 0)) $((y1 < GH - 1 ? y1 + 1 : GH - 1)) $((x0 > 0 ? x0 - 1 : 0)) \
        $((x1 < GW - 1 ? x1 + 1 : GW - 1))
    points $(((was - OPEN) * (SLOWLINE ? 2 : 1)))
    ((PCT = (AREA - OPEN) * 100 / AREA))
    PXS=() PYS=()
    ((DRAWING = 0, FUSE = -1, STILL = 0, LDRAW = 0))
    for i in ${!KON[@]}; do                     # sparks on lines no longer edges: gone, to come again
        ((KON[i])) && [[ ${ROW[KY[i]]:KX[i]:1} != L ]] && ((KON[i] = 0, PENDING++))
    done
    to_edge
    spark_hit
    ((split || PCT >= TARGET)) && level_done $split
    return 0
}

take_step() { # one dot the way KDIR: 0 if the marker moved
    local -i nx ny n k
    local ch t
    ((nx = MX + DX[KDIR], ny = MY + DY[KDIR]))
    ((nx >= 0 && nx < GW && ny >= 0 && ny < GH)) || return 1
    ch=${ROW[ny]:nx:1}
    if [[ $ch == L ]]; then
        if ((DRAWING)); then
            ((KDRAW)) || return 1
            MX=nx MY=ny
            complete
        else
            MX=nx MY=ny
            spark_hit
        fi
        return 0
    fi
    [[ $ch == O ]] && ((KDRAW)) || return 1
    # not touching the line drawn, but where it comes from
    t=${ROW[ny-1]:nx-1:3}${ROW[ny]:nx-1:3}${ROW[ny+1]:nx-1:3}; t=${t//[^DE]/}
    ((n = ${#PXS[@]}, k = DRAWING && n >= 2))
    ((DRAWING && n >= 3 && (PXS[n-2] - nx) ** 2 <= 1 && (PYS[n-2] - ny) ** 2 <= 1 && k++))
    ((${#t} > k)) && return 1
    if ((!DRAWING)); then
        PXS=($MX) PYS=($MY)
        ((DRAWING = 1, SLOWLINE = KDRAW == 2, FUSE = 0, FUSEACC = 0, STILL = 0))
    fi
    ((KDRAW == 1 && (SLOWLINE = 0)))
    if ((KDRAW == 2)); then setc $nx $ny E; else setc $nx $ny D; fi
    PXS+=($nx) PYS+=($ny)
    MX=nx MY=ny
    static_dot $nx $ny
    ((QSET[ny * GW + nx] > 0)) && KILL=1
    return 0
}
move_marker() {
    local -i moved=0
    if ((KDIR)); then
        ((MACC += DRAWING && KDRAW == 2 ? MSLOW : MFAST))
        while ((MACC >= 256)); do
            ((MACC -= 256))
            if take_step; then moved=1; else MACC=0; break; fi
            ((KILL || CLEAR)) && break
        done
    else
        MACC=0
    fi
    ((DRAWING)) && ((moved ? (STILL = 0) : STILL++))
    return 0
}
fuse_step() { # standing still while drawing, the fuse burns along the line from where it left the edge
    ((DRAWING && STILL >= STILLT)) || return 0
    ((FUSEACC += FUSEV))
    while ((FUSEACC >= 256)); do
        ((FUSEACC -= 256, ++FUSE >= ${#PXS[@]} - 1)) && { KILL=1; return 0; }
    done
    return 0
}

tangle_velocity() { # a new speed for end $1 of the tangles
    local -i e=$1 ax ay
    while :; do
        rnd; ((TVX[e] = RN % (2 * TVMAX + 1) - TVMAX))
        rnd; ((TVY[e] = RN % (2 * TVMAX + 1) - TVMAX))
        ((ax = TVX[e] < 0 ? -TVX[e] : TVX[e], ay = TVY[e] < 0 ? -TVY[e] : TVY[e], ax + ay >= TVMAX / 2)) && break
    done
}
end_step() { # end_step E: where end E goes (EX, EY), turning back from lines and claimed ground; EHIT if it
    local -i e=$1 k vx vy x y                   # touched the line being drawn
    local ch
    for k in 0 1 2 3; do
        ((vx = k & 1 ? -TVX[e] : TVX[e], vy = k & 2 ? -TVY[e] : TVY[e], x = TX[e] + vx, y = TY[e] + vy))
        ((x >= 0 && y >= 0 && x >> 8 < GW && y >> 8 < GH)) || continue
        ch=${ROW[y >> 8]:x >> 8:1}
        if [[ $ch == O || $ch == [DE] ]]; then
            [[ $ch == O ]] || EHIT=1
            ((EX = x, EY = y, TVX[e] = vx, TVY[e] = vy))
            return 0
        fi
    done
    ((EX = TX[e], EY = TY[e]))
    tangle_velocity $e
}
tangle_line() { # tangle_line T [NEW]: its line as it is now, in the newest slot (a new one if NEW: every
    local -i t=$1 k g                           # TSAMPLE frames the line before kept)
    ((${2:-0} && (THEAD[t] = (THEAD[t] + 1) % NSEG), k = t * NSEG + THEAD[t]))
    for g in ${TRG[k]:-}; do ((QSET[g]--)); done
    raster $((TX[2 * t] >> 8)) $((TY[2 * t] >> 8)) $((TX[2 * t + 1] >> 8)) $((TY[2 * t + 1] >> 8))
    TRG[k]=$RG TRP[k]=$RP
    for g in $RG; do ((QSET[g]++)); done
}
move_tangle() { # move_tangle T: its ends a step on, its line kept off lines and claimed ground; KILL if it
    local -i t=$1 a b ax ay bx by dx dy g k       # touches the line being drawn
    ((a = 2 * t, b = a + 1, EHIT = 0))
    end_step $a; ((ax = EX, ay = EY))
    end_step $b; ((bx = EX, by = EY))
    ((dx = (ax >> 8) - (bx >> 8), dy = (ay >> 8) - (by >> 8)))
    if ((dx * dx + dy * dy > QMAX * QMAX)); then  # too long: the ends held back, turned toward each other
        ((ax = TX[a], ay = TY[a], bx = TX[b], by = TY[b]))
        ((TVX[b] = (dx > 0 ? 1 : -1) * TVMAX / 2, TVY[b] = (dy > 0 ? 1 : -1) * TVMAX / 2))
        ((TVX[a] = -TVX[b], TVY[a] = -TVY[b]))
    fi
    raster $((ax >> 8)) $((ay >> 8)) $((bx >> 8)) $((by >> 8))
    if ((RHIT == 1)); then                      # across a line or claimed ground: it stays, and turns
        tangle_velocity $a; tangle_velocity $b
        return 0
    fi
    ((RHIT == 2 || EHIT)) && ((MODE == 1 && DRAWING)) && KILL=1
    ((TX[a] = ax, TY[a] = ay, TX[b] = bx, TY[b] = by))
    tangle_line $t $((FRAMES % TSAMPLE == 0))
    rnd
    ((RN % 10 == 0)) && tangle_velocity $((a + (RN >> 5 & 1)))
    if ((MODE == 1 && DRAWING)); then           # now and then it goes for the marker, the more the later
        rnd
        if ((RN % (60 - 6 * (LEVEL < 8 ? LEVEL : 8)) == 0)); then
            ((dx = MX * 256 + 128 - TX[a], dy = MY * 256 + 128 - TY[a], k = (dx < 0 ? -dx : dx) + (dy < 0 ? -dy : dy)))
            ((k)) && ((TVX[a] = dx * TVMAX / k, TVY[a] = dy * TVMAX / k))
        fi
    fi
    return 0
}

spark_hit() { # a spark where the marker is: a life lost
    local i
    ((MODE == 1 && !DEAD)) || return 0
    for i in ${!KON[@]}; do ((KON[i] && KX[i] == MX && KY[i] == MY)) && { KILL=1; return 0; }; done
    return 0
}
spark_step() { # spark_step I: a dot along the edge, its hand's way first, then on, the other way, back
    local -i i=$1 d=${KD[$1]} nd x y k
    local -ai order
    if ((KH[i] > 0)); then order=($((d % 4 + 1)) $d $(((d + 2) % 4 + 1)) $(((d + 1) % 4 + 1)))
    else order=($(((d + 2) % 4 + 1)) $d $((d % 4 + 1)) $(((d + 1) % 4 + 1))); fi
    for nd in ${order[@]}; do
        ((x = KX[i] + DX[nd], y = KY[i] + DY[nd]))
        ((x >= 0 && x < GW && y >= 0 && y < GH)) || continue
        [[ ${ROW[y]:x:1} == L ]] && { ((KX[i] = x, KY[i] = y, KD[i] = nd)); return 0; }
    done
    KON[i]=0
}
spawn_spark() { # a spark at the edge nearest the top middle (not by the marker), headed to keep the open field
    local -i y x=-1 l r d nd hd h=HANDNEXT i    # on its hand's side
    local row t
    for ((y = 0; y < GH && x < 0; y++)); do
        row=${ROW[y]}
        [[ $row == *L* ]] || continue
        l=-1 r=-1
        t=${row:0:GW/2}; [[ $t == *L* ]] && { t=${t%L*}; l=${#t}; }
        t=${row:GW/2}; [[ $t == *L* ]] && { t=${t%%L*}; ((r = GW / 2 + ${#t})); }
        ((MODE == 1 && l >= 0 && (l - MX) ** 2 + (y - MY) ** 2 < 400 && (l = -1)))
        ((MODE == 1 && r >= 0 && (r - MX) ** 2 + (y - MY) ** 2 < 400 && (r = -1)))
        ((x = l < 0 || r >= 0 && r - GW / 2 <= GW / 2 - l ? r : l))
    done
    ((x < 0)) && return 1
    ((y--))
    d=0
    for nd in 1 2 3 4; do
        ((l = x + DX[nd], r = y + DY[nd]))
        ((l >= 0 && l < GW && r >= 0 && r < GH)) || continue
        [[ ${ROW[r]:l:1} == L ]] || continue
        ((d)) || d=nd
        ((hd = h > 0 ? nd % 4 + 1 : (nd + 2) % 4 + 1))
        chr $((l + DX[hd])) $((r + DY[hd])); t=$CH
        chr $((x + DX[hd])) $((y + DY[hd]))
        [[ $t$CH == *O* ]] && { d=nd; break; }
    done
    ((d)) || return 1
    for ((i = 0; ${KON[i]:-0}; i++)); do :; done
    ((KX[i] = x, KY[i] = y, KD[i] = d, KH[i] = h, KACC[i] = 0, KON[i] = 1, HANDNEXT = -h))
    return 0
}
sparks() { # sparks move, more come
    local -i i n=0
    for i in ${!KON[@]}; do
        ((KON[i])) || continue
        ((n++))
        ((SFROZEN)) && continue
        ((KACC[i] += SPV))
        while ((KACC[i] >= 256)); do
            ((KACC[i] -= 256))
            spark_step $i
            ((KON[i] && MODE == 1 && !DRAWING && KX[i] == MX && KY[i] == MY)) && { KILL=1; return 0; }
        done
    done
    ((MODE == 1 && LTIME % SPARKT == 0 && n + PENDING < SPARKMAX && PENDING++))
    if ((PENDING && --SPWAIT <= 0)); then
        spawn_spark && ((PENDING--))
        SPWAIT=30
    fi
    return 0
}

start_level() { # a new field: the marker at the bottom, the tangles in the middle, two sparks to come
    local -i t e
    init_field
    ((TVMAX = TV0 + TVSTEP * (LEVEL - 1), TVMAX > 255 && (TVMAX = 255), TSTEPS = LEVEL >= 6 ? 2 : 1))
    ((SPV = SPV0 + SPVSTEP * (LEVEL - 1), SPV > SPVMAX && (SPV = SPVMAX), NT = LEVEL >= 3 ? 2 : 1))
    ((MX = GW / 2, MY = GH - 1, MACC = 0, DRAWING = 0, FUSE = -1, STILL = 0, LDRAW = 0, LTIME = 0))
    PXS=() PYS=() TX=() TY=() TVX=() TVY=() TRG=() TRP=() THEAD=() QSET=()
    KX=() KY=() KD=() KH=() KACC=() KON=()
    ((PENDING = 2, SPWAIT = 30, HANDNEXT = 1))
    for ((t = 0; t < NT; t++)); do
        ((TX[2 * t] = (GW * (t + 1) / (NT + 1) - 4) * 256 + 128, TY[2 * t] = (GH / 2 - 3) * 256 + 128))
        ((TX[2 * t + 1] = TX[2 * t] + 14 * 256, TY[2 * t + 1] = TY[2 * t] + 10 * 256, THEAD[t] = 0))
        for e in $((2 * t)) $((2 * t + 1)); do tangle_velocity $e; done
        tangle_line $t
    done
    static_all
    MSG="LEVEL $LEVEL" MSGT=60
}
new_game() { ((SCORE = 0, LIVES = LIVES0, LEVEL = 1, MODE = 1)); start_level; }
level_done() { # level_done SPLIT: the bonus; the next level after a while
    local -i bonus=0
    ((PCT > TARGET && (bonus = (PCT - TARGET) * 1000)))
    (($1)) && ((bonus += SPLITBONUS))
    points $bonus
    CLEAR=CLEART MSGT=0
    MSG="LEVEL $LEVEL DONE|$PCT% claimed$( (($1)) && echo ', the tangles parted')|bonus $bonus"
}
die() { ((KILL = 0, DEAD = DEADT, XX = MX, XY = MY, LIVES--)); }
after_death() { # the line drawn rubbed out, the marker back where it left the edge, the sparks to come again
    local -i k n=${#PXS[@]} i c=0
    if ((DRAWING)); then
        for ((k = 1; k < n; k++)); do setc ${PXS[k]} ${PYS[k]} O; static_dot ${PXS[k]} ${PYS[k]}; done
        ((MX = PXS[0], MY = PYS[0]))
    fi
    PXS=() PYS=()
    ((DRAWING = 0, FUSE = -1, STILL = 0, LDRAW = 0, MACC = 0))
    for i in ${!KON[@]}; do ((KON[i] && c++)); done
    KX=() KY=() KD=() KH=() KACC=() KON=()
    ((PENDING += c, PENDING < 2 && (PENDING = 2), SPWAIT = 45, HANDNEXT = 1))
    ((LIVES)) || ((MODE = 2, OVERT = 60))
}

step() { # a frame of the game
    local -i t k
    ((FRAMES++))
    if ((MODE == 1)); then
        if ((DEAD)); then ((--DEAD == 0)) && after_death; return 0; fi
        if ((CLEAR)); then ((--CLEAR == 0)) && { ((LEVEL++)); start_level; }; return 0; fi
        ((LTIME++))
        move_marker
        ((KILL || CLEAR)) || fuse_step
    fi
    ((MODE == 2 && OVERT && OVERT--))
    if ((!KILL && !CLEAR && !TFROZEN)); then
        for ((k = 0; k < TSTEPS && !KILL; k++)); do
            for ((t = 0; t < NT && !KILL; t++)); do move_tangle $t; done
        done
    fi
    ((KILL || CLEAR)) || sparks
    ((KILL)) && die
    ((MSGT && --MSGT == 0)) && MSG=''
    return 0
}

# ---- the keys ---------------------------------------------------------------------------------------------
# With the kitty keyboard protocol a key is down from its press to its release (and for a frame at least): the
# marker moves while a direction key is held (the last pressed, of those held), draws while a draw key is.
# Without it: a direction key moves the marker along an edge for the HOLD frames after it came (its
# auto-repeat keeps it going); a draw key readies a line (LDRAW 1 fast, 2 slow), and off the edges the marker
# goes on the way it was last sent (LDIR) until the line reaches an edge.
declare -A KEYS=([up]=up [w]=up [down]=down [s]=down [left]=left [a]=left [right]=right [d]=right
                 [space]=fast [z]=slow [x]=slow)
declare -A DIRN=([up]=1 [right]=2 [down]=3 [left]=4)
declare -Ai DOWN=() TAPPED=()
declare -i KITTY=0 HOLD=4 LDIR=0 LHOLD=0 LDRAW=0 PAUSED=0 GO=0 QUIT=0 NOW=0
MLAST=up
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
        if ((KITTY)); then
            if (($2 == 3)); then unset "DOWN[$what]"; else DOWN[$what]=1 TAPPED[$what]=1; fi
            [[ -n ${DIRN[$what]:-} ]] && (($2 == 1)) && MLAST=$what
        elif (($2 != 3)); then
            if [[ -n ${DIRN[$what]:-} ]]; then ((LDIR = DIRN[$what], LHOLD = FRAMES + HOLD))
            elif [[ $what == fast ]]; then LDRAW=1
            else LDRAW=2; fi
        fi
        [[ $what == fast ]] && (($2 == 1)) && GO=1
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
take_keys() { # KDIR, KDRAW for this frame
    local k
    if ((KITTY)); then
        KDIR=0
        if ((${DOWN[$MLAST]:-0} || ${TAPPED[$MLAST]:-0})); then KDIR=${DIRN[$MLAST]}
        else
            for k in up right down left; do ((${DOWN[$k]:-0} || ${TAPPED[$k]:-0})) && { KDIR=${DIRN[$k]}; break; }; done
        fi
        ((KDRAW = ${DOWN[fast]:-0} || ${TAPPED[fast]:-0} ? 1 : (${DOWN[slow]:-0} || ${TAPPED[slow]:-0} ? 2 : 0)))
        TAPPED=()
    else
        ((KDIR = DRAWING || FRAMES < LHOLD ? LDIR : 0, KDRAW = LDRAW))
    fi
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
clear_keys() { DOWN=() TAPPED=(); ((LHOLD = 0, PAUSED = 0, GO = 0)); }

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
declare -i RESIZED=0 NEXTF=0 T0=0 BUSY=0 NF=0 STATS=${CORRAL_STATS:-0}
stty_g=''
TITLE="C O R R A L|$KEYHINT|Space - play   Esc - the end"

play() {
    local -i behind
    init_braille
    load_best
    init_field
    layout
    ((MODE = 0, LEVEL = 1)); start_level
    MSG=$TITLE MSGT=0
    redraw
    now_us; NEXTF=NOW
    while ((!QUIT)); do
        if ((RESIZED)); then RESIZED=0; layout; redraw; fi
        read_keys
        if ((PAUSED)); then
            if ((MODE == 1)); then
                message 'stopped - P goes on'; wait_go; redraw; now_us; NEXTF=NOW; continue
            fi
            PAUSED=0
        fi
        if ((MODE != 1 && GO && (MODE == 0 || OVERT == 0))); then
            save_best; clear_keys; LDIR=0; new_game
        fi
        GO=0
        take_keys
        ((MODE == 1)) || ((KDIR = KDRAW = 0))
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
# CORRAL_TEST=1: commands from stdin: "size COLSxROWS", "seed N", "new" (a game), "level N" (a new field, that
# level), "marker X Y", "tangles N", "tangle T AX AY BX BY [AVX AVY BVX BVY]" (its ends, in dots; speeds in 1/256),
# "spark X Y HEADING HAND", "nosparks", "put X Y CHARACTER", "set NAME VALUE" (TFROZEN, SFROZEN: the tangles,
# the sparks stand still), "f N [KEYS]" (N frames with those keys held: u r d l a direction, F fast, S slow),
# "row Y" (prints "R Y row"), "count CHARACTERS" (prints "C n", their number in the field), "draw" (prints
# "D" and "cell attribute" pairs of the frame: STATIC and the frame's dots). After each frame: "F frame mode
# score lives level open pct | marker x y drawing n fuse still dead clear | tangles n ax ay bx by ... | sparks n
# x y ...".
test_state() {
    local s
    local -i t i n=0
    printf -v s 'F %d %d %d %d %d %d %d | marker %d %d %d %d %d %d %d %d | tangles %d' $FRAMES $MODE $SCORE \
        $LIVES $LEVEL $OPEN $PCT $MX $MY $DRAWING ${#PXS[@]} $FUSE $STILL $DEAD $CLEAR $NT
    for ((t = 0; t < NT; t++)); do
        s+=" $((TX[2 * t] >> 8)) $((TY[2 * t] >> 8)) $((TX[2 * t + 1] >> 8)) $((TY[2 * t + 1] >> 8))"
    done
    for i in ${!KON[@]}; do ((KON[i] && n++)); done
    s+=" | sparks $n"
    for i in ${!KON[@]}; do ((KON[i])) && s+=" ${KX[i]} ${KY[i]}"; done
    echo "$s"
}
test_main() {
    local l keys t
    local -i n i e
    stty() { echo "$ROWS $COLS"; }
    init_field
    layout
    ((MODE = 0)); start_level
    while IFS= read -r l; do
        set -- $l
        case ${1:-} in
            size) COLS=${2%x*} ROWS=${2#*x}; layout ;;
            seed) SEED=$2 ;;
            new) new_game ;;
            level) LEVEL=$2; start_level ;;
            marker) MX=$2 MY=$3 ;;
            tangles) NT=$2 ;;
            tangle) e=$((2 * $2))
                    ((TX[e] = $3 * 256 + 128, TY[e] = $4 * 256 + 128, TX[e + 1] = $5 * 256 + 128,
                      TY[e + 1] = $6 * 256 + 128))
                    ((TVX[e] = ${7:-0}, TVY[e] = ${8:-0}, TVX[e + 1] = ${9:-0}, TVY[e + 1] = ${10:-0}))
                    for ((i = 0; i < NSEG; i++)); do tangle_line $2 1; done ;;
            spark) for ((i = 0; ${KON[i]:-0}; i++)); do :; done
                   ((KX[i] = $2, KY[i] = $3, KD[i] = $4, KH[i] = $5, KACC[i] = 0, KON[i] = 1)) ;;
            nosparks) KX=() KY=() KD=() KH=() KACC=() KON=(); PENDING=0 ;;
            put) setc $2 $3 $4; static_dot $2 $3 ;;
            set) printf -v "$2" '%d' "$3" ;;
            f) n=$2 keys=${3:-}
               while ((n-- > 0)); do
                   KDIR=0 KDRAW=0
                   [[ $keys == *u* ]] && KDIR=1; [[ $keys == *r* ]] && KDIR=2
                   [[ $keys == *d* ]] && KDIR=3; [[ $keys == *l* ]] && KDIR=4
                   [[ $keys == *S* ]] && KDRAW=2; [[ $keys == *F* ]] && KDRAW=1
                   step
                   test_state
               done ;;
            row) echo "R $2 ${ROW[$2]}" ;;
            count) n=0; for ((i = 0; i < GH; i++)); do t=${ROW[i]//[^$2]/}; ((n += ${#t})); done; echo "C $n" ;;
            draw) picture; t='D'
                  for i in ${!STATIC[@]} ${!DYN[@]}; do t+=" $i $((${STATIC[i]:-0} | ${DYN[i]:-0}))"; done
                  echo "$t" ;;
        esac
    done
}

main() {
    if ((TEST)); then test_main; exit 0; fi
    [[ -t 0 && -t 1 ]] || { echo "corral needs a terminal"; exit 1; }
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
