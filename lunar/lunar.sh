#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev

# LUNAR: Jim Storer's lunar landing game of 1969, in FOCAL for the PDP-8, ported to bash
#
# The capsule is 120 miles up, falling at 3600 miles an hour; every 10 seconds of its descent the computer
# types where it is and asks for the fuel rate K: 0, or 8 to 200 pounds a second, burnt for the next 10
# seconds. Land it with the 16000 pounds of fuel there are. The game is the program of 1969 line by line, and
# its arithmetic is FOCAL's own: the floating point of FOCAL, 1969 (three 12-bit words) to the bit - its
# rounding, its truncations, its square root, its way of reading and typing numbers - so every game types what
# the PDP-8 typed for the same answers (lunar/tools: checked against FOCAL itself, run in an emulated PDP-8).
#
# Added: above the teletype's lines, a picture of the descent in braille dots - the altitude (in a logarithmic
# scale, so the last hundred feet show) against the time, the capsule and its flame (-t: the teletype alone).
#
# At FOCAL's "*" after a game, G runs it again; anything else ends.

set -u
export LC_ALL=C

usage() {
    echo "usage: $0 [-t] [-s] [-h]"
    echo "  -t   the teletype alone: no picture of the descent"
    echo "  -s   at the speed of a Teletype Model 33: ten characters a second"
    echo "answer K=: with a number and Enter (0, or 8 to 200); at the end, YES or NO; at *, G plays again"
    exit 0
}

declare -i PIC=1 SLOW=0 TEST=0
TESTMODE=''
while getopts ":tsT:h" opt; do
    case $opt in
        t) PIC=0 ;;
        s) SLOW=1 ;;
        T) TESTMODE=$OPTARG TEST=1 PIC=0 ;;     # for lunar/tools: fp (the arithmetic), game (a game from stdin)
        *) usage ;;
    esac
done

# ---- FOCAL's floating point (lunar/tools/focalfp.py is the same in Python, checked against FOCAL) ------------
# A number is packed in an integer: the exponent (12 bits) above the 24-bit two's complement mantissa, its
# binary point after the sign. The floating accumulator: Fe, and Fm - the mantissa and OVER2, 36 bits, H:L:O.
# The operand: Fe1, Fm1. Each operation is FLOAT.ZZM's, step by step; see focalfp.py for what they do.
declare -i M12=4095 M24=16777215 M36=68719476735 B35=34359738368 B34=17179869184
declare -i Fe=0 Fm=0 Fe1=0 Fm1=0 Fsg=0 Fac=0 FR=0 X=0
declare -i TEN=$(((4 << 24) | (1280 << 12))) PTEN=$(((4093 << 24) | (1638 << 12) | 1639))
FERR=''

fp_dnorm() {
    ((Fsg = Fm >> 24, (Fsg & 2048) && (Fm = -Fm & M36)))
    (((Fm >> 24) == 2048 && (Fm = (Fm >> 1) | B35, Fe = (Fe + 1) & M12)))
    if ((Fm == 0)); then Fe=0; return; fi
    while ((!(Fm & B34))); do ((Fm = (Fm << 1) & M36, Fe = (Fe - 1) & M12)); done
    (((Fsg & 2048) && (Fm = -Fm & M36)))
    (((Fm >> 24) == 2048 && (Fm = (Fm >> 1) | B35, Fe = (Fe + 1) & M12)))
}

fp_align() {    # 0: aligned, add them; 1: the result is already in the accumulator
    local -i d a
    if (((Fm >> 12) == 0)); then ((Fe = Fe1, Fm = Fm1)); return 1; fi
    ((Fm1 == 0)) && return 1
    ((d = (Fe - Fe1) & M12))
    ((d == 0)) && return 0
    ((a = (d & 2048) ? d : (-d & M12)))
    if (((a + 23) & 2048)); then                    # more than 23 apart: the larger
        ((d = (d & 2048) ? d - 4096 : d))
        if ((Fe1 & 2048)); then
            ((!(Fe & 2048) || d > 0)) && return 1
        elif ((!(Fe & 2048) && d > 0)); then
            return 1
        fi
        ((Fe = Fe1, Fm = Fm1))
        return 1
    fi
    if ((d & 2048)); then
        ((a = 4096 - d, Fm = (((Fm ^ B35) - B35) >> a) & M36, Fe = (Fe + a) & M12))
    else
        ((Fe1 = (Fe1 - 1 + d) & M12, Fm1 = (((Fm1 ^ B35) - B35) >> d) & M36))
    fi
    return 0
}

fp_fadd() {
    fp_align || return 0
    ((Fm = (Fm >> 1) | (Fm & B35), Fe = (Fe + 1) & M12,
        Fm1 = (Fm1 >> 1) | (Fm1 & B35), Fe1 = (Fe1 + 1) & M12, Fm = (Fm + Fm1) & M36))
    fp_dnorm
}

fp_sign() {     # SIGN: the exponent updated by $1, the sign of the result in Fsg; 1: the result is zero
    local -i h
    ((Fe = (Fe + $1) & M12, h = Fm >> 24, Fac = Fm1 >> 24, Fsg = (((h & 2048) + Fac) & 2048) ? 0 : M12))
    if ((h == 0)); then ((Fe = Fm = 0)); return 1; fi
    (((h & 2048) && (Fm = -Fm & M36)))
    if ((Fac == 0)); then ((Fe = Fm = 0)); return 1; fi
    return 0
}

