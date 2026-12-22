#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev

# TYPIST, the touch typing tutor of 1982, written in pure bash
#
# The original is TYPIST.BAS of Harris / Farinon Division (San Carlos, California), November 1982 - its note bears
# the name of Steve Swenson: VAX-11 BASIC under VMS, on a VT52 or a VT100 through the VMS screen package, given away
# by DECUS on the VAX SIG tape of fall 1983 ([VAX83C.HARRIS]) with its lessons, the file TYPIST. The program is the
# first of the line that became Typist and GNU Typist, whose T, N and S lessons are these. This version follows it
# line by line (the BASIC line numbers are in the comments); the lessons are the tape's file as it is, at the end of
# this script.
#
# It asks the terminal's type (2, DEC: this one is a VT100), then a lesson - t1 to t16 touch typing, s1 to s4 speed
# drills, n1 to n3 the calculator keypad - and gives that one lesson. A drill line: type it; a wrong key is marked
# with an X below it and a beep; RETURN at its end. A speed page: type over the text; a wrong key shows the right
# one in reverse video; then the words a minute and the percent of errors. The original's ways are kept: a line
# with errors is not asked again (the lessons say it is), an instruction of two lines shows its last one, a reverse
# video of the program's own for the HP and Heath answers.
#
# Keys: what the screen shows, RETURN at the end of a line; DEL rubs out a character of a line and Ctrl-U the line
# (VMS's line editing, at the questions and after a line). Ctrl-C quits, Ctrl-Z suspends; after a resize the screen
# is drawn again at the next key (bash runs the trap when its read returns).

set -u
shopt -s extglob
export LC_ALL=C # strings are bytes

usage() {
    echo "usage: $0 [-h]"
    echo "  the touch typing tutor of 1982: it asks the terminal type (2, DEC) and a lesson -"
    echo "  t1-t16 touch typing, s1-s4 speed drills, n1-n3 the calculator keypad; one lesson a run"
    echo "keys: as the screen shows, RETURN at the end of a line; Ctrl-C quits, Ctrl-Z suspends"
    exit 0
}
while getopts ":h" opt; do usage; done
shift $((OPTIND - 1))

