#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev

# SST: Super Star Trek, the FORTRAN game of the PDP-11 (and of the CDC 6600 before it), ported to bash
#
# The game: David Matuszek and Paul Reynolds wrote it at the University of Texas in 1973-74 in CDC 6600
# FORTRAN, Don Smith modified it, Marc Newman added the black holes, the Tholian web, the Super-commander and
# the Emeritus level; it went round on PDP-11s in PDP-11 FORTRAN ("Latest update-21 Sept 78", its banner says).
# Its PDP-11 source was not kept; what was kept is Tom Almy's conversion of it into C, made from a listing of
# the PDP-11 FORTRAN he had saved in 1979 (almy.us/sst.html). This port is his program, function by function,
# as he left it in 2015: with his additions of 1995-97 (the deep space probe, the Tholian web of a later
# FORTRAN version, EMEXIT, the starbase's scanners and radio when docked, enemies that ram and move), without
# the ones of 2013 that he left out of the program unless asked for (CLOAK, CAPTURE, SCORE, -f) and without a
# line of his debugging that types every hit's size.
#
# The arithmetic: the C has floating point; here a number is an integer of millionths (and the courses,
# angles and tracks, billionths), and sqrt, sin, cos, atan2, log, exp and pow are computed to about 1e-9.
# The random numbers are the C library's rand() of Linux (glibc), so a tournament game here is the one that
# Almy's program, built on Linux, would deal for the same number.
#
# Commands are words, abbreviated as you like (COMMANDS lists them; HELP <command> reads Almy's sst.doc - in the
# current directory, or almy.doc beside this file, which sst/tools/almy/fetch.sh fetches). Ctrl-C quits.
# "sst.sh -a" runs this program; sst.sh itself is the PDP-11 game of 1977 (SST.SAV).

set -u
export LC_ALL=C

usage() {
    echo "usage: $0 [-q] [-h] [regular|tournament N|frozen FILE] [short|medium|long] [novice|...] [password]"
    echo "  -q   quick: no slow typing of the alerts (the original typed them a character in 50 ms)"
    echo "  the words after the options answer the first questions, as in the original"
    exit 0
}

declare -i QUICK=0 TESTRUN=0
TESTMODE=''
while getopts ":qT:h" opt; do
    case $opt in
        q) QUICK=1 ;;
        T) TESTMODE=$OPTARG TESTRUN=1 QUICK=1 ;;   # for sst/tools/almy: math, rand, game (seed from SST_SEED)
        *) usage ;;
    esac