fp_muldiv() {   # 1: OVER2 was 7777 and ISZ skipped the return (never, after a multiplication)
    ((Fsg = (Fsg + 1) & M12, Fsg && (Fm = -Fm & M36)))
    fp_dnorm
    ((Fm = (Fm & ~M12) | ((Fm + 1) & M12)))
    ((Fm & M12))
}

fp_dubdiv() {
    local -i q=0 d=$((Fm1 >> 12)) i s c
    for ((i = 0; i < 23; i++)); do
        ((i && (Fm = (Fm << 1) & M36), s = (Fm >> 12) + d, c = s >> 24,
            c && (Fm = ((s & M24) << 12) | (Fm & M12)), q = ((q << 1) | c) & M24))
    done
    ((Fm = (q << 12) | (Fm & M12)))
}

fp_fldv() {
    while :; do
        if (((Fm1 >> 24) == 0)); then fp_err 28.73; return 1; fi
        fp_sign $(((1 - Fe1) & M12)) || return 0
        ((!(Fac & 2048) && (Fm1 = -Fm1 & M36)))
        fp_dubdiv
        fp_muldiv && return 0
    done
}

fp_dmult() {    # 1: it ran on into the divide, which ended the operation
    fp_sign $(((Fe1 + 1) & M12)) || return 0
    (((Fac & 2048) && (Fm1 = -Fm1 & M36)))
    ((Fm = (((Fm >> 12) * (Fm1 >> 12)) >> 12) & M36))
    if ! fp_muldiv; then fp_fldv; return 1; fi
    ((Fm &= ~M12))
    return 0
}

fp_fix() {      # FIX: the accumulator an integer at exponent 23, LORD in Fac
    ((Fsg = Fm >> 24, (Fsg & 2048) && (Fm = -Fm & M36)))
    if (((Fe & 2048) || Fe == 0)); then
        ((Fe = Fm = 0))
    else
        ((Fm1 = (Fm1 & ~M12) | 1, Fe1 = 23))
        fp_align
        ((((Fm + 1) & M12) == 0 && (Fm = (((Fm >> 12) + 1) & M24) << 12), Fm &= ~M12))
    fi
    (((Fsg & 2048) && (Fm = -Fm & M36), Fac = (Fm >> 12) & M12))
}

fp_fpow() {
    if (((Fm >> 24) == 0)); then ((Fe = Fm = 0)); return 0; fi
    local -i base=$(((Fe << 24) | (Fm >> 12))) n i
    ((Fe = Fe1, Fm = Fm1))
    fp_fix
    n=Fac
    if (((n & 2048) || (Fm >> 24))); then fp_err 26.99; return 1; fi
    ((Fm1 &= ~M12, Fe = 1, Fm = 1024 << 24))
    for ((i = 0; i < n; i++)); do
        ((Fe1 = base >> 24, Fm1 = (base & M24) << 12))
        fp_dmult || return 0
    done
}

fp_op() {       # one pseudo-operation: $1 g (get) + - * / ^, $2 the operand
    ((Fm &= ~M12))
    if [[ $1 == g ]]; then ((Fe = $2 >> 24, Fm = ($2 & M24) << 12)); return; fi
    ((Fe1 = $2 >> 24, Fm1 = ($2 & M24) << 12))
    case $1 in
        +) fp_fadd ;;
        -) ((Fm1 = -Fm1 & M36)); fp_fadd ;;
        '*') fp_dmult ;;
        /) fp_fldv ;;
        ^) fp_fpow ;;
    esac
    ((Fm &= ~M12))
}

fp() {          # FR = $1 $2 $3, one of FOCAL's operations (FINT FGET op FPUT FEXT)
    fp_op g "$1"
    fp_op "$2" "$3"
    ((FR = (Fe << 24) | (Fm >> 12)))
}

fp_fnor() {
    ((Fm &= ~M12))
    fp_dnorm
    ((FR = (Fe << 24) | (Fm >> 12)))
}

fp_itr() {      # FR = FITR($1)
    ((Fe = $1 >> 24, Fm = ($1 & M24) << 12))
    fp_fix
    fp_fnor
}

fp_sqt() {      # FR = FSQT($1): Newton's method, until two guesses are within a bit
    local -i v=$1 it i d
    ((Fe = v >> 24, Fm = (v & M24) << 12))
    if ((Fm >> 35)); then fp_err 30.05; return 1; fi
    ((it = ((((Fe >> 1) | (Fe & 2048)) + (Fe & 1)) & M12) << 24 | 1549 << 12))
    if (((Fm >> 12) == 0)); then
        Fe=0
    else
        for ((i = 0; i < 100; i++)); do
            fp_op g $v
            fp_op / $it
            fp_op + $it
            ((Fm &= ~M12, Fe = (Fe - 1) & M12))
            if ((Fe == it >> 24 && (Fm >> 24) == ((it >> 12) & M12))); then
                ((d = ((it & M12) - ((Fm >> 12) & M12)) & M12, !(d & 2048) && (d = -d & M12)))
                ((((d + 1) & 2048) == 0)) && break
            fi
            ((it = (Fe << 24) | (Fm >> 12)))
        done
    fi
    fp_fnor
}

