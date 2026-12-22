#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev

# SST: U.T. SUPER STAR TREK of 1977, the PDP-11 game, in bash
#
# David Matuszek and Paul Reynolds wrote STAR TREK at the University of Texas at Austin in 1973-74, in FORTRAN
# for the CDC 6400/6600; Don Smith modified it. The original here is the PDP-11 build of it that dbit.com keeps
# (pub/pdp11/rt11/games: SST.SAV with its manual SST.DOC): "** U.T. -SUPER- STAR TREK **", "LATEST UPDATE-31
# MAR 77", "ENEMIES HAVE PHOTON TORPEDOES" - RT-11 FORTRAN IV, compiled to threaded code, overlaid. Its source
# is lost; this program is its code read back routine by routine (sst/tools/README.md), with the CDC source of 2
# March 1977 printed in "STAR TREK: AN IMPLEMENTATION GUIDE" (Matuszek, Cohen, Reynolds) to name what it does.
# Its arithmetic is the FORTRAN runtime's software floating point, bit for bit (the f* functions below), its
# random numbers its own (RAND), so a game here is the original's: the same galaxy for the same tournament
# number, the same hits, the same words to the last digit. sst/tools/compare.py runs both side by side.
#
# Commands are words, abbreviated as you like (COMMANDS lists them; HELP is a call for help, not a manual).
# Ctrl-C quits. "sst.sh -a" plays Tom Almy's C version of the game instead (almy.sh).

set -u
export LC_ALL=C