done
shift $((OPTIND - 1))
SSTDIR=${BASH_SOURCE[0]%/*}; [[ $SSTDIR == "${BASH_SOURCE[0]}" ]] && SSTDIR=.

# ---- numbers ------------------------------------------------------------------------------------------------
# A real number of the C is an integer here: in millionths (S), or in billionths (T) for the angles, courses and
# the tracks of the ship, the torpedoes and the probe, where the C's rounding of x+0.5 decides a sector.
declare -i S=1000000 T=1000000000 FAR=100000000000000000      # FAR: the C's 1e30, "never"
declare -i R=0 R2=0 SIN=0 COS=0
declare -i HPI12=1570796326795 PI9=3141592654 HPI9=1570796327 PI6_9=523598776 SQ3_9=1732050808
declare -i LN2_12=693147180560

isqrt() { # R = floor(sqrt($1)), $1 >= 0
    local -i n=$1 x y b=0 t=$1
    if ((n < 2)); then R=n; return; fi
    while ((t)); do ((t >>= 1, b++)); done
    ((x = 1 << ((b + 1) / 2), y = (x + n / x) / 2))
    while ((y < x)); do ((x = y, y = (x + n / x) / 2)); done
    R=x
}

fsqrt() { # R = sqrt of $1, both in millionths, rounded
    local -i n=$(($1 * S))
    isqrt $n
    ((n - R * R > R && R++))
}

tsqrt() { # R = sqrt of $1, both in billionths
    local -i n=$(($1 * 1000)) s e
    isqrt $n
    ((s = R, e = n - s * s, R = s * 1000 + (s > 0 ? e * 500 / s : 0)))
}

isqrt_t() { # R = sqrt of the integer $1, in billionths
    tsqrt $(($1 * T))
}

dist_t() { isqrt_t $(($1 * $1 + $2 * $2)); }   # R = sqrt(dx*dx + dy*dy) of the integers $1, $2, in billionths

dist_s() { # R = sqrt(dx*dx + dy*dy) of the integers $1, $2, in millionths (as the C's double, rounded)
    tsqrt $((($1 * $1 + $2 * $2) * T))
    ((R = (R + 500) / 1000))
}

trig() { # SIN, COS of the angle $1 (billionths of a radian), in billionths
    local -i a=$1 q x x2 s c t k
    if ((a >= 0)); then ((q = (a * 1000 + HPI12 / 2) / HPI12)); else ((q = -((-a * 1000 + HPI12 / 2) / HPI12))); fi
    ((x = a * 1000 - q * HPI12, x = (x >= 0 ? x + 500 : x - 500) / 1000))
    ((x2 = x * x / T, s = x, t = x))
    for k in 1 2 3 4 5 6 7; do ((t = -t * x2 / T / ((2 * k) * (2 * k + 1)), s += t)); done
    ((c = T, t = T))
    for k in 1 2 3 4 5 6 7; do ((t = -t * x2 / T / ((2 * k - 1) * (2 * k)), c += t)); done
    case $(((q % 4 + 4) % 4)) in
        0) SIN=s COS=c ;;
        1) SIN=c COS=-s ;;
        2) SIN=-s COS=-c ;;
        3) SIN=-c COS=s ;;
    esac
}

atan01() { # R = atan of $1 (0..1, billionths), in billionths
    local -i t=$1 u off=0 u2 s term n
    if ((t > 267949192)); then ((u = ((t * SQ3_9 / T - T) * T) / (SQ3_9 + t), off = PI6_9)); else u=t; fi
    ((u2 = u * u / T, s = u, term = u))
    for n in 3 5 7 9 11 13 15 17 19; do ((term = -term * u2 / T, s += term / n)); done
    R=$((s + off))
}

atan2t() { # R = atan2($1, $2) in billionths of a radian; the two in the same unit
    local -i y=$1 x=$2 ay=${1#-} ax=${2#-} a
    while ((ay > 1000000000 || ax > 1000000000)); do ((ay /= 1000, ax /= 1000)); done
    if ((ay == 0 && ax == 0)); then R=0; return; fi
    if ((ay <= ax)); then atan01 $((ay * T / ax)); a=R; else atan01 $((ax * T / ay)); ((a = HPI9 - R)); fi
    ((x < 0 && (a = PI9 - a), y < 0 && (a = -a), R = a))
}

# ln and exp in trillionths (E12), the products split so that they fit 64 bits: pow() needs them to about 1e-12
declare -i E12=1000000000000

ln12() { # R = ln of $1 (> 0, trillionths), in trillionths
    local -i m=$1 k=0 a b z z2 s term n h
    if ((m <= 0)); then R=$((-50 * E12)); return; fi   # (the C: log(0), -inf)
    while ((m >= 2 * E12)); do ((m >>= 1, k++)); done
    while ((m < E12)); do ((m <<= 1, k--)); done
    ((a = m - E12, b = m + E12, z = a * 1000000 / b * 1000000 + a * 1000000 % b * 1000000 / b))
    ((z2 = z / 1000000 * z / 1000000 + z % 1000000 * z / E12, s = z, term = z))
    for n in 3 5 7 9 11 13 15 17 19 21 23 25; do
        ((term = term / 1000000 * z2 / 1000000 + term % 1000000 * z2 / E12, s += term / n))
    done
    ((R = 2 * s + k * LN2_12))
}

exp12() { # R = exp of $1 (trillionths), in trillionths
    local -i x=$1 k r e term n
    if ((x > 21 * E12)); then R=$((FAR * 10)); return; fi
    if ((x < -40 * E12)); then R=0; return; fi
    if ((x >= 0)); then ((k = (x + LN2_12 / 2) / LN2_12)); else ((k = -((-x + LN2_12 / 2) / LN2_12))); fi
    ((r = x - k * LN2_12, e = E12, term = E12))
    for n in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17; do
        ((term = (term / 1000000 * r / 1000000 + term % 1000000 * r / E12) / n, e += term))
    done
    if ((k >= 0)); then ((R = e << k)); else ((R = (e + (1 << (-k - 1))) >> -k)); fi
}

lnt() { # R = ln of $1 (> 0, billionths), in billionths
    ln12 $(($1 * 1000))
    ((R = (R >= 0 ? R + 500 : R - 500) / 1000))
}

declare -i LN1E3_12=6907755278982 LN1E6_12=13815510557964   # ln 1000, ln 1e6

expt() { # R = exp of $1 (billionths), in billionths: exp($1 - ln 1000) in trillionths
    exp12 $(($1 * 1000 - LN1E3_12))
}

powl() { # R = exp(R * $1 - $2): R a logarithm and $2 in trillionths, $1 the exponent in billionths
    local -i l=$R
    exp12 $((l / 1000000 * $1 / 1000 + l % 1000000 * $1 / T - $2))
}

fpow() { # R = $1 ** $2: $1 in millionths (> 0), the exponent $2 in billionths; R in millionths
    ln12 $(($1 * 1000000))
    powl $2 $LN1E6_12
}

tpowt() { # R = $1 ** $2, all in billionths ($1 > 0)
    ln12 $(($1 * 1000))
    powl $2 $LN1E3_12
}

fpow() { # R = $1 ** $2: $1 in millionths (> 0), the exponent $2 in billionths; R in millionths
    lnt $(($1 * 1000))
    tmul $R $2
    expt $R
    ((R = (R + 500) / 1000))
}

tmul() { # R = $1 * $2 / T, rounded, for any $1 up to 9e18 and |$2| <= 9e9
    local -i a=$1 b=$2 q r
    ((q = a / T, r = a % T, R = q * b + (r * b + (r * b >= 0 ? T / 2 : -T / 2)) / T))
}

hypt() { # R = sqrt($1^2 + $2^2): $1, $2 in millionths, R in billionths
    local -i a=${1#-} b=${2#-} n s e
    if ((a > 3000000000 || b > 3000000000)); then hyp $1 $2; ((R *= 1000)); return; fi
    ((n = a * a + b * b))
    isqrt $n
    ((s = R, e = n - s * s, R = s * 1000 + (s > 0 ? e * 500 / s : 0)))
}

hyp() { # R = sqrt($1^2 + $2^2), millionths, for any size
    local -i a=${1#-} b=${2#-} k=1
    while ((a > 3000000000 || b > 3000000000)); do ((a /= 1000, b /= 1000, k *= 1000)); done
    local -i n=$((a * a + b * b))
    isqrt $n
    ((n - R * R > R && R++, R *= k))
}

flog() { # R = ln of $1, in millionths
    lnt $(($1 * 1000))
    ((R = (R >= 0 ? R + 500 : R - 500) / 1000))
}

fmul() { R=$((($1 * $2 + ($1 * $2 >= 0 ? S / 2 : -S / 2)) / S)); }  # $1 * $2, millionths
fdiv() { R=$((($1 * S + (($1 >= 0) == ($2 >= 0) ? $2 / 2 : -$2 / 2)) / $2)); } # $1 / $2, millionths
fabs() { R=${1#-}; }

fx2s() { # STR = the millionths $1 as a decimal number
    local -i x=$1 a=${1#-}
    local sg=''
    ((x < 0)) && sg=-
    printf -v STR '%s%d.%06d' "$sg" $((a / S)) $((a % S))
}
STR=''

# ---- the random numbers: glibc's random() of type 3, which rand() is ------------------------------------------
declare -ia RS=()
declare -i RF_=3 RR_=0 RR=0 RF=0 RT=0

srand() { # srand($1): the seed, an unsigned int
    local -i seed=$(($1 & 0xffffffff)) word i hi lo
    ((seed == 0 && (seed = 1)))
    ((word = seed >= 0x80000000 ? seed - 0x100000000 : seed))
    RS[0]=$seed
    for ((i = 1; i < 31; i++)); do
        ((hi = word / 127773, lo = word % 127773, word = 16807 * lo - 2836 * hi, word < 0 && (word += 2147483647)))
        RS[i]=$word
    done
    RF_=3 RR_=0
    for ((i = 0; i < 310; i++)); do rand_; done
}

rand_() { # RR = rand()
    ((RS[RF_] = (RS[RF_] + RS[RR_]) & 0xffffffff, RR = RS[RF_] >> 1,
      ++RF_ >= 31 ? (RF_ = 0, RR_++) : (++RR_ >= 31 && (RR_ = 0))))
}

rnd() { # Rand(): RR = rand(); RR/2^31 in millionths (RF) and billionths (RT), rounded
    rand_
    ((RF = (RR * S + (1 << 30)) >> 31, RT = (RR * T + (1 << 30)) >> 31))
}

rlt() { rnd; ((RR * S < $1 * 2147483648)); }    # Rand() < $1 (millionths)
rle() { rnd; ((RR * S <= $1 * 2147483648)); }   # Rand() <= $1
rgt() { rnd; ((RR * S > $1 * 2147483648)); }    # Rand() > $1
rge() { rnd; ((RR * S >= $1 * 2147483648)); }   # Rand() >= $1
irnd() { rnd; R=$((RR * $1 >> 31)); }          # (int)(Rand()*$1), $1 an integer

expran() { # R = -$1*log(1e-7 + Rand()), millionths
    rnd
    lnt $(((RR * T >> 31) + 100))
    ((R = -$1 * R / T))
}

randomize() { local t; printf -v t '%(%s)T' -1; srand "${SST_SEED:-$t}"; }
srand 1   # (glibc's rand() before any srand())

# ---- the characters of the quadrant, the devices, the events ------------------------------------------------
declare -i IHR=82 IHK=75 IHC=67 IHS=83 IHSTAR=42 IHP=80 IHB=66 IHBLANK=32 IHDOT=46 IHQUEST=63 IHE=69 IHF=70
declare -i IHT=84 IHWEB=35 IHGREEN=71 IHYELLOW=89 IHRED=82 IHDOCKED=68 IHX=88
declare -a CH=()
for c in R K C S '*' P B ' ' . '?' E F T '#' G Y D X; do printf -v i '%d' "'$c"; CH[i]=$c; done
declare -i SNOVICE=1 SFAIR=2 SGOOD=3 SEXPERT=4 SEMERITUS=5
declare -i ndevice=15 PLNETMAX=10 NEVENTS=8 phasefac=2000000 ALGERON=2311
declare -i DSRSENS=1 DLRSENS=2 DPHASER=3 DPHOTON=4 DLIFSUP=5 DWARPEN=6 DIMPULS=7 DSHIELD=8 DRADIO=9 DSHUTTL=10
declare -i DCOMPTR=11 DTRANSP=12 DSHCTRL=13 DDRAY=14 DDSP=15
declare -i FSPY=0 FSNOVA=1 FTBEAM=2 FSNAP=3 FBATTAK=4 FCDBAS=5 FSCMOVE=6 FSCDBAS=7 FDSPROB=8
device=('' 'S. R. Sensors' 'L. R. Sensors' 'Phasers' 'Photon Tubes' 'Life Support' 'Warp Engines'
        'Impulse Engines' 'Shields' 'Subspace Radio' 'Shuttle Craft' 'Computer' 'Transporter' 'Shield Control'
        'Death Ray' 'D. S. Probe')
# the ends of finish()
declare -i FWON=0 FDEPLETE=1 FLIFESUP=2 FNRG=3 FBATTLE=4 FNEG3=5 FNOVA=6 FSNOVAED=7 FABANDN=8 FDILITHIUM=9
declare -i FMATERIALIZE=10 FPHASER=11 FLOST=12 FMINING=13 FDPLANET=14 FPNOVA=15 FSSC=16 FSTRACTOR=17 FDRAY=18
declare -i FTRIBBLE=19 FHOLE=20
declare -i IHEOL=0 IHALPHA=1 IHREAL=2

# ---- the state: the C's d (what a time warp takes back), its snapshot, and the rest ---------------------------
# A square of the galaxy or of the quadrant [x][y] is the element x*16+y.
D_SCALARS='snap remkl remcom rembase starkl basekl killk killc isx isy nscrem nromkl nromrem nsckill nplankl date remres remtime'
D_ARRAYS='galaxy cx cy baseqx baseqy newstuf plx ply plclass plcrys plknown'
A_SCALARS='inkling inbase incom instar intorps condit torps ship quadx quady sectx secty length skill basex basey
 klhere comhere casual nhelp nkinks ididit gamewon alive justin alldone shldchg thingx thingy plnetx plnety inorbit
 landed iplnet imine inplan nenhere ishere neutz irhere icraft ientesc iscraft isatb iscate iattak icrystl tourn
 thawed batx baty ithere ithx ithy iseenit probecx probecy proben isarmed nprobes inresor intime inenrg inshld
 inlsr indate energy shield shldup warpfac wfacsq lsupres dist direc Time docfac resting damfac stdamtim cryprob
 probex probey probeinx probeiny'
OTHER_ARRAYS='quad kx ky starch kpower kdist kavgd damage future'   # (kdist, kavgd: billionths)
for v in $D_SCALARS; do declare -i "d_$v=0" "s_$v=0"; done
for v in $A_SCALARS; do declare -i "$v=0"; done
for v in $D_ARRAYS; do declare -ia "d_$v=()" "s_$v=()"; done
for v in $OTHER_ARRAYS; do declare -ia "$v=()"; done
declare -i iscore=0 iskill=0 perdate=0 aaitem=0 fromcommandline=0
citem='' passwd=''

clear_state() { # every array of the game to zeros
    local -i i
    for ((i = 0; i < 171; i++)); do
        d_galaxy[i]=0 d_newstuf[i]=0 quad[i]=$IHDOT starch[i]=0
    done
    for ((i = 0; i <= 20; i++)); do kx[i]=0 ky[i]=0 kpower[i]=0 kdist[i]=0 kavgd[i]=0; done
    for ((i = 0; i <= 10; i++)); do
        d_cx[i]=0 d_cy[i]=0 d_plx[i]=0 d_ply[i]=0 d_plclass[i]=0 d_plcrys[i]=0 d_plknown[i]=0
    done
    for ((i = 0; i <= 5; i++)); do d_baseqx[i]=0 d_baseqy[i]=0; done
    for ((i = 0; i <= ndevice; i++)); do damage[i]=0; done
    for ((i = 0; i <= NEVENTS; i++)); do future[i]=0; done
}

acopy() { # acopy SRC DST: the array DST becomes a copy of SRC
    local -n src_=$1 dst_=$2
    local i
    dst_=()
    for i in "${!src_[@]}"; do dst_[i]=${src_[i]}; done
}

snapshot() { # snapsht = d
    local v
    for v in $D_SCALARS; do eval "s_$v=\$d_$v"; done
    for v in $D_ARRAYS; do acopy "d_$v" "s_$v"; done
}

restore_snapshot() { # d = snapsht
    local v
    for v in $D_SCALARS; do eval "d_$v=\$s_$v"; done
    for v in $D_ARRAYS; do acopy "s_$v" "d_$v"; done
}

# ---- the typing out: prout, proutn, skip, and the pages ------------------------------------------------------
declare -i linecount=0

getch() { # a key, as the C's getch() (no echo, no Enter)
    local k
    IFS= read -rsn1 k || the_end
}

pause() {
    printf '\n'
    if (($1 == 1)); then
        if ((skill > SFAIR)); then prout "[ANNOUNCEMENT ARRIVING...]"
        else prout "[IMPORTANT ANNOUNCEMENT ARRIVING -- HIT SPACE BAR TO CONTINUE]"; fi
        getch
    else
        if ((skill > SFAIR)); then proutn "[CONTINUE?]"; else proutn "[HIT SPACE BAR TO CONTINUE]"; fi
        getch
        proutn $'\r                           \r'
    fi
    (($1 != 0)) && clearscreen
    linecount=0
}

skip() {
    local -i i=$1
    while ((i-- > 0)); do
        if ((++linecount >= 23)); then pause 0; else printf '\n'; fi
    done
}

proutn() { printf '%s' "$1"; }
prout() { printf '%s' "$1"; skip 1; }

prouts() { # types slowly
    local s=$1
    local -i i
    if ((QUICK)); then printf '%s' "$s"; return; fi
    for ((i = 0; i < ${#s}; i++)); do
        snore_us 50000
        printf '%s' "${s:i:1}"
    done
}

clearscreen() { proutn $'\e[2J\e[0;0H'; }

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

cramf() { # cramf X W D: X (millionths) as printf's %W.Df
    local s
    fx2s $1
    printf -v s '%*.*f' $2 $3 "$STR"
    printf '%s' "$s"
}

cramt() { # cramt X W D: X in billionths, as printf's %W.Df
    local s a=${1#-} sg=''
    (($1 < 0)) && sg=-
    printf -v s '%s%d.%09d' "$sg" $((a / T)) $((a % T))
    printf -v s '%*.*f' $2 $3 "$s"
    printf '%s' "$s"
}

crami() { printf '%*d' $2 $1; }

the_end() { printf '\n'; exit 0; }   # (the input ended)

# ---- the reading: scan(), as the C's, a line at a time and a word or a number at a time ----------------------
LINE='' PENDING=''
declare -i LP=0 KEY=0

chew() { linecount=0 LP=0; LINE=''; }
chew2() { linecount=0 LP=1; LINE=''; }   # IHEOL next time

scan() { # KEY (and the return value): IHEOL, IHALPHA (citem) or IHREAL (aaitem)
    local rest num ip fr sg v
    linecount=0 aaitem=0
    citem=''
    if ((LP >= ${#LINE})); then
        if ((LP != 0)); then chew; KEY=$IHEOL; return $KEY; fi
        if [[ -n $PENDING ]]; then LINE=$PENDING PENDING=''
        else IFS= read -r LINE || { [[ -n $LINE ]] || the_end; }; fi
        if ((${#LINE} > 127)); then PENDING=${LINE:127} LINE=${LINE:0:127}; fi
        LP=0
    fi
    while [[ ${LINE:LP:1} == ' ' ]]; do ((LP++)); done
    if ((LP >= ${#LINE})); then chew; KEY=$IHEOL; return $KEY; fi
    rest=${LINE:LP}
    if [[ $rest == [0-9+.-]* ]]; then
        if [[ $rest =~ ^[+-]?([0-9]+\.?[0-9]*|\.[0-9]+)([eE][+-]?[0-9]+)? ]]; then
            num=${BASH_REMATCH[0]}
            ((LP += ${#num}))
            printf -v v '%.6f' "$num"
            sg=1; [[ $v == -* ]] && sg=-1 v=${v#-}
            ip=${v%.*} fr=${v#*.}
            if ((${#ip} > 12)); then aaitem=$((sg * 1000000000000 * S))
            else aaitem=$((sg * (10#$ip * S + 10#$fr))); fi
            KEY=$IHREAL; return $KEY
        fi
        LP=0 LINE=''   # invalid numbers are ignored
        KEY=$IHEOL; return $KEY
    fi
    rest=${rest%% *}
    ((LP += ${#rest}))
    rest=${rest:0:9}
    citem=${rest,,}
    KEY=$IHALPHA; return $KEY
}

isit() { [[ -n $citem && $1 == "$citem"* ]]; }   # citem is the beginning of $1

ja() {
    chew
    while :; do
        scan
        chew
        [[ $citem == y* ]] && return 0
        [[ $citem == n* ]] && return 1
        proutn 'Please answer with "Y" or "N":'
    done
}

huh() { chew; skip 1; prout "Beg your pardon, Captain?"; }

cramen() {
    local s
    case $1 in
        $IHR) s=Romulan ;; $IHK) s=Klingon ;; $IHC) s=Commander ;; $IHS) s=Super-commander ;;
        $IHSTAR) s=Star ;; $IHP) s=Planet ;; $IHB) s=Starbase ;; $IHBLANK) s="Black hole" ;;
        $IHT) s=Tholean ;; $IHWEB) s="Tholean web" ;; *) s="Unknown??" ;;
    esac
    proutn "$s"
}

cramlc() { # cramlc KEY X Y
    if (($1 == 1)); then proutn " Quadrant"; elif (($1 == 2)); then proutn " Sector"; fi
    proutn " "; crami $2 1; proutn " - "; crami $3 1
}

crmena() { # crmena I ENEMY KEY X Y
    (($1 == 1)) && proutn "***"
    cramen $2; proutn " at"; cramlc $3 $4 $5
}

crmshp() {
    case $ship in $IHE) proutn Enterprise ;; $IHF) proutn "Faerie Queene" ;; *) proutn "Ship???" ;; esac
}

stars() { prouts "******************************************************"; skip 1; }

iran8() { irnd 8; I1=$((R + 1)); irnd 8; I2=$((R + 1)); }     # I1, I2: 1..8
iran10() { irnd 10; I1=$((R + 1)); irnd 10; I2=$((R + 1)); }  # I1, I2: 1..10
declare -i I1=0 I2=0

# ---- sst.c: the commands ---------------------------------------------------------------------------------------
commands=(srscan lrscan phasers photons move shields dock damages chart impulse rest warp status sensors orbit
    transport mine crystals shuttle planets request report computer commands emexit probe cloak capture score
    abandon destruct freeze deathray debug call quit help)
declare -i NUMCOMMANDS=${#commands[@]}

listCommands() {
    prout "   SRSCAN    MOVE      PHASERS   CALL
   STATUS    IMPULSE   PHOTONS   ABANDON
   LRSCAN    WARP      SHIELDS   DESTRUCT
   CHART     REST      DOCK      QUIT
   DAMAGES   REPORT    SENSORS   ORBIT
   TRANSPORT MINE      CRYSTALS  SHUTTLE
   PLANETS   REQUEST   DEATHRAY  FREEZE
   COMPUTER  EMEXIT    PROBE     COMMANDS"
    proutn "   "
    (($1)) && proutn "HELP     "
    prout ""
}

helpme() { # HELP <command>: its section of sst.doc
    local -i i j key
    local cmdbuf linebuf doc fd
    scan; key=$KEY
    while :; do
        if ((key == IHEOL)); then proutn "Help on what command?"; scan; key=$KEY; fi
        ((key == IHEOL)) && return
        for ((i = 0; i < NUMCOMMANDS; i++)); do [[ ${commands[i]} == "$citem" ]] && break; done
        ((i != NUMCOMMANDS)) && break
        skip 1
        prout "Valid commands:"
        listCommands 0
        key=$IHEOL
        chew
        skip 1
    done
    if ((i == 23)); then cmdbuf=" ABBREV"; else cmdbuf="  Mnemonic:  ${commands[i]^^}"; fi
    doc=sst.doc
    [[ -r $doc ]] || doc=$SSTDIR/almy.doc
    if [[ ! -r $doc ]]; then
        prout 'Spock-  "Captain, that information is missing from the'
        prout '   computer. You need to find SST.DOC and put it in the'
        prout '   current directory."'
        return
    fi
    exec {fd}< "$doc"   # (not on stdin: a page's key is read from there)
    {
        while :; do
            if ! IFS= read -r -u $fd linebuf; then
                prout "Spock- \"Captain, there is no information on that command.\""
                exec {fd}<&-
                return
            fi
            linebuf=${linebuf%$'\r'}
            [[ ${linebuf:0:${#cmdbuf}} == "$cmdbuf" ]] && break
        done
        skip 1
        prout "Spock- \"Captain, I've found the following information:\""
        skip 1
        while :; do
            [[ ${linebuf:0:1} == $'\f' ]] || prout "$linebuf"
            IFS= read -r -u $fd linebuf || break
            linebuf=${linebuf%$'\r'}
            [[ $linebuf == *'******'* ]] && break
        done
    }
    exec {fd}<&-
}

makemoves() {
    local -i i hitme
    while :; do # command loop
        hitme=0 justin=0 Time=0 i=-1
        while :; do # get a command
            chew
            skip 1
            proutn "COMMAND> "
            scan
            ((KEY == IHEOL)) && continue
            for ((i = 0; i < 29; i++)); do isit "${commands[i]}" && break; done  # abbreviations: the first 29
            ((i < 29)) && break
            for (( ; i < NUMCOMMANDS; i++)); do [[ ${commands[i]} == "$citem" ]] && break; done
            ((i < NUMCOMMANDS && i != 26 && i != 27 && i != 28 && i != 33)) && break
            if ((skill <= SFAIR)); then
                prout "UNRECOGNIZED COMMAND. LEGAL COMMANDS ARE:"
                listCommands 1
            else
                prout "UNRECOGNIZED COMMAND."
            fi
        done
        case $i in
            0) srscan 1 ;;
            1) lrscan ;;
            2) phasers; ((ididit)) && hitme=1 ;;
            3) photon; ((ididit)) && hitme=1 ;;
            4) warp 1 ;;
            5) sheild 1; if ((ididit)); then attack 2; shldchg=0; fi ;;
            6) dock ;;
            7) dreprt ;;
            8) chart 0 ;;
            9) impuls ;;
            10) waiting; ((ididit)) && hitme=1 ;;
            11) setwrp ;;
            12) srscan 3 ;;
            13) sensor ;;
            14) orbit; ((ididit)) && hitme=1 ;;
            15) beam ;;
            16) mine; ((ididit)) && hitme=1 ;;
            17) usecrystals ;;
            18) shuttle; ((ididit)) && hitme=1 ;;
            19) preport ;;
            20) srscan 2 ;;
            21) report 0 ;;
            22) eta ;;
            23) listCommands 1 ;;
            24) clearscreen; freeze 1; exit 1 ;;   # emergency exit: hide the screen, save, quit
            25) probe ;;
            29) abandn ;;
            30) dstrct ;;
            31) freeze 0; ((skill > SGOOD)) && prout "WARNING--Frozen games produce no plaques!" ;;
            32) deathray; ((ididit)) && hitme=1 ;;
            34) help ;;
            35) alldone=1 ;;
            36) helpme ;;
        esac
        while :; do
            ((alldone)) && break
            if ((Time != 0)); then events; ((alldone)) && break; fi
            if ((d_galaxy[quadx * 16 + quady] == 1000)); then atover 0; continue; fi
            ((nenhere == 0)) && movetho
            if ((hitme && justin == 0)); then
                attack 2
                ((alldone)) && break
                if ((d_galaxy[quadx * 16 + quady] == 1000)); then atover 0; hitme=1; continue; fi
            fi
            break
        done
        ((alldone)) && break
    done
}

main() {
    prelim
    if (($# > 0)); then
        fromcommandline=1
        LINE="$* " LP=0
    fi
    while :; do # play a game
        setup
        if ((alldone)); then score 0; alldone=0; else makemoves; fi
        skip 2
        stars
        skip 1
        if ((tourn && alldone)); then
            printf 'Do you want your score recorded?'
            if ja; then chew2; freeze 0; fi
        fi
        printf 'Do you want to play again?'
        ja || break
    done
    skip 1
    prout "May the Great Bird of the Galaxy roost upon your home planet."
}

# ---- setup.c ---------------------------------------------------------------------------------------------------
prelim() {
    skip 2
    prout "-SUPER- STAR TREK"
    skip 1
    prout "Latest update-21 Sept 78"
    skip 1
}

SAVED_VARS="$A_SCALARS"
freeze() { # freeze BOSS: the game into a file (BOSS: emsave.trk)
    local -i key
    local f v i line
    if (($1)); then f=emsave.trk
    else
        scan; key=$KEY
        if ((key == IHEOL)); then proutn "File name(9 characters maximum): "; scan; key=$KEY; fi
        if ((key != IHALPHA)); then huh; return; fi
        chew
        f=$citem
        [[ $f == *.* ]] || f+=.trk
        citem=$f
    fi
    {
        echo "SST-BASH-1"
        for v in $D_SCALARS; do eval "echo \"d_$v \$d_$v\""; eval "echo \"s_$v \$s_$v\""; done
        for v in $D_ARRAYS; do
            for a in "d_$v" "s_$v"; do
                local -n arr_=$a
                line="$a"
                for i in "${!arr_[@]}"; do line+=" $i:${arr_[i]}"; done
                echo "$line"
                unset -n arr_
            done
        done
        for v in $OTHER_ARRAYS; do
            local -n arr_=$v
            line="$v"
            for i in "${!arr_[@]}"; do line+=" $i:${arr_[i]}"; done
            echo "$line"
            unset -n arr_
        done
        for v in $A_SCALARS; do eval "echo \"$v \$$v\""; done
        echo "passwd $passwd"
    } 2> /dev/null > "$f" || { proutn "Can't freeze game as file "; proutn "$f"; skip 1; return; }
}

thaw() {
    local -i key
    local f name rest e ok=1
    local -A known=()
    passwd=''
    scan; key=$KEY
    if ((key == IHEOL)); then proutn "File name: "; scan; key=$KEY; fi
    if ((key != IHALPHA)); then huh; return; fi
    chew
    f=$citem
    [[ $f == *.* ]] || f+=.trk
    citem=$f
    if [[ ! -r $f ]] || ! { IFS= read -r name < "$f" && [[ $name == SST-BASH-1 ]]; }; then
        proutn "Can't find game file "; proutn "$f"; skip 1; return
    fi
    for v in $D_SCALARS; do known[d_$v]=s known[s_$v]=s; done
    for v in $A_SCALARS; do known[$v]=s; done
    for v in $D_ARRAYS; do known[d_$v]=a known[s_$v]=a; done
    for v in $OTHER_ARRAYS; do known[$v]=a; done
    {
        IFS= read -r name
        while read -r name rest; do
            if [[ $name == passwd ]]; then passwd=$rest; continue; fi
            case ${known[$name]:-} in
                s) [[ $rest =~ ^-?[0-9]+$ ]] && printf -v "$name" '%s' "$rest" ;;
                a)
                    local -n arr_=$name
                    arr_=()
                    for e in $rest; do
                        [[ $e =~ ^([0-9]+):(-?[0-9]+)$ ]] && arr_[BASH_REMATCH[1]]=${BASH_REMATCH[2]}
                    done
                    unset -n arr_
                    ;;
            esac
        done
    } < "$f"
}

abandn() {
    local -i nb l
    chew
    if ((condit == IHDOCKED)); then
        if ((ship != IHE)); then prout "You cannot abandon Ye Faerie Queene."; return; fi
    else
        # must take the shuttle craft to exit
        if ((damage[DSHUTTL] == -S)); then prout "Ye Faerie Queene has no shuttle craft."; return; fi
        if ((damage[DSHUTTL] < 0)); then prout "Shuttle craft now serving Big Mac's."; return; fi
        if ((damage[DSHUTTL] > 0)); then prout "Shuttle craft damaged."; return; fi
        if ((landed == 1)); then prout "You must be aboard the Enterprise."; return; fi
        if ((iscraft != 1)); then prout "Shuttle craft not currently available."; return; fi
        skip 1
        prouts "***ABANDON SHIP!  ABANDON SHIP!"
        skip 1
        prouts "***ALL HANDS ABANDON SHIP!"
        skip 2
        prout "Captain and crew escape in shuttle craft."
        prout "Remainder of ship's complement beam down"
        prout "to nearest habitable planet."
        if ((d_rembase == 0)); then finish $FABANDN; return; fi   # oops! no place to go...
        # if at least one base left, give 'em the Faerie Queene
        skip 1
        icrystl=0 nprobes=0   # the crystals are lost; no probes
        prout "You are captured by Klingons and released to"
        prout "the Federation in a prisoner-of-war exchange."
        irnd $d_rembase; nb=$((R + 1))
        # set up the quadrant and put the FQ next to the base
        if ((quadx != d_baseqx[nb] || quady != d_baseqy[nb])); then
            quadx=${d_baseqx[nb]} quady=${d_baseqy[nb]} sectx=5 secty=5
            newqad 1
        fi
        while :; do # next to the base by trial and error
            quad[sectx * 16 + secty]=$IHDOT
            for ((l = 1; l <= 10; l++)); do
                irnd 3; sectx=$((R - 1 + basex))
                irnd 3; secty=$((R - 1 + basey))
                ((sectx >= 1 && sectx <= 10 && secty >= 1 && secty <= 10 && quad[sectx * 16 + secty] == IHDOT)) && break
            done
            ((l < 11)) && break   # found a spot
            sectx=5 secty=5
            newqad 1
        done
    fi
    # a new commission
    ship=$IHF; quad[sectx * 16 + secty]=$ship
    prout "Starfleet puts you in command of another ship,"
    prout "the Faerie Queene, which is antiquated but,"
    prout "still useable."
    ((icrystl != 0)) && prout "The dilithium crystals have been moved."
    imine=0 iscraft=0   # the Galileo disappears
    # resupply the ship
    condit=$IHDOCKED
    for ((l = 1; l <= ndevice; l++)); do damage[l]=0; done
    damage[DSHUTTL]=$((-S))
    energy=$((3000 * S)) inenrg=$((3000 * S))
    shield=$((1250 * S)) inshld=$((1250 * S))
    torps=6 intorps=6
    lsupres=$((3 * S)) inlsr=$((3 * S))
    shldup=0
    warpfac=$((5 * S)) wfacsq=$((25 * S))
}

setup() {
    local -i i j krem klumper ix iy k contflag distq klump q
    alldone=0 gamewon=0
    # decide how many of everything
    choose && return   # a frozen game
    # prepare the Enterprise
    ship=$IHE
    energy=$((5000 * S)) inenrg=$((5000 * S))
    shield=$((2500 * S)) inshld=$((2500 * S))
    shldchg=0 shldup=0
    inlsr=$((4 * S)) lsupres=$((4 * S))
    iran8; quadx=I1 quady=I2
    iran10; sectx=I1 secty=I2
    torps=10 intorps=10
    irnd 3; nprobes=$((R + 2))   # 2-4 of these wonders
    warpfac=$((5 * S)) wfacsq=$((25 * S))
    for ((i = 0; i <= ndevice; i++)); do damage[i]=0; done
    # assorted game parameters
    batx=0 baty=0
    irnd 31; d_date=$(((R + 20) * 100 * S)) indate=$d_date
    d_killk=0 d_killc=0 nkinks=0 nhelp=0 resting=0 casual=0 d_nromkl=0
    isatb=0 iscate=0 imine=0 icrystl=0 icraft=0 d_nsckill=0 d_nplankl=0 d_starkl=0
    iscraft=1
    landed=-1
    alive=1
    docfac=250000
    for ((i = 1; i <= 8; i++)); do for ((j = 1; j <= 8; j++)); do d_newstuf[i * 16 + j]=0 starch[i * 16 + j]=0; done; done
    # the times of the events
    expran $((intime / 2)); future[FSNOVA]=$((d_date + R))
    expran $((3 * intime / 2 / d_remcom)); future[FTBEAM]=$((d_date + R))
    rnd; future[FSNAP]=$((d_date + S + (RT + 500) / 1000))   # an early snapshot
    expran $((3 * intime / 10)); future[FBATTAK]=$((d_date + R))
    future[FCDBAS]=$FAR
    future[FSCMOVE]=$((d_nscrem ? d_date + 277700 : FAR))
    future[FSCDBAS]=$FAR
    future[FDSPROB]=$FAR
    # the star chart works
    stdamtim=$FAR
    # stars in the galaxy
    instar=0
    for ((i = 1; i <= 8; i++)); do
        for ((j = 1; j <= 8; j++)); do
            irnd 9; ((k = R + 1, instar += k, d_galaxy[i * 16 + j] = k))
        done
    done
    # star bases
    for ((i = 1; i <= inbase; i++)); do
        while :; do
            while :; do iran8; ix=I1 iy=I2; ((d_galaxy[ix * 16 + iy] >= 10)) || break; done
            contflag=0
            for ((j = i - 1; j > 0; j--)); do # an improved placement, to spread out the bases
                ((distq = (ix - d_baseqx[j]) ** 2 + (iy - d_baseqy[j]) ** 2))
                if ((distq < 6 * (6 - inbase))) && rlt 750000; then contflag=1; break; fi
            done
            ((contflag)) || break
        done
        d_baseqx[i]=$ix d_baseqy[i]=$iy
        starch[ix * 16 + iy]=-1
        ((d_galaxy[ix * 16 + iy] += 10))
    done
    # ordinary Klingon battle cruisers
    ((krem = inkling - incom - d_nscrem, klumper = skill * (9 - length) / 4 + 1))
    ((klumper > 9 && (klumper = 9)))   # no more than 9 in a quadrant
    while :; do
        rnd   # klump = (1.0 - r*r)*klumper, to the last bit
        ((q = (1 << 62) - RR * RR, klump = (klumper * (q >> 31) + (klumper * (q & 0x7fffffff) >> 31)) >> 31))
        ((klump > krem && (klump = krem)))
        ((krem -= klump, klump *= 100))
        while :; do iran8; ix=I1 iy=I2; ((d_galaxy[ix * 16 + iy] + klump >= 1000)) || break; done
        ((d_galaxy[ix * 16 + iy] += klump))
        ((krem > 0)) || break
    done
    # Klingon commander ships
    for ((i = 1; i <= incom; i++)); do
        while :; do
            while :; do
                iran8; ix=I1 iy=I2
                if ((d_galaxy[ix * 16 + iy] < 99)) && rlt 750000; then continue; fi
                ((d_galaxy[ix * 16 + iy] > 899)) && continue
                break
            done
            for ((j = 1; j < i; j++)); do ((d_cx[j] == ix && d_cy[j] == iy)) && break; done
            ((j < i)) || break
        done
        ((d_galaxy[ix * 16 + iy] += 100))
        d_cx[i]=$ix d_cy[i]=$iy
    done
    # planets
    for ((i = 1; i <= inplan; i++)); do
        while :; do iran8; ix=I1 iy=I2; ((d_newstuf[ix * 16 + iy] > 0)) || break; done
        d_newstuf[ix * 16 + iy]=1
        d_plx[i]=$ix d_ply[i]=$iy
        irnd 3; d_plclass[i]=$((R + 1))   # class M, N or O
        rnd; d_plcrys[i]=$((RR * 3 >> 32))   # (int)(1.5*Rand()): 1 in 3 have crystals
        d_plknown[i]=0
    done
    # Romulans
    for ((i = 1; i <= d_nromrem; i++)); do iran8; ((d_newstuf[I1 * 16 + I2] += 10)); done
    # the Super-commander
    if ((d_nscrem > 0)); then
        while :; do iran8; ix=I1 iy=I2; ((d_galaxy[ix * 16 + iy] >= 900)) || break; done
        d_isx=$ix d_isy=$iy
        ((d_galaxy[ix * 16 + iy] += 100))
    fi
    # the thing (none in a tournament game: thingx == -1)
    if rlt 100000 && ((thingx != -1)); then iran8; thingx=I1 thingy=I2; else thingx=0 thingy=0; fi
    skip 3
    d_snap=0
    if ((skill == SNOVICE)); then
        printf 'It is stardate %d. The Federation is being attacked by\n' $((d_date / S))
        printf 'a deadly Klingon invasion force. As captain of the United\n'
        printf 'Starship U.S.S. Enterprise, it is your mission to seek out\n'
        printf 'and destroy this invasion force of %d battle cruisers.\n' $inkling
        printf 'You have an initial allotment of %d stardates to complete\n' $((intime / S))
        printf 'your mission.  As you proceed you may be given more time.\n\n'
        printf 'You will have %d supporting starbases.\n' $inbase
        printf 'Starbase locations-  '
    else
        printf 'Stardate %d.\n\n%d Klingons,\nan unknown number of Romulans\n' $((d_date / S)) $inkling
        ((d_nscrem)) && printf 'and one (GULP) Super-Commander.\n'
        printf '%d stardates\n%d starbases in  ' $((intime / S)) $inbase
    fi
    for ((i = 1; i <= inbase; i++)); do
        cramlc 0 ${d_baseqx[i]} ${d_baseqy[i]}
        ((i < inbase)) && proutn "  "
    done
    skip 2
    proutn "The Enterprise is currently in"
    cramlc 1 $quadx $quady
    proutn " "
    cramlc 2 $sectx $secty
    skip 2
    prout "Good Luck!"
    ((d_nscrem)) && proutn "  YOU'LL NEED IT."
    skip 1
    newqad 0
    ((nenhere)) && shldup=1
    [[ $TESTMODE == setup ]] && dump_state   # (sst/tools/almy)
    ((neutz)) && attack 0   # bad luck to start in a Romulan Neutral Zone
}

dump_state() { # for sst/tools/almy: the state after setup, then exit
    local -i i j
    local l
    echo "pos $quadx $quady $sectx $secty"
    echo "counts $inkling $incom $inbase $inplan $d_nromrem $d_nscrem $d_remkl $d_remcom $nprobes $instar"
    echo "time $d_date $intime $d_remres ${future[1]} ${future[2]} ${future[3]} ${future[4]} ${future[6]}"
    l=''; for ((i = 1; i <= 8; i++)); do for ((j = 1; j <= 8; j++)); do l+=" ${d_galaxy[i * 16 + j]}"; done; done; echo "galaxy$l"
    l=''; for ((i = 1; i <= 8; i++)); do for ((j = 1; j <= 8; j++)); do l+=" ${d_newstuf[i * 16 + j]}"; done; done; echo "newstuf$l"
    l=''; for ((i = 1; i <= inbase; i++)); do l+=" ${d_baseqx[i]},${d_baseqy[i]}"; done; echo "bases$l"
    l=''; for ((i = 1; i <= d_remcom; i++)); do l+=" ${d_cx[i]},${d_cy[i]}"; done; echo "coms$l"
    echo "sc $d_isx $d_isy thing $thingx $thingy tholian $ithere $ithx $ithy"
    l=''; for ((i = 1; i <= inplan; i++)); do l+=" ${d_plx[i]},${d_ply[i]},${d_plclass[i]},${d_plcrys[i]}"; done; echo "planets$l"
    l=''; for ((i = 1; i <= 10; i++)); do for ((j = 1; j <= 10; j++)); do l+="${CH[quad[i * 16 + j]]}"; done; done; echo "quad $l"
    l=''; for ((i = 1; i <= nenhere; i++)); do l+=" ${kx[i]},${ky[i]},${kpower[i]},$(((kdist[i] + 500) / 1000))"; done; echo "enemies$l"
    exit 0
}

choose() { # 0 (true): a frozen game was thawed
    local -i r
    tourn=0 thawed=0 skill=0 length=0
    while :; do
        if ((fromcommandline)); then fromcommandline=0   # the first answers may come from the command line
        else proutn "Would you like a regular, tournament, or frozen game?"; fi
        scan
        [[ -z $citem ]] && continue
        if isit tournament; then
            while scan; ((KEY == IHEOL)); do proutn "Type in tournament number-"; done
            if ((aaitem == 0)); then chew; continue; fi   # no blank entry
            tourn=$((aaitem / S))
            thingx=-1
            srand $tourn
            break
        fi
        if isit frozen; then
            thaw
            chew
            [[ -z $passwd ]] && continue
            randomize
            rnd; rnd; rnd; rnd
            ((alldone)) || thawed=1   # no plaque if not finished
            report 1
            return 0
        fi
        if isit regular; then
            skip 2
            randomize
            rnd; rnd; rnd; rnd
            break
        fi
        proutn 'What is "'; proutn "$citem"; prout '"?'
        chew
    done
    while ((length == 0 || skill == 0)); do
        if scan; ((KEY == IHALPHA)); then
            if isit short; then length=1
            elif isit medium; then length=2
            elif isit long; then length=4
            elif isit novice; then skill=SNOVICE
            elif isit fair; then skill=SFAIR
            elif isit good; then skill=SGOOD
            elif isit expert; then skill=SEXPERT
            elif isit emeritus; then skill=SEMERITUS
            else proutn 'What is "'; proutn "$citem"; prout '"?'; fi
        else
            chew
            if ((length == 0)); then proutn "Would you like a Short, Medium, or Long game? "
            elif ((skill == 0)); then proutn "Are you a Novice, Fair, Good, Expert, or Emeritus player?"; fi
        fi
    done
    while :; do
        scan
        passwd=$citem
        chew
        [[ -n $passwd ]] && break
        proutn "Please type in a secret password (9 characters maximum)-"
    done
    # the parameters give the initial values of things
    damfac=$((S / 2 * skill))
    irnd 3; d_rembase=$((R + 2))
    inbase=$d_rembase
    irnd $((PLNETMAX / 2 + 1)); inplan=$((PLNETMAX / 2 + R))
    irnd $skill; d_nromrem=$((2 * skill + R))
    d_nscrem=$((skill > SFAIR ? 1 : 0))
    d_remtime=$((7 * S * length))
    intime=$d_remtime
    rnd; d_remkl=$((2 * intime / S * (((skill + 1) * T - 2 * RT) * skill / 10 + 150000000) / T))
    inkling=$d_remkl   # the Klingons count the commanders and the SC
    rnd; incom=$((skill + (inkling * RR >> 35)))   # skill + 0.0625*inkling*Rand()
    d_remcom=$((incom < 10 ? incom : 10))
    incom=$d_remcom
    d_remres=$(((inkling + 4 * incom) * intime))
    inresor=$d_remres
    ((inkling > 50)) && { ((d_rembase += 1)); inbase=$d_rembase; }
    return 1
}

dropin() { # dropin WHAT: into an empty sector at random; I1, I2 its place
    while :; do iran10; ((quad[I1 * 16 + I2] != IHDOT)) || break; done
    quad[I1 * 16 + I2]=$1
}

newcnd() {
    condit=$IHGREEN
    ((energy < 1000 * S)) && condit=$IHYELLOW
    ((d_galaxy[quadx * 16 + quady] > 99 || d_newstuf[quadx * 16 + quady] > 9)) && condit=$IHRED
}

newqad() { # newqad SHUTUP
    local -i quadnum=${d_galaxy[quadx * 16 + quady]} newnum=${d_newstuf[quadx * 16 + quady]} i j ix=0 iy=0 nplan
    iattak=1 justin=1 basex=0 basey=0 klhere=0 comhere=0 plnetx=0 plnety=0 ishere=0 irhere=0 iplnet=0
    nenhere=0 neutz=0 inorbit=0 landed=-1 ientesc=0 ithere=0 iseenit=0
    if ((iscate)); then iscate=0 ientesc=1; fi   # an attempt to escape the Super-commander, so tbeam back!
    for ((i = 1; i <= 10; i++)); do for ((j = 1; j <= 10; j++)); do quad[i * 16 + j]=$IHDOT; done; done
    ((quadnum > 999)) && return   # a supernova
    ((klhere = quadnum / 100, irhere = newnum / 10, nplan = newnum % 10, nenhere = klhere + irhere))
    quad[sectx * 16 + secty]=$ship
    # a Tholian?
    local -i tho=0
    if ((skill < SGOOD)); then rle 20000 && tho=1
    elif ((skill == SGOOD)); then rle 50000 && tho=1
    else rle 80000 && tho=1; fi
    if ((tho)); then
        while :; do
            if rgt 500000; then ithx=10; else ithx=1; fi
            if rgt 500000; then ithy=10; else ithy=1; fi
            ((quad[ithx * 16 + ithy] != IHDOT)) || break
        done
        quad[ithx * 16 + ithy]=$IHT
        ithere=1
        # reserve the empty corners
        for i in 17 26 161 170; do ((quad[i] == IHDOT)) && quad[i]=$IHX; done
    fi
    if ((quadnum >= 100)); then
        # ordinary Klingons
        ((quadnum -= 100 * klhere))
        for ((i = 1; i <= klhere; i++)); do
            dropin $IHK; ix=I1 iy=I2
            kx[i]=$ix ky[i]=$iy
            dist_t $((sectx - ix)) $((secty - iy)); kdist[i]=$R kavgd[i]=$R
            rnd; kpower[i]=$(((RR * 150 * S >> 31) + 300 * S + 25 * S * skill))
        done
        # if we need a commander, promote a Klingon
        for ((i = 1; i <= d_remcom; i++)); do ((d_cx[i] == quadx && d_cy[i] == quady)) && break; done
        if ((i <= d_remcom)); then
            quad[ix * 16 + iy]=$IHC
            rnd; kpower[klhere]=$((950 * S + (RR * 400 * S >> 31) + 50 * S * skill))
            comhere=1
        fi
        # if we need a super-commander, promote a Klingon
        if ((quadx == d_isx && quady == d_isy)); then
            quad[kx[1] * 16 + ky[1]]=$IHS
            rnd; kpower[1]=$((1175 * S + (RR * 400 * S >> 31) + 125 * S * skill))
            iscate=1 ishere=1
        fi
    fi
    # Romulans
    for ((i = klhere + 1; i <= nenhere; i++)); do
        dropin $IHR; ix=I1 iy=I2
        kx[i]=$ix ky[i]=$iy
        dist_t $((sectx - ix)) $((secty - iy)); kdist[i]=$R kavgd[i]=$R
        rnd; kpower[i]=$(((RR * 400 * S >> 31) + 450 * S + 50 * S * skill))
    done
    sortkl
    # a starbase
    if ((quadnum >= 10)); then ((quadnum -= 10)); dropin $IHB; basex=I1 basey=I2; fi
    if ((nplan)); then # a planet
        for ((i = 1; i <= inplan; i++)); do ((d_plx[i] == quadx && d_ply[i] == quady)) && break; done
        if ((i <= inplan)); then iplnet=$i; dropin $IHP; plnetx=I1 plnety=I2; fi
    fi
    newcnd
    # and finally the stars
    for ((i = 1; i <= quadnum; i++)); do dropin $IHSTAR; done
    # the Romulan Neutral Zone
    if ((irhere > 0 && klhere == 0 && basex == 0)); then
        neutz=1
        if REPORTS; then
            skip 1
            prout 'LT. UHURA- "Captain, an urgent message.'
            prout '  I'"'"'ll put it on audio."  CLICK'
            skip 1
            prout "INTRUDER! YOU HAVE VIOLATED THE ROMULAN NEUTRAL ZONE."
            prout "LEAVE AT ONCE, OR YOU WILL BE DESTROYED!"
        fi
    fi
    if (($1 == 0)); then
        # the THING, if needed
        if ((thingx == quadx && thingy == quady)); then
            dropin $IHQUEST
            thingx=0 thingy=0   # transient
            if ((damage[DSRSENS] == 0)); then
                skip 1
                prout 'MR. SPOCK- "Captain, this is most unusual.'
                prout '    Please examine your short-range scan."'
            fi
        fi
    fi
    # a few black holes
    for ((i = 1; i <= 3; i++)); do rgt 500000 && dropin $IHBLANK; done
    # take the X's out of the corners if a Tholian is here
    if ((ithere)); then for i in 17 26 161 170; do ((quad[i] == IHX)) && quad[i]=$IHDOT; done; fi
    return 0
}

sortkl() { # the enemies by distance (the author liked bubble sort)
    local -i sw j t
    ((nenhere < 2)) && return
    while :; do
        sw=0
        for ((j = 1; j < nenhere; j++)); do
            if ((kdist[j] > kdist[j + 1])); then
                sw=1
                ((t = kdist[j], kdist[j] = kdist[j + 1], kdist[j + 1] = t))
                ((t = kavgd[j], kavgd[j] = kavgd[j + 1], kavgd[j + 1] = t))
                ((t = kx[j], kx[j] = kx[j + 1], kx[j + 1] = t))
                ((t = ky[j], ky[j] = ky[j + 1], ky[j + 1] = t))
                ((t = kpower[j], kpower[j] = kpower[j + 1], kpower[j + 1] = t))
            fi
        done
        ((sw)) || break
    done
}

REPORTS() { ((condit == IHDOCKED || damage[DRADIO] <= 0)); }

# ---- moving.c ----------------------------------------------------------------------------------------------------
declare -i DX=0 DY=0 BIG=0 distt=0   # distt: dist in billionths, for the tracks
# (*) bigger, the larger of |sin| and |cos|, is never 1 in the C: its angle, made with 0.5235988 for pi/6, is never
# a multiple of pi/2. On a course along an axis it is 1 - 1e-14 or so, which a billionth cannot hold; but it decides
# where 10*dist*bigger + 0.5 falls when 10*dist is k + 0.5 (a move of 0.15, 0.25 ...): so, there, a billionth less.

deltas() { # deltas COURSE FACTOR: the steps DX, DY of a course (billionths of a clock hour), the larger one 1,
    # and BIG, the larger of |sin| and |cos| (all in billionths); FACTOR: the C's 0.5235988 in 1e-7
    local -i ax ay dx dy
    trig $(((15 * T - $1) * $2 / 10000000))
    ((dx = -SIN, dy = COS, ax = dx < 0 ? -dx : dx, ay = dy < 0 ? -dy : dy, BIG = ax > ay ? ax : ay))
    ((DX = (dx * T + (dx >= 0 ? BIG / 2 : -BIG / 2)) / BIG, DY = (dy * T + (dy >= 0 ? BIG / 2 : -BIG / 2)) / BIG))
}

lmove() {
    local -i trbeam=0 n l ix=$sectx iy=$secty kink kinks iquad x y finald stopegy oldquadx oldquady m
    if ((inorbit)); then prout 'SULU- "Leaving standard orbit."'; inorbit=0; fi
    deltas $direc 5235988
    # if the tractor beam is to come, don't move the full distance
    if ((d_date + Time >= future[FTBEAM])); then
        trbeam=1
        condit=$IHRED
        ((dist = (Time ? dist * (future[FTBEAM] - d_date) / Time : dist) + 100000, distt = dist * 1000))
        ((Time = future[FTBEAM] - d_date + 10))
    fi
    # move within the quadrant
    quad[sectx * 16 + secty]=$IHDOT
    ((x = sectx * T, y = secty * T))
    tmul $((10 * distt)) $BIG; ((m = R - (BIG == T), n = (m + T / 2) / T))   # m: 10*dist*bigger (*)
    if ((n > 0)); then
        for ((l = 1; l <= n; l++)); do
            ((x += DX, ix = (x + T / 2) / T, y += DY, iy = (y + T / 2) / T))
            if ((ix < 1 || ix > 10 || iy < 1 || iy > 10)); then
                # leaving the quadrant: the enemies' last attack (not when pushed by a nova)
                if ((nenhere != 0 && iattak != 2)); then
                    newcnd
                    for ((l = 1; l <= nenhere; l++)); do
                        dist_t $((ix - kx[l])) $((iy - ky[l])); finald=$R
                        ((kavgd[l] = (finald + kdist[l]) / 2))
                    done
                    ((d_galaxy[quadx * 16 + quady] != 1000)) && attack 0
                    ((alldone)) && return
                fi
                # the final position: the new quadrant and sector
                ((x = 10 * (quadx - 1) + sectx, y = 10 * (quady - 1) + secty))
                tmul $m $DX; ((ix = (x * T + R + T / 2) / T))
                tmul $m $DY; ((iy = (y * T + R + T / 2) / T))
                # the edge of the galaxy
                kinks=0
                while :; do
                    kink=0
                    ((ix <= 0 && (ix = -ix + 1, kink = 1)))
                    ((iy <= 0 && (iy = -iy + 1, kink = 1)))
                    ((ix > 80 && (ix = 161 - ix, kink = 1)))
                    ((iy > 80 && (iy = 161 - iy, kink = 1)))
                    ((kink)) && kinks=1
                    ((kink)) || break
                done
                if ((kinks)); then
                    ((nkinks += 1))
                    if ((nkinks == 3)); then finish $FNEG3; return; fi   # three strikes -- you're out!
                    prout $'\nYOU HAVE ATTEMPTED TO CROSS THE NEGATIVE ENERGY BARRIER\nAT THE EDGE OF THE GALAXY.  THE THIRD TIME YOU TRY THIS,\nYOU WILL BE DESTROYED.\n'
                fi
                ((trbeam)) && return   # no matter: we are to be beamed
                ((oldquadx = quadx, oldquady = quady))
                ((quadx = (ix + 9) / 10, quady = (iy + 9) / 10, sectx = ix - 10 * (quadx - 1), secty = iy - 10 * (quady - 1)))
                if ((quadx != oldquadx || quady != oldquady)); then
                    proutn $'\nEntering'
                    cramlc 1 $quadx $quady
                else
                    prout "(Negative energy barrier disturbs quadrant.)"
                fi
                skip 1
                quad[sectx * 16 + secty]=$ship
                newqad 0
                return
            fi
            iquad=${quad[ix * 16 + iy]}
            if ((iquad != IHDOT)); then
                # an object in the flight path
                ((stopegy = 50 * dist * S / Time))
                isqrt_t $(((sectx - ix) ** 2 + (secty - iy) ** 2)); ((distt = R / 10, dist = (distt + 500) / 1000))
                case $iquad in
                    $IHT | $IHK | $IHC | $IHS | $IHR) # ram an enemy
                        sectx=$ix secty=$iy
                        ram 0 $iquad $sectx $secty
                        ;;
                    $IHBLANK)
                        skip 1
                        prouts "***RED ALERT!  RED ALERT!"
                        skip 1
                        proutn "***"; crmshp; proutn " pulled into black hole at"; cramlc 2 $ix $iy
                        skip 1
                        finish $FHOLE
                        return
                        ;;
                    *) # something else
                        skip 1
                        crmshp
                        if ((iquad == IHWEB)); then proutn " encounters Tholian web at"
                        else proutn " blocked by object at"; fi
                        cramlc 2 $ix $iy
                        prout ";"
                        proutn "Emergency stop required "
                        cramf $stopegy 0 2
                        prout " units of energy."
                        ((energy -= stopegy))
                        ((sectx = (x - DX + T / 2) / T, secty = (y - DY + T / 2) / T))
                        if ((energy <= 0)); then finish $FNRG; return; fi
                        ;;
                esac
                lmove_end $ix $iy
                return
            fi
        done
        isqrt_t $(((sectx - ix) ** 2 + (secty - iy) ** 2)); ((distt = R / 10, dist = (distt + 500) / 1000))
        sectx=$ix secty=$iy
    fi
    lmove_end $ix $iy
}

lmove_end() { # label100 of lmove: no quadrant change; the new average distances (from $1 $2, as in the C)
    local -i l finald
    quad[sectx * 16 + secty]=$ship
    if ((nenhere)); then
        for ((l = 1; l <= nenhere; l++)); do
            dist_t $(($1 - kx[l])) $(($2 - ky[l])); finald=$R
            ((kavgd[l] = (finald + kdist[l]) / 2, kdist[l] = finald))
        done
        sortkl
        ((d_galaxy[quadx * 16 + quady] != 1000 && iattak == 0)) && attack 0
        for ((l = 1; l <= nenhere; l++)); do kavgd[l]=${kdist[l]}; done
    fi
    newcnd
    iattak=0
}

dock() {
    chew
    if ((condit == IHDOCKED)); then prout "Already docked."; return; fi
    if ((inorbit)); then prout "You must first leave standard orbit."; return; fi
    if ((basex == 0 || (sectx - basex) ** 2 > 1 || (secty - basey) ** 2 > 1)); then
        crmshp; prout " not adjacent to base."; return
    fi
    condit=$IHDOCKED
    prout "Docked."
    ((energy < inenrg && (energy = inenrg)))
    shield=$inshld torps=$intorps lsupres=$inlsr
    if ((stdamtim != FAR && (future[FCDBAS] < FAR || isatb == 1) && iseenit == 0)); then
        # the starbase's report of an attack
        prout 'Lt. Uhura- "Captain, an important message from the starbase:"'
        attakreport
        iseenit=1
    fi
}

getcd() { # getcd ISPROBE AKEY: the course and distance: direc (billionths), dist; direc = -1 if bad
    # (the program first wanted a clock direction and a distance; later cartesian coordinates; so convert)
    local -i isprobe=$1 akey=$2 irowq=$quadx icolq=$quady irows=0 icols=0 itemp=0 iprompt=0 key=0
    local -i xi xj xk xl deltax deltay automatic=-1
    direc=$((-T))
    if ((landed == 1 && !isprobe)); then
        prout "Dummy! You can't leave standard orbit until you"
        proutn "are back aboard the "; crmshp; prout "."
        chew
        return
    fi
    while ((automatic == -1)); do
        if ((damage[DCOMPTR])); then
            if ((isprobe)); then prout "Computer damaged; manual navigation only"
            else prout "Computer damaged; manual movement only"; fi
            chew
            automatic=0 key=$IHEOL
            break
        fi
        if ((isprobe && akey != -1)); then key=$akey akey=-1   # a probe: the value already scanned, first
        else scan; key=$KEY; fi
        if ((key == IHEOL)); then
            proutn "Manual or automatic- "
            iprompt=1
            chew
        elif ((key == IHALPHA)); then
            if isit manual; then automatic=0; scan; key=$KEY; break
            elif isit automatic; then automatic=1; scan; key=$KEY; break
            else huh; chew; return; fi
        else # a number
            if ((isprobe)); then prout "(Manual navigation assumed.)"; else prout "(Manual movement assumed.)"; fi
            automatic=0
            break
        fi
    done
    if ((automatic)); then
        while ((key == IHEOL)); do
            if ((isprobe)); then proutn "Target quadrant or quadrant&sector- "
            else proutn "Destination sector or quadrant&sector- "; fi
            chew
            iprompt=1
            scan; key=$KEY
        done
        if ((key != IHREAL)); then huh; return; fi
        xi=$aaitem
        scan; key=$KEY
        if ((key != IHREAL)); then huh; return; fi
        xj=$aaitem
        scan; key=$KEY
        if ((key == IHREAL)); then
            # both quadrant and sector
            xk=$aaitem
            scan; key=$KEY
            if ((key != IHREAL)); then huh; return; fi
            xl=$aaitem
            ((irowq = (xi + S / 2) / S, icolq = (xj + S / 2) / S, irows = (xk + S / 2) / S, icols = (xl + S / 2) / S))
        else
            if ((isprobe)); then # only the quadrant: to the middle of it
                ((irowq = (xi + S / 2) / S, icolq = (xj + S / 2) / S, irows = 5, icols = 5))
            else
                ((irows = (xi + S / 2) / S, icols = (xj + S / 2) / S))
            fi
            itemp=1
        fi
        if ((irowq < 1 || irowq > 8 || icolq < 1 || icolq > 8 || irows < 1 || irows > 10 || icols < 1 || icols > 10)); then
            huh; return
        fi
        skip 1
        if ((!isprobe)); then
            if ((itemp)); then
                if ((iprompt)); then
                    proutn 'Helmsman Sulu- "Course locked in for'; cramlc 2 $irows $icols; prout '."'
                fi
            else prout 'Ensign Chekov- "Course laid in, Captain."'; fi
        fi
        ((deltax = (icolq - quady) * S + (icols - secty) * S / 10, deltay = (quadx - irowq) * S + (sectx - irows) * S / 10))
    else # manual
        while ((key == IHEOL)); do
            proutn "X and Y displacements- "
            chew
            iprompt=1
            scan; key=$KEY
        done
        itemp=2
        if ((key != IHREAL)); then huh; return; fi
        deltax=$aaitem
        scan; key=$KEY
        if ((key == IHEOL)); then deltay=0
        elif ((key != IHREAL)); then huh; return
        else deltay=$aaitem; fi
    fi
    # no movement?
    if ((deltax == 0 && deltay == 0)); then chew; return; fi
    if ((itemp == 2 && !isprobe)); then skip 1; prout 'Helmsman Sulu- "Aye, Sir."'; fi
    hypt $deltax $deltay; distt=$R dist=$(((R + 500) / 1000))
    atan2t $deltax $deltay
    ((direc = R * 190985932 / 100000000, direc < 0 && (direc += 12 * T)))
    chew
}

impuls() {
    local -i power
    ididit=0
    if ((damage[DIMPULS])); then
        chew; skip 1
        prout 'Engineer Scott- "The impulse engines are damaged, Sir."'
        return
    fi
    if ((energy > 30 * S)); then
        getcd 0 0
        ((direc == -T)) && return
        ((power = 20 * S + (100 * distt + 500) / 1000))
    else
        power=$((30 * S))
    fi
    if ((power >= energy)); then
        # not enough power for the trip
        skip 1
        prout 'First Officer Spock- "Captain, the impulse engines'
        prout "require 20.0 units to engage, plus 100.0 units per"
        if ((energy > 30 * S)); then
            proutn "quadrant.  We can go, therefore, a maximum of "
            cramf $(((energy - 20 * S) / 100 - 50000)) 0 1
            prout ' quadrants."'
        else
            prout 'quadrant.  They are, therefore, useless."'
        fi
        chew
        return
    fi
    # enough time left for the trip?
    ((Time = (distt * 1000 / 95 + 500) / 1000))
    if ((Time >= d_remtime)); then
        prout 'First Officer Spock- "Captain, our speed under impulse'
        prout "power is only 0.95 sectors per stardate. Are you sure"
        prout 'we dare spend the time?"'
        if ! ja; then Time=0; return; fi
    fi
    # the impulse engines, and their cost
    lmove
    ididit=1
    ((alldone)) && return
    ((power = 20 * S + (100 * distt + 500) / 1000, energy -= power))
    ((energy <= 0)) && finish $FNRG
}

warpcube() { # R = $1 * warpfac**3 * (shldup+1): $1 in billionths, R in millionths
    local -i x=$1
    ((x = x / S * warpfac + x % S * warpfac / S, x = x / S * warpfac + x % S * warpfac / S,
      x = x / S * warpfac + x % S * warpfac / S, R = (x * (shldup + 1) + 500) / 1000))
}

warptime() { Time=$(((10 * distt * S / wfacsq + 500) / 1000)); }   # Time = 10.0*dist/wfacsq

warp() { # warp 1 (MOVE), or 2 (WARPX: the supernova's own move)
    local -i blooey=0 twarp=0 iwarp power prob n l ix iy x y w
    if (($1 != 2)); then # not WARPX
        ididit=0
        if ((damage[DWARPEN] > 10 * S)); then
            chew; skip 1
            prout 'Engineer Scott- "The warp engines are damaged, Sir."'
            return
        fi
        if ((damage[DWARPEN] > 0 && warpfac > 4 * S)); then
            chew; skip 1
            prout 'Engineer Scott- "Sorry, Captain. Until this damage'
            prout '  is repaired, I can only give you warp 4."'
            return
        fi
        # the course and distance
        getcd 0 0
        ((direc == -T)) && return
        # enough energy for the trip?
        warpcube $((distt + 50000000)); power=$R
        if ((power >= energy)); then
            ididit=0
            skip 1
            prout "Engineering to bridge--"
            if ((shldup == 0 || power / 2 > energy)); then
                fdiv $energy $((dist + 50000))
                fpow $R 333333333; iwarp=$((R / S))
                if ((iwarp <= 0)); then
                    prout "We can't do it, Captain. We haven't the energy."
                else
                    proutn "We haven't the energy, but we could do it at warp "
                    crami $iwarp 1
                    if ((shldup)); then prout $',\nif you\'ll lower the shields.'; else prout "."; fi
                fi
            else
                prout "We haven't the energy to go that far with the shields up."
            fi
            return
        fi
        # enough time left for the trip?
        warptime
        if ((Time >= d_remtime * 4 / 5)); then
            skip 1
            prout 'First Officer Spock- "Captain, I compute that such'
            proutn "  a trip would require approximately "
            fdiv $((100 * Time)) $d_remtime; cramf $R 0 2
            prout " percent of our"
            prout '  remaining time.  Are you sure this is wise?"'
            if ! ja; then Time=0; return; fi
        fi
    fi
    # entry WARPX
    if ((warpfac > 6 * S)); then
        # engine damage?
        ((w = 6 * S - warpfac))
        fmul $dist $w; fmul $R $w; prob=$((R * 15 / 1000))   # dist*(6-warpfac)^2/66.666666666
        if rlt $prob; then
            blooey=1
            rnd; tmul $distt $RT; distt=$R dist=$(((R + 500) / 1000))
        fi
        # a time warp?
        fpow $((7 * S)) $(((warpfac - 10 * S) * 1000))
        fmul $((dist / 2)) $R
        rlt $R && twarp=1
        if ((blooey || twarp)); then
            # time warp or engine damage: check the path; if it is blocked, neither
            deltas $direc 5235998   # (sic: the C has 0.5235998 here)
            tmul $((10 * distt)) $BIG; ((n = (R - (BIG == T) + T / 2) / T))
            ((x = sectx * T, y = secty * T))
            for ((l = 1; l <= n; l++)); do
                ((x += DX, ix = (x + T / 2) / T))
                ((ix < 1 || ix > 10)) && break
                ((y += DY, iy = (y + T / 2) / T))
                ((iy < 1 || iy > 10)) && break
                ((quad[ix * 16 + iy] != IHDOT)) && blooey=0 twarp=0
            done
        fi
    fi
    # the warp engines, and their cost
    lmove
    ((alldone)) && return
    warpcube $distt; ((energy -= R))
    ((energy <= 0)) && finish $FNRG
    warptime
    ((twarp)) && timwrp
    if ((blooey)); then
        rnd; tmul $damfac $((3 * RT + T)); damage[DWARPEN]=$R
        skip 1
        prout "Engineering to bridge--"
        prout "  Scott here.  The warp engines are damaged."
        prout "  We'll have to reduce speed to warp 4."
    fi
    ididit=1
}

setwrp() {
    local -i key oldfac
    while scan; key=$KEY; ((key == IHEOL)); do chew; proutn "Warp factor-"; done
    chew
    if ((key != IHREAL)); then huh; return; fi
    if ((damage[DWARPEN] > 10 * S)); then prout "Warp engines inoperative."; return; fi
    if ((damage[DWARPEN] > 0 && aaitem > 4 * S)); then
        prout $'Engineer Scott- "I\'m doing my best, Captain,\n  but right now we can only go warp 4."'
        return
    fi
    if ((aaitem > 10 * S)); then prout 'Helmsman Sulu- "Our top speed is warp 10, Captain."'; return; fi
    if ((aaitem < S)); then prout 'Helmsman Sulu- "We can'"'"'t go below warp 1, Captain."'; return; fi
    oldfac=$warpfac
    warpfac=$aaitem
    fmul $warpfac $warpfac; wfacsq=$R
    if ((warpfac <= oldfac || warpfac <= 6 * S)); then
        proutn 'Helmsman Sulu- "Warp factor '; cramf $warpfac 0 1; prout ', Captain."'
        return
    fi
    if ((warpfac < 8 * S)); then prout 'Engineer Scott- "Aye, but our maximum safe speed is warp 6."'; return; fi
    if ((warpfac == 10 * S)); then prout 'Engineer Scott- "Aye, Captain, we'"'"'ll try it."'; return; fi
    prout 'Engineer Scott- "Aye, Captain, but our engines may not take it."'
}

atover() { # atover IGRAB: out of a supernova's quadrant
    local -i power distreq
    chew
    # is the captain on a planet?
    if ((landed == 1)); then
        if ((damage[DTRANSP])); then finish $FPNOVA; return; fi
        prout "Scotty rushes to the transporter controls."
        if ((shldup)); then
            prout "But with the shields up it's hopeless."
            finish $FPNOVA
        fi
        prouts "His desperate attempt to rescue you . . ."
        if rle 500000; then prout "fails."; finish $FPNOVA; return; fi
        prout "SUCCEEDS!"
        if ((imine)); then
            imine=0
            proutn "The crystals mined were "
            if rle 250000; then prout "lost."; else prout "saved."; icrystl=1; fi
        fi
    fi
    (($1)) && return
    # is the captain in the shuttle craft?
    ((icraft)) && finish $FSTRACTOR
    ((alldone)) && return
    # the attempt to reach safety
    skip 1
    while :; do
        if ((justin)); then
            prouts "***RED ALERT!  RED ALERT!"
            skip 1
            proutn "The "; crmshp; prout " has stopped in a quadrant containing"
            prouts "   a supernova."
            skip 2
        fi
        proutn "***Emergency automatic override attempts to hurl "; crmshp
        skip 1
        prout "safely out of quadrant."
        starch[quadx * 16 + quady]=$((damage[DRADIO] > 0 ? d_galaxy[quadx * 16 + quady] + 1000 : 1))
        # the warp engines
        if ((damage[DWARPEN])); then
            skip 1
            prout "Warp engines damaged."
            finish $FSNOVAED
            return
        fi
        rnd; warpfac=$(((6 * T + 2 * RT + 500) / 1000))
        fmul $warpfac $warpfac; wfacsq=$R
        proutn "Warp factor set to "; cramf $warpfac 1 1
        skip 1
        ((power = energy * 3 / 4))
        warpcube $T; fdiv $power $R; dist=$R
        rnd; distreq=$((1414200 + (RT + 500) / 1000))
        ((distreq < dist && (dist = distreq), distt = dist * 1000))
        warptime
        rnd; direc=$((12 * RT))   # how dumb!
        justin=0 inorbit=0
        warp 2
        if ((justin == 0)); then
            # bad news: we didn't leave the quadrant
            ((alldone)) && return
            skip 1
            prout "Insufficient energy to leave quadrant."
            finish $FSNOVAED
            return
        fi
        # again, if another supernova
        ((d_galaxy[quadx * 16 + quady] == 1000)) || break
    done
    ((d_remkl == 0)) && finish $FWON   # the supernova killed the last of the enemy
}

timwrp() {
    local -i l ll gotit
    prout "***TIME WARP ENTERED."
    if ((d_snap)) && rlt 500000; then
        # back in time
        proutn "You are traveling backwards in time "
        cramf $((d_date - s_date)) 0 2
        prout " stardates."
        restore_snapshot
        d_snap=0
        if ((d_remcom)); then
            expran $((intime / d_remcom)); future[FTBEAM]=$((d_date + R))
            expran $((3 * intime / 10)); future[FBATTAK]=$((d_date + R))
        fi
        expran $((intime / 2)); future[FSNOVA]=$((d_date + R))
        expran $((d_remtime / 4)); future[FSNAP]=$((d_date + R))   # the next snapshot sooner
        ((d_nscrem)) && future[FSCMOVE]=277700   # (sic)
        isatb=0
        future[FCDBAS]=$FAR future[FSCDBAS]=$FAR
        batx=0 baty=0
        # the Galileo: the snapshot may have been taken on a planet, which would give two
        gotit=0
        for ((l = 1; l <= inplan; l++)); do
            if ((d_plknown[l] == 2)); then
                gotit=1
                if ((iscraft == 1 && ship == IHE)); then
                    prout 'Checkov-  "Security reports the Galileo has disappeared, Sir!'
                    iscraft=0
                fi
            fi
        done
        # likewise if it was abandoned in the original time, but was on the ship earlier
        if ((iscraft == 0 && gotit == 0 && damage[DSHUTTL] >= 0)); then
            prout 'Checkov-  "Security reports the Galileo has reappeared in the dock!"'
            iscraft=1
        fi
        # the star chart back to the earlier era, if it was known then
        if ((damage[DRADIO] == 0 || stdamtim > d_date)); then
            for ((l = 1; l <= 8; l++)); do
                for ((ll = 1; ll <= 8; ll++)); do
                    ((starch[l * 16 + ll] > 1)) &&
                        starch[l * 16 + ll]=$((damage[DRADIO] > 0 ? d_galaxy[l * 16 + ll] + 1000 : 1))
                done
            done
            prout "Spock has reconstructed a correct star chart from memory"
            ((damage[DRADIO] > 0)) && stdamtim=$d_date
        fi
    else
        # forward in time
        rnd; lnt $((RR * T >> 31)); ((Time = -intime / 2 * R / T))
        proutn "You are traveling forward in time "
        cramf $Time 1 2
        prout " stardates."
        # a cheat: no tractor beams during a time warp
        ((future[FTBEAM] += Time, damage[DRADIO] += Time))
    fi
    newqad 0
}

probe() {
    local -i key
    # launch a deep space probe
    if ((nprobes == 0)); then
        chew; skip 1
        if ((ship == IHE)); then prout 'Engineer Scott- "We have no more deep space probes, Sir."'
        else prout "Ye Faerie Queene has no deep space probes."; fi
        return
    fi
    if ((damage[DDSP] != 0)); then
        chew; skip 1
        prout 'Engineer Scott- "The probe launcher is damaged, Sir."'
        return
    fi
    if ((future[FDSPROB] != FAR)); then
        chew; skip 1
        if REPORTS; then
            prout 'Uhura- "The previous probe is still reporting data, Sir."'
        else
            prout 'Spock-  "Records show the previous probe has not yet'
            prout '   reached its destination."'
        fi
        return
    fi
    scan; key=$KEY
    if ((key == IHEOL)); then
        # slow mode: tell Kirk how many probes are left
        crami $nprobes 1
        if ((nprobes == 1)); then prout " probe left."; else prout " probes left."; fi
        proutn "Are you sure you want to fire a probe? "
        ja || return
    fi
    isarmed=0
    if ((key == IHALPHA)) && [[ $citem == armed ]]; then
        isarmed=1
        scan; key=$KEY
    elif ((key == IHEOL)); then
        proutn "Arm NOVAMAX warhead?"
        if ja; then isarmed=1; else isarmed=0; fi
    fi
    getcd 1 $key
    ((direc == -T)) && return
    ((nprobes--))
    deltas $direc 5235988
    probeinx=$DX probeiny=$DY
    tmul $((10 * distt)) $BIG; proben=$(((R - (BIG == T) + T / 2) / T))
    ((probex = (quadx * 10 + sectx - 1) * T, probey = (quady * 10 + secty - 1) * T))   # a better packing than the original's
    probecx=$quadx probecy=$quady
    future[FDSPROB]=$((d_date + 10000))   # the time to move one sector
    prout 'Ensign Chekov-  "The deep space probe is launched, Captain."'
}

help() { # CALL: for help (there's more than one way to move in this game!)
    local -i ddist xdist probf line=0 l ix iy
    chew
    # what prevents calling for help
    if ((condit == IHDOCKED)); then prout 'Lt. Uhura-  "But Captain, we'"'"'re already docked."'; return; fi
    if ((damage[DRADIO] != 0)); then prout "Subspace radio damaged."; return; fi
    if ((d_rembase == 0)); then prout 'Lt. Uhura-  "Captain, I'"'"'m not getting any response from Starbase."'; return; fi
    if ((landed == 1)); then proutn "You must be aboard the "; crmshp; prout "."; return; fi
    # call for help from the nearest starbase
    ((nhelp++))
    if ((basex != 0)); then
        # one in this quadrant
        dist_s $((basex - sectx)) $((basey - secty)); ddist=$R
    else
        ddist=$FAR
        for ((l = 1; l <= d_rembase; l++)); do
            dist_s $((d_baseqx[l] - quadx)) $((d_baseqy[l] - quady)); xdist=$((10 * R))
            ((xdist < ddist)) && ddist=$xdist line=$l
        done
        # the starbase is not in this quadrant: set up the new one
        quadx=${d_baseqx[line]} quady=${d_baseqy[line]}
        newqad 1
    fi
    # dematerialize the starship
    quad[sectx * 16 + secty]=$IHDOT
    proutn "Starbase in"; cramlc 1 $quadx $quady; proutn " responds--"; crmshp; prout " dematerializes."
    # three chances for the starbase to rematerialize it
    fpow 980000 $((ddist * 1000)); fpow $((S - R)) 333333330; probf=$R
    for ((l = 1; l <= 3; l++)); do
        case $l in 1) proutn 1st ;; 2) proutn 2nd ;; 3) proutn 3rd ;; esac
        proutn " attempt to re-materialize "; crmshp
        prouts " . . . . . "
        rgt $probf && break
        prout "fails."
    done
    if ((l > 3)); then finish $FMATERIALIZE; return; fi
    # it succeeds if the ship can be put next to the base
    for ((l = 1; l <= 5; l++)); do
        irnd 3; ix=$((basex + R - 1))
        irnd 3; iy=$((basey + R - 1))
        if ((ix >= 1 && ix <= 10 && iy >= 1 && iy <= 10 && quad[ix * 16 + iy] == IHDOT)); then
            # found one -- finish up
            prout "succeeds."
            sectx=$ix secty=$iy
            quad[ix * 16 + iy]=$ship
            dock
            skip 1
            prout 'Lt. Uhura-  "Captain, we made it!"'
            return
        fi
    done
    finish $FMATERIALIZE
}

# ---- ai.c: the enemies move --------------------------------------------------------------------------------------
tryexit() { # tryexit LOOKX LOOKY IENM LOCCOM IRUN: 0 (true) if the enemy left the quadrant
    local -i lookx=$1 looky=$2 ienm=$3 loccom=$4 irun=$5 iqx iqy l
    ((iqx = quadx + (lookx + 9) / 10 - 1, iqy = quady + (looky + 9) / 10 - 1))
    ((iqx < 1 || iqx > 8 || iqy < 1 || iqy > 8 || d_galaxy[iqx * 16 + iqy] > 899)) && return 1   # no can do
    ((ienm == IHR)) && return 1   # Romulans cannot escape!
    if ((irun == 0)); then
        # not into another commander's territory
        if ((ienm == IHC)); then
            for ((l = 1; l <= d_remcom; l++)); do ((d_cx[l] == iqx && d_cy[l] == iqy)) && return 1; done
            ((batx == quadx && baty == quady)) && return 1   # not while attacking a starbase
        fi
        ((kpower[loccom] > 1000 * S)) && return 1   # not with over 1000 units of energy
    fi
    # the escape, seen if the short or long range sensors work
    if ((damage[DSRSENS] == 0 || damage[DLRSENS] == 0 || condit == IHDOCKED)); then
        proutn "***"; cramen $ienm; proutn " escapes to"; cramlc 1 $iqx $iqy; prout " (and regains strength)."
    fi
    # the local matters of the escape
    kx[loccom]=${kx[nenhere]} ky[loccom]=${ky[nenhere]} kavgd[loccom]=${kavgd[nenhere]}
    kpower[loccom]=${kpower[nenhere]} kdist[loccom]=${kdist[nenhere]}
    ((klhere--, nenhere--))
    ((condit != IHDOCKED)) && newcnd
    # the global ones
    ((d_galaxy[quadx * 16 + quady] -= 100, d_galaxy[iqx * 16 + iqy] += 100))
    if ((ienm == IHS)); then
        ishere=0 iscate=0 ientesc=0 isatb=0
        future[FSCMOVE]=$((277700 + d_date))
        future[FSCDBAS]=$FAR
        d_isx=$iqx d_isy=$iqy
    else
        for ((l = 1; l <= d_remcom; l++)); do
            if ((d_cx[l] == quadx && d_cy[l] == quady)); then d_cx[l]=$iqx d_cy[l]=$iqy; break; fi
        done
        comhere=0
    fi
    return 0
}

movebaddy() { # movebaddy COMX COMY LOCCOM IENM
    local -i comx=$1 comy=$2 loccom=$3 ienm=$4 motion mdist nsteps mx my nextx nexty lookx looky ll irun=0
    local -i krawlx krawly success attempts nbaddys dist1 forces v q
    # (this should probably be just comhere + ishere)
    if ((skill > SGOOD)); then ((nbaddys = (comhere * 200 + ishere * 200 + klhere * 123 + irhere * 150) / 200))
    else ((nbaddys = comhere + ishere)); fi
    dist1=${kdist[loccom]}
    ((mdist = (dist1 + T / 2) / T))   # the nearest integer distance
    # the SC: should he hightail it?
    if ((ienm == IHS && (kpower[loccom] <= 500 * S || (condit == IHDOCKED && damage[DPHOTON] == 0)))); then
        irun=1 motion=-10
    else
        # advance, retreat, or hold position (see the C's comment on the forces)
        ((forces = kpower[loccom] + 100 * S * nenhere + 400 * S * (nbaddys - 1)))
        ((shldup == 0 && (forces += 1000 * S)))   # good for the enemy if the shields are down!
        if ((damage[DPHASER] == 0 || damage[DPHOTON] == 0)); then
            if ((damage[DPHASER] != 0)); then ((forces += 300 * S)); else ((forces -= (energy - 2500 * S) / 5)); fi
            if ((damage[DPHOTON] != 0)); then ((forces += 300 * S)); else ((forces -= 50 * S * torps)); fi
        else
            ((forces += 1000 * S))   # phasers and photon tubes both out!
        fi
        motion=0
        if ((forces <= 1000 * S && condit != IHDOCKED)); then # the typical situation
            rnd; ((v = (forces + 200 * RF) / 150 - 5 * S, motion = v / S))
        else
            if ((forces > 1000 * S)); then # very strong: move in for the kill
                rnd; ((q = S - RF * RF / S, motion = (q * dist1 / S + T) / T))
            fi
            if ((condit == IHDOCKED)); then # protected by the base: back off!
                rnd; ((v = motion * S - skill * (2 * S - RF * RF / S), motion = v / S))
            fi
        fi
        ((motion == 0)) && return   # no motion
        # limit the motion by the skill
        (((motion < 0 ? -motion : motion) > skill)) && motion=$((motion < 0 ? -skill : skill))
    fi
    # the preferred number of steps
    ((nsteps = motion < 0 ? -motion : motion))
    ((motion > 0 && nsteps > mdist && (nsteps = mdist)))   # don't overshoot
    ((nsteps > 10 && (nsteps = 10), nsteps < 1 && (nsteps = 1)))
    # the preferred delta X and Y
    ((mx = sectx - comx, my = secty - comy))
    ((2 * (mx < 0 ? -mx : mx) < (my < 0 ? -my : my) && (mx = 0)))
    ((2 * (my < 0 ? -my : my) < (sectx - comx < 0 ? comx - sectx : sectx - comx) && (my = 0)))
    ((mx != 0 && (mx = mx * motion < 0 ? -1 : 1)))
    ((my != 0 && (my = my * motion < 0 ? -1 : 1)))
    nextx=$comx nexty=$comy
    quad[comx * 16 + comy]=$IHDOT
    # the main move loop
    for ((ll = 1; ll <= nsteps; ll++)); do
        # is the preferred position free?
        ((lookx = nextx + mx, looky = nexty + my, krawlx = mx < 0 ? 1 : -1, krawly = my < 0 ? 1 : -1))
        success=0 attempts=0   # (attempts: to settle a mysterious hang)
        while ((attempts++ < 20 && !success)); do
            if ((lookx < 1 || lookx > 10)); then
                ((motion < 0)) && tryexit $lookx $looky $ienm $loccom $irun && return
                ((krawlx == mx || my == 0)) && break
                ((lookx = nextx + krawlx, krawlx = -krawlx))
            elif ((looky < 1 || looky > 10)); then
                ((motion < 0)) && tryexit $lookx $looky $ienm $loccom $irun && return
                ((krawly == my || mx == 0)) && break
                ((looky = nexty + krawly, krawly = -krawly))
            elif ((quad[lookx * 16 + looky] != IHDOT)); then
                # ram the ship?
                if ((quad[lookx * 16 + looky] == ship && (ienm == IHC || ienm == IHS))); then
                    ram 1 $ienm $comx $comy
                    return
                fi
                if ((krawlx != mx && my != 0)); then ((lookx = nextx + krawlx, krawlx = -krawlx))
                elif ((krawly != my && mx != 0)); then ((looky = nexty + krawly, krawly = -krawly))
                else break; fi   # we have failed
            else
                success=1
            fi
        done
        if ((success)); then nextx=$lookx nexty=$looky; else break; fi   # done early
    done
    # the commander in his place within the quadrant
    quad[nextx * 16 + nexty]=$ienm
    if ((nextx != comx || nexty != comy)); then
        # it moved
        kx[loccom]=$nextx ky[loccom]=$nexty
        dist_t $((sectx - nextx)) $((secty - nexty)); kdist[loccom]=$R kavgd[loccom]=$R
        if ((damage[DSRSENS] == 0 || condit == IHDOCKED)); then
            proutn "***"; cramen $ienm
            if ((kdist[loccom] < dist1)); then proutn " advances to"; else proutn " retreats to"; fi
            cramlc 2 $nextx $nexty
            skip 1
        fi
    fi
}

movcom() {
    local -i ix iy i
    # which Klingon is the commander (or the Super-commander), and his move
    if ((comhere)); then
        for ((i = 1; i <= nenhere; i++)); do
            ix=${kx[i]} iy=${ky[i]}
            if ((quad[ix * 16 + iy] == IHC)); then movebaddy $ix $iy $i $IHC; break; fi
        done
    fi
    if ((ishere)); then
        for ((i = 1; i <= nenhere; i++)); do
            ix=${kx[i]} iy=${ky[i]}
            if ((quad[ix * 16 + iy] == IHS)); then movebaddy $ix $iy $i $IHS; break; fi
        done
    fi
    # at a high skill the other Klingons and the Romulans move too, last, to follow the commanders
    if ((skill > SGOOD)); then
        for ((i = 1; i <= nenhere; i++)); do
            ix=${kx[i]} iy=${ky[i]}
            ((quad[ix * 16 + iy] == IHK || quad[ix * 16 + iy] == IHR)) && movebaddy $ix $iy $i ${quad[ix * 16 + iy]}
        done
    fi
    sortkl
}

declare -i ipage=0   # the C's *ipage of scom() and checkdest(): events()'s ipage

checkdest() { # checkdest IQX IQY FLAG: 0 (true; the C's 1) if the SC cannot go there; else he goes, and 1
    local -i iqx=$1 iqy=$2 flag=$3 i
    ((iqx == quadx && iqy == quady || iqx < 1 || iqx > 8 || iqy < 1 || iqy > 8 || d_galaxy[iqx * 16 + iqy] > 899)) && return 0
    if ((flag)); then # avoid the quadrants with bases if we want to avoid the Enterprise
        for ((i = 1; i <= d_rembase; i++)); do ((d_baseqx[i] == iqx && d_baseqy[i] == iqy)) && return 0; done
    fi
    # the move
    ((d_galaxy[d_isx * 16 + d_isy] -= 100))
    d_isx=$iqx d_isy=$iqy
    ((d_galaxy[d_isx * 16 + d_isy] += 100))
    if ((iscate)); then
        # the SC has scooted: out of this quadrant
        iscate=0 isatb=0 ishere=0 ientesc=0
        future[FSCDBAS]=$FAR
        for ((i = 1; i <= nenhere; i++)); do ((quad[kx[i] * 16 + ky[i]] == IHS)) && break; done
        quad[kx[i] * 16 + ky[i]]=$IHDOT
        kx[i]=${kx[nenhere]} ky[i]=${ky[nenhere]} kdist[i]=${kdist[nenhere]} kavgd[i]=${kavgd[nenhere]}
        kpower[i]=${kpower[nenhere]}
        ((klhere--, nenhere--))
        ((condit != IHDOCKED)) && newcnd
        sortkl
    fi
    # a helpful planet?
    for ((i = 1; i <= inplan; i++)); do
        if ((d_plx[i] == d_isx && d_ply[i] == d_isy && d_plcrys[i] == 1)); then
            # destroy the planet
            d_plx[i]=0 d_ply[i]=0 d_plclass[i]=0 d_plcrys[i]=0 d_plknown[i]=0
            ((d_newstuf[d_isx * 16 + d_isy] -= 1))
            if REPORTS; then
                ((ipage == 0)) && pause 1
                ipage=1
                prout 'Lt. Uhura-  "Captain, Starfleet Intelligence reports'
                proutn "   a planet in"; cramlc 1 $d_isx $d_isy; prout " has been destroyed"
                prout '   by the Super-commander."'
            fi
            break
        fi
    done
    return 1   # looks good!
}

scom() {
    local -i i i2 j ideltax ideltay ibqx ibqy sx sy ifindit iwhichb iqx iqy flag iswitch t
    local -ia basetbl=() bdist=()
    # active or passive?
    flag=0
    (((d_killc + d_killk) * S * S / (d_date + 10000 - indate) < skill * (skill + 1) * S / 10 || d_date - indate < 3 * S)) && flag=1
    if ((iscate == 0 && flag)); then
        # a move away from the Enterprise
        ((ideltax = d_isx - quadx, ideltay = d_isy - quady))
        if ((ideltax * ideltax + ideltay * ideltay > 4)); then
            ((ideltax = d_isy - quady, ideltay = quadx - d_isx))   # circulate in space
        fi
    else
        # the distances to the starbases
        if ((d_rembase <= 0)); then future[FSCMOVE]=$FAR; return; fi   # nothing left to do
        sx=$d_isx sy=$d_isy
        for ((i = 1; i <= d_rembase; i++)); do
            basetbl[i]=$i
            dist_s $((d_baseqx[i] - sx)) $((d_baseqy[i] - sy)); bdist[i]=$R
        done
        if ((d_rembase > 1)); then
            # nearest first (the last pair is never compared, as in the C)
            while :; do
                iswitch=0
                for ((i = 1; i < d_rembase - 1; i++)); do
                    if ((bdist[i] > bdist[i + 1])); then
                        ((t = bdist[i], bdist[i] = bdist[i + 1], bdist[i + 1] = t))
                        ((t = basetbl[i], basetbl[i] = basetbl[i + 1], basetbl[i + 1] = t))
                        iswitch=1
                    fi
                done
                ((iswitch)) || break
            done
        fi
        # the nearest base without a commander, without the Enterprise, without too many Klingons, not under attack
        ifindit=0 iwhichb=0
        for ((i2 = 1; i2 <= d_rembase; i2++)); do
            i=${basetbl[i2]}
            ibqx=${d_baseqx[i]} ibqy=${d_baseqy[i]}
            ((ibqx == quadx && ibqy == quady || ibqx == batx && ibqy == baty || d_galaxy[ibqx * 16 + ibqy] > 899)) && continue
            # one with a commander if no other will do
            for ((j = 1; j <= d_remcom; j++)); do
                if ((ibqx == d_cx[j] && ibqy == d_cy[j] && ifindit != 2)); then ifindit=2 iwhichb=$i; break; fi
            done
            if ((j > d_remcom)); then ifindit=1 iwhichb=$i; break; fi   # no commander: this one
        done
        ((ifindit == 0)) && return   # nothing suitable: wait until next time
        ibqx=${d_baseqx[iwhichb]} ibqy=${d_baseqy[iwhichb]}
        ((ideltax = ibqx - d_isx, ideltay = ibqy - d_isy))
    fi
    # at most 1 quadrant in either or both axes
    ((ideltax > 1 && (ideltax = 1), ideltax < -1 && (ideltax = -1)))
    ((ideltay > 1 && (ideltay = 1), ideltay < -1 && (ideltay = -1)))
    # both x and y
    ((iqx = d_isx + ideltax, iqy = d_isy + ideltax))   # (sic: ideltax)
    if checkdest $iqx $iqy $flag; then
        # failed: other maneuvers
        if ((ideltax == 0 || ideltay == 0)); then
            # an angle move
            if ((ideltax != 0)); then
                iqy=$((d_isy + 1))
                checkdest $iqx $iqy $flag && { iqy=$((d_isy - 1)); checkdest $iqx $iqy $flag; }
            else
                iqx=$((d_isx + 1))
                checkdest $iqx $iqy $flag && { iqx=$((d_isx - 1)); checkdest $iqx $iqy $flag; }
            fi
        else
            # just in x or y
            iqy=$d_isy
            checkdest $iqx $iqy $flag && { iqy=$((d_isy + ideltay)); iqx=$d_isx; checkdest $iqx $iqy $flag; }
        fi
    fi
    # a base?
    if ((d_rembase == 0)); then
        future[FSCMOVE]=$FAR
    else
        for ((i = 1; i <= d_rembase; i++)); do
            ibqx=${d_baseqx[i]} ibqy=${d_baseqy[i]}
            if ((ibqx == d_isx && ibqy == d_isy && d_isx != batx && d_isy != baty)); then
                # attack the base
                ((flag)) && return   # no, don't attack the base!
                iseenit=0 isatb=1
                rnd; future[FSCDBAS]=$((d_date + S + (2 * RT + 500) / 1000))
                ((batx != 0 && (future[FSCDBAS] += future[FCDBAS] - d_date)))
                REPORTS || return   # no warning
                iseenit=1
                ((ipage == 0)) && pause 1
                ipage=1
                proutn 'Lt. Uhura-  "Captain, the starbase in'; cramlc 1 $d_isx $d_isy
                skip 1
                prout "   reports that it is under attack from the Klingon Super-commander."
                proutn "   It can survive until stardate "; cramf ${future[FSCDBAS]} 0 1; prout ' ."'
                ((resting == 0)) && return
                prout 'Mr. Spock-  "Captain, shall we cancel the rest period?"'
                ja || return
                resting=0 Time=0   # actually finished
                return
            fi
        done
    fi
    # an intelligence report?
    if rgt 200000 || ! REPORTS || ((starch[d_isx * 16 + d_isy] > 0)); then return; fi
    ((ipage == 0)) && pause 1
    ipage=1
    prout 'Lt. Uhura-  "Captain, Starfleet Intelligence reports'
    proutn "   the Super-commander is in"; cramlc 1 $d_isx $d_isy; prout '."'
}

movetho() {
    local -i idx idy im i
    # move the Tholean
    ((ithere == 0 || justin == 1)) && return
    if ((ithx == 1 && ithy == 1)); then idx=1 idy=10
    elif ((ithx == 1 && ithy == 10)); then idx=10 idy=10
    elif ((ithx == 10 && ithy == 10)); then idx=10 idy=1
    elif ((ithx == 10 && ithy == 1)); then idx=1 idy=1
    else ithere=0; return; fi   # something is wrong!
    # nothing if blocked
    ((quad[idx * 16 + idy] != IHDOT && quad[idx * 16 + idy] != IHWEB)) && return
    quad[ithx * 16 + ithy]=$IHWEB
    if ((ithx != idx)); then
        ((im = idx > ithx ? 1 : -1))   # along x
        while ((ithx != idx)); do
            ((ithx += im))
            ((quad[ithx * 16 + ithy] == IHDOT)) && quad[ithx * 16 + ithy]=$IHWEB
        done
    elif ((ithy != idy)); then
        ((im = idy > ithy ? 1 : -1))   # along y
        while ((ithy != idy)); do
            ((ithy += im))
            ((quad[ithx * 16 + ithy] == IHDOT)) && quad[ithx * 16 + ithy]=$IHWEB
        done
    fi
    quad[ithx * 16 + ithy]=$IHT
    # all the holes plugged?
    for ((i = 1; i < 11; i++)); do
        ((quad[16 + i] != IHWEB && quad[16 + i] != IHT)) && return
        ((quad[160 + i] != IHWEB && quad[160 + i] != IHT)) && return
        ((quad[i * 16 + 1] != IHWEB && quad[i * 16 + 1] != IHT)) && return
        ((quad[i * 16 + 10] != IHWEB && quad[i * 16 + 10] != IHT)) && return
    done
    # all plugged up: the Tholian splits
    quad[ithx * 16 + ithy]=$IHWEB
    dropin $IHBLANK
    crmena 1 $IHT 2 $ithx $ithy
    prout " completes web."
    ithere=0 ithx=0 ithy=0
}

# ---- events.c ----------------------------------------------------------------------------------------------------
events() {
    local -i ictbeam=0 istract=0 line i=0 j k l ixhold=0 iyhold=0 fintim datemin xtime repair yank=0
    ipage=0
    ((fintim = d_date + Time))
    if ((stdamtim == FAR)) && ! REPORTS; then
        # the chart is no longer updated: the radio is dead
        stdamtim=$d_date
        for ((i = 1; i <= 8; i++)); do for ((j = 1; j <= 8; j++)); do
            ((starch[i * 16 + j] == 1)) && starch[i * 16 + j]=$((d_galaxy[i * 16 + j] + 1000))
        done; done
    fi
    while :; do
        # the earliest event; line == 0 if none
        line=$FSPY
        ((alldone)) && return
        datemin=$fintim
        for ((l = 1; l <= NEVENTS; l++)); do ((future[l] <= datemin)) && line=$l datemin=${future[l]}; done
        ((xtime = datemin - d_date, d_date = datemin))
        # the Federation's resources go down; the remaining time
        ((d_remres -= (d_remkl + 4 * d_remcom) * xtime, d_remtime = d_remres / (d_remkl + 4 * d_remcom)))
        if ((d_remtime <= 0)); then finish $FDEPLETE; return; fi
        # is the life support adequate?
        if ((damage[DLIFSUP] && condit != IHDOCKED)); then
            if ((lsupres < xtime && damage[DLIFSUP] > lsupres)); then finish $FLIFESUP; return; fi
            ((lsupres -= xtime))
            ((damage[DLIFSUP] <= xtime)) && lsupres=$inlsr
        fi
        # the repairs
        repair=$xtime
        ((condit == IHDOCKED)) && fdiv $repair $docfac && repair=$R
        for ((l = 1; l <= ndevice; l++)); do # (not the death ray here)
            ((damage[l] > 0 && l != DDRAY && (damage[l] -= damage[l] - repair > 0 ? repair : damage[l])))
        done
        # the death ray, if docked (the C tests damage[l], l = 16, past the end of damage[]: 0 there)
        ((damage[DDRAY] > 0 && condit == IHDOCKED && (damage[DDRAY] -= 0 - xtime > 0 ? xtime : damage[DDRAY])))
        # the radio repaired: the star chart and the attack reports
        if ((stdamtim != FAR)) && REPORTS; then
            stdamtim=$FAR
            prout 'Lt. Uhura- "Captain, the sub-space radio is working and'
            prout "   surveillance reports are coming in."
            skip 1
            for ((i = 1; i <= 8; i++)); do for ((j = 1; j <= 8; j++)); do
                ((starch[i * 16 + j] > 999)) && starch[i * 16 + j]=1
            done; done
            if ((iseenit == 0)); then attakreport; iseenit=1; fi
            skip 1
            prout '   The star chart is now up to date."'
            skip 1
        fi
        # the event LINE
        ((Time -= xtime))
        case $line in
            $FSNOVA) # a supernova
                ((ipage == 0)) && pause 1
                ipage=1
                snova 0 0
                expran $((intime / 2)); future[FSNOVA]=$((d_date + R))
                ((d_galaxy[quadx * 16 + quady] == 1000)) && return
                ;;
            $FSPY | $FTBEAM) # FSPY: the spy - should the S.C. tractor beam? / FTBEAM: a tractor beam
                if ((line == FSPY)); then
                    ((d_nscrem == 0 || ictbeam + istract > 0 || condit == IHDOCKED || isatb == 1 || iscate == 1)) && return
                    if ((ientesc || (energy < 2000 * S && torps < 4 && shield < 1250 * S) ||
                        (damage[DPHASER] > 0 && (damage[DPHOTON] > 0 || torps < 4)) ||
                        (damage[DSHIELD] > 0 && (energy < 2500 * S || damage[DPHASER] > 0) &&
                            (torps < 5 || damage[DPHOTON] > 0)))); then
                        # tractor-beam her!
                        istract=1
                        ((yank = (d_isx - quadx) ** 2 + (d_isy - quady) ** 2))
                    else
                        return
                    fi
                fi
                if ((line == FTBEAM)); then
                    if ((d_remcom == 0)); then future[FTBEAM]=$FAR; continue; fi
                    irnd $d_remcom; i=$((R + 1))
                    ((yank = (d_cx[i] - quadx) ** 2 + (d_cy[i] - quady) ** 2))
                    if ((istract || condit == IHDOCKED || yank == 0)); then
                        # drats! reschedule
                        expran $((3 * intime / 2 / d_remcom)); future[FTBEAM]=$((d_date + Time + R))
                        continue
                    fi
                fi
                # the tractor beams merge here
                fsqrt $((yank * S)); yank=$R
                ((ipage == 0)) && pause 1
                ipage=1
                ((Time = yank * 8 / 45))   # (10.0/(7.5*7.5))*yank: 7.5 is the yank rate (warp 7.5)
                ictbeam=1
                skip 1
                proutn "***"; crmshp; prout " caught in long range tractor beam--"
                # Kirk & Co. on a planet?
                atover 1   # (grab)
                ((alldone)) && return
                if ((icraft == 1)); then finish $FSTRACTOR; return; fi   # caught in the Galileo?
                # is the shuttle aboard?
                if ((iscraft == 0)); then
                    skip 1
                    if rgt 500000; then
                        prout "Galileo, left on the planet surface, is captured"
                        prout "by aliens and made into a flying McDonald's."
                        damage[DSHUTTL]=$((-10 * S))
                        iscraft=-1
                    else
                        prout "Galileo, left on the planet surface, is well hidden."
                    fi
                fi
                if ((line == 0)); then quadx=$d_isx quady=$d_isy; else quadx=${d_cx[i]} quady=${d_cy[i]}; fi
                iran10; sectx=I1 secty=I2
                crmshp; proutn " is pulled to"; cramlc 1 $quadx $quady; proutn ", "; cramlc 2 $sectx $secty
                skip 1
                if ((resting)); then prout "(Remainder of rest/repair period cancelled.)"; resting=0; fi
                if ((shldup == 0)); then
                    if ((damage[DSHIELD] == 0 && shield > 0)); then sheild 2; shldchg=0   # shields up
                    else prout "(Shields not currently useable.)"; fi
                fi
                newqad 0
                # the finish time: the time of the tractor beam
                ((fintim = d_date + Time))
                if ((d_remcom <= 0)); then future[FTBEAM]=$FAR
                else expran $((3 * intime / 2 / d_remcom)); future[FTBEAM]=$((d_date + Time + R)); fi
                ;;
            $FSNAP) # a snapshot of the universe (for the time warp)
                snapshot
                d_snap=1
                expran $((intime / 2)); future[FSNAP]=$((d_date + R))
                ;;
            $FBATTAK) # a commander attacks a starbase
                if ((d_remcom == 0 || d_rembase == 0)); then
                    future[FBATTAK]=$FAR future[FCDBAS]=$FAR   # no can do
                    continue
                fi
                i=0
                for ((j = 1; j <= d_rembase; j++)); do
                    for ((k = 1; k <= d_remcom; k++)); do
                        if ((d_baseqx[j] == d_cx[k] && d_baseqy[j] == d_cy[k] &&
                            (d_baseqx[j] != quadx || d_baseqy[j] != quady) &&
                            (d_baseqx[j] != d_isx || d_baseqy[j] != d_isy))); then
                            i=1
                            break
                        fi
                    done
                    ((i == 1)) && break
                done
                if ((j > d_rembase)); then
                    # no match: try later
                    expran $((3 * intime / 10)); future[FBATTAK]=$((d_date + R))
                    future[FCDBAS]=$FAR
                    continue
                fi
                # a commander and a starbase: the attack
                batx=${d_baseqx[j]} baty=${d_baseqy[j]}
                rnd; future[FCDBAS]=$((d_date + S + (3 * RT + 500) / 1000))
                ((isatb && (future[FCDBAS] += future[FSCDBAS] - d_date)))   # more time if the SC attacks already
                expran $((3 * intime / 10)); future[FBATTAK]=$((future[FCDBAS] + R))
                iseenit=0
                REPORTS || continue   # no warning :-(
                iseenit=1
                ((ipage == 0)) && pause 1
                ipage=1
                skip 1
                proutn 'Lt. Uhura-  "Captain, the starbase in'; cramlc 1 $batx $baty
                skip 1
                prout "   reports that it is under atttack and that it can"
                proutn "   hold out only until stardate "; cramf ${future[FCDBAS]} 1 1; prout '."'
                if ((resting)); then
                    skip 1
                    proutn 'Mr. Spock-  "Captain, shall we cancel the rest period?"'
                    if ja; then resting=0 Time=0; return; fi
                fi
                ;;
            $FSCDBAS | $FCDBAS) # FSCDBAS: the Supercommander destroys a base / FCDBAS: a commander does
                if ((line == FSCDBAS)); then
                    future[FSCDBAS]=$FAR
                    isatb=2
                    ((d_galaxy[d_isx * 16 + d_isy] % 100 < 10)) && continue   # (was return!)
                    ixhold=$batx iyhold=$baty
                    batx=$d_isx baty=$d_isy
                fi
                if ((line == FCDBAS)); then
                    future[FCDBAS]=$FAR
                    # the lucky pair
                    for ((i = 1; i <= d_remcom; i++)); do ((d_cx[i] == batx && d_cy[i] == baty)) && break; done
                    if ((i > d_remcom || d_rembase == 0 || d_galaxy[batx * 16 + baty] % 100 < 10)); then
                        batx=0 baty=0   # nothing to do after all
                        continue
                    fi
                fi
                # any commander destroying a base (not perfect, but will have to do)
                ((starch[batx * 16 + baty] == -1)) && starch[batx * 16 + baty]=0
                if ((batx == quadx && baty == quady)); then
                    # in the starship's quadrant
                    ((starch[batx * 16 + baty] > 999 && (starch[batx * 16 + baty] -= 10)))
                    quad[basex * 16 + basey]=$IHDOT
                    basex=0 basey=0
                    newcnd
                    skip 1
                    prout 'Spock-  "Captain, I believe the starbase has been destroyed."'
                elif ((d_rembase != 1)) && REPORTS; then
                    # word by subspace radio
                    ((ipage == 0)) && pause 1
                    ipage=1
                    skip 1
                    prout 'Lt. Uhura-  "Captain, Starfleet Command reports that'
                    proutn "   the starbase in"; cramlc 1 $batx $baty; prout " has been destroyed by"
                    if ((isatb == 2)); then prout "the Klingon Super-Commander"; else prout "a Klingon Commander"; fi
                fi
                # the starbase out of the galaxy
                ((d_galaxy[batx * 16 + baty] -= 10))
                for ((i = 1; i <= d_rembase; i++)); do
                    if ((d_baseqx[i] == batx && d_baseqy[i] == baty)); then
                        d_baseqx[i]=${d_baseqx[d_rembase]} d_baseqy[i]=${d_baseqy[d_rembase]}
                    fi
                done
                ((d_rembase--))
                if ((isatb == 2)); then batx=$ixhold baty=$iyhold isatb=0   # a commander's base attack again
                else batx=0 baty=0; fi
                ;;
            $FSCMOVE) # the Supercommander moves
                future[FSCMOVE]=$((d_date + 277700))
                ((ientesc + istract == 0 && isatb != 1 && (iscate != 1 || justin == 1))) && scom
                ;;
            $FDSPROB) # the deep space probe moves
                future[FDSPROB]=$((d_date + 10000))
                ((probex += probeinx, probey += probeiny))
                ((i = (probex / 10 + 50000000) / T, j = (probey / 10 + 50000000) / T))
                if ((probecx != i || probecy != j)); then
                    probecx=$i probecy=$j
                    if ((i < 1 || i > 8 || j < 1 || j > 8 || d_galaxy[probecx * 16 + probecy] == 1000)); then
                        # it left the galaxy, or ran into a supernova
                        if REPORTS; then
                            ((ipage == 0)) && pause 1
                            ipage=1
                            skip 1
                            proutn 'Lt. Uhura-  "The deep space probe '
                            if ((i < 1 || i > 8 || j < 1 || j > 8)); then proutn "has left the galaxy"
                            else proutn "is no longer transmitting"; fi
                            prout '."'
                        fi
                        future[FDSPROB]=$FAR
                        continue
                    fi
                    if REPORTS; then
                        ((ipage == 0)) && pause 1
                        ipage=1
                        skip 1
                        proutn 'Lt. Uhura-  "The deep space probe is now in '; cramlc 1 $probecx $probecy; prout '."'
                    fi
                fi
                # the star chart, if the radio works or the base's can be used
                REPORTS && starch[probecx * 16 + probecy]=$((damage[DRADIO] > 0 ? d_galaxy[probecx * 16 + probecy] + 1000 : 1))
                ((proben--))   # one less to travel
                if ((proben == 0 && isarmed && d_galaxy[probecx * 16 + probecy] % 10 > 0)); then
                    # let's blow the sucker!
                    snova 1 0
                    future[FDSPROB]=$FAR
                    ((d_galaxy[quadx * 16 + quady] == 1000)) && return
                fi
                ;;
        esac
    done
}

waiting() { # REST
    local -i key temp delay origTime rtime
    ididit=0
    while :; do
        scan; key=$KEY
        ((key != IHEOL)) && break
        proutn "How long? "
    done
    chew
    if ((key != IHREAL)); then huh; return; fi
    origTime=$aaitem delay=$aaitem
    ((delay <= 0)) && return
    if ((delay >= d_remtime || nenhere != 0)); then
        prout "Are you sure? "
        ja || return
    fi
    # rest periods (events) alternate with attacks
    resting=1
    while :; do
        ((delay <= 0)) && resting=0
        if ((resting == 0)); then cramf $d_remtime 0 2; prout " stardates left."; return; fi
        temp=$delay Time=$delay
        if ((nenhere)); then
            rnd; rtime=$((S + (RT + 500) / 1000))
            ((rtime < temp && (temp = rtime)))
            Time=$temp
        fi
        ((Time < delay)) && attack 0
        ((nenhere == 0)) && movetho
        ((alldone)) && return
        events
        ididit=1
        ((alldone)) && return
        ((delay -= temp))
        ((d_galaxy[quadx * 16 + quady] != 1000)) || break   # leave if the quadrant supernovas
    done
    resting=0 Time=0
}

nova() { # nova IX IY: a star goes nova
    local -ia course=(0 10500000000 12000000000 1500000000 9000000000 0 3000000000 7500000000 6000000000 4500000000)
    local -ia hx=() hy=()
    local -i ix=$1 iy=$2 bot top top2 kount icx icy mm nn j iquad iquad1 i ll newcx newcy ii jj diff
    if rlt 50000; then snova $ix $iy; return; fi   # wow! we've supernova'ed
    # the first nova
    quad[ix * 16 + iy]=$IHDOT
    crmena 1 $IHSTAR 2 $ix $iy; prout " novas."
    ((d_galaxy[quadx * 16 + quady] -= 1, d_starkl++))
    # a stack, to set off the stars around
    bot=1 top=1 top2=1 kount=0 icx=0 icy=0
    hx[1]=$ix hy[1]=$iy
    while :; do
        for ((mm = bot; mm <= top; mm++)); do
            for ((nn = 1; nn <= 3; nn++)); do # nn, j: the squares around
                for ((j = 1; j <= 3; j++)); do
                    ((j == 2 && nn == 2)) && continue
                    ((ii = hx[mm] + nn - 2, jj = hy[mm] + j - 2))
                    ((ii < 1 || ii > 10 || jj < 1 || jj > 10)) && continue
                    iquad=${quad[ii * 16 + jj]}
                    case $iquad in
                        $IHSTAR) # another star
                            if rlt 50000; then snova $ii $jj; return; fi   # this one supernovas
                            ((top2++))
                            hx[top2]=$ii hy[top2]=$jj
                            ((d_galaxy[quadx * 16 + quady] -= 1, d_starkl++))
                            crmena 1 $IHSTAR 2 $ii $jj; prout " novas."
                            quad[ii * 16 + jj]=$IHDOT
                            ;;
                        $IHP) # the planet is destroyed
                            ((d_newstuf[quadx * 16 + quady] -= 1, d_nplankl++))
                            crmena 1 $IHP 2 $ii $jj; prout " destroyed."
                            d_plx[iplnet]=0 d_ply[iplnet]=0 d_plclass[iplnet]=0 d_plcrys[iplnet]=0 d_plknown[iplnet]=0
                            iplnet=0 plnetx=0 plnety=0
                            if ((landed == 1)); then finish $FPNOVA; return; fi
                            quad[ii * 16 + jj]=$IHDOT
                            ;;
                        $IHB) # the base is destroyed
                            ((d_galaxy[quadx * 16 + quady] -= 10))
                            for ((i = 1; i <= d_rembase; i++)); do ((d_baseqx[i] == quadx && d_baseqy[i] == quady)) && break; done
                            d_baseqx[i]=${d_baseqx[d_rembase]} d_baseqy[i]=${d_baseqy[d_rembase]}
                            ((d_rembase--))
                            basex=0 basey=0
                            ((d_basekl++))
                            newcnd
                            crmena 1 $IHB 2 $ii $jj; prout " destroyed."
                            quad[ii * 16 + jj]=$IHDOT
                            ;;
                        $IHE | $IHF) # the ship is buffeted
                            prout "***Starship buffeted by nova."
                            if ((shldup)); then
                                if ((shield >= 2000 * S)); then ((shield -= 2000 * S))
                                else
                                    ((diff = 2000 * S - shield, energy -= diff))
                                    shield=0 shldup=0
                                    prout "***Shields knocked out."
                                    rnd; tmul $((damfac / 200)) $RT; fmul $R $diff; ((damage[DSHIELD] += R))
                                fi
                            else
                                ((energy -= 2000 * S))
                            fi
                            if ((energy <= 0)); then finish $FNOVA; return; fi
                            # the course the nova gives the starship
                            ((icx += sectx - hx[mm], icy += secty - hy[mm], kount++))
                            ;;
                        $IHK) # a Klingon dies
                            deadkl $ii $jj $iquad $ii $jj
                            ;;
                        $IHC | $IHS | $IHR) # the big enemies are damaged or destroyed
                            for ((ll = 1; ll <= nenhere; ll++)); do ((kx[ll] == ii && ky[ll] == jj)) && break; done
                            ((kpower[ll] -= 800 * S))   # if the firepower is lost, it dies
                            if ((kpower[ll] <= 0)); then deadkl $ii $jj $iquad $ii $jj; continue; fi
                            ((newcx = ii + ii - hx[mm], newcy = jj + jj - hy[mm]))
                            crmena 1 $iquad 2 $ii $jj; proutn " damaged"
                            if ((newcx < 1 || newcx > 10 || newcy < 1 || newcy > 10)); then skip 1; continue; fi   # can't leave
                            iquad1=${quad[newcx * 16 + newcy]}
                            if ((iquad1 == IHBLANK)); then
                                proutn ", blasted into "; crmena 0 $IHBLANK 2 $newcx $newcy
                                skip 1
                                deadkl $ii $jj $iquad $newcx $newcy
                                continue
                            fi
                            if ((iquad1 != IHDOT)); then skip 1; continue; fi   # can't move into something else
                            proutn ", buffeted to"; cramlc 2 $newcx $newcy
                            quad[ii * 16 + jj]=$IHDOT
                            quad[newcx * 16 + newcy]=$iquad
                            kx[ll]=$newcx ky[ll]=$newcy
                            dist_t $((sectx - newcx)) $((secty - newcy)); kavgd[ll]=$R kdist[ll]=$R
                            skip 1
                            ;;
                    esac
                done
            done
        done
        ((top == top2)) && break
        ((bot = top + 1, top = top2))
    done
    ((kount == 0)) && return
    # the starship was hit by the nova: kick it away
    ((dist = kount * S / 10))
    ((icx && (icx = icx < 0 ? -1 : 1), icy && (icy = icy < 0 ? -1 : 1)))
    direc=${course[3 * (icx + 1) + icy + 2]}
    ((direc == 0)) && dist=0
    ((distt = dist * 1000))
    ((dist == 0)) && return
    ((Time = 10 * dist / 16))
    skip 1
    prout "Force of nova displaces starship."
    iattak=2   # (no recursion)
    lmove
    ((Time = 10 * dist / 16))
}

snova() { # snova INSX INSY: a supernova (0 0: the scheduled one; 1 0: the NOVAMAX)
    local -i insx=$1 insy=$2 comdead kldead iscdead nrmdead npdead nqx nqy nsx=$1 nsy=$2 num insipient=0
    local -i nstars l maxloop
    if ((insy == 0)); then
        if ((insx == 1)); then
            nqx=$probecx nqy=$probecy   # the NOVAMAX
        else
            # the scheduled supernova: which star (not favoring the top left of the galaxy)
            nstars=0
            for ((nqx = 1; nqx <= 8; nqx++)); do for ((nqy = 1; nqy <= 8; nqy++)); do
                ((nstars += d_galaxy[nqx * 16 + nqy] % 10))
            done; done
            ((nstars == 0)) && return   # nothing to supernova
            irnd $nstars; num=$((R + 1))
            for ((nqx = 1; nqx <= 8; nqx++)); do
                for ((nqy = 1; nqy <= 8; nqy++)); do
                    ((num -= d_galaxy[nqx * 16 + nqy] % 10))
                    ((num <= 0)) && break
                done
                ((num <= 0)) && break
            done
        fi
        if ((nqx != quady || nqy != quady || justin != 0)); then   # (sic: nqx != quady)
            # not here, or we just came (in route)
            if REPORTS; then
                skip 1
                proutn "Message from Starfleet Command       Stardate "; cramf $d_date 0 1
                skip 1
                proutn "     Supernova in"; cramlc 1 $nqx $nqy; prout "; caution advised."
            fi
        else
            # we are in the quadrant!
            insipient=1
            irnd $((d_galaxy[nqx * 16 + nqy] % 10)); num=$((R + 1))
            for ((nsx = 1; nsx < 10; nsx++)); do
                for ((nsy = 1; nsy < 10; nsy++)); do
                    if ((quad[nsx * 16 + nsy] == IHSTAR)); then ((num--)); ((num == 0)) && break; fi
                done
                ((num == 0)) && break
            done
        fi
    else
        insipient=1
    fi
    if ((insipient)); then
        skip 1
        prouts "***RED ALERT!  RED ALERT!"
        skip 1
        proutn "***Incipient supernova detected at"; cramlc 2 $nsx $nsy
        skip 1
        nqx=$quadx nqy=$quady
        if (((nsx - sectx) ** 2 + (nsy - secty) ** 2 <= 2)); then
            proutn "Emergency override attempts t"
            prouts "***************"
            skip 1
            stars
            alldone=1
        fi
    fi
    # the Klingons of the quadrant die
    num=${d_galaxy[nqx * 16 + nqy]}
    ((kldead = num / 100, d_remkl -= kldead))
    comdead=0 iscdead=0
    if ((nqx == d_isx && nqy == d_isy)); then
        # the Supercommander is done in!
        d_nscrem=0 d_isx=0 d_isy=0 isatb=0 iscate=0
        iscdead=1
        ((kldead--))   # the proper kill credit
        future[FSCMOVE]=$FAR future[FSCDBAS]=$FAR
    fi
    if ((d_remcom)); then
        maxloop=$d_remcom
        for ((l = 1; l <= maxloop; l++)); do
            if ((d_cx[l] == nqx && d_cy[l] == nqy)); then
                d_cx[l]=${d_cx[d_remcom]} d_cy[l]=${d_cy[d_remcom]}
                d_cx[d_remcom]=0 d_cy[d_remcom]=0
                ((d_remcom--, kldead--, comdead++))
                ((d_remcom == 0)) && future[FTBEAM]=$FAR
                break
            fi
        done
    fi
    # the Romulans and the planets of the quadrant
    num=${d_newstuf[nqx * 16 + nqy]}
    d_newstuf[nqx * 16 + nqy]=0
    ((nrmdead = num / 10, d_nromrem -= nrmdead, npdead = num - nrmdead * 10))
    if ((npdead)); then
        for ((l = 1; l <= inplan; l++)); do
            if ((d_plx[l] == nqx && d_ply[l] == nqy)); then
                d_plx[l]=0 d_ply[l]=0 d_plclass[l]=0 d_plcrys[l]=0 d_plknown[l]=0
            fi
        done
    fi
    # and its base
    if ((d_rembase)); then
        maxloop=$d_rembase
        for ((l = 1; l <= maxloop; l++)); do
            if ((d_baseqx[l] == nqx && d_baseqy[l] == nqy)); then
                d_baseqx[l]=${d_baseqx[d_rembase]} d_baseqy[l]=${d_baseqy[d_rembase]}
                d_baseqx[d_rembase]=0 d_baseqy[d_rembase]=0
                ((d_rembase--))
                break
            fi
        done
    fi
    # the starship did it: the tally
    if ((insx)); then
        ((num = d_galaxy[nqx * 16 + nqy] % 100))
        ((d_starkl += num % 10, d_basekl += num / 10, d_killk += kldead, d_killc += comdead))
        ((d_nromkl += nrmdead, d_nplankl += npdead, d_nsckill += iscdead))
    fi
    # the supernova, in the galaxy and on the chart
    if ((quadx == nqx && quady == nqy)) || REPORTS; then starch[nqx * 16 + nqy]=1; fi
    d_galaxy[nqx * 16 + nqy]=1000
    # the last Klingons destroyed?
    if ((d_remkl == 0 && (nqx != quadx || nqy != quady))); then
        skip 2
        ((insx == 0)) && prout "Lucky you!"
        proutn "A supernova in"; cramlc 1 $nqx $nqy; prout " has just destroyed the last Klingons."
        finish $FWON
        return
    fi
    # some Klingons remain: go on, or die in the supernova
    ((alldone)) && finish $FSNOVAED
}

# ---- battle.c ------------------------------------------------------------------------------------------------------
sheild() { # SHIELDS (sheild 1), or up for a tractor beam (sheild 2)
    local -i key action=0   # 0 NONE, 1 SHUP, 2 SHDN, 3 NRG
    ididit=0
    if (($1 == 2)); then action=1
    else
        scan; key=$KEY
        if ((key == IHALPHA)); then
            if isit transfer; then action=3
            else
                chew
                if ((damage[DSHIELD])); then prout "Shields damaged and down."; return; fi
                if isit up; then action=1; elif isit down; then action=2; fi
            fi
        fi
        if ((action == 0)); then
            proutn "Do you wish to change shield energy? "
            if ja; then
                proutn "Energy to transfer to shields- "
                action=3
            elif ((damage[DSHIELD])); then
                prout "Shields damaged and down."; return
            elif ((shldup)); then
                proutn "Shields are up. Do you want them down? "
                if ja; then action=2; else chew; return; fi
            else
                proutn "Shields are down. Do you want them up? "
                if ja; then action=1; else chew; return; fi
            fi
        fi
    fi
    case $action in
        1) # raise the shields
            if ((shldup)); then prout "Shields already up."; return; fi
            shldup=1 shldchg=1
            ((condit != IHDOCKED && (energy -= 50 * S)))
            prout "Shields raised."
            if ((energy <= 0)); then
                skip 1
                prout "Shields raising uses up last of energy."
                finish $FNRG
                return
            fi
            ididit=1
            ;;
        2)
            if ((shldup == 0)); then prout "Shields already down."; return; fi
            shldup=0 shldchg=1
            prout "Shields lowered."
            ididit=1
            ;;
        3)
            while scan; ((KEY != IHREAL)); do chew; proutn "Energy to transfer to shields- "; done
            chew
            ((aaitem == 0)) && return
            if ((aaitem > energy)); then prout "Insufficient ship energy."; return; fi
            ididit=1
            if ((shield + aaitem >= inshld)); then
                prout "Shield energy maximized."
                ((shield + aaitem > inshld)) && prout "Excess energy requested returned to ship energy"
                ((energy -= inshld - shield, shield = inshld))
                return
            fi
            if ((aaitem < 0 && energy - aaitem > inenrg)); then
                # the shield drain loophole
                skip 1
                prout "Engineering to bridge--"
                prout "  Scott here. Power circuit problem, Captain."
                prout "  I can't drain the shields."
                ididit=0
                return
            fi
            if ((shield + aaitem < 0)); then
                prout "All shield energy transferred to ship."
                ((energy += shield, shield = 0))
                return
            fi
            proutn 'Scotty- "'
            if ((aaitem > 0)); then prout 'Transferring energy to shields."'; else prout 'Draining energy from shields."'; fi
            ((shield += aaitem, energy -= aaitem))
            ;;
    esac
}

ram() { # ram IBUMPD IENM IX IY
    local -i ibumpd=$1 ienm=$2 ix=$3 iy=$4 type=$S icas l
    prouts "***RED ALERT!  RED ALERT!"
    skip 1
    prout "***COLLISION IMMINENT."
    skip 2
    proutn "***"; crmshp
    case $ienm in $IHR) type=1500000 ;; $IHC) type=2000000 ;; $IHS) type=2500000 ;; $IHT) type=500000 ;; esac
    if ((ibumpd)); then proutn " rammed by "; else proutn " rams "; fi
    crmena 0 $ienm 2 $ix $iy
    ((ibumpd)) && proutn " (original position)"
    skip 1
    deadkl $ix $iy $ienm $sectx $secty
    proutn "***"; crmshp; prout " heavily damaged."
    irnd 20; icas=$((10 + R))
    proutn "***Sickbay reports "; crami $icas 1; prout " casualties."
    ((casual += icas))
    for ((l = 1; l <= ndevice; l++)); do
        ((l == DDRAY)) && continue   # not the death ray
        ((damage[l] < 0)) && continue
        rnd; tmul $damfac $((10 * type / S * RT + T))
        ((damage[l] += Time + R))   # damage at least for the time of the travel!
    done
    shldup=0
    if ((d_remkl)); then pause 2; dreprt; else finish $FWON; fi
}

declare -i HIT=0 COURSE=0

torpedo() { # torpedo COURSE R INX INY: COURSE, R in billionths; HIT: the hit on our ship (the C's *hit)
    local -i course=$1 r=$2 inx=$3 iny=$4 l iquad ix iy jx=0 jy=0 shoved=0 ll ac angle bullseye x y
    local -i ang temp xx yy kp h1 dx dy sa ca bs
    ((ac = course + r / 4, angle = (15 * T - ac) * 5235988 / 10000000, bullseye = (15 * T - course) * 5235988 / 10000000))
    deltas $ac 5235988; dx=$DX dy=$DY
    ((x = inx * T, y = iny * T))
    trig $((bullseye - angle)); ((bs = SIN < 0 ? -SIN : SIN))
    # the flight of one torpedo
    for ((l = 1; l <= 15; l++)); do
        ((x += dx, ix = (x + T / 2) / T))
        ((ix < 1 || ix > 10)) && break
        ((y += dy, iy = (y + T / 2) / T))
        ((iy < 1 || iy > 10)) && break
        ((l == 4 || l == 9)) && skip 1
        cramt $x 0 1; proutn " - "; cramt $y 0 1; proutn "   "
        iquad=${quad[ix * 16 + iy]}
        ((iquad == IHDOT)) && continue
        # it hit something
        skip 1
        case $iquad in
            $IHE | $IHF) # our ship
                skip 1
                proutn "Torpedo hits "; crmshp; prout "."
                torphit $ix $iy $inx $iny $bs; HIT=$R
                newcnd   # undock
                # we may be displaced
                ((landed == 1)) && return   # (a cheat, on a planet)
                shove $angle $ix $iy; jx=I1 jy=I2
                ((jx < 1 || jx > 10 || jy < 1 || jy > 10)) && return
                if ((quad[jx * 16 + jy] == IHBLANK)); then finish $FHOLE; return; fi
                ((quad[jx * 16 + jy] != IHDOT)) && return   # can't move into an object
                sectx=$jx secty=$jy
                crmshp
                shoved=1
                ;;
            $IHC | $IHS | $IHR | $IHK) # a commander (it may neutralize the torpedo), a regular enemy
                if ((iquad == IHC || iquad == IHS)) && rle 50000; then
                    crmena 1 $iquad 2 $ix $iy
                    prout " uses anti-photon device;"
                    prout "   torpedo neutralized."
                    return
                fi
                for ((ll = 1; ll <= nenhere; ll++)); do ((ix == kx[ll] && iy == ky[ll])) && break; done
                ((kp = kpower[ll] < 0 ? -kpower[ll] : kpower[ll]))
                torphit $ix $iy $inx $iny $bs; h1=$R
                ((kp < h1 && (h1 = kp)))
                ((kpower[ll] -= kpower[ll] < 0 ? -h1 : h1))
                if ((kpower[ll] == 0)); then deadkl $ix $iy $iquad $ix $iy; return; fi
                crmena 1 $iquad 2 $ix $iy
                # damaged but not destroyed: displaced?
                shove $angle $ix $iy; jx=I1 jy=I2
                if ((jx < 1 || jx > 10 || jy < 1 || jy > 10)); then prout " damaged but not destroyed."; return; fi
                if ((quad[jx * 16 + jy] == IHBLANK)); then
                    prout " buffeted into black hole."
                    deadkl $ix $iy $iquad $jx $jy
                    return
                fi
                if ((quad[jx * 16 + jy] != IHDOT)); then prout " damaged but not destroyed."; return; fi   # can't move
                prout " damaged--"
                kx[ll]=$jx ky[ll]=$jy
                shoved=1
                ;;
            $IHB) # a base
                prout "***STARBASE DESTROYED.."
                ((starch[quadx * 16 + quady] < 0)) && starch[quadx * 16 + quady]=0
                for ((ll = 1; ll <= d_rembase; ll++)); do
                    if ((d_baseqx[ll] == quadx && d_baseqy[ll] == quady)); then
                        d_baseqx[ll]=${d_baseqx[d_rembase]} d_baseqy[ll]=${d_baseqy[d_rembase]}
                        break
                    fi
                done
                quad[ix * 16 + iy]=$IHDOT
                ((d_rembase--))
                basex=0 basey=0
                ((d_galaxy[quadx * 16 + quady] -= 10, d_basekl++))
                newcnd
                return
                ;;
            $IHP) # a planet
                crmena 1 $iquad 2 $ix $iy
                prout " destroyed."
                ((d_nplankl++, d_newstuf[quadx * 16 + quady] -= 1))
                d_plx[iplnet]=0 d_ply[iplnet]=0 d_plclass[iplnet]=0 d_plcrys[iplnet]=0 d_plknown[iplnet]=0
                iplnet=0 plnetx=0 plnety=0
                quad[ix * 16 + iy]=$IHDOT
                ((landed == 1)) && finish $FDPLANET   # the captain perishes on the planet
                return
                ;;
            $IHSTAR) # a star
                if rgt 100000; then nova $ix $iy; return; fi
                crmena 1 $IHSTAR 2 $ix $iy
                prout " unaffected by photon blast."
                return
                ;;
            $IHQUEST) # a thingy
                skip 1
                prouts "AAAAIIIIEEEEEEEEAAAAAAAAUUUUUGGGGGHHHHHHHHHHHH!!!"
                skip 1
                prouts "    HACK!     HACK!    HACK!        *CHOKE!*  "
                skip 1
                proutn "Mr. Spock-"
                prouts '  "Facinating!"'
                skip 1
                quad[ix * 16 + iy]=$IHDOT
                return
                ;;
            $IHBLANK) # a black hole
                skip 1
                crmena 1 $IHBLANK 2 $ix $iy
                prout " swallows torpedo."
                return
                ;;
            $IHWEB) # the web
                skip 1
                prout "***Torpedo absorbed by Tholian web."
                return
                ;;
            $IHT) # a Tholian
                skip 1
                crmena 1 $IHT 2 $ix $iy
                torphit $ix $iy $inx $iny $bs; h1=$R
                if ((h1 >= 600 * S)); then
                    prout " destroyed."
                    quad[ix * 16 + iy]=$IHDOT
                    ithere=0 ithx=0 ithy=0
                    return
                fi
                if rgt 50000; then prout " survives photon blast."; return; fi
                prout " disappears."
                quad[ix * 16 + iy]=$IHWEB
                ithere=0 ithx=0 ithy=0
                dropin $IHBLANK
                return
                ;;
            *) # a problem!
                skip 1
                proutn "Don't know how to handle collision with "
                crmena 1 $iquad 2 $ix $iy
                skip 1
                return
                ;;
        esac
        break
    done
    if ((shoved)); then
        quad[jx * 16 + jy]=$iquad
        quad[ix * 16 + iy]=$IHDOT
        proutn " displaced by blast to"; cramlc 2 $jx $jy
        skip 1
        for ((ll = 1; ll <= nenhere; ll++)); do
            dist_t $((sectx - kx[ll])) $((secty - ky[ll])); kdist[ll]=$R kavgd[ll]=$R
        done
        sortkl
        return
    fi
    skip 1
    prout "Torpedo missed."
}

torphit() { # R = |700 + 100*Rand() - 1000*sqrt((ix-inx)^2+(iy-iny)^2)*|sin(bullseye-angle)||, millionths
    local -i s
    rnd
    isqrt_t $((($1 - $3) ** 2 + ($2 - $4) ** 2)); s=$R
    tmul $s $5
    ((R = 700 * S + (100 * RT + 500) / 1000 - R, R < 0 && (R = -R)))
}

shove() { # shove ANGLE IX IY: I1, I2 - where a torpedo's blast pushes what it hit
    local -i ang temp sa ca xx yy
    rnd; ((ang = $1 + 5 * (RT - T / 2) / 2))
    trig $ang; ((sa = SIN < 0 ? -SIN : SIN, ca = COS < 0 ? -COS : COS, temp = sa > ca ? sa : ca))
    ((xx = (-SIN * T + (SIN <= 0 ? temp / 2 : -temp / 2)) / temp, yy = (COS * T + (COS >= 0 ? temp / 2 : -temp / 2)) / temp))
    ((I1 = ($2 * T + xx + T / 2) / T, I2 = ($3 * T + yy + T / 2) / T))
}

fry() { # fry HIT: a critical hit?
    local -i hit=$1 ncrit extradm ktr=1 l ll j a b
    local -ia cdam=()
    rnd; tmul $(((275 - 25 * skill) * S)) $((T + RT / 2)); ((hit < R)) && return
    rnd; fdiv $hit $((500 * S + (100 * RT + 500) / 1000)); ncrit=$((S + R))
    proutn "***CRITICAL HIT--"
    # which devices, and their damage
    for ((l = 1; l * S <= ncrit; l++)); do
        while :; do
            irnd $ndevice; j=$((R + 1))
            ((damage[j] < 0 || (j == DSHUTTL && iscraft != 1) || j == DDRAY)) || break   # (a cheat: the shuttle only aboard)
        done
        cdam[l]=$j
        fmul $hit $damfac; a=$R
        rnd; tmul $ncrit $((75 * T + 25 * RT)); b=$R
        fdiv $a $b; ((damage[j] += R))
        if ((l > 1)); then
            for ((ll = 2; ll <= l && j != cdam[ll - 1]; ll++)); do :; done
            ((ll <= l)) && continue
            ((ktr += 1))
            ((ktr == 3)) && skip 1
            proutn " and "
        fi
        proutn "${device[j]}"
    done
    prout " damaged."
    if ((damage[DSHIELD] && shldup)); then prout "***Shields knocked down."; shldup=0; fi
}

attack() { # attack K: the enemies attack (K == 0: with phasers)
    local -i k=$1 percent ihurt=0 l i=0 jx jy iquad itflag atackd=0 attempt=0 hit dustfac hitmax=0 hittot=0
    local -i chgfac=$T rq course propor hitsh absorb icas r
    iattak=1
    ((alldone)) && return
    ((ithere)) && movetho
    if ((neutz)); then neutz=0; return; fi   # the one chance not to be attacked
    (((comhere || ishere) && justin == 0 || skill == SEMERITUS)) && movcom
    ((nenhere == 0)) && return
    ((shldchg == 1)) && { rnd; chgfac=$((T / 4 + RT / 2)); }   # (billionths)
    skip 1
    ((skill <= SFAIR)) && i=2
    for ((l = 1; l <= nenhere; l++)); do
        ((kpower[l] < 0)) && continue   # too weak to attack
        # the hit's strength, and the shields'
        rnd; rq=$((RR * 16))   # r = rq / 2^35
        # photon torpedoes more likely if docked or the enemy's energy is low
        ((condit == IHDOCKED && (rq /= 4)))
        ((kpower[l] < 500 * S && (rq /= 4)))
        jx=${kx[l]} jy=${ky[l]}
        iquad=${quad[jx * 16 + jy]}
        ((itflag = (iquad == IHK && rq * S > 500 * 34359738368) || k == 0 ||
            (iquad == IHC && rq * S > 15000 * 34359738368) || (iquad == IHR && rq * S > 300000 * 34359738368) ||
            (iquad == IHS && rq * S > 70000 * 34359738368)))
        if ((itflag)); then
            # the enemy uses phasers
            ((condit == IHDOCKED)) && continue   # no use!
            attempt=1   # it attempts an attack
            rnd; dustfac=$((800000000 + RT / 20))   # (billionths)
            tpowt $dustfac ${kavgd[l]}; tmul ${kpower[l]} $R; hit=$R
            ((kpower[l] = kpower[l] * 3 / 4))
        else # the enemy uses a photon torpedo
            atan2t $((secty - jy)) $((jx - sectx)); course=$((R * 190985 / 100000))
            HIT=0
            proutn "***TORPEDO INCOMING"
            if ((damage[DSRSENS] <= 0)); then proutn " From "; crmena 0 $iquad $i $jx $jy; fi
            attempt=1
            prout "--"
            rnd; r=$RT; rnd; ((r = (r + RT) / 2 - T / 2))
            ((r += kpower[l] * r * 2 / 1000 / S))
            torpedo $course $r $jx $jy
            hit=$HIT
            ((d_remkl == 0)) && finish $FWON   # the Klingons did themselves in!
            ((d_galaxy[quadx * 16 + quady] == 1000 || alldone)) && return   # a supernova, or the end
            ((hit == 0)) && continue
        fi
        if ((shldup != 0 || shldchg != 0)); then
            # the shields take the hit
            ((propor = shield * T / inshld, propor < 100000000 && (propor = 100000000)))   # (billionths)
            tmul $hit $propor; tmul $R $chgfac; hitsh=$((R + S))
            atackd=1
            ((absorb = hitsh * 4 / 5, absorb > shield && (absorb = shield)))
            ((shield -= absorb, hit -= hitsh))
            ((propor > 100000000 && hit < energy / 200)) && continue
        fi
        # a hit: its size
        atackd=1 ihurt=1
        cramf $hit 0 2
        proutn " unit hit"
        if (((damage[DSRSENS] > 0 && itflag) || skill <= SFAIR)); then proutn " on the "; crmshp; fi
        if ((damage[DSRSENS] <= 0 && itflag)); then proutn " from "; crmena 0 $iquad $i $jx $jy; fi
        skip 1
        # a critical hit?
        ((hit > hitmax && (hitmax = hit), hittot += hit))
        fry $hit
        ((energy -= hit))
    done
    if ((energy <= 0)); then finish $FBATTLE; return; fi   # upon your shield, not with it...
    ((attempt == 0 && condit == IHDOCKED)) && prout "***Enemies decide against attacking your ship."
    ((atackd == 0)) && return
    ((percent = (100 * shield * S / inshld + S / 2) / S))
    if ((ihurt == 0)); then
        proutn "Enemy attack reduces shield strength to "   # the shields fully protect the ship
    else
        skip 1
        proutn "Energy left "; cramf $energy 0 2; proutn "    shields "
        if ((shldup)); then proutn "up, "; elif ((damage[DSHIELD] == 0)); then proutn "down, "; else proutn "damaged, "; fi
    fi
    crami $percent 1
    proutn "%   torpedoes left "; crami $torps 1
    skip 1
    # anyone hurt?
    if ((hitmax >= 200 * S || hittot >= 500 * S)); then
        rnd; tmul $hittot $RT; ((icas = R * 15 / 1000 / S))
        if ((icas >= 2)); then
            skip 1
            proutn 'Mc Coy-  "Sickbay to bridge.  We suffered '; crami $icas 1; prout " casualties"
            prout '   in that last attack."'
            ((casual += icas))
        fi
    fi
    # after the attack, the average distances again
    for ((l = 1; l <= nenhere; l++)); do kavgd[l]=${kdist[l]}; done
    sortkl
}


deadkl() { # deadkl IX IY TYPE IXX IYY (IXX IYY: the enemy may "move" before dying)
    local -i ix=$1 iy=$2 type=$3 i j
    crmena 1 $type 2 $4 $5
    # what kind of enemy, and the updates
    if ((type == IHR)); then
        ((d_newstuf[quadx * 16 + quady] -= 10, irhere--, d_nromkl++, d_nromrem--))   # chalk up a Romulan
    elif ((type == IHT)); then
        ithere=0   # a Tholean
    else # some kind of Klingon
        ((d_galaxy[quadx * 16 + quady] -= 100, klhere--, d_remkl--))
        case $type in
            $IHC)
                comhere=0
                for ((i = 1; i <= d_remcom; i++)); do ((d_cx[i] == quadx && d_cy[i] == quady)) && break; done
                d_cx[i]=${d_cx[d_remcom]} d_cy[i]=${d_cy[d_remcom]}
                d_cx[d_remcom]=0 d_cy[d_remcom]=0
                ((d_remcom--))
                future[FTBEAM]=$FAR
                ((d_remcom != 0)) && { expran $((incom * S / d_remcom)); future[FTBEAM]=$((d_date + R)); }
                ((d_killc++))
                ;;
            $IHK) ((d_killk++)) ;;
            $IHS)
                d_nscrem=0 ishere=0 d_isx=0 d_isy=0 isatb=0 iscate=0
                d_nsckill=1
                future[FSCMOVE]=$FAR future[FSCDBAS]=$FAR
                ;;
        esac
    fi
    prout " destroyed."
    quad[ix * 16 + iy]=$IHDOT
    ((d_remkl == 0)) && return
    ((d_remtime = d_remres / (d_remkl + 4 * d_remcom)))
    ((type == IHT)) && return
    # out of the arrays of the quadrant
    for ((i = 1; i <= nenhere; i++)); do ((kx[i] == ix && ky[i] == iy)) && break; done
    ((nenhere--))
    if ((i <= nenhere)); then
        for ((j = i; j <= nenhere; j++)); do
            kx[j]=${kx[j + 1]} ky[j]=${ky[j + 1]} kpower[j]=${kpower[j + 1]}
            kdist[j]=${kdist[j + 1]} kavgd[j]=${kdist[j + 1]}
        done
    fi
    kx[nenhere + 1]=0 ky[nenhere + 1]=0 kdist[nenhere + 1]=0 kavgd[nenhere + 1]=0 kpower[nenhere + 1]=0
}

targetcheck() { # targetcheck X Y (millionths): 0 and COURSE, or 1 if the target is no good
    local -i x=$1 y=$2 deltx delty
    if ((x < S || x > 10 * S || y < S || y > 10 * S)); then huh; return 1; fi
    ((deltx = (y - secty * S) / 10, delty = (sectx * S - x) / 10))
    if ((deltx == 0 && delty == 0)); then
        skip 1
        prout 'Spock-  "Bridge to sickbay.  Dr. McCoy,'
        prout "  I recommend an immediate review of"
        prout "  the Captain's psychological profile."
        chew
        return 1
    fi
    atan2t $deltx $delty
    COURSE=$((R * 190985932 / 100000000))
    return 0
}

photon() {
    local -ia tx=() ty=() course=()
    local -i key n i osuabor rr
    ididit=0
    if ((damage[DPHOTON])); then prout "Photon tubes damaged."; chew; return; fi
    if ((torps == 0)); then prout "No torpedoes left."; chew; return; fi
    scan; key=$KEY
    while :; do
        if ((key == IHALPHA)); then huh; return
        elif ((key == IHEOL)); then
            crami $torps 1; prout " torpedoes left."
            proutn "Number of torpedoes to fire- "
            scan; key=$KEY
        else
            ((n = (aaitem + S / 2) / S))
            if ((n <= 0)); then chew; return; fi   # abort the command
            if ((n > 3)); then prout "Maximum of 3 torpedoes per burst."
            elif ((n <= torps)); then break; fi
            chew
            key=$IHEOL
        fi
    done
    for ((i = 1; i <= n; i++)); do
        scan; key=$KEY
        ((i == 1 && key == IHEOL)) && break   # we will try prompting
        if ((i == 2 && key == IHEOL)); then
            # all the torpedoes at one target
            while ((i <= n)); do tx[i]=${tx[1]} ty[i]=${ty[1]} course[i]=${course[1]}; ((i++)); done
            break
        fi
        if ((key != IHREAL)); then huh; return; fi
        tx[i]=$aaitem
        scan; key=$KEY
        if ((key != IHREAL)); then huh; return; fi
        ty[i]=$aaitem
        targetcheck ${tx[i]} ${ty[i]} || return
        course[i]=$COURSE
    done
    chew
    if ((i == 1 && key == IHEOL)); then
        # a prompt for each one
        for ((i = 1; i <= n; i++)); do
            proutn "Target sector for torpedo number"; crami $i 2; proutn "- "
            scan; key=$KEY
            if ((key != IHREAL)); then huh; return; fi
            tx[i]=$aaitem
            scan; key=$KEY
            if ((key != IHREAL)); then huh; return; fi
            ty[i]=$aaitem
            chew
            targetcheck ${tx[i]} ${ty[i]} || return
            course[i]=$COURSE
        done
    fi
    ididit=1
    # the n torpedoes, one by one
    osuabor=0
    for ((i = 1; i <= n && !osuabor; i++)); do
        ((condit != IHDOCKED && torps--))
        rnd; rr=$RT; rnd; ((rr = (rr + RT) / 2 - T / 2))
        if ((rr >= 470000000 || rr <= -470000000)); then
            # a misfire!
            rnd; ((rr = (RT + 1200000000) / 1000 * rr / 1000000))
            if ((n > 1)); then prouts "***TORPEDO NUMBER"; crami $i 2; prouts " MISFIRES."
            else prouts "***TORPEDO MISFIRES."; fi
            skip 1
            ((i < n)) && prout "  Remainder of burst aborted."
            osuabor=1
            if rle 200000; then
                prout "***Photon tubes damaged by misfire."
                rnd; tmul $damfac $((T + 2 * RT)); damage[DPHOTON]=$R
                break
            fi
        fi
        ((shldup != 0 || condit == IHDOCKED)) && ((rr = rr * (S + shield / 10000) / S))   # less accurate
        if ((n != 1)); then
            skip 1
            proutn "Track for torpedo number"; crami $i 2; proutn "-   "
        else
            skip 1
            proutn "Torpedo track- "
        fi
        torpedo ${course[i]} $rr $sectx $secty
        ((alldone || d_galaxy[quadx * 16 + quady] == 1000)) && return
    done
    ((d_remkl == 0)) && finish $FWON
}

overheat() { # overheat RPOW
    local -i chekbrn
    if (($1 > 1500 * S)); then
        ((chekbrn = ($1 - 1500 * S) * 38 / 100000))
        if rle $chekbrn; then
            prout 'Weapons officer Sulu-  "Phasers overheated, sir."'
            rnd; tmul $damfac $((T + RT)); fmul $R $((S + chekbrn)); damage[DPHASER]=$R
        fi
    fi
}

checkshctrl() { # checkshctrl RPOW: 0 (true; the C's 1) if the shield control failed
    local -i rpow=$1 hit icas
    skip 1
    if rlt 998000; then prout "Shields lowered."; return 1; fi
    # something bad has happened
    prouts "***RED ALERT!  RED ALERT!"
    skip 2
    fmul $rpow $shield; ((hit = R * S / inshld))
    ((energy -= rpow + hit * 4 / 5, shield -= hit / 5))
    if ((energy <= 0)); then
        prouts 'Sulu-  "Captain! Shield malf***********************"'
        skip 1
        stars
        finish $FPHASER
        return 0
    fi
    prouts 'Sulu-  "Captain! Shield malfunction! Phaser fire contained!"'
    skip 2
    prout 'Lt. Uhura-  "Sir, all decks reporting damage."'
    rnd; tmul $hit $RT; ((icas = R * 12 / 1000 / S))
    skip 1
    fry $((hit * 4 / 5))
    if ((icas)); then
        skip 1
        prout 'McCoy to bridge- "Severe radiation burns, Jim.'
        proutn "  "; crami $icas 1; prout ' casualties so far."'
        ((casual += icas))
    fi
    skip 1
    prout "Phaser energy dispersed by shields."
    prout "Enemy unaffected."
    overheat $rpow
    return 0
}

phasers() {
    local -ia hits=()
    local -i rpow=0 extra powrem over temp kz=0 k=1 i ifast=0 no=0 ipoop=1 msgflag=1 automode=0 key avail
    local -i ii jj ienm irec   # automode: 0 NOTSET, 1 MANUAL, 2 FORCEMAN, 3 AUTOMATIC
    skip 1
    # the SR sensors and the computer
    ((damage[DSRSENS] + damage[DCOMPTR] > 0)) && ipoop=0
    if ((condit == IHDOCKED)); then prout "Phasers can't be fired through base shields."; chew; return; fi
    if ((damage[DPHASER] != 0)); then prout "Phaser control damaged."; chew; return; fi
    if ((shldup)); then
        if ((damage[DSHCTRL])); then prout "High speed shield control damaged."; chew; return; fi
        if ((energy <= 200 * S)); then prout "Insufficient energy to activate high-speed shield control."; chew; return; fi
        prout 'Weapons Officer Sulu-  "High-speed shield control enabled, sir."'
        ifast=1
    fi
    ididit=1
    # (the original code was so convoluted that Almy re-did it all)
    while ((automode == 0)); do
        scan; key=$KEY
        if ((key == IHALPHA)); then
            if isit manual; then
                if ((nenhere == 0)); then
                    prout "There is no enemy present to select."
                    chew
                    key=$IHEOL automode=3
                else
                    automode=1
                    scan; key=$KEY
                fi
            elif isit automatic; then
                if ((!ipoop && nenhere != 0)); then
                    automode=2
                else
                    ((nenhere == 0)) && prout "Energy will be expended into space."
                    automode=3
                    scan; key=$KEY
                fi
            elif isit no; then
                no=1
            else
                huh
                ididit=0
                return
            fi
        elif ((key == IHREAL)); then
            if ((nenhere == 0)); then prout "Energy will be expended into space."; automode=3
            elif ((!ipoop)); then automode=2
            else automode=3; fi
        else # IHEOL
            if ((nenhere == 0)); then prout "Energy will be expended into space."; automode=3
            elif ((!ipoop)); then automode=2
            else proutn "Manual or automatic? "; fi
        fi
    done
    ((avail = ifast ? energy - 200 * S : energy))
    case $automode in
        3) # AUTOMATIC
            if ((key == IHALPHA)) && isit no; then no=1; scan; key=$KEY; fi
            if ((key != IHREAL && nenhere != 0)); then
                proutn "Phasers locked on target. Energy available ="; cramf $avail 1 2
                skip 1
            fi
            while :; do
                while ((key != IHREAL)); do chew; proutn "Units to fire="; scan; key=$KEY; done
                rpow=$aaitem
                if ((rpow >= avail)); then
                    proutn "Energy available= "; cramf $avail 1 2
                    skip 1
                    key=$IHEOL
                fi
                ((rpow >= avail)) || break
            done
            if ((rpow <= 0)); then ididit=0; chew; return; fi   # chicken out
            if scan; ((KEY == IHALPHA)) && isit no; then no=1; fi
            if ((ifast)); then
                ((energy -= 200 * S))   # go and do it!
                checkshctrl $rpow && return
            fi
            chew
            ((energy -= rpow, extra = rpow))
            if ((nenhere)); then
                extra=0 powrem=$rpow
                for ((i = 1; i <= nenhere; i++)); do
                    hits[i]=0
                    ((powrem <= 0)) && continue
                    tpowt 900000000 ${kdist[i]}; hits[i]=$(((${kpower[i]#-} * T + R) / (2 * R)))
                    rnd; tmul ${hits[i]} $((10000000 + RT / 20)); over=$R
                    ((temp = powrem, powrem -= hits[i] + over))
                    ((powrem <= 0 && temp < hits[i] && (hits[i] = temp)))
                    ((powrem <= 0 && (over = 0)))
                    ((extra += over))
                done
                ((powrem > 0 && (extra += powrem)))
                hittem hits
            fi
            if ((extra > 0 && alldone == 0)); then
                if ((ithere)); then
                    proutn "*** Tholian web absorbs "
                    ((nenhere > 0)) && proutn "excess "
                    prout "phaser energy."
                else
                    cramf $extra 0 2
                    prout " expended on empty space."
                fi
            fi
            ;;
        2 | 1) # FORCEMAN, then MANUAL
            if ((automode == 2)); then
                chew
                key=$IHEOL
                if ((damage[DCOMPTR] != 0)); then
                    prout "Battle computer damaged, manual file only."
                else
                    skip 1
                    prouts "---WORKING---"
                    skip 1
                    prout "Short-range-sensors-damaged"
                    prout "Insufficient-data-for-automatic-phaser-fire"
                    prout "Manual-fire-must-be-used"
                    skip 1
                fi
            fi
            rpow=0
            for ((k = 1; k <= nenhere; )); do
                ii=${kx[k]} jj=${ky[k]}
                ienm=${quad[ii * 16 + jj]}
                if ((msgflag)); then
                    proutn "Energy available= "; cramf $((energy - 6000 - (ifast ? 200 * S : 0))) 0 2
                    skip 1
                    msgflag=0 rpow=0
                fi
                if ((damage[DSRSENS] && !((sectx - ii) ** 2 < 4 && (secty - jj) ** 2 < 4) && (ienm == IHC || ienm == IHS))); then
                    cramen $ienm; prout " can't be located without short range scan."
                    chew
                    key=$IHEOL
                    hits[k]=0   # (no overflow: thanks to Alexei Voitenko)
                    ((k++))
                    continue
                fi
                if ((key == IHEOL)); then
                    chew
                    if ((ipoop && k > kz)); then
                        tpowt 900000000 ${kdist[k]}; R=$(((${kpower[k]#-} * T + R) / (2 * R)))
                        rnd; tmul $R $((1010000000 + RT / 20)); irec=$(((R + S) / S))
                        kz=$k
                        proutn "("; crami $irec 1; proutn ")  "
                    fi
                    proutn "units to fire at "; crmena 0 $ienm 2 $ii $jj; proutn "-  "
                    scan; key=$KEY
                fi
                if ((key == IHALPHA)) && isit no; then no=1; scan; key=$KEY; continue; fi
                if ((key == IHALPHA)); then huh; ididit=0; return; fi
                if ((key == IHEOL)); then ((k == 1)) && msgflag=1; continue; fi   # (Almy: "let me say I'm baffled by this")
                if ((aaitem < 0)); then ididit=0; chew; return; fi   # abort
                hits[k]=$aaitem
                ((rpow += aaitem))
                # too much asked: say so, and start over
                if ((rpow >= (ifast ? energy - 200 * S : energy))); then
                    prout "Available energy exceeded -- try again."
                    chew
                    key=$IHEOL k=1 msgflag=1
                    continue
                fi
                scan; key=$KEY   # the next value
                ((k++))
            done
            if ((rpow == 0)); then ididit=0; chew; return; fi   # no energy: abort
            ((key == IHALPHA)) && isit no && no=1
            ((energy -= rpow))
            chew
            if ((ifast)); then
                ((energy -= 200 * S))
                checkshctrl $rpow && return
            fi
            hittem hits
            ididit=1
            ;;
    esac
    # the shields raised again, or a malfunction
    ((alldone)) && return
    if ((ifast)); then
        skip 1
        if ((no == 0)); then
            if rge 990000; then
                prout 'Sulu-  "Sir, the high-speed shield control has malfunctioned . . .'
                prouts "         CLICK   CLICK   POP  . . ."
                prout " No  response, sir!"
                shldup=0
            else
                prout "Shields raised."
            fi
        else
            shldup=0
        fi
    fi
    overheat $rpow
}

hittem() { # hittem HITS (the name of the array of the energies fired at each enemy)
    local -n hits_=$1
    local -i kp kpow wham hit dustfac kpini nenhr2=$nenhere k=1 kk=1 ii jj ienm
    skip 1
    for (( ; k <= nenhr2; k++, kk++)); do
        wham=${hits_[k]:-0}
        ((wham == 0)) && continue
        rnd; dustfac=$((900000000 + RT / 100))   # (billionths)
        tpowt $dustfac ${kdist[kk]}; tmul $wham $R; hit=$R
        kpini=${kpower[kk]}
        ((kp = kpini < 0 ? -kpini : kpini, phasefac * hit / S < kp && (kp = phasefac * hit / S)))
        ((kpower[kk] -= kpower[kk] < 0 ? -kp : kp))
        kpow=${kpower[kk]}
        ii=${kx[kk]} jj=${ky[kk]}
        if ((hit > 5000)); then cramf $hit 0 2; proutn " unit hit on "; else proutn "Very small hit on "; fi
        ienm=${quad[ii * 16 + jj]}
        crmena 0 $ienm 2 $ii $jj
        skip 1
        if ((kpow == 0)); then
            deadkl $ii $jj $ienm $ii $jj
            ((d_remkl == 0)) && finish $FWON
            ((alldone)) && return
            ((kk--))   # no increment
        elif ((kpow > 0)) && rge 900000 && { rnd; tmul $kpini $((400000000 + 2 * RT / 5)); ((kpow <= R)); }; then
            # it has lost its firepower
            proutn '***Mr. Spock-  "Captain, the vessel at'; cramlc 2 $ii $jj
            skip 1
            prout '   has just lost its firepower."'
            kpower[kk]=$((-kpow))
        fi
    done
}

# ---- finish.c ------------------------------------------------------------------------------------------------------
dstrct() { # DESTRUCT: finish with a BANG!
    chew
    if ((damage[DCOMPTR] != 0)); then prout "Computer damaged; cannot execute destruct sequence."; return; fi
    skip 1
    prouts "---WORKING---"; skip 1
    prout "SELF-DESTRUCT-SEQUENCE-ACTIVATED"
    prouts "   10"; skip 1
    prouts "       9"; skip 1
    prouts "          8"; skip 1
    prouts "             7"; skip 1
    prouts "                6"; skip 1
    prout "ENTER-CORRECT-PASSWORD-TO-CONTINUE-"
    prout "SELF-DESTRUCT-SEQUENCE-OTHERWISE-"
    prout "SELF-DESTRUCT-SEQUENCE-WILL-BE-ABORTED"
    scan
    chew
    if [[ $passwd != "$citem" ]]; then
        prouts "PASSWORD-REJECTED;"; skip 1
        prout "CONTINUITY-EFFECTED"
        skip 1
        return
    fi
    prouts "PASSWORD-ACCEPTED"; skip 1
    prouts "                   5"; skip 1
    prouts "                      4"; skip 1
    prouts "                         3"; skip 1
    prouts "                            2"; skip 1
    prouts "                              1"; skip 1
    if rlt 150000; then prouts "GOODBYE-CRUEL-WORLD"; skip 1; fi
    skip 2
    kaboom
}

kaboom() {
    local -i whammo l
    stars
    ((ship == IHE)) && prouts "***"
    prouts "********* Entropy of "; crmshp; prouts " maximized *********"
    skip 1
    stars
    skip 1
    if ((nenhere != 0)); then
        ((whammo = 25 * energy, l = 1))
        while ((l <= nenhere)); do
            tmul ${kpower[l]} ${kdist[l]}
            ((R <= whammo)) && deadkl ${kx[l]} ${ky[l]} ${quad[kx[l] * 16 + ky[l]]} ${kx[l]} ${ky[l]}
            ((l++))
        done
    fi
    finish $FDILITHIUM
}

finish() { # finish HOW
    local -i ifin=$1 igotit=0 badpt goodies baddies
    alldone=1
    skip 3
    fx2s $d_date; printf 'It is stardate %.1f .\n\n' "$STR"
    case $ifin in
        $FWON) # the game is won
            ((d_nromrem != 0)) && printf 'The remaining %d Romulans surrender to Starfleet Command.\n' $d_nromrem
            prout "You have smashed the Klingon invasion fleet and saved"
            prout "the Federation."
            gamewon=1
            if ((alive)); then
                ((badpt = 5 * d_starkl + casual + 10 * d_nplankl + 45 * nhelp + 100 * d_basekl))
                if ((ship == IHF)); then ((badpt += 100)); elif ((ship == 0)); then ((badpt += 200)); fi
                ((badpt < 100 && (badpt = 0)))   # close enough!
                if ((d_date - indate < 5 * S || (d_killk + d_killc + d_nsckill) * S * S / (d_date - indate) >=
                    skill * (skill + 1) * S / 10 + S / 10 + 8 * badpt * S / 1000)); then
                    skip 1
                    prout "In fact, you have done so well that Starfleet Command"
                    case $skill in
                        $SNOVICE) prout 'promotes you one step in rank from "Novice" to "Fair".' ;;
                        $SFAIR) prout 'promotes you one step in rank from "Fair" to "Good".' ;;
                        $SGOOD) prout 'promotes you one step in rank from "Good" to "Expert".' ;;
                        $SEXPERT)
                            prout "promotes you to Commodore Emeritus."
                            skip 1
                            prout "Now that you think you're really good, try playing"
                            prout 'the "Emeritus" game. It will splatter your ego.'
                            ;;
                        $SEMERITUS)
                            skip 1
                            prout "Computer-  ERROR-ERROR-ERROR-ERROR"
                            skip 1
                            prout "  YOUR-SKILL-HAS-EXCEEDED-THE-CAPACITY-OF-THIS-PROGRAM"
                            prout "  THIS-PROGRAM-MUST-SURVIVE"
                            prout "  THIS-PROGRAM-MUST-SURVIVE"
                            prout "  THIS-PROGRAM-MUST-SURVIVE"
                            prout "  THIS-PROGRAM-MUST?- MUST ? - SUR? ? -?  VI"
                            skip 1
                            prout "Now you can retire and write your own Star Trek game!"
                            skip 1
                            ;;
                    esac
                    if ((skill > SGOOD)); then
                        if ((thawed)); then prout "You cannot get a citation, so..."
                        else
                            prout "Do you want your Commodore Emeritus Citation printed?"
                            proutn "(You need a 132 column printer.)"
                            chew
                            ja && igotit=1
                        fi
                    fi
                fi
                # long life only if alive (the original gave it anyway!)
                skip 1
                prout "LIVE LONG AND PROSPER."
            fi
            score 0
            ((igotit != 0)) && plaque
            return
            ;;
        $FDEPLETE) # the Federation's resources are depleted
            prout "Your time has run out and the Federation has been"
            prout "conquered.  Your starship is now Klingon property,"
            prout "and you are put on trial as a war criminal.  On the"
            proutn "basis of your record, you are "
            if ((d_remkl * 3 > inkling)); then
                prout "aquitted."
                skip 1
                prout "LIVE LONG AND PROSPER."
            else
                prout "found guilty and"
                prout "sentenced to death by slow torture."
                alive=0
            fi
            score 0
            return
            ;;
        $FLIFESUP)
            prout "Your life support reserves have run out, and"
            prout "you die of thirst, starvation, and asphyxiation."
            prout "Your starship is a derelict in space."
            ;;
        $FNRG)
            prout "Your energy supply is exhausted."
            skip 1
            prout "Your starship is a derelict in space."
            ;;
        $FBATTLE)
            proutn "The "; crmshp; prout "has been destroyed in battle."   # (sic: no space)
            skip 1
            prout "Dulce et decorum est pro patria mori."
            ;;
        $FNEG3)
            prout "You have made three attempts to cross the negative energy"
            prout "barrier which surrounds the galaxy."
            skip 1
            prout "Your navigation is abominable."
            score 0
            return
            ;;
        $FNOVA)
            prout "Your starship has been destroyed by a nova."
            prout "That was a great shot."
            skip 1
            ;;
        $FSNOVAED)
            proutn "The "; crmshp; prout " has been fried by a supernova."
            prout "...Not even cinders remain..."
            ;;
        $FABANDN)
            prout "You have been captured by the Klingons. If you still"
            prout "had a starbase to be returned to, you would have been"
            prout "repatriated and given another chance. Since you have"
            prout "no starbases, you will be mercilessly tortured to death."
            ;;
        $FDILITHIUM) prout "Your starship is now an expanding cloud of subatomic particles" ;;
        $FMATERIALIZE)
            prout "Starbase was unable to re-materialize your starship."
            prout "Sic transit gloria muntdi"
            ;;
        $FPHASER) proutn "The "; crmshp; prout " has been cremated by its own phasers." ;;
        $FLOST)
            prout "You and your landing party have been"
            prout "converted to energy, dissipating through space."
            ;;
        $FMINING)
            prout "You are left with your landing party on"
            prout "a wild jungle planet inhabited by primitive cannibals."
            skip 1
            prout 'They are very fond of "Captain Kirk" soup.'
            skip 1
            proutn "Without your leadership, the "; crmshp; prout " is destroyed."
            ;;
        $FDPLANET)
            prout "You and your mining party perish."
            skip 1
            prout "That was a great shot."
            skip 1
            ;;
        $FSSC | $FPNOVA)
            ((ifin == FSSC)) && prout "The Galileo is instantly annihilated by the supernova."
            prout "You and your mining party are atomized."
            skip 1
            proutn "Mr. Spock takes command of the "; crmshp; prout " and"
            prout "joins the Romulans, reigning terror on the Federation."
            ;;
        $FSTRACTOR)
            prout "The shuttle craft Galileo is also caught,"
            prout "and breaks up under the strain."
            skip 1
            prout "Your debris is scattered for millions of miles."
            proutn "Without your leadership, the "; crmshp; prout " is destroyed."
            ;;
        $FDRAY)
            prout "The mutants attack and kill Spock."
            prout "Your ship is captured by Klingons, and"
            prout "your crew is put on display in a Klingon zoo."
            ;;
        $FTRIBBLE)
            prout "Tribbles consume all remaining water,"
            prout "food, and oxygen on your ship."
            skip 1
            prout "You die of thirst, starvation, and asphyxiation."
            prout "Your starship is a derelict in space."
            ;;
        $FHOLE)
            prout "Your ship is drawn to the center of the black hole."
            prout "You are crushed into extremely dense matter."
            ;;
    esac
    if ((ship == IHF)); then ship=0; elif ((ship == IHE)); then ship=$IHF; fi
    alive=0
    if ((d_remkl != 0)); then
        ((goodies = d_remres * S / inresor, baddies = (d_remkl + 2 * d_remcom) * S / (inkling + 2 * incom)))
        fdiv $goodies $baddies; goodies=$R   # goodies/baddies
        if rnd; ((goodies >= S + RF / 2)); then
            prout "As a result of your actions, a treaty with the Klingon"
            prout "Empire has been signed. The terms of the treaty are"
            if rnd; ((goodies >= 3 * S + RF)); then
                prout "favorable to the Federation."
                skip 1
                prout "Congratulations!"
            else
                prout "highly unfavorable to the Federation."
            fi
        else
            prout "The Federation will be destroyed."
        fi
    else
        prout "Since you took the last Klingon with you, you are a"
        prout "martyr and a hero. Someday maybe they'll erect a"
        prout "statue in your memory. Rest in peace, and try not"
        prout "to think about pigeons."
        gamewon=1
    fi
    score 0
}

score() { # score INGAME
    local -i timused=$((d_date - indate)) ithperd iwon klship dnromrem=$d_nromrem
    local s
    (($1)) || pause 0
    iskill=$skill
    (((timused == 0 || d_remkl != 0) && timused < 5 * S)) && timused=$((5 * S))
    ((perdate = (d_killc + d_killk + d_nsckill) * S * S / timused, ithperd = (500 * perdate + S / 2) / S))
    iwon=0
    ((gamewon)) && iwon=$((100 * skill))
    if ((ship == IHE)); then klship=0; elif ((ship == IHF)); then klship=1; else klship=2; fi
    ((gamewon == 0 || $1)) && dnromrem=0   # none captured if not won, or if still in the game
    ((iscore = 10 * d_killk + 50 * d_killc + ithperd + iwon - 100 * d_basekl - 100 * klship - 45 * nhelp -
        5 * d_starkl - casual + 20 * d_nromkl + 200 * d_nsckill - 10 * d_nplankl + dnromrem))
    ((alive == 0 && (iscore -= 200)))
    skip 2
    if (($1)); then prout "Your score so far --"; else prout "Your score --"; fi
    if ((d_nromkl)); then
        if ((d_nromkl > 1)); then s="%6d Romulan ships destroyed            %5d\n"; else s="%6d Romulan ship destroyed             %5d\n"; fi
        printf "$s" $d_nromkl $((20 * d_nromkl))
    fi
    if ((dnromrem)); then
        if ((dnromrem > 1)); then s="%6d Romulan ships captured             %5d\n"; else s="%6d Romulan ship captured              %5d\n"; fi
        printf "$s" $dnromrem $dnromrem
    fi
    if ((d_killk)); then
        if ((d_killk > 1)); then s="%6d ordinary Klingon ships destroyed   %5d\n"; else s="%6d ordinary Klingon ship destroyed    %5d\n"; fi
        printf "$s" $d_killk $((10 * d_killk))
    fi
    if ((d_killc)); then
        if ((d_killc > 1)); then s="%6d Klingon Commander ships destroyed  %5d\n"; else s="%6d Klingon Commander ship destroyed   %5d\n"; fi
        printf "$s" $d_killc $((50 * d_killc))
    fi
    ((d_nsckill)) && printf "%6d Super-Commander ship destroyed     %5d\n" $d_nsckill $((200 * d_nsckill))
    if ((ithperd)); then fx2s $perdate; printf "%6.2f Klingons per stardate              %5d\n" "$STR" $ithperd; fi
    if ((d_starkl)); then
        if ((d_starkl > 1)); then s="%6d stars destroyed by your action     %5d\n"; else s="%6d star destroyed by your action      %5d\n"; fi
        printf "$s" $d_starkl $((-5 * d_starkl))
    fi
    if ((d_nplankl)); then
        if ((d_nplankl > 1)); then s="%6d planets destroyed by your action   %5d\n"; else s="%6d planet destroyed by your action    %5d\n"; fi
        printf "$s" $d_nplankl $((-10 * d_nplankl))
    fi
    if ((d_basekl)); then
        if ((d_basekl > 1)); then s="%6d bases destroyed by your action     %5d\n"; else s="%6d base destroyed by your action      %5d\n"; fi
        printf "$s" $d_basekl $((-100 * d_basekl))
    fi
    if ((nhelp)); then
        if ((nhelp > 1)); then s="%6d calls for help from starbase       %5d\n"; else s="%6d call for help from starbase        %5d\n"; fi
        printf "$s" $nhelp $((-45 * nhelp))
    fi
    if ((casual)); then
        if ((casual > 1)); then s="%6d casualties incurred                %5d\n"; else s="%6d casualty incurred                  %5d\n"; fi
        printf "$s" $casual $((-casual))
    fi
    if ((klship)); then
        if ((klship > 1)); then s="%6d ships lost or destroyed            %5d\n"; else s="%6d ship lost or destroyed             %5d\n"; fi
        printf "$s" $klship $((-100 * klship))
    fi
    ((alive == 0)) && prout "Penalty for getting yourself killed        -200"
    if ((gamewon)); then
        skip 1
        proutn "Bonus for winning "
        case $skill in
            $SNOVICE) proutn "Novice game  " ;; $SFAIR) proutn "Fair game    " ;; $SGOOD) proutn "Good game    " ;;
            $SEXPERT) proutn "Expert game  " ;; $SEMERITUS) proutn "Emeritus game" ;;
        esac
        printf "           %5d\n" $iwon
    fi
    skip 2
    printf "TOTAL SCORE                               %5d\n" $iscore
    (($1 && skill < SGOOD)) && printf "REMEMBER--The score doesn't really matter until the mission is accomplished!\n"
}

plaque() {
    local winner f='' nskip t
    skip 2
    while [[ -z $f ]]; do
        printf 'File or device name for your plaque:'
        IFS= read -r winner || the_end
        if : 2> /dev/null > "$winner"; then f=$winner; else printf 'Invalid name.\n'; fi
    done
    printf 'Enter name to go on plaque (up to 30 characters):'
    IFS= read -r winner || the_end
    winner=${winner:0:30}
    ((nskip = 64 - ${#winner} / 2))
    {
        printf '\n\n\n\n'
        # the picture of the Enterprise
        echo "                                                                EEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEE"
        echo "                                      EEE                      E  : :                                         :  E"
        echo "                                    EE   EEE                   E  : :                   NCC-1701              :  E"
        echo "                    EEEEEEEEEEEEEEEE        EEEEEEEEEEEEEEE    E  : :                                         : E"
        echo "                     E                                     E    EEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEE"
        echo "                      EEEEEEEEE               EEEEEEEEEEEEE                 E  E"
        echo "                               EEEEEEE   EEEEE    E          E              E  E"
        echo "                                      EEE           E          E            E  E"
        echo "                                                       E         E          E  E"
        echo "                                                         EEEEEEEEEEEEE      E  E"
        echo "                                                      EEE :           EEEEEEE  EEEEEEEE"
        echo "                                                    :E    :                 EEEE       E"
        echo "                                                   .-E   -:-----                       E"
        echo "                                                    :E    :                            E"
        echo "                                                      EE  :                    EEEEEEEE"
        echo "                                                       EEEEEEEEEEEEEEEEEEEEEEE"
        printf '\n\n\n'
        echo "                                                       U. S. S. ENTERPRISE"
        printf '\n\n\n\n'
        echo "                                  For demonstrating outstanding ability as a starship captain"
        echo
        echo "                                                Starfleet Command bestows to you"
        echo
        printf '%*s%s\n\n' $nskip '' "$winner"
        printf '                                                           the rank of\n\n'
        printf '                                                       "Commodore Emeritus"\n\n'
        printf '                                                          '
        case $iskill in
            $SEXPERT) printf ' Expert level\n\n' ;;
            $SEMERITUS) printf 'Emeritus level\n\n' ;;
            *) printf ' Cheat level\n\n' ;;
        esac
        printf -v t '%(%b %e %Y, %H:%M:%S)T' -1   # the C's ctime(): %.6s %.4s, %.8s
        printf '                                                 This day of %s\n\n' "$t"
        printf '                                                        Your score:  %d\n\n' $iscore
        fx2s $perdate; printf '                                                    Klingons per stardate:  %.2f\n' "$STR"
    } > "$f"
}

# ---- planets.c -----------------------------------------------------------------------------------------------------
classes=('' M N O)
declare -i height=0

consumeTime() { # 0 (true; the C's 1) if the operation failed: the game is over, a supernova, or a new quadrant
    ididit=1
    events   # (all the events may come here; Almy: the avoidance was likely the overlays')
    ((alldone || d_galaxy[quadx * 16 + quady] == 1000 || justin != 0)) && return 0
    return 1
}

preport() { # PLANETS
    local -i iknow=0 i
    skip 1
    chew
    prout 'Spock-  "Planet report follows, Captain."'
    skip 1
    for ((i = 1; i <= inplan; i++)); do
        if ((d_plknown[i])); then
            iknow=1
            cramlc 1 ${d_plx[i]} ${d_ply[i]}
            proutn "   class "; proutn "${classes[d_plclass[i]]}"; proutn "   "
            ((d_plcrys[i] == 0)) && proutn "no "
            prout "dilithium crystals present."
            ((d_plknown[i] == 2)) && prout "    Shuttle Craft Galileo on surface."
        fi
    done
    ((iknow == 0)) && prout "No information available."
}

orbit() {
    skip 1
    chew
    ididit=0
    if ((inorbit != 0)); then prout "Already in standard orbit."; return; fi
    if ((damage[DWARPEN] != 0 && damage[DIMPULS] != 0)); then prout "Both warp and impulse engines damaged."; return; fi
    if ((plnetx == 0 || (sectx - plnetx) ** 2 > 1 || (secty - plnety) ** 2 > 1)); then
        crmshp; prout $' not adjacent to planet.\n'
        return
    fi
    rnd; Time=$((20000 + (3 * RT / 100 + 500) / 1000))
    prout 'Helmsman Sulu-  "Entering standard orbit, Sir."'
    newcnd
    consumeTime && return
    proutn 'Sulu-  "Entered orbit at altitude '
    irnd 7200; height=$((1400 + R)); cramf $((height * S)) 0 2
    prout ' kilometers."'
    inorbit=1
}

sensor() {
    skip 1
    chew
    if ((damage[DSRSENS] != 0)); then prout "Short range sensors damaged."; return; fi
    if ((plnetx == 0)); then prout "No planet in this quadrant."; return; fi
    proutn 'Spock-  "Sensor scan for'; cramlc 1 $quadx $quady; prout "-"
    skip 1
    proutn "         Planet at"; cramlc 2 $plnetx $plnety; proutn " is of class "
    proutn "${classes[d_plclass[iplnet]]}"; prout "."
    ((d_plknown[iplnet] == 2)) && prout "         Sensors show Galileo still on surface."
    proutn "         Readings indicate"
    ((d_plcrys[iplnet] == 0)) && proutn " no"
    prout ' dilithium crystals present."'
    ((d_plknown[iplnet] == 0)) && d_plknown[iplnet]=1
}

beam() { # TRANSPORT
    chew
    skip 1
    if ((damage[DTRANSP] != 0)); then
        prout "Transporter damaged."
        if ((damage[DSHUTTL] == 0 && (d_plknown[iplnet] == 2 || iscraft == 1))); then
            skip 1
            prout 'Spock-  "May I suggest the shuttle craft, Sir?" '
            ja && shuttle
        fi
        return
    fi
    if ((inorbit == 0)); then crmshp; prout " not in standard orbit."; return; fi
    if ((shldup != 0)); then prout "Impossible to transport through shields."; return; fi
    if ((d_plknown[iplnet] == 0)); then
        prout 'Spock-  "Captain, we have no information on this planet'
        prout "  and Starfleet Regulations clearly state that in this situation"
        prout '  you may not go down."'
        return
    fi
    if ((landed == 1)); then
        # from the planet
        if ((d_plknown[iplnet] == 2)); then
            proutn 'Spock-  "Wouldn'"'"'t you rather take the Galileo?" '
            if ja; then chew; return; fi
            prout "Your crew hides the Galileo to prevent capture by aliens."
        fi
        prout "Landing party assembled, ready to beam up."
        skip 1
        prout "Kirk whips out communicator..."
        prouts "BEEP  BEEP  BEEP"
        skip 2
        prout '"Kirk to enterprise-  Lock on coordinates...energize."'
    else
        # to the planet
        if ((d_plcrys[iplnet] == 0)); then
            prout 'Spock-  "Captain, I fail to see the logic in'
            prout "  exploring a planet with no dilithium crystals."
            proutn '  Are you sure this is wise?" '
            if ! ja; then chew; return; fi
        fi
        prout 'Scotty-  "Transporter room ready, Sir."'
        skip 1
        prout "Kirk, and landing party prepare to beam down to planet surface."
        skip 1
        prout 'Kirk-  "Energize."'
    fi
    skip 1
    prouts "WWHOOOIIIIIRRRRREEEE.E.E.  .  .  .  .   .    ."
    skip 2
    if rgt 980000; then
        prouts "BOOOIIIOOOIIOOOOIIIOIING . . ."
        skip 2
        prout 'Scotty-  "Oh my God!  I'"'"'ve lost them."'
        finish $FLOST
        return
    fi
    prouts ".    .   .  .  .  .  .E.E.EEEERRRRRIIIIIOOOHWW"
    skip 2
    prout "Transport complete."
    ((landed = -landed))
    ((landed == 1 && d_plknown[iplnet] == 2)) && prout "The shuttle craft Galileo is here!"
    if ((landed != 1 && imine == 1)); then icrystl=1 cryprob=50000; fi
    imine=0
}

mine() {
    ididit=0
    skip 1
    chew
    if ((landed != 1)); then prout "Mining party not on planet."; return; fi
    if ((d_plcrys[iplnet] == 0)); then prout "No dilithium crystals on this planet."; return; fi
    if ((imine == 1)); then prout "You've already mined enough crystals for this trip."; return; fi
    if ((icrystl == 1 && cryprob == 50000)); then
        proutn "With all those fresh crystals aboard the "; crmshp
        skip 1
        prout "there's no reason to mine more at this time."
        return
    fi
    rnd; Time=$((((100000000 + RT / 5) * d_plclass[iplnet] + 500) / 1000))
    consumeTime && return
    prout "Mining operation complete."
    imine=1
}

usecrystals() { # CRYSTALS
    skip 1
    chew
    if ((icrystl != 1)); then prout "No dilithium crystals available."; return; fi
    if ((energy >= 1000 * S)); then
        prout 'Spock-  "Captain, Starfleet Regulations prohibit such an operation'
        prout "  except when condition Yellow exists."
        return
    fi
    prout 'Spock- "Captain, I must warn you that loading'
    prout "  raw dilithium crystals into the ship's power"
    prout "  system may risk a severe explosion."
    proutn '  Are you sure this is wise?" '
    if ! ja; then chew; return; fi
    skip 1
    prout 'Engineering Officer Scott-  "(GULP) Aye Sir.'
    prout '  Mr. Spock and I will try it."'
    skip 1
    prout 'Spock-  "Crystals in place, Sir.'
    prout '  Ready to activate circuit."'
    skip 1
    prouts 'Scotty-  "Keep your fingers crossed, Sir!"'
    skip 1
    if rle $cryprob; then
        prouts '  "Activating now! - - No good!  It'"'"'s***'
        skip 2
        prouts "***RED ALERT!  RED A*L********************************"
        skip 1
        stars
        prouts "******************   KA-BOOM!!!!   *******************"
        skip 1
        kaboom
        return
    fi
    rnd; tmul $((4500 * S)) $RT; ((energy += 5000 * S + R))
    prouts '  "Activating now! - - '
    prout "The instruments"
    prout "   are going crazy, but I think it's"
    prout '   going to work!!  Congratulations, Sir!"'
    ((cryprob *= 2))
}

shuttle() {
    chew
    skip 1
    ididit=0
    if ((damage[DSHUTTL] != 0)); then
        if ((damage[DSHUTTL] == -S)); then
            if ((inorbit && d_plknown[iplnet] == 2)); then prout "Ye Faerie Queene has no shuttle craft bay to dock it at."
            else prout "Ye Faerie Queene had no shuttle craft."; fi
        elif ((damage[DSHUTTL] > 0)); then prout "The Galileo is damaged."
        else prout "Shuttle craft is now serving Big Mac's."; fi
        return
    fi
    if ((inorbit == 0)); then crmshp; prout " not in standard orbit."; return; fi
    if ((d_plknown[iplnet] != 2 && iscraft != 1)); then prout "Shuttle craft not currently available."; return; fi
    if ((landed == -1 && d_plknown[iplnet] == 2)); then prout "You will have to beam down to retrieve the shuttle craft."; return; fi
    if ((shldup != 0 || condit == IHDOCKED)); then prout "Shuttle craft cannot pass through shields."; return; fi
    if ((d_plknown[iplnet] == 0)); then
        prout 'Spock-  "Captain, we have no information on this planet'
        prout "  and Starfleet Regulations clearly state that in this situation"
        prout '  you may not fly down."'
        return
    fi
    ((Time = 30 * height))   # 3.0e-5*height
    if ((Time >= d_remtime * 4 / 5)); then
        prout 'First Officer Spock-  "Captain, I compute that such'
        prout "  a maneuver would require approximately "
        fdiv $((100 * Time)) $d_remtime; cramf $R 0 4
        prout "% of our"
        prout "remaining time."
        prout 'Are you sure this is wise?" '
        if ! ja; then Time=0; return; fi
    fi
    if ((landed == 1)); then
        # Kirk on the planet
        if ((iscraft == 1)); then
            # the Galileo on the ship!
            if ((damage[DTRANSP] == 0)); then
                proutn 'Spock-  "Would you rather use the transporter?" '
                if ja; then beam; return; fi
                proutn "Shuttle crew"
            else
                proutn "Rescue party"
            fi
            prout " boards Galileo and swoops toward planet surface."
            iscraft=0
            skip 1
            consumeTime && return
            d_plknown[iplnet]=2
            prout "Trip complete."
            return
        else
            # back to the ship
            prout "You and your mining party board the"
            prout "shuttle craft for the trip back to the Enterprise."
            skip 1
            prout "The short hop begins . . ."
            d_plknown[iplnet]=1
            icraft=1
            skip 1
            landed=-1
            consumeTime && return
            iscraft=1 icraft=0
            if ((imine != 0)); then icrystl=1 cryprob=50000; fi
            imine=0
            prout "Trip complete."
            return
        fi
    else
        # Kirk on the ship, and so is the Galileo
        prout "Mining party assembles in the hangar deck,"
        prout 'ready to board the shuttle craft "Galileo".'
        skip 1
        prouts "The hangar doors open; the trip begins."
        skip 1
        icraft=1 iscraft=0
        consumeTime && return
        d_plknown[iplnet]=2
        landed=1 icraft=0
        prout "Trip complete"
        return
    fi
}

deathray() {
    local -i i j
    rnd; local -i r=$RR
    ididit=0
    skip 1
    chew
    if ((ship != IHE)); then prout "Ye Faerie Queene has no death ray."; return; fi
    if ((nenhere == 0)); then prout 'Sulu-  "But Sir, there are no enemies in this quadrant."'; return; fi
    if ((damage[DDRAY] > 0)); then prout "Death Ray is damaged."; return; fi
    prout "Spock-  \"Captain, the 'Experimental Death Ray'"
    prout "  is highly unpredictable.  Considering the alternatives,"
    prout '  are you sure this is wise?" '
    ja || return
    prout 'Spock-  "Acknowledged."'
    skip 1
    ididit=1
    prouts "WHOOEE ... WHOOEE ... WHOOEE ... WHOOEE"
    skip 1
    prout "Crew scrambles in emergency preparation."
    prout "Spock and Scotty ready the death ray and"
    prout "prepare to channel all ship's power to the device."
    skip 1
    prout 'Spock-  "Preparations complete, sir."'
    prout 'Kirk-  "Engage!"'
    skip 1
    prouts "WHIRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRR"
    skip 1
    if ((r * S > 300000 * 2147483648)); then
        prouts 'Sulu- "Captain!  It'"'"'s working!"'
        skip 2
        while ((nenhere > 0)); do deadkl ${kx[1]} ${ky[1]} ${quad[kx[1] * 16 + ky[1]]} ${kx[1]} ${ky[1]}; done
        prout 'Ensign Chekov-  "Congratulations, Captain!"'
        ((d_remkl == 0)) && finish $FWON
        prout "Spock-  \"Captain, I believe the \`Experimental Death Ray'"
        if rle 50000; then prout '   is still operational."'
        else prout '   has been rendered dysfunctional."'; damage[DDRAY]=39950000; fi
        return
    fi
    rnd; r=$RR   # the way it fails
    if ((r * S <= 300000 * 2147483648)); then
        prouts 'Sulu- "Captain!  It'"'"'s working!"'
        skip 1
        prouts "***RED ALERT!  RED ALERT!"
        skip 1
        prout "***MATTER-ANTIMATTER IMPLOSION IMMINENT!"
        skip 1
        prouts "***RED ALERT!  RED A*L********************************"
        skip 1
        stars
        prouts "******************   KA-BOOM!!!!   *******************"
        skip 1
        kaboom
        return
    fi
    if ((r * S <= 550000 * 2147483648)); then
        prouts 'Sulu- "Captain!  Yagabandaghangrapl, brachriigringlanbla!"'
        skip 1
        prout 'Lt. Uhura-  "Graaeek!  Graaeek!"'
        skip 1
        prout 'Spock-  "Fascinating!  . . . All humans aboard'
        prout "  have apparently been transformed into strange mutations."
        prout "  Vulcans do not seem to be affected."
        skip 1
        prout 'Kirk-  "Raauch!  Raauch!"'
        finish $FDRAY
        return
    fi
    if ((r * S <= 750000 * 2147483648)); then
        prouts 'Sulu- "Captain!  It'"'"'s   --WHAT?!?!"'
        skip 2
        proutn 'Spock-  "I believe the word is'
        prouts " *ASTONISHING*"
        prout " Mr. Sulu."
        for ((i = 1; i <= 10; i++)); do for ((j = 1; j <= 10; j++)); do
            ((quad[i * 16 + j] == IHDOT)) && quad[i * 16 + j]=$IHQUEST
        done; done
        prout "  Captain, our quadrant is now infested with"
        prouts " - - - - - -  *THINGS*."
        skip 1
        prout '  I have no logical explanation."'
        return
    fi
    prouts 'Sulu- "Captain!  The Death Ray is creating tribbles!"'
    skip 1
    prout 'Scotty-  "There are so many tribbles down here'
    prout "  in Engineering, we can't move for 'em, Captain.\""
    finish $FTRIBBLE
}

# ---- reports.c -----------------------------------------------------------------------------------------------------
attakreport() {
    if ((future[FCDBAS] < FAR)); then
        proutn "Starbase in "; cramlc 1 $batx $baty; prout " is currently under attack."
        proutn "It can hold out until Stardate "; cramf ${future[FCDBAS]} 0 1; prout "."
    fi
    if ((isatb == 1)); then
        proutn "Starbase in "; cramlc 1 $d_isx $d_isy; prout " is under Super-commander attack."
        proutn "It can hold out until Stardate "; cramf ${future[FSCDBAS]} 0 1; prout "."
    fi
}

report() { # REPORT (report 1: after thawing a game)
    local s1='' s2 s3 i
    local -i ai
    chew
    ((thawed)) && s1='thawed '
    case $length in 1) s2=short ;; 2) s2=medium ;; 4) s2=long ;; *) s2='unknown length' ;; esac
    case $skill in
        $SNOVICE) s3=novice ;; $SFAIR) s3=fair ;; $SGOOD) s3=good ;; $SEXPERT) s3=expert ;; $SEMERITUS) s3=emeritus ;;
        *) s3=skilled ;;
    esac
    if ((alldone)); then i=were; else i='are now'; fi
    printf '\nYou %s playing a %s%s %s game.\n' "$i" "$s1" "$s2" "$s3"
    ((skill > SGOOD && thawed && !alldone)) && prout "No plaque is allowed."
    ((tourn)) && printf 'This is tournament game %d.\n' $tourn
    (($1)) && printf 'Your secret password is "%s"\n' "$passwd"
    printf '%d of %d Klingon ships have been destroyed' $((d_killk + d_killc + d_nsckill)) $inkling
    if ((d_killc)); then
        if ((d_killc == 1)); then i=''; else i=s; fi
        printf ', including %d Commander%s.\n' $d_killc "$i"
    elif ((d_killk + d_nsckill > 0)); then prout ", but no Commanders."
    else prout "."; fi
    if ((skill > SFAIR)); then
        if ((d_nscrem)); then i='not '; else i=''; fi
        printf 'The Super Commander has %sbeen destroyed.\n' "$i"
    fi
    if ((d_rembase != inbase)); then
        proutn "There "
        if ((inbase - d_rembase == 1)); then proutn "has been 1 base"
        else proutn "have been "; crami $((inbase - d_rembase)) 1; proutn " bases"; fi
        proutn " destroyed, "; crami $d_rembase 1; prout " remaining."
    else
        printf 'There are %d bases.\n' $inbase
    fi
    if REPORTS || ((iseenit)); then
        # not reported if not seen and the radio is dead and not at a base!
        attakreport
        iseenit=1
    fi
    if ((casual)); then
        if ((casual == 1)); then i=y; else i=ies; fi
        printf '%d casualt%s suffered so far.\n' $casual "$i"
    fi
    if ((nhelp)); then
        if ((nhelp == 1)); then i=''; else i=s; fi
        printf 'There were %d call%s for help.\n' $nhelp "$i"
    fi
    if ((ship == IHE)); then
        proutn "You have "
        if ((nprobes)); then crami $nprobes 1; else proutn no; fi
        proutn " deep space probe"
        ((nprobes != 1)) && proutn s
        prout "."
    fi
    if REPORTS && ((future[FDSPROB] != FAR)); then
        if ((isarmed)); then proutn "An armed deep space probe is in"; else proutn "A deep space probe is in"; fi
        cramlc 1 $probecx $probecy
        prout "."
    fi
    if ((icrystl)); then
        if ((cryprob <= 50000)); then
            prout "Dilithium crystals aboard ship...not yet used."
        else
            i=0 ai=50000
            while ((cryprob > ai)); do ((ai *= 2, i++)); done
            if ((i == 1)); then s1=''; else s1=s; fi
            printf 'Dilithium crystals have been used %d time%s.\n' $i "$s1"
        fi
    fi
    skip 1
}

lrscan() {
    local -i x y
    chew
    if ((damage[DLRSENS] != 0)); then
        # the base's sensors, if docked
        if ((condit != IHDOCKED)); then prout "LONG-RANGE SENSORS DAMAGED."; return; fi
        skip 1
        proutn "Starbase's long-range scan for"
    else
        skip 1
        proutn "Long-range scan for"
    fi
    cramlc 1 $quadx $quady
    skip 1
    for ((x = quadx - 1; x <= quadx + 1; x++)); do
        for ((y = quady - 1; y <= quady + 1; y++)); do
            if ((x == 0 || x > 8 || y == 0 || y > 8)); then
                printf '   -1'
            else
                printf '%5d' ${d_galaxy[x * 16 + y]}
                # if the radio works, mark the star chart to show what is there; else with the value of now
                starch[x * 16 + y]=$((damage[DRADIO] > 0 ? d_galaxy[x * 16 + y] + 1000 : 1))
            fi
        done
        printf '\n'
    done
}

dreprt() { # DAMAGES
    local -i jdam=0 i
    chew
    for ((i = 1; i <= ndevice; i++)); do
        if ((damage[i] > 0)); then
            if ((!jdam)); then
                skip 1
                prout "DEVICE            -REPAIR TIMES-"
                prout "                IN FLIGHT   DOCKED"
                jdam=1
            fi
            printf '  %16s ' "${device[i]}"
            cramf $((damage[i] + 50000)) 8 2
            proutn "  "
            fmul $docfac ${damage[i]}; cramf $((R + 5000)) 8 2
            skip 1
        fi
    done
    ((!jdam)) && prout "All devices functional."
}

chart() { # chart NN (NN 1: under a short-range scan)
    local -i nn=$1 i j
    chew
    skip 1
    if ((stdamtim != FAR && stdamtim != d_date && condit == IHDOCKED)); then
        prout 'Spock-  "I revised the Star Chart from the'
        prout '  starbase'"'"'s records."'
        skip 1
    fi
    ((nn == 0)) && prout "STAR CHART FOR THE KNOWN GALAXY"
    if ((stdamtim != FAR)); then
        if ((condit == IHDOCKED)); then
            # docked: the chart from the base's information (these values won't update!)
            stdamtim=$d_date
            for ((i = 1; i <= 8; i++)); do for ((j = 1; j <= 8; j++)); do
                ((starch[i * 16 + j] == 1)) && starch[i * 16 + j]=$((d_galaxy[i * 16 + j] + 1000))
            done; done
        else
            proutn "(Last surveillance update "; cramf $((d_date - stdamtim)) 0 1; prout " stardates ago.)"
        fi
    fi
    ((nn == 0)) && skip 1
    prout "      1    2    3    4    5    6    7    8"
    prout "    ----------------------------------------"
    ((nn == 0)) && prout "  -"
    for ((i = 1; i <= 8; i++)); do
        printf '%d -' $i
        for ((j = 1; j <= 8; j++)); do
            if ((starch[i * 16 + j] < 0)); then printf '  .1.'          # only the base is known
            elif ((starch[i * 16 + j] == 0)); then printf '  ...'       # unknown
            elif ((starch[i * 16 + j] > 999)); then printf '%5d' $((starch[i * 16 + j] - 1000))   # remembered
            else printf '%5d' ${d_galaxy[i * 16 + j]}; fi               # what is there (the value 1)
        done
        prout "  -"
    done
    if ((nn == 0)); then
        skip 1
        crmshp; proutn " is currently in"; cramlc 1 $quadx $quady
        skip 1
    fi
}

srscan() { # srscan 1 (SRSCAN), 2 (REQUEST), 3 (STATUS)
    local -a requests=('' da co po ls wa en to sh kl ti)
    local cp line
    local -i leftside=1 rightside=1 i j jj k=0 nn=0 goodScan=1 n
    case $1 in
        1) # SRSCAN
            if ((damage[DSRSENS] != 0)); then
                # the base's sensors, if docked
                if ((condit != IHDOCKED)); then prout "SHORT-RANGE SENSORS DAMAGED"; goodScan=0
                else prout "[Using starbase's sensors]"; fi
            fi
            ((goodScan)) && starch[quadx * 16 + quady]=$((damage[DRADIO] > 0 ? d_galaxy[quadx * 16 + quady] + 1000 : 1))
            scan
            isit chart && nn=1
            isit no && rightside=0
            chew
            prout $'\n    1 2 3 4 5 6 7 8 9 10'
            ;;
        2 | 3)
            if (($1 == 2)); then # REQUEST
                while scan; ((KEY == IHEOL)); do printf 'Information desired? '; done
                chew
                ((n = ${#citem} < 2 ? ${#citem} : 2))
                for ((k = 1; k <= 10; k++)); do [[ ${citem:0:n} == "${requests[k]:0:n}" ]] && break; done
                if ((k > 10)); then
                    prout $'UNRECOGNIZED REQUEST. Legal requests are:\n  date, condition, position, lsupport, warpfactor,\n  energy, torpedoes, shields, klingons, time.'
                    return
                fi
            fi
            # STATUS (and REQUEST)
            chew
            leftside=0
            skip 1
            ;;
    esac
    for ((i = 1; i <= 10; i++)); do
        ((jj = k != 0 ? k : i))
        if ((leftside)); then
            line=''
            printf -v line '%2d  ' $i
            for ((j = 1; j <= 10; j++)); do
                if ((goodScan || ((i - sectx) ** 2 <= 1 && (j - secty) ** 2 <= 1))); then line+="${CH[quad[i * 16 + j]]} "
                else line+="- "; fi
            done
            printf '%s' "$line"
        fi
        if ((rightside)); then
            case $jj in
                1) fx2s $d_date; printf ' Stardate      %.1f' "$STR" ;;
                2)
                    ((condit != IHDOCKED)) && newcnd
                    case $condit in $IHRED) cp=RED ;; $IHGREEN) cp=GREEN ;; $IHYELLOW) cp=YELLOW ;; $IHDOCKED) cp=DOCKED ;; esac
                    printf ' Condition     %s' "$cp"
                    ;;
                3) printf ' Position     '; cramlc 0 $quadx $quady; printf ','; cramlc 0 $sectx $secty ;;
                4)
                    printf ' Life Support  '
                    if ((damage[DLIFSUP] != 0)); then
                        if ((condit == IHDOCKED)); then printf 'DAMAGED, supported by starbase'
                        else fx2s $lsupres; printf 'DAMAGED, reserves=%4.2f' "$STR"; fi
                    else
                        printf ACTIVE
                    fi
                    ;;
                5) fx2s $warpfac; printf ' Warp Factor   %.1f' "$STR" ;;
                6) fx2s $energy; printf ' Energy        %.2f' "$STR" ;;
                7) printf ' Torpedoes     %d' $torps ;;
                8)
                    printf ' Shields       '
                    if ((damage[DSHIELD] != 0)); then printf 'DAMAGED,'; elif ((shldup)); then printf 'UP,'; else printf 'DOWN,'; fi
                    fx2s $shield; printf ' %d%% %.1f units' $(((100 * shield * S / inshld + S / 2) / S)) "$STR"
                    ;;
                9) printf ' Klingons Left %d' $d_remkl ;;
                10) fx2s $d_remtime; printf ' Time Left     %.2f' "$STR" ;;
            esac
        fi
        skip 1
        ((k != 0)) && return
    done
    ((nn)) && chart 1
}

eta() { # COMPUTER
    local -i ix1 ix2 iy1 iy2 prompt=0 wfl ttime twarp tpower v
    if ((damage[DCOMPTR] != 0)); then prout "COMPUTER DAMAGED, USE A POCKET CALCULATOR."; skip 1; return; fi
    if scan; ((KEY != IHREAL)); then
        prompt=1
        chew
        proutn "Destination quadrant and/or sector? "
        if scan; ((KEY != IHREAL)); then huh; return; fi
    fi
    ((iy1 = (aaitem + S / 2) / S))
    if scan; ((KEY != IHREAL)); then huh; return; fi
    ((ix1 = (aaitem + S / 2) / S))
    if scan; ((KEY == IHREAL)); then
        ((iy2 = (aaitem + S / 2) / S))
        if scan; ((KEY != IHREAL)); then huh; return; fi
        ((ix2 = (aaitem + S / 2) / S))
    else # the same quadrant
        ix2=$ix1 iy2=$iy1 ix1=$quady iy1=$quadx   # (Almy: "ya got me why x and y are reversed!")
    fi
    if ((ix1 > 8 || ix1 < 1 || iy1 > 8 || iy1 < 1 || ix2 > 10 || ix2 < 1 || iy2 > 10 || iy2 < 1)); then huh; return; fi
    hypt $(((iy1 - quadx) * S + (iy2 - sectx) * S / 10)) $(((ix1 - quady) * S + (ix2 - secty) * S / 10)); distt=$R dist=$(((R + 500) / 1000))
    wfl=0
    ((prompt)) && prout "Answer \"no\" if you don't know the value:"
    while :; do
        chew
        proutn "Time or arrival date? "
        if scan; ((KEY == IHREAL)); then
            ttime=$aaitem
            ((ttime > d_date && (ttime -= d_date)))   # a stardate, really
            if ((ttime > 0)); then fdiv $((10 * dist)) $ttime; fsqrt $R; ((twarp = ((R * 10 / S) + 1) * S / 10)); fi
            if ((ttime <= 0 || twarp > 10 * S)); then
                prout "We'll never make it, sir."
                chew
                return
            fi
            ((twarp < S && (twarp = S)))
            break
        fi
        chew
        proutn "Warp factor? "
        if scan; ((KEY == IHREAL)); then
            wfl=1
            twarp=$aaitem
            if ((twarp < S || twarp > 10 * S)); then huh; return; fi
            break
        fi
        prout "Captain, certainly you can give me one of these."
    done
    while :; do
        chew
        fmul $twarp $twarp; ttime=$(((10 * distt * S / R + 500) / 1000))
        ((v = distt / S * twarp + distt % S * twarp / S, v = v / S * twarp + v % S * twarp / S,
          v = v / S * twarp + v % S * twarp / S, tpower = (v * (shldup + 1) + 500) / 1000))
        if ((tpower >= energy)); then # (Ethan Staffin's suggestion: say how much is needed)
            prout "Insufficient energy, sir: we would need "
            cramf $tpower 1 1
            proutn " units."
            if ((shldup == 0 || tpower > energy * 2)); then
                ((!wfl)) && return
                proutn "New warp factor to try? "
                if scan; ((KEY == IHREAL)); then
                    wfl=1
                    twarp=$aaitem
                    if ((twarp < S || twarp > 10 * S)); then huh; return; fi
                    continue
                else
                    chew
                    skip 1
                    return
                fi
            fi
            prout "But if you lower your shields,"
            proutn "remaining"
            ((tpower /= 2))
        else
            proutn "Remaining"
        fi
        proutn " energy will be "; cramf $((energy - tpower)) 1 1; prout "."
        if ((wfl)); then
            proutn "And we will arrive at stardate "; cramf $((d_date + ttime)) 1 1; prout "."
        elif ((twarp == S)); then
            prout "Any warp speed is adequate."
        else
            proutn "Minimum warp needed is "; cramf $twarp 1 2
            skip 1
            proutn "and we will arrive at stardate "; cramf $((d_date + ttime)) 1 2; prout "."
        fi
        ((d_remtime < ttime)) && prout "Unfortunately, the Federation will be destroyed by then."
        ((twarp > 6 * S)) && prout "You'll be taking risks at that speed, Captain"
        if (((isatb == 1 && d_isy == ix1 && d_isx == iy1 && future[FSCDBAS] < ttime + d_date) ||
            (future[FCDBAS] < ttime + d_date && baty == ix1 && batx == iy1))); then
            prout "The starbase there will be destroyed by then."
        fi
        proutn "New warp factor to try? "
        if scan; ((KEY == IHREAL)); then
            wfl=1
            twarp=$aaitem
            if ((twarp < S || twarp > 10 * S)); then huh; return; fi
        else
            chew
            skip 1
            return
        fi
    done
}

# ---- the tests' entries, then the game ----------------------------------------------------------------------------
sst_test() {
    local op a b c
    case $TESTMODE in
        math) # lines "op args": the results, for sst/tools/almy/logic.py to check against Python's math
            while read -r op a b c; do
                case $op in
                    sqrt) fsqrt $a; echo $R ;;
                    tsqrt) tsqrt $a; echo $R ;;
                    trig) trig $a; echo $SIN $COS ;;
                    atan2) atan2t $a $b; echo $R ;;
                    ln) lnt $a; echo $R ;;
                    exp) expt $a; echo $R ;;
                    pow) fpow $a $b; echo $R ;;
                    hyp) hyp $a $b; echo $R ;;
                    fmt) cramf $a $b $c; echo ;;
                    scan) LINE=$a LP=0; scan; echo "$KEY $aaitem $citem" ;;
                esac
            done
            ;;
        rand) # "SEED N": glibc's rand(), N times
            read -r a b
            srand $a
            for ((c = 0; c < b; c++)); do rand_; echo $RR; done
            ;;
        game | setup) QUICK=1; clear_state; main "$@" ;;
        eval) # each line a command of bash, in a fresh game's state (sst/tools/almy/logic.py)
            clear_state
            while IFS= read -r a; do eval "$a"; echo; echo "@@"; done
            ;;
    esac
    exit 0
}

trap 'printf "\n"; exit 0' INT
((TESTRUN)) && sst_test "$@"
clear_state
main "$@"