# fp_num TEXT: FR, the number at the start of TEXT as FOCAL reads it (FLINTP): digits - and the letters A-Z but E,
# as 1 to 26 - into a 36-bit integer, normalized, times .1 or 10 once a place (each a FMUL). Spaces before it, a
# sign, a point, E and an exponent.
fp_num() {
    local s=$1 c=''
    local -i i=0 n=${#1} t3=0 dg=0 m=0 sg=0 v
    _c() { if ((i < n)); then c=${s:i:1}; else c=$'\r'; fi; ((i++)); }
    _decon() {
        local -i d
        while [[ $c != E && $c != . ]]; do
            case $c in
                [0-9]) d=$c ;;
                [A-Z]) printf -v d '%d' "'$c"; ((d &= 63)) ;;
                *) break ;;
            esac
            ((d = m * 10 + d, m = d & M36, dg++))
            if ((d >> 36)); then fp_err 23.36; return 1; fi
            _c
        done
    }
    _deconv() {
        ((m = 0, dg = 0, sg = 0))
        if [[ $c == + ]]; then _c; elif [[ $c == - ]]; then sg=M12; _c; fi
        while [[ $c == ' ' ]]; do _c; done
        _decon
    }
    _c
    while [[ $c == ' ' ]]; do _c; done
    _deconv || return 1
    if [[ $c == . ]]; then
        _c
        dg=0
        _decon || return 1
        ((t3 = -dg))
    fi
    ((Fe = 35, Fm = m, (sg & 2048) && (Fm = -Fm & M36)))
    fp_dnorm
    ((v = (Fe << 24) | (Fm >> 12)))
    if [[ $c == E ]]; then
        _c
        _deconv || return 1
        (((sg & 2048) && (m = -m & M36), v = ((m & M12) + t3) & M12, t3 = (v & 2048) ? v - 4096 : v))
        ((v = (Fe << 24) | (Fm >> 12)))
    fi
    while ((t3)); do
        if ((t3 > 0)); then fp $v '*' $TEN; ((t3--)); else fp $v '*' $PTEN; ((t3++)); fi
        v=FR
    done
    FR=v
}