# ---------------------------------------------------------------------- the screen: a VT100, as SCR$ drives it
# A model of the screen is kept, to draw it again after Ctrl-Z or a resize: ROW - the 24 lines' characters, REV -
# 1 where a character is in reverse video. The model starts with the program's first SCR$ERASE_PAGE (FULL=1);
# before it the questions scroll as on any terminal.
BLANK=$(printf '%80s' '')
PLAIN=${BLANK// /0}
INVERSE=${BLANK// /1}
declare -a ROW=() REV=()
declare -i CUR_R=1 CUR_C=1 WRAP=0 FULL=0 DONE=0
for ((i = 1; i <= 24; i++)); do ROW[i]=$BLANK REV[i]=$PLAIN; done
OUT=''
REV_VIS='' UNREV_VIS='' # what rev$ and unrev$ show on a VT100: the HP's ESC & d A and ESC & d @ show A and @

flush() { printf '%s' "$OUT"; OUT=''; }

cursor() { # cursor LINE COLUMN: the cursor there, as the terminal takes it (within the screen)
    local -i r=$1 c=$2
    ((r < 1)) && r=1
    ((r > 24)) && r=24
    ((c < 1)) && c=1
    ((c > 80)) && c=80
    OUT+=$'\e['"$r;${c}H"
    CUR_R=r CUR_C=c WRAP=0
}

next_line() { # the terminal's wrap: the next line, the screen scrolled at its end
    local -i i
    CUR_C=1 WRAP=0
    if ((CUR_R < 24)); then CUR_R+=1; return; fi
    for ((i = 1; i < 24; i++)); do ROW[i]=${ROW[i + 1]} REV[i]=${REV[i + 1]}; done
    ROW[24]=$BLANK REV[24]=$PLAIN
}

show() { # show TEXT REVERSE: TEXT at the cursor, as the terminal shows it - tab stops every 8, BEL, the margin
    local s=$1 seg att
    local -i rv=$2 n len
    while [[ -n $s ]]; do
        case ${s:0:1} in
            $'\t')
                OUT+=$'\t'
                CUR_C=$(((CUR_C - 1) / 8 * 8 + 9))
                ((CUR_C > 80)) && CUR_C=80
                s=${s:1} ;;
            $'\a') OUT+=$'\a'; s=${s:1} ;;
            [[:cntrl:]]) s=${s:1} ;; # (none is shown)
            *)
                seg=${s%%[[:cntrl:]]*}
                len=${#seg}
                while [[ -n $seg ]]; do
                    ((WRAP)) && next_line
                    n=$((81 - CUR_C))
                    ((n > ${#seg})) && n=${#seg}
                    if ((rv)); then att=${INVERSE:0:n}; else att=${PLAIN:0:n}; fi
                    ROW[CUR_R]=${ROW[CUR_R]:0:CUR_C-1}${seg:0:n}${ROW[CUR_R]:CUR_C-1+n}
                    REV[CUR_R]=${REV[CUR_R]:0:CUR_C-1}$att${REV[CUR_R]:CUR_C-1+n}
                    OUT+=${seg:0:n}
                    CUR_C+=n
                    ((CUR_C > 80)) && CUR_C=80 WRAP=1
                    seg=${seg:n}
                done
                s=${s:len} ;;
        esac
    done
}

backspace() { # BS: one column left (from the pending wrap at the margin too: the VT100's way)
    ((CUR_C > 1)) && CUR_C=CUR_C-1
    WRAP=0
    OUT+=$'\b'
}

erase_page() { # SCR$ERASE_PAGE(line, column): from there to the end of the screen, the cursor there
    local -i r=$1 c=$2 i
    OUT+=$'\e['"$r;${c}H"$'\e[J'
    ROW[r]=${ROW[r]:0:c-1}${BLANK:c-1} REV[r]=${REV[r]:0:c-1}${PLAIN:c-1}
    for ((i = r + 1; i <= 24; i++)); do ROW[i]=$BLANK REV[i]=$PLAIN; done
    CUR_R=r CUR_C=c WRAP=0 FULL=1
}

redraw() { # the screen as the model has it
    ((FULL)) || return 0
    local line att run
    local -i r c n
    local out=$'\e[m\e[H\e[2J'
    for ((r = 1; r <= 24; r++)); do
        line=${ROW[r]} att=${REV[r]}
        while [[ $line == *' ' && ${att: -1} == 0 ]]; do line=${line:0:-1} att=${att:0:-1}; done
        [[ -z $line ]] && continue
        out+=$'\e['"$r;1H"
        c=0
        while ((c < ${#line})); do
            run=${att:c}
            if [[ ${run:0:1} == 1 ]]; then run=${run%%0*}; out+=$'\e[7m'${line:c:${#run}}$'\e[m'
            else run=${run%%1*}; out+=${line:c:${#run}}; fi
            c+=${#run}
        done
    done
    if ((WRAP)); then # the cursor waiting at the margin: the last character again
        out+=$'\e['"$CUR_R;80H"
        [[ ${REV[CUR_R]:79:1} == 1 ]] && out+=$'\e[7m'${ROW[CUR_R]:79:1}$'\e[m' || out+=${ROW[CUR_R]:79:1}
    else
        out+=$'\e['"$CUR_R;${CUR_C}H"
    fi
    printf '%s' "$out"
}

# 20000 fnpr$(dum$, hor%, ver%, flag%): the text at a line (hor%) and column (ver%), flag% 2: in reverse video -
# rev$ and unrev$ around it, and SCR$PUT_SCREEN's rendition 2, which a VT100 shows (other renditions: none here)
fnpr() {
    local s=$1
    local -i rv=$(($4 == 2))
    ((rv)) && s=$REV_VIS$s$UNREV_VIS
    cursor "$2" "$3"
    ((rv)) && OUT+=$'\e[7m'
    show "$s" $rv
    ((rv)) && OUT+=$'\e[m'
}

fnclear() { erase_page "$1" "$2"; } # 20100 fnclear$(hor%, ver%)

# ---------------------------------------------------------------------- the terminal: VMS's QIO reads
# 30220: one character, not echoed. K: the character ('' for NUL). The end of the terminal: the end.
getch() {
    flush
    K=''
    IFS= read -rsn1 -d '' K || exit 0
}

# 30400: a line, echoed, ended by CR or LF, at most 80 characters (VMS's line editing: DEL rubs out a character,
# Ctrl-U the line; other control characters go in unechoed). LINE: the characters; TERM_CHAR: the terminator
# ('' when 80 characters ended the read). The terminator goes into the program's buffer, so on the VAX a line
# ended by LF had no CR in it; here bash's read makes a CR a LF, so both are the CR of RETURN.
rub() { # rub N: N echoed characters rubbed out
    local -i n=$1
    while ((n-- > 0)); do
        if ((FULL)); then backspace; show ' ' 0; backspace; else OUT+=$'\b \b'; fi
    done
}

read_line() {
    local k c
    LINE='' TERM_CHAR=''
    while ((${#LINE} < 80)); do
        flush
        IFS= read -rsn1 -d '' k || exit 0
        case $k in
            $'\r' | $'\n') TERM_CHAR=$'\r'; return ;;
            $'\x7f')
                if [[ -n $LINE ]]; then
                    c=${LINE: -1}
                    LINE=${LINE:0:-1}
                    [[ $c == [[:print:]] ]] && rub 1
                fi ;;
            $'\x15')
                c=${LINE//[^[:print:]]/}
                rub ${#c}
                LINE='' ;;
            '' | [[:cntrl:]]) LINE+=${k:-$'\x01'} ;; # (a NUL kept as some other control character)
            *)
                LINE+=$k
                if ((FULL)); then show "$k" 0; else OUT+=$k; fi ;;
        esac
    done
}

before_cr() { # left(buf_fer$, instr(1, buf_fer$, chr$(13)) - 1), upper case (edit$ 32): BEFORE
    BEFORE=''
    [[ $TERM_CHAR == $'\r' ]] && BEFORE=${LINE^^}
}

# ---------------------------------------------------------------------- VAX BASIC
basic_error() { # basic_error MNEMONIC TEXT LINE: a fatal error of the run-time library, the end of the program
    ((FULL)) && OUT+=$'\r\n' # (at the questions the line is new already)
    flush
    printf '%%BAS-F-%s, %s\r\n-BAS-I-FROLINMOD, from line %d in module TYPIST\r\n' "$1" "$2" "$3"
    DONE=1
    exit 1
}

val_term() { # term = val(...) at line 400: TERM_TYPE - 1, 2 or 3 when the number is that, 0 for any other
    local s=${1//[ $'\t']/} digits e
    local -i exp
    TERM_TYPE=0
    [[ -z $s ]] && return
    [[ $s =~ ^([+-]?)([0-9]*)(\.([0-9]*))?(E([+-]?[0-9]+))?$ ]] && [[ -n ${BASH_REMATCH[2]}${BASH_REMATCH[4]} ]] ||
        { basic_error ILLNUM 'Illegal number' 400; return; }
    [[ ${BASH_REMATCH[1]} == - ]] && return
    digits=${BASH_REMATCH[2]}${BASH_REMATCH[4]}
    e=${BASH_REMATCH[6]:-0}
    e=${e#+}
    if [[ $e == -* ]]; then exp=$((-10#${e:1})); else exp=$((10#$e)); fi
    exp=exp-${#BASH_REMATCH[4]}
    digits=${digits##+(0)}
    while [[ $digits == *0 ]]; do digits=${digits:0:-1}; exp+=1; done
    [[ $digits == [123] ]] && ((exp == 0)) && TERM_TYPE=$digits
}

# SINGLE, the VAX's F_floating: a sign, a 24-bit fraction with its hidden bit and an exponent - (-1)^FS * FM *
# 2^FE, FM from 2^23 to 2^24 (0: FM 0). The VAX rounds a result by adding 1 below its last bit and cutting:
# halfway goes up.
declare -i FS=0 FM=0 FE=0
fint() { # fint N: the integer N (|N| < 2^24, so exact)
    local -i n=$1
    FS=0 FM=0 FE=0
    ((n < 0)) && FS=1 n=-n
    ((n == 0)) && return
    while ((n < 8388608)); do n=n*2 FE=FE-1; done
    FM=n
}

fdiv() { # fdiv S1 M1 E1 S2 M2 E2: the quotient (M2 is not 0)
    local -i q
    if (($2 == 0)); then FS=0 FM=0 FE=0; return; fi
    FS=$(($1 ^ $4)) FE=$(($3 - $6 - 25))
    q=$((($2 << 25) / $5)) # 25 or 26 bits
    if ((q >= 1 << 25)); then q=q/2 FE+=1; fi # 24 bits and the one below them; the bits further down do not count
    q=$(((q + 1) >> 1)) FE+=1
    if ((q >= 1 << 24)); then q=q/2 FE+=1; fi
    FM=q
}

num1() { # num1 S M E: NUM, NUM1$ of the number - 6 digits, rounded (halfway up), no exponent, no blanks
    local -i s=$1 m=$2 e=$3 k num den q
    local d f z
    if ((m == 0)); then NUM=0; return; fi
    for ((k = -8; k <= 11; k++)); do # the number times 10^k, num/den, until it has six digits before the point
        num=m den=1
        if ((e >= 0)); then ((num *= 1 << e)); else ((den = 1 << -e)); fi
        if ((k >= 0)); then num=num*10**k; else den=den*10**-k; fi
        q=num/den
        ((q >= 100000)) && break
    done
    ((k > 11)) && k=11 # (a number below 10^-6: fewer digits - never here)
    (((num % den) * 2 >= den)) && q+=1
    ((q >= 1000000)) && q=q/10 k=k-1
    printf -v d '%06d' $q
    if ((k <= 0)); then
        printf -v z '%*s' $((-k)) ''
        NUM=$d${z// /0}
    elif ((k < 6)); then
        f=${d:6-k}
        f=${f%%+(0)}
        NUM=${d:0:6-k}${f:+.$f}
    else
        printf -v z '%*s' $((k - 6)) ''
        f=${z// /0}$d
        NUM=.${f%%+(0)}
    fi
    ((s)) && NUM=-$NUM
}

figures() { # figures SECONDS CHARS ERRORS: line 2185's arithmetic, in SINGLE - testtime = seconds/60, words =
    # chars/5, speed = words/testtime; 100*errors/chars - SPEED and PERCENT as NUM1$ gives them ('': a division by 0)
    local -i a b c x y z
    SPEED='' PERCENT=''
    fint $1
    a=FS b=FM c=FE
    fint 60
    fdiv $a $b $c $FS $FM $FE # testtime
    if ((FM != 0)); then
        a=FS b=FM c=FE
        fint $2
        x=FS y=FM z=FE
        fint 5
        fdiv $x $y $z $FS $FM $FE # words
        fdiv $FS $FM $FE $a $b $c # speed
        num1 $FS $FM $FE
        SPEED=$NUM
    fi
    fint $2
    if ((FM != 0)); then
        a=FS b=FM c=FE
        fint $((100 * $3))
        fdiv $FS $FM $FE $a $b $c
        num1 $FS $FM $FE
        PERCENT=$NUM
    fi
}

time0() { # TIME(0): the seconds since midnight, T0 (TYPIST_TIMES: the values, one by one, for the tests)
    local h m s
    if [[ -n ${TYPIST_TIMES:-} ]]; then
        read -r T0 TYPIST_TIMES <<< "$TYPIST_TIMES"
        return
    fi
    printf -v h '%(%H %M %S)T' -1
    read -r h m s <<< "$h"
    T0=$((10#$h * 3600 + 10#$m * 60 + 10#$s))
}

# ---------------------------------------------------------------------- the program
declare -a LIN=() # 20 dim lin$(1500): the lesson's lines
declare -i L PAGESTART PAGEEND OLDTYP TYP TOT
T=''

page_d() { # 2000: type out line of lesson, check for correct \D
    local t=${LIN[L]}
    local -i i
    fnpr "$t" 10 1 0
    fnpr '' 11 1 0
    for ((i = 1; i <= ${#t}; i++)); do
        getch
        if [[ ${t:i-1:1} != "$K" ]]; then fnpr 'X'$'\a' 11 $i 0; else fnpr '' 11 $((1 + i)) 0; fi
    done
    read_line
    fnclear 1 1
}

page_p() { # 2100: type out line of lesson, reverse incorrect, for many lines and time \P
    local t
    local -i test i row totalchars=0 errors=0 start
    for ((test = PAGESTART; test <= PAGEEND; test++)); do fnpr "${LIN[test]}" $((test + 7 - PAGESTART)) 1 0; done
    time0
    start=T0
    for ((test = PAGESTART; test <= PAGEEND; test++)); do
        t=${LIN[test]} row=$((test + 7 - PAGESTART))
        totalchars+=${#t}
        fnpr '' $row 1 0
        for ((i = 1; i <= ${#t}; i++)); do
            getch
            if [[ ${t:i-1:1} != "$K" ]]; then
                fnpr "${t:i-1:1}" $row $i 2
                errors+=1
            else
                fnpr '' $row $((1 + i)) 0
            fi
        done
        read_line
    done
    time0 # 2185
    figures $((T0 - start)) $totalchars $errors
    [[ -n $SPEED ]] || basic_error DIVBY_ZER 'Division by 0' 2185
    fnpr "typing speed (words per minute) = $SPEED" 20 40 2
    [[ -n $PERCENT ]] || basic_error DIVBY_ZER 'Division by 0' 2185
    fnpr "with $PERCENT percent errors" 21 40 2
    wait_key
    fnclear 1 1
}

page_t() { # 2200: type out lines of lesson \T
    local t
    local -i test
    fnclear 1 1
    for ((test = PAGESTART; test <= PAGEEND; test++)); do
        t=${LIN[test]}
        if [[ $t == *'\T'* ]]; then # 2212 (never: the page's lines have no \ left)
            fnpr "$t" $((2 + test - PAGESTART + 3)) 1 0
            return
        fi
        fnpr "$t" $((test + 2 - PAGESTART)) 1 0
    done
    wait_key
    fnclear 1 1
}

page_i() { # 2400: clear screen and print instruction line \I
    fnclear 1 1
    fnpr "$T" 5 1 0
}

page_b() { # 2500: clear screen \B
    fnclear 1 1
    fnpr "$T" 2 30 0
    wait_key
}

wait_key() { # 2600: wait til screen read
    fnpr 'hit any key to continue' 24 10 2
    getch
}

lesson() { # 1300-1490: find the lesson, read it, go through its pages
    local a com
    local -i i n pos=-1 files=${#LESSON_FILE[@]}
    for ((i = 0; i < 1500; i++)); do # 1305
        ((i < files)) || basic_error ENDFILDEV 'End of file on device' 1310
        a=${LESSON_FILE[i]//[$'\r\n\f\x7f\e']/} # 1310 (edit$ 4: the file has none of these)
        a=${a%%+( )}
        if [[ $a == "*$LESSON*" ]]; then pos=i+1; break; fi # (BASIC's comparison: blanks at the end do not count)
    done
    ((pos >= 0)) || pos=1500 # (1500 lines without it: the lesson would be read from there - not with this file)
    for ((n = 1; n <= 1500; n++)); do # 1320
        if ((pos >= files)); then LIN[n]=''; break; fi # 1322: the end of the file - resume 1335
        LIN[n]=${LESSON_FILE[pos]//[$'\r\n\f\x7f\e']/}
        pos+=1
        [[ ${LIN[n]:0:1} == '*' ]] && break
    done
    TOT=n
    OLDTYP=4 # 1400
    for ((L = 1; L <= TOT; L++)); do # 1415
        PAGESTART=L                  # 1417
        while :; do
            T=${LIN[L]}                    # 1420
            [[ ${T:0:1} == '*' ]] && return # 1422
            [[ $T == *\\* ]] && break      # 1425
            L+=1                           # 1430
            ((L > TOT)) && return          # (never: every lesson ends with its *)
        done
        com=${T#*\\} # 1440
        com=${com:0:1}
        LIN[L]=${T%%\\*}
        T=${LIN[L]}
        PAGEEND=L
        if [[ -z $com ]]; then
            TYP=OLDTYP
        else
            a=BPITD${com}
            a=${a%%"$com"*}
            TYP=$((${#a} < 5 ? ${#a} + 1 : 0)) # 1450 instr(1, "BPITD", com$)
        fi
        OLDTYP=TYP # 1460
        case $TYP in
            1) page_b ;;
            2) page_p ;;
            3) page_i ;;
            4) page_t ;;
            5) page_d ;;
            *) return ;; # (no other command letter in the file)
        esac
    done
}

on_suspend() {
    ((FULL)) && printf '\e[m\e[24;1H\r\n'
    stty "$STTY_G"
    trap - TSTP
    kill -TSTP $$
}

on_resume() { # (IFS may be read's empty one: a trap runs inside it)
    local IFS=$' \t\n'
    stty -echo -icanon -iexten -icrnl
    if ((FULL)); then redraw; else printf '\r\n%s%s' "$PROMPT" "${LINE//[^[:print:]]/}"; fi
    trap on_suspend TSTP
}

at_exit() {
    printf '\e[m'
    ((FULL && !DONE)) && printf '\e[24;1H\r\n'
    stty "$STTY_G" 2> /dev/null
}

main() {
    local rows cols
    [[ -t 0 && -t 1 ]] || { echo "typist needs a terminal"; exit 1; }
    IFS=' ' read -r rows cols < <(stty size 2> /dev/null)
    ((${rows:-24} >= 24 && ${cols:-80} >= 80)) ||
        { echo "Terminal should be at least 80x24, current size is ${cols}x${rows}"; exit 1; }
    STTY_G=$(stty -g)
    trap at_exit EXIT
    trap exit TERM INT HUP
    trap on_suspend TSTP
    trap on_resume CONT
    trap redraw WINCH
    stty -echo -icanon -iexten -icrnl
    LINE=''
    PROMPT='enter teminal type [ HP(1) , DEC(2) , Heath(3) ] ? ' # 400
    OUT+=$PROMPT
    read_line
    OUT+=$'\r\n'
    before_cr
    val_term "$BEFORE"
    case $TERM_TYPE in # 410-430
        1) REV_VIS=A UNREV_VIS=@ ;; # ESC & d A, ESC & d @: a VT100 takes ESC & d, shows the letter
        2 | 3) REV_VIS='' UNREV_VIS='' ;; # ESC [ 7 m, ESC [ 0 m; ESC p, ESC q: a VT100 shows nothing
    esac
    OUT+=$'  several lessons are available: \r\n' # 1205
    OUT+=$'        speed drills (s1 - s4) \r\n'
    OUT+=$'        touch typing (t1 - t16)\r\n'
    OUT+=$'        calculator keypad (n1 - n3)\r\n'
    OUT+=$' \r\n'
    PROMPT=' enter the desired lesson name ? ' # 1210
    OUT+=$PROMPT
    LINE=''
    read_line
    OUT+=$'\r\n'
    before_cr
    LESSON=$BEFORE
    lesson
    flush
    DONE=1 # 31000: the end
}

# ---------------------------------------------------------------------- the lessons: the file TYPIST, as DECUS gave it
mapfile -t LESSON_FILE << 'END_OF_THE_FILE_TYPIST'
*T1*
			Welcome to lesson T1.

In the T series of lessons, we will be learning to touch-type on the standard
keyboard.  I will introduce you to each letter on the keyboard, one at a time.
By the time you have completed this series, you will be able to type the entire
alphabet, the numbers, and most of the punctuation keys by touch.

If you have never taken any lessons in typing before, please be patient.  Typing
is not difficult but it does take a lot of practice.  Avoid the tendency to
look down at your fingers while typing.  This is a very bad habit and is hard
to break later.  If you hit the wrong key, I will let you know.  (But, I won't
tell anyone else, so don't worry about it.)

If you have always used the hunt-and-peck method, you will have an even harder
time keeping yourself from looking.  Don't be surprised if you find touch
typing slower than your old ways.  It may be slower when you first start.
But, touch typing is far faster once you get the hang of it.

If you can already touch type, you should be able to go through these lessons
fairly quickly.  Or, you may want to go directly to the S series.\T

			The HOME Keys.

In order to hit the correct keys by touch alone, you must always know where your
fingers are.  The way to do this is to have a special place for each finger.
This key is called the HOME position.

Place the first finger of your right hand on the J-key.  Now, place your second
finger on the K-key, your third finger on the L-key, and your fourth-finger on
the ;-key (the one with the : and ; on it).

Similarly place the four fingers of your left hand on the F, D, S, and A-keys.
Place your right thumb over the SPACE bar.  (Henceforth, always hit the SPACE
bar with this thumb.)  Now, lift all your fingers slightly so that they are
poised just over the keys.  Each finger should be just barely touching its home
key.  This is an electronic keyboard and does not take much pressure to ac-
cidentally press the key down.

Learn these positions well.  Whenever you are about to type a line, look at your
fingers and make sure they are in the HOME position.  Then don't look at them
again.\T

			DRILL PATTERNS

For the rest of this lesson, I will display a line of text in the middle of the
screen and instructions at the top of the screen.

All you have to do is type in the characters that you see in the middle of
the screen.  If you hit the correct key, I will not do anything.  If you make
a mistake, I will display a large X under the letter that you got wrong. In
either event, just keep going by typing the next letter.

When you have finished typing the line, hit the RETURN key.  To do this, extend
the little finger of your right hand over to the RETURN key.  Hit the key and
zip the finger back to its home position.  Be careful not to let your other
fingers move far from their home positions in the process.  Also, be careful
not to type an extra space at the end of the line.

If you made no mistakes on the line, I will display the next drill pattern.  If
you did make a mistake, I will beep at you and make you do the line again.  If
on the second try you made more than two mistakes, I will beep again and make
you try again, etc.  Don't forget to use your right thumb for the SPACE bar.\T
Hit the F-key four times with the first finger of your left hand.\I
ffff\D
Alternately, hit the F-key and the SPACE bar.\I
fff fff fff ff ff ff f f f\D
Don't look at your hands!\B
Hit the J-key with the first finger of your right hand.\I
jjj jjj jjj jj jj jj j j j\D
Use the left hand for the F and the right hand for the J.\I
fff jjj fff jj ff jj f j f j\D
Now intermix them.\I
ffjj jjff fjf fjf jfj jfj\D
Use the second finger of the left hand for the D-key.\I
ddd ddd ddd dd dd dd d d d\D
Use the second finger of the right hand for the K-key.\I
kkk kkk kkk kk kk kk k k k\D
\B
Now both.\I
ddd kkk dd kk dkd kdk ddd kkk\D
Use the third fingers of the each hand for the S and L-keys.\I
sss lll sss lll sss ss ll ss ll s l\D
Use the fourth fingers for the A and ;-keys.\I
aaa ;;; aaa ;;; aa ;; aa ;; a ;\D
That's enough keys for today.  Let's review them.\I
fff jjj ddd kkk sss lll aaa ;;;\D
Again.\I
fff jjj ddd kkk sss lll aaa ;;;\D
Try mixing them together.\I
asdf jkl; asdf jkl; asdf jkl;\D
And still more.\I
fjf kdk sls ;a;\D
Before, we finish, let's try some words.\I
sad add all; alas flask fad\D
How about a sentence.\I
ask a sad lad\D
Sentences are kind of limited with only one vowel!\I
dad asks a lad; a lass falls\D

*
*T2*
			     Lesson T2


In this lesson, we will review the letters that you have already practiced
and will add the letters E, G, and H and the period.

When you reach for any of these keys, be sure to return your finger to its
home position.  For example, to hit the H-key, move the first finger of your
right hand (the J-finger) slightly to the left.  Tap the H-key and immediately
bring your finger back over the J.

If you lose track of where your fingers are guess.  Don't look!\T
First let's review\I
fff jjj ddd kkk sss lll aaa ;;;\D
asdf jkl; fdsa ;lkj\
fjf jfj dkd kdk sls lsl a;a ;a;\
jkj jlj j;j fdf fsf faf\
a sad lass; ask dad;\
Use your J-finger for the H key.\I
jjj jhj jjj jhj jjj jhj\D
jjj hhh jjj hhh jj hh j h j h\
jjj had jjj ash jjj has jjj\
jjj sash jjj hash jjj hall jjj\
Use your F-finger for the G-key.\I
fff fgf fff fgf fff fgf\D
fff ggg fff ggg fff ggg\
fff gag fff lag fff flag fff\
fff sag fff slag fff hag fff\
Use your D-finger for the E-key\I
ddd ded ddd ded ddd ded ddd\D
ddd eee ddd eee dd ee dd ee d e\
ddd fee ddd see ddd elf ddd\
lake asked fake gale egg\
Use your K-finger for the comma.\I
kkk k,k kkk k,k kkk k,k\D
kkk ,,, kkk ,,, kkk ,,, kkk\
Let's finish with some sentences.\I
a lad had a flask, dad had a keg\D
she had a fake egg, he had a salad\
*
*T3*
				LESSON T3\B
Let's review first.\I
fff jjj ddd kkk sss lll aaa ;;;\D
fgf jhj ded k,k fgf jhj ded k,k\D
\B
Use your K-finger for the I key.\I
kkk kik kkk kik kkk iii kkk\D
kkk iii kkk iii kk ii kk ii\
kkk lid kkk hill kkk did kkk\
kkk kill kkk kid kkk like kkk\
kkk kiss kkk hide kkk fill kkk\D
Use your F-finger for the R key.\I
fff frf fff frf fff frf\D
fff rrr fff rrr ff rr ff rr\
fff rake fff rag fff her fff\
fff red fff read fff rage fff\
fff far fff red fff jar fff\D
fff fare fff rare fff rake fff\D
fff rid fff ire fff fair fff\D
Use your L-finger for the period.\I
lll l.l lll l.l lll l.l lll\D
lll ... lll ... ll .. ll .. l .\
lll adj. lll id. lll\
lll eg. lll i.e. lll\
The next key we are going to practice is the right shift key.

Whenever you want to capitalize a key on the left side, you must use the
right shift-key.  To do so, follow these steps:

	a.)  Without moving your first finger from the J-key, swing the
	     fourth finger of your right hand over to the SHIFT-key and
	     hold it down.

	b.)  Strike the key that you want to type with your left hand.

	c.)  Immediately bring your fourth finger back to the ;-key.\T
Don't look at your fingers!\I
;;; ;A; ;;; ;F; ;;; ;D; ;;; ;S;\D
;;; Dear ;;; Sir ;;;\D
;;; Fred ;;; Gail ;;; Alf ;;; Dale ;;;\D
;;; Ada ;;; Al ;;; Greg ;;;\
jjj Dr. jjj Sr. jjj Fr. jjj\
Let's try some (strange) sentences.\I
Sir, idle disks seek flags.\D
She sells seashells.\
Sailfish sail idle seas.\
She seeks a fig leaf.\
Red hair is like a fire.\D
Always double space after a period.\I
A free red jade is fake.  Girls like silk.\D
She seeks a safe reef, if she sails.  A gale is rare.\
Alf fed her egg salad.  Gail likes hash.\
*
*T4*
				LESSON T4\B
First a quick review:\I
jkl; fdsa ded fgf jhj k,k kik frf l.l\D
\B
Use your L-finger for the O-key.\I
lll lol lll ooo lll lol\D
lll log lll rod lll for lll\
lll load lll roll lll oleo lll\
Use your ;-finger for the P-key.\I
;;; ;p; ;;; ppp ;;; ;p; ;;;\D
;;; pad ;;; peg ;;; ape ;;;\
;;; poke ;;; pear ;;; peek ;;;\
;;; opera ;;; hope ;;; drape ;;;\
			The Left-Shift key.

To capitalize letters on the right-side of the keyboard:

	1.)  Move your A-finger to the LEFT-shift key and hold it down.

	2.)  Strike the key that you want to capitalize with your right hand.

	3.)  Immediately swing your A-finger back to its home position.\T
aaa Pi aaa Lord aaa Jill aaa\D
Try capitalizing each of the keys on the right-side:\I
Joe Kip Leif Peg Olaf Ira Heidi\D
Don't forget to use your right-shift key for letters on the left side:\I
a;a P.S. a;a I.R.S. a;a\D
Use your ;-finger for the ?-key.\I
;;; ;?; ;;; ??? ;;; ;?; ;;;\D
;;; He? ;;; She? ;;; I? ;;;\
Let's try some sentences.\I
Dad fell off a ladder.  Is he safe?\D
Always double space after a question mark.\I
Is he here?  Sal said he fell hard.\D
Did she see his fall?  Jake heard he is OK.\
I hope people keep off high ladders.\
*
*T5*
				 LESSON T5\B
As always, let's start with a review:\I
ade fgh ijk lop rs; ?.,\D
Again.\I
ade fgh ijk lop rs; ?.,\D
\B
Use your F-finger for the T-key.\I
fff ftf fff ttt fff ftf fff\D
ftf the ftf top ftf ate ftf\D
ftf three ftf often ftf there\D
The talk is that those three are threatening her.\D
Use your J-finger for the N-key.\I
jjj jnj jjj nnn jjj jnj jjj\D
jnj not jnj ton jnj one jnj\
jnj neither jnj opening jnj kneeling jnj\
No one has an interest in it.\
Use your ;-finger for the :-key.\I
;;; ;:; ;;; ::: ;;; ;:; ;;;\D
Always double space after a colon.\I
Dear Sirs:  Dear John:  Dear Alfred:\D
Dear Dr. Stone:  To Heathkit:\
			SPEED EXERCISES

From now on, I will be mixing speed exercises in with the lessons.  In the
drills that you have been doing, I make you keep practicing a line until
you get it right.  In a speed exercise, I will only display the text once.

What will be different is that I will be timing you.  From the time you type
the first letter of the line until you hit the final carriage return, my
stopwatch will be running.  When you finish, I will calculate your typing speed
and convert it to words per minute (WPM).  I will also count each of the
mistakes you make and display the total number of errors.

If you make a mistake, I will beep at you and light up the letter that you
should have typed in inverse video (a black letter on a white background).
Just keep going and try to make as few errors as possible.\T
Try this sentence:\I
Sarah has liked knitting all her life.\P
Try a little longer sentence.\I
She looked past her garden to the fields and longed to see the other side.\P
When you type a multi-line paragraph, you will have to hit the RETURN-key at
the end of each line.\I
All the sane people in this area sold their gold
right at the start.  The insane ones held their
gold and later it paid off.\P
One fine afternoon the king had an idea.  He
sent a letter to all the lords and ladies of
his land.  He asked for a great feast.  His
people prepared roasts.  His jester did a jig.
All the people left hoping to do it again.\P
*
*T6*
				LESSON T6\B
Let's review the letters we've already learned.\I
jkj fdf jlj fsf j;j faf kik ded frf\D
fgf jhj k,k l.l A;A F;F E;E\
lol ;p; JaJ :a: ftf jnj ;:;\
jug ton knot poison the neither often\D
\B
Use your F-finger for the B-key.\I
fff fbf fff bbb fff fbf fff\D
The B-key is the longest reach we've seen so far.  Let's try it again.\I
fff fbf fff bbb fff fbf fff\D
frf bar frf rib frf pub frf\
frf bring frf abort frf brother frf\
Use your J-finger for the U-key.\I
jjj juj jjj uuu jjj juj jjj\D
juj jug juj use juj hug juj\
juj tulip juj turn juj under juj\
Please pass the butter and salt, but not the pepper.\
Use your ;-finger for the /-key.\I
;;; ;/; ;;; /// ;;; ;/; ;;;\D
;/; n/a ;/; and/or ;/; left/right\
In this era of E.R.A., I hope he/she likes his/her job.\
He/she should bring his/her spouse at about noon or just before.\
Should I be here alone?  Is Bernie and/or Julie going to be here, too?\
Try your speed on some paragraphs:\I
All bills are to be paid in full.  If
there is no fee to be paid, return the
bill and put n/a in the total due part.\P
You should be aiming for 15 WPM.  (If you did better, work on accuracy.)\I
In baseball, bunting is a kind of hit.  But, bunting also
refers to a kind of bird and the stuff that is used in
flags.  English sure is a strange language.\P
*
*T7*
			     Lesson T7\B
First a review of the letters we've learned before:\I
juj ded kik frf lol fgf ;p; jhj\D
ftf jnj ftf jnj fbf juj ;?; l.l k,k\D
\B
Use your D-finger for the C-key.\I
ddd dcd ddd ccc ddd dcd\D
ddd cat ddd cup ddd can\
dcd duck dcd card dcd pack dcd\
dcd crate dcd scrap dcd trick dcd\
Use your J-finger for the M-key\I
jjj jmj jjj mmm jjj jmj jjj\D
jjj met jjj rim jjj map jjj\
jmj man jmj men jmj ham jjj\
jmj Mr. jmj Mrs. jmj Ms. jmj\
jmj number jmj stream jmj mankind jmj\
Use your ;-finger for the hyphen.\I
;;; ;-; ;;; --- ;;; ;-; ;;; ;-;\D
;;; one-third ;;; one-half ;;; three-fifths ;;;\
;;; part-time ;;; self-made ;;; all-American ;;;\
Let's try some sentences:\I
Peter Piper picked a peck of pickled peppers.\D
Motion pictures often depict macabre scenes.\D
Once upon a time, marriages lasted longer than mortgages.\D
There are three uses of the hyphen.  It can be used to combine two words:\I
She had on a bluish-green dress.  But, no one noticed.\D
To divide a word:\I
At macrame class last night, I made a hanging basket for the philo-
dendron in our dining room.\P
Or, to form a dash:\I
Fifteen dollars a month--measured in current dollars--is a good rate.\D
Let's try a speed drill on these sentences:\I
The clock ran out, signaling the end of
the second-half.  The game had been lost.\P
The paper just made an announce-
ment about a commotion at the
college.  Someone has just
produced a micro-organism in the
DNA-research lab.  It is a
special kind of bacteria that
consumes crude oil.  The talk is
that it is being patented for use
on oil spills at sea.\P
Hit the return key twice for blank lines:\I
Dear Mr. Mandrake:

All of us appreciated the fine performance of those magic
tricks.  Please arrange to come to another of our meet-
ings, if possible.  Perhaps our Christmas meeting?

Thanks,

Mrs. Carmichael\P
*
*T8*
			  LESSON T8\B
As always, we will start with a quick review\I
jfj dkd lsl a;a dcd jmj ;-; fbf juj\D
\B
Let's try some long words.\I
meteorology camera bituminous chimera phosphates\D
Use your S-finger for the W-key.\I
sss sws sss www sss sws sss\D
sss wet sss who sss was sss\D
sws who sws what sws when sws where sws\
knowledge whatever Wimbleton know-it-all\
How much wood could a woodchuck chuck if a
woodchuck could chuck wood?  A woodchuck
would chuck all the wood that a woodchuck
could chuck, if a woodchuck could chuck wood.\P
Use your J-finger for the Y-key.\I
jjj jyj jjj yyy jjj jyj jjj\D
jjj why jjj you jjj try jjj rye jjj\
jjj year jjj July jjj your jjj jury jjj\
Were your yard sales much better last year?\
Try your speed on this sentence:\I
Why are you typing so slowly?\P
Use your F-finger for the V-key.\I
fff fvf fff vvv fff fvf fff\D
fff vat fff eve fff vow fff\D
fvf vine fvf dove fvf ever fvf very fvf\D
driven verticle advent ventrical\
What a fine vineyard you have.\
Do you intend to play adventure every night?\
			THE BACKSPACE

Most of the programs that you use will allow you to correct your mistakes by
using the BACKSPACE and/or DELETE keys.  These keys will generally delete the
previous character that you typed.  (This feature is one of the principal
advantages of a word-processing system over a conventional typewriter.)

I refuse to accept either of these keys during a drill pattern.  (You should
keep practicing until you get it right!)  But, I will accept either a BACK-
SPACE or a DELETE during a speed drill.  (I will remove the white error
markers but I still count it as an error in my totals.)

If you do chose to use the DELETE or BACKSPACE keys, hit the key with your
;-finger and immediately return your fingers to the home position.\T
Let's try our speed on some nursery rhymes!\I
Mary had a little lamb
Its fleece was white as snow
And every where that Mary went
The lamb was sure to go.\P
Jack and Jill went up a hill to fetch a pail of water.
Jack fell down and broke his crown and Jill came tumbling after.\P
Little Miss Muffet sat on a tuffet
Eating her curds and whey.
Along came a spider
Who sat down beside her
And frightened Miss Muffet away.\P
Hey, diddle diddle--
The cat and the fiddle
The cow jumped over the moon.
The little dog laughed to see such sport,
And the dish ran away with the spoon.\P
*
*T9*
			    LESSON T9\B
First, a review.\I
a;a sls dkd fjf sws jyj fvf dcd jmj ;-;\D
\B
Notice that the only letters left to go are the Q, X, and Z!\I
abcdefghijklmnoprstuvwy\D
Use your A-finger for the Q-key.\I
aaa aqa aaa qqq aaa aqa aaa\D
aaa quit aaa quad aaa quip aaa\
lacquer inquiry squirt quart\
quail quiver inquest marquis\
Use your S-finger for the X-key.\I
sss sxs sss xxx sss sxs sss\D
sss ax sss ox sss vex sss wax xxx\
examine ex-wife excellent boxer sixteen\
exactly sphinx oxygen except thorax\
Use your A-finger for the Z-key.\I
aaa aza aaa zzz aaa aza aaa\D
aaa adz aaa azo aaa coz aaa\
quiz jazz quartz zinc dozen\
oxidize squeeze azimuth zoology\
The big event!!!!!!!!!!!!!!!!!!\I
abcdefghijklmnopqrstuvwxyz\D
zyxwvutsrqponmlkjihgfedcba\
Let's try some sentences:\I
A dozen zebras were grazing quietly nearby.\D
The zeppelin zigzagged quickly from the horizon up to the zenith.\D
Never trust a quack doctor who cannot distinquish oxygen from nitrogen.\D
Imagine having a sextet of sexagenarian sextons?\D
Remember when queer used to mean zany?\
Quartz crystal watches were at one time extremely expensive.\
Let's try a sentence that contains every letter of the alphabet.\I
A quick brown fox jumped over the lazy dogs.\D
Again,\I
A quick brown fox jumped over the lazy dogs.\D
See how fast you can type it this time:\I
A quick brown fox jumped over the lazy dogs.\P
Again,\I
A quick brown fox jumped over the lazy dogs.\P
*
*T10*
			      LESSON T10\B
Let's review the entire alphabet before starting the number keys.\I
abcd efg hijk lmnop qrs tuv wx yz\D
\B
Once more\I
abcdefghijklmnopqrstuvwxyz\D
Use the shift key for each letter (Do not use the CAPS LOCK key)\I
ABCDEFGHIJKLMNOPQRSTUVWXYZ\D
Now, review the punctuations that you've had.\I
l;l l:l k,k l.l ;/; ;?; :?: ;-;\D

			NUMERIC KEYS

The terminal has two sets of numeric keys.  One set--directly above the
alphabetic keys--conforms to the standard for typewriter keyboards.  The other
set--to your right--resembles a calculator keypad.  In this typing series we
will be concerned only with the standard numeric keys on the main keyboard.
(If you would like to learn to touch type on a numeric keypad, use the N-series
lessons instead.)

NOTE - not all terminals have the numeric keys in a separate keypad

The numeric keys, like all the keys you will be learning from now on, vary
somewhat from machine to machine.  The 2 through 0 keys are always in exactly
the same place on all typewriter keyboards.  (On keypunch machines and some
terminals, however, they are located over the U, I, O, J, K, L, M, comma and
period keys.  We will not be concerned with these layouts in this series.)
Even if a typewriter or terminal has the standard 2 through 0 keys, it may not
have a 1 key.  If it does, the 1 will always be next to the 2.  If it does not,
you will have to use the L-key.\T
Let's start by using the 1-key, since we have one.  (Use your A-finger.)\I
aaa a1a aaa 111 aaa a1a\D
a1q qa1 qz1 az1 aq1 a1z\
111 and 111 ate 111 any 111\
If 11 men each catch 11 fish in 11 days, how many fish were caught?\
Use your S-finger for the 2-key.\I
sss s2s sss s2s sss s2s\D
sss s2w sss 2xw sss w2x sss\
222 saw 222 was 222 wet 222\
The 2 men were 2 late 2 catch the 2 PM train.\
Use your D-finger for the 3-key.\I
ddd d3d ddd d3d ddd d3d ddd\D
ddd d3e ddd d3c ddd e3c ddd\
333 did 333 cat 333 eat 333\
1 plus 2 is 3.  11 plus 22 is 33.  111 plus 222 is 333.\
The last number we will practice today is the 4-key.  (Use your F-finger.)\I
fff f4f fff f4f fff f4f\D
fff f4r fff 4vr fff 4vr fff\
444 for fff rat 444 vet 444\
Flight 423 leaves from gate 42 at 4:24.\
As the 3 musketeers say: 1 4 all, and all 4 1.\
If 1/4 plus 2/3 is 11/12, what is 1/2 plus 1/3?\
Try your speed on this line:\I
Our team won 1st, 2nd, and 3rd place at the 12th annual outing.\P
As we stated earlier, many typewriters do not have a 1 key.  Let's practice
using the L-key as a 1, so you can use any kind of typewriter.\I
One dozen is l2.  A gross is l2 dozen or l44.\D
In both octal and decimal, ll times ll is l2l.  And, 3 minus 4 is -l.\
But in octal, l2 is not divisible by 3.\
*
*T11*
			       LESSON 11\B
Let's review the numbers that you have already learned.\I
a1a s2s d3d f4f 234 413\D
f4r d3e s2w a1q az1 sx2 dc3 fv4\D
\B
Use your J-finger for the 7-key\I
jjj j7j jjj j7j jjj j7j jjj\D
jjj j7u jjj 7um jjj u7m jjj\
777 map 777 jug 777 rum 777\
Is flight number 377 for Florida a 707, a 727 or a 747?\
It is a 727 with 4 stops.  With all those stops it takes almost 7 hours.\
Use your K-finger for the 8-key.\I
kkk k8k kkk k8k kkk k8k kkk\D
kkk k8i kkk 8,i kkk ,i8 kkk\
888 kick 888 sink 888 keep 888\
Agent 88 was supposed to check in at 8:14.  She is 38 minutes late.\
Her team was assigned to zone 8 of quadrant 828.  Send 8 more agents.\
Use your L-finger for the 9-key.\I
lll l9l lll l9l lll l9l lll\D
lll 9.o lll o9. lll l9. lll\
999 Jr. 999 log 999 old 999\
Oh, 99 bottles of beer on the wall, 99 bottles of beer.\
If 9 of us take 9 each, there will still be 18 left for the song.\
Use your ;-finger for the 0-key.\I
;;; ;0; ;;; ;0; ;;; ;0; ;;;\D
;;; ;0p ;;; /0p ;;; 0/p ;;;\
000 a/c 000 pup 000 me? 000\
Dear Sirs:  The 10:00 meeting on March 10 has been postponed until 10:30.\
The 10:30 meeting was moved to 11:00 in Room 302.\
But, Room 302 can only hold 10 people.  We will need Conference Room 10.\
Let's try some paragraphs.\I
Zip codes are arranged so that the first 3 digits
designate the regional office and the last 2
digits designate the local branch.  The numbering
is roughly east to west.  That is, numbers
starting with 0 are in New England, numbers
starting with 1 are the New York area, etc.
There are notable exceptions to this rule,
however.  The Virgin Islands are south of
Florida, but their Zip Codes start with 00.\P
The new nine digit zip codes have upset quite a
few people.  It was bad enough being referred to
as 73218.  But now, we will have to remember
numbers like 73218-4208.  The worst hit will be
the companies whose mailing list programs were
poorly designed.  Those unstructured programs
will be very difficult to change.\P
*
*T12*
			Lesson T12\B
Let's review the numbers that you have learned so far.\I
j7j f4f k8k d3d l9l s2s ;0; a1a\D
4f4 7j7 3d3 8k8 2s2 9l9 1a1 0;0\
\B
Use your F-finger for the 5-key.\I
fff f5f fff 555 fff f5f fff\D
f5f f54 f5f t5g f5f t5r f5f\
f5f five f5f two f5f four f5f\
f5f 453 f5f 585 f5f 475 f5f\
The 5 of us each carried 50 pound packs all 45 miles of the trip.\P
And now, the longest reach of all!  Use your J-finger for the 6-key.\I
jjj j6j jjj 666 jjj j6j jjj\D
j6j June j6j much j6j hum j6j\
j6j y6n j6j u6m j6j h76 j6j\
j6j 4567 j6j 7654 j6j 6754 j6j\
The open parenthesis is the shift of the 9-key.  (Use your L-finger).\I
lll l(l lll ((( lll l(l lll\D
l(l (.l l(l 9(9 l(l\D
l(l loop l(l oil l(l only l(l\
The close parenthesis is the shift of the 0-key.  (Use your ;-finger).\I
;;; ;); ;;; ;); ;;; ;);\D
;;; (.) ;;; (.) ;;; (,) ;;;\
;); pole ;); loop ;); pile ;);\
You (the buyer) should ask him (the seller) for the price (of the goods).\D
If (X-5) / (X-6) is 56, then what is (X/5) - (X/6)?\D
1 2 3 4 5 6 7 8 9 10\D
Try your speed on this song.\I
1 little, 2 little, 3 little Indians,
4 little, 5 little, 6 little Indians,
7 little, 8 little, 9 little Indians,
10 little Indian boys.\P
If we want to catch the 6:15 flight to Phoenix (which is the
non-stop), we will have to leave by 5:00 at the latest (in
case we run into traffic).  Otherwise, we will have to take
the 6:45 flight (which makes 5 stops).\P
Use the main keyboard keys.  Don't cheat and use the auxilliary keypad!\B
Try entering straight numbers: \I
423 475 925 235 295 175 650\D
\B
598 693 602 672 315 604 587 307\D
12.00 67.50 99.95 38.75 19.99\
Now let't try for some speed.\I
353 648 604 592 468 501 296\P
3574
1937
2586
1904
1837
9003
7283
6745\P
*
*T13*
			Lesson T13

There is no Lesson 13!  Don't you know that 13 is an unlucky number?

If you have completed Lessons T1 through T12, then you are now ready
to call yourself a touch typist.  You have learned to touch type all
of the keys which are standardized!  You can now begin the SPEED
series of lessons if you would like.  (If you come across a punctua-
tion symbol which you have not learned, simply look for it.  Use the
appropriate finger for the shifted numeric keys.  Use your ;-finger
for all the keys on the right-hand side.)

We will practice touch typing on the H89/Z89/H19/Z19 layout for the remaining
lessons.\T
*
*T14*
			    Lesson 14\B
Use your ;-finger for the apostrophe.\I
;;; ;'; ;;; ''' ;;; ;'; ;;;\D
\B
;'; it's ;'; 'till ;'; won't ;';\D
;'; 'tis ;'; isn't ;'; 'tis too ;';\
What's this I've got?  Isn't this yesterday's paper?  Where's today's?\
Can't you find anything?  It's right next to Dad's chair.\
Shift the apostrophe for the quote key.\I
;;; ;"; ;;; """ ;;; ;"; ;;;\D
;"; "." ;"; ":" ;"; "," ;";\
"What was that I saw you take from the teacher desk?" asked Tom.\
"It's the answers to tomorrow's quiz", answered Suzy.\
"If you promise not to tell," she continued, "I'll give you a copy."\
Use your A-finger for the exclamation point.\I
aaa a!a aaa !!! aaa a!a aaa\D
a!a Ah! a!a What! a!a Oh! a!a\
Always double space after an exclamaion point.\I
Tomorrow's quiz!  What if we get caught?  We'll be expelled!\D
He'll never suspect a thing!  We'll get some answers wrong to fool him.\
*
*T15*
			      Lesson T15\B


In this lesson we will be practicing the special symbols which you will need
for BASIC or other programming languages.  I won't give you too much practice
with these symbols right now.  (You should be able to get plenty of exercise by
simply typing in programs.)\T
\B
Use your ;-finger for the equals key.\I
;;; ;=; ;;; ;=; ;;; ;=; ;;;\D
;=; -=- ;=; '=' ;=; :=: ;=;\
;=; X=2 ;=; Y=3 ;=; Z=0 ;=;\
Use your K-finger for the asterisk key.\I
kkk k*k kkk k*k kkk k*k kkk\D
k*k 3*2 k*k 5*6 k*k 9*7 k*k\
k*k i*i k*k *,* k*k 8*8 k*k\
Use your ;-finger for the plus sign.\I
;;; ;+; ;;; ;+; ;;; ;+; ;;;\D
;+; 2+4 ;+; 7+5 ;+; 8+0 ;+;\
;+; +=+ ;+; -+- ;+; /+/ ;+;\
Use your L-finger for the greater-than key.\I
lll l>l lll l>l lll l>l lll\D
l>l X>3 l>l Y>7 l>l Z>0 l>l\
l>l >>> l>l 9>9 l>l .>. l>l\
Use your K-finger for the less-than key.\I
kkk k<k kkk k<k kkk k<k kkk\D
k<k X<0 k<k Y<2 k<k Z<8 k<k\
k<k <.> k<k >.< k<k <<< k<k\
Use your J-finger for the up-arrow key.\I
jjj j^j jjj ^^^ jjj j^j jjj\D
j^j X^2 j^j Y^3 j^j Z^4 j^j\
j^j <^> j^j .^. j^j "^" j^j\
Try entering this BASIC program:\I
10 LET x=10
20 LET y=20
30 PRINT x+y/3
40 PRINT y/x*5
50 STOP\P
And another:\I
10 REM Program to find square roots with using ^.5 feature
20 INPUT "What number do you want the square root of? ";s
30 x = 2
40 y = s/x
50 x = (x+y)/2
60 IF ABS(x^2 - s) > s/1000 THEN 40
70 PRINT "The square root of ";s;" is ";x
80 STOP\P
Press down the CAPS LOCK key to simplify typing in this BASIC program:\I
100 REM PROGRAM TO SOLVE QUADRATIC EQUATION
125 PRINT "ENTER THE VALUES OF A, B, AND C WHERE:"
150 PRINT
175 PRINT "AX^2 + BX + C = 0"
200 INPUT A,B,C
210 IF A = 0 THEN 400
225 D = B^2 - 4*A*C
250 IF D < 0 THEN 500
275 PRINT "ONE ROOT IS: ";-B+SQR(D)/2/A
300 PRINT "THE OTHER IS: ";-B-SQR(D)/2/A
325 STOP
400 PRINT "NOT A QUADRATIC.  TRY AGAIN."
425 GOTO 100
500 PRINT "COMPLEX ROOTS.  TRY AGAIN."
525 GOTO 125\P
*
*T16*
			      Lesson T16


In this lesson we will be practicing the shifted numeric keys on the
Heath/Zenith keyboard.  I will only be giving you practice in the keystroke
motions.  Very few sentence drills or speed exercises are included, since these
keys are used so infrequently.

If you are typing something which includes one of these special characters and
you cannot remember where a key is, look.  But, always make sure to hit the key
with the correct finger.  (If you do use the key often, you will eventually
learn where it is without looking.)  Since these keys are used infrequently and
are in different places on most other keyboards or are totally missing, speed
is not important.\T
Use your S-finger for the at-sign.\I
sss s@s sss s@s sss s@s sss\D
s@s at@ s@s w@x s@s S@w s@s\
s@s wax s@s mix s@s @we s@s\
Use your D-finger for the pound-sign (also called the number-sign).\I
ddd d#d ddd d#d ddd d#d ddd\D
d#d d#e d#d 3#c d#d #c# d#d\
d#d cat d#d dog d#d eat d#d\
Use your F-finger for the dollar-sign.\I
fff f$f fff f$f fff f$f fff\D
f$f r$v f$f v$4 f$f 4$r f$f\
f$f rave f$f fare f$f $10.00 f$f\
Joe keeps cryptic inventory bills like:  4# @ $5.00/# or 6# @ $4.50/#.\D
Use your F-finger for the percent sign as well.\I
fff f%f fff f%f fff f%f fff\D
f%f 12% f%f 10% f%f 20% f%f\
f%f two f%f ran f%f bug f%f\
If a $25.00 item is sold at a 10% discount, it will cost $22.50.\
But, a 10% markup on a item selling for $22.50 is only $24.75!  How come?\
Use your J-finger for the ampersand.\I
jjj j&j jjj j&j jjj j&j jjj\D
j&j 2&4 j&j 9&5 j&j 7&7 j&j\
j&j you&me j&j he&she j&j M&M j&j\
				THE END

You have now completed the T-series of these lessons.  If you have not already
done so, you should now start the N-series or S-series.

There are a few keys which we have not studied.  If you decide to touch-type
these keys, use the closest finger.  Thus, the ESC, TAB, CAPS LOCK, and SCROLL
keys use the A-finger.  And, the keys to the far right (BACKSPACE, DELETE, LINE
FEED, RETURN, }, {, etc.) use the ;-finger.  The upper keys (f1, f2, etc.) are
not usually touch typed as the reach is too far.  If you can, fine.

The CONTROL and REPEAT keys are difficult to touch type, but are treated like
the SHIFT keys whenever possible.  For example, to REPEAT an exclamation point,
hold the REPEAT key down with your ;-finger and then hit the ! with your A-
finger.  Certain command sequences, such as Control/S, are hard to do this way.
Many people simply hold the CONTROL-key down with their A-finger and then hit
the other key with whatever finger is convenient (usually the F-finger in this
case).\T
*
*N1*
			Numeric Keypad Lessons

The N series lessons are provided for practice with the numeric keys available
on the H89/H19 terminal.  You do not need to know how to touch type on the
standard keyboard in order to learn touch typing on a calculator keypad.  So,
you can begin this series right away.

When entering numeric values, accuracy is usually more important than speed.
Take these lessons very slowly.  Speed will come naturally later.

As with the standard keypad, you must start in the HOME position.  Place the
first three fingers of your right hand over the 4, 5, and 6 keys of the keypad.
(Your thumb and fifth finger are not used.)  Your fingers should be poised just
over the keys gently brushing them.  Use the thumb or any finger of your left
hand for other keys, such as the SPACE bar.

After entering each line, hit the ENTER key with the 6-finger (the third finger
of your right hand).  Immediately return your finger to the 6 key.  It is very
important that you bring the finger back without looking.\T
Use your third finger only.\I
666666\D
Use your second finger for the 5.\I
6565656\D
Use your first finger for the 4.\I
666444555444666\D
Now let's try several lines.\I
666444666
444555666
555444555
666444666
646464646
656565656
445566555
456456456\P
Use your second finger for the period.\I
555...555\D
5.54.45.56.6\
444.555
45.56.6
64.65.4
54.65.4\P
445566.654
654456.546
546546.564
554466.645
555444.666\P
Use your first finger for the 1-key.\I
444111444.444111444\D
111.444
414.141
456.546
415.164
541.146\P
Now, let's review the keys we've learned.\I
444555666111...555444666111\D
414.564
546.145
546.145
644.146
615.645
564.145
546.164
111.555
514.651\P
*
*N2*
First, let's review the keys from lesson 1.\I
444.555.666.111.6541.6541\D
Use your 5-finger for the 2 key.\I
555222555.525.525.525\D
45.25
52.52
62.62
22.22
51.12
12.52
24.42\P
Use your 6-finger for the 3 key.\I
666333666.636.636\D
456.123
321.654
666.333
323.353
343.313
353.363
313.434\P
12.33
45.33
65.35
12.35
65.25
25.63
43.53
13.36
34.31\P
Use your 4-finger for the zero.\I
444000444.401.410\D
410.020.030.040.060.104\D
12.00
23.00
51.50
46.25
54.00
13.04\P
Use your 5-finger for the 8-key.\I
555888555.852.258\D
585.080.808.818.282\D
81.05
84.80
88.88
58.28
80.18
28.38\P
Use your 6-finger for the 9-key.\I
666999666.393.696\D
595.989.696.393.295\D
.91
.90
.94
.95
.96
.93
.90
.95\P
And, the last number is 7. (Use your 4-finger for it.)\I
444777444.0147.7410\D
767.737.797.727.707.717\D
1234567890.1234567890\D
17.19
71.70
19.37
57.07
71.37
27.72
37.73
76.67
45.17
70.07\P
75856
87237
21570
24870
47258
21573
21573
21584
35827\P
*
*N3*
First, let's review all the numbers.\I
1234567890.0987654321\D
12.34.56.78.90.10.29.38.47.57\D
123.654
212.658
908.000
285.080
288.381
398.813
286.187
924.156
684.028
354.459
321.840\P
12345
35840
25874
93682
71489
31265
97824
28617
39715
17935
28460
52846
28469\P
1.00
2.05
3.50
4.52
5.81
6.95
7.00
8.45
9.50\P
879.359
286.498
357.159
654.852
159.357
571.392
284.293
231.879\P
100.200
258.246
369.741
123.987
582.714
239.900
273.194
372.973\P
Use any finger of your left hand for the SPACE bar.\I
111 222 333 444 555 666 777 888 999 000\D
123 654 879 264
128 364 928 187
987 234 681 287
357 159 671 077
350 950 137 940
320 487 364 197\P
82.01 35
28.50 12
50.00 79
40.25 37
82.50 19
99.95 61
12.95 87
40.00 55
64.50 99\P
*
*S1*
			SPEED PRACTICE SERIES

The S series of lessons is designed to help you improve your typing speed
and accuracy.  It is assumed that you have already learned how to touch
type either from a previous course in touch typing or from the T series of
these lessons.

You can use this series even if you do not know how to touch type.  But, it is
recommended that you at least learn to touch type most of the letters of the
alphabet before starting this series.  When you encounter a letter or symbol
which you have not learned, you will have to look.  This is a very bad habit to
get into and is hard to break.  (You needn't worry if you only need to glance
down for unusual keys, like the dollar sign.)\T
			   RULES OF THE GAME

I will display a paragraph on the screen.  You should then type the entire
paragraph as quickly and as accurately as possible.   As you type each
character, I will immediately check it for accuracy.  If it was right, I won't
do anything.  But, if you made a mistake, I will beep and write that letter in
inverse video (a black character on a white background).  You can ignore the
error and continue going; or, you can backup and correct it with the DELETE
or BACKSPACE keys.  (I will still count it as an error though.)

I will also be timing you.  From the time you type the first character until
you hit the final carriage return, my stop watch will be going.  At the
end of the paragraph, I will tell you your rating (in words-per-minute).

If you made too many mistakes, try the next paragraph slower.  If you made no
mistakes or only one or two, try the next one faster.\T
First, a quick warm-up.\I
The quick brown fox jumped over the lazy dogs.\P
Once more:\I
The quick brown fox jumped over the lazy dogs.\P
Don't forget to hit the return key twice for blank lines.\I
Dear Sirs:

I have just purchased a Heathkit H89 computer system and would
like to order two boxes of diskettes for it.  This system uses
5 1/4 inch, hard-sectored, ten-sector, single-sided, single-
density diskettes.

Enclosed is my check for $45.00.  Please rush this order, as I
can not use my system before they arrive.

Sincerely,

Mr. Smith\P
Dear Sirs:

Thank you for sending the diskettes so promptly.  How-
ever, the diskettes which you sent are for soft-sectored
drives.  As I stated in my original letter my system
accepts only ten-sector, hard-sectored diskettes.

I will return these two boxes as soon as I receive the
correct ones.

Sincerely,

Mr. Smith\P
Dear Mr. Smith:

Thank you for informing us that the diskettes which you pur-
chased from us are not satisfactory.  We are sorry for the
inconvenience you have been caused in this transaction.

We shall be glad to replace the diskettes you now have or to
allow you to select a different brand.  If you will let us know
your wishes we shall be glad to give the matter our immediate
attention.

We hope you will give us the opportunity to prove to you that
this incident is most unusual and that we do strive to render
to our customers an efficient and courteous service at all
times.\P
*
*S2*
			     Lesson S2


In this lesson we will practice some quotes by some famous (and not
so famous) people.\T
Marcus Aurelius\I
A man can live well even in a palace.\P
Ralph Waldo Emerson\I
My chief want in life is someone who shall make me do what I can.\P
Elizabeth Barrett Browning\I
No man can be called friendless when he has God and the
companionship of good books.\P
Ralph Waldo Emerson\I
I like the silent church before the service begins better than any preaching.\P
George Washington\I
True friendship is a plant of slow growth.\P
Aristotle\I
There is a foolish corner in the brain of the wisest men.\P
Goethe\I
Tell me what you are busy about, and I will tell you what you are.\P
Gelett Burgess\I
If in the last few years you haven't discarded a major opinion or
acquired a new one, check your pulse.  You may be dead.\P
James B. Conant\I
Democracy is a small hard core of common agreement, surrounded
by a rich variety of individual differences.\P
Albert Einstein\I
I never think of the future.  It comes soon enough.\P
Harry S. Truman\I
Men often mistake notoriety for fame, and would rather be
remarked for their vices than not be noticed at all.\P
Will Rogers\I
I could study all my life and not think up half the amount
of funny things they can think of in one session of Congress.\P
Ralph Waldo Emerson\I
Hospitality consists in a little fire, a little food and an immense quiet.\P
H. L. Mencken\I
Puritanism is the haunting fear that someone, somewhere, may be happy.\P
William James\I
When you have to make a choice and don't make it, that is in itself a choice.\P
James Holt McGravran.\I
There is a way of transferring funds that is even faster
than electronic banking.  It is called marriage.\P
Woody Allen\I
Showing up is 80 percent of life.\P
Robert Frost\I
A poem begins in delight and ends in wisdom.\P
Louis Pasteur\I
When I approach a child, he inspires in me two sentiments:  tenderness
for what he is, and respect for what he may become.\P
*
*S3*
			    Lesson S3

In this lesson you will be given several excerpts from the classics.
Take your time and type them carefully.\T
A Christmas Carol, Stave One, Marley's Ghost\I
Now, it is a fact, that there was nothing at all par-
ticular about the knocker on the door, except that it
was very large.  It is also a fact, that Scrooge had
seen it, night and morning, during his whole residence
in that place; also that Scrooge has as little of what
is called fancy about him as any man in the city of
London, even including--which is a bold word--the
corporation, aldermen, and livery.  Let it also be
borne in mind that Scrooge had not bestowed one
thought on Marley, since his last mention of his
seven year's dead partner that afternoon.  And then
let any man explain to me, if he can, how it happened
that Scrooge, having his key in the lock of the door,
saw in the knocker, without its undergoing any inter-
mediate process of change--not a knocker, but Mar-
ley's face.\P
Gulliver's Travels, Chapter One, A Voyage to Lilliput\I
When I awaked it was just daylight.  I attempted to rise, but I
found my arms and legs were strongly fastened on each side to
the ground; and my hair, which was long and thick, tied to the
ground in the same manner.  I likewise felt several slender
ligatures across my body, from my armpits to my thighs.  I
could only look upward; the sun began to grow hot, and the
light offended my eyes.  I heard a confused noise about me;
but in the posture I lay could see nothing except the sky.  In a
little time I felt something alive moving on my left leg,
which, advancing gently forward over my breast, came almost up
to my chin; when bending my eyes downward as much as I could, I
perceived it to be a human creature not six inches high, with a
bow and arrow in his hands, and a quiver at his back.  In the
mean time I felt at least forty more of the same kind (as I
conjectured) following the first.\P
Treasure Island, Chapter IV, "The Sea Chest", by Stevenson.\I
I lost no time, of course, in telling my mother all that
I knew, and perhaps should have told her long before,
and we saw ourselves at once in a difficult and dangerous
position.  Some of the man's money--if he had any--was
certainly due to us; but it was not likely that our
captain's shipmates, above all the two specimens seen by
me, Black Dog and the blind beggar, would be inclined to
give up their booty in payment of the dead man's debts.
The captain's order to mount at once and ride for Dr.
Livesey would have left my mother alone and unprotected,
which was not to be thought of.  Indeed, it seemed
impossible for either of us to remain much longer in the
house:  the fall of coals in the kitchen grate, the very
ticking of the clock, filled us with alarms.\P
Treasure Island, Chapter IV, "The Sea Chest", by Stevenson.\I
The neighborhood, to our ears, seemed haunted by
approaching footsteps; and what between the dead
body of the captain on the parlor floor, and the thought
of that detestable blind beggar hovering near at hand,
and ready to return, there were moments when, as the
saying goes, I jumped in my skin for terror.  Something
must speedily be resolved upon; and it occurred to us at
last to go forth together and seek help in the neighbor-
ing hamlet.  No sooner said than done.  Bareheaded as we
were, we ran out at once in the gathering evening and
the frosty fog.\P
*
*S4*
		       Lesson S4


In this lesson you will be given several soliloquies from
Shakespeare's plays.  The spelling and punctuation are
quite hard.  Take your time and type them carefully.\T
Romeo and Juliet, Act II, Scene II (Capulet's Garden).\I
But, soft! what light through yonder window breaks?
It is the east, and Juliet is the sun!--
Arise, fair sun, and kill the envious moon,
Who is already sick and pale with grief,
That thou her maid art far more fair than she:
Be not her maid, since she is envious;
Her vestal livery is but sick and green,
And none but fools do wear it; cast it off.--
It is my lady; O, it is my love!
O, that she knew she were!--
She speaks, yet she says nothing:  what of that?
Her eye discourses, I will answer it.--
I am too bold, 'tis not to me she speaks:\P
Two of the fairest stars in all the heaven,
Having some business, do entreat her eyes
To twinkle in their spheres till they return.
What if her eyes were there, they in her head?
The brightness of her cheek would shame those stars,
As daylight doth a lamp; her eyes in heaven
Would through the airy region stream so bright
That birds would sing, and think it were not night.--
See how she leans her cheek upon her hand!
O, that I were a glove upon that hand,
That I might touch that cheek!\P
Julius Caesar, Act III, Scene II (The Forum).\I
Friends, Romans, countrymen, lend me your ears;
I come to bury Caesar, not to praise him.
The evil that men do lives after them;
The good is oft interred with their bones;
So let it be with Caesar:  The noble Brutus
Hath told you Caesar was ambitious:
If it were so, it was a grievous fault;
And grievously hath Caesar answer'd it.
Here, under leave of Brutus and the rest,--
For Brutus is an honourable man;
So are they all, all honourable men,--
Come I to speak in Caesar's funeral.
He was my friend, faithful and just to me;
But Brutus says he was ambitious;
And Brutus is an honourable man.\P
He hath brought many captives home to Rome.
Whose ransoms did the general coffers fill:
Did this in Caesar seem ambitious?
When that the poor have cried, Caesar hath wept:
Ambition should be made of sterner stuff:
Yet Brutus says he was ambitious;
And Brutus is an honourable man.
You all did see that on the Lupercal
I thrice presented him a kingly crown,
Which he did thrice refuse:  was this ambition?
Yet Brutus says he was ambitious;
And, sure, he is an honourable man.\P
I speak not to disprove what Brutus spoke,
But here I am to speak what I do know.
You all did love him once,--not without cause:
What cause withholds you, then, to mourn for him?
O judgement, thou art fled to brutish beasts,
And men have lost their reason!--Bear with me;
My heart is in the coffin there with Caesar,
And I must pause till it come back to me.\P
The Merchant of Venice, Act IV, Scene I (A Court of Justice).\I
The quality of mercy is not strain'd;
It droppeth as the gentle rain from heaven
Upon the place beneath: it is twice bless'd;
It blesseth him that gives and him that takes:
'Tis mightiest in the mightiest; it becomes
The throned monarch better than his crown;
His sceptre shows the force of temporal power,
The attribute to awe and majesty,
Wherein doth sit the dread and fear of kings;\P
But mercy is above this scepter'd sway,--
It is enthroned in the heart of kings,
It is an attribute to God himself;
And earthly power doth then show likest God's
When mercy seasons justice.  Therefore, Jew,
Though justice be thy plea consider this--
That in the course of justice none of us
Should see salvation: we do pray for mercy;
And that same prayer doth teach us all to render
The deeds of mercy.  I have spoke thus much
To mitigate the justice of thy plea;
Which if thou follow, this strict court of Venice
Must needs give sentence 'gainst the merchant there.\
*
*
END_OF_THE_FILE_TYPIST
main "$@"