SSTDIR=${BASH_SOURCE[0]%/*}; [[ $SSTDIR == "${BASH_SOURCE[0]}" ]] && SSTDIR=.

usage() {
    echo "usage: $0 [-q] [-b baud] [-h] | -a [Almy's options]"
    echo "  -q        quick: no pauses, no slow typing of the alerts"
    echo "  -b baud   the terminal line's speed: 9600 (the default), 2400, 300, ...; 0 - no limit"
    echo "  -a        Tom Almy's later C version of the game (sst/almy.sh) instead"
    exit 0
}

if [[ ${1:-} == -a ]]; then shift; exec bash "$SSTDIR/almy.sh" "$@"; fi
declare -i QUICK=0 BAUD=9600
while getopts ":qb:h" opt; do
    case $opt in
        q) QUICK=1 ;;
        b) [[ $OPTARG =~ ^[0-9]{1,6}$ ]] || usage; BAUD=10#$OPTARG ;;
        *) usage ;;
    esac
done

# For tests: SST_TEST=1 runs the program on a script from stdin instead of the keyboard and prints its output
# as the terminal got it (sst/tools/sstorig.py runs the original the same way). Lines: "k c" a key typed (its
# code) when the program reads and the line is not finished; "g t" the time of day (ticks of 1/60 s) that the
# clock (.GTIM) gives: a tick more at each reading of it. The script's end ends the run.
TEST=${SST_TEST:-0}

# ---- the FORTRAN runtime's floating point ------------------------------------------------------------------
# A REAL is an integer here: its two words as in memory, hi << 16 | lo - the sign, an 8-bit exponent (excess
# 128), 23 bits of the fraction with its leading 1 hidden; zero has an exponent of 0. The functions are the
# runtime's own routines (it has no FPU code): what they compute, rounded or cut where they round or cut them.
# The result is in F (I for an integer); C is a comparison's (-1, 0, 1). Constants are written as their bits.
declare -i F=0 I=0 C=0

fadd() {   # F = $1 + $2   (the runtime's 063166: $2 the top of the stack)
    local -i a=$1 b=$2 sl el ml ss ms d rbit al s
    if (( !(b >> 16 & 0x7fff) )); then F=a; return; fi
    if (( !(a >> 16 & 0x7fff) )); then F=b; return; fi
    (( d = (b >> 23 & 255) - (a >> 23 & 255) ))
    if (( d > 0 )); then
        (( sl = b >> 31, el = b >> 23 & 255, ml = b & 0x7fffff | 0x800000, ss = a >> 31, ms = a & 0x7fffff | 0x800000 ))
    else
        (( sl = a >> 31, el = a >> 23 & 255, ml = a & 0x7fffff | 0x800000, ss = b >> 31, ms = b & 0x7fffff | 0x800000, d = -d ))
    fi
    if (( d > 24 )); then (( F = sl << 31 | el << 23 | (ml & 0x7fffff) )); return; fi
    # the smaller one shifted, rounded by the last bit out
    if (( d )); then (( rbit = ms >> (d - 1) & 1, al = (ms >> d) + rbit )); else (( rbit = 0, al = ms )); fi
    if (( sl == ss )); then
        (( s = ml + al ))
        if (( s < 0x1000000 )); then (( F = (sl << 31 | (el - 1) << 23) + s )); return; fi
        (( el += 1 ))
        if (( el > 255 )); then ots_error 10; F=0; return; fi
        (( s += !rbit, F = (sl << 31 | (el - 1) << 23) + (s >> 1) ))   # rounded again unless it was
        return
    fi
    (( s = ml - al ))
    if (( s < 0 )); then (( sl ^= 1, s = -s )); fi
    if (( !s )); then F=0; return; fi
    if (( !(s & 0x800000) )); then                 # normalized: the bit shifted out first comes back
        (( el -= 1, s = s << 1 | rbit ))
        while (( !(s & 0x800000) )); do (( s <<= 1, el -= 1 )); done
        if (( el <= 0 )); then F=0; return; fi
    fi
    (( F = (sl << 31 | (el - 1) << 23) + s ))
}

fsub() { fadd "$1" $(($2 ^ 0x80000000)); }   # F = $1 - $2 (063162: the top's sign changed, then added)

fneg() { (( F = $1, F >> 16 && (F ^= 0x80000000) )); }   # F = -$1 (044516: the sign changed unless the
                                                          # first word is 0)
fmul() {   # F = $1 * $2   (062524: $2 the top of the stack)
    local -i mr md e t acc frac i m
    if (( !($1 & 0xffff) )); then mr=$1 md=$2; else mr=$2 md=$1; fi    # the multiplier: with no low word
    if (( !(((mr >> 16 << 1) | (mr >> 15 & 1)) & 0xffff) || !((md >> 16 << 1) & 0xffff) )); then F=0; return; fi
    (( e = (mr >> 23 & 255) + (md >> 23 & 255) ))
    if (( e < 128 || e >= 384 )); then (( e >= 384 )) && ots_error 10; F=0; return; fi
    (( e -= 128, t = (md & 0x7fffff | 0x800000) << 7, acc = t, frac = mr & 0x7fffff ))
    for (( i = 22; i >= 0; i-- )); do                   # shift and add, the multiplicand halved (and cut) each time
        (( t >>= 1, frac >> i & 1 && (acc += t) ))
    done
    if (( acc < 0x80000000 )); then
        (( acc <<= 1, e -= 1 ))
        if (( e <= 0 )); then F=0; return; fi
    fi
    (( m = (acc >> 8) + (acc >> 7 & 1), F = (((mr ^ md) >> 31) << 31 | (e - 1) << 23) + m ))
}

fdiv() {   # F = $1 / $2   (060232)
    local -i a=$1 b=$2 n dv d s q nb e i
    if (( !((b >> 16 << 1) & 0xffff) )); then ots_error 12; F=0; return; fi
    if (( !((a >> 16 << 1) & 0xffff) )); then F=0; return; fi
    (( n = a & 0x7fffff | 0x800000, dv = b & 0x7fffff | 0x800000, d = (a >> 23 & 255) - (b >> 23 & 255), s = (a ^ b) >> 31 ))
    if (( d >= 128 || d < -128 )); then (( d >= 128 )) && ots_error 10; F=0; return; fi
    if (( n == dv )); then (( F = s << 31 | (d + 129) << 23 )); return; fi
    if (( n > dv )); then (( n -= dv, q = 1, nb = 23, e = d + 129 )); else (( q = 0, nb = 24, e = d + 128 )); fi
    for (( i = 0; i < nb; i++ )); do
        (( n <<= 1, q <<= 1, n >= dv && (n -= dv, q |= 1) ))
    done
    (( (dv >> 17) < (n >> 16) && (q += 1) ))         # rounded by the remainder's first byte against the divisor's
    if (( e <= 0 )); then F=0; return; fi
    (( F = (s << 31 | (e - 1) << 23) + q ))
}

ffloat() {   # F = FLOAT($1), a 16-bit integer (056442)
    local -i i=$1 s=0 e=0
    if (( !i )); then F=0; return; fi
    (( i < 0 && (s = 1, i = -i) ))
    while (( i >> e )); do (( e++ )); done
    (( F = (s << 31 | (127 + e) << 23) + (i << (24 - e)) ))
}

fifix() {   # I = IFIX($1) (062154): toward zero; 32768 or more is an overflow (0)
    local -i x=$1 e
    (( e = x >> 23 & 255 ))
    if (( e < 128 || !(x >> 16 & 0x7fff) || e >= 144 )); then (( e >= 144 && x >> 16 & 0x7fff )) && ots_error 1; I=0; return; fi
    (( I = (x & 0x7fffff | 0x800000) >> (152 - e), x >> 31 && (I = -I) ))
}

faint() {   # F = AINT($1) (062316): the fraction's bits cleared
    local -i x=$1 k
    (( k = 8#230 - (((x >> 16 << 1) & 0xff00) >> 8) ))
    if (( k <= 0 )); then F=x; return; fi
    if (( k >= 24 )); then F=0; return; fi
    (( F = x >> k << k ))
}

fcmp() {   # C = -1, 0, 1: $1 against $2, as the runtime's comparison (046374) leaves the flags
    local -i a=$1 b=$2 ah bh v c
    if (( a == b )); then C=0; return; fi
    (( ah = a >> 16, bh = b >> 16, v = ah | bh ))
    if (( ah != bh )); then (( c = ah < bh )); else (( c = (a & 0xffff) < (b & 0xffff) )); fi
    if (( !c )); then (( C = v >> 15 ? -1 : 1 )); else (( C = (((-v) & 0xffff) >> 15 ^ (v == 0x8000)) ? -1 : 1 )); fi
}
flt() { fcmp $1 $2; ((C < 0)); }    # $1 .LT. $2
fle() { fcmp $1 $2; ((C <= 0)); }
fgt() { fcmp $1 $2; ((C > 0)); }
fge() { fcmp $1 $2; ((C >= 0)); }
feq() { (($1 == $2)); }
fsgn() { (( C = ($1 >> 16) ? (($1 >> 31) ? -1 : 1) : 0 )); }   # a REAL tested by its first word (047036)

fsqrt() {   # F = SQRT($1) (060016): digit by digit
    local -i x=$1 hi lo r0 r2 r3 v word rem q bit last c r1 nc
    (( hi = x >> 16, lo = x & 0xffff ))
    if (( hi == 0 || hi & 0x8000 )); then (( hi & 0x8000 )) && ots_error 13; F=0; return; fi
    (( r0 = (hi << 1) & 0xffff, r2 = 0x80 | (r0 & 0xff) >> 1, r3 = lo, r0 >>= 1 ))
    if (( !(r0 & 0x80) )); then (( v = (r2 << 16 | r3) << 1, r2 = v >> 16 & 0xffff, r3 = v & 0xffff )); fi
    (( word = (r0 + 0x4080) & 0xffff, rem = r2 << 16 | r3, q = 0, bit = 0x800000 ))
    while :; do
        (( q += bit ))
        if (( q > rem )); then (( q -= bit )); else (( rem = (rem - q) & 0xffffffff, q += bit )); fi
        (( rem = (rem << 1) & 0xffffffff, last = bit & 1, bit >>= 1 ))
        (( last )) && break
    done
    (( c = q < rem, r1 = (q & 0xffff) + c, c = r1 >> 16, r1 &= 0xffff, r0 = (word & 0xff00) | (q >> 16 & 0xff) ))
    (( nc = r0 & 1, r0 = c << 15 | r0 >> 1, c = nc, nc = r1 & 1, r1 = c << 15 | r1 >> 1, c = nc ))
    (( r1 += c, c = r1 >> 16, r1 &= 0xffff, r0 = (r0 + c) & 0xffff, F = r0 << 16 | r1 ))
}

declare -i F_ONE=0x40800000 F_PIO2=0x40c90fdb F_TWOPI=0x41c90fdb F_PI=0x41490fdb
declare -ia F_SINC=(0x40c90fdb 0xc0255de1 0x3ea33458 0xbc992663 0x3a1ed7ba)

_fsinb() {   # F = the sine of $1 (SIN's body, 057512): a quarter turn's polynomial
    local -i y=$1 sg t f u q r hb c r2
    (( sg = y >> 31, y &= 0x7fffffff ))
    fdiv $y $F_TWOPI; t=F
    faint $t; fsub $t $F; f=F
    if (( !(f >> 16) )); then (( F = f + (sg ? 0x80000000 : 0) )); return; fi
    (( u = f + 0x01000000 ))
    faint $u; q=F
    fsub $u $q; r=F
    (( hb = sg << 7 | (q >> 24 & 0xff) ))
    if (( q >> 16 & 0xff )); then (( r ^= 0x80000000 )); fadd $r $F_ONE; r=F; fi
    (( c = hb & 1, c && (r ^= 0x80000000) ))
    fmul $r $r; r2=F
    fmul $r2 ${F_SINC[4]}; fadd ${F_SINC[3]} $F; fmul $r2 $F; fadd ${F_SINC[2]} $F
    fmul $r2 $F; fadd ${F_SINC[1]} $F; fmul $r2 $F; fadd ${F_SINC[0]} $F; fmul $r $F
    (( sg && (F = (F + 0x80000000) & 0xffffffff) ))
}
fsin() { _fsinb "$1"; }                     # SIN (057476)
fcos() { fadd "$1" $F_PIO2; _fsinb $F; }   # COS (057442)

declare -i F_LN2H=0xbfb17218 F_SQH=0x403504f3 F_LN2=0x40317218
declare -ia F_ALOGQ=(0x41000000 0x402aaada 0x3fcca01e 0x3f9a1955)

falog() {   # F = ALOG($1) (056532)
    local -i x=$1 e xp z z2 p d
    if (( !(x >> 16) || x >> 31 )); then ots_error 15; F=0; return; fi
    (( e = (x >> 23 & 255), xp = (x & 0x807fffff) | 128 << 23 ))
    fsub $xp $F_SQH; d=F
    fadd $xp $F_SQH
    fdiv $d $F; z=F
    fmul $z $z; z2=F
    fmul $z2 ${F_ALOGQ[3]}; fadd ${F_ALOGQ[2]} $F; fmul $z2 $F; fadd ${F_ALOGQ[1]} $F
    fmul $z2 $F; fadd ${F_ALOGQ[0]} $F; fmul $z $F; fadd $F_LN2H $F; p=F
    ffloat $((e - 128)); fmul $F $F_LN2; fadd $p $F
}

declare -i F_L2E=0x40b8aa3b
declare -ia F_EXPK=(0xc2403d82 0x45167379 0x43705c5b)

fexp() {   # F = EXP($1) (057102)
    local -i x=$1 hi n r rhi t s res r4 r0
    (( hi = x >> 16 ))
    if (( !(hi & 0x8000) && hi )); then
        if (( hi > 8#41660 )); then ots_error 10; F=0; return; fi
    elif (( hi > 8#141660 )); then F=0; return; fi
    if (( ((hi << 1) & 0xffff) < 8#63000 )); then F=F_ONE; return; fi
    fmul $x $F_L2E; fifix $F; n=I
    ffloat $n; fdiv $F $F_L2E; fsub $x $F; r=F
    (( rhi = r >> 16, t = ((rhi << 1) & 0xffff) - 0x100 ))
    if (( t <= 0 )); then
        res=F_ONE
    else
        (( s = (rhi & 0x8000 | t >> 1) << 16 | (r & 0xffff) ))
        fmul $s $s; fadd ${F_EXPK[2]} $F; fdiv ${F_EXPK[1]} $F; fadd $s $F; fadd ${F_EXPK[0]} $F
        fdiv $s $F
        (( F = (((F >> 16) + 8#100200) & 0xffff) << 16 | (F & 0xffff) ))
        fadd $F_ONE $F; fmul $F $F; res=F
    fi
    (( r4 = (n & 0xff) << 8, r4 & 0x8000 && (r4 -= 0x10000), r4 >>= 1, r0 = ((res >> 16) + r4) & 0xffff ))
    if (( r0 & 0x8000 )); then F=0; return; fi
    (( F = r0 << 16 | (res & 0xffff) ))
}

declare -i F_MPIO2=0xc0c90fdb F_TAN15=0x3f8930a3 F_PIO6=0x40060a92 F_SQ3=0x40ddb3d7
declare -ia F_ATANK=(0x40800000 0xbfaaaaa4 0x3f4cc6db 0xbf115d4c 0x3ec53ac2)

_fatanb() {   # F = the arctangent's body (061310): $1 the tangent, $2 $3 the angles to add, $4 the sign's count
    local -i q=$1 z12=$2 z34=$3 z5=$4 qh t w=0 t2 d
    (( q >> 31 && (q ^= 0x80000000, z5 += 1) ))
    (( qh = q >> 16 ))
    if (( qh > 8#40200 || (qh == 8#40200 && (q & 0xffff)) )); then
        z12=F_MPIO2; (( z5 -= 1 ))
        fdiv $F_ONE $q; t=F
    else
        t=q
    fi
    if (( (t >> 16) > (F_TAN15 >> 16) || ((t >> 16) == (F_TAN15 >> 16) && (t & 0xffff) > (F_TAN15 & 0xffff)) )); then
        w=F_PIO6
        fmul $F_SQ3 $t; fsub $F_ONE $F; d=F
        fsub $((F_SQ3 ^ 0x80000000)) $t
        fdiv $d $F; t=F
    fi
    fmul $t $t; t2=F
    fmul $t2 ${F_ATANK[4]}; fadd ${F_ATANK[3]} $F; fmul $t2 $F; fadd ${F_ATANK[2]} $F
    fmul $t2 $F; fadd ${F_ATANK[1]} $F; fmul $t2 $F; fadd ${F_ATANK[0]} $F
    fmul $t $F; fadd $w $F; fadd $z12 $F
    (( z5 & 0xffff && (F ^= 0x80000000) ))
    fadd $z34 $F
}

fatan2() {   # F = ATAN2($1, $2) (061072)
    local -i y=$1 x=$2 z34=0
    if (( !(x >> 16) || ((y >> 23 & 255) - (x >> 23 & 255)) > 26 )); then (( F = F_PIO2 | (y >> 31) << 31 )); return; fi
    fdiv $y $x
    (( x >> 31 && (z34 = F_PI | (y >> 31) << 31) ))
    _fatanb $F 0 $z34 0
}

fpowi() {   # F = $1 ** $2, an integer (060520): by squares
    local -i x=$1 n=$2 k p s bit
    (( k = n < 0 ? -n : n ))
    if (( k & 1 )); then p=x; else p=F_ONE; fi
    if (( k == 0 && !(x >> 16 & 0x7fff) )); then F=0; return; fi
    (( k >>= 1 )); s=x
    while (( k )); do
        fmul $s $s; s=F
        (( bit = k & 1, k >>= 1 ))
        if (( bit )); then fmul $p $s; p=F; fi
    done
    if (( n < 0 )); then
        if (( !(p >> 16) )); then F=0; return; fi
        fdiv $F_ONE $p; return
    fi
    F=p
}

fpow() {   # F = $1 ** $2 (047520): EXP($2 * ALOG($1))
    local -i x=$1 y=$2 yh xh
    (( yh = y >> 16, xh = x >> 16 ))
    if (( yh & 0x8000 )); then
        if (( xh & 0x8000 || !xh )); then ots_error 14; F=0; return; fi
    elif (( !yh )); then
        if (( !xh )); then ots_error 14; F=0; else F=F_ONE; fi; return
    elif (( !xh )); then F=0; return
    elif (( xh & 0x8000 )); then ots_error 14; F=0; return
    fi
    falog $x; fmul $y $F; fexp $F
}

famax1() { F=$1; fcmp $1 $2; (( C < 0 )) && F=$2; return 0; }    # AMAX1(a, b) (047766): b if a < b
famin1() { F=$1; fcmp $1 $2; (( C >= 0 )) && F=$2; return 0; }   # AMIN1(a, b) (047744): b unless a < b
fabs() { (( F = $1 & 0x7fffffff )); }                           # ABS (044432)
fsign() { (( F = ($1 & 0x7fffffff) | ($2 & 0x80000000) )); }   # SIGN(a, b) (046122): a's magnitude, b's sign

# ---- the terminal --------------------------------------------------------------------------------------------
# The program's bytes go out at BAUD (CT microseconds a character, 10 bits), a few characters at a time; the
# keyboard is RT-11's: a line typed, echoed and edited (Delete, Ctrl-U), lower case made capitals, that the
# program gets after Return.
declare -i CT=0 CHUNK=8 LT=0 NOW=0
LINE='' CH=''
declare -a SCRIPT=()
declare -i SP=0 TICKS=0 NGTIM=0
declare -a CHR=()
init_chr() { local -i n; local h; for ((n = 1; n < 256; n++)); do printf -v h '%02x' $n; printf -v 'CHR[n]' "\\x$h"; done; }

emit() { # emit TEXT
    local s=$1 piece
    if [[ $TEST == 1 ]] || ((CT == 0)); then printf '%s' "$s"; return 0; fi
    while [[ -n $s ]]; do
        piece=${s:0:CHUNK} s=${s:CHUNK}
        now_us
        ((LT < NOW && (LT = NOW), LT += ${#piece} * CT))
        ((LT > NOW + 1000)) && snore_us $((LT - NOW))
        printf '%s' "$piece"
    done
    return 0
}

pout() { emit "$1"$'\r\n'; }     # PROUT: a line
poutn() { emit "$1"; }           # the same without the line's end (the count negative)
skip() { local -i i; for ((i = 0; i < $1; i++)); do emit $'\r\n'; done; }   # SKIP(N)

pslow() { # the three arguments' PROUT: the line typed slowly (the runtime counted down 7428 between characters)
    local s=$1 i
    if [[ $TEST == 1 ]] || ((QUICK)); then pout "$s"; return; fi
    for ((i = 0; i < ${#s}; i++)); do emit "${s:i:1}"; snore_us 15000; done
    emit $'\r\n'
}

pslown() { # the same, without the line's end
    local s=$1 i
    if [[ $TEST == 1 ]] || ((QUICK)); then emit "$s"; return; fi
    for ((i = 0; i < ${#s}; i++)); do emit "${s:i:1}"; snore_us 15000; done
}

getkey() { # CH: the next key typed
    if [[ $TEST == 1 ]]; then
        ((SP < ${#SCRIPT[@]})) || the_end
        CH=${CHR[SCRIPT[SP++]]}
        return
    fi
    CH=''
    while [[ -z $CH ]]; do read_key; done
}

read_key() { # a key: CH ('' none: an arrow, a function key)
    local k k2
    IFS= read -rsn1 -d '' k || exit 0
    CH=''
    case $k in
        $'\e')
            if key_within_us 20000; then
                IFS= read -rsn1 -d '' k2 || exit 0
                if [[ $k2 == [[O] ]]; then
                    while key_within_us 20000 && IFS= read -rsn1 -d '' k; do [[ $k == [A-Za-z~] ]] && break; done
                fi
            fi ;;
        $'\n') CH=$'\r' ;;
        [$'\x01'-$'\x7f']) CH=$k ;;
    esac
    return 0
}

readline() { # LINE: a line as RT-11's terminal handler gave it, without its CR LF
    LINE=''
    while :; do
        getkey
        case $CH in
            $'\r'|$'\n') emit $'\r\n'; break ;;
            $'\x7f'|$'\b') [[ -n $LINE ]] && { LINE=${LINE%?}; emit $'\b \b'; } ;;
            $'\x15') LINE=''; emit $'^U\r\n' ;;
            [a-z]) CH=${CH^^}; LINE+=$CH; emit "$CH" ;;
            *) [[ $CH > $'\x1f' ]] && { LINE+=$CH; emit "$CH"; } ;;
        esac
    done
}

# (see spcinv.sh: bash's timed read on a terminal loses keys, so it is never used on one)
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
now_us() { local t=${EPOCHREALTIME/[.,]/}; NOW=$((10#$t)); }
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

gtim() { # I: the low word of the time of day (.GTIM: ticks since midnight)
    local t
    if [[ $TEST == 1 ]]; then ((I = (TICKS + NGTIM++) & 0xffff)); return; fi
    now_us
    printf -v t '%(%H %M %S)T' -1
    set -- $t
    ((I = ((10#$1 * 3600 + 10#$2 * 60 + 10#$3) * 60 + NOW % 1000000 * 60 / 1000000) & 0xffff))
}

delay() { # (043670's DELAY): until 65 ticks have passed
    if [[ $TEST == 1 ]]; then ((NGTIM += 66)); return; fi
    ((QUICK)) || snore_us 1083333
}

declare -i AUTOPG=0
page0() { # PAGE without its first pauses (044110): the auto-paging question, the first time; a new page if wanted
    if ((AUTOPG > 0)); then return; fi
    if ((AUTOPG == 0)); then
        emit 'DO YOU WANT AUTO-PAGING?'
        readline
        AUTOPG=1
        [[ ${LINE:0:1} == N ]] && return
        AUTOPG=-1
    fi
    if [[ $TEST == 1 ]]; then emit $'\e\f'; else emit $'\e[H\e[2J'; fi
    delay                                                             # (PAGE runs on into DELAY)
}
page() { delay; delay; page0; }   # PAGE (044100)

the_end() { exit 0; }

# ---- the runtime's errors ----------------------------------------------------------------------------------
# An error of the FORTRAN runtime (a TRAP of its arithmetic): "?ERR n ...", the routine it happened in; the table
# (052272) says what then: ignored (FLOATING UNDERFLOW), typed each time (COMPUTED GOTO OUT OF RANGE), typed
# three times and the fourth is fatal (FLOATING OVERFLOW, SQRT OF NEGATIVE NUMBER), or fatal at once: the
# routines that called it are named too and the program ends. The game meets them only when something has gone
# wrong before - an index out of its array, say; the result of a trap that does not end it is 0.
declare -ia OTS_T=(0x7f 0x7f 0x7f 0x7f 0 0x7c 0xff 0x7f 0x7f 0x7f 0x7c 0xff 0x7f 0x7c 0x7f 0x7f)
declare -a OTS_MSG=([1]='1 INTEGER OVERFLOW' [2]='2 INTEGER ZERO DIVIDE' [10]='10 FLOATING OVERFLOW'
                    [11]='11 FLOATING UNDERFLOW' [12]='12 FLOATING ZERO DIVIDE' [13]='13 SQRT OF NEGATIVE NUMBER'
                    [14]='14 UNDEFINED EXPONENTIATION OPERATION' [15]='15 LOG OF NEGATIVE NUMBER')
declare -A OTS_RT=([main_program]=.MAIN. [commands]=.MAIN. [move_out]=MOVE [atover_alert]=ATOVER [torped_shove]=TORPED
                   [torped_displaced]=TORPED [photon_pardon]=PHOTON [snova_end]=SNOVA [phaser_lower]=PHASER
                   [sheild_up]=SHEILD [sheild_down]=SHEILD [sheild_transfer]=SHEILD [help_]=HELP [wait_]=WAIT
                   [rnd]=RAND)
for f in prelim choose setup newcnd dropin newqad sortkl srscan lrscan chart dreprt dock setwrp getcd warp timwrp \
         atover impuls move ram attack torped deadkl nova photon snova phaser hitem sheild movcom scom events finish \
         score report eta abandn dstrct dmpcom planet ja crami cramf cramlc cramen crmena crmshp stars skip scan \
         crop iran8 iran10 expran; do
    OTS_RT[$f]=${f^^}
done
unset f
ots_error() { # ots_error N: the runtime's error N
    local -i n=$1 b=${OTS_T[$1]} i k=0
    local r last=''
    ((b & 0x80)) && return 0
    ((b && (b += 1, OTS_T[n] = b)))
    emit $'\r\n?ERR '"${OTS_MSG[n]}"$'\r\n'
    for ((i = 1; i < ${#FUNCNAME[@]}; i++)); do             # the FORTRAN routines on the way here
        r=${OTS_RT[${FUNCNAME[i]}]:-}
        [[ -z $r || $r == "$last" ]] && continue
        last=$r
        r="$r      "
        if ((k++ == 0)); then emit "IN   ROUTINE \"${r:0:6}\"  LINE ?"$'\r\n\r\n'
        elif ((b & 0x80)); then emit "FROM ROUTINE \"${r:0:6}\"  LINE ?"$'\r\n\r\n'
        fi
        ((b & 0x80)) || break
    done
    ((b & 0x80)) && the_end
    return 0
}

# ---- the line scanner ---------------------------------------------------------------------------------------
# GETLIN (043530): " ? ", a line of up to 59 characters; an empty one asks again. SCAN (042272) takes it item by
# item: KEY is IHEOL (the line's end), IHREAL (a number: AITEM, a REAL) or IHALPHA (a word: its first 8
# characters). ITEM is the 8 bytes it leaves, as hex: the word's characters (0s after them) or the number's
# two words and four 0s - the program matches words against them (MATCH, AND8, CROP below).
declare -i KEY=0 AITEM=0 SC_N=0 SC_C=0
ITEM=0000000000000000 SC_BUF=''

getlin() { # SC_BUF: the line
    while :; do
        emit ' ? '
        readline
        [[ -z $LINE ]] && continue
        if ((${#LINE} >= 60)); then emit $'\r\nLine too long.  Try again.\r\n'; continue; fi
        SC_BUF=$LINE
        return
    done
}

scget() { # SC_C: the next character (0 at the line's end)
    local -i p=$((59 - SC_N))
    if ((p < ${#SC_BUF})); then printf -v SC_C '%d' "'${SC_BUF:p:1}"; else SC_C=0; fi
    ((SC_N--))
}

scan() { # scan [1]: the next item (1: the rest of the line dropped - SCAN(0, 0, 1))
    if [[ ${1:-0} == 1 ]]; then SC_N=0; return; fi
    local -i st=1 v=0 sg=$F_ONE ex=0 pt=0 n=0
    local w=''
    if ((SC_N == 0)); then getlin; SC_N=59; scget; fi
    while :; do
        case $st in
            1)  # 42562: blanks skipped
                if ((SC_C == 32)); then scget; continue; fi
                if ((SC_C == 0)); then KEY=IHEOL ITEM=0000000000000000 AITEM=0 SC_N=0; return; fi
                if ((SC_C == 43 || SC_C == 45 || SC_C == 46 || (SC_C >= 48 && SC_C < 58))); then
                    st=3
                elif ((SC_C < 32 || SC_C > 90)); then scget; continue
                else st=2 KEY=IHALPHA
                fi ;;
            2)  # 43006: a word
                if ((SC_C == 0 || SC_C == 32)); then
                    while ((n < 8)); do w+=00; ((n++)); done
                    ITEM=$w; item_real; return
                fi
                if ((n < 8)); then printf -v w '%s%02x' "$w" $SC_C; ((n++)); fi
                scget ;;
            3)  # 43074: a number
                KEY=IHREAL sg=F_ONE ex=0 pt=0 st=4
                if ((SC_C == 43)); then scget
                elif ((SC_C == 45)); then sg=0xc0800000; scget
                fi ;;
            4)  # 43174
                if ((SC_C >= 48 && SC_C <= 57)); then
                    fmul 0x42200000 $v; v=F; ffloat $SC_C; fadd $v $F; fsub $F 0x43400000; v=F
                    ((ex -= pt))
                    scget
                elif ((SC_C == 46)); then
                    if ((pt)); then st=1; continue; fi   # (a second point: as if a new item began)
                    pt=1; scget
                else
                    fmul $v $sg; v=F; fpowi 0x42200000 $ex; fmul $v $F
                    AITEM=F; real_item $F; return
                fi ;;
        esac
    done
}

real_item() { printf -v ITEM '%02x%02x%02x%02x00000000' $(($1 >> 16 & 255)) $(($1 >> 24 & 255)) $(($1 & 255)) $(($1 >> 8 & 255)); }
item_real() { ((AITEM = 16#${ITEM:2:2}${ITEM:0:2}${ITEM:6:2}${ITEM:4:2})); }

hexs() { # H: the text $1 as hex bytes, 0s after it to $2 bytes
    local s=$1 i
    H=''
    for ((i = 0; i < ${#s}; i++)); do printf -v H '%s%02x' "$H" "'${s:i:1}"; done
    while ((${#H} < 2 * $2)); do H+=00; done
}

crop() { # M: CROP's mask of the 8 bytes $1: ff up to its last byte that is not 0
    local s=$1
    M=''
    while [[ ${s: -2} == 00 && -n $s ]]; do s=${s:0:${#s}-2}; M=00$M; done
    while [[ -n $s ]]; do s=${s:0:${#s}-2}; M=ff$M; done
}

and8() { # H: the bytes of $1 AND those of $2 (AND8, 044376)
    local i
    H=''
    for ((i = 0; i < 16; i += 2)); do printf -v H '%s%02x' "$H" $((16#${1:i:2} & 16#${2:i:2})); done
}

matches() { # matches WORD: the item, cropped, the beginning of WORD (8 bytes, hex) - AND8 and MATCH as used
    crop "$ITEM"; and8 "$M" "$1"; [[ $H == "$ITEM" ]]
}

ja() { # JA: 0 (true) for yes, 1 for no
    scan 1
    while :; do
        scan; scan 1
        [[ ${ITEM:0:2} == 4e ]] && return 1
        [[ ${ITEM:0:2} == 59 ]] && return 0
        pout 'PLEASE ANSWER WITH YES OR NO.'
    done
}

# ---- numbers and names out ---------------------------------------------------------------------------------
crami() { # CRAMI N W: N in W columns (more if needed)
    local -i n=$1
    local s=$n
    ((n < 0)) && s="-$((-n))"
    while ((${#s} < $2)); do s=" $s"; done
    emit "$s"
}

cramf() { # CRAMF X W D: the REAL X with D decimals in W columns - the digits cut, not rounded
    local -i x=$1 w=$2 d=$3 neg=0 ip fr k
    local s=''
    if fge $x 0x47fa0000; then emit '>32000'; return; fi
    if fle $x 0xc7fa0000; then emit '<-32000'; return; fi
    if flt $x 0; then fneg $x; x=F neg=1; fi
    fifix $x; ip=I
    if ((d)); then
        ffloat $ip; fsub $x $F; x=F
        ffloat $((10 ** d)); fmul $F $x; fifix $F; fr=I
        for ((k = 0; k < d; k++)); do s=$((fr % 10))$s; ((fr /= 10)); done
        s=.$s
    fi
    while :; do s=$((ip % 10))$s; ((ip /= 10)); ((ip)) || break; done
    ((neg)) && s=-$s
    while ((${#s} < w)); do s=" $s"; done
    emit "$s"
}

cramlc() { # CRAMLC K X Y: " QUADRANT x - y" (K 1), " SECTOR x - y" (2), " x - y" (0)
    case $1 in 1) emit ' QUADRANT' ;; 2) emit ' SECTOR' ;; esac
    emit ' '; crami $2 1; emit ' - '; crami $3 1
}

cramen() { # CRAMEN TYPE: the thing's name
    case $1 in
        $IHR) emit 'ROMULAN' ;; $IHK) emit 'KLINGON' ;; $IHC) emit 'COMMANDER' ;; $IHS) emit 'SUPER-COMMANDER' ;;
        $IHSTAR) emit 'STAR' ;; $IHP) emit 'PLANET' ;; $IHB) emit 'STARBASE' ;; $IHBLANK) emit 'BLACK HOLE' ;;
    esac
}

crmena() { ((${1} == 1)) && emit '***'; cramen $2; emit ' AT'; cramlc $3 $4 $5; }   # CRMENA K TYPE KEY X Y

crmshp() { ((SHIP == IHE)) && emit 'ENTERPRISE'; ((SHIP == IHF)) && emit 'FAERIE QUEENE'; return 0; }

stars() { pout '******************************************************'; }

# ---- the random numbers ------------------------------------------------------------------------------------
# RANDOM (043670, in the program's own MACRO-11): SEED = 1029 * SEED + 65 (16 bits); RAND = (SEED >> 1) / 32768.
declare -i SEED=8#27124

rnd() { (( SEED = (1029 * SEED + 65) & 0xffff )); ffloat $((SEED >> 1)); fdiv $F 0x48000000; }   # F = RAND()

iran8() { # I1, I2: IRAN8, 1-8 each
    rnd; fmul $F 0x42000000; fadd $F $F_ONE; fifix $F; I1=I
    rnd; fmul $F 0x42000000; fadd $F $F_ONE; fifix $F; I2=I
}
iran10() { # I1, I2: IRAN10, 1-10 each
    rnd; fmul $F 0x42200000; fadd $F $F_ONE; fifix $F; I1=I
    rnd; fmul $F 0x42200000; fadd $F $F_ONE; fifix $F; I2=I
}
declare -i I1=0 I2=0

expran() { # F = EXPRAN(A): -A * ALOG(RAND() + 1E-7)
    local -i a
    rnd; fadd $F 0x34d6bf95; falog $F; a=F
    fneg $1; fmul $F $a
}

# ---- the COMMON ----------------------------------------------------------------------------------------------
# The program's COMMON (address 2412 on): its names are those of the CDC source where the two agree; REALs hold
# their bits (see above), arrays are indexed from 1 as in the FORTRAN, two-dimensional ones by I + 8 * J (the
# galaxy's 8 x 8: GALAXY, NEWSTUF, STARCH) or I + 10 * J (QUAD, the quadrant's 10 x 10 sectors); I is the row.
# Its end, from NENHERE on, is laid out as the RSX-11 build's COMMON of 1978 and not as the CDC one: ... ISCATE,
# CRYPROB, ICITE, (IPHWHO there; here DEBUG's switch, IDEBUG), BATX, BATY, CRACKS(12) - twelve REALs that each
# routine names for itself (EQUIVALENCE): HIT is CRACKS(1), SHUTUP CRACKS(2) (HELP's, NEWQAD's, as there),
# NOPLAQ CRACKS(3) (no plaque: the game was frozen, or DEBUG used), ATTACKED CRACKS(4), HEIGHT CRACKS(5)
# (PLANET's orbit). NOPLAQ, ATTACKED and IDEBUG are this program's names; the others are the RSX source's.
# /HOLLER/: the characters of the sectors and the scanner's kinds of items, as the words they are (two bytes).
declare -i IHEOL=0x4c45 IHREAL=0x4552 IHALPHA=0x4c41 IHS=0x2053 IHR=0x2052 IHC=0x2043 IHK=0x204b
declare -i IHGREEN=0x5247 IHRED=0x4452 IHYELLO=0x4c59 IHDOCKD=0x4b44 IHE=0x2045 IHF=0x2046 IHBLANK=0x2020
declare -i IHDOT=0x202e IHQUEST=0x203f IHP=0x2050 IHSTAR=0x202a IHB=0x2042

declare -i SNAP=0 DATE=0 REMKL=0 REMCOM=0 REMBASE=0 REMRES=0 REMTIME=0 STARKL=0 BASEKL=0 KILLK=0 KILLC=0
declare -ia GALAXY=() CX=() CY=() BASEQX=() BASEQY=() NEWSTUF=() QUAD=() KX=() KY=() KPOWER=() KDIST=()
declare -ia KAVGD=() DAMAGE=() STARCH=() FUTURE=() SNAPSHT=()
declare -ia PLNETX=() PLNETY=() PLNCLS=() PLNCRY=() PLNKNO=()   # PLNETS(I, 1-5): x, y, class, crystals, known
declare -i ISX=0 ISY=0 NSCREM=0 NROMKL=0 NROMREM=0 NSCKILL=0 ICRYSTL=0 NPLANKL=0
declare -i INKLING=0 INBASE=0 INRESOR=0 INCOM=0 INTIME=0 INSTAR=0 INENRG=0 INSHLD=0 INTORPS=0 INLSR=0 INDATE=0
declare -i ENERGY=0 SHIELD=0 SHLDUP=0 CONDIT=0 TORPS=0 SHIP=0 QUADX=0 QUADY=0 SECTX=0 SECTY=0 WARPFAC=0 WFACSQ=0
declare -i LSUPRES=0 LENGTH=0 SKILL=0 DIST=0 DIREC=0 TIME=0 BASEX=0 BASEY=0 DOCKFAC=0 KLHERE=0 COMHERE=0
declare -i CASUAL=0 NHELP=0 NKINKS=0 IDIDIT=0 GAMEWON=0 ALIVE=0 JUSTIN=0 RESTING=0 ALLDONE=0 DAMFAC=0 SHLDCHG=0
declare -i THINGX=0 THINGY=0 NDEVICE=0 PLANETX=0 PLANETY=0 INORBIT=0 LANDED=0 IPLANET=0 IMINE=0 INPLAN=0
declare -i NENHERE=0 ISHERE=0 NEUTZ=0 IRHERE=0 ICRAFT=0 IENTESC=0 ISCRAFT=0 ISATB=0 ISCATE=0 CRYPROB=0 ICITE=0
declare -i IDEBUG=0 BATX=0 BATY=0 HIT=0 SHUTUP=0 NOPLAQ=0 ATTACKED=0 HEIGHT=0
# After the COMMON and /HOLLER/: IFINSH, the FINISH that HELP or ABANDN leave for the main program to call (the
# RSX build calls FINISH from them; the name is this program's), then /PLAQ/ ISCORE, PERDATE, ISKILL (SCORE
# sets them; the citation is given them) and MOVCOM's KRAWLX, KRAWLY (below).
declare -i IFINSH=0 ISCORE=0 PERDATE=0
PASSWD=0000000000000000
DEVICE=(_ 'S. R. SENSORS' 'L. R. SENSORS' 'PHASERS' 'PHOTON TUBES' 'LIFE SUPPORT' 'WARP ENGINES'
        'IMPULSE ENGINES' 'SHIELDS' 'SUBSPACE RADIO' 'SHUTTLE CRAFT' 'COMPUTER' 'TRANSPORTER' 'SHIELD CONTROL')
declare -A QCH=([$IHS]='S ' [$IHR]='R ' [$IHC]='C ' [$IHK]='K ' [$IHE]='E ' [$IHF]='F ' [$IHBLANK]='  '
                [$IHDOT]='. ' [$IHQUEST]='? ' [$IHP]='P ' [$IHSTAR]='* ' [$IHB]='B ')

# the command table (006776) and the other words the program matches items against, as their 8 bytes
CMDS=(_ 53525343414e2020 4c525343414e2020 5048415345525320 50484f544f4e5320 4d4f564520202020 534849454c445320
      444f434b20202020 44414d4147455320 4348415254202020 494d50554c534520 5245535420202020 5741525020202020
      5354415455532020 53454e534f525320 4f52424954202020 5452414e53504f52 4d494e4520202020 4352595354414c53
      53485554544c4520 504c414e45545320 5245515545535420 5245504f52542020 434f4d5055544552 434f4d4d414e4453)

# ---- the main program (010446) -------------------------------------------------------------------------------
main_program() {
    local -i i
    NDEVICE=13
    prelim
    while :; do
        setup
        ICITE=0
        commands
        skip 2; stars; skip 1
        ((ICITE)) && dmpsav
        emit 'DO YOU WANT TO PLAY AGAIN'
        ja || break
    done
    skip 1
    pout 'MAY THE GREAT BIRD OF THE GALAXY ROOST UPON YOUR HOME PLANET.'
    skip 1
    the_end
}

commands() { # the commands until the game is over (010500-013052)
    local -i i
    while ((!ALLDONE)); do
        JUSTIN=0 TIME=0
        skip 1
        while :; do                                                   # 010532
            scan 1
            emit '  COMMAND'
            scan
            [[ $ITEM == 0000000000000000 ]] && ITEM=00000000000000ff  # (CROP's 255 before its mask: the item's 8th byte)
            crop "$ITEM"
            for ((i = 1; i <= 24; i++)); do and8 "$M" "${CMDS[i]}"; [[ $H == "$ITEM" ]] && break; done
            ((i <= 24)) && break
            i=0
            [[ ${ITEM:0:8} == 48454c50 ]] && i=25                         # HELP
            [[ $ITEM == 5445524d494e4154 ]] && i=26                       # TERMINAT
            [[ ${ITEM:0:14} == 4142414e444f4e ]] && i=27                  # ABANDON
            [[ $ITEM == 4445535452554354 ]] && i=28                       # DESTRUCT
            [[ ${ITEM:0:12} == 465245455a45 ]] && i=29                    # FREEZE
            [[ $ITEM == 4445415448524159 ]] && i=30                       # DEATHRAY
            [[ ${ITEM:0:10} == 4445425547 ]] && i=31                      # DEBUG
            ((i)) && break
            scan 1
            if ((KEY == IHEOL)); then pout 'BLANK LINE IGNORED'; continue; fi
            if ((SKILL > 2)); then pout 'UNRECOGNIZED COMMAND'; continue; fi
            pout 'UNRECOGNIZED COMMAND.  LEGAL COMMANDS ARE-'
            i=24; break
        done
        case $i in
            1) srscan 1; continue ;;
            2) lrscan; continue ;;
            3) phaser ;;
            4) photon ;;
            5) warp 1 ;;
            6) sheild 1
               if ((IDIDIT)); then attack 2; SHLDCHG=0; fi
               continue ;;
            7) dock; continue ;;
            8) dreprt; continue ;;
            9) chart 0; continue ;;
            10) impuls ;;
            11) wait_ ;;
            12) setwrp; continue ;;
            13) srscan 3; continue ;;
            14) planet 6; continue ;;
            15|17|19)
                case $i in 15) planet 2 ;; 17) planet 4 ;; 19) planet 7 ;; esac
                if ((TIME >> 16)) || flt ${FUTURE[1]} $DATE; then events; fi
                ICRAFT=0 ;;
            16) planet 3; continue ;;
            18) planet 5; continue ;;
            20) planet 1; continue ;;
            21) srscan 2; continue ;;
            22) report 0; continue ;;
            23) eta; continue ;;
            24) pout '   SRSCAN    MOVE      PHASERS   HELP'
                pout '   STATUS    IMPULSE   PHOTONS   ABANDON'
                pout '   LRSCAN    WARP      SHIELDS   DESTRUCT'
                pout '   CHART     REST      DOCK      TERMINATE'
                pout '   DAMAGES   REPORT    SENSORS   ORBIT'
                pout '   TRANSPORT MINE      CRYSTALS  SHUTTLE'
                pout '   PLANETS   REQUEST   DEATHRAY  FREEZE'
                pout '   COMPUTER  COMMANDS'
                continue ;;
            25) help_; ((IFINSH)) && finish $IFINSH; continue ;;
            26) scan 1; return ;;
            27) abandn; ((IFINSH)) && finish $IFINSH; continue ;;
            28) dstrct 0; continue ;;
            29) freeze; scan 1; continue ;;
            30) planet 8; ((IDIDIT)) || continue ;;
            31) dmpcom; continue ;;
        esac
        # 012012 / 011712: the command took time or was a fight
        ((IDIDIT)) || continue
        while :; do                                                       # 012716
            ((ALLDONE)) && return
            ((IDEBUG)) && pout '2500'
            if ((TIME)); then events; fi
            ((ALLDONE)) && return
            ((GALAXY[QUADX + 8 * QUADY] == 1000)) || break
            atover 0
        done
        if ((i != 5 && i != 10 && JUSTIN == 0)); then attack 2; fi
    done
}

# ---- the start --------------------------------------------------------------------------------------------
prelim() { # PRELIM (ov6 116422)
    ovl2 6
    skip 2
    pout '** U.T. -SUPER- STAR TREK **'
    skip 1
    pout 'LATEST UPDATE-31 MAR 77'
    pout 'ENEMIES HAVE PHOTON TORPEDOES'
    pout 'LOTS OF BUGS FIXED.'
    skip 1
    pout ' TO HAVE A MANUAL PRINTED, USE-'
    pout ' QUE &SST.DOC'
}

choose() { # CHOOSE (ov9 106144): the kind of game, its length, the level, the password; 1 (false) if a frozen
    local -i r                                                       # game was taken up
    ovl2 9
    NOPLAQ=0 SKILL=0 LENGTH=0
    CWX[1098]=0                                                       # (NOPLAQ = 0.0: the word after it too, 6636)
    while :; do                                                       # 107152
        pout 'WOULD YOU LIKE A REGULAR, TOURNAMENT, OR FROZEN GAME? '
        scan
        if matches 524547554c415200; then                          # REGULAR
            skip 2
            gtim; SEED=I
            break
        elif matches 544f55524e414d45; then                        # TOURNAME
            while :; do                                               # 111170
                scan
                THINGX=-1
                ((KEY == IHEOL)) || break
                emit 'TYPE IN NAME OR NUMBER OF TOURNAMENT-'
            done
            ((SEED = 16#${ITEM:2:2}${ITEM:0:2}))
            break
        elif matches 46524f5a454e2020; then                        # FROZEN
            thaw
            scan 1
            if [[ $PASSWD == 2020* ]]; then continue; fi               # (none: asked again)
            pout 'FROZEN GAME--CANNOT PRODUCE PLAQUE!'
            gtim; SEED=I
            NOPLAQ=-1
            return 1
        fi
        scan 1
    done
    while :; do                                                       # 107440
        scan
        if ((KEY != IHALPHA)); then
            scan 1
            if ((LENGTH == 0)); then emit 'WOULD YOU LIKE A SHORT, MEDIUM OR LONG GAME'; continue; fi
            if ((SKILL == 0)); then emit 'ARE YOU NOVICE, FAIR, GOOD, EXPERT OR EMERITUS'; continue; fi
            break
        fi
        matches 53484f5254004d45 && LENGTH=1                         # 'SHORT', with the bytes after it
        matches 4d454449554d0048 && LENGTH=2
        matches 4c4f4e4700484e4f && LENGTH=4
        matches 4e4f564943450048 && SKILL=1
        matches 4641495200484f47 && SKILL=2
        matches 474f4f4400484558 && SKILL=3
        matches 4558504552540048 && SKILL=4
        matches 454d455249545553 && SKILL=5
        ((SKILL * LENGTH)) && break
    done
    while :; do                                                       # 110272
        scan
        PASSWD=$ITEM
        scan 1
        ((KEY == IHEOL)) || break
        emit 'PLEASE TYPE IN A SECRET PASSWORD-'
    done
    [[ ${PASSWD:0:10} == 4445425547 ]] && IDEBUG=1                   # DEBUG
    ffloat $SKILL; fmul $F 0x40000000; DAMFAC=F
    rnd; fmul $F 0x41400000; fadd $F 0x41000000; fifix $F; REMBASE=I INBASE=I
    rnd; fmul $F 0x41c00000; fadd $F 0x41a00000; fifix $F; INPLAN=I
    rnd; fadd $F 0x41000000; r=F; ffloat $SKILL; fmul $r $F; fifix $F; NROMREM=I
    ((NSCREM = SKILL / 3))
    ffloat $LENGTH; fmul $F 0x41e00000; REMTIME=F INTIME=F
    local -i sk x
    ffloat $SKILL; sk=F
    rnd; fadd $F $F; fsub $sk $F; fadd $F $F_ONE; fmul $F $sk; fmul $F 0x3ecccccd; fadd $F 0x3f19999a; x=F
    fadd $x $x; fmul $F $INTIME; fifix $F; REMKL=I INKLING=I
    ffloat $INKLING; fmul $F 0x3e800000; x=F; rnd; fmul $x $F; x=F; ffloat $SKILL; fadd $x $F; fifix $F; INCOM=I
    ((REMCOM = INCOM < 10 ? INCOM : 10, INCOM = REMCOM))
    ffloat $((4 * INCOM + INKLING)); fmul $F $INTIME; REMRES=F INRESOR=F
    ((INKLING > 50 && (REMBASE = INBASE + 1, INBASE = REMBASE)))
    return 0
}

setup() { # SETUP (ov2 075434): a new galaxy
    local -i i j k n x y d g klumper
    ovl 2
    ALLDONE=0 GAMEWON=0 IDEBUG=0
    choose || return
    SHIP=IHE INENRG=0x469c4000 ENERGY=0x469c4000 INSHLD=0x461c4000 SHIELD=0x461c4000 SHLDUP=0 SHLDCHG=0
    INLSR=0x41800000 LSUPRES=0x41800000
    iran8; QUADX=I1 QUADY=I2
    iran10; SECTX=I1 SECTY=I2
    INTORPS=10 TORPS=10 WARPFAC=0x41a00000 WFACSQ=0x42c80000
    for ((i = 1; i <= NDEVICE; i++)); do DAMAGE[i]=0; done
    SHUTUP=0 BATX=0 BATY=0
    rnd; fmul $F 0x42f80000; fadd $F 0x42a00000; fifix $F
    ffloat $((I * 100)); INDATE=F DATE=F
    KILLK=0 KILLC=0 NKINKS=0 NHELP=0 RESTING=0 CASUAL=0 NROMKL=0 ISATB=0 ISCATE=0 IMINE=0 ICRYSTL=0 ICRAFT=0
    NSCKILL=0 NPLANKL=0 ISCRAFT=1 LANDED=-1 ALIVE=1 DOCKFAC=0x3f800000
    for ((i = 1; i <= 8; i++)); do for ((j = 1; j <= 8; j++)); do ((NEWSTUF[i + 8 * j] = 0, STARCH[i + 8 * j] = 0)); done; done
    fmul $INTIME 0x40000000; expran $F; fadd $F $DATE; FUTURE[1]=F               # supernova
    fmul $INTIME 0x40c00000; x=F; ffloat $REMCOM; fdiv $x $F; expran $F; fadd $F $DATE; FUTURE[2]=F   # tractor beam
    fmul $INTIME 0x40000000; expran $F; fadd $F $DATE; FUTURE[3]=F               # snapshot
    fmul $INTIME 0x3f99999a; expran $F; fadd $F $DATE; FUTURE[4]=F               # a base attacked
    FUTURE[5]=0x7249f2ca FUTURE[6]=0x7249f2ca
    ((NSCREM)) && { fadd $DATE 0x3f8e2eb2; FUTURE[6]=F; }                       # the Super-commander moves
    FUTURE[7]=0x7249f2ca
    INSTAR=0
    for ((i = 1; i <= 8; i++)); do
        for ((j = 1; j <= 8; j++)); do
            rnd; x=F; ffloat 9; fmul $x $F; x=F; ffloat 1; fadd $x $F; fifix $F
            ((INSTAR += I, GALAXY[i + 8 * j] = I))
        done
    done
    STARKL=0
    for ((i = 1; i <= INBASE; i++)); do                               # the starbases
        while :; do iran8; ((GALAXY[I1 + 8 * I2] >= 10)) || break; done
        BASEQX[i]=I1 BASEQY[i]=I2
        ((STARCH[I1 + 8 * I2] = -1, GALAXY[I1 + 8 * I2] += 10))
    done
    BASEKL=0
    ((n = INKLING - INCOM - NSCREM))                                  # the Klingons, in clumps
    ffloat $SKILL; fmul $F 0x3f800000; x=F; ffloat $((9 - LENGTH)); fmul $x $F; fadd $F $F_ONE; fifix $F
    ((klumper = I < 9 ? I : 9))
    while :; do                                                       # 100462
        rnd; fmul $F $F; fsub $F_ONE $F; x=F; ffloat $klumper; fmul $x $F; fifix $F; k=I
        ((k > n && (k = n)))
        while :; do iran8; ((g = GALAXY[I1 + 8 * I2] + 100 * k, g > 999)) || break; done
        ((GALAXY[I1 + 8 * I2] = g))
        ((n -= k))
        ((n)) || break
    done
    for ((i = 1; i <= INCOM; i++)); do                                # the commanders
        while :; do
            iran8; ((g = GALAXY[I1 + 8 * I2]))
            rnd; if ((g < 99)) && flt $F 0x40400000; then continue; fi
            ((g > 899)) && continue
            for ((j = 1; j < i; j++)); do ((CX[j] == I1 && CY[j] == I2)) && continue 2; done
            break
        done
        ((GALAXY[I1 + 8 * I2] += 100))
        CX[i]=I1 CY[i]=I2
    done
    for ((i = 1; i <= INPLAN; i++)); do                               # the planets
        while :; do iran8; ((NEWSTUF[I1 + 8 * I2] > 0)) || break; done
        ((NEWSTUF[I1 + 8 * I2] = 1))
        PLNETX[i]=I1 PLNETY[i]=I2
        rnd; fmul $F 0x41400000; fadd $F $F_ONE; fifix $F; PLNCLS[i]=I
        rnd; fmul $F 0x40c00000; fifix $F; PLNCRY[i]=I
        PLNKNO[i]=0
    done
    for ((i = 1; i <= NROMREM; i++)); do iran8; ((NEWSTUF[I1 + 8 * I2] += 10)); done   # the Romulans
    if ((NSCREM >= 1)); then                                          # the Super-commander
        while :; do iran8; ((g = GALAXY[I1 + 8 * I2], g > 899)) || break; done
        ISX=I1 ISY=I2
        ((GALAXY[I1 + 8 * I2] = 100 + g))
    fi
    fifix $DATE; d=I
    skip 3
    SNAP=0
    rnd
    if fgt $F 0x3ecccccd || ((THINGX == -1)); then THINGX=0 THINGY=0; else iran8; THINGX=I1 THINGY=I2; fi
    if ((SKILL == 1)); then
        emit 'IT IS STARDATE '; crami $d 4; pout '.  THE FEDERATION IS BEING ATTACKED BY'
        pout 'A DEADLY KLINGON INVASION FORCE.  AS CAPTAIN OF THE UNITED'
        pout 'STARSHIP U.S.S. ENTERPRISE, IT IS YOUR MISSION TO SEEK OUT'
        emit 'AND DESTROY THIS INVASION FORCE OF '; crami $INKLING 0; pout ' BATTLE CRUISERS.'
        emit 'YOU HAVE AN INITIAL ALLOTMENT OF '; cramf $INTIME 0 1; pout ' STARDATES TO COMPLETE'
        pout 'YOUR MISSION.'
        pout 'AS YOU PROCEED YOU MAY BE GIVEN MORE TIME.'
        skip 1
        emit 'YOU WILL HAVE'; crami $INBASE 2; pout ' SUPPORTING STARBASES.'
        skip 1
        emit 'STARBASE LOCATIONS- '
    else
        emit 'STARDATE'; crami $d 5
        skip 2
        crami $INKLING 5; pout ' KLINGONS'
        pout 'AN UNKNOWN NUMBER OF ROMULANS'
        ((NSCREM)) && pout 'AND ONE (GULP) <SUPER-COMMANDER>.'
        fifix $INTIME; crami $I 5; pout ' STARDATES'
        crami $INBASE 5; emit ' STARBASES-  QUADRANTS  '
    fi
    for ((i = 1; i <= INBASE; i++)); do
        cramlc 0 ${BASEQX[i]} ${BASEQY[i]}
        ((i < INBASE)) && emit ', '
    done
    skip 2
    emit 'THE ENTERPRISE IS CURRENTLY IN'; cramlc 1 $QUADX $QUADY; emit ','; cramlc 2 $SECTX $SECTY
    skip 2
    emit 'GOOD LUCK.'
    ((NSCREM)) && emit "  YOU'LL NEED IT."
    skip 1
    newqad
    ((NENHERE)) && SHLDUP=1
    ((NEUTZ)) && attack 0
    return 0
}

newcnd() { # NEWCND (ov8 113302): the condition
    ovl2 8
    CONDIT=IHGREEN
    flt $ENERGY 0x457a0000 && CONDIT=IHYELLO
    ((GALAXY[QUADX + 8 * QUADY] > 99 || NEWSTUF[QUADX + 8 * QUADY] > 9)) && CONDIT=IHRED
    return 0
}

dropin() { # DROPIN WHAT: into an empty sector at random (ov8 116734); I1, I2 its place
    ovl2 8
    while :; do iran10; ((QUAD[I1 + 10 * I2] != IHDOT)) || break; done
    ((QUAD[I1 + 10 * I2] = $1))
}

newqad() { # NEWQAD (ov8 113440): the quadrant entered
    local -i q n st i j x y
    ovl2 8
    ATTACKED=1 JUSTIN=1 BASEX=0 BASEY=0 KLHERE=0 COMHERE=0 PLANETX=0 PLANETY=0 ISHERE=0 IRHERE=0 IPLANET=0
    NENHERE=0 NEUTZ=0 INORBIT=0 LANDED=-1 IENTESC=0
    ((ISCATE)) && ISCATE=0 IENTESC=1
    ((q = GALAXY[QUADX + 8 * QUADY]))
    if ((q > 999)); then                                              # a supernova's remains
        for ((i = 1; i <= 10; i++)); do for ((j = 1; j <= 10; j++)); do ((QUAD[i + 10 * j] = IHDOT)); done; done
        return
    fi
    ((KLHERE = q / 100, n = NEWSTUF[QUADX + 8 * QUADY], IRHERE = n / 10, n -= 10 * IRHERE, NENHERE = KLHERE + IRHERE))
    for ((i = 1; i <= 10; i++)); do for ((j = 1; j <= 10; j++)); do ((QUAD[i + 10 * j] = IHDOT)); done; done
    ((QUAD[SECTX + 10 * SECTY] = SHIP))
    if ((q >= 100)); then
        ((q -= KLHERE * 100))
        for ((i = 1; i <= KLHERE; i++)); do                              # the Klingons
            dropin $IHK; x=I1 y=I2
            KX[i]=x KY[i]=y
            ffloat $(((SECTX - x) * (SECTX - x) + (SECTY - y) * (SECTY - y))); fsqrt $F; KAVGD[i]=F KDIST[i]=F
            rnd; fmul $F 0x44160000; fadd $F 0x44960000; st=F; ffloat $SKILL; fmul $F 0x42c80000; fadd $st $F
            KPOWER[i]=F
        done
        if ((REMCOM)); then                                              # a commander: the last of them
            for ((i = 1; i <= REMCOM; i++)); do ((CX[i] == QUADX && CY[i] == QUADY)) && break; done
            if ((i <= REMCOM)); then
                ((QUAD[x + 10 * y] = IHC))
                rnd; fmul $F 0x44c80000; fadd $F 0x456d8000; st=F; ffloat $SKILL; fmul $F 0x43480000; fadd $st $F
                KPOWER[KLHERE]=F
                COMHERE=1
            fi
        fi
        i=KLHERE
        if ((QUADX == ISX && QUADY == ISY)); then                        # the Super-commander
            if ((COMHERE)); then
                ((i = KLHERE - 1))
                if ((i)); then x=KX[i] y=KY[i]
                else ((x = QUAD[10 + 10 * 10], y = KX[20])); fi            # (KX(0), KY(0): the words before)
            fi
            (( (10 * y < -32768 || 10 * y > 32767) )) && ots_error 1        # (the runtime's multiply)
            ((QUAD[x + 10 * y] = IHS))
            rnd; fmul $F 0x44c80000; fadd $F 0x4592e000; st=F; ffloat $SKILL; fmul $F 0x43fa0000; fadd $st $F
            KPOWER[i]=F
            ISCATE=1 ISHERE=1
        fi
    fi
    if ((IRHERE)); then
        for ((i = KLHERE + 1; i <= NENHERE; i++)); do                    # the Romulans
            dropin $IHR; x=I1 y=I2
            KX[i]=x KY[i]=y
            ffloat $(((SECTX - x) * (SECTX - x) + (SECTY - y) * (SECTY - y))); fsqrt $F; KAVGD[i]=F KDIST[i]=F
            rnd; fmul $F 0x44c80000; fadd $F 0x44e10000; st=F; ffloat $SKILL; fmul $F 0x43480000; fadd $st $F
            KPOWER[i]=F
        done
    fi
    sortkl
    if ((q >= 10)); then ((q -= 10)); dropin $IHB; BASEX=I1 BASEY=I2; fi
    if ((n)); then
        for ((i = 1; i <= INPLAN; i++)); do
            IPLANET=i
            ((PLNETX[i] == QUADX && PLNETY[i] == QUADY)) && break
        done
        if ((i > INPLAN)); then IPLANET=0; else dropin $IHP; PLANETX=I1 PLANETY=I2; fi
    fi
    newcnd
    for ((i = 1; i <= q; i++)); do dropin $IHSTAR; done
    if ((IRHERE && !KLHERE && !BASEX)); then                             # the Neutral Zone
        if ((!(DAMAGE[9] >> 16) || DAMAGE[9] >> 31)); then
            skip 1
            pout 'LT. UHURA-  "CAPTAIN, AN URGENT MESSAGE.'
            pout "  I'LL PUT IT ON AUDIO.\" CLICK"
            skip 1
            pout '  "INTRUDER!  YOU HAVE VIOLATED THE ROMULAN NEUTRAL ZONE."'
            pout '  "LEAVE AT ONCE, OR YOU WILL BE DESTROYED!"'
        fi
        NEUTZ=1
    fi
    ((SHUTUP)) && return
    if ((THINGX == QUADX && THINGY == QUADY)); then                      # the thing
        dropin $IHQUEST
        THINGX=0 THINGY=0
        if ((!DAMAGE[1])); then
            skip 1
            pout 'MR. SPOCK-  "CAPTAIN, THIS IS MOST UNUSUAL.'
            pout '     PLEASE EXAMINE YOUR SHORT-RANGE SCAN."'
        fi
    fi
    for ((i = 1; i <= 3; i++)); do                                       # black holes
        rnd; fgt $F 0x40000000 && dropin $IHBLANK
    done
    return 0
}

sortkl() { # SORTKL (ov8 124216): the enemies by distance, bubble sort
    local -i n i sw t
    ovl2 8
    ((NENHERE > 1)) || return 0
    ((n = NENHERE - 1))
    while :; do
        sw=0
        for ((i = 1; i <= n; i++)); do
            if fgt ${KDIST[i]} ${KDIST[i + 1]}; then
                t=KDIST[i] KDIST[i]=KDIST[i+1] KDIST[i+1]=t
                t=KAVGD[i] KAVGD[i]=KAVGD[i+1] KAVGD[i+1]=t
                t=KX[i] KX[i]=KX[i+1] KX[i+1]=t
                t=KY[i] KY[i]=KY[i+1] KY[i+1]=t
                t=KPOWER[i] KPOWER[i]=KPOWER[i+1] KPOWER[i+1]=t
                sw=1
            fi
        done
        ((sw)) || break
    done
}

# ---- scans and reports -------------------------------------------------------------------------------------
declare -i REQ=0
REQCODE=(_ 4441 434f 504f 4c53 5741 454e 544f 5348 4b4c 5449)   # DA CO PO LS WA EN TO SH KL TI

srscan() { # SRSCAN K (ov3 075320): 1 the short-range scan (and the status beside it), 2 REQUEST, 3 STATUS
    local -i k=$1 grid=-1 stat=-1 chartf=0 row col line len
    ovl 3
    case $k in
        1)  ((DAMAGE[1] >> 16)) && pout 'S.R. SENSORS DAMAGED'
            scan
            if ((KEY != IHEOL)); then
                [[ ${ITEM:0:2} == 43 ]] && chartf=1                        # C: the chart after it
                ((chartf)) && page0
                [[ ${ITEM:0:2} == 4e ]] && stat=0                          # N: no status
            fi
            scan 1
            ((DAMAGE[1] >> 16)) || ((STARCH[QUADX + 8 * QUADY] = 1))
            ((chartf)) || skip 1
            pout '   1 2 3 4 5 6 7 8 9 10' ;;
        2)  while :; do                                                    # 077242
                scan
                crop "$ITEM"
                len=2
                [[ ${M:0:4} == ff00 ]] && len=1
                if ((KEY == IHALPHA)); then
                    for ((REQ = 1; REQ <= 10; REQ++)); do
                        [[ ${ITEM:0:2*len} == "${REQCODE[REQ]:0:2*len}" ]] && break
                    done
                    ((REQ <= 10)) && break
                    pout 'UNRECOGNIZED REQUEST.  LEGAL REQUESTS ARE-'
                    pout '  DATE, CONDITION, POSITION, LSUPPORT, WARPFACTOR,'
                    pout '  ENERGY, TORPEDOES, SHIELDS, KLINGONS, TIME.'
                    skip 1
                fi
                scan 1
                emit 'INFORMATION DESIRED'
            done
            scan 1; grid=0; skip 1 ;;
        3)  scan 1; grid=0; skip 1 ;;
    esac
    for ((row = 1; row <= 10; row++)); do
        line=row
        ((REQ)) && line=REQ
        if ((grid)); then
            crami $row 2; emit ' '
            for ((col = 1; col <= 10; col++)); do
                if ((DAMAGE[1] >> 16 && ((row - SECTX) ** 2 > 1 || (col - SECTY) ** 2 > 1))); then
                    emit '- '
                else
                    emit "${QCH[${QUAD[row + 10 * col]}]}"
                fi
            done
            if ((!stat)); then emit $'\r\n'; continue; fi
        fi
        case $line in
            1) emit ' STARDATE      '; cramf $DATE 0 1; emit $'\r\n' ;;
            2) ((CONDIT != IHDOCKD)) && newcnd
               emit ' CONDITION     '
               case $CONDIT in $IHRED) pout RED ;; $IHGREEN) pout GREEN ;; $IHYELLO) pout YELLOW ;; $IHDOCKD) pout DOCKED ;; esac ;;
            3) emit ' POSITION     '; cramlc 0 $QUADX $QUADY; emit ','; cramlc 0 $SECTX $SECTY; emit $'\r\n' ;;
            4) emit ' LIFE SUPPORT  '
               if ((!DAMAGE[5])); then emit 'ACTIVE'
               elif ((CONDIT == IHDOCKD)); then emit 'DAMAGED, SUPPORTED BY STARBASE'
               else emit 'DAMAGED, RESERVES='; cramf $LSUPRES 4 2
               fi
               emit $'\r\n' ;;
            5) emit ' WARP FACTOR   '; cramf $WARPFAC 0 1; emit $'\r\n' ;;
            6) emit ' ENERGY        '; cramf $ENERGY 0 2; emit $'\r\n' ;;
            7) emit ' TORPEDOES     '; crami $TORPS 1; emit $'\r\n' ;;
            8) emit ' SHIELDS       '
               if ((DAMAGE[8])); then emit 'DAMAGED, '; elif ((!SHLDUP)); then emit 'DOWN, '; else emit 'UP, '; fi
               fmul $SHIELD 0x43c80000; fdiv $F $INSHLD; fadd $F 0x40000000; fifix $F; crami $I 1
               emit ' PCT '
               fifix $SHIELD; crami $I 1
               pout ' UNITS' ;;
            9) emit ' KLINGONS LEFT '; crami $REMKL 1; emit $'\r\n' ;;
            10) emit ' TIME LEFT     '; cramf $REMTIME 0 2; emit $'\r\n' ;;
        esac
        if ((REQ)); then REQ=0; return; fi
    done
    ((chartf)) && chart 1
    return 0
}

lrscan() { # LRSCAN (ov6 115636)
    local -i x y v
    ovl2 6
    scan 1
    if ((DAMAGE[2])); then pout 'L. R. SENSORS DAMAGED.'; return; fi
    skip 1
    emit 'L. R. SCAN FOR'; cramlc 1 $QUADX $QUADY; emit $'\r\n'
    for ((x = QUADX - 1; x <= QUADX + 1; x++)); do
        for ((y = QUADY - 1; y <= QUADY + 1; y++)); do
            v=-1
            if ((x != 0 && x <= 8 && y != 0 && y <= 8)); then ((v = GALAXY[x + 8 * y], STARCH[x + 8 * y] = 1)); fi
            crami $v 5
        done
        emit $'\r\n'
    done
}

chart() { # CHART K (ov6 106144): the star chart (K 0: and where the ship is)
    local -i i j s
    ovl2 6
    skip 1
    scan 1
    pout 'STAR CHART FOR THE KNOWN GALAXY'
    skip 1
    pout '      1    2    3    4    5    6    7    8'
    pout '    ----------------------------------------'
    pout '  -'
    for ((i = 1; i <= 8; i++)); do
        crami $i 1; emit ' -'
        for ((j = 1; j <= 8; j++)); do
            ((s = STARCH[i + 8 * j]))
            if ((s < 0)); then emit '  .1.'
            elif ((s == 0)); then emit '  ...'
            elif ((s > 999)); then crami $((s - 1000)) 5
            else crami ${GALAXY[i + 8 * j]} 5
            fi
        done
        emit $'\r\n'
        pout '  -'
    done
    (($1)) && return
    skip 1
    crmshp; emit ' IS CURRENTLY IN'; cramlc 1 $QUADX $QUADY; emit $'\r\n'
}

dreprt() { # DREPRT (ov6 111330): the damage report
    local -i i any=0
    ovl2 6
    scan 1
    for ((i = 1; i <= NDEVICE; i++)); do
        fle ${DAMAGE[i]} 0 && continue
        if ((!any)); then
            skip 1
            pout 'DEVICE               -REPAIR TIMES-'
            pout '                   IN FLIGHT   DOCKED'
            any=1
        fi
        emit '  '
        printf -v H '%-16s' "${DEVICE[i]}"; emit "$H"
        fadd ${DAMAGE[i]} 0x3ca3d70a; cramf $F 8 2
        fmul ${DAMAGE[i]} $DOCKFAC; fadd $F 0x3ca3d70a; cramf $F 10 2
        emit $'\r\n'
    done
    ((any)) || pout 'ALL DEVICES FUNCTIONAL.'
}

dock() { # DOCK (ov6 110604)
    ovl2 6
    scan 1
    if ((CONDIT == IHDOCKD)); then pout 'ALREADY DOCKED.'; return; fi
    if ((INORBIT)); then pout 'YOU MUST FIRST LEAVE STANDARD ORBIT.'; return; fi
    if ((!BASEX || (SECTX - BASEX) ** 2 > 1 || (SECTY - BASEY) ** 2 > 1)); then
        crmshp; pout ' NOT ADJACENT TO BASE.'; return
    fi
    CONDIT=IHDOCKD
    pout 'DOCKED.'
    flt $ENERGY $INENRG && ENERGY=INENRG
    SHIELD=INSHLD TORPS=INTORPS LSUPRES=INLSR
    return 0
}

setwrp() { # SETWRP (ov6 117032): WARP, the warp factor
    local -i w old
    ovl2 6
    while :; do
        scan; w=AITEM
        scan 1
        ((KEY == IHEOL)) || break
        emit ' WARP FACTOR-'
    done
    if ((KEY != IHREAL)); then pout '"BEG YOUR PARDON, CAPTAIN?"'; return; fi
    if fgt ${DAMAGE[6]} 0x42200000; then pout 'WARP ENGINES INOPERATIVE.'; return; fi
    if ((DAMAGE[6] >> 16 && !(DAMAGE[6] >> 31))) && fgt $w 0x41800000; then
        pout 'ENGINEER SCOTT-  "I'"'"'M DOING MY BEST, CAPTAIN,'
        pout '  BUT RIGHT NOW WE CAN ONLY GO WARP 4."'
        return
    fi
    if flt $w $F_ONE; then pout 'HELMSMAN SULU-  "WE CAN'"'"'T GO BELOW WARP 1, CAPTAIN."'; return; fi
    if fgt $w 0x42200000; then pout 'HELMSMAN SULU-  "OUR TOP SPEED IS WARP 10, CAPTAIN."'; return; fi
    old=WARPFAC
    WARPFAC=w
    fmul $WARPFAC $WARPFAC; WFACSQ=F
    if fle $WARPFAC $old || fle $WARPFAC 0x41c00000; then
        emit 'HELMSMAN SULU-  "WARP FACTOR '; cramf $WARPFAC 0 1; pout ', CAPTAIN."'
    elif flt $WARPFAC 0x42000000; then
        pout 'ENGINEER SCOTT-  "AYE, BUT OUR MAXIMUM SAFE SPEED IS WARP 6."'
    elif ((WARPFAC == 0x42200000)); then
        pout 'ENGINEER SCOTT-  "AYE, CAPTAIN, WE'"'"'LL TRY IT."'
    else
        pout 'ENGINEER SCOTT-  "AYE, CAPTAIN, BUT OUR ENGINES MAY NOT TAKE IT."'
    fi
}

# ---- moving ------------------------------------------------------------------------------------------------
getcd() { # GETCD (ov6 112504): the course and distance (DIREC, in clock hours; DIST) - DIREC -1: none
    local -i qx=QUADX qy=QUADY dx=0 dy=0 mode=0 asked=0 a1 a2 a3 a4 sx sy st
    ovl2 6
    if ((LANDED == 1)); then
        pout "DUMMY!  YOU CAN'T LEAVE STANDARD ORBIT UNTIL YOU"
        emit 'ARE BACK ABOARD THE '; crmshp; pout '.'
        DIREC=0xc0800000; scan 1; return
    fi
    scan
    if ((KEY == IHEOL)); then
        if ((DAMAGE[11])); then st=4; else st=1; fi
    elif ((KEY == IHALPHA)); then st=3
    else dx=AITEM st=9
    fi
    while :; do
        case $st in
            1)  emit 'MANUAL OR AUTOMATIC'; asked=1                              # 113642
                scan
                if ((KEY == IHALPHA)); then st=3; else scan 1; fi ;;
            3)  if matches 4d414e55414c2020; then st=7                           # 113754: MANUAL
                elif matches 4155544f4d415449; then                              # AUTOMATI
                    if ((DAMAGE[11])); then st=4; else st=5; fi
                else scan 1; st=1
                fi ;;
            4)  pout 'COMPUTER DAMAGED; MANUAL MOVEMENT ONLY.'; scan 1; st=8 ;;   # 114100
            5)  scan                                                             # 114144
                if ((KEY == IHEOL)); then emit 'DESTINATION QUADRANT AND/OR SECTOR-'; asked=1; continue; fi
                ((KEY == IHREAL)) || { st=99; continue; }
                a1=AITEM; scan
                ((KEY == IHREAL)) || { st=99; continue; }
                a2=AITEM; scan
                if ((KEY != IHREAL)); then
                    fadd $a1 0x40000000; fifix $F; sx=I
                    fadd $a2 0x40000000; fifix $F; sy=I
                    mode=1
                else
                    a3=AITEM; scan
                    ((KEY == IHREAL)) || { st=99; continue; }
                    a4=AITEM
                    fadd $a1 0x40000000; fifix $F; qx=I
                    fadd $a2 0x40000000; fifix $F; qy=I
                    fadd $a3 0x40000000; fifix $F; sx=I
                    fadd $a4 0x40000000; fifix $F; sy=I
                fi
                if ((qx < 1 || qx > 8 || qy < 1 || qy > 8 || sx < 1 || sx > 10 || sy < 1 || sy > 10)); then st=99; continue; fi
                skip 1
                if ((mode != 1)); then pout 'ENSIGN CHEKOV-  "COURSE LAID IN, CAPTAIN."'
                elif ((asked == 1)); then
                    emit 'HELMSMAN SULU-  "COURSE LOCKED IN FOR'; cramlc 2 $sx $sy; pout '."'
                fi
                ffloat $((qy - QUADY)); dx=F; ffloat $((sy - SECTY)); fmul $F 0x3ecccccd; fadd $dx $F; dx=F
                ffloat $((QUADX - qx)); dy=F; ffloat $((SECTX - sx)); fmul $F 0x3ecccccd; fadd $dy $F; dy=F
                st=10 ;;
            7)  scan; dx=AITEM mode=2                                            # 114612
                if ((KEY == IHEOL)); then st=8; continue; fi
                ((KEY == IHREAL)) || { st=99; continue; }
                st=9 ;;
            8)  emit 'X AND Y DISPLACEMENTS-'; st=7 ;;                           # 114662
            9)  scan; dy=AITEM; st=10 ;;                                          # 114724
            10) if ((!(dx >> 16) && !(dy >> 16))); then DIREC=0xc0800000; break; fi   # 115344
                if ((mode == 2)); then skip 1; pout 'HELMSMAN SULU-  "AYE, SIR."'; fi
                fmul $dx $dx; a1=F; fmul $dy $dy; fadd $a1 $F; fsqrt $F; DIST=F
                fatan2 $dx $dy; fmul $F 0x40f47645; DIREC=F
                ((DIREC >> 31)) && { fadd $DIREC 0x42400000; DIREC=F; }
                break ;;
            99) skip 1; pout '"BEG YOUR PARDON, CAPTAIN?"'; DIREC=0xc0800000; break ;;   # 115554
        esac
    done
    scan 1
}

warp() { # WARP K (ov4 070352): the move under warp (K 2: ATOVER's hurl)
    local -i pow d wrn x tdm=0 tw=0 ex ey m n i sx sy fx fy
    ovl 4
    if (($1 != 2)); then
        IDIDIT=0
        if fgt ${DAMAGE[6]} 0x42200000; then skip 1; pout 'WARP ENGINES INOPERATIVE.'; scan 1; return; fi
        if ((DAMAGE[6] >> 16)) && fgt $WARPFAC 0x41800000; then
            pout 'ENGINEER SCOTT-  "SORRY, CAPTAIN.  UNTIL THIS DAMAGE'
            pout '  IS REPAIRED, I CAN ONLY GIVE YOU WARP 4."'
            scan 1; return
        fi
        getcd
        flt $DIREC 0 && return
        fadd $DIST 0x3e4ccccd; fmul $F $WARPFAC; fmul $F $WARPFAC; fmul $F $WARPFAC; pow=F
        ffloat $((SHLDUP + 1)); fmul $pow $F; pow=F
        if ! flt $pow $ENERGY; then
            IDIDIT=0
            skip 1
            pout '"ENGINEERING TO BRIDGE--'
            fmul $pow 0x40000000
            if ((SHLDUP)) && ! fgt $F $ENERGY; then
                pout "  WE HAVEN'T THE ENERGY TO GO THAT FAR WITH THE SHIELDS UP.\""
                return
            fi
            fadd $DIST 0x3e4ccccd; fdiv $ENERGY $F; fpow $F 0x3faaaaab; fifix $F; wrn=I
            if ((wrn <= 0)); then pout "  WE CAN'T DO IT, CAPTAIN.  WE HAVEN'T THE ENERGY.\""; return; fi
            emit "  WE HAVEN'T THE ENERGY.  BUT WE COULD DO IT AT WARP "; crami $wrn 1
            if ((!SHLDUP)); then pout '."'; return; fi
            pout ','
            pout "  IF YOU'LL LOWER THE SHIELDS.\""
            return
        fi
        fmul $DIST 0x42200000; fdiv $F $WFACSQ; TIME=F
        fmul $REMTIME 0x404ccccd
        if ! flt $TIME $F; then
            skip 1
            pout 'FIRST OFFICER SPOCK-  "CAPTAIN, I COMPUTE THAT SUCH'
            emit '  A TRIP WOULD REQUIRE APPROXIMATELY '
            fmul $TIME 0x43c80000; fdiv $F $REMTIME; cramf $F 0 2
            pout ' PCT OF OUR'
            emit '  REMAINING TIME.  ARE YOU SURE THIS IS WISE?"'
            if ! ja; then IDIDIT=0; return; fi
        fi
    fi
    # 073056: the engines may be damaged, or a time warp entered, unless something is in the way
    if fgt $WARPFAC 0x41c00000; then
        fsub 0x41c00000 $WARPFAC; fmul $F $F; fmul $F $DIST; fdiv $F 0x43855555; x=F
        rnd; fgt $x $F && tdm=1
        if ((tdm)); then rnd; fmul $F $DIST; DIST=F; fi
        tw=0
        if ! flt $WARPFAC 0x42200000; then fmul $DIST 0x40000000; x=F; rnd; fgt $x $F && tw=1; fi
        if ((tdm || tw)); then
            fsub 0x42700000 $DIREC; fmul $F 0x40060aa3; x=F
            fsin $x; fneg $F; ex=F; fcos $x; ey=F
            fabs $ey; m=F; fabs $ex; famax1 $F $m; m=F
            fdiv $ex $m; ex=F; fdiv $ey $m; ey=F
            fmul $DIST 0x42200000; fmul $F $m; fadd $F 0x40000000; fifix $F; n=I
            ffloat $SECTX; fx=F; ffloat $SECTY; fy=F
            if ((n)); then
                for ((i = 1; i <= n; i++)); do
                    fadd $fx $ex; fx=F; fadd 0x40000000 $fx; fifix $F; sx=I
                    ((sx < 1 || sx > 10)) && break
                    fadd $fy $ey; fy=F; fadd 0x40000000 $fy; fifix $F; sy=I
                    ((sy < 1 || sy > 10)) && break
                    if ((QUAD[sx + 10 * sy] != IHDOT)); then tdm=0 tw=0; fi
                done
            fi
        fi
    fi
    move
    ((ALLDONE)) && return
    fmul $WARPFAC $DIST; fmul $F $WARPFAC; fmul $F $WARPFAC; pow=F; ffloat $((SHLDUP + 1)); fmul $pow $F
    fsub $ENERGY $F; ENERGY=F
    if ! fgt $ENERGY 0; then finish 4; return; fi
    fmul $DIST 0x42200000; fdiv $F $WFACSQ; TIME=F
    ((tw)) && timwrp
    if ((tdm)); then
        rnd; fmul $F 0x41400000; fadd $F $F_ONE; fmul $F $DAMFAC; DAMAGE[6]=F
        skip 1
        pout '"ENGINEERING TO BRIDGE--'
        pout '  SCOTT HERE.  THE WARP ENGINES ARE DAMAGED.'
        pout "  WE'LL HAVE TO REDUCE SPEED TO WARP 4.\""
    fi
    IDIDIT=1
}

declare -a SNAPV=(REMKL REMCOM REMBASE REMRES REMTIME STARKL BASEKL KILLK KILLC ISX ISY NSCREM NROMKL NROMREM NSCKILL
                  ICRYSTL NPLANKL)
declare -a SNAPA=(GALAXY CX CY BASEQX BASEQY NEWSTUF PLNETX PLNETY PLNCLS PLNCRY PLNKNO)
copy_array() { # copy_array FROM TO: the elements with their indices
    local -n from=$1 to=$2
    local i
    to=()
    for i in "${!from[@]}"; do to[i]=${from[i]}; done
}
snapshot() { # (EVENTS 036054) SNAPSHT = the COMMON from DATE to NPLANKL
    local v
    SNAP_DATE=$DATE
    for v in "${SNAPV[@]}"; do eval "SNAP_$v=\$$v"; done
    for v in "${SNAPA[@]}"; do copy_array $v SNAP_$v; done
}
restore_snapshot() { # (TIMWRP) the COMMON from REMKL on back from SNAPSHT (DATE as the caller sets it)
    local v
    for v in "${SNAPV[@]}"; do eval "$v=\$SNAP_$v"; done
    for v in "${SNAPA[@]}"; do copy_array SNAP_$v $v; done
}

timwrp() { # TIMWRP (ov4 066636): the time warp
    local -i r old i j
    ovl 4
    pslow '***TIME WARP ENTERED.'
    rnd
    if ((SNAP)) && flt $F 0x40000000; then                                 # back to the snapshot
        old=DATE DATE=SNAP_DATE
        emit 'YOU ARE TRAVELLING BACKWARD IN TIME '
        fsub $old $DATE; cramf $F 0 2
        pout ' STARDATES.'
        SNAP=0
        restore_snapshot
        if ((REMCOM)); then
            ffloat $REMCOM; fdiv $INTIME $F; expran $F; fadd $F $DATE; FUTURE[2]=F
            fmul $INTIME 0x3f99999a; expran $F; fadd $F $DATE; FUTURE[4]=F
        fi
        fmul $INTIME 0x40000000; expran $F; fadd $F $DATE; FUTURE[1]=F
        fmul $INTIME 0x40000000; expran $F; fadd $F $DATE; FUTURE[3]=F
        ((NSCREM)) && FUTURE[6]=0x3f8e2eb2
        ISATB=0 FUTURE[5]=0x7249f2ca FUTURE[7]=0x7249f2ca BATX=0 BATY=0
        for ((i = 1; i <= 8; i++)); do for ((j = 1; j <= 8; j++)); do
            ((STARCH[i + 8 * j] > 1 && (STARCH[i + 8 * j] = 1)))
        done; done
        pout 'SPOCK HAS RECONSTRUCTED A CORRECT STAR CHART FROM MEMORY.'
    else                                                                   # forward
        rnd; r=F
        fmul $INTIME 0xc0000000; old=F; falog $r; fmul $old $F; TIME=F
        emit 'YOU ARE TRAVELLING FORWARD IN TIME '
        cramf $TIME 0 2
        pout ' STARDATES.'
        fadd ${FUTURE[2]} $TIME; FUTURE[2]=F
    fi
    newqad
}

atover() { # ATOVER K (ov4 064006): the automatic override out of a supernova's quadrant (K 1: the tractor beam's)
    local -i x y
    ovl 4
    scan 1
    if ((LANDED == 1)); then
        if ((DAMAGE[12])); then finish 16; return; fi
        pout 'SCOTTY RUSHES TO THE TRANSPORTER CONTROLS.'
        if ((SHLDUP)); then pout "BUT WITH THE SHIELDS UP IT'S HOPELESS."; finish 16; return; fi
        pslown 'HIS DESPERATE ATTEMPT TO RESCUE YOU . . . '
        rnd
        if ! fgt $F 0x40000000; then pout 'FAILS.'; finish 16; return; fi
        pout 'SUCCEEDS!'
        if ((IMINE)); then
            IMINE=0
            emit 'THE CRYSTALS MINED WERE '
            rnd
            if ! fgt $F 0x3f800000; then pout 'LOST.'; else pout 'SAVED.'; ICRYSTL=1; fi
        fi
    fi
    (($1)) && return
    ((ICRAFT)) && finish 17
    ((ALLDONE)) && return
    skip 1
    ((JUSTIN)) && atover_alert
    while :; do
        emit '***EMERGENCY AUTOMATIC OVERRIDE ATTEMPTS'; emit ' TO HURL '; crmshp; pout ''
        pout 'SAFELY OUT OF QUADRANT.'
        ((STARCH[QUADX + 8 * QUADY] = 1))
        if ((DAMAGE[6])); then skip 1; pout 'WARP ENGINES DAMAGED.'; finish 8; return; fi
        rnd; fadd $F $F; fadd $F 0x41c00000; WARPFAC=F
        fmul $WARPFAC $WARPFAC; WFACSQ=F
        emit 'WARP FACTOR SET TO '; cramf $WARPFAC 0 1; pout ''
        fmul $ENERGY 0x40400000; x=F
        fmul $WARPFAC $WARPFAC; fmul $F $WARPFAC; y=F; ffloat $((SHLDUP + 1)); fmul $y $F; fdiv $x $F; x=F
        rnd; fadd $F $F; fadd $F 0x40b50481; famin1 $x $F; DIST=F
        fmul $DIST 0x42200000; fdiv $F $WFACSQ; TIME=F
        rnd; fmul $F 0x42400000; DIREC=F
        JUSTIN=0 INORBIT=0
        warp 2
        if ((!JUSTIN)); then skip 1; pout 'INSUFFICIENT ENERGY TO LEAVE QUADRANT.'; finish 8; return; fi
        ((GALAXY[QUADX + 8 * QUADY] == 1000)) || break
        atover_alert
    done
    ((REMKL)) || finish 1
}
atover_alert() { # (065622)
    pslow '***RED ALERT!  RED ALERT!'
    emit '***THE '; crmshp; pout ' HAS STOPPED IN A QUADRANT CONTAINING'
    pout '   A SUPERNOVA.'
    skip 1
}

impuls() { # IMPULS (ov4 074334): the impulse engines
    local -i need
    ovl 4
    IDIDIT=0
    if ((DAMAGE[7])); then scan 1; skip 1; pout 'IMPULSE ENGINES DAMAGED.'; return; fi
    if fgt $ENERGY 0x42f00000; then
        getcd
        flt $DIREC 0 && return
        fmul $DIST 0x43c80000; fadd $F 0x42a00000; need=F
    fi
    if ! fgt $ENERGY 0x42f00000 || ! flt $need $ENERGY; then
        skip 1
        pout 'FIRST OFFICER SPOCK-  "CAPTAIN, THE IMPULSE ENGINES'
        pout 'REQUIRE 20.0 UNITS TO ENGAGE, PLUS 100.0 UNITS PER'
        if ! fgt $ENERGY 0x42f00000; then
            pout 'QUADRANT.  THEY ARE, THEREFORE, USELESS."'
            scan 1; return
        fi
        emit 'QUADRANT.  WE CAN GO, THEREFORE, A MAXIMUM OF '
        fsub $ENERGY 0x42a00000; fmul $F 0x3d23d70a; fsub $F 0x3e4ccccd; cramf $F 0 1; pout ''
        pout 'QUADRANTS."'
        return
    fi
    fdiv $DIST 0x3ec28f5c; TIME=F
    if ! flt $TIME $REMTIME; then
        pout 'FIRST OFFICER SPOCK-  "CAPTAIN, OUR SPEED UNDER IMPULSE'
        pout 'POWER IS ONLY 0.95 SECTORS PER STARDATE.  ARE YOU SURE'
        emit 'WE DARE SPEND THE TIME?"'
        ja || return
    fi
    move
    IDIDIT=1
    ((ALLDONE)) && return
    fmul $DIST 0x43c80000; fadd $F 0x42a00000; fsub $ENERGY $F; ENERGY=F
    fdiv $DIST 0x3ec28f5c; TIME=F
    fgt $ENERGY 0 || finish 4
}

# MOVE's direction and step (and whether it stops short) are static: when the ship leaves the quadrant, the
# enemies there fire first (ATTACK), a torpedo of theirs can make a nova that moves the ship again (MOVE again) -
# and the first MOVE goes on with the second one's.
declare -i MO_a=0 MO_sx=0 MO_sy=0 MO_mx=0 MO_stop=0
move() { # MOVE (017174): the ship moves DIST along DIREC (warp or impulse), within the quadrant or out of it
    local -i n i x y obj stp d fx fy dx2 px py
    MO_stop=0
    if ((INORBIT)); then pout 'SULU-  "LEAVING STANDARD ORBIT."'; INORBIT=0; fi
    fsub 0x42700000 $DIREC; fmul $F 0x40060a92; MO_a=F
    fsin $MO_a; fneg $F; MO_sx=F
    fcos $MO_a; MO_sy=F
    fabs $MO_sy; x=F; fabs $MO_sx; famax1 $F $x; MO_mx=F
    fdiv $MO_sx $MO_mx; MO_sx=F; fdiv $MO_sy $MO_mx; MO_sy=F
    fadd $DATE $TIME
    if ! flt $F ${FUTURE[2]}; then                                        # the tractor beam is due on the way
        MO_stop=1 CONDIT=IHRED
        fsub ${FUTURE[2]} $DATE; fmul $F $DIST; fdiv $F $TIME; fadd $F 0x3ecccccd; DIST=F
        fsub ${FUTURE[2]} $DATE; fadd $F 0x3827c5ac; TIME=F
    fi
    ((QUAD[SECTX + 10 * SECTY] = IHDOT))
    ffloat $SECTX; fx=F; ffloat $SECTY; fy=F
    fmul $DIST 0x42200000; fmul $F $MO_mx; fadd $F 0x40000000; fifix $F; n=I
    px=fx py=fy
    if ((n)); then
        for ((i = 1; i <= n; i++)); do
            fadd $fx $MO_sx; fx=F; fadd $fx 0x40000000; fifix $F; x=I
            fadd $fy $MO_sy; fy=F; fadd $fy 0x40000000; fifix $F; y=I
            if ((x < 1 || x > 10 || y < 1 || y > 10)); then move_out; return; fi
            ((obj = QUAD[x + 10 * y]))
            ((obj == IHDOT)) || break
        done
        if ((i > n)); then                                                 # 20550's loop done: stopped inside
            ffloat $(((SECTX - x) * (SECTX - x) + (SECTY - y) * (SECTY - y))); fsqrt $F; fmul $F 0x3ecccccd; DIST=F
            SECTX=x SECTY=y
            ffloat $SECTX; px=F; ffloat $SECTY; py=F
        else                                                               # 021112: something in the way
            fmul $DIST 0x43480000; fdiv $F $TIME; stp=F
            ffloat $(((SECTX - x) * (SECTX - x) + (SECTY - y) * (SECTY - y))); fsqrt $F; fmul $F 0x3ecccccd; DIST=F
            if ((obj == IHK || obj == IHC || obj == IHS || obj == IHR)); then
                SECTX=x SECTY=y
                ram
                ffloat $SECTX; px=F; ffloat $SECTY; py=F
            elif ((obj == IHBLANK)); then
                pslow '***RED ALERT!  RED ALERT!'
                skip 1
                emit '***'; crmshp; emit ' PULLED INTO BLACK HOLE AT'; cramlc 2 $x $y; pout ''
                finish 21; return
            else
                skip 1
                crmshp; emit ' BLOCKED BY OBJECT AT'; cramlc 2 $x $y; pout ';'
                emit 'EMERGENCY STOP REQUIRED '; cramf $stp 0 2; pout ' UNITS OF ENERGY.'
                fsub $ENERGY $stp; ENERGY=F
                fsub $fx $MO_sx; fadd $F 0x40000000; px=F; fifix $F; SECTX=I
                fsub $fy $MO_sy; fadd $F 0x40000000; py=F; fifix $F; SECTY=I
                if ! fgt $ENERGY 0; then finish 4; return; fi
            fi
        fi
    fi
    # 023270: within the quadrant
    ((QUAD[SECTX + 10 * SECTY] = SHIP))
    if ((NENHERE)); then
        for ((i = 1; i <= NENHERE; i++)); do
            ffloat ${KX[i]}; fsub $px $F; dx2=F; fmul $dx2 $dx2; d=F
            ffloat ${KY[i]}; fsub $py $F; dx2=F; fmul $dx2 $dx2; fadd $d $F; fsqrt $F; d=F
            fadd ${KDIST[i]} $d; fmul $F 0x40000000; KAVGD[i]=F
            KDIST[i]=d
        done
        sortkl
        ((ATTACKED == 1 || GALAXY[QUADX + 8 * QUADY] == 1000)) || attack 0
        for ((i = 1; i <= NENHERE; i++)); do KAVGD[i]=KDIST[i]; done
    fi
    newcnd
    ATTACKED=0
}

move_out() { # (MOVE 022074) out of the quadrant: x, y and the locals of move where it left
    local -i i d gx gy t bounced=0 b
    if ((NENHERE)); then
        newcnd
        for ((i = 1; i <= NENHERE; i++)); do
            ffloat $(((x - KX[i]) * (x - KX[i]) + (y - KY[i]) * (y - KY[i]))); fsqrt $F; d=F
            fadd ${KDIST[i]} $d; fmul $F 0x40000000; KAVGD[i]=F
        done
        ((GALAXY[QUADX + 8 * QUADY] == 1000)) || attack 0
        ((ALLDONE)) && return
    fi
    ffloat $(((QUADX - 1) * 10 + SECTX)); fx=F
    ffloat $(((QUADY - 1) * 10 + SECTY)); fy=F
    fmul $DIST 0x42200000; fmul $F $MO_mx; t=F
    fmul $t $MO_sx; fadd $F $fx; fadd $F 0x40000000; fifix $F; gx=I
    fmul $MO_sy $t; fadd $F $fy; fadd $F 0x40000000; fifix $F; gy=I
    while :; do                                                          # 022476: bounced off the galaxy's edges
        b=0
        ((gx <= 0 && (gx = -gx + 1, b = 1)))
        ((gy <= 0 && (gy = -gy + 1, b = 1)))
        ((gx > 80 && (gx = -gx + 161, b = 1)))
        ((gy > 80 && (gy = -gy + 161, b = 1)))
        ((b)) || break
        bounced=1
    done
    if ((bounced)); then
        ((NKINKS++))
        if ((NKINKS == 3)); then finish 6; return; fi
        skip 1
        pout 'YOU HAVE ATTEMPTED TO CROSS THE NEGATIVE ENERGY BARRIER'
        pout 'AT THE EDGE OF THE GALAXY.  THE THIRD TIME YOU TRY THIS,'
        pout 'YOU WILL BE DESTROYED.'
    fi
    ((MO_stop)) && return
    ((QUADX = (gx + 9) / 10, QUADY = (gy + 9) / 10, SECTX = gx - (QUADX - 1) * 10, SECTY = gy - (QUADY - 1) * 10))
    skip 1
    emit 'ENTERING'; cramlc 1 $QUADX $QUADY; pout ''
    ((QUAD[SECTX + 10 * SECTY] = SHIP))
    newqad
}

ram() { # RAM (030722): the ship rams the enemy at SECTX, SECTY
    local -i typ k n i x
    pslow '***RED ALERT!  RED ALERT!'
    pout '***COLLISION IMMINENT.'
    skip 2
    emit '***'; crmshp
    k=F_ONE
    ((typ = QUAD[SECTX + 10 * SECTY]))
    ((typ == IHR)) && k=0x40c00000
    ((typ == IHC)) && k=0x41000000
    ((typ == IHS)) && k=0x41200000
    emit ' RAMS '; crmena 0 $typ 2 $SECTX $SECTY; pout ''
    deadkl $SECTX $SECTY $typ
    emit '***'; crmshp; pout ' HEAVILY DAMAGED.'
    rnd; fmul $F 0x42a00000; fadd $F 0x42200000; fifix $F; n=I
    emit '***SICKBAY REPORTS '; crami $n 1; pout ' CASUALTIES.'
    ((CASUAL += n))
    for ((i = 1; i <= NDEVICE; i++)); do
        flt ${DAMAGE[i]} 0 && continue
        fmul $k 0x42200000; x=F; rnd; fmul $x $F; fadd $F $F_ONE; fmul $F $DAMFAC; x=F
        fadd ${DAMAGE[i]} $TIME; fadd $F $x; DAMAGE[i]=F
    done
    SHLDUP=0
    ((REMKL)) && dreprt
    ((REMKL)) || finish 1
}

wait_() { # WAIT (041104): REST
    local -i t r tm
    IDIDIT=0
    while :; do
        scan; t=AITEM
        ((KEY == IHEOL)) || break
        emit 'HOW LONG'
    done
    scan 1
    if ((KEY != IHREAL)); then pout '"BEG YOUR PARDON, CAPTAIN?"'; return; fi
    fgt $t 0 || return
    if ! { flt $t $REMTIME && ((NENHERE == 0)); }; then
        emit 'ARE YOU SURE'
        ja || return
    fi
    RESTING=1
    while :; do                                                           # 041540
        fgt $t 0 || RESTING=0
        if ((!RESTING)); then emit ''; cramf $REMTIME 0 2; pout ' STARDATES LEFT.'; return; fi
        TIME=t tm=t
        if ((NENHERE)); then rnd; fadd $F $F_ONE; famin1 $t $F; tm=F TIME=F; fi
        flt $TIME $t && attack 0
        ((ALLDONE)) && return
        events
        IDIDIT=1
        ((ALLDONE)) && return
        fsub $t $tm; t=F
        if ((GALAXY[QUADX + 8 * QUADY] == 1000)); then RESTING=0 TIME=0; return; fi
    done
}

# ---- fights ------------------------------------------------------------------------------------------------
# ATTACK's variables are static, as the FORTRAN's: it can be called again before it is done (its torpedo makes a
# star go nova, the nova pushes the ship out of the quadrant, and the enemies there fire as it leaves) - and when
# the first call goes on, it does so with what the second one left: its loop's index, its totals, its K.
declare -i AT_k=0 AT_rshl=0 AT_was=0 AT_crit=0 AT_maxh=0 AT_toth=0 AT_chg=0 AT_shot=0 AT_i=0 AT_r=0 AT_typ=0 AT_x=0
declare -i AT_y=0 AT_crs=0 AT_pw=0 AT_fac=0 AT_abs=0 AT_eng=0 AT_cn=0 AT_j=0 AT_n=0 AT_dmg=0 AT_l=0 AT_cnt=0
declare -ia AT_cdam=()
attack() { # ATTACK K (023624): the enemies fire (K 0 after moves, 2 after a command; 1: only the critical hit of HIT)
    AT_k=$1
    ATTACKED=1
    if ((AT_k != 1)); then
        ((ALLDONE)) && return
        ((IDEBUG)) && pout 'ATTACK'
        if ((NEUTZ)); then NEUTZ=0; return; fi
        ((((COMHERE || ISHERE) && !JUSTIN))) && movcom
        ((NENHERE)) || return
        fdiv $F_ONE $INSHLD; AT_rshl=F
        AT_was=0 AT_crit=0
        skip 1
        AT_maxh=0 AT_toth=0 AT_chg=F_ONE
        if ((SHLDCHG == 1)); then rnd; fmul $F 0x40000000; fadd $F 0x3f800000; AT_chg=F; fi
        AT_shot=0 AT_i=0
    else
        AT_crit=1
    fi
    while :; do
        if ((!AT_crit)); then
            ((AT_i++))
            ((AT_i > NENHERE)) && break
            flt ${KPOWER[AT_i]} 0 && continue
            rnd; AT_r=F
            ((CONDIT == IHDOCKD)) && { fmul $AT_r 0x3f800000; AT_r=F; }
            ffloat 500; flt ${KPOWER[AT_i]} $F && { fmul $AT_r 0x3f800000; AT_r=F; }
            AT_x=KX[AT_i] AT_y=KY[AT_i]
            ((AT_typ = QUAD[AT_x + 10 * AT_y]))
            if ((AT_k == 0)) || { ((AT_typ == IHK)) && fgt $AT_r 0x3b03126f; } || { ((AT_typ == IHC)) && fgt $AT_r 0x3d23d70a; } ||
               { ((AT_typ == IHR)) && fgt $AT_r 0x3f99999a; } || { ((AT_typ == IHS)) && fgt $AT_r 0x3ecccccd; }; then
                ((CONDIT == IHDOCKD)) && continue                                # 026102: phasers
                rnd; fmul $F 0x3e4ccccd; fadd $F 0x404ccccd; AT_fac=F
                AT_pw=KPOWER[AT_i]
                fpow $AT_fac ${KAVGD[AT_i]}; fmul $AT_pw $F; HIT=F
                fmul 0x40400000 $AT_pw; KPOWER[AT_i]=F
            else                                                                 # a torpedo
                ffloat $((SECTY - AT_y)); AT_crs=F; ffloat $((AT_x - SECTX)); fatan2 $AT_crs $F; fmul $F 0x40f475f7; AT_crs=F
                HIT=0
                emit 'ENEMY TORPEDO INCOMING--'
                rnd; AT_r=F; rnd; fadd $AT_r $F; fmul $F 0x40000000; fsub $F 0x40000000; AT_r=F
                fmul ${KPOWER[AT_i]} 0x3c03126f; fmul $F $AT_r; fadd $AT_r $F; AT_r=F
                torped $AT_crs $AT_r $AT_x $AT_y
                ((HIT >> 16)) || continue
                ((ALLDONE)) && return
            fi
            # 026214: the shields take some of it
            if ((SHLDUP || SHLDCHG)); then
                fmul $SHIELD $AT_rshl; famax1 $F 0x3ecccccd; AT_abs=F
                fmul $AT_chg $AT_abs; fmul $F $HIT; fadd $F $F_ONE; AT_eng=F
                AT_shot=F_ONE
                fmul 0x404ccccd $AT_eng; AT_n=F
                fle $AT_n $SHIELD || AT_n=SHIELD
                fsub $SHIELD $AT_n; SHIELD=F
                fsub $HIT $AT_eng; HIT=F
                if fgt $AT_abs 0x3ecccccd; then fmul $ENERGY 0x3ca3d70a; flt $HIT $F && continue; fi
            fi
            AT_was=1                                                                # 026442
            cramf $HIT 8 2; emit ' UNIT HIT'
            if ((DAMAGE[1] >> 16 && !(DAMAGE[1] >> 31))) || ((SKILL <= 2)); then emit ' ON THE '; crmshp; fi
            if ! ((DAMAGE[1] >> 16 && !(DAMAGE[1] >> 31))); then
                emit ' FROM '
                AT_x=KX[AT_i] AT_y=KY[AT_i]                                                   # (TORPED may have sorted them)
                AT_cn=0; ((SKILL > 2)) || AT_cn=2
                crmena 0 ${QUAD[AT_x + 10 * AT_y]} $AT_cn $AT_x $AT_y
            fi
            pout ''
            famax1 $AT_maxh $HIT; AT_maxh=F
            fadd $AT_toth $HIT; AT_toth=F
        fi
        # 027020: a critical hit?
        ffloat $SKILL; fmul $F 0x42c80000; fsub 0x44898000 $F; AT_n=F; rnd; fmul $F 0x40000000; fadd $F $F_ONE; fmul $AT_n $F
        if ! flt $HIT $F; then
            rnd; fmul $F 0x43c80000; fadd $F 0x44fa0000; fdiv $HIT $F; fadd $F $F_ONE; fifix $F; AT_n=I
            emit '***CRITICAL HIT--'
            AT_cnt=1
            for ((AT_l = 1; AT_l <= AT_n; AT_l++)); do
                while :; do
                    rnd; AT_dmg=F; ffloat $NDEVICE; fmul $AT_dmg $F; fadd $F $F_ONE; fifix $F; AT_j=I
                    flt ${DAMAGE[AT_j]} 0 && continue
                    ((AT_j == 10 && ISCRAFT != 1)) && continue
                    break
                done
                AT_cdam[AT_l]=AT_j
                fmul $DAMFAC $HIT; AT_dmg=F; rnd; fmul $F 0x42c80000; fadd $F 0x43960000; AT_eng=F; ffloat $AT_n; fmul $AT_eng $F
                fdiv $AT_dmg $F; fadd ${DAMAGE[AT_j]} $F; DAMAGE[AT_j]=F
                if ((AT_l > 1)); then
                    for ((AT_r = 2; AT_r <= AT_l; AT_r++)); do ((AT_j == AT_cdam[AT_r - 1])) && continue 2; done
                    ((++AT_cnt == 3)) && pout ''
                    emit ' AND '
                fi
                emit "${DEVICE[AT_j]:0:15}"
            done
            pout ' DAMAGED.'
            if ((DAMAGE[8])); then ((SHLDUP)) && pout '***SHIELDS KNOCKED DOWN.'; SHLDUP=0; fi
        fi
        ((AT_crit)) && return                                                       # 027644
        fsub $ENERGY $HIT; ENERGY=F
    done
    # 027670
    if ((!(ENERGY >> 16) || ENERGY >> 31)); then finish 5; return; fi
    ((!AT_shot && CONDIT == IHDOCKD)) && pout '***ENEMIES ATTACK--STARBASE SHIELDS PROTECT SHIP'
    ((AT_shot)) || return
    fmul $AT_rshl 0x43c80000; fmul $F $SHIELD; fadd $F 0x40000000; fifix $F; AT_n=I
    if ((!AT_was)); then
        emit 'ENEMIES ATTACK--SHIELD STRENGTH REDUCED TO '
    else
        skip 1
        emit 'ENERGY LEFT '; cramf $ENERGY 0 2
        emit '    SHIELDS '
        ((SHLDUP)) && emit 'UP, '
        ((SHLDUP == 0 && DAMAGE[8] == 0)) && emit 'DOWN, '
        fgt ${DAMAGE[8]} 0 && emit 'DAMAGED, '
    fi
    crami $AT_n 1; emit ' PCT   TORPEDOES LEFT '; crami $TORPS 1; pout ''
    if ! { flt $AT_maxh 0x44480000 && flt $AT_toth 0x44fa0000; }; then
        rnd; fmul $F $AT_toth; fmul $F 0x3d75c28f; fifix $F; AT_n=I
        if ((AT_n >= 2)); then
            skip 1
            emit 'MC COY-  "SICKBAY TO BRIDGE.  WE SUFFERED '; crami $AT_n 1; pout ' CASUALTIES'
            pout 'IN THAT LAST ATTACK."'
            ((CASUAL += AT_n))
        fi
    fi
    AT_i=1
    while :; do KAVGD[AT_i]=KDIST[AT_i]; ((++AT_i <= NENHERE)) || break; done
    sortkl
}

torped() { # TORPED COURSE R X Y (ov1 064006): a torpedo from sector X, Y (the ship's or an enemy's), off its
           # course by R quarter hours; HIT the energy it hits the ship with
    local -i c0=$1 i x y ix iy typ ang ang0 sx sy m fx fy dx d n l p nx ny
    ovl 1
    fmul $2 0x3f800000; fadd $F $c0; c0=F
    fsub 0x42700000 $c0; fmul $F 0x40060a92; ang=F
    fsub 0x42700000 $1; fmul $F 0x40060a92; ang0=F
    fsin $ang; fneg $F; sx=F; fcos $ang; sy=F
    fabs $sy; m=F; fabs $sx; famax1 $F $m; m=F
    fdiv $sx $m; sx=F; fdiv $sy $m; sy=F
    ffloat $3; fx=F; ffloat $4; fy=F
    for ((i = 1; i <= 15; i++)); do
        fadd $fx $sx; fx=F; fadd $fx 0x40000000; fifix $F; ix=I
        ((ix < 1 || ix > 10)) && break
        fadd $fy $sy; fy=F; fadd $fy 0x40000000; fifix $F; iy=I
        ((iy < 1 || iy > 10)) && break
        ((i == 4 || i == 9)) && pout ''
        cramf $fx 0 1; emit ' - '; cramf $fy 0 1; emit '   '
        ((typ = QUAD[ix + 10 * iy]))
        ((typ == IHDOT)) && continue
        pout ''
        if ((typ == IHE || typ == IHF)); then                                    # 066276: the ship
            skip 1
            emit 'TORPEDO HITS '; crmshp; pout '.'
            ffloat $(((ix - $3) * (ix - $3) + (iy - $4) * (iy - $4))); d=F
            fsub $ang0 $ang; fsin $F; dx=F
            rnd; fmul $F 0x43c80000; fadd $F 0x452f0000; n=F
            fsqrt $d; fmul $F 0x457a0000; d=F; fabs $dx; fmul $d $F; fsub $n $F; fabs $F; HIT=F
            newcnd
            ((LANDED == 1)) && return
            torped_shove || return
            if ((QUAD[nx + 10 * ny] == IHBLANK)); then finish 21; return; fi
            ((QUAD[nx + 10 * ny] == IHDOT)) || return
            SECTX=nx SECTY=ny
            crmshp
            torped_displaced
            return
        fi
        if ((typ == IHC || typ == IHS)); then
            rnd
            if ! fgt $F 0x3e4ccccd; then
                crmena 1 $typ 2 $ix $iy; pout ' USES ANTI-PHOTON DEVICE;'
                pout '   TORPEDO NEUTRALIZED.'
                return
            fi
        fi
        if ((typ == IHK || typ == IHR || typ == IHC || typ == IHS)); then         # 067266: an enemy
            for ((l = 1; l <= NENHERE; l++)); do ((ix == KX[l] && iy == KY[l])) && break; done
            p=KPOWER[l]
            ffloat $(((ix - $3) * (ix - $3) + (iy - $4) * (iy - $4))); d=F
            fsub $ang0 $ang; fsin $F; dx=F
            rnd; fmul $F 0x43c80000; fadd $F 0x452f0000; n=F
            fsqrt $d; fmul $F 0x457a0000; d=F; fabs $dx; fmul $d $F; fsub $n $F; fabs $F; n=F
            fabs $p; famin1 $F $n; fsign $F $p; fsub $p $F; KPOWER[l]=F
            if ! ((KPOWER[l] >> 16)); then deadkl $ix $iy $typ; return; fi
            crmena 1 $typ 2 $ix $iy
            if ! torped_shove || ((QUAD[nx + 10 * ny] != IHBLANK && QUAD[nx + 10 * ny] != IHDOT)); then
                pout ' DAMAGED BUT NOT DESTROYED.'; return
            fi
            if ((QUAD[nx + 10 * ny] == IHBLANK)); then pout ' BUFFETED INTO BLACK HOLE.'; deadkl $ix $iy $typ; return; fi
            pout ' DAMAGED--'
            KX[l]=nx KY[l]=ny
            torped_displaced
            return
        fi
        case $typ in
            $IHB) pout '***STARBASE DESTROYED..'                                  # 071012
                ((STARCH[QUADX + 8 * QUADY] < 0 && (STARCH[QUADX + 8 * QUADY] = 0)))
                for ((l = 1; l <= REMBASE; l++)); do
                    if ((BASEQX[l] == QUADX && BASEQY[l] == QUADY)); then BASEQX[l]=BASEQX[REMBASE] BASEQY[l]=BASEQY[REMBASE]; fi
                done
                ((QUAD[ix + 10 * iy] = IHDOT, REMBASE--, BASEX = 0, BASEY = 0, GALAXY[QUADX + 8 * QUADY] -= 10, BASEKL++))
                newcnd ;;
            $IHP) crmena 1 $IHP 2 $ix $iy; pout ' DESTROYED.'
                ((NPLANKL++, NEWSTUF[QUADX + 8 * QUADY]--))
                PLNETX[IPLANET]=0 PLNETY[IPLANET]=0 PLNCLS[IPLANET]=0 PLNCRY[IPLANET]=0 PLNKNO[IPLANET]=0
                IPLANET=0 PLANETX=0 PLANETY=0
                ((QUAD[ix + 10 * iy] = IHDOT))
                ((LANDED == 1)) && finish 15 ;;
            $IHSTAR) rnd
                if fgt $F 0x3ecccccd; then nova $ix $iy
                else crmena 1 $IHSTAR 2 $ix $iy; pout ' UNAFFECTED BY PHOTON BLAST.'
                fi ;;
            $IHQUEST) skip 1
                pslow '"AAAAIIIIIEEEEEEEEEAAAAAAAAUUUUUGGGGGHHHHHHHHHHHHHHH!!!'
                pslow '    HACK!     HACK!     HACK!         *CHOKE!* "'
                skip 1
                emit 'MR. SPOCK-'
                pslow '  "FASCINATING!"'
                ((QUAD[ix + 10 * iy] = IHDOT)) ;;
            *) crmena 1 $IHBLANK 2 $ix $iy; pout ' SWALLOWS TORPEDO.' ;;
        esac
        return
    done
    pout ''                                                                       # 072246
    pout 'TORPEDO MISSED.'
}
torped_shove() { # (TORPED) nx, ny: where the blast pushes what was hit at ix, iy; 1 (false) off the quadrant
    local -i a m2 c s
    rnd; fsub $F 0x40000000; fmul $F 0x41200000; fadd $F $ang; a=F
    fcos $a; fabs $F; c=F; fsin $a; fneg $F; fabs $F; famax1 $F $c; m2=F
    fsin $a; fneg $F; fdiv $F $m2; s=F; fcos $a; fdiv $F $m2; c=F
    ffloat $ix; fadd $F $s; fadd $F 0x40000000; fifix $F; nx=I
    ffloat $iy; fadd $F $c; fadd $F 0x40000000; fifix $F; ny=I
    ((nx >= 1 && nx <= 10 && ny >= 1 && ny <= 10))
}
torped_displaced() { # (070500) what was hit moved to nx, ny
    local -i l
    ((QUAD[nx + 10 * ny] = typ, QUAD[ix + 10 * iy] = IHDOT))
    emit ' DISPLACED BY BLAST TO'; cramlc 2 $nx $ny; pout ''
    for ((l = 1; l <= NENHERE; l++)); do
        ffloat $(((SECTX - KX[l]) * (SECTX - KX[l]) + (SECTY - KY[l]) * (SECTY - KY[l]))); fsqrt $F; KAVGD[l]=F KDIST[l]=F
    done
    sortkl
}

deadkl() { # DEADKL X Y TYPE (ov6 107334): the enemy at X, Y is dead
    local -i x=$1 y=$2 t=$3 l k
    ovl2 6
    crmena 1 $t 2 $x $y
    if ((t == IHR)); then
        ((NEWSTUF[QUADX + 8 * QUADY] -= 10, IRHERE--, NROMKL++, NROMREM--))
    else
        ((GALAXY[QUADX + 8 * QUADY] -= 100, KLHERE--, REMKL--))
        if ((t == IHK)); then ((KILLK++))
        elif ((t == IHS)); then
            NSCREM=0 ISHERE=0 ISX=0 ISY=0 NSCKILL=1 ISATB=0 ISCATE=0 FUTURE[6]=0x7249f2ca FUTURE[7]=0x7249f2ca
        else
            COMHERE=0
            for ((l = 1; l <= REMCOM; l++)); do ((CX[l] == QUADX && CY[l] == QUADY)) && break; done
            CX[l]=CX[REMCOM] CY[l]=CY[REMCOM] CX[REMCOM]=0 CY[REMCOM]=0
            ((REMCOM--))
            FUTURE[2]=0x7249f2ca
            if ((REMCOM)); then
                ffloat $INCOM; fmul $F $F_ONE; k=F; ffloat $REMCOM; fdiv $k $F; expran $F; fadd $F $DATE; FUTURE[2]=F
            fi
            ((KILLC++))
        fi
    fi
    pout ' DESTROYED. '
    ((QUAD[x + 10 * y] = IHDOT))
    ((REMKL)) || return 0
    ffloat $((REMCOM * 4 + REMKL)); fdiv $REMRES $F; REMTIME=F
    for ((l = 1; l <= NENHERE; l++)); do ((KX[l] == x && KY[l] == y)) && break; done
    ((NENHERE--))
    if ((l <= NENHERE)); then
        for ((k = l; k <= NENHERE; k++)); do
            KX[k]=KX[k+1] KY[k]=KY[k+1] KPOWER[k]=KPOWER[k+1] KDIST[k]=KDIST[k+1]
        done
        KAVGD[k]=KDIST[k]
    fi
    KX[NENHERE+1]=0 KY[NENHERE+1]=0 KDIST[NENHERE+1]=0 KAVGD[NENHERE+1]=0 KPOWER[NENHERE+1]=0
    return 0
}

nova() { # NOVA X Y (ov1 076224): the star at X, Y novas (or supernovas)
    local -i mm=1 nn=1 kount=1 ihurt=0 icx=0 icy=0 m a b ii jj q l nx2 ny2 k loss
    local -ia hx=() hy=()
    ovl 1
    rnd
    if flt $F 0x3e4ccccd; then snova $1 $2; return; fi
    ((QUAD[$1 + 10 * $2] = IHDOT))
    crmena 1 $IHSTAR 2 $1 $2; pout ' NOVAS.'
    ((GALAXY[QUADX + 8 * QUADY]--, STARKL++))
    hx[1]=$1 hy[1]=$2
    while :; do
        for ((m = mm; m <= nn; m++)); do
            for ((a = 1; a <= 3; a++)); do
                for ((b = 1; b <= 3; b++)); do
                    ((a * b == 4)) && continue
                    ((ii = hx[m] + a - 2, jj = hy[m] + b - 2))
                    ((ii < 1 || ii > 10 || jj < 1 || jj > 10)) && continue
                    ((q = QUAD[ii + 10 * jj]))
                    ((q == IHDOT || q == IHQUEST || q == IHBLANK)) && continue
                    if ((q == IHSTAR)); then
                        rnd
                        if flt $F 0x3e4ccccd; then snova $ii $jj; return; fi
                        ((kount++))
                        hx[kount]=ii hy[kount]=jj
                        ((GALAXY[QUADX + 8 * QUADY]--, STARKL++))
                        crmena 1 $IHSTAR 2 $ii $jj; emit ' NOVAS.'
                        pout ''; ((QUAD[ii + 10 * jj] = IHDOT))
                    elif ((q == IHP)); then
                        ((NEWSTUF[QUADX + 8 * QUADY]--, NPLANKL++))
                        crmena 1 $IHP 2 $ii $jj; emit ' DESTROYED.'
                        PLNETX[IPLANET]=0 PLNETY[IPLANET]=0 PLNCLS[IPLANET]=0 PLNCRY[IPLANET]=0 PLNKNO[IPLANET]=0
                        IPLANET=0 PLANETX=0 PLANETY=0
                        if ((LANDED == 1)); then finish 16; return; fi
                        pout ''; ((QUAD[ii + 10 * jj] = IHDOT))
                    elif ((q == IHB)); then
                        ((GALAXY[QUADX + 8 * QUADY] -= 10))
                        for ((l = 1; l <= REMBASE; l++)); do
                            if ((BASEQX[l] == QUADX && BASEQY[l] == QUADY)); then BASEQX[l]=BASEQX[REMBASE] BASEQY[l]=BASEQY[REMBASE]; fi
                        done
                        ((REMBASE--, BASEX = 0, BASEY = 0, BASEKL++))
                        newcnd
                        crmena 1 $IHB 2 $ii $jj; pout ' DESTROYED.'
                        ((QUAD[ii + 10 * jj] = IHDOT))
                    elif ((q == SHIP)); then
                        pout '***STARSHIP BUFFETED BY NOVA.'
                        if ((SHLDUP)) && fge $SHIELD 0x45fa0000; then
                            fsub $SHIELD 0x45fa0000; SHIELD=F
                        else
                            if ((!SHLDUP)); then
                                fsub $ENERGY 0x45fa0000; ENERGY=F
                            else
                                fsub 0x45fa0000 $SHIELD; loss=F
                                fsub $ENERGY $loss; ENERGY=F
                                SHIELD=0 SHLDUP=0
                                pout '***SHIELDS KNOCKED OUT.'
                                fmul $DAMFAC 0x3ca3d70a; k=F; rnd; fmul $k $F; fmul $F $loss; DAMAGE[8]=F
                            fi
                            if ! fgt $ENERGY 0; then finish 7; return; fi
                        fi
                        ((icx = SECTX + icx - hx[m], icy = SECTY + icy - hy[m], ihurt++))
                    elif ((q == IHK)); then
                        deadkl $ii $jj $q
                    else
                        for ((l = 1; l <= NENHERE; l++)); do ((KX[l] == ii && KY[l] == jj)) && break; done
                        fsub ${KPOWER[l]} 0x45480000; KPOWER[l]=F
                        if ! fgt ${KPOWER[l]} 0; then deadkl $ii $jj $q; continue; fi
                        ((nx2 = ii + ii - hx[m], ny2 = jj + jj - hy[m]))
                        crmena 1 $q 2 $ii $jj; emit ' DAMAGED'
                        if ((nx2 >= 1 && nx2 <= 10 && ny2 >= 1 && ny2 <= 10)); then
                            if ((QUAD[nx2 + 10 * ny2] == IHBLANK)); then
                                emit ', BLASTED INTO '; crmena 0 $IHBLANK 2 $nx2 $ny2; pout ''
                                deadkl $ii $jj $q
                                continue
                            fi
                            if ((QUAD[nx2 + 10 * ny2] == IHDOT)); then
                                emit ', BUFFETED TO'; cramlc 2 $nx2 $ny2
                                ((QUAD[ii + 10 * jj] = IHDOT, QUAD[nx2 + 10 * ny2] = q))
                                KX[l]=nx2 KY[l]=ny2
                                ffloat $(((SECTX - nx2) * (SECTX - nx2) + (SECTY - ny2) * (SECTY - ny2))); fsqrt $F; KAVGD[l]=F KDIST[l]=F
                            fi
                        fi
                        pout ''
                    fi
                done
            done
        done
        ((nn == kount)) && break
        ((mm = nn + 1, nn = kount))
    done
    ((ihurt)) || return
    ffloat $ihurt; fmul $F 0x3ecccccd; DIST=F
    ((icx && (icx = icx > 0 ? 1 : -1), icy && (icy = icy > 0 ? 1 : -1)))
    local -ia NOVADIR=(0 0x42280000 0x42400000 0x40c00000 0x42100000 0 0x41400000 0x41f00000 0x41c00000 0x41900000)
    ((DIREC = NOVADIR[(icx + 1) * 3 + icy + 2]))
    ((DIREC)) || DIST=0
    ((DIST)) || return
    fmul $DIST 0x42200000; fdiv $F 0x42800000; TIME=F
    skip 1
    pout 'FORCE OF NOVA DISPLACES STARSHIP.'
    ATTACKED=1
    move
    fmul $DIST 0x42200000; fdiv $F 0x42800000; TIME=F
}

photon() { # PHOTON (ov1 072304): photon torpedoes
    local -i n i j v dx dy r abort=0 sv
    local -ia tx=() ty=() crs=()
    ovl 1
    IDIDIT=1
    if ((DAMAGE[4])); then pout 'PHOTON TUBES DAMAGED.'; scan 1; IDIDIT=0; return; fi
    if ((!TORPS)); then pout 'NO TORPEDOES LEFT.'; scan 1; IDIDIT=0; return; fi
    while :; do                                                                   # 073610
        scan
        if ((KEY == IHREAL)); then
            fadd $AITEM 0x40000000; fifix $F; n=I
            if ((n <= 0)); then scan 1; IDIDIT=0; return; fi
            if ((n <= 3)); then ((n <= TORPS)) && break
            else pout 'MAXIMUM OF 3 TORPEDOES PER BURST.'
            fi
        fi
        scan 1                                                                    # 073644
        crami $TORPS 1; pout ' TORPEDOES LEFT.'
        emit 'NUMBER OF TORPEDOES TO FIRE-'
    done
    for ((i = 1; i <= n; i++)); do                                               # 074166
        scan
        if ((i == 1 && KEY == IHEOL)); then
            for ((i = 1; i <= n; i++)); do                                       # 074402
                emit 'TARGET SECTOR FOR TORPEDO NUMBER'; crami $i 2
                scan; ((KEY == IHREAL)) || { photon_pardon; return; }
                tx[i]=AITEM
                scan; ((KEY == IHREAL)) || { photon_pardon; return; }
                ty[i]=AITEM
                scan 1
            done
            break
        fi
        if ((i == 2 && KEY == IHEOL)); then
            for ((i = 2; i <= n; i++)); do tx[i]=tx[1] ty[i]=ty[1]; done
            break
        fi
        ((KEY == IHREAL)) || { photon_pardon; return; }
        tx[i]=AITEM
        scan; ((KEY == IHREAL)) || { photon_pardon; return; }
        ty[i]=AITEM
    done
    for ((i = 1; i <= n; i++)); do                                               # 074616
        for v in ${tx[i]} ${ty[i]}; do
            if flt $v 0x407fbe77 || fgt $v 0x42200419; then photon_pardon; return; fi
        done
    done
    for ((i = 1; i <= n; i++)); do
        ffloat $SECTY; fsub ${ty[i]} $F; fmul $F 0x3ecccccd; dx=F
        ffloat $SECTX; fsub $F ${tx[i]}; fmul $F 0x3ecccccd; dy=F
        if ((!dx && !dy)); then
            skip 1
            pout 'SPOCK-  "BRIDGE TO SICKBAY.  DR. MC COY,'
            pout '  I RECOMMEND AN IMMEDIATE REVIEW OF'
            pout "  THE CAPTAIN'S PSYCHOLOGICAL PROFILE.\""
            scan 1; IDIDIT=0; return
        fi
        fatan2 $dx $dy; fmul $F 0x40f47645; crs[i]=F
    done
    page0
    for ((i = 1; i <= n; i++)); do                                               # 075222
        ((abort)) && continue
        ((CONDIT == IHDOCKD)) || ((TORPS--))
        rnd; r=F; rnd; fadd $r $F; fmul $F 0x40000000; fsub $F 0x40000000; r=F
        fabs $r
        if ! flt $F 0x3ff0a3d7; then                                              # a misfire
            rnd; fadd $F 0x4099999a; fmul $F $r; r=F
            if ((n > 1)); then
                pslown '***TORPEDO NUMBER'; crami $i 2; pslow ' MISFIRES.'
                ((i < n)) && pout '   REMAINDER OF BURST ABORTED.'
                abort=1
            else
                pslow '***TORPEDO MISFIRES.'
            fi
            rnd
            if ! fgt $F 0x3f4ccccd; then
                pout '***PHOTON TUBES DAMAGED BY MISFIRE.'
                rnd; fadd $F $F; fadd $F $F_ONE; fmul $F $DAMFAC; DAMAGE[4]=F
                break
            fi
        fi
        if ((SHLDUP || CONDIT == IHDOCKD)); then fmul $SHIELD 0x3b83126f; fmul $F $r; fadd $r $F; r=F; fi
        skip 1
        if ((n == 1)); then emit 'TORPEDO TRACK- '; else emit 'TRACK FOR TORPEDO NUMBER'; crami $i 2; emit '-   '; fi
        sv=HIT
        torped ${crs[i]} $r $SECTX $SECTY
        HIT=sv
        ((ALLDONE)) && return
    done
    ((REMKL)) || finish 1
    scan 1
}
photon_pardon() { pout '"BEG YOUR PARDON, CAPTAIN?"'; scan 1; IDIDIT=0; }

snova() { # SNOVA X Y (ov1 102502): a supernova - at X, Y of this quadrant, or (X 0) at a star of the galaxy
    local -i ix=$1 iy=$2 a1=$1 n qx qy g nk ncom=0 nsc=0 ns nrom npl l k d
    ovl 1
    if ((ix == 0)); then
        rnd; n=F; ffloat $INSTAR; fmul $n $F; n=F; ffloat 1; fadd $n $F; fifix $F; n=I
        for ((qx = 1; qx <= 8; qx++)); do
            for ((qy = 1; qy <= 8; qy++)); do
                ((n -= GALAXY[qx + 8 * qy] % 10))
                ((n <= 0)) && break 2
            done
        done
        ((qx > 8)) && return
        if ((qx != QUADX || qy != QUADY || JUSTIN)); then
            if ((!DAMAGE[9])); then                                                 # 104166
                skip 1
                emit 'MESSAGE FROM STARFLEET COMMAND       STARDATE '; cramf $DATE 0 1; pout ''
                emit '     SUPERNOVA IN'; cramlc 1 $qx $qy; pout '; CAUTION ADVISED.'
            fi
            snova_end; return
        fi
        rnd; n=F; ffloat $((GALAXY[qx + 8 * qy] % 10)); fmul $n $F; n=F; ffloat 1; fadd $n $F; fifix $F; n=I
        for ((ix = 1; ix <= 10; ix++)); do
            for ((iy = 1; iy <= 10; iy++)); do
                if ((QUAD[ix + 10 * iy] == IHSTAR)); then ((--n)) || break 2; fi
            done
        done
    fi
    skip 1                                                                        # 103674
    pslow '***RED ALERT!  RED ALERT!'
    emit '***INCIPIENT SUPERNOVA DETECTED AT'; cramlc 2 $ix $iy; pout ''
    qx=QUADX qy=QUADY
    ffloat $(((ix - SECTX) * (ix - SECTX) + (iy - SECTY) * (iy - SECTY))); d=F
    if ! fgt $d 0x41066666; then
        emit 'EMERGENCY AUTOMATIC OVERRIDE ATTEMPTS T'
        pslow '***************'
        stars
        ALLDONE=1
    fi
    snova_end
}
snova_end() { # (104366) the quadrant qx, qy gone
    ((g = GALAXY[qx + 8 * qy], nk = g / 100))
    if ((qx == ISX && qy == ISY)); then
        NSCREM=0 ISX=0 ISY=0 ISATB=0 ISCATE=0 nsc=1 FUTURE[6]=0x7249f2ca FUTURE[7]=0x7249f2ca
    fi
    if ((nk)); then
        ((REMKL -= nk))
        if ((REMCOM)); then
            k=REMCOM
            for ((l = 1; l <= k; l++)); do
                if ((CX[l] == qx && CY[l] == qy)); then
                    CX[l]=CX[REMCOM] CY[l]=CY[REMCOM] CX[REMCOM]=0 CY[REMCOM]=0
                    ((REMCOM--, nk--))
                    ncom=1
                    ((REMCOM)) || FUTURE[2]=0x7249f2ca
                fi
            done
        fi
    fi
    ((ns = NEWSTUF[qx + 8 * qy], NEWSTUF[qx + 8 * qy] = 0, nrom = ns / 10, NROMREM -= nrom, npl = ns - 10 * nrom))
    if ((npl)); then
        for ((l = 1; l <= INPLAN; l++)); do
            if ((PLNETX[l] == qx && PLNETY[l] == qy)); then PLNETX[l]=0 PLNETY[l]=0 PLNCLS[l]=0 PLNCRY[l]=0 PLNKNO[l]=0; fi
        done
    fi
    if ((REMBASE)); then
        k=REMBASE
        for ((l = 1; l <= k; l++)); do
            if ((BASEQX[l] == qx && BASEQY[l] == qy)); then
                BASEQX[l]=BASEQX[REMBASE] BASEQY[l]=BASEQY[REMBASE] BASEQX[REMBASE]=0 BASEQY[REMBASE]=0
                ((REMBASE--))
            fi
        done
    fi
    if ((a1)); then
        ((l = GALAXY[qx + 8 * qy] % 100, STARKL += l % 10, BASEKL += l / 10, KILLK += nk, KILLC += ncom))
        ((NROMKL += nrom, NPLANKL += npl, NSCKILL += nsc))
    fi
    ((STARCH[qx + 8 * qy] > 0 && DAMAGE[9] && (STARCH[qx + 8 * qy] = GALAXY[qx + 8 * qy] + 1000)))
    ((DAMAGE[9] == 0 || (QUADX == qx && QUADY == qy))) && ((STARCH[qx + 8 * qy] = 1))
    ((GALAXY[qx + 8 * qy] = 1000))
    if ((!REMKL && !(qx == QUADX && qy == QUADY))); then
        skip 2
        pout 'LUCKY YOU!'
        emit 'A SUPERNOVA IN'; cramlc 1 $qx $qy; pout ' HAS JUST DESTROYED THE LAST KLINGONS.'
        finish 1; return
    fi
    ((ALLDONE)) && finish 8
    return 0
}

phaser() { # PHASER (ov2 064006): phasers, with the high-speed shield control when the shields are up
    local -i shown=0 hsc=0 nor=0 show=1 k=1 amt=0 a2 ret i h over rem old e x y typ est p k1
    local -ia hits=()
    ovl 2
    skip 1
    IDIDIT=1
    fadd ${DAMAGE[1]} ${DAMAGE[11]}
    ((F >> 16 && !(F >> 31))) && show=0
    if ((CONDIT == IHDOCKD)); then pout "PHASERS CAN'T BE FIRED THROUGH BASE SHIELDS."; IDIDIT=0; scan 1; return; fi
    if ((DAMAGE[3])); then pout 'PHASER CONTROL DAMAGED.'; IDIDIT=0; scan 1; return; fi
    if ((SHLDUP)); then
        if ((DAMAGE[13] >> 16)); then pout 'HIGH-SPEED SHIELD CONTROL DAMAGED.'; IDIDIT=0; scan 1; return; fi
        if ! fgt $ENERGY 0x44480000; then
            pout 'INSUFFICIENT ENERGY TO ACTIVATE HIGH-SPEED SHIELD CONTROL.'; IDIDIT=0; scan 1; return
        fi
        pout 'WEAPONS OFFICER SULU-  "HIGH-SPEED SHIELD CONTROL READY, SIR."'
        fsub $ENERGY 0x44480000; ENERGY=F
        hsc=1
    fi
    local st=start
    scan; amt=AITEM k1=KEY                                                       # 067300
    if ((!NENHERE)); then st=fire_q
    else
        k=1
        st=auto_q
        if ((k1 == IHALPHA)); then
            if matches 4e4f00484d414e55; then nor=1; scan; amt=AITEM k1=KEY; fi
            if ((k1 == IHALPHA)) && matches 4d414e55414c0048; then st=manual_in; fi
        fi
    fi
    while :; do
        case $st in
            auto_q)                                                               # 067534
                if ((DAMAGE[11])); then scan 1; pout 'BATTLE COMPUTER DAMAGED; MANUAL FIRE ONLY.'; st=manual; continue; fi
                if ((DAMAGE[1])); then
                    skip 1
                    pslow '---WORKING---'
                    pout 'SHORT-RANGE-SENSORS-DAMAGED'
                    pout 'INSUFFICIENT-DATA-FOR-AUTOMATIC-PHASER-FIRE'
                    pout 'MANUAL-FIRE-MUST-BE-USED'
                    skip 1
                    st=manual; continue
                fi
                if ((k1 == IHALPHA)); then
                    if matches 4155544f4d415449; then st=units_in; continue; fi
                    scan 1; st=ma_q; continue
                fi
                if ((k1 == IHEOL)); then st=ma_q; else st=nscan; fi ;;
            ma_q)                                                                 # 067676
                pout 'MANUAL OR AUTOMATIC'
                scan; k1=KEY
                if ((k1 != IHALPHA)); then scan 1; continue; fi
                if matches 4d414e55414c0048; then st=manual_in; continue; fi
                if matches 4155544f4d415449; then st=locked; else scan 1; fi ;;
            locked)                                                               # 070056
                if ((NENHERE)); then emit 'PHASERS LOCKED ON TARGET.  ENERGY AVAILABLE = '; st=avail; else st=units; fi ;;
            avail) cramf $ENERGY 0 2; skip 1; st=units ;;                         # 070112
            units) scan 1; emit 'UNITS TO FIRE='; st=units_in ;;                  # 070146
            units_in) scan; amt=AITEM k1=KEY                                      # 070214
                if ((k1 == IHEOL)); then st=locked; else st=nscan; fi ;;
            nscan) scan; PH_ITEM2=$ITEM                                           # 070250
                if ((KEY == IHEOL)); then st=fire_q; continue; fi
                if [[ ${PH_ITEM2:0:2} == 4e ]]; then nor=1; st=fire_q; continue; fi
                pout '"BEG YOUR PARDON?"'; st=nofire ;;
            fire_q)                                                               # 070374
                if ((k1 != IHREAL)); then st=units; continue; fi
                if ! flt $amt $ENERGY; then emit 'ENERGY AVAILABLE= '; st=avail; continue; fi
                if fgt $amt 0; then st=auto; else st=nofire; fi ;;
            auto)                                                                 # 071310
                page
                if ((hsc)); then phaser_lower; e=$?; ((e == 2)) && return; ((e)) && { st=overheat; continue; }; fi
                fsub $ENERGY $amt; ENERGY=F                                         # 071340
                over=amt
                if ((NENHERE)); then
                    over=0 rem=amt
                    for ((i = 1; i <= NENHERE; i++)); do
                        hits[i]=0
                        ((!(rem >> 16) || rem >> 31)) && continue
                        fabs ${KPOWER[i]}; h=F; fpow 0x40666666 ${KDIST[i]}; fmul $F 0x41000000; fdiv $h $F; hits[i]=F
                        h=F
                        rnd; fmul $F 0x3e4ccccd; fadd $F 0x3d23d70a; fmul $F $h; x=F
                        old=rem
                        fsub $rem $h; fsub $F $x; rem=F
                        if ((!(rem >> 16) || rem >> 31)); then famin1 $old ${hits[i]}; hits[i]=F; x=0; fi
                        fadd $over $x; over=F
                    done
                    ((rem >> 16 && !(rem >> 31))) && { fadd $over $rem; over=F; }
                    hitem
                    if ((!over || ALLDONE)); then st=after; continue; fi
                fi
                cramf $over 0 2; pout ' EXPENDED ON EMPTY SPACE.'
                st=after ;;
            manual)                                                               # 072170
                emit 'ENERGY AVAILABLE= '; fsub $ENERGY 0x3cc49ba6; cramf $F 0 2; skip 1
                k=1; st=prompt ;;
            prompt)                                                               # 072270
                if ((show && k > shown)); then
                    shown=k
                    emit '('
                    fabs ${KPOWER[k]}; h=F; fpow 0x40666666 ${KDIST[k]}; fmul $F 0x41000000; fdiv $h $F; h=F
                    rnd; fmul $F 0x3e4ccccd; fadd $F 0x408147ae; fmul $h $F; fadd $F $F_ONE; fifix $F
                    crami $I 1
                    emit ')  '
                fi
                emit 'UNITS TO FIRE AT '
                x=KX[k] y=KY[k]
                crmena 0 ${QUAD[x + 10 * y]} 2 $x $y
                emit '-  '
                st=manual_in ;;
            manual_in)                                                            # 072660
                ((k == 1)) && amt=0
                scan; k1=KEY
                if ((k1 == IHREAL)); then
                    hits[k]=AITEM
                    if flt ${hits[k]} 0; then st=nofire; continue; fi
                    fadd $amt ${hits[k]}; amt=F
                    if ! flt $amt $ENERGY; then pout 'AVAILABLE ENERGY EXCEEDED.'; scan 1; st=manual; continue; fi
                    ((k++))
                    ((k <= NENHERE)) && continue
                    if ((!(amt >> 16))); then st=nofire; continue; fi
                    scan; k1=KEY
                    if ((k1 == IHALPHA)) && [[ ${PH_ITEM2:0:2} == 4e ]]; then nor=1; fi
                    fsub $ENERGY $amt; ENERGY=F
                    page0
                    scan 1
                    if ((hsc)); then phaser_lower; e=$?; ((e == 2)) && return; ((e)) && { st=overheat; continue; }; fi
                    hitem
                    IDIDIT=1
                    st=after; continue
                fi
                crop "$ITEM"; and8 "$M" 4e4f004841564149
                ((k1 == IHALPHA)) && [[ $H == "$ITEM" ]] && nor=1
                if ((k1 == IHEOL && k == 1)); then st=manual
                elif ((k1 == IHEOL)); then st=prompt
                fi ;;
            nofire)                                                               # 073456
                IDIDIT=0
                ((hsc)) && { fadd $ENERGY 0x44480000; ENERGY=F; }
                break ;;
            after)                                                                # 073504
                ((ALLDONE)) && break
                if ((hsc)); then
                    skip 1
                    if ((!nor)); then
                        rnd
                        if flt $F 0x407d70a4; then pout 'SHIELDS RAISED.'; st=overheat; continue; fi
                        pout 'SULU-  "SIR, THE HIGH-SPEED SHIELD CONTROL HAS MALFUNCTIONED . . .'
                        pslown '        CLICK  CLICK  POP . . . '
                        pout 'NO RESPONSE, SIR!"'
                    fi
                    SHLDUP=0
                fi
                st=overheat ;;
            overheat)                                                             # 073700
                if fgt $amt 0x45bb8000; then
                    fsub $amt 0x45bb8000; fmul $F 0x3ac73abd; x=F
                    rnd
                    if ! fgt $F $x; then
                        skip 1
                        pout 'WEAPONS OFFICER SULU-  "PHASERS OVERHEATED, SIR."'
                        rnd; fadd $F $F_ONE; fmul $F $DAMFAC; e=F; fadd $F_ONE $x; fmul $e $F; DAMAGE[3]=F
                    fi
                fi
                break ;;
        esac
    done
    scan 1
}

phaser_lower() { # (070472) the shields lowered for the phasers; 1: they malfunctioned (PHASER goes on at 073700);
    local -i s n                                                                 # 2: the end
    skip 1
    rnd
    if flt $F 0x407f7cee; then pout 'SHIELDS LOWERED.'; return 0; fi
    pslow '***RED ALERT!  RED ALERT!'
    skip 1
    fmul $SHIELD $amt; fdiv $F $INSHLD; s=F
    fsub $ENERGY $amt; n=F; fmul $s 0x404ccccd; fsub $n $F; ENERGY=F
    fmul $s 0x3f4ccccd; fsub $SHIELD $F; SHIELD=F
    if ! ((ENERGY >> 16 && !(ENERGY >> 31))); then
        pslow 'SULU-  "CAPTAIN!  SHIELD MALF*************************'
        stars
        finish 12
        scan 1; return 2
    fi
    pslow 'SULU-  "CAPTAIN!  SHIELD MALFUNCTION!  PHASER FIRE CONTAINED!"'
    skip 1
    pout 'LT. UHURA-  "SIR, ALL DECKS REPORTING DAMAGE."'
    rnd; fmul $F $s; fmul $F 0x3d449ba6; fifix $F; n=I
    skip 1
    fmul $s 0x404ccccd; HIT=F
    attack 1
    if ((n)); then
        skip 1
        pout 'MC COY TO BRIDGE-  "SEVERE RADIATION BURNS, JIM.'
        emit '  '; crami $n 1; pout ' CASUALTIES SO FAR."'
        ((CASUAL += n))
    fi
    skip 1
    pout 'PHASER ENERGY DISPERSED BY SHIELDS.'
    pout 'ENEMY UNAFFECTED.'
    return 1
}

# The overlays of the region at 064004 (ov1-ov5): one is in memory at a time, read in afresh when another was
# there - with the first values of its local variables. Only PHASER's second item (L66630) is used before set.
# The same for the region at 106144 (ov6-ov9): MOVCOM's distance (see there).
declare -i OVL1=0 OVL2=0
PH_ITEM2=04b50ec0a801066c
ovl() { ((OVL1 == $1)) && return 0; OVL1=$1; ((OVL1 == 2)) && PH_ITEM2=04b50ec0a801066c; return 0; }
ovl2() { ((OVL2 == $1)) && return 0; OVL2=$1; ((OVL2 == 8)) && MV_DIST=0x47f44b80; return 0; }

hitem() { # HITEM (ov2 074064): the phaser hits (hits[]) on the enemies
    local -i n=NENHERE kk=1 k h f x p a typ e
    ovl 2
    skip 1
    for ((k = 1; k <= n; k++)); do
        h=hits[k]
        if ((!h)); then ((kk++)); continue; fi
        rnd; fmul $F 0x3d23d70a; fadd $F 0x40666666; fpow $F ${KDIST[kk]}; fmul $F $h; x=F
        p=KPOWER[kk]
        fmul 0x41000000 $x; a=F; fabs $p; famin1 $F $a; fsign $F $p; fsub $p $F; KPOWER[kk]=F
        fifix ${KPOWER[kk]}; e=I
        local -i ex=KX[kk] ey=KY[kk]
        if fgt $x 0x3ca3d70a; then cramf $x 0 2; emit ' UNIT HIT ON '; else emit 'VERY SMALL HIT ON '; fi
        ((typ = QUAD[ex + 10 * ey]))
        crmena 0 $typ 2 $ex $ey
        skip 1
        if ((!e)); then
            deadkl $ex $ey $typ
            ((REMKL)) || finish 1
            ((ALLDONE)) && return
            continue
        fi
        if ((e > 0)); then
            rnd
            if ! flt $F 0x40666666; then
                rnd; fmul $F 0x3fcccccd; fadd $F 0x3fcccccd; fmul $F $p; a=F; ffloat $e
                if ! flt $a $F; then
                    emit '***MR. SPOCK-  "CAPTAIN, THE VESSEL AT'; cramlc 2 $ex $ey; skip 1
                    pout '   HAS JUST LOST ITS FIREPOWER."'
                    ffloat $((-e)); KPOWER[kk]=F
                fi
            fi
        fi
        ((kk++))
    done
}

sheild() { # SHEILD K (ov3 071740): SHIELDS (K 2: the question after the tractor beam)
    local -i v
    ovl 3
    if (($1 != 2)); then
        IDIDIT=0
        scan; v=AITEM
        if ((KEY == IHALPHA)); then
            if [[ ${ITEM:0:2} == 54 ]]; then sheild_transfer; return; fi       # T
            scan 1
            if ((DAMAGE[8])); then pout 'SHIELDS DAMAGED AND DOWN.'; return; fi
            if [[ ${ITEM:0:2} == 55 ]]; then sheild_up; return; fi             # U
            if [[ ${ITEM:0:2} == 44 ]]; then sheild_down; return; fi           # D
        fi
        emit 'DO YOU WISH TO CHANGE SHIELD ENERGY'                            # 073404
        if ja; then emit 'ENERGY TO TRANSFER TO SHIELDS'; sheild_transfer; return; fi
        if ((DAMAGE[8])); then pout 'SHIELDS DAMAGED AND DOWN.'; return; fi
        if ((SHLDUP)); then
            emit 'SHIELDS ARE UP.  DO YOU WANT THEM DOWN'
            if ja; then sheild_down; return; fi
            scan 1; return
        fi
    fi
    emit 'SHIELDS ARE DOWN.  DO YOU WANT THEM UP'                             # 073502
    if ja; then sheild_up; return; fi
    scan 1
}
sheild_up() { # 074036
    if ((SHLDUP)); then pout 'SHIELDS ALREADY UP.'; return; fi
    SHLDUP=1 SHLDCHG=1
    ((CONDIT == IHDOCKD)) || { fsub $ENERGY 0x43480000; ENERGY=F; }
    pout 'SHIELDS RAISED.'
    if ! fgt $ENERGY 0; then skip 1; pout 'SHIELDS USE UP LAST OF ENERGY.'; finish 4; return; fi
    IDIDIT=1
}
sheild_down() { # 074160
    if ((!SHLDUP)); then pout 'SHIELDS ALREADY DOWN.'; return; fi
    SHLDUP=0 SHLDCHG=1
    pout 'SHIELDS LOWERED.'
    IDIDIT=1
}
sheild_transfer() { # 074330
    local -i v
    while :; do
        scan; v=AITEM
        ((KEY == IHREAL)) && break
        scan 1
        emit 'ENERGY TO TRANSFER TO SHIELDS'
    done
    if ((!(v >> 16))); then scan 1; return; fi
    if ! flt $v $ENERGY; then pout 'INSUFFICIENT SHIP ENERGY.'; scan 1; return; fi
    IDIDIT=1
    fadd $SHIELD $v
    if ! fle $F $INSHLD; then
        pout 'SHIELD ENERGY MAXIMIZED.'
        pout 'EXCESS ENERGY REQUESTED RETURNED TO SHIP ENERGY.'
        fadd $ENERGY $SHIELD; fsub $F $INSHLD; ENERGY=F
        SHIELD=INSHLD
        scan 1; return
    fi
    if ! ((v >> 16 && !(v >> 31))); then
        fsub $ENERGY $v
        if ! fle $F $INENRG; then
            skip 1
            pout '"ENGINEERING TO BRIDGE--'
            pout '  SCOTT HERE.  POWER CIRCUIT PROBLEM, CAPTAIN.'
            pout "  I CAN'T DRAIN THE SHIELDS.\""
            IDIDIT=0
            scan 1; return
        fi
    fi
    fadd $SHIELD $v
    if ((F >> 31)); then
        pout 'ALL SHIELD ENERGY TRANSFERRED TO SHIP.'
        fadd $ENERGY $SHIELD; ENERGY=F
        SHIELD=0
        scan 1; return
    fi
    emit 'SCOTTY-  "'
    ((v >> 16 && !(v >> 31))) && emit 'TRANSFERRING'
    ((v >> 31)) && emit 'DRAINING'
    emit ' ENERGY '
    ((v >> 16 && !(v >> 31))) && emit 'TO'
    ((v >> 31)) && emit 'FROM'
    pout ' SHIELDS."'
    fadd $SHIELD $v; SHIELD=F
    fsub $ENERGY $v; ENERGY=F
    scan 1
}

# ---- the enemies move; the events --------------------------------------------------------------------------
hipos() { (( $1 >> 16 && !($1 >> 31) )); }   # HI(X) .GT. 0: the REAL's high word, as a signed word, above 0
declare -i ISKILL=18720                       # (/PLAQ/'s; the image's word until SCORE sets it)
declare -i KRAWLX=1 KRAWLY=1                   # MOVCOM's sidesteps (+1 or -1 each), kept from move to move
# MOVCOM's distance (L106414) of the enemy that moves: an enemy that flees has none set, and the "ADVANCES" or
# "RETREATS" compares with the last one - or, ov8 having been read in afresh, with what the image holds.
declare -i MV_DIST=0x47f44b80
F_HUGE=0x7249f2ca                             # 1E30

movcom() { # MOVCOM (ov8 106144): the Commander and the Super-commander here move
    local -i flee=0 n=COMHERE+ISHERE l i x y cx=0 cy=0 ci=0 typ=0 sx=0 sy=0 si=0 mot nint nst mx my lx ly ll
    local -i nx ny ret qx qy k forces f1 f2 t st d2
    ovl2 8
    ((IDEBUG)) && pout 'MOVCOM'
    for ((i = 1; ; )); do
        x=KX[i] y=KY[i]
        if ((QUAD[x + 10 * y] == IHC)); then cx=x cy=y ci=i typ=IHC; fi
        if ((QUAD[x + 10 * y] == IHS)); then sx=x sy=y si=i; fi
        ((++i <= NENHERE)) || break
    done
    for ((l = 1; ; )); do
        st=0
        if ! ((l == 1 && COMHERE == 1)); then
            cx=sx cy=sy ci=si typ=IHS
            if ! (fgt ${KPOWER[ci]} 0x44fa0000 && ((CONDIT != IHDOCKD || DAMAGE[4] >> 16))); then
                flee=1 mot=-10 st=1                                       # 110020
            fi
        fi
        if ((!st)); then                                                  # 107132
            mot=0
            MV_DIST=KDIST[ci]
            fifix $MV_DIST; nint=I
            ffloat $NENHERE; fmul $F 0x43c80000; fadd ${KPOWER[ci]} $F; forces=F
            ffloat $((n - 1)); fmul $F 0x44c80000; fadd $forces $F; forces=F
            ((SHLDUP)) || { fadd $forces 0x457a0000; forces=F; }
            if ((DAMAGE[3] >> 16 && DAMAGE[4] >> 16)); then
                fadd $forces 0x457a0000; forces=F
            else                                                          # 107316
                f1=F_ONE f2=F_ONE
                if ((DAMAGE[3] >> 16)); then f1=0; fadd $forces 0x44960000; forces=F; fi
                if ((DAMAGE[4] >> 16)); then f2=0; fadd $forces 0x44960000; forces=F; fi
                ffloat $TORPS; fmul $F 0x43480000; fmul $F $f2; fsub $forces $F; forces=F
                fsub 0x461c4000 $ENERGY; fmul $F 0x3f4ccccd; fmul $F $f1; fadd $forces $F; forces=F
                fsub 0x459c4000 $SHIELD; fmul $F 0x4019999a; t=F; ffloat $SHLDUP; fmul $t $F; fadd $forces $F; forces=F
            fi
            if fgt $forces 0x457a0000; then                               # 107512
                rnd; fmul $F $F; fsub $F_ONE $F; fmul $F $MV_DIST; fadd $F $F_ONE; fifix $F; mot=I
            fi
            if ((CONDIT == IHDOCKD)); then
                ffloat $mot; t=F; rnd; fmul $F $F; fsub 0x41000000 $F; x=F; ffloat $SKILL; fmul $x $F
                fsub $t $F; fifix $F; mot=I
            fi
            if ((mot == 0)); then
                rnd; fmul $F 0x44480000; fadd $F $forces; fdiv $F 0x44160000; fsub $F 0x41a00000; fifix $F; mot=I
            fi
            if ((mot == 0)); then st=9
            elif ((mot > 0)) && flt $MV_DIST 0x40c00000; then st=9
            else
                (( (mot < 0 ? -mot : mot) > SKILL )) && mot=$((mot < 0 ? -SKILL : SKILL))
                st=1
            fi
        fi
        if ((st == 1)); then                                              # 110020: the move, nst steps
            nst=$((mot < 0 ? -mot : mot))
            ((mot > 0 && nst > nint)) && nst=nint
            ((nst > 10)) && nst=10
            ((nst < 1)) && nst=1
            if ((IDEBUG)); then emit 'NSTEPS = '; crami $nst 1; pout ''; fi
            mx=SECTX-cx my=SECTY-cy
            (( 2 * (mx < 0 ? -mx : mx) < (my < 0 ? -my : my) )) && mx=0
            (( 2 * (my < 0 ? -my : my) < (mx < 0 ? -mx : mx) )) && my=0
            ((mx)) && mx=$((mot * mx < 0 ? -1 : 1))
            ((my)) && my=$((mot * my < 0 ? -1 : 1))
            lx=cx ly=cy
            ((QUAD[cx + 10 * cy] = IHDOT))
            for ((ll = 1; ; )); do
                ((IDEBUG)) && { crami $ll 2; pout ''; }
                nx=mx+lx ny=my+ly ret=1 st=0
                while :; do
                    case $st in
                        0)  if ((nx <= 0 || nx > 10)); then ((mot < 0)) && st=8 || st=3
                            elif ((ny <= 0 || ny > 10)); then ((mot < 0)) && st=8 || st=1
                            elif ((QUAD[nx + 10 * ny] == IHDOT)); then st=7
                            else st=1
                            fi ;;
                        1)  if ((my == KRAWLY || mx == 0)); then st=3; continue; fi      # 111010: sidestep in y
                            ny=KRAWLY+ly ret=2
                            if ((ny <= 0 || ny > 10 || nx <= 0 || nx > 10)); then ((mot < 0)) && st=8 || st=2
                            elif ((QUAD[nx + 10 * ny] == IHDOT)); then st=7
                            else st=2
                            fi ;;
                        2)  KRAWLY=-KRAWLY; st=3 ;;                                       # 111214
                        3)  if ((mx == KRAWLX || my == 0)); then break; fi               # 111220: sidestep in x
                            nx=KRAWLX+lx ret=4
                            if ((nx <= 0 || nx > 10 || ny <= 0 || ny > 10)); then ((mot < 0)) && st=8 || st=4
                            elif ((QUAD[nx + 10 * ny] == IHDOT)); then st=7
                            else st=4
                            fi ;;
                        4)  KRAWLX=-KRAWLX; break ;;                                      # 111424
                        7)  lx=nx ly=ny; break ;;                                       # 111434
                        8)  qx=$(((9 + nx) / 10 + QUADX - 1)) qy=$(((9 + ny) / 10 + QUADY - 1))   # 111454: out?
                            st=$ret
                            ((qx < 1 || qx > 8 || qy < 1 || qy > 8)) && continue
                            ((GALAXY[qx + 8 * qy] > 899)) && continue
                            if ((!flee)); then
                                if ((typ != IHS)); then
                                    for ((k = 1; ; )); do
                                        ((CX[k] == qx && CY[k] == qy)) && continue 2
                                        ((++k <= REMCOM)) || break
                                    done
                                    ((BATX == QUADX && BATY == QUADY)) && continue
                                fi
                                fgt ${KPOWER[ci]} 0x457a0000 && continue
                            fi
                            st=10; break 2 ;;
                    esac
                done
                ((++ll <= nst)) || break
            done
            if ((st == 10)); then                                         # 112034: it escapes
                emit '***'; cramen $typ; emit ' ESCAPES TO'; cramlc 1 $qx $qy; pout ' (AND REGAINS STRENGTH)'
                KX[ci]=KX[NENHERE] KY[ci]=KY[NENHERE] KDIST[ci]=KDIST[NENHERE] KAVGD[ci]=KAVGD[NENHERE]
                KPOWER[ci]=KPOWER[NENHERE]
                ((KLHERE--, NENHERE--))
                ((CONDIT == IHDOCKD)) || newcnd
                ((GALAXY[QUADX + 8 * QUADY] -= 100, GALAXY[qx + 8 * qy] += 100))
                if ((typ != IHC)); then
                    ISHERE=0 ISCATE=0 IENTESC=0 ISATB=0
                    fadd $DATE 0x3f8e2eb2; FUTURE[6]=F
                    FUTURE[7]=F_HUGE
                    ISX=qx ISY=qy
                else
                    for ((k = 1; ; )); do
                        ((CX[k] == QUADX && CY[k] == QUADY)) && break
                        ((++k <= REMCOM)) || break
                    done
                    CX[k]=qx CY[k]=qy
                    COMHERE=0
                fi
            else                                                          # 112620
                ((QUAD[lx + 10 * ly] = typ))
                if ((lx != cx || ly != cy)); then
                    KX[ci]=lx KY[ci]=ly
                    d2=$(((SECTX - lx) * (SECTX - lx) + (SECTY - ly) * (SECTY - ly)))
                    ffloat $d2; fsqrt $F; KAVGD[ci]=F KDIST[ci]=F
                    mot=-1
                    flt ${KDIST[ci]} $MV_DIST && mot=1
                    emit '***'; cramen $typ
                    ((mot > 0)) && emit ' ADVANCES TO'
                    ((mot < 0)) && emit ' RETREATS TO'
                    cramlc 2 $lx $ly; pout ''
                fi
            fi
        fi
        ((++l <= n)) || break                                              # 113262
    done
    sortkl
}

scom() { # SCOM (ov8 117052): the Super-commander moves; $1: the name of the caller's "paged already" flag
    local -n pg=$1
    local -i skf passive=0 dx dy i k b bx by found=0 which=0 nx ny ret g
    ovl2 8
    ((IDEBUG)) && pout 'SCOM'
    ffloat $SKILL; skf=F
    ffloat $((KILLK + KILLC)); g=F; fadd $DATE 0x3d23d70a; fsub $F $INDATE; fdiv $g $F; g=F
    fmul $skf 0x3ecccccd; b=F; fadd $F_ONE $skf; fmul $b $F
    flt $g $F && passive=1
    fsub $DATE $INDATE; flt $F 0x41400000 && passive=1
    if ((!ISCATE && passive)); then                                       # away from the ship
        dx=ISX-QUADX dy=ISY-QUADY
        if ((dx + dy >= 4)); then g=dy dy=QUADX-ISX dx=g; fi
    else                                                                  # 120432: toward a base
        ((REMBASE <= 0)) && { FUTURE[6]=F_HUGE; return; }
        # (the distances to the bases are sorted here - by themselves, the bases staying as they are)
        for ((i = 1; ; )); do
            bx=BASEQX[i] by=BASEQY[i]
            if ! ((bx == QUADX && by == QUADY || bx == BATX && by == BATY || GALAXY[bx + 8 * by] > 899)); then
                k=0
                if ((REMCOM > 0)); then
                    for ((k = 1; ; )); do
                        ((bx == CX[k] && by == CY[k])) && break
                        ((++k <= REMCOM)) || { k=0; break; }
                    done
                fi
                if ((!k)); then found=1 which=i; break; fi
                ((found == 2)) || found=2 which=i
            fi
            ((++i <= REMBASE)) || break
        done
        ((found)) || return
        bx=BASEQX[which] by=BASEQY[which]
        dx=bx-ISX dy=by-ISY
        ((dx > 1)) && dx=1; ((dx < -1)) && dx=-1
        ((dy > 1)) && dy=1; ((dy < -1)) && dy=-1
    fi
    nx=ISX+dx ny=ISY+dy ret=1                                             # 121462
    while :; do
        if ! ((nx == QUADX && ny == QUADY || nx < 1 || nx > 8 || ny < 1 || ny > 8 || GALAXY[nx + 8 * ny] > 899)); then
            k=0
            if ((passive)); then
                for ((i = 1; ; )); do
                    ((BASEQX[i] == nx && BASEQY[i] == ny)) && { k=1; break; }
                    ((++i <= REMBASE)) || break
                done
            fi
            ((k)) || break                                                # the move: 121766
        fi
        case $ret in                                                      # or the next way to try
            1)  if ((dx == 0 || dy == 0)); then
                    if ((dx == 0)); then nx=ISX+1 ret=3; else ny=ISY+1 ret=5; fi
                else ny=ISY ret=2
                fi ;;
            2)  ny=ISY+dy nx=ISX ret=9 ;;
            3)  nx=ISX-1 ret=9 ;;
            5)  ny=ISY-1 ret=9 ;;
            9)  ret=0; break ;;
        esac
    done
    if ((ret)); then                                                      # 121766: it moved
        ((GALAXY[ISX + 8 * ISY] -= 100))
        ISX=nx ISY=ny
        ((GALAXY[ISX + 8 * ISY] += 100))
        if ((ISCATE)); then
            ISCATE=0 ISATB=0 ISHERE=0 IENTESC=0
            FUTURE[7]=F_HUGE
            for ((i = 1; ; )); do
                k=i bx=KX[i] by=KY[i]
                ((QUAD[bx + 10 * by] == IHS)) && break
                ((++i <= NENHERE)) || break
            done
            KX[k]=KX[NENHERE] KY[k]=KY[NENHERE] KDIST[k]=KDIST[NENHERE] KAVGD[k]=KAVGD[NENHERE] KPOWER[k]=KPOWER[NENHERE]
            ((KLHERE--, NENHERE--))
            ((QUAD[bx + 10 * by] = IHDOT))
            ((CONDIT == IHDOCKD)) || newcnd
            sortkl
        fi
        for ((i = 1; ; )); do                                             # 122662: a planet with crystals there?
            if ((PLNETX[i] == ISX && PLNETY[i] == ISY)); then
                if ((PLNCRY[i] == 1)); then
                    PLNETX[i]=0 PLNETY[i]=0 PLNCLS[i]=0 PLNCRY[i]=0 PLNKNO[i]=0
                    ((NEWSTUF[ISX + 8 * ISY] -= 1))
                    if ! fgt ${DAMAGE[9]} 0; then
                        ((pg)) || page
                        pg=1
                        pout 'LT. UHURA-  "CAPTAIN, STARFLEET COMMAND REPORTS'
                        emit '  A PLANET IN'; cramlc 1 $ISX $ISY; pout ' HAS BEEN DESTROYED'
                        pout '  BY THE SUPER-COMMANDER."'
                    fi
                fi
                break
            fi
            ((++i <= INPLAN)) || break
        done
    fi
    ((REMBASE == 0)) && { FUTURE[6]=F_HUGE; return; }                     # 123242
    for ((i = 1; ; )); do
        bx=BASEQX[i] by=BASEQY[i]
        if ((bx == ISX && by == ISY && ISX != BATX && ISY != BATY)); then  # 123612: at a base
            ((passive)) && return
            ISATB=1
            fadd $DATE $F_ONE; g=F; rnd; fadd $F $F; fadd $g $F; FUTURE[7]=F
            if ((BATX)); then fadd ${FUTURE[7]} ${FUTURE[5]}; fsub $F $DATE; FUTURE[7]=F; fi
            hipos ${DAMAGE[9]} && return
            ((pg)) || page
            pg=1
            emit 'LT. UHURA-  "CAPTAIN, THE STARBASE IN'; cramlc 1 $ISX $ISY; pout ''
            pout '  REPORTS THAT IT IS UNDER ATTACK FROM THE KLINGON SUPER-COMMANDER.'
            emit '  IT CAN SURVIVE UNTIL STARDATE '; cramf ${FUTURE[7]} 0 1; pout ' ."'
            ((RESTING)) || return
            pout 'MR. SPOCK-  "CAPTAIN, SHALL WE CANCEL THE REST PERIOD?"'
            ja || return
            RESTING=0 TIME=0
            return
        fi
        ((++i <= REMBASE)) || break
    done
    rnd; fgt $F 0x3f4ccccd && return
    if hipos ${DAMAGE[9]} || ((STARCH[ISX + 8 * ISY] > 0)); then return; fi
    ((pg)) || page
    pg=1
    pout 'LT. UHURA-  "CAPTAIN, STARFLEET INTELLIGENCE REPORTS'
    emit '  THE SUPER-COMMANDER IS IN'; cramlc 1 $ISX $ISY; pout '."'
}

events() { # EVENTS (032104): what happens until DATE + TIME
    local -i ictbeam=0 fintim ipage=0 istract=0 line l datemin xtime rate repair i d yank t b j k bx by save1=0 save2=0 st
    ((IDEBUG)) && pout 'EVENTS'
    fadd $DATE $TIME; fintim=F
    while :; do                                                           # 033652
        line=0
        ((ALLDONE)) && return
        datemin=fintim
        for ((l = 1; l <= 7; l++)); do
            fgt ${FUTURE[l]} $datemin || { line=l; datemin=FUTURE[l]; }
        done
        fsub $datemin $DATE; xtime=F
        DATE=datemin
        ffloat $((REMCOM * 4 + REMKL)); rate=F
        fmul $rate $xtime; fsub $REMRES $F; REMRES=F
        fdiv $REMRES $rate; REMTIME=F
        fgt $REMTIME 0 || { finish 2; return; }
        if ! ( fcmp ${DAMAGE[5]} 0; ((C == 0 || CONDIT == IHDOCKD)) ); then   # life support
            if ! (fge $LSUPRES $xtime || fle ${DAMAGE[5]} $LSUPRES); then finish 3; return; fi
            fsub $LSUPRES $xtime; LSUPRES=F
            fgt ${DAMAGE[5]} $xtime || LSUPRES=INLSR
        fi
        repair=xtime                                                      # 034226: the repairs
        ((CONDIT == IHDOCKD)) && { fdiv $xtime $DOCKFAC; repair=F; }
        for ((i = 1; ; )); do
            d=DAMAGE[i]
            if fgt $d 0; then fsub $d $repair; famax1 $F 0; DAMAGE[i]=F; fi
            ((++i <= NDEVICE)) || break
        done
        fsub $TIME $xtime; TIME=F
        st=$line
        while :; do
            case $st in
                1)  ((ipage)) || page                                         # 034432: a supernova
                    ipage=1
                    snova 0 0
                    fmul $INTIME 0x40000000; expran $F; fadd $F $DATE; FUTURE[1]=F
                    ((GALAXY[QUADX + 8 * QUADY] == 1000)) && return
                    break ;;
                2)  ((REMCOM == 0)) && { st=21; continue; }                     # 034570: a tractor beam
                    ((istract || CONDIT == IHDOCKD)) && { st=20; continue; }
                    rnd; t=F; ffloat $REMCOM; fmul $t $F; fadd $F $F_ONE; fifix $F; j=I
                    ffloat $(((CX[j] - QUADX) * (CX[j] - QUADX) + (CY[j] - QUADY) * (CY[j] - QUADY))); yank=F
                    fcmp $yank 0; ((C == 0)) && { st=20; continue; }
                    st=12 ;;
                11) ffloat $(((ISX - QUADX) * (ISX - QUADX) + (ISY - QUADY) * (ISY - QUADY))); yank=F; st=12 ;;   # 034746
                12) fsqrt $yank; yank=F                                       # 035006
                    ((ipage)) || page
                    ipage=1
                    t=0x41f00000; fmul $t $t; fdiv 0x42200000 $F; fmul $F $yank; TIME=F
                    ictbeam=1
                    skip 1; emit '***'; crmshp; pout ' CAUGHT IN LONG-RANGE TRACTOR BEAM--'
                    atover 1
                    ((ALLDONE)) && return
                    ((ICRAFT == 1)) && { finish 18; return; }
                    if ((ISCRAFT == 0)); then
                        skip 1
                        pout 'GALILEO, LEFT ON THE PLANET SURFACE, IS CAPTURED'
                        pout "BY ALIENS AND MADE INTO A FLYING MC DONALD'S."
                        DAMAGE[10]=0xc2200000
                        ISCRAFT=-1
                    fi
                    if ((istract)); then QUADX=ISX QUADY=ISY; else QUADX=CX[j] QUADY=CY[j]; fi
                    iran10; SECTX=I1 SECTY=I2
                    emit '   PULLED TO'; cramlc 1 $QUADX $QUADY; emit ', '; cramlc 2 $SECTX $SECTY; pout ''
                    ((RESTING)) && pout '(REMAINDER OF REST \ REPAIR PERIOD CANCELLED.)'
                    RESTING=0
                    if ((!SHLDUP)); then
                        if fcmp ${DAMAGE[8]} 0; ((C == 0)) && fgt $SHIELD 0; then sheild 2; SHLDCHG=0
                        else pout '(SHIELDS NOT CURRENTLY USEABLE.)'
                        fi
                    fi
                    newqad
                    fadd $DATE $TIME; fintim=F
                    if ((REMCOM <= 0)); then st=21; else st=20; fi ;;
                20) fmul $INTIME 0x40c00000; t=F; ffloat $REMCOM; fdiv $t $F; t=F   # 035760
                    fadd $DATE $TIME; b=F; expran $t; fadd $b $F; FUTURE[2]=F
                    break ;;
                21) FUTURE[2]=F_HUGE; break ;;                                  # 036042
                3)  snapshot                                                    # 036054: the snapshot
                    SNAP=1
                    fmul $INTIME 0x40000000; expran $F; fadd $F $DATE; FUTURE[3]=F
                    break ;;
                4)  if ! ((REMCOM > 0 && REMBASE > 0)); then                    # 036156: a base attacked
                        FUTURE[4]=F_HUGE FUTURE[5]=F_HUGE; break
                    fi
                    for ((b = 1; ; )); do
                        for ((j = 1; ; )); do
                            bx=BASEQX[b] by=BASEQY[b]
                            ((bx == CX[j] && by == CY[j] && (bx != QUADX || by != QUADY) && (bx != ISX || by != ISY))) && break 2
                            ((++j <= REMCOM)) || break
                        done
                        ((++b <= REMBASE)) || break
                    done
                    if ((b > REMBASE)); then
                        fmul $INTIME 0x3f99999a; expran $F; fadd $F $DATE; FUTURE[4]=F
                        FUTURE[5]=F_HUGE
                        break
                    fi
                    BATX=BASEQX[b] BATY=BASEQY[b]                               # 036454
                    fadd $DATE $F_ONE; t=F; rnd; fmul $F 0x41400000; fadd $t $F; FUTURE[5]=F
                    if ((ISATB)); then fadd ${FUTURE[5]} ${FUTURE[7]}; fsub $F $DATE; FUTURE[5]=F; fi
                    fmul $INTIME 0x3f99999a; expran $F; fadd $F ${FUTURE[5]}; FUTURE[4]=F
                    fgt ${DAMAGE[9]} 0 && break
                    ((ipage)) || page
                    ipage=1
                    skip 1
                    emit 'LT. UHURA-  "CAPTAIN, THE STARBASE IN'; cramlc 1 $BATX $BATY; pout ''
                    pout 'REPORTS THAT IT IS UNDER ATTACK AND THAT IT CAN HOLD'
                    emit 'OUT ONLY UNTIL STARDATE '; cramf ${FUTURE[5]} 0 1; pout '."'
                    ((RESTING)) || break
                    skip 1
                    emit 'MR. SPOCK-  "CAPTAIN, SHALL WE CANCEL THE REST PERIOD?"'
                    ja || break
                    RESTING=0 TIME=0
                    return ;;
                5)  FUTURE[5]=F_HUGE; st=50 ;;                                  # 037164: the base destroyed
                50) if ((ISATB == 2)); then                                     # 037172
                        ((GALAXY[ISX + 8 * ISY] % 100 >= 10)) || return
                        save1=BATX save2=BATY BATX=ISX BATY=ISY
                    else
                        k=0
                        if ((REMCOM != 0 && REMBASE != 0 && GALAXY[BATX + 8 * BATY] % 100 >= 10)); then
                            for ((i = 1; ; )); do
                                ((CX[i] == BATX && CY[i] == BATY)) && { k=1; break; }
                                ((++i <= REMCOM)) || break
                            done
                        fi
                        ((k)) || { st=59; continue; }
                    fi
                    ((STARCH[BATX + 8 * BATY] == -1)) && ((STARCH[BATX + 8 * BATY] = 0))     # 037502
                    ((STARCH[BATX + 8 * BATY] > 999)) && ((STARCH[BATX + 8 * BATY] -= 10))
                    if ((BATX == QUADX && BATY == QUADY)); then
                        ((QUAD[BASEX + 10 * BASEY] = IHDOT))
                        BASEX=0 BASEY=0
                        newcnd
                        skip 1
                        pout 'SPOCK-  "CAPTAIN, I BELIEVE THE STARBASE HAS BEEN DESTROYED."'
                    elif ! ((REMBASE == 1)) && ! fgt ${DAMAGE[9]} 0; then
                        ((ipage)) || page
                        ipage=1
                        skip 1
                        pout 'LT. UHURA-  "CAPTAIN, STARFLEET COMMAND REPORTS THAT'
                        emit 'THE STARBASE IN'; cramlc 1 $BATX $BATY; pout ' HAS BEEN DESTROYED BY'
                        if ((ISATB == 2)); then pout 'THE KLINGON SUPER-COMMANDER."'
                        else pout 'A KLINGON COMMANDER."'
                        fi
                    fi
                    ((GALAXY[BATX + 8 * BATY] -= 10))                            # 040220
                    if ((REMBASE > 1)); then
                        for ((i = 1; ; )); do
                            ((BASEQX[i] == BATX && BASEQY[i] == BATY)) && break
                            ((++i <= REMBASE)) || break
                        done
                        BASEQX[i]=BASEQX[REMBASE] BASEQY[i]=BASEQY[REMBASE]
                    fi
                    ((REMBASE--))
                    ((ISATB == 2)) || { st=59; continue; }
                    BATX=save1 BATY=save2 ISATB=0
                    break ;;
                59) BATX=0 BATY=0; break ;;                                     # 037466
                6)  fadd $DATE 0x3f8e2eb2; FUTURE[6]=F                          # 040444: the Super-commander moves
                    ((IENTESC + istract > 0)) && break
                    ((ISATB != 1 && (ISCATE != 1 || JUSTIN == 1))) && scom ipage
                    break ;;
                7)  FUTURE[7]=F_HUGE; ISATB=2; st=50 ;;                         # 040556
                0)  ((NSCREM)) || return                                        # 040576: no event
                    ((ictbeam + istract > 0)) && return
                    ((CONDIT == IHDOCKD || ISATB == 1 || ISCATE == 1)) && return
                    if ((!IENTESC)); then
                        if flt $ENERGY 0x461c4000 && ((TORPS < 4)) && flt $SHIELD 0x459c4000; then :
                        elif hipos ${DAMAGE[3]} && (fgt ${DAMAGE[4]} 0 || ((TORPS < 4))); then :
                        elif hipos ${DAMAGE[8]} && (flt $ENERGY 0x463b8000 || hipos ${DAMAGE[3]}) &&
                             (((TORPS < 5)) || hipos ${DAMAGE[4]}); then :
                        else return
                        fi
                    fi
                    istract=1; st=11 ;;                                          # 041074
            esac
        done
    done
}

# ---- the end of a game -------------------------------------------------------------------------------------
finish() { # FINISH WHY (ov7 106144): the game is over
    local -i why=$1 b skf g r1 r2 r3
    ovl2 7
    page
    ALLDONE=1
    skip 3
    emit 'IT IS STARDATE '; cramf $DATE 0 1; pout ' .'
    skip 1
    case $why in
        1)  if ((NROMREM)); then
                emit 'THE REMAINING '; crami $NROMREM 1; pout ' ROMULANS SURRENDER TO STARFLEET COMMAND.'
                skip 1
            fi
            pout 'YOU HAVE SMASHED THE KLINGON INVASION FLEET AND SAVED'
            pout 'THE FEDERATION.'
            GAMEWON=1
            if ((ALIVE)); then
                ffloat $((5 * STARKL + CASUAL + 10 * NPLANKL + NHELP * 45 + BASEKL * 100)); b=F
                ((SHIP == IHF)) && { fadd $b 0x43c80000; b=F; }
                ((SHIP == 0)) && { fadd $b 0x44480000; b=F; }
                fsub $DATE $INDATE
                if ! flt $F 0x41a00000; then
                    fge $b 0x43c80000 || b=0
                    ffloat $SKILL; skf=F; fmul $skf 0x3ecccccd; g=F; fadd $F_ONE $skf; fmul $g $F
                    fadd $F 0x3ecccccd; g=F; fmul $b 0x3d03126f; fadd $g $F; g=F
                    ffloat $((KILLK + KILLC + NSCKILL)); b=F; fsub $DATE $INDATE; fdiv $b $F
                    flt $F $g && why=0
                fi
                if ((why)); then                                              # 115426
                    skip 1
                    pout 'IN FACT, YOU HAVE DONE SO WELL THAT STARFLEET COMMAND'
                    if ((SKILL == 4)); then
                        pout 'PROMOTES YOU TO COMMODORE EMERITUS.'
                        skip 1
                        pout "NOW THAT YOU THINK YOU'RE REALLY GOOD,"
                        pout 'TRY PLAYING THE "EMERITUS" GAME.'
                        pout 'IT WILL SPLATTER YOUR EGO.'
                    elif ((SKILL == 5)); then
                        skip 1
                        pslow 'COMPUTER-   ERROR-ERROR-ERROR-ERROR'
                        skip 1
                        pslow '  YOUR-SKILL-HAS-EXCEEDED-THE-CAPACITY-OF-THIS-PROGRAM'
                        pslow '  THIS-PROGRAM-MUST-SURVIVE'
                        pslow '  THIS-PROGRAM-MUST-SURVIVE'
                        pslow '  THIS-PROGRAM-MUST-SURVIVE'
                        pslow '  THIS-PROGRAM-MUST?- MUST ? - SUR? ? -?  VI'
                        skip 1
                        pout 'NOW YOU CAN RETIRE AND WRITE YOUR OWN STAR TREK GAME.'
                    else
                        emit 'PROMOTES YOU ONE STEP IN RANK, '
                        ((SKILL == 1)) && pout 'FROM "NOVICE" TO "FAIR".'
                        ((SKILL == 2)) && pout 'FROM "FAIR" TO "GOOD".'
                        ((SKILL == 3)) && pout 'FROM "GOOD" TO "EXPERT".'
                        pout 'CONGRATULATIONS!'
                    fi
                    if ((SKILL == 4 || SKILL == 5)); then                        # 116104
                        skip 1
                        emit 'DO YOU WANT YOUR "COMMODORE EMERITUS CITATION" PRINTED?'
                        scan 1
                        ja && ICITE=1
                    fi
                fi
            fi
            skip 1
            pout 'LIVE LONG AND PROSPER.'
            score; return ;;
        2)  pout 'YOUR TIME HAS RUN OUT AND THE FEDERATION HAS'
            pout 'BEEN CONQUERED.'
            skip 1
            pout 'YOUR STARSHIP IS NOW KLINGON PROPERTY, AND YOU ARE PUT'
            pout 'ON TRIAL AS A WAR CRIMINAL.  ON THE BASIS OF YOUR RECORD,'
            if ((REMKL * 3 > INKLING)); then
                pout 'YOU ARE ACQUITTED.'
                skip 1
                pout 'LIVE LONG AND PROSPER.'
            else
                pout 'YOU ARE FOUND GUILTY AND SENTENCED TO DEATH BY SLOW'
                pout 'TORTURE.'
                ALIVE=0
            fi
            score; return ;;
        3)  pout 'YOUR LIFE SUPPORT RESERVES HAVE RUN OUT, AND'
            pout 'YOU DIE OF THIRST, STARVATION AND ASPHYXIATION.'
            skip 1; pout 'YOUR STARSHIP IS A DERELICT IN SPACE.' ;;
        4)  pout 'YOUR ENERGY SUPPLY IS EXHAUSTED.'
            skip 1; pout 'YOUR STARSHIP IS A DERELICT IN SPACE.' ;;
        5)  emit 'THE '; crmshp; pout ' HAS BEEN DESTROYED IN BATTLE.'
            skip 1
            pout 'DULCE ET DECORUM EST PRO PATRIA MORI.' ;;
        6)  pout 'YOU HAVE MADE THREE ATTEMPTS TO CROSS THE NEGATIVE ENERGY'
            pout 'BARRIER WHICH SURROUNDS THE GALAXY.'
            skip 1
            pout 'YOUR NAVIGATION IS ABOMINABLE.'
            score; return ;;
        7)  pout 'YOUR STARSHIP HAS BEEN DESTROYED BY A NOVA.'
            pout 'THAT WAS A GREAT SHOT.' ;;
        8)  emit 'THE '; crmshp; pout ' HAS BEEN FRIED BY A SUPERNOVA.'
            pout '...NOT EVEN CINDERS REMAIN...' ;;
        9)  pout 'YOU HAVE BEEN CAPTURED BY THE KLINGONS.  IF YOU STILL'
            pout 'HAD A STARBASE TO BE RETURNED TO, YOU WOULD HAVE BEEN'
            pout 'REPATRIATED AND GIVEN ANOTHER CHANCE.  SINCE YOU HAVE'
            pout 'NO STARBASES, YOU WILL BE MERCILESSLY TORTURED TO DEATH.' ;;
        10) pout 'YOUR STARSHIP IS NOW AN EXPANDING CLOUD OF SUBATOMIC PARTICLES.' ;;
        11) pout 'STARBASE WAS UNABLE TO RE-MATERIALIZE YOUR STARSHIP.'
            pout 'SIC TRANSIT GLORIA MUNDI.' ;;
        12) emit 'THE '; crmshp; pout ' HAS BEEN CREMATED BY ITS OWN PHASERS.' ;;
        13|14|18)
            case $why in
                13) pout 'YOU AND YOUR LANDING PARTY HAVE BEEN'
                    pout 'CONVERTED TO ENERGY,DISSIPATING THROUGH SPACE.' ;;
                14) pout 'YOU ARE LEFT WITH YOUR LANDING PARTY ON'
                    pout 'A WILD JUNGLE PLANET INHABITED BY PRIMITIVE CANNIBALS.'
                    skip 1
                    pout 'THEY ARE VERY FOND OF "CAPTAIN KIRK" SOUP.' ;;
                18) pout 'SHUTTLE CRAFT GALILEO IS ALSO CAUGHT,'
                    pout 'AND BREAKS UP UNDER THE STRAIN.'
                    skip 1
                    pout 'YOUR DEBRIS IS SCATTERED FOR MILLIONS OF MILES. ' ;;
            esac
            skip 1                                                            # 117264
            pout 'WITHOUT YOUR LEADERSHIP, THE '; crmshp; pout ' IS DESTROYED.' ;;
        15) pout 'YOU AND YOUR MINING PARTY PERISH.'
            pout 'THAT WAS A GREAT SHOT.' ;;
        16|17)
            ((why == 17)) && pout 'GALILEO IS INSTANTLY ANNIHILATED BY THE SUPERNOVA.'
            pout 'YOU AND YOUR MINING PARTY ARE ATOMIZED.'
            skip 1
            emit 'MR. SPOCK TAKES COMMAND OF THE '; crmshp; pout ' AND'
            pout 'JOINS THE ROMULANS, REIGNING TERROR ON THE FEDERATION.' ;;
        19) pout 'THE MUTANTS ATTACK AND KILL SPOCK.'
            pout 'YOUR SHIP IS CAPTURED BY KLINGONS, AND'
            pout 'YOUR CREW IS PUT ON DISPLAY IN A KLINGON ZOO.' ;;
        20) pout 'TRIBBLES CONSUME ALL REMAINING'
            pout 'WATER, FOOD AND OXYGEN ON YOUR SHIP.'
            pout 'YOU DIE OF THIRST, STARVATION AND ASPHYXIATION.'
            skip 1; pout 'YOUR STARSHIP IS A DERELICT IN SPACE.' ;;
        21) pout 'YOUR SHIP IS DRAWN TO THE CENTER OF THE BLACK HOLE.'
            pout 'YOU ARE CRUSHED INTO EXTREMELY DENSE MATTER.' ;;
    esac
    skip 1                                                                    # 117662: the ship is lost
    if ((SHIP == IHF)); then SHIP=0; fi
    if ((SHIP == IHE)); then SHIP=IHF; fi
    ALIVE=0
    if ((REMKL == 0)); then
        pout 'SINCE YOU TOOK THE LAST KLINGON WITH YOU, YOU ARE A'
        pout "MARTYR AND A HERO.  SOMEDAY MAYBE THEY'LL ERECT A"
        pout 'STATUE IN YOUR MEMORY.  REST IN PEACE, AND TRY NOT'
        pout 'TO THINK ABOUT PIGEONS.'
        GAMEWON=1 ALIVE=0
        score; return
    fi
    fdiv $REMRES $INRESOR; r1=F
    ffloat $REMCOM; fadd $F $F; g=F; ffloat $REMKL; fadd $g $F; r2=F
    ffloat $INCOM; fadd $F $F; g=F; ffloat $INKLING; fadd $g $F; fdiv $r2 $F; r2=F
    fdiv $r1 $r2; r3=F
    rnd; fmul $F 0x40000000; fadd $F $F_ONE
    if flt $r3 $F; then
        pout 'THE FEDERATION WILL BE DESTROYED.'
    else
        pout 'AS A RESULT OF YOUR ACTIONS, A TREATY WITH THE KLINGON'
        pout 'EMPIRE HAS BEEN SIGNED.  THE TERMS OF THE TREATY ARE'
        rnd; fadd $F 0x41400000
        if flt $r3 $F; then pout 'HIGHLY UNFAVORABLE TO THE FEDERATION.'
        else
            pout 'FAVORABLE TO THE FEDERATION.'
            skip 1
            pout 'CONGRATULATIONS.'
        fi
    fi
    score
}

score() { # SCORE (ov7 120342)
    local -i t ithperd iwon=0 klship=0 idied=0 s
    ovl2 7
    ISKILL=SKILL
    fsub $DATE $INDATE; t=F
    if fcmp $t 0; ((C == 0 || REMKL != 0)); then famax1 $t 0x41a00000; t=F; fi
    ffloat $((KILLK + KILLC + NSCKILL)); fdiv $F $t; PERDATE=F
    fmul $PERDATE 0x44fa0000; fadd $F 0x40000000; fifix $F; ithperd=I
    if ((GAMEWON)); then ffloat $SKILL; fmul $F 0x43c80000; fifix $F; iwon=I; fi
    ((SHIP == IHE)) && klship=0
    ((SHIP == IHF)) && klship=1
    ((SHIP == 0)) && klship=2
    ((ALIVE)) || idied=200
    ((GAMEWON)) || NROMREM=0
    ((s = 10 * KILLK + KILLC * 50 + ithperd + iwon - idied - BASEKL * 100 - klship * 100 - NHELP * 45 - 5 * STARKL
      - CASUAL + 20 * NROMKL + NSCKILL * 200 - 10 * NPLANKL + NROMREM, ISCORE = ((s & 0xffff) ^ 0x8000) - 0x8000))
    skip 2
    pout 'YOUR SCORE--'
    skip 1
    if ((NROMKL)); then crami $NROMKL 6; emit ' ROMULANS DESTROYED                '; crami $((20 * NROMKL)) 10; pout ''; fi
    if ((NROMREM)); then crami $NROMREM 6; emit ' ROMULANS CAPTURED                 '; crami $NROMREM 10; pout ''; fi
    if ((KILLK)); then crami $KILLK 6; emit ' ORDINARY KLINGONS DESTROYED       '; crami $((10 * KILLK)) 10; pout ''; fi
    if ((KILLC)); then crami $KILLC 6; emit ' KLINGON COMMANDERS DESTROYED      '; crami $((KILLC * 50)) 10; pout ''; fi
    if ((NSCKILL)); then crami $NSCKILL 6; emit ' SUPER-COMMANDER DESTROYED         '; crami 200 10; pout ''; fi
    if ((ithperd)); then cramf $PERDATE 6 2; emit ' KLINGONS PER STARDATE             '; crami $ithperd 10; pout ''; fi
    if ((STARKL)); then crami $STARKL 6; emit ' STARS DESTROYED BY YOUR ACTION    '; crami $((STARKL * -5)) 10; pout ''; fi
    if ((NPLANKL)); then crami $NPLANKL 6; emit ' PLANETS DESTROYED BY YOUR ACTION  '; crami $((NPLANKL * -10)) 10; pout ''; fi
    if ((BASEKL)); then crami $BASEKL 6; emit ' BASES DESTROYED BY YOUR ACTION    '; crami $((BASEKL * -100)) 10; pout ''; fi
    if ((NHELP)); then crami $NHELP 6; emit ' CALLS FOR HELP FROM STARBASE      '; crami $((NHELP * -45)) 10; pout ''; fi
    if ((CASUAL)); then crami $CASUAL 6; emit ' CASUALTIES INCURRED               '; crami $((-CASUAL)) 10; pout ''; fi
    if ((klship)); then crami $klship 6; emit ' SHIP(S) LOST OR DESTROYED         '; crami $((klship * -100)) 10; pout ''; fi
    ((ALIVE)) || pout 'PENALTY FOR GETTING YOURSELF KILLED            -200'
    if ((GAMEWON)); then
        emit 'BONUS FOR WINNING '
        ((SKILL == 1)) && emit 'NOVICE GAME  '
        ((SKILL == 2)) && emit 'FAIR GAME    '
        ((SKILL == 3)) && emit 'GOOD GAME    '
        ((SKILL == 4)) && emit 'EXPERT GAME  '
        ((SKILL == 5)) && emit 'EMERITUS GAME'
        emit '          '; crami $iwon 10; pout ''
    fi
    pout ''
    emit 'TOTAL SCORE                              '; crami $ISCORE 10; pout ''
}

# ---- reports, the computer ---------------------------------------------------------------------------------
emit_bytes() { # the 8 bytes $1 (hex), the 0s left out, as OUT(X, 8) types them
    local s='' i
    for ((i = 0; i < 16; i += 2)); do [[ ${1:i:2} == 00 ]] || s+=${CHR[16#${1:i:2}]}; done
    emit "$s"
}

report() { # REPORT K (ov9 111350): the state of the game (K 1: with the password)
    local -i n x
    ovl2 9
    scan 1
    skip 1
    emit 'YOU ARE NOW PLAYING A '
    case $LENGTH in 2|3) emit 'MEDIUM ' ;; 4) emit 'LONG ' ;; *) emit 'SHORT ' ;; esac
    case $SKILL in 2) emit 'FAIR ' ;; 3) emit 'GOOD ' ;; 4) emit 'EXPERT ' ;; 5) emit 'EMERITUS ' ;; *) emit 'NOVICE ' ;; esac
    pout 'GAME.'
    if (($1)); then emit 'YOUR SECRET PASSWORD IS '; emit_bytes $PASSWD; pout ''; fi
    crami $((KILLK + KILLC + NSCKILL)) 0; emit ' OF '; crami $INKLING 0
    emit ' KLINGONS HAVE BEEN KILLED, INCLUDING '; crami $KILLC 0; pout ' COMMANDERS.'
    if ((SKILL > 2)); then
        emit 'THE SUPER-COMMANDER HAS '; ((NSCREM == 1)) && emit 'NOT '; pout 'BEEN DESTROYED.'
    fi
    if ((REMBASE != INBASE)); then crami $((INBASE - REMBASE)) 0; emit ' BASES DESTROYED, '; fi
    crami $REMBASE 0
    ((REMBASE != INBASE)) && emit ' REMAINING '
    pout ' BASES.'
    if flt ${FUTURE[5]} $F_HUGE; then
        emit 'STARBASE IN '; cramlc 1 $BATX $BATY; pout ' IS CURRENTLY UNDER ATTACK.'
        emit 'IT CAN HOLD OUT UNTIL STARDATE '; cramf ${FUTURE[5]} 0 1; pout '.'
    fi
    if ((ISATB == 1)); then
        emit 'STARBASE IN '; cramlc 1 $ISX $ISY; pout ' IS UNDER SUPER-COMMANDER ATTACK.'
        emit 'IT CAN HOLD OUT UNTIL STARDATE '; cramf ${FUTURE[7]} 0 1; pout '.'
    fi
    if ((CASUAL)); then crami $CASUAL 0; pout ' CASUALTIES SUFFERED SO FAR.'; fi
    if ((NHELP)); then emit 'THERE WERE '; crami $NHELP 0; pout ' CALLS FOR HELP.'; fi
    if ((ICRYSTL)); then
        if ! fgt $CRYPROB 0x3e4ccccd; then pout 'DILITHIUM CRYSTALS ABOARD SHIP...NOT YET USED.'
        else
            n=0 x=0x3e4ccccd
            while fgt $CRYPROB $x; do fadd $x $x; x=F; ((n++)); done
            emit 'DILITHIUM CRYSTALS HAVE BEEN USED '; crami $n 2; pout ' TIMES.'
        fi
    fi
    skip 1
}

rint_half() { # I = IDINT(DBLE(0.5) + X): X + 0.5, exactly, its fraction dropped
    local -i x=$1 e m t v
    (( e = x >> 23 & 0xff, m = (x & 0x7fffff) | 0x800000 ))
    if ((!e)); then I=0; return; fi
    (( t = 152 - e - 1 ))                            # 2X = m / 2^t
    if ((t < 0)); then (( v = m << -t )); ((x >> 31)) && ((v = -v)); I=$(((v + 1) / 2)); return; fi
    if ((t > 40)); then I=0; return; fi
    ((x >> 31)) && ((m = -m))
    I=$(((m + (1 << t)) / (1 << (t + 1))))
}

eta() { # ETA (ov9 114302): the computer's travel times
    local -i asked=0 iwarp=0 a1 a2 a3 qx qy sx sy dx dy ttime twarp power t st d
    ovl2 9
    if ((DAMAGE[11] >> 16)); then pout 'COMPUTER DAMAGED, USE A POCKET CALCULATOR'; return; fi
    scan
    if ((KEY != IHREAL)); then
        asked=1
        scan 1
        emit 'DESTINATION QUADRANT AND/OR SECTOR- '
        scan
        ((KEY == IHREAL)) || { pout 'BEG YOUR PARDON, CAPTAIN?'; return; }
    fi
    a1=AITEM                                                               # 116032
    scan; ((KEY == IHREAL)) || { pout 'BEG YOUR PARDON, CAPTAIN?'; return; }
    a2=AITEM
    scan
    if ((KEY == IHREAL)); then
        a3=AITEM
        scan; ((KEY == IHREAL)) || { pout 'BEG YOUR PARDON, CAPTAIN?'; return; }
        fadd $a2 0x40000000; fifix $F; qy=I
        fadd $a1 0x40000000; fifix $F; qx=I
        rint_half $AITEM; sy=I
        fadd $a3 0x40000000; fifix $F; sx=I
    else                                                                   # 116312
        fadd $a2 0x40000000; fifix $F; sy=I
        fadd $a1 0x40000000; fifix $F; sx=I
        qy=QUADY qx=QUADX
    fi
    if ((qy > 8 || qy < 1 || qx < 1 || qx > 8 || sy > 10 || sy < 1 || sx < 1 || sx > 10)); then
        pout 'BEG YOUR PARDON, CAPTAIN?'; return
    fi
    ffloat $((qx - QUADX)); t=F; ffloat $((sx - SECTX)); fmul $F 0x3ecccccd; fadd $t $F; fmul $F $F; dx=F
    ffloat $((qy - QUADY)); t=F; ffloat $((sy - SECTY)); fmul $F 0x3ecccccd; fadd $t $F; fmul $F $F; fadd $dx $F
    fsqrt $F; DIST=F
    ((asked)) && pout 'ANSWER "NO" IF YOU DON'"'"'T KNOW THE VALUE:'
    st=1
    while :; do
        case $st in
            1)  scan 1                                                         # 116656
                emit 'TIME OR ARRIVAL DATE- '
                scan
                if ((KEY == IHREAL)); then
                    ttime=AITEM
                    fgt $ttime $DATE && { fsub $ttime $DATE; ttime=F; }
                    fle $ttime 0x2fdbe6ff && { st=9; continue; }
                    fmul $DIST 0x42200000; fdiv $F $ttime; fsqrt $F; fmul $F 0x42200000; fifix $F
                    ffloat $((I + 1)); fdiv $F 0x42200000; twarp=F
                    fgt $twarp 0x42200000 && { st=9; continue; }
                    flt $twarp $F_ONE && twarp=F_ONE
                    st=4
                else
                    scan 1                                                     # 117144
                    emit 'WARP FACTOR- '
                    scan
                    if ((KEY == IHREAL)); then st=3; else pout 'CAPTAIN, CERTAINLY YOU CAN GIVE ME ONE OF THESE.'; fi
                fi ;;
            3)  iwarp=-1 twarp=AITEM                                            # 117234
                if flt $twarp $F_ONE || fgt $twarp 0x42200000; then pout 'BEG YOUR PARDON, CAPTAIN?'; return; fi
                st=4 ;;
            4)  scan 1                                                         # 117326
                fmul $DIST 0x42200000; t=F; fmul $twarp $twarp; fdiv $t $F; ttime=F
                fmul $DIST $twarp; fmul $F $twarp; fmul $F $twarp; t=F; ffloat $((SHLDUP + 1)); fmul $t $F; power=F
                if ! flt $power $ENERGY; then
                    pout 'INSUFFICIENT ENERGY, SIR.'
                    ffloat 2; fmul $F $ENERGY
                    if ((SHLDUP == 0)) || fgt $power $F; then
                        ((iwarp)) && { st=7; continue; }
                        return
                    fi
                    pout 'BUT IF YOU LOWER THE SHIELDS,'
                    fdiv $power 0x41000000; power=F
                fi
                emit 'REMAINING ENERGY WILL BE- '; fsub $ENERGY $power; cramf $F 0 2; pout ''
                t=1
                if ((!iwarp)); then
                    emit 'MINIMUM WARP NEEDED- '; cramf $twarp 0 1
                    fcmp $twarp $F_ONE; ((C)) && t=0
                    ((t)) && pout ''
                fi
                if ((t)); then emit "AND WE'LL ARRIVE AT STARDATE- "; fadd $DATE $ttime; cramf $F 0 1; fi
                pout ''
                fge $REMTIME $ttime || pout 'UNFORTUNATELY, THE FEDERATION WILL BE DESTROYED BY THEN.'
                fgt $twarp 0x41c00000 && pout "YOU'LL BE TAKING RISKS AT THAT SPEED, CAPTAIN."
                fadd $DATE $ttime; t=F
                d=0
                ((ISATB == 1 && ISY == qy && ISX == qx)) && flt ${FUTURE[7]} $t && d=1
                flt ${FUTURE[5]} $t && ((BATY == qy && BATX == qx)) && d=1
                ((d)) && pout 'THE STARBASE THERE WILL BE DESTROYED BY THEN.'
                st=7 ;;
            7)  emit 'NEW WARP FACTOR TO TRY- '                                 # 120206
                scan
                ((KEY == IHREAL)) && { st=3; continue; }
                scan 1
                skip 1
                return ;;
            9)  pout "WE'LL NEVER MAKE IT, SIR."; scan 1; return ;;              # 120342
        esac
    done
}

# ---- help, abandon ship, self-destruct ---------------------------------------------------------------------
help_() { # HELP (ov3 67022): a call to a starbase
    local -i i k d p x y att
    ovl 3
    IFINSH=0
    scan 1
    if ((CONDIT == IHDOCKD)); then pout 'LT. UHURA-  "BUT CAPTAIN, WE'"'"'RE ALREADY DOCKED."'; return; fi
    if fcmp ${DAMAGE[9]} 0; ((C)); then pout 'SUBSPACE RADIO DAMAGED.'; return; fi
    if ((REMBASE == 0)); then pout 'LT. UHURA-  "CAPTAIN, I'"'"'M NOT GETTING ANY RESPONSE FROM STARBASE."'; return; fi
    if ((LANDED == 1)); then emit 'YOU MUST BE ABOARD THE '; crmshp; pout '.'; return; fi
    if ((ISCRAFT == 0)); then pout 'YOU MAY NOT LEAVE SHUTTLE CRAFT ON PLANET.'; return; fi
    ((NHELP++))
    if ((BASEX)); then
        ffloat $(((BASEX - SECTX) * (BASEX - SECTX) + (BASEY - SECTY) * (BASEY - SECTY))); fsqrt $F; DIST=F
    else
        DIST=F_HUGE
        for ((i = 1; ; )); do
            ffloat $(((BASEQX[i] - QUADX) * (BASEQX[i] - QUADX) + (BASEQY[i] - QUADY) * (BASEQY[i] - QUADY)))
            fsqrt $F; fmul $F 0x42200000
            fgt $F $DIST || { DIST=F; HB_BASE=i; }
            ((++i <= REMBASE)) || break
        done
        QUADX=BASEQX[HB_BASE] QUADY=BASEQY[HB_BASE]
        SHUTUP=F_ONE
        newqad
        SHUTUP=0
    fi
    ((QUAD[SECTX + 10 * SECTY] = IHDOT))                                               # 070676
    emit 'STARBASE IN'; cramlc 1 $QUADX $QUADY; emit ' RESPONDS--'; crmshp; pout ' DEMATERIALIZES.'
    fpow 0x407ae148 $DIST; fsub $F_ONE $F; fpow $F 0x3faaaaab; p=F
    for ((att = 1; att <= 3; att++)); do
        ((att == 1)) && emit '1ST '
        ((att == 2)) && emit '2ND '
        ((att == 3)) && emit '3RD '
        emit 'ATTEMPT TO RE-MATERIALIZE '; crmshp; pslown ' . . . . . '
        rnd
        if fgt $F $p; then
            for ((k = 1; k <= 5; k++)); do
                rnd; fmul $F 0x41400000; fifix $F; ((x = I + BASEX - 1))
                ((x == 0 || x == 11)) && continue
                rnd; fmul $F 0x41400000; fifix $F; ((y = I + BASEY - 1))
                ((y == 0 || y == 11)) && continue
                if ((QUAD[x + 10 * y] == IHDOT)); then
                    pout 'SUCCEEDS.'
                    SECTX=x SECTY=y
                    ((QUAD[x + 10 * y] = SHIP))
                    dock
                    skip 1
                    pout 'LT. UHURA-  "CAPTAIN, WE MADE IT!"'
                    return
                fi
            done
        fi
        pout 'FAILS.'
    done
    IFINSH=11
}
declare -i HB_BASE=0   # HELP's nearest base (L70002): a static, as the FORTRAN's

abandn() { # ABANDN (ov3 64006): abandon ship
    local -i i x
    ovl 3
    IFINSH=0
    scan 1
    if ((CONDIT == IHDOCKD)); then
        if ((SHIP != IHE)); then pout 'YOU CANNOT ABANDON YE FAERIE QUEENE.'; return; fi
    else
        if ((DAMAGE[10] >> 31)); then
            if ((DAMAGE[10] == 0xc0800000)); then pout 'YE FAERIE QUEENE HAS NO SHUTTLE CRAFT.'
            else pout "SHUTTLE CRAFT NOW SERVING BIG MAC'S."
            fi
            return
        fi
        if ((DAMAGE[10] >> 16)); then pout 'SHUTTLE CRAFT DAMAGED.'; return; fi
        if ! ((LANDED != 1 && ICRAFT != 1)); then pout 'YOU MUST BE ABOARD THE ENTERPRISE.'; return; fi
        if ((ISCRAFT != 1)); then pout 'SHUTTLE CRAFT NOT CURRENTLY AVAILABLE.'; return; fi
        skip 1
        pslow '***ABANDON SHIP!  ABANDON SHIP!'
        pslow '***ALL HANDS ABANDON SHIP!'
        skip 1
        pout 'CAPTAIN AND CREW ESCAPE IN SHUTTLE CRAFT.'
        pout "REMAINDER OF SHIP'S COMPLEMENT BEAM DOWN"
        pout 'TO NEAREST HABITABLE PLANET.'
        if ((REMBASE == 0)); then IFINSH=9; return; fi
        skip 1
        ICRYSTL=0
        pout 'YOU ARE CAPTURED BY KLINGONS AND RELEASED TO'
        pout 'THE FEDERATION IN A PRISONER-OF-WAR EXCHANGE.'
        rnd; i=F; ffloat $REMBASE; fmul $i $F; i=F; ffloat 1; fadd $i $F; fifix $F
        QUADX=BASEQX[I] QUADY=BASEQY[I]
        while :; do                                                             # 066224
            SECTX=5 SECTY=5
            newqad
            ((QUAD[SECTX + 10 * SECTY] = IHDOT))
            for ((i = 1; i <= 3; i++)); do
                rnd; fmul $F 0x41400000; fsub $F $F_ONE; x=F; ffloat $BASEX; fadd $x $F; fifix $F; SECTX=I
                ((SECTX < 1 || SECTX > 10)) && continue
                rnd; fmul $F 0x41400000; fsub $F $F_ONE; x=F; ffloat $BASEY; fadd $x $F; fifix $F; SECTY=I
                ((SECTY < 1 || SECTY > 10)) && continue
                ((QUAD[SECTX + 10 * SECTY] == IHDOT)) && break 2
            done
        done
    fi
    SHIP=IHF                                                                      # 066512
    ((QUAD[SECTX + 10 * SECTY] = IHF))
    pout 'STARFLEET PUTS YOU IN COMMAND OF ANOTHER SHIP,'
    pout 'THE FAERIE QUEENE, WHICH IS ANTIQUATED BUT'
    pout 'STILL USEABLE.'
    ((ICRYSTL)) && pout 'THE DILITHIUM CRYSTALS HAVE BEEN MOVED'
    IMINE=0 ISCATE=0 CONDIT=IHDOCKD
    for ((i = 1; ; )); do DAMAGE[i]=0; ((++i <= NDEVICE)) || break; done
    DAMAGE[10]=0xc0800000
    ENERGY=0x463b8000 INENRG=0x463b8000 INSHLD=0x459c4000 SHIELD=0x459c4000 INTORPS=6 TORPS=6
    INLSR=0x41400000 LSUPRES=0x41400000 SHLDUP=0 WARPFAC=0x41a00000 WFACSQ=0x42c80000
}

dstrct() { # DSTRCT K (ov5 103302): the self-destruct (K 1: at once)
    local -i i w x y
    ovl 5
    if (($1 != 1)); then
        scan 1
        if fcmp ${DAMAGE[11]} 0; ((C)); then pout 'COMPUTER DAMAGED; CANNOT EXECUTE DESTRUCT SEQUENCE.'; return; fi
        skip 1
        pslow '---WORKING---'
        pout 'SELF-DESTRUCT-SEQUENCE-ACTIVATED'
        pslow '   10'
        pslow '       9'
        pslow '          8'
        pslow '             7'
        pslow '                6'
        pout 'ENTER-CORRECT-PASSWORD-TO-CONTINUE-'
        pout 'SELF-DESTRUCT-SEQUENCE-OTHERWISE-'
        pout 'SELF-DESTRUCT-SEQUENCE-WILL-BE-ABORTED'
        scan
        [[ $ITEM == 0000000000000000 ]] && ITEM=00000000000000ff     # (CROP's 255 before its mask)
        scan 1
        if [[ $ITEM != "$PASSWD" ]]; then
            pslow 'PASSWORD-REJECTED;'
            pout 'CONTINUITY-EFFECTED'
            skip 1
            return
        fi
        pslow 'PASSWORD-ACCEPTED'
        pslow '          5'
        pslow '             4'
        pslow '                3'
        pslow '                   2'
        pslow '                      1'
        rnd; flt $F 0x3e4ccccd && pslow 'GOODBYE-CRUEL-WORLD'
        skip 2
    fi
    stars                                                                         # 105322
    ((SHIP == IHE)) && pslown '***'
    pslown '********* ENTROPY OF '; crmshp; pslow ' MAXIMIZED *********'
    stars
    skip 1
    if ((NENHERE)); then
        fmul $ENERGY 0x42c80000; w=F
        for ((i = 1; ; )); do
            fmul ${KPOWER[i]} ${KDIST[i]}
            if ! fgt $F $w; then x=KX[i] y=KY[i]; deadkl $x $y ${QUAD[x + 10 * y]}; fi
            ((++i <= NENHERE)) || break
        done
    fi
    finish 10
}

dmpcom() { # DMPCOM (ov6 120702): the DEBUG command - a word of the COMMON (a word outside it reads as 0)
    local -i real n a
    ovl2 6
    ((NOPLAQ)) || pout 'HA..HA..NO PLAQUE FOR YOU!'
    NOPLAQ=-1
    while :; do
        scan
        ((KEY == IHALPHA)) && break
        emit 'REAL OR INTEGER'; scan 1
    done
    real=0; [[ ${ITEM:0:2} == 52 ]] && real=1
    while :; do
        scan
        ((KEY == IHREAL)) && break
        emit 'VARIABLE NUMBER'; scan 1
    done
    fadd $AITEM 0x3ecccccd; fifix $F; n=I
    emit 'VARIABLE NUMBER '; crami $n 0; emit ' EQUALS '
    common_save
    ((a = (8#3326 + 2 * (n - 1)) & 0xffff))                     # DATE(N): the word at DATE + 2(N - 1)
    ((n = a >= 8#2412 && a < 8#6704 ? (a - 8#2412) >> 1 : 2000))
    if ((!real)); then crami $(((CW[n] ^ 0x8000) - 0x8000)) 0; fi
    if ((real)); then cramf $((CW[n] << 16 | CW[n + 1])) 0 2; fi
    pout ''
    scan 1
}

# ---- FREEZE (ov9 120616), THAW (121062) and the plaque (120454) --------------------------------------------
# The game is saved as the original saves it: the COMMON's words in 5 blocks, a file the original's THAW reads.
# The name is asked for after 'FILE NAME:' - DK:NAME.EXT, the extension TRK if none given; the file is NAME.EXT in
# the current directory.
frozen_file() { # FF: the file the line $1 names (1: none)
    local s=${1// /}
    [[ $s =~ ^((DK|SY)[0-7]?:)?([A-Z0-9$]{1,6})(\.([A-Z0-9$]{0,3}))?$ ]] || return 1
    FF=${BASH_REMATCH[3]}.${BASH_REMATCH[5]:-TRK}
    [[ -n ${BASH_REMATCH[4]} && -z ${BASH_REMATCH[5]} ]] && FF=${BASH_REMATCH[3]}.
    return 0
}

freeze() {
    local buf=$SC_BUF i s
    emit 'FILE NAME:'
    getlin; s=$SC_BUF; SC_BUF=$buf
    if frozen_file "$s"; then
        common_save
        s=''
        for ((i = 0; i < 1280; i++)); do printf -v s '%s\\x%02x\\x%02x' "$s" $((CW[i] & 255)) $((CW[i] >> 8 & 255)); done
        if printf "$s" 2>/dev/null >"$FF"; then pout 'WARNING--FROZEN GAMES PRODUCE NO PLAQUES!'; return; fi
    fi
    pout 'SORRY, COULDNT MANAGE IT'
}

thaw() {
    local buf=$SC_BUF s c
    local -i n=0 b
    emit 'FILE NAME:'
    getlin; s=$SC_BUF; SC_BUF=$buf
    if frozen_file "$s" && [[ -f $FF && -r $FF ]]; then
        CW=()
        while ((n < 2234)) && LC_ALL=C IFS= read -r -d '' -n 1 c; do
            if [[ -z $c ]]; then b=0; else LC_ALL=C printf -v b '%d' "'$c"; ((b < 0 && (b += 256))); fi
            ((CW[n >> 1] |= b << 8 * (n & 1), n++))
        done <"$FF"
        if ((n > 0)); then
            for ((b = n >> 1; b < 1117; b++)); do CW[b]=0; done
            common_load
            report 1
            return
        fi
    fi
    PASSWD=2020${PASSWD:4}                                                        # (IHBLANK: none)
}

dmpsav() { # the "Commodore Emeritus citation": the score, the Klingons killed per stardate and the skill put at
    # 510-516, then .CHAIN to DK:PLAQUE.SAV - SST ends there (that program: PLAQUE below)
    if ((NOPLAQ & 255)); then pout 'SORRY--NO PLAQUE FROM FROZEN GAME!'; return; fi
    plaque $ISCORE $PERDATE $ISKILL
    the_end
}

# ---- PLAQUE.SAV: the citation ------------------------------------------------------------------------------
# The program SST chains to is not kept with SST.SAV. This is PLAQUE of the game's RSX-11 build on the DECUS
# RSX SIG tape of spring 1978 ([311,274]PLAQUE.FTN - sst/tools/fetch.sh gets it), a subroutine there that is
# given the same three values in the same order (COMMON /PLAQ/ ISCORE, PERDATE, ISKILL). It asks for the
# captain's name and prints the citation on the line printer, LP: - here the file PLAQUE.TXT in the current
# directory, or the file $SST_LP names. Its numbers are SST's CRAMI and CRAMF (that PLAQUE's CRAMF rounds).
PLQ_PIC=(
'                                                                EEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEE'
'                                      EEE                      E  : :                                         :  E'
'                                    EE   EEE                   E  : :                   NCC-1701              :  E'
'                    EEEEEEEEEEEEEEEE        EEEEEEEEEEEEEEE    E  : :                                         : E'
'                     E                                     E    EEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEE'
'                      EEEEEEEEE               EEEEEEEEEEEEE                 E  E '
'                               EEEEEEE   EEEEE    E          E              E  E '
'                                      EEE           E          E            E  E '
'                                                       E         E          E  E '
'                                                         EEEEEEEEEEEEE      E  E '
'                                                      EEE :           EEEEEEE  EEEEEEEE'
'                                                    :E    :                 EEEE       E'
'                                                   .-E   -:-----                       E'
'                                                    :E    :                            E'
'                                                      EE  :                    EEEEEEEE'
'                                                       EEEEEEEEEEEEEEEEEEEEEEE   '
)

plaque() { # PLAQUE SCORE PERDATE SKILL
    local lp=${SST_LP:-PLAQUE.TXT} name day
    local -i n
    emit 'ENTER NAME (UP TO 30 CHARACTERS:        '                     # (sic)
    readline
    name=${LINE:0:30}
    ((n = 65 - ${#LINE} / 2, n < 1 && (n = 1)))         # the blanks before it (a DO loop: once at least)
    printf -v day '%(%d-%b-%y)T' -1
    if TEST=1 plaque_page "$name" $n "${day^^}" "$@" 2>/dev/null >"$lp"; then
        pout "THE CITATION IS ON THE LINE PRINTER: $lp"
    else
        pout "?CANNOT PRINT THE CITATION ON $lp"
    fi
}

plaque_page() { # the page for NAME, the blanks before it, the date, SCORE PERDATE SKILL (TEST=1: no pacing)
    local pad
    printf '\n\n\n\n\n'                                                     # a new page ('1'), SKIP(4)
    printf '%s\n' "${PLQ_PIC[@]}"
    printf '\n\n\n%s\n\n\n\n\n' '                                                       U. S. S. ENTERPRISE'
    printf '%s\n\n' '                                  FOR DEMONSTRATING OUTSTANDING ABILITY AS A STARSHIP CAPTAIN'
    printf '%s\n\n' '                                                STARFLEET COMMAND BESTOWS TO YOU '
    printf '%*s%s\n\n' $2 '' "$1"
    printf '%s\n\n' '                                                           THE RANK OF '
    printf '%s\n\n' '                                                       "COMMODORE EMERITUS"'
    printf -v pad '%58s' ''
    case $6 in 4) pad+=' EXPERT ' ;; 5) pad+='EMERITUS ' ;; esac
    printf '%sLEVEL\n\n' "$pad"
    printf '%54sTHIS DAY OF %s\n\n' '' "$3"
    printf '%56sYOUR SCORE:  ' ''; crami $4 0; printf '\n\n'
    printf '%52sKLINGONS PER STARDATE:  ' ''; cramf $5 0 2; printf '\n'
}

# ---- the planets -------------------------------------------------------------------------------------------
# PLANET K (ov5 64006): 1 PLANETS, 2 ORBIT, 3 TRANSPORT, 4 MINE, 5 CRYSTALS, 6 SENSORS, 7 SHUTTLE, 8 DEATHRAY.
# Its parts end by asking whether the time a thing takes is wise (asktime: 075360, ask: 075516) and by letting the
# time pass (pass: 075652), each going on at the place set in nxt (L74330, an assigned GOTO).
planet() {
    local -i i j x y cls cry any r n t old
    local st nxt
    ovl 5
    case $1 in
        1) st=planets ;; 2) st=orbit ;; 3) st=transport ;; 4) st=mine ;; 5) st=crystals ;; 6) st=sensors ;;
        7) st=shuttle ;; *) st=deathray ;;
    esac
    while :; do
        case $st in
            end)    scan 1; return ;;                                                       # 075600
            asktime) fmul $REMTIME 0x404ccccd                                           # 075360
                if ! fge $TIME $F; then st=$nxt; continue; fi
                pout 'FIRST OFFICER SPOCK-  "CAPTAIN, I COMPUTE THAT SUCH'
                emit '  A MANEUVER WOULD REQUIRE APPROXIMATELY '
                fmul $TIME 0x43c80000; fdiv $F $REMTIME; cramf $F 0 2
                pout ' PCT OF OUR'
                pout '  REMAINING TIME.'
                st=ask ;;
            ask)    scan 1                                                                  # 075516
                emit '  ARE YOU SURE THIS IS WISE?"'
                if ja; then st=$nxt; else st=end; fi ;;
            pass)   IDIDIT=1                                                                # 075652
                fadd $DATE $TIME; t=F
                if fle ${FUTURE[2]} $t && ((REMCOM != 0 && CONDIT != IHDOCKD)); then st=end; continue; fi
                old=FUTURE[1]
                FUTURE[1]=F_HUGE
                fle ${FUTURE[6]} $t || events
                FUTURE[1]=old
                if ((ALLDONE || GALAXY[QUADX + 8 * QUADY] == 1000 || JUSTIN)); then st=end; else st=$nxt; fi ;;

            planets) skip 1                                                                 # 074442
                pout 'SPOCK-  "PLANET REPORT FOLLOWS, CAPTAIN."'
                skip 1
                any=0
                for ((i = 1; ; )); do
                    if ((PLNKNO[i])); then
                        any=1
                        cramlc 1 ${PLNETX[i]} ${PLNETY[i]}
                        emit '   CLASS '
                        ((PLNCLS[i] == 1)) && emit 'M'
                        ((PLNCLS[i] == 2)) && emit 'N'
                        ((PLNCLS[i] == 3)) && emit 'O'
                        emit '   '
                        ((PLNCRY[i])) || emit 'NO '
                        pout 'DILITHIUM CRYSTALS PRESENT.'
                    fi
                    ((++i <= INPLAN)) || break
                done
                ((any == 1)) || pout 'NO INFORMATION AVAILABLE."'
                st=end ;;

            orbit)  skip 1                                                                  # 075036
                IDIDIT=0
                if ((INORBIT)); then pout 'ALREADY IN STANDARD ORBIT.'; st=end; continue; fi
                if ((DAMAGE[7] >> 16 && DAMAGE[6] >> 16)); then
                    pout 'BOTH WARP AND IMPULSE ENGINES DAMAGED.'; st=end; continue
                fi
                if ((!PLANETX)) || (( (x = SECTX - PLANETX) > 1 || x < -1 || (y = SECTY - PLANETY) > 1 || y < -1 )); then
                    crmshp; pout ' NOT ADJACENT TO PLANET.'; st=end; continue
                fi
                rnd; fmul $F 0x3df5c28f; fadd $F 0x3da3d70a; TIME=F
                hipos ${DAMAGE[6]} && { fmul $TIME 0x42200000; TIME=F; }
                pout 'HELMSMAN SULU-  "ENTERING STANDARD ORBIT, SIR.'                       # 075624
                newcnd
                nxt=orbit2 st=pass ;;
            orbit2) emit '  ALTITUDE '                                                      # 076046
                rnd; fmul $F 0x46e10000; fadd $F 0x45af0000; HEIGHT=F
                cramf $HEIGHT 0 2
                pout ' KILOMETERS."'
                INORBIT=1
                st=end ;;

            transport) skip 1                                                               # 076150
                if fcmp ${DAMAGE[12]} 0; ((C)); then
                    pout 'TRANSPORTER DAMAGED.'
                    if fcmp ${DAMAGE[10]} 0; ((C == 0)); then
                        skip 1
                        pout 'SPOCK-  "MAY I SUGGEST THE SHUTTLE CRAFT, SIR."'
                    fi
                    st=end; continue
                fi
                ((INORBIT)) || { st=notorbit; continue; }
                if ((SHLDUP)); then pout 'IMPOSSIBLE TO TRANSPORT THROUGH SHIELDS.'; st=end; continue; fi
                ((PLNKNO[IPLANET] == 1)) || { st=noinfo; continue; }
                if ((LANDED == 1)); then                                                    # 077032: up
                    if ((ISCRAFT != 1)); then pout 'YOU MAY NOT LEAVE SHUTTLE CRAFT ON PLANET.'; st=end; continue; fi
                    pout 'LANDING PARTY ASSEMBLED, READY TO BEAM UP.'
                    skip 1
                    pout 'KIRK WHIPS OUT COMMUNICATOR...'
                    pslow 'BEEP  BEEP  BEEP'
                    skip 1
                    pout '"KIRK TO ENTERPRISE-  LOCK ON COORDINATES...ENERGIZE.'
                    st=beam; continue
                fi
                if ((PLNCRY[IPLANET] != 1)); then
                    pout 'SPOCK-  "CAPTAIN, I FAIL TO SEE THE LOGIC IN'
                    pout '  EXPLORING A PLANET WITH NO DILITHIUM CRYSTALS."'
                    nxt=down st=ask; continue
                fi
                st=down ;;
            notorbit) crmshp; pout ' NOT IN STANDARD ORBIT.'; st=end ;;                      # 076270
            noinfo) pout 'SPOCK-  "CAPTAIN, WE HAVE NO INFORMATION ON THIS PLANET'              # 076360
                pout '  AND STARFLEET REGULATIONS CLEARLY STATE THAT IN THIS SITUATION'
                pout '  YOU MAY NOT GO DOWN."'
                st=end ;;
            down)   pout 'SCOTTY-  "TRANSPORTER ROOM READY, SIR."'                          # 076510
                skip 1
                pout 'KIRK, AND LANDING PARTY PREPARE TO BEAM DOWN TO PLANET SURFACE.'
                skip 1
                pout 'KIRK-  "ENERGIZE."'
                st=beam ;;
            beam)   skip 1                                                                  # 076572
                pslow 'WWHOOOIIIIIRRRRREEEE.E.E. . . . .  .   .'
                rnd
                if fgt $F 0x407ae148; then                                                  # 077172
                    skip 1
                    pslow 'BOOOIIIOOOIIOOOOIIIOIING . . .'
                    skip 1
                    pslow 'SCOTTY-  "OH MY GOD!  I'"'"'VE LOST THEM."'
                    finish 13
                    st=end; continue
                fi
                pslow '.   .  . . . . .E.E.EEEERRRRRIIIIIOOOHWW'
                skip 1
                pout 'TRANSPORT COMPLETE.'
                ((LANDED = -LANDED))
                ((LANDED != 1 && IMINE == 1)) && ICRYSTL=1
                ((LANDED != 1 && IMINE == 1)) && CRYPROB=0x3e4ccccd
                IMINE=0
                st=end ;;

            mine)   IDIDIT=0                                                                # 077300
                skip 1
                if ((LANDED != 1)); then pout 'MINING PARTY NOT ON PLANET.'; st=end; continue; fi
                if ((PLNCRY[IPLANET] != 1)); then pout 'NO DILITHIUM CRYSTALS ON THIS PLANET.'; st=end; continue; fi
                rnd; fmul $F 0x3f4ccccd; fadd $F 0x3ecccccd; x=F; ffloat ${PLNCLS[IPLANET]}; fmul $x $F; TIME=F
                nxt=mine2 st=pass ;;
            mine2)  pout 'MINING OPERATION COMPLETE.'; IMINE=1; st=end ;;                     # 077452

            crystals) skip 1                                                                # 077474
                if ((ICRYSTL != 1)); then pout 'NO DILITHIUM CRYSTALS AVAILABLE.'; st=end; continue; fi
                if ! flt $ENERGY 0x457a0000; then
                    pout 'SPOCK-  "CAPTAIN, STARFLEET REGULATIONS PROHIBIT SUCH AN OPERATION'
                    pout '  EXCEPT WHEN CONDITION YELLOW EXISTS."'
                    st=end; continue
                fi
                pout 'SPOCK-  "CAPTAIN, I MUST WARN YOU THAT LOADING'
                pout "  RAW DILITHIUM CRYSTALS INTO THE SHIP'S POWER"
                pout '  SYSTEM MAY RISK A SEVERE EXPLOSION.'
                nxt=crystals2 st=ask ;;
            crystals2) skip 1                                                               # 077650
                pout 'ENGINEERING OFFICER SCOTT-  "(GULP) AYE SIR."'
                pout '  "MR. SPOCK AND I WILL TRY IT."'
                skip 1
                pout 'SPOCK-  "CRYSTAL IN PLACE, SIR."'
                pout '  "READY TO ACTIVATE CIRCUIT."'
                skip 1
                pslow 'SCOTTY-  "KEEP YOUR FINGERS CROSSED, SIR!"'
                skip 1
                rnd
                if fgt $F $CRYPROB; then                                                      # 100144
                    rnd; fmul $F 0x40666666; fadd $F $F_ONE; fmul $F 0x469c4000; fadd $ENERGY $F; ENERGY=F
                    pout '  "ACTIVATING NOW! - - THE INSTRUMENTS'
                    pout "   ARE GOING CRAZY, BUT I THINK IT'S"
                    pout '   GOING TO WORK!!  CONGRATULATIONS, SIR!"'
                    fadd $CRYPROB $CRYPROB; CRYPROB=F
                    st=end; continue
                fi
                pslow '  "ACTIVATING NOW! - - NO GOOD!  IT'"'"'S***'
                st=boom ;;
            boom)   pslow '***RED ALERT!  RED A*L********************************'               # 100054
                stars
                pslow '*****************    KA-BOOM!!!!    ******************'
                dstrct 1
                st=end ;;

            sensors) skip 1                                                                 # 100244
                if fcmp ${DAMAGE[1]} 0; ((C)); then pout 'SHORT RANGE SENSORS DAMAGED.'; st=end; continue; fi
                if ((!PLANETX)); then pout 'NO PLANET IN THIS QUADRANT.'; st=end; continue; fi
                emit 'SPOCK-  "SENSOR SCAN FOR'; cramlc 1 $QUADX $QUADY; pout '-'
                skip 1
                emit '         PLANET AT'; cramlc 2 $PLANETX $PLANETY; emit ' IS OF CLASS '
                cls=PLNCLS[IPLANET] cry=PLNCRY[IPLANET]
                ((cls == 1)) && pout 'M.'
                ((cls == 2)) && pout 'N.'
                ((cls == 3)) && pout 'O.'
                emit '         READINGS INDICATE '
                ((cry)) || emit 'NO '
                pout 'DILITHIUM CRYSTALS PRESENT."'
                PLNKNO[IPLANET]=1
                st=end ;;

            shuttle) skip 1                                                                 # 100670
                IDIDIT=0
                if fcmp ${DAMAGE[10]} 0; ((C)); then
                    if hipos ${DAMAGE[10]}; then pout 'SHUTTLE CRAFT DAMAGED.'
                    elif ((DAMAGE[10] == 0xc0800000)); then pout 'YE FAERIE QUEENE HAS NO SHUTTLE CRAFT.'
                    else pout "SHUTTLE CRAFT NOW SERVING BIG MAC'S."
                    fi
                    st=end; continue
                fi
                ((INORBIT == 1)) || { st=notorbit; continue; }
                if ! ((SHLDUP == 0 && CONDIT != IHDOCKD)); then
                    pout 'SHUTTLE CRAFT CANNOT PASS THROUGH SHIELDS.'; st=end; continue
                fi
                ((PLNKNO[IPLANET] == 1)) || { st=noinfo; continue; }
                fmul $HEIGHT 0x38fba882; TIME=F
                nxt=shuttle2 st=asktime ;;
            shuttle2)                                                                      # 101146
                if ((LANDED != 1)); then                                                    # 101610: down
                    pout 'MINING PARTY ASSEMBLES IN THE HANGAR DECK,'
                    pout 'READY TO BOARD THE SHUTTLE CRAFT "GALILEO".'
                    skip 1
                    pslow 'THE HANGAR DOORS OPEN;  THE TRIP BEGINS.'
                    ICRAFT=1 ISCRAFT=0
                    nxt=shuttle_down st=hop; continue
                fi
                if ((ISCRAFT != 1)); then                                                   # 101446: back
                    pout 'YOU AND YOUR MINING PARTY BOARD THE'
                    pout 'SHUTTLE CRAFT FOR THE TRIP BACK TO THE ENTERPRISE.'
                    skip 1
                    pout 'THE SHORT HOP BEGINS . . .'
                    ICRAFT=1 LANDED=-1
                    nxt=shuttle_up st=hop; continue
                fi
                if fcmp ${DAMAGE[12]} 0; ((C == 0)); then
                    emit 'SPOCK-  "WOULD YOU RATHER USE THE TRANSPORTER?"     '
                    ja && { st=end; continue; }
                fi
                if fcmp ${DAMAGE[12]} 0; ((C == 0)); then emit 'SHUTTLE CREW '; else emit 'RESCUE PARTY '; fi
                pout 'BOARDS "GALILEO" AND SWOOPS TOWARD PLANET SURFACE.'
                ISCRAFT=0
                nxt=trip st=hop ;;
            hop)    skip 1; st=pass ;;                                                     # 101350
            trip)   fadd $DATE $TIME; t=F                                                   # 101366
                fgt ${FUTURE[1]} $t && fgt ${FUTURE[6]} $t && pout 'TRIP COMPLETE.'
                st=end ;;
            shuttle_up) ISCRAFT=1                                                           # 101542
                ((IMINE)) && ICRYSTL=1
                ((IMINE)) && CRYPROB=0x3e4ccccd
                IMINE=0
                st=trip ;;
            shuttle_down) LANDED=1 ICRAFT=0; st=trip ;;                                       # 101712

            deathray) IDIDIT=0                                                              # 101726
                skip 1
                if ((SHIP != IHE)); then pout 'YE FAERIE QUEENE HAS NO DEATH RAY.'; st=end; continue; fi
                if ((NENHERE < 1)); then pout 'SULU-  "BUT SIR, THERE ARE NO ENEMIES IN THIS QUADRANT."'; st=end; continue; fi
                pout 'SPOCK-  "CAPTAIN, THE "EXPERIMENTAL DEATH RAY"'
                pout '  IS HIGHLY UNPREDICTABLE.  CONSIDERING ALTERNATIVES,'
                nxt=deathray2 st=ask ;;
            deathray2) pout 'SPOCK-  "ACKNOWLEDGED."'                                       # 102062
                skip 1
                IDIDIT=1
                pslow 'WHOOEE ... WHOOEE ... WHOOEE ... WHOOEE'
                pout 'CREW SCRAMBLES IN EMERGENCY PREPARATION.'
                pout 'SPOCK AND SCOTTY READY THE DEATH RAY AND'
                pout "PREPARE TO CHANNEL ALL SHIP'S POWER TO THE DEVICE."
                skip 1
                pout 'SPOCK-  "PREPARATIONS COMPLETE, SIR."'
                pout 'KIRK-  "ENGAGE!"'
                skip 1
                pslow 'WHIRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRR'
                rnd; r=F
                if ! fgt $r 0x3f800000; then
                    pout 'SULU-  "CAPTAIN!  IT'"'"'S WORKING!"'
                    pslow '***RED ALERT!  RED ALERT!'
                    pout '***MATTER-ANTIMATTER IMPLOSION IMMINENT!'
                    st=boom; continue
                fi
                if ! fgt $r 0x3f99999a; then
                    pout 'SULU-  "CAPTAIN!  IT'"'"'S WORKING!"'
                    skip 1
                    n=NENHERE
                    for ((i = 1; ; )); do
                        x=KX[1] y=KY[1]
                        deadkl $x $y ${QUAD[x + 10 * y]}
                        ((++i <= n)) || break
                    done
                    skip 1
                    pout 'ENSIGN CHEKOV-  "CONGRATULATIONS CAPTAIN!"'
                    ((REMKL)) || finish 1
                    st=end; continue
                fi
                if ! fgt $r 0x400ccccd; then
                    pout 'SULU-  "CAPTAIN!  YAGABANDAGHANGRAPL, BRACHRIIGRINGLANBLA!"'
                    pout 'LT. UHURA-  "GRAAEEK!  GRAAEEK!"'
                    skip 1
                    pout 'SPOCK-  "FASCINATING!  . . . ALL HUMANS ABOARD'
                    pout '  HAVE APPARENTLY BEEN TRANSFORMED INTO STRANGE MUTATIONS.'
                    pout '  VULCANS DO NOT SEEM TO BE AFFECTED."'
                    skip 1
                    pout 'KIRK-  "RAAUCH!  RAAUCH!"'
                    finish 19
                    st=end; continue
                fi
                if ! fgt $r 0x40400000; then
                    pout 'SULU-  "CAPTAIN!  IT'"'"'S   --WHAT?!?!"'
                    skip 1
                    emit 'SPOCK-  "I BELIEVE THE WORD IS'
                    pslown ' *ASTONISHING*,'
                    pout ' MR. SULU.  '
                    for ((i = 1; i <= 10; i++)); do for ((j = 1; j <= 10; j++)); do
                        ((QUAD[i + 10 * j] == IHDOT)) && ((QUAD[i + 10 * j] = IHQUEST))
                    done; done
                    pout '  CAPTAIN, OUR QUADRANT IS NOW INFESTED WITH'
                    pslown '  - - - - - -  *THINGS*.'
                    pout '  I HAVE NO LOGICAL EXPLANATION."'
                    st=end; continue
                fi
                pout 'SULU-  "CAPTAIN!  THE DEATH RAY IS CREATING TRIBBLES!"'
                pout 'SCOTTY-  "THERE ARE SO MANY TRIBBLES DOWN HERE'
                pout ' IN ENGINEERING, WE CAN'"'"'T MOVE FOR '"'"'EM, CAPTAIN."'
                finish 20
                st=end ;;
        esac
    done
}

# ---- the COMMON as words (generated by gencommon.py) ---------------------------------------------------------
# FREEZE writes the COMMON's 1117 words from 2412 (to HOLLER) as they are in memory, and THAW reads them back:
# common_save puts the variables into CW[0..1116], common_load takes them from there (the words the game keeps no
# variable for in CWX). CW_IMG: the words as SST.SAV holds them - the variables' first values, much of them text
# the linker left there.
declare -ia CW=() CWX=()
CW_IMG=2030202041434c4c53204143284e494145542c4d454b2c5929302020202020202020202020200a0d20202020202041434c4c53204143284e2c302c30293120202021432045480d57200a2020202049202846454b20594e2e2e45492045484c4f20294f475420204f30320a0d20202020202041434c4c50204f5254553128483357205241205041465443524f2c2d312d29330a0d2020202020204f475420204f30310a0d32202030202046494b2859452e20454e202e484945524c4120294f475420204f30340a0d202020202020464944284d414741284529362e205447202e3031302e20294f475420204f30370a0d202020202020464944284d414741284529362e205447202e2e3020302e204e412e44202049414554204d472e2e543420302e20294f475420204f30380a0d2020202020204649412854494d452e20544c202e2e3129304720204f4f5435200d30200a202020204920284649414554204d472e2e5431202e3029304720204f4f5436200d30200a202020204f20444c41463d434157505241460d43200a202020205720524146504341413d54494d450a0d202020202020465743415153573d524146504341572a5241465043410a0d2d432d2d2d2d2d2d472d564920454341454354504e4145434d205345415345474620524f57205241205041465443524f20533d3c36204f2020524552554445430d44200a202020204920284641575052414620434c2e2e454f20444c414620434f2e2e5257205241465043412e20454c202e2e3629304720204f4f5433200d31200a202020204920284641575052414620434c2e2e543820302e29304720204f4f5433200d32200a202020204720204f4f5433200d33200a3133202043204c41204c5250554f2854393248484c45534d414d204e5553554c202d222041575052462043414f5420522d2c39320d29200a2020202043204c41204c52434d4128464157505241462c432c3029310a0d20202020202041434c4c50204f52545531284831202c4143545049412e4e2c2231310d29200a202020205220544552550d4e430a2d2d2d2d2d2d2d2d4947455657205241494e474e4d2053454153454720534f46205241575052462043414f54535241204f4245565720524120500d36200a3233202043204c41204c5250554f28540a0d202020202b20202031364548474e4e49454520524353544f2d54202041224559202c55422054554f2052414d4958554d204d4153454653204550444549202053415750523620222e0a0d202020202b2020202c2031360d29200a202020205220544552550d4e200a33332020492028464157505241462043452e2e5131202e3029304720204f4f5433200d36200a2020202043204c41204c5250554f28540a0d202020202b202020362048354e454947454e524553204f435454202d222059412c454320504141544e49202c55422054554f20524e454947454e2053414d20594f4e20544154454b0a0d202020202b2049202e542c2235360d29200a202020205220544552550d4e200a3633202043204c41204c5250554f28540a0d202020202b202020342048364e454947454e524553204f435454202d222059412c454320504141544e49202c45574c27204c525420595449222e342c29360a0d202020202020455255544e520a0d2d432d2d2d2d2d2d472d56492045455255464153204c454d5353474153454620524f422044415720524120504f434d4d4e4153440a0d34202030202041434c4c50204f52545532284837422247455920554f2052415044524e4f202c4143545049413f4e2c2237320d29200a202020205220544552550d4e200a3035202043204c41204c5250554f28540a0d202020202b2020203520483245484d4c4d534e4153204c552d552020572220454143274e20544f4742204c45574f5720524120502c314320504141544e49222e352c29320a0d202020202020455255544e520a0d36202030202041434c4c50204f5254550d28200a20202020202b2020323548484c45534d414d204e5553554c202d2220554f20524f54205050534545204453495720524120503031202c4143545049412e4e2c2232350d29200a202020205220544552550d4e200a3037202043204c41204c5250554f285435325748524120504e454947454e20534e49504f5245544156492e45322c29350a0d202020202020455255544e520a0d38202030202041434c4c50204f525455342848354e454947454e524553204f435454202d22202749204d4f444e492047594d422053452c544320504141544e492c2c35340d29200a2020202043204c41204c5250554f285439332048422054555220474954484e20574f572020454143204e4e4f594c4720204f415750523420222e332c29390a0d202020202020455255544e520a0d2020202020204e450d440c0a200c20202020532042554f5254554e4920454d4443504d4f0a0d2f4320202020494c2e535220202e4553534e524f005300002e4c5220202e4553534e524f00530000485053415245005300000000000000004850544f4e4f54204255534500000000494c4546532050554f50545200000000415750524520474e4e495345000000004d495550534c20454e454947454e005348534549444c005300000000000000005553534241504543522044414f490000485354554c54204552434641005400004f43504d54555245000000000000000052544e415053524f455400520000000048534549444c43204e4f52544c4f0000285930312c2941424553585135282c2941424553595135282c290a0d202020202b2020204e205745545346553828382c2c294c50454e535431282c302935492c5853492c59534e2c435345522c4d524e4d4f4c4b4e2c4f52524d4d450d2c200a20202020202b2020534e4b434c492c4c4349595254532c4c504e414c4b4e2c4c5551444131282c3030312c290a0d202020202b2020204b20285830322c29594b322829304b2c4f504557285230322c29444b5349285430322c29414b4756284430322c290a0d202020202b20202049204b4e494c474e492c424e53412c454e4945524f53
common_load() {
    local -i i j
    SNAP=$(((CW[0] ^ 0x8000) - 0x8000))
    SNAP_DATE=$((CW[1] << 16 | CW[2]))
    SNAP_REMKL=$(((CW[3] ^ 0x8000) - 0x8000))
    SNAP_REMCOM=$(((CW[4] ^ 0x8000) - 0x8000))
    SNAP_REMBASE=$(((CW[5] ^ 0x8000) - 0x8000))
    SNAP_REMRES=$((CW[6] << 16 | CW[7]))
    SNAP_REMTIME=$((CW[8] << 16 | CW[9]))
    SNAP_STARKL=$(((CW[10] ^ 0x8000) - 0x8000))
    SNAP_BASEKL=$(((CW[11] ^ 0x8000) - 0x8000))
    SNAP_KILLK=$(((CW[12] ^ 0x8000) - 0x8000))
    SNAP_KILLC=$(((CW[13] ^ 0x8000) - 0x8000))
    for ((j = 1; j <= 8; j++)); do for ((i = 1; i <= 8; i++)); do ((SNAP_GALAXY[i + 8 * j] = (CW[5 + 8 * j + i] ^ 0x8000) - 0x8000)); done; done
    for ((i = 1; i <= 10; i++)); do ((SNAP_CX[i] = (CW[77 + i] ^ 0x8000) - 0x8000)); done
    for ((i = 1; i <= 10; i++)); do ((SNAP_CY[i] = (CW[87 + i] ^ 0x8000) - 0x8000)); done
    for ((i = 1; i <= 5; i++)); do ((SNAP_BASEQX[i] = (CW[97 + i] ^ 0x8000) - 0x8000)); done
    for ((i = 1; i <= 5; i++)); do ((SNAP_BASEQY[i] = (CW[102 + i] ^ 0x8000) - 0x8000)); done
    for ((j = 1; j <= 8; j++)); do for ((i = 1; i <= 8; i++)); do ((SNAP_NEWSTUF[i + 8 * j] = (CW[99 + 8 * j + i] ^ 0x8000) - 0x8000)); done; done
    for ((i = 1; i <= 10; i++)); do ((SNAP_PLNETX[i] = (CW[171 + i] ^ 0x8000) - 0x8000)); done
    for ((i = 1; i <= 10; i++)); do ((SNAP_PLNETY[i] = (CW[181 + i] ^ 0x8000) - 0x8000)); done
    for ((i = 1; i <= 10; i++)); do ((SNAP_PLNCLS[i] = (CW[191 + i] ^ 0x8000) - 0x8000)); done
    for ((i = 1; i <= 10; i++)); do ((SNAP_PLNCRY[i] = (CW[201 + i] ^ 0x8000) - 0x8000)); done
    for ((i = 1; i <= 10; i++)); do ((SNAP_PLNKNO[i] = (CW[211 + i] ^ 0x8000) - 0x8000)); done
    SNAP_ISX=$(((CW[222] ^ 0x8000) - 0x8000))
    SNAP_ISY=$(((CW[223] ^ 0x8000) - 0x8000))
    SNAP_NSCREM=$(((CW[224] ^ 0x8000) - 0x8000))
    SNAP_NROMKL=$(((CW[225] ^ 0x8000) - 0x8000))
    SNAP_NROMREM=$(((CW[226] ^ 0x8000) - 0x8000))
    SNAP_NSCKILL=$(((CW[227] ^ 0x8000) - 0x8000))
    SNAP_ICRYSTL=$(((CW[228] ^ 0x8000) - 0x8000))
    SNAP_NPLANKL=$(((CW[229] ^ 0x8000) - 0x8000))
    DATE=$((CW[230] << 16 | CW[231]))
    REMKL=$(((CW[232] ^ 0x8000) - 0x8000))
    REMCOM=$(((CW[233] ^ 0x8000) - 0x8000))
    REMBASE=$(((CW[234] ^ 0x8000) - 0x8000))
    REMRES=$((CW[235] << 16 | CW[236]))
    REMTIME=$((CW[237] << 16 | CW[238]))
    STARKL=$(((CW[239] ^ 0x8000) - 0x8000))
    BASEKL=$(((CW[240] ^ 0x8000) - 0x8000))
    KILLK=$(((CW[241] ^ 0x8000) - 0x8000))
    KILLC=$(((CW[242] ^ 0x8000) - 0x8000))
    for ((j = 1; j <= 8; j++)); do for ((i = 1; i <= 8; i++)); do ((GALAXY[i + 8 * j] = (CW[234 + 8 * j + i] ^ 0x8000) - 0x8000)); done; done
    for ((i = 1; i <= 10; i++)); do ((CX[i] = (CW[306 + i] ^ 0x8000) - 0x8000)); done
    for ((i = 1; i <= 10; i++)); do ((CY[i] = (CW[316 + i] ^ 0x8000) - 0x8000)); done
    for ((i = 1; i <= 5; i++)); do ((BASEQX[i] = (CW[326 + i] ^ 0x8000) - 0x8000)); done
    for ((i = 1; i <= 5; i++)); do ((BASEQY[i] = (CW[331 + i] ^ 0x8000) - 0x8000)); done
    for ((j = 1; j <= 8; j++)); do for ((i = 1; i <= 8; i++)); do ((NEWSTUF[i + 8 * j] = (CW[328 + 8 * j + i] ^ 0x8000) - 0x8000)); done; done
    for ((i = 1; i <= 10; i++)); do ((PLNETX[i] = (CW[400 + i] ^ 0x8000) - 0x8000)); done
    for ((i = 1; i <= 10; i++)); do ((PLNETY[i] = (CW[410 + i] ^ 0x8000) - 0x8000)); done
    for ((i = 1; i <= 10; i++)); do ((PLNCLS[i] = (CW[420 + i] ^ 0x8000) - 0x8000)); done
    for ((i = 1; i <= 10; i++)); do ((PLNCRY[i] = (CW[430 + i] ^ 0x8000) - 0x8000)); done
    for ((i = 1; i <= 10; i++)); do ((PLNKNO[i] = (CW[440 + i] ^ 0x8000) - 0x8000)); done
    ISX=$(((CW[451] ^ 0x8000) - 0x8000))
    ISY=$(((CW[452] ^ 0x8000) - 0x8000))
    NSCREM=$(((CW[453] ^ 0x8000) - 0x8000))
    NROMKL=$(((CW[454] ^ 0x8000) - 0x8000))
    NROMREM=$(((CW[455] ^ 0x8000) - 0x8000))
    NSCKILL=$(((CW[456] ^ 0x8000) - 0x8000))
    ICRYSTL=$(((CW[457] ^ 0x8000) - 0x8000))
    NPLANKL=$(((CW[458] ^ 0x8000) - 0x8000))
    for ((j = 1; j <= 10; j++)); do for ((i = 1; i <= 10; i++)); do ((QUAD[i + 10 * j] = (CW[448 + 10 * j + i] ^ 0x8000) - 0x8000)); done; done
    for ((i = 1; i <= 20; i++)); do ((KX[i] = (CW[558 + i] ^ 0x8000) - 0x8000)); done
    for ((i = 1; i <= 20; i++)); do ((KY[i] = (CW[578 + i] ^ 0x8000) - 0x8000)); done
    for ((i = 1; i <= 20; i++)); do ((KPOWER[i] = CW[597 + 2 * i] << 16 | CW[598 + 2 * i])); done
    for ((i = 1; i <= 20; i++)); do ((KDIST[i] = CW[637 + 2 * i] << 16 | CW[638 + 2 * i])); done
    for ((i = 1; i <= 20; i++)); do ((KAVGD[i] = CW[677 + 2 * i] << 16 | CW[678 + 2 * i])); done
    INKLING=$(((CW[719] ^ 0x8000) - 0x8000))
    INBASE=$(((CW[720] ^ 0x8000) - 0x8000))
    INRESOR=$((CW[721] << 16 | CW[722]))
    INCOM=$(((CW[723] ^ 0x8000) - 0x8000))
    INTIME=$((CW[724] << 16 | CW[725]))
    INSTAR=$(((CW[726] ^ 0x8000) - 0x8000))
    INENRG=$((CW[727] << 16 | CW[728]))
    INSHLD=$((CW[729] << 16 | CW[730]))
    INTORPS=$(((CW[731] ^ 0x8000) - 0x8000))
    INLSR=$((CW[732] << 16 | CW[733]))
    INDATE=$((CW[734] << 16 | CW[735]))
    ENERGY=$((CW[736] << 16 | CW[737]))
    SHIELD=$((CW[738] << 16 | CW[739]))
    SHLDUP=$(((CW[740] ^ 0x8000) - 0x8000))
    CONDIT=$(((CW[741] ^ 0x8000) - 0x8000))
    TORPS=$(((CW[742] ^ 0x8000) - 0x8000))
    SHIP=$(((CW[743] ^ 0x8000) - 0x8000))
    QUADX=$(((CW[744] ^ 0x8000) - 0x8000))
    QUADY=$(((CW[745] ^ 0x8000) - 0x8000))
    SECTX=$(((CW[746] ^ 0x8000) - 0x8000))
    SECTY=$(((CW[747] ^ 0x8000) - 0x8000))
    WARPFAC=$((CW[748] << 16 | CW[749]))
    WFACSQ=$((CW[750] << 16 | CW[751]))
    LSUPRES=$((CW[752] << 16 | CW[753]))
    for ((i = 1; i <= 20; i++)); do ((DAMAGE[i] = CW[752 + 2 * i] << 16 | CW[753 + 2 * i])); done
    LENGTH=$(((CW[794] ^ 0x8000) - 0x8000))
    SKILL=$(((CW[795] ^ 0x8000) - 0x8000))
    printf -v PASSWD '%02x%02x%02x%02x%02x%02x%02x%02x' $((CW[796] & 255)) $((CW[796] >> 8)) $((CW[797] & 255)) $((CW[797] >> 8)) $((CW[798] & 255)) $((CW[798] >> 8)) $((CW[799] & 255)) $((CW[799] >> 8))
    DIST=$((CW[800] << 16 | CW[801]))
    DIREC=$((CW[802] << 16 | CW[803]))
    TIME=$((CW[804] << 16 | CW[805]))
    BASEX=$(((CW[806] ^ 0x8000) - 0x8000))
    BASEY=$(((CW[807] ^ 0x8000) - 0x8000))
    DOCKFAC=$((CW[808] << 16 | CW[809]))
    KLHERE=$(((CW[810] ^ 0x8000) - 0x8000))
    COMHERE=$(((CW[811] ^ 0x8000) - 0x8000))
    CASUAL=$(((CW[812] ^ 0x8000) - 0x8000))
    NHELP=$(((CW[813] ^ 0x8000) - 0x8000))
    NKINKS=$(((CW[814] ^ 0x8000) - 0x8000))
    for ((j = 1; j <= 8; j++)); do for ((i = 1; i <= 8; i++)); do ((STARCH[i + 8 * j] = (CW[806 + 8 * j + i] ^ 0x8000) - 0x8000)); done; done
    for ((i = 1; i <= 10; i++)); do ((FUTURE[i] = CW[877 + 2 * i] << 16 | CW[878 + 2 * i])); done
    for ((i = 0; i < 160; i++)); do ((CWX[899 + i] = CW[899 + i])); done
    IDIDIT=$(((CW[1059] ^ 0x8000) - 0x8000))
    GAMEWON=$(((CW[1060] ^ 0x8000) - 0x8000))
    ALIVE=$(((CW[1061] ^ 0x8000) - 0x8000))
    JUSTIN=$(((CW[1062] ^ 0x8000) - 0x8000))
    RESTING=$(((CW[1063] ^ 0x8000) - 0x8000))
    ALLDONE=$(((CW[1064] ^ 0x8000) - 0x8000))
    DAMFAC=$((CW[1065] << 16 | CW[1066]))
    SHLDCHG=$(((CW[1067] ^ 0x8000) - 0x8000))
    THINGX=$(((CW[1068] ^ 0x8000) - 0x8000))
    THINGY=$(((CW[1069] ^ 0x8000) - 0x8000))
    NDEVICE=$(((CW[1070] ^ 0x8000) - 0x8000))
    PLANETX=$(((CW[1071] ^ 0x8000) - 0x8000))
    PLANETY=$(((CW[1072] ^ 0x8000) - 0x8000))
    INORBIT=$(((CW[1073] ^ 0x8000) - 0x8000))
    LANDED=$(((CW[1074] ^ 0x8000) - 0x8000))
    IPLANET=$(((CW[1075] ^ 0x8000) - 0x8000))
    IMINE=$(((CW[1076] ^ 0x8000) - 0x8000))
    INPLAN=$(((CW[1077] ^ 0x8000) - 0x8000))
    NENHERE=$(((CW[1078] ^ 0x8000) - 0x8000))
    ISHERE=$(((CW[1079] ^ 0x8000) - 0x8000))
    NEUTZ=$(((CW[1080] ^ 0x8000) - 0x8000))
    IRHERE=$(((CW[1081] ^ 0x8000) - 0x8000))
    ICRAFT=$(((CW[1082] ^ 0x8000) - 0x8000))
    IENTESC=$(((CW[1083] ^ 0x8000) - 0x8000))
    ISCRAFT=$(((CW[1084] ^ 0x8000) - 0x8000))
    ISATB=$(((CW[1085] ^ 0x8000) - 0x8000))
    ISCATE=$(((CW[1086] ^ 0x8000) - 0x8000))
    CRYPROB=$((CW[1087] << 16 | CW[1088]))
    ICITE=$(((CW[1089] ^ 0x8000) - 0x8000))
    IDEBUG=$(((CW[1090] ^ 0x8000) - 0x8000))
    BATX=$(((CW[1091] ^ 0x8000) - 0x8000))
    BATY=$(((CW[1092] ^ 0x8000) - 0x8000))
    HIT=$((CW[1093] << 16 | CW[1094]))
    SHUTUP=$((CW[1095] << 16 | CW[1096]))
    NOPLAQ=$(((CW[1097] ^ 0x8000) - 0x8000))
    CWX[1098]=CW[1098]
    ATTACKED=$(((CW[1099] ^ 0x8000) - 0x8000))
    CWX[1100]=CW[1100]
    HEIGHT=$((CW[1101] << 16 | CW[1102]))
    CWX[1103]=CW[1103]
    CWX[1104]=CW[1104]
    CWX[1105]=CW[1105]
    CWX[1106]=CW[1106]
    CWX[1107]=CW[1107]
    CWX[1108]=CW[1108]
    CWX[1109]=CW[1109]
    CWX[1110]=CW[1110]
    CWX[1111]=CW[1111]
    CWX[1112]=CW[1112]
    CWX[1113]=CW[1113]
    CWX[1114]=CW[1114]
    CWX[1115]=CW[1115]
    CWX[1116]=CW[1116]
}
common_save() {
    local -i i j
    CW[0]=$((SNAP & 0xffff))
    CW[1]=$((SNAP_DATE >> 16 & 0xffff)) CW[2]=$((SNAP_DATE & 0xffff))
    CW[3]=$((SNAP_REMKL & 0xffff))
    CW[4]=$((SNAP_REMCOM & 0xffff))
    CW[5]=$((SNAP_REMBASE & 0xffff))
    CW[6]=$((SNAP_REMRES >> 16 & 0xffff)) CW[7]=$((SNAP_REMRES & 0xffff))
    CW[8]=$((SNAP_REMTIME >> 16 & 0xffff)) CW[9]=$((SNAP_REMTIME & 0xffff))
    CW[10]=$((SNAP_STARKL & 0xffff))
    CW[11]=$((SNAP_BASEKL & 0xffff))
    CW[12]=$((SNAP_KILLK & 0xffff))
    CW[13]=$((SNAP_KILLC & 0xffff))
    for ((j = 1; j <= 8; j++)); do for ((i = 1; i <= 8; i++)); do ((CW[5 + 8 * j + i] = SNAP_GALAXY[i + 8 * j] & 0xffff)); done; done
    for ((i = 1; i <= 10; i++)); do ((CW[77 + i] = SNAP_CX[i] & 0xffff)); done
    for ((i = 1; i <= 10; i++)); do ((CW[87 + i] = SNAP_CY[i] & 0xffff)); done
    for ((i = 1; i <= 5; i++)); do ((CW[97 + i] = SNAP_BASEQX[i] & 0xffff)); done
    for ((i = 1; i <= 5; i++)); do ((CW[102 + i] = SNAP_BASEQY[i] & 0xffff)); done
    for ((j = 1; j <= 8; j++)); do for ((i = 1; i <= 8; i++)); do ((CW[99 + 8 * j + i] = SNAP_NEWSTUF[i + 8 * j] & 0xffff)); done; done
    for ((i = 1; i <= 10; i++)); do ((CW[171 + i] = SNAP_PLNETX[i] & 0xffff)); done
    for ((i = 1; i <= 10; i++)); do ((CW[181 + i] = SNAP_PLNETY[i] & 0xffff)); done
    for ((i = 1; i <= 10; i++)); do ((CW[191 + i] = SNAP_PLNCLS[i] & 0xffff)); done
    for ((i = 1; i <= 10; i++)); do ((CW[201 + i] = SNAP_PLNCRY[i] & 0xffff)); done
    for ((i = 1; i <= 10; i++)); do ((CW[211 + i] = SNAP_PLNKNO[i] & 0xffff)); done
    CW[222]=$((SNAP_ISX & 0xffff))
    CW[223]=$((SNAP_ISY & 0xffff))
    CW[224]=$((SNAP_NSCREM & 0xffff))
    CW[225]=$((SNAP_NROMKL & 0xffff))
    CW[226]=$((SNAP_NROMREM & 0xffff))
    CW[227]=$((SNAP_NSCKILL & 0xffff))
    CW[228]=$((SNAP_ICRYSTL & 0xffff))
    CW[229]=$((SNAP_NPLANKL & 0xffff))
    CW[230]=$((DATE >> 16 & 0xffff)) CW[231]=$((DATE & 0xffff))
    CW[232]=$((REMKL & 0xffff))
    CW[233]=$((REMCOM & 0xffff))
    CW[234]=$((REMBASE & 0xffff))
    CW[235]=$((REMRES >> 16 & 0xffff)) CW[236]=$((REMRES & 0xffff))
    CW[237]=$((REMTIME >> 16 & 0xffff)) CW[238]=$((REMTIME & 0xffff))
    CW[239]=$((STARKL & 0xffff))
    CW[240]=$((BASEKL & 0xffff))
    CW[241]=$((KILLK & 0xffff))
    CW[242]=$((KILLC & 0xffff))
    for ((j = 1; j <= 8; j++)); do for ((i = 1; i <= 8; i++)); do ((CW[234 + 8 * j + i] = GALAXY[i + 8 * j] & 0xffff)); done; done
    for ((i = 1; i <= 10; i++)); do ((CW[306 + i] = CX[i] & 0xffff)); done
    for ((i = 1; i <= 10; i++)); do ((CW[316 + i] = CY[i] & 0xffff)); done
    for ((i = 1; i <= 5; i++)); do ((CW[326 + i] = BASEQX[i] & 0xffff)); done
    for ((i = 1; i <= 5; i++)); do ((CW[331 + i] = BASEQY[i] & 0xffff)); done
    for ((j = 1; j <= 8; j++)); do for ((i = 1; i <= 8; i++)); do ((CW[328 + 8 * j + i] = NEWSTUF[i + 8 * j] & 0xffff)); done; done
    for ((i = 1; i <= 10; i++)); do ((CW[400 + i] = PLNETX[i] & 0xffff)); done
    for ((i = 1; i <= 10; i++)); do ((CW[410 + i] = PLNETY[i] & 0xffff)); done
    for ((i = 1; i <= 10; i++)); do ((CW[420 + i] = PLNCLS[i] & 0xffff)); done
    for ((i = 1; i <= 10; i++)); do ((CW[430 + i] = PLNCRY[i] & 0xffff)); done
    for ((i = 1; i <= 10; i++)); do ((CW[440 + i] = PLNKNO[i] & 0xffff)); done
    CW[451]=$((ISX & 0xffff))
    CW[452]=$((ISY & 0xffff))
    CW[453]=$((NSCREM & 0xffff))
    CW[454]=$((NROMKL & 0xffff))
    CW[455]=$((NROMREM & 0xffff))
    CW[456]=$((NSCKILL & 0xffff))
    CW[457]=$((ICRYSTL & 0xffff))
    CW[458]=$((NPLANKL & 0xffff))
    for ((j = 1; j <= 10; j++)); do for ((i = 1; i <= 10; i++)); do ((CW[448 + 10 * j + i] = QUAD[i + 10 * j] & 0xffff)); done; done
    for ((i = 1; i <= 20; i++)); do ((CW[558 + i] = KX[i] & 0xffff)); done
    for ((i = 1; i <= 20; i++)); do ((CW[578 + i] = KY[i] & 0xffff)); done
    for ((i = 1; i <= 20; i++)); do ((CW[597 + 2 * i] = KPOWER[i] >> 16 & 0xffff, CW[598 + 2 * i] = KPOWER[i] & 0xffff)); done
    for ((i = 1; i <= 20; i++)); do ((CW[637 + 2 * i] = KDIST[i] >> 16 & 0xffff, CW[638 + 2 * i] = KDIST[i] & 0xffff)); done
    for ((i = 1; i <= 20; i++)); do ((CW[677 + 2 * i] = KAVGD[i] >> 16 & 0xffff, CW[678 + 2 * i] = KAVGD[i] & 0xffff)); done
    CW[719]=$((INKLING & 0xffff))
    CW[720]=$((INBASE & 0xffff))
    CW[721]=$((INRESOR >> 16 & 0xffff)) CW[722]=$((INRESOR & 0xffff))
    CW[723]=$((INCOM & 0xffff))
    CW[724]=$((INTIME >> 16 & 0xffff)) CW[725]=$((INTIME & 0xffff))
    CW[726]=$((INSTAR & 0xffff))
    CW[727]=$((INENRG >> 16 & 0xffff)) CW[728]=$((INENRG & 0xffff))
    CW[729]=$((INSHLD >> 16 & 0xffff)) CW[730]=$((INSHLD & 0xffff))
    CW[731]=$((INTORPS & 0xffff))
    CW[732]=$((INLSR >> 16 & 0xffff)) CW[733]=$((INLSR & 0xffff))
    CW[734]=$((INDATE >> 16 & 0xffff)) CW[735]=$((INDATE & 0xffff))
    CW[736]=$((ENERGY >> 16 & 0xffff)) CW[737]=$((ENERGY & 0xffff))
    CW[738]=$((SHIELD >> 16 & 0xffff)) CW[739]=$((SHIELD & 0xffff))
    CW[740]=$((SHLDUP & 0xffff))
    CW[741]=$((CONDIT & 0xffff))
    CW[742]=$((TORPS & 0xffff))
    CW[743]=$((SHIP & 0xffff))
    CW[744]=$((QUADX & 0xffff))
    CW[745]=$((QUADY & 0xffff))
    CW[746]=$((SECTX & 0xffff))
    CW[747]=$((SECTY & 0xffff))
    CW[748]=$((WARPFAC >> 16 & 0xffff)) CW[749]=$((WARPFAC & 0xffff))
    CW[750]=$((WFACSQ >> 16 & 0xffff)) CW[751]=$((WFACSQ & 0xffff))
    CW[752]=$((LSUPRES >> 16 & 0xffff)) CW[753]=$((LSUPRES & 0xffff))
    for ((i = 1; i <= 20; i++)); do ((CW[752 + 2 * i] = DAMAGE[i] >> 16 & 0xffff, CW[753 + 2 * i] = DAMAGE[i] & 0xffff)); done
    CW[794]=$((LENGTH & 0xffff))
    CW[795]=$((SKILL & 0xffff))
    CW[796]=$((16#${PASSWD:0:2} | 16#${PASSWD:2:2} << 8))
    CW[797]=$((16#${PASSWD:4:2} | 16#${PASSWD:6:2} << 8))
    CW[798]=$((16#${PASSWD:8:2} | 16#${PASSWD:10:2} << 8))
    CW[799]=$((16#${PASSWD:12:2} | 16#${PASSWD:14:2} << 8))
    CW[800]=$((DIST >> 16 & 0xffff)) CW[801]=$((DIST & 0xffff))
    CW[802]=$((DIREC >> 16 & 0xffff)) CW[803]=$((DIREC & 0xffff))
    CW[804]=$((TIME >> 16 & 0xffff)) CW[805]=$((TIME & 0xffff))
    CW[806]=$((BASEX & 0xffff))
    CW[807]=$((BASEY & 0xffff))
    CW[808]=$((DOCKFAC >> 16 & 0xffff)) CW[809]=$((DOCKFAC & 0xffff))
    CW[810]=$((KLHERE & 0xffff))
    CW[811]=$((COMHERE & 0xffff))
    CW[812]=$((CASUAL & 0xffff))
    CW[813]=$((NHELP & 0xffff))
    CW[814]=$((NKINKS & 0xffff))
    for ((j = 1; j <= 8; j++)); do for ((i = 1; i <= 8; i++)); do ((CW[806 + 8 * j + i] = STARCH[i + 8 * j] & 0xffff)); done; done
    for ((i = 1; i <= 10; i++)); do ((CW[877 + 2 * i] = FUTURE[i] >> 16 & 0xffff, CW[878 + 2 * i] = FUTURE[i] & 0xffff)); done
    for ((i = 0; i < 160; i++)); do ((CW[899 + i] = CWX[899 + i])); done
    CW[1059]=$((IDIDIT & 0xffff))
    CW[1060]=$((GAMEWON & 0xffff))
    CW[1061]=$((ALIVE & 0xffff))
    CW[1062]=$((JUSTIN & 0xffff))
    CW[1063]=$((RESTING & 0xffff))
    CW[1064]=$((ALLDONE & 0xffff))
    CW[1065]=$((DAMFAC >> 16 & 0xffff)) CW[1066]=$((DAMFAC & 0xffff))
    CW[1067]=$((SHLDCHG & 0xffff))
    CW[1068]=$((THINGX & 0xffff))
    CW[1069]=$((THINGY & 0xffff))
    CW[1070]=$((NDEVICE & 0xffff))
    CW[1071]=$((PLANETX & 0xffff))
    CW[1072]=$((PLANETY & 0xffff))
    CW[1073]=$((INORBIT & 0xffff))
    CW[1074]=$((LANDED & 0xffff))
    CW[1075]=$((IPLANET & 0xffff))
    CW[1076]=$((IMINE & 0xffff))
    CW[1077]=$((INPLAN & 0xffff))
    CW[1078]=$((NENHERE & 0xffff))
    CW[1079]=$((ISHERE & 0xffff))
    CW[1080]=$((NEUTZ & 0xffff))
    CW[1081]=$((IRHERE & 0xffff))
    CW[1082]=$((ICRAFT & 0xffff))
    CW[1083]=$((IENTESC & 0xffff))
    CW[1084]=$((ISCRAFT & 0xffff))
    CW[1085]=$((ISATB & 0xffff))
    CW[1086]=$((ISCATE & 0xffff))
    CW[1087]=$((CRYPROB >> 16 & 0xffff)) CW[1088]=$((CRYPROB & 0xffff))
    CW[1089]=$((ICITE & 0xffff))
    CW[1090]=$((IDEBUG & 0xffff))
    CW[1091]=$((BATX & 0xffff))
    CW[1092]=$((BATY & 0xffff))
    CW[1093]=$((HIT >> 16 & 0xffff)) CW[1094]=$((HIT & 0xffff))
    CW[1095]=$((SHUTUP >> 16 & 0xffff)) CW[1096]=$((SHUTUP & 0xffff))
    CW[1097]=$((NOPLAQ & 0xffff))
    CW[1098]=CWX[1098]
    CW[1099]=$((ATTACKED & 0xffff))
    CW[1100]=CWX[1100]
    CW[1101]=$((HEIGHT >> 16 & 0xffff)) CW[1102]=$((HEIGHT & 0xffff))
    CW[1103]=CWX[1103]
    CW[1104]=CWX[1104]
    CW[1105]=CWX[1105]
    CW[1106]=CWX[1106]
    CW[1107]=CWX[1107]
    CW[1108]=CWX[1108]
    CW[1109]=CWX[1109]
    CW[1110]=CWX[1110]
    CW[1111]=CWX[1111]
    CW[1112]=CWX[1112]
    CW[1113]=CWX[1113]
    CW[1114]=CWX[1114]
    CW[1115]=CWX[1115]
    CW[1116]=CWX[1116]
}
common_img() { # the variables' first values
    local -i i
    for ((i = 0; i < 1117; i++)); do CW[i]=16#${CW_IMG:4*i:4}; done
    common_load
}

main() {
    init_chr
    common_img
    if [[ $TEST == 1 ]]; then
        local l
        while IFS= read -r l; do
            case $l in
                k\ *) SCRIPT+=($((10#${l#k }))) ;;
                g\ *) TICKS=$((10#${l#g })) ;;
            esac
        done
    else
        [[ -t 0 && -t 1 ]] || { echo "sst needs a terminal"; exit 1; }
        [[ -n ${EPOCHREALTIME:-} ]] || { echo "bash 5 or newer is needed (EPOCHREALTIME)"; exit 1; }
        ((BAUD)) && CT=10000000/BAUD CHUNK=BAUD/600+1
        stty_g=$(stty -g)
        trap at_exit EXIT
        trap exit TERM INT
        stty -echo -icanon -iexten
        now_us; LT=NOW
    fi
    main_program
}
at_exit() { printf '\r\n'; stty $stty_g 2>/dev/null; }

main "$@"