# fp_out V FISW: FS, V as FOCAL types it in the format FISW (F in bits 11-7, D in 6-0 - "%6.02" read as a line
# number; 0 is "%"), without the "=" FOCAL puts first (the 1969 printouts have none: it was patched out)
fp_out() {
    local -i fisw=$2 t3=0 e rem i x t1 fcount decp a t2=-1 p cnt scount=-7 t1v k=0
    local sign=' ' out='' d
    local -a buf=()
    ((Fe = $1 >> 24, Fm = ($1 & M24) << 12))
    ((Fm >> 35)) && sign=-
    ((Fsg = Fm >> 24, (Fsg & 2048) && (Fm = -Fm & M36)))
    while :; do
        ((e = (Fe & 2048) ? Fe - 4096 : Fe))
        if ((e < 0)); then fp_op '*' $TEN; ((t3--))
        elif ((e > 4)); then fp_op '*' $PTEN; ((t3++))
        else break; fi
    done
    ((rem = Fm >> (35 - e), Fm = (Fm << (e + 1)) & M36))
    if ((rem)); then
        if ((rem >= 10)); then buf+=(1); ((t3++, rem -= 10)); fi
        buf+=($rem)
        ((t3++))
    fi
    while ((${#buf[@]} < 7)); do ((x = Fm * 10, Fm = x & M36)); buf+=($((x >> 36))); done
    # TGO: round (up when the next digit is 4 or more), then type
    ((t1 = (fisw >> 7) & 31, fcount = t1 ? -t1 : -6, decp = fisw & 63))
    if ((fisw == 0)); then
        t2=7
    else
        ((a = fcount + decp))
        if ((a >= 0)); then ((decp = t1 - 1, a = -1)); fi
        ((a += t3, a >= 0 && (a = 0), a += t1))
        if ((a < 0)); then
            ((t3++))
        else
            ((a -= 6, a >= 0 && (a = 0), t2 = a + 7))
        fi
    fi
    if ((t2 >= 0)); then
        ((p = t2 - 1, buf[p]++))
        if ((buf[p] + 5 - 10 >= 0)); then
            ((cnt = -t2))
            while :; do
                ((buf[p] = 0, cnt++))
                if ((cnt == 0)); then ((buf[p]++, t3++)); break; fi
                ((p--, buf[p]++))
                ((buf[p] < 10)) && break
            done
        fi
    fi
    if ((fisw == 0 || fcount + t3 > 0)); then
        out='0.'
        ((x = buf[0], k = 1))
        while :; do
            out+=$x
            ((++fcount == 0)) && break
            if ((++scount)); then ((x = buf[k++])); else ((scount = -1, x = 0)); fi
        done
        if ((t3 < 0)); then ((a = -t3)); out+=E-; else ((a = t3)); out+=E+; fi
        ((a >= 100)) && out+=$((a / 100))
        printf -v d '%02d' $((a % 100))
        FS=$sign$out$d
        return
    fi
    ((t1v = (fcount + t3 + decp >= 0) ? -t3 : fcount + decp))
    while :; do
        if ((t3 + t1v == 0)); then
            ((t3--))
            if ((++scount)); then d=${buf[k++]}; else scount=-1 d=0; fi
        elif ((t1v + 1 < 0)); then
            d=' '
        else
            d=0
        fi
        out+=$d
        ((++fcount == 0)) && break
        ((++t1v == 0)) && out+=.
    done
    FS=$sign$out
}

fp_hword() {    # the sign of V as IF takes it, from the high word alone: -1, 0, 1 in X
    ((X = ($1 >> 12) & M12, X = (X & 2048) ? -1 : (X ? 1 : 0)))
}

fp_err() {      # a FOCAL error: ?NN.NN @ the line
    FERR=$1
    ((TEST)) && [[ $TESTMODE == fp ]] && return 0
    focal_error "$1"
}

# ---- the teletype -------------------------------------------------------------------------------------------
LN=''           # the line being run, for an error's "@ 02.20"
LINE=''
declare -i NLPEND=0

tt() {          # type text
    local s=$1 i
    if ((SLOW)); then
        for ((i = 0; i < ${#s}; i++)); do
            printf '%s' "${s:i:1}"
            read -r -t 0.1 -u $SLEEPFD _ 2>/dev/null
        done
    else
        printf '%s' "$s"
    fi
    ((TEST)) || TRANSCRIPT+=$s
}

cr() {          # "!": carriage return, line feed
    printf '\n'
    ((TEST)) || TRANSCRIPT+=$'\n'
    ((SLOW)) && read -r -t 0.2 -u $SLEEPFD _ 2>/dev/null
    return 0
}

tn() {          # type a number in the format FISW
    fp_out $1 $FISW
    tt "$FS"
}

readline() {    # LINE: a line typed (the terminal echoes it; in a test, it is printed here), its end pending
    local -i st
    INREAD=1
    while :; do                         # (-t: a resize is seen while waiting - bash runs traps in a timed read)
        IFS= read -r -t 86400 LINE && break
        st=$?
        ((st > 128)) && continue
        INREAD=0
        cr
        exit 0
    done
    INREAD=0
    if ((TEST)); then printf '%s' "$LINE"; else TRANSCRIPT+=$LINE; fi
    NLPEND=1
    LINE=${LINE^^}                       # (a teletype has capitals only)
}

nl_done() {     # the typed line's end (FOCAL reads a character at a time: an error comes before it)
    ((NLPEND)) || return 0
    NLPEND=0
    if ((TEST)); then printf '\n'; else TRANSCRIPT+=$'\n'; fi
}

ask() {         # ASK: ":" and a number typed (FR)
    tt ':'
    readline
    fp_num "$LINE"
    nl_done
}

focal_error() {
    local last
    if ((NLPEND)); then                 # back to the end of the typed line (the terminal went on to the next)
        NLPEND=0
        last=${TRANSCRIPT##*$'\n'}
        ((TEST)) || printf '\e[A\e[%dG' $((${#last} + 1))
    fi
    tt "?$1${LN:+ @ $LN} "
    cr
    star
    exit 0
}

star() {        # FOCAL's "*": G runs the program again; anything else ends
    while :; do
        tt '*'
        readline
        nl_done
        LINE=${LINE#"${LINE%%[! ]*}"}
        case $LINE in
            G*) program ;;
            '') ;;
            *) exit 0 ;;
        esac
    done
}

# ---- LUNAR, 1969: the program, line by line --------------------------------------------------------------
# FOCAL's priorities (^ * / - + from the highest, equal ones from the left) decide how each expression goes:
# M*G/Z*K is (M*G)/(Z*K), N+S*K-M is N+(S*K-M). Unary minus is 0-x. IF goes by the sign of the high word.
declare -i A=0 V=0 M=0 N=0 G=0 Z=0 L=0 T=0 K=0 S=0 I=0 J=0 Q=0 W=0 P=0 FISW=0
declare -A C=()
for lit in 0NO 0YES 1 1.8 2 3 4 5 6 8 10 12 20 22 30 40 60 120 200 3600 5280 16500 32500 .001 .005 .05 .277777; do
    fp_num $lit
    C[$lit]=$FR
done
F3=$((3 << 7)) F4=$((4 << 7)) F601=$((6 << 7 | 1)) F602=$((6 << 7 | 2)) F702=$((7 << 7 | 2))

do9() {         # 09.10, 09.40: the state after S seconds at the rate K, by the rocket equation's series
    local -i t p r
    LN=09.10
    fp $S '*' $K; fp $FR / $M; Q=FR
    fp $G '*' $S; fp $V + $FR; t=FR
    fp 0 - $Q; p=FR
    fp $Q ^ ${C[2]}; fp $FR / ${C[2]}; fp $p - $FR; p=FR
    fp $Q ^ ${C[3]}; fp $FR / ${C[3]}; fp $p - $FR; p=FR
    fp $Q ^ ${C[4]}; fp $FR / ${C[4]}; fp $p - $FR; p=FR
    fp $Q ^ ${C[5]}; fp $FR / ${C[5]}; fp $p - $FR; p=FR
    fp $Z '*' $p; fp $t + $FR; J=FR
    LN=09.40
    fp $G '*' $S; fp $FR '*' $S; fp $FR / ${C[2]}; fp $A - $FR; t=FR
    fp $V '*' $S; fp $t - $FR; t=FR
    fp $Q / ${C[2]}; r=FR
    fp $Q ^ ${C[2]}; fp $FR / ${C[6]}; fp $r + $FR; r=FR
    fp $Q ^ ${C[3]}; fp $FR / ${C[12]}; fp $r + $FR; r=FR
    fp $Q ^ ${C[4]}; fp $FR / ${C[20]}; fp $r + $FR; r=FR
    fp $Q ^ ${C[5]}; fp $FR / ${C[30]}; fp $r + $FR; r=FR
    fp $Z '*' $S; fp $FR '*' $r; fp $t + $FR; I=FR
}

do6() {         # 06.10: the step taken
    LN=06.10
    fp $L + $S; L=FR
    fp $T - $S; T=FR
    fp $S '*' $K; fp $M - $FR; M=FR
    A=I
    V=J
    ((PIC)) && pic_step
}

program() {     # GO: from the first line until QUIT
    local -i ln=104 t u
    while :; do
        case $ln in
        104) LN=01.04; tt 'CONTROL CALLING LUNAR MODULE. MANUAL CONTROL IS NECESSARY'; cr ;&
        106) LN=01.06; tt 'YOU MAY RESET FUEL RATE K EACH 10 SECS TO 0 OR ANY VALUE'; cr ;&
        108) LN=01.08; tt "BETWEEN 8 & 200 LBS/SEC. YOU'VE 16000 LBS FUEL. ESTIMATED"; cr ;&
        111) LN=01.11; tt 'FREE FALL IMPACT TIME-120 SECS. CAPSULE WEIGHT-32500 LBS'; cr ;&
        120) LN=01.20; tt 'FIRST RADAR CHECK COMING UP'; cr; cr; cr
            ((A = V = M = N = G = Z = L = T = K = S = I = J = Q = W = P = 0)) ;&     # ERASE
        130) LN=01.30; tt 'COMMENCE LANDING PROCEDURE'; cr; tt 'TIME,SECS   ALTITUDE,' ;&
        140) LN=01.40; tt 'MILES+FEET   VELOCITY,MPH   FUEL,LBS   FUEL RATE'; cr ;&
        150) LN=01.50; A=${C[120]} V=${C[1]} M=${C[32500]} N=${C[16500]} G=${C[.001]} Z=${C[1.8]}
            ((PIC)) && pic_start ;&
        210) LN=02.10; tt '    '; FISW=F3; tn $L; tt '           '; fp_itr $A; tn $FR; tt '  '
            FISW=F4; fp_itr $A; fp $A - $FR; fp ${C[5280]} '*' $FR; tn $FR ;&
        220) LN=02.20; FISW=F602; tt '       '; fp ${C[3600]} '*' $V; tn $FR; tt '    '
            FISW=F601; fp $M - $N; tn $FR; tt '      K='
            ((PIC)) && pic_draw
            ask; K=FR; T=${C[10]} ;&
        270) LN=02.70; FISW=F702
            fp ${C[200]} - $K; fp_hword $FR; ((X < 0)) && { ln=272; continue; }
            fp ${C[8]} - $K; fp_hword $FR; ((X <= 0)) && { ln=310; continue; }
            fp_hword $K; ((X < 0)) && { ln=272; continue; }; ((X == 0)) && { ln=310; continue; } ;&
        272) LN=02.72; tt 'NOT POSSIBLE'; for ((t = 0; t < 51; t++)); do tt .; done ;&
        273) LN=02.73; tt 'K='; ask; K=FR; ln=270; continue ;;
        310) LN=03.10; fp $M - $N; fp $FR - ${C[.001]}; fp_hword $FR; ((X < 0)) && { ln=410; continue; }
            fp $T - ${C[.001]}; fp_hword $FR; ((X < 0)) && { ln=210; continue; }
            S=T ;&
        340) LN=03.40; fp $S '*' $K; fp $FR - $M; fp $N + $FR; fp_hword $FR
            if ((X > 0)); then fp $M - $N; fp $FR / $K; S=FR; fi ;&
        350) LN=03.50; do9; LN=03.50
            fp_hword $I; ((X <= 0)) && { ln=710; continue; }
            fp_hword $V; ((X <= 0)) && { ln=380; continue; }
            fp_hword $J; ((X < 0)) && { ln=810; continue; } ;&
        380) LN=03.80; do6; ln=310; continue ;;
        410) LN=04.10; tt 'FUEL OUT AT'; tn $L; tt ' SECS'; cr ;&
        440) LN=04.40; fp $V '*' $V; t=FR; fp ${C[2]} '*' $A; fp $FR '*' $G; fp $t + $FR; fp_sqt $FR
            fp $FR - $V; fp $FR / $G; S=FR
            fp $G '*' $S; fp $V + $FR; V=FR
            fp $L + $S; L=FR ;&
        510) LN=05.10; tt 'ON THE MOON AT'; tn $L; tt ' SECS'; cr; fp ${C[3600]} '*' $V; W=FR ;&
        520) LN=05.20; tt 'IMPACT VELOCITY OF'; tn $W; tt ' M.P.H.'; cr; tt 'FUEL LEFT:'; fp $M - $N; tn $FR
            tt ' LBS'; cr
            ((PIC)) && pic_land ;&
        540) LN=05.40; fp ${C[1]} - $W; fp_hword $FR; ((X <= 0)) && { ln=550; continue; }
            tt 'PERFECT LANDING !-(LUCKY)'; cr; ln=590; continue ;;
        550) LN=05.50; fp ${C[10]} - $W; fp_hword $FR; ((X <= 0)) && { ln=560; continue; }
            tt 'GOOD LANDING-(COULD BE BETTER)'; ln=590; continue ;;
        560) LN=05.60; fp ${C[22]} - $W; fp_hword $FR; ((X <= 0)) && { ln=570; continue; }
            tt 'CONGRATULATIONS ON A POOR LANDING'; ln=590; continue ;;
        570) LN=05.70; fp ${C[40]} - $W; fp_hword $FR; ((X <= 0)) && { ln=581; continue; }
            tt 'CRAFT DAMAGE. GOOD LUCK'; ln=590; continue ;;
        581) LN=05.81; fp ${C[60]} - $W; fp_hword $FR; ((X <= 0)) && { ln=582; continue; }
            tt "CRASH LANDING-YOU'VE 5 HRS OXYGEN"; ln=590; continue ;;
        582) LN=05.82; tt 'SORRY,BUT THERE WERE NO SURVIVORS-YOU BLEW IT!'; cr; tt 'IN ' ;&
        583) LN=05.83; tt 'FACT YOU BLASTED A NEW LUNAR CRATER'; fp $W '*' ${C[.277777]}; tn $FR; tt ' FT. DEEP'; cr ;&
        590) LN=05.90; cr; cr; cr; cr; tt 'TRY AGAIN?'; cr ;&
        592) LN=05.92; tt '(ANS. YES OR NO)'; ask; P=FR
            fp $P - ${C[0NO]}; fp_hword $FR; ((X == 0)) && { ln=598; continue; } ;&
        594) LN=05.94; fp $P - ${C[0YES]}; fp_hword $FR; ((X == 0)) && { ln=120; continue; }
            ln=592; continue ;;
        598) LN=05.98; tt 'CONTROL OUT'; cr; cr; cr; LN=''; return ;;
        710) LN=07.10; fp $S - ${C[.005]}; fp_hword $FR; ((X < 0)) && { ln=510; continue; }
            fp ${C[2]} '*' $A; u=FR
            fp $Z '*' $K; fp $FR / $M; fp $G - $FR; t=FR; fp ${C[2]} '*' $A; fp $FR '*' $t; t=FR
            fp $V '*' $V; fp $FR + $t; fp_sqt $FR; fp $V + $FR; fp $u / $FR; S=FR ;&
        730) LN=07.30; do9; do6; ln=710; continue ;;
        810) LN=08.10; fp $M '*' $G; t=FR; fp $Z '*' $K; fp $t / $FR; fp ${C[1]} - $FR; fp $FR / ${C[2]}; W=FR
            fp $V / $Z; t=FR; fp $W '*' $W; fp $FR + $t; fp_sqt $FR; fp $W + $FR; t=FR
            fp $Z '*' $K; fp $FR '*' $t; t=FR; fp $M '*' $V; fp $FR / $t; fp $FR + ${C[.05]}; S=FR
            do9 ;&
        830) LN=08.30; fp_hword $I; ((X <= 0)) && { ln=710; continue; }
            do6; LN=08.30
            fp 0 - $J; fp_hword $FR; ((X <= 0)) && { ln=310; continue; }
            fp_hword $V; ((X <= 0)) && { ln=310; continue; }
            ln=810; continue ;;
        esac
    done
}

# ---- the picture: the descent in braille dots, above the teletype's lines ------------------------------------
# The altitude in a logarithmic scale: dot row y (0 the ground, 34 at 120 miles; the capsule's top 4 above) from
# TENTHS[y], tenths of a foot; the time along, 240 seconds wide at first (more if it takes longer). The teletype's
# lines scroll below it.
declare -ai TENTHS=(0 5 12 23 38 61 96 146 222 333 499 743 1106 1643 2439 3618 5364 7950 11781 17456 25862 38314
    56760 84083 124556 184509 273317 404868 599734 888388 1315970 1949345 2887560 4277334 6336000)
declare -ai DOT=(1 8 2 16 4 32 64 128) CELL=() INK=() PT=() PX=() PY=() PK=()   # the trail: time, dot column, row, rate
declare -a BR=()
declare -i PH=12 LM=8 PW=0 TMAX=240 DRAWN=0 ROWS=24 COLS=80 RESIZED=0 INREAD=0 LANDED=0
TRANSCRIPT=''

init_braille() {    # BR[v]: the braille character of dots v, as UTF-8 bytes (U+2800 + v)
    local -i v
    for ((v = 1; v < 256; v++)); do
        printf -v 'BR[v]' "\\xe2\\x$(printf %x $((0xa0 + (v >> 6))))\\x$(printf %x $((0x80 + (v & 63))))"
    done
    BR[0]=' '
}

fp_int() {      # X = the number $1 times $2, whole (toward minus infinity)
    local -i e=$((($1 >> 24) & M12)) m=$(($1 & M24))
    ((e & 2048 && (e -= 4096), m & (1 << 23) && (m -= 1 << 24), X = m * $2,
        X = e >= 23 ? X << (e - 23) : (e > -40 ? X >> (23 - e) : (X < 0 ? -1 : 0))))
}

alt_y() {       # X: the dot row of the altitude $1 (miles, a FOCAL number)
    fp_int $1 52800
    tenths_y $X
}

tenths_y() {    # X: the dot row of $1 tenths of a foot
    local -i y=0
    while ((y < 34 && TENTHS[y + 1] <= $1)); do ((y++)); done
    X=y
}

pic_x() { ((X = 2 + $1 * (2 * PW - 5) / (TMAX * 10))); }     # the dot column of a time in tenths of a second

plot() {        # plot X Y INK: a dot (Y 0 the ground); INK 0 takes it away
    local -i x=$1 y=$((39 - $2)) c
    ((x < 0 || x >= 2 * PW || y < 0 || y > 39)) && return
    ((c = (y >> 2) * PW + (x >> 1)))
    if (($3)); then
        ((CELL[c] |= DOT[(y & 3) * 2 + (x & 1)], $3 >= INK[c] && (INK[c] = $3)))
    else
        ((CELL[c] &= ~DOT[(y & 3) * 2 + (x & 1)]))
    fi
}

line() {        # line X0 Y0 X1 Y1 INK
    local -i x0=$1 y0=$2 x1=$3 y1=$4 dx dy sx sy e e2
    ((dx = x1 > x0 ? x1 - x0 : x0 - x1, dy = y1 > y0 ? y0 - y1 : y1 - y0, sx = x0 < x1 ? 1 : -1,
        sy = y0 < y1 ? 1 : -1, e = dx + dy))
    while :; do
        plot $x0 $y0 $5
        ((x0 == x1 && y0 == y1)) && break
        ((e2 = 2 * e))
        ((e2 >= dy && (e += dy, x0 += sx), e2 <= dx && (e += dx, y0 += sy)))
    done
}

craft() {       # the capsule standing at dot X Y; its flame below when $3 (the rate) is not 0; $4: 1 broken
    local -i x=$1 y=$2 k=$3 i n
    if (($4)); then                                  # on its side, a leg off
        plot $((x - 2)) $y 3; plot $((x - 1)) $y 3; plot $x $y 3; plot $((x + 1)) $y 3; plot $((x + 2)) $((y + 1)) 3
        plot $((x - 1)) $((y + 1)) 3; plot $x $((y + 1)) 3; plot $((x + 3)) $y 3
        return
    fi
    plot $((x - 2)) $y 3; plot $((x + 2)) $y 3                                    # feet
    plot $((x - 1)) $((y + 1)) 3; plot $((x + 1)) $((y + 1)) 3                    # legs
    for ((i = -2; i <= 2; i++)); do plot $((x + i)) $((y + 2)) 3; done            # the descent stage
    plot $((x - 1)) $((y + 3)) 3; plot $x $((y + 3)) 3; plot $((x + 1)) $((y + 3)) 3
    plot $x $((y + 4)) 3
    ((k > 0)) || return
    ((n = 1 + k / 50))
    for ((i = 1; i <= n; i++)); do plot $x $((y - i + 1)) 4; done
    ((n > 2)) && plot $((x - 1)) $((y - 1)) 4 && plot $((x + 1)) $((y - 1)) 4
    return 0
}

ground() {      # the surface: a line of dots, a few rocks on it
    local -i x
    for ((x = 0; x < 2 * PW; x++)); do
        plot $x 0 1
        ((x * 7 % 23 == 3)) && plot $x 1 1
    done
}

canvas() {      # the picture with the capsule at dot X Y (and its flame for rate K), the trail to there
    local -i n=$1 cx=$2 cy=$3 k=$4 i
    CELL=() INK=()
    ground
    for ((i = 1; i < n; i++)); do line ${PX[i - 1]} ${PY[i - 1]} ${PX[i]} ${PY[i]} 2; done
    ((n > 0)) && line ${PX[n - 1]} ${PY[n - 1]} $cx $cy 2
    if ((LANDED == 3)); then                         # a crater, and pieces of the capsule about it
        for ((i = -3; i <= 3; i++)); do plot $((cx + i)) 0 0; done
        for i in -5 -4 4 5; do plot $((cx + i)) 1 1; done
        for i in -4 4; do plot $((cx + i)) 2 1; done
        for i in -8 -6 -2 1 3 7 10; do plot $((cx + i)) $((2 + (i * i + 3) % 5)) 3; done
        return
    fi
    craft $cx $cy $k $((LANDED == 2))
}

render() {      # the picture to the top of the screen, the cursor kept where it is
    local out=$'\e7' row=$'\e[2m LUNAR, 1969: THE ALTITUDE AGAINST THE TIME\e[0m'
    local -i r c v ink last lab
    local -a labels=() at=(6336000 '120 MI' 528000 ' 10 MI' 52800 '  1 MI' 10000 '1000 FT' 1000 ' 100 FT' 100 '  10 FT'
        0 '      0')
    for ((r = 0; r < ${#at[@]}; r += 2)); do tenths_y ${at[r]}; labels[(39 - X) / 4]=${at[r + 1]}; done
    out+=$'\e[1;1H\e[2K'$row
    for ((r = 0; r < 10; r++)); do
        printf -v row '%7s ' "${labels[r]:-}"
        out+=$'\e['"$((r + 2))"$';1H\e[2K\e[2m'$row$'\e[0m'
        last=0
        for ((c = 0; c < PW; c++)); do
            ((v = ${CELL[r * PW + c]:-0}, ink = v ? ${INK[r * PW + c]:-1} : 0))
            if ((ink != last)); then
                case $ink in
                    0|2) out+=$'\e[0m' ;;
                    1) out+=$'\e[0;2m' ;;
                    3) out+=$'\e[0;1m' ;;
                    4) out+=$'\e[0;1;33m' ;;
                esac
                last=ink
            fi
            out+=${BR[v]}
        done
        out+=$'\e[0m'
    done
    row=''
    for ((c = 0; c <= TMAX; c += 60)); do
        pic_x $((c * 10))
        ((lab = X / 2, lab + ${#c} > PW && (lab = PW - ${#c})))
        while ((${#row} < lab)); do row+=' '; done
        row+=$c
    done
    out+=$'\e['"$PH"$';1H\e[2K\e[2m   SECS '"$row"$'\e[0m\e8'
    printf '%s' "$out"
}

layout() {      # the picture over the top rows, the teletype's lines in a scrolling region below; or no room
    local sz
    sz=$(stty size 2>/dev/null)         # (no read here: a read in a trap stops bash running the next ones)
    [[ $sz =~ ^([0-9]+)\ ([0-9]+)$ ]] && ROWS=${BASH_REMATCH[1]} COLS=${BASH_REMATCH[2]}
    ((ROWS > 0 && COLS > 0)) || { ROWS=24 COLS=80; }
    if ((ROWS < PH + 10 || COLS < 72)); then
        PIC=0
        printf '\e[r\e[2J\e[H'
        retype
        return
    fi
    ((PW = COLS - LM - 1))
    pic_rescale
    printf '\e[r\e[2J\e[%d;%dr\e[%d;1H' $((PH + 1)) $ROWS $((PH + 1))
    retype
}

retype() {      # the last lines of the printout, again
    local -a lines
    local -i i n=$((PIC ? ROWS - PH - 1 : ROWS - 1))
    mapfile -t lines <<< "$TRANSCRIPT"
    for ((i = ${#lines[@]} > n ? ${#lines[@]} - n : 0; i < ${#lines[@]}; i++)); do
        printf '%s' "${lines[i]}"
        ((i < ${#lines[@]} - 1)) && printf '\n'
    done
}

pic_start() { PT=() PX=() PY=() PK=() LANDED=0 TMAX=240 DRAWN=0; pic_point $L $A 0; }

pic_point() {   # the capsule at time $1, altitude $2 (FOCAL numbers); $3 the rate it burnt to get there
    local -i t
    fp_int $1 10
    t=X
    PT+=($t)
    if ((t > TMAX * 10)); then
        while ((t > TMAX * 10)); do ((TMAX += 60)); done
        pic_rescale
    else
        pic_x $t
        PX+=($X)
    fi
    alt_y $2
    PY+=($X)
    PK+=($3)
}

pic_rescale() { # the trail's columns, for the time scale and the picture's width as they are now
    local -i i
    PX=()
    for i in ${!PT[@]}; do pic_x ${PT[i]}; PX[i]=X; done
}

pic_step() { fp_int $K 1; pic_point $L $A $X; }

pic_draw() {    # the new part of the trail flown, the capsule along it; then still, for the next K
    local -i n=${#PX[@]} f x0 y0 k
    ((PIC)) || return 0
    ((RESIZED)) && { RESIZED=0; layout; ((PIC)) || return 0; }
    ((DRAWN < 1)) && DRAWN=1
    if ((n > DRAWN && !TEST)); then
        ((x0 = PX[DRAWN - 1], y0 = PY[DRAWN - 1], k = PK[n - 1]))
        for ((f = 1; f <= 6; f++)); do
            canvas $((DRAWN)) $((x0 + (PX[n - 1] - x0) * f / 6)) $((y0 + (PY[n - 1] - y0) * f / 6)) $k
            render
            read -r -t 0.05 -u $SLEEPFD _ 2>/dev/null
        done
    fi
    DRAWN=n
    canvas $n ${PX[n - 1]} ${PY[n - 1]} 0
    render
}

pic_land() {    # on the moon: the last stretch, and what came of it (W the speed, miles an hour)
    local -i w
    fp_int $W 1
    ((w = X, LANDED = w >= 60 ? 3 : (w >= 22 ? 2 : 1)))
    fp_int $K 1
    pic_point $L 0 $X
    PY[-1]=0
    pic_draw
}


on_winch() {
    RESIZED=1
    if ((INREAD && PIC)); then                  # waiting for an answer: at once
        RESIZED=0
        layout
        ((PIC && ${#PX[@]})) && { canvas ${#PX[@]} ${PX[-1]} ${PY[-1]} 0; render; }
    fi
    return 0
}

# ---- tests: arithmetic from stdin ----------------------------------------------------------------------------
fp_test() {     # lines "op a b": + - * / ^ (a b packed), i a (FITR), q a (FSQT), o a fisw (typed), n text
    local op a b
    while read -r op a b; do
        FERR=''
        case $op in
            [-+/^]|'*') fp $a "$op" $b; [[ $FERR ]] && echo "?$FERR" || echo $FR ;;
            i) fp_itr $a; echo $FR ;;
            q) fp_sqt $a; [[ $FERR ]] && echo "?$FERR" || echo $FR ;;
            o) fp_out $a $b; echo "|$FS|" ;;
            n) fp_num "$a"; [[ $FERR ]] && echo "?$FERR" || echo $FR ;;
        esac
    done
}

if [[ $TESTMODE == fp ]]; then fp_test; exit 0; fi

# ---- the game ------------------------------------------------------------------------------------------------
declare -i ALTSCR=0
stty_g=''
at_exit() {
    if ((ALTSCR)); then
        printf '\e[r\e[?1049l'
        printf '%s' "$TRANSCRIPT"        # the printout stays, as it would on the teletype's paper
        [[ $TRANSCRIPT == *$'\n' ]] || printf '\n'
    fi
    [[ -n $stty_g ]] && stty "$stty_g" 2>/dev/null
    return 0
}
on_suspend() { ((ALTSCR)) && printf '\e[r\e[?1049l'; trap - TSTP; kill -TSTP $$; }
on_resume() {
    trap on_suspend TSTP
    ((ALTSCR)) || return 0
    printf '\e[?1049h'
    layout
    ((PIC && ${#PX[@]})) && { canvas ${#PX[@]} ${PX[-1]} ${PY[-1]} 0; render; }
    return 0
}

exec {SLEEPFD}<> <(:)
if ((TEST)); then
    tt '*G'; cr
    program
    star
    exit 0
fi
[[ -t 0 && -t 1 ]] || { echo "lunar needs a terminal (-h for its options)"; exit 1; }
stty_g=$(stty -g)
trap at_exit EXIT
trap exit TERM INT HUP
trap on_suspend TSTP
trap on_resume CONT
if ((PIC)); then
    init_braille
    trap on_winch WINCH
    printf '\e[?1049h'
    ALTSCR=1
    layout
fi
tt '*G'; cr
program
star
