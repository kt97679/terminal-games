#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev

# TET85 (TETRIS) written in pure bash
#
# The original is TET85.SAV of the disk image rk6.dsk: "GAME BY PAJITNOV A.L.", "(C) ВЦ АН СССР. 1985" - a
# Tetris of the Computing Centre of the USSR Academy of Sciences, in English, written in Pascal for RT-11 and
# a VT52. Its source is lost; this version is its machine code read back routine by routine (tet85/tools/
# README.md), the routines named by their addresses. The game has no clock: it measures the terminal line at
# the start, and a piece falls a row each so many character-times after the line has sent the screen's last
# change - so the screen's time on a 4800-baud line is counted here too, and the speed is the original's. With
# -o the screen goes out as the original's did: at the line's pace, the cursor seen, the program held up by
# the line, the keys taken at its two looks a row. By default it is smoothed: each change drawn at once (only
# what differs), the cursor hidden but where you type, the keys taken as they are typed, and in a game only the
# fall's own line time waited for - its rows evenly spaced, at the original's pace.
#
# A piece falls in a glass ten cells wide and twenty deep; a full row goes, the rows over it come down. A piece
# costs a point for every row it falls by itself and brings 25 + 3 x the level where it lands; looking ahead at
# the next one costs 5 a piece. Five full lines more than ten for each level so far - the next level, faster.
#
# Keys: 7 (or the left arrow) - left, 9 (or the right arrow) - right, 8 (or the up arrow) - turn, 5 or space
# (or the down arrow) - drop, 4 - faster (the next level), 1 - look ahead on and off, 0 - erase the help. At
# the start the level, 0-9; after a game your name for the table of the 20 best (TET.DAT, here ~/.tet85) and
# "ONCE MORE? (Y/N)" - both typed into a line and ended with Return, as RT-11 took them (and so is the next
# game's level). Ctrl-Z suspends, Ctrl-C quits.

set -u
export LC_ALL=C

usage() {
    echo "usage: $0 [-o] [-b baud] [-h]"
    echo "  -o        the original's way: the screen at the line's pace, the cursor seen, the keys taken twice"
    echo "            a row (by default: each change drawn at once, smoothly, the keys taken as typed)"
    echo "  -b baud   the terminal line's speed: 4800 (the default, the DVK's), 9600, ...; 0 - no limit (the"
    echo "            game's pace then the 4800-baud line's)"
    echo "keys: 7 / left - left, 9 / right - right, 8 / up - turn, 5 / space / down - drop, 4 - faster,"
    echo "      1 - look ahead, 0 - erase the help; Ctrl-C quits"
    exit 0
}

declare -i BAUD=4800 ORIG=0
while getopts ":ob:h" opt; do
    case $opt in
        o) ORIG=1 ;;
        b) [[ $OPTARG =~ ^[0-9]{1,6}$ ]] || usage; BAUD=10#$OPTARG ;;
        *) usage ;;
    esac
done

# For tests: TET85_TEST=1 runs the program on a script from stdin instead of the keyboard, and prints its
# output as the VT52 got it, with \037 at every look at the keyboard that does not wait (tet85/tools/
# tet85orig.py runs the original the same way). Lines: "t i c" the key (its code) typed at the i-th look; "k c"
# a key typed when a .TTYIN that waits needs one; "D b0 ... b399" TET.DAT's bytes; "e i" stop at the i-th look.
# The table written goes out as a line "\036D b0 ... b399".
TEST=${TET85_TEST:-0}
HOF_FILE=${HOME:-.}/.tet85

declare -a CHR=()
init_chr() { local -i n; local h; for ((n = 1; n < 256; n++)); do printf -v h '%02x' $n; printf -v 'CHR[n]' "\\x$h"; done; }

# ---------------------------------------------------------------------------------------------------------
# The program's words, by their offsets from its globals' base: LEVEL 1332, N 1240 (the fall's wait,
# character-times: 275 - 30 x the level), SCORE 1334 (a word: 0..65535, shown as such), LINES 1346, SHAPE
# 1242 (1-19), NEXT 1244, X 1250, Y 1252 (the piece's centre; y grows downwards), LANDED 1254, LOOK 1246 (look
# ahead), SEED 14450. The glass F[22x+y] (530): x 0-11, y 0-21, the walls x 0, 11 and y 0, 21 set; RC[y] (1260)
# the cells set in a row. The piece's four cells as the two 30-character strings that the program writes
# erase (1144) and draw (1202) it: their rows and columns ER/EC and DR/DC.
declare -i LEVEL=0 N=0 SCORE=0 LINES=0 SHAPE=0 NEXT=0 X=0 Y=0 LANDED=0 LOOK=0 SEED=0 R=0
declare -ia F=() RC=() ER=() EC=() DR=() DC=()
# The orientations 1-19 (1254): NXT[k] the one a turn gives, the cells' offsets DX[4k+i], DY[4k+i]
declare -ia NXT=(0 1 8 9 10 11 14 17 2 3 4 12 13 5 15 16 6 18 19 7)
declare -ia DX=(0 0 0 0  1 0 1 0  -1 0 1 0  -1 0 1 0  -1 0 1 -2  -1 0 1 -1  -1 0 1 0  -1 0 1 1  1 0 0 1
    0 0 1 1  0 0 0 0  0 0 0 1  1 0 -1 1  0 0 0 -1  0 0 0 1  1 0 -1 0  0 0 0 -1  0 0 0 1  1 0 -1 -1  0 0 0 -1)
declare -ia DY=(0 0 0 0  0 0 1 1  1 0 0 1  0 0 1 1  0 0 0 0  0 0 0 1  0 0 0 1  0 0 0 1  1 0 -1 0
    1 0 -1 0  1 0 -1 2  1 0 -1 1  0 0 0 -1  -1 0 1 -1  1 0 -1 0  0 0 0 -1  -1 0 1 0  1 0 -1 -1  0 0 0 -1
    -1 0 1 1)
declare -ia TH=(5 15 25 35 45 55 65 75 85 95)        # 1350: the lines past which a level ends
TITLE=(' !!! !!! !!! !!!  !  !!!' '  !  !    !  ! !  !  !  ' '  !  !!   !  !!   !  !!!'
    '  !  !    !  ! !  !    !' '  !  !!!  !  ! !  !  !!!')         # 16676: the title's TETRIS

# random(n) (14466): seed := (seed x 13077 + 6925) and 077777; R := seed x n / 32768
random() { ((SEED = (SEED * 13077 + 6925) & 0x7fff, R = SEED * $1 >> 15)); }

# ---------------------------------------------------------------------------------------------------------
# The output
gotoxy() { out $'\eY'"${CHR[$1 + 32]}${CHR[$2 + 32]}"; }     # 14646 (row, column)
cls() { out $'\eH\eJ'; }                                     # 14744

piece_str() { # piece_str ROWS COLUMNS TEXT: one of the two strings (5366)
    local -n rr=$1 cc=$2
    local s='' i
    for i in 0 1 2 3; do s+=$'\eY'"${CHR[rr[i] + 32]}${CHR[cc[i] + 32]}$3"; done
    out "$s"$'\eY  \r\r'
}
erase_piece() { piece_str ER EC ' .'; }
draw_piece() { piece_str DR DC '[]'; }
cells() { # the draw string's cells for SHAPE at X, Y
    local -i i b=SHAPE*4
    for i in 0 1 2 3; do ((DR[i] = Y + DY[b + i], DC[i] = 2 * (X + DX[b + i]) + 25)); done
}
erase_is_draw() { ER=("${DR[@]}") EC=("${DC[@]}"); }

fits() { # 5142 X Y: the piece SHAPE's cells there free
    local -i x=$1 y=$2 b=SHAPE*4
    ((!F[22 * (x + DX[b]) + y + DY[b]] && !F[22 * (x + DX[b + 1]) + y + DY[b + 1]] &&
      !F[22 * (x + DX[b + 2]) + y + DY[b + 2]] && !F[22 * (x + DX[b + 3]) + y + DY[b + 3]]))
}

# ---------------------------------------------------------------------------------------------------------
# The game's routines
new_piece() { # 5366: the next piece at the top; 1 if it does not fit
    local -i ok=0
    SHAPE=NEXT
    random 7; NEXT=R+1
    X=5 Y=1
    fits $X $Y && ok=1
    cells; erase_is_draw
    draw_piece
    ((LOOK)) && look_show
    ((ok))
}

fall() { # 6016 (smoothed, its line's time is counted, the rest of a game's is not: COUNT)
    local -i count=COUNT
    COUNT=1
    erase_piece
    if fits $X $((Y + 1)); then
        local i; for i in 0 1 2 3; do ((DR[i]++)); done
        erase_is_draw
        ((Y++))
    else
        LANDED=1
    fi
    draw_piece
    COUNT=count
    ((SCORE = (SCORE - 1) & 0xffff))
}

side() { # 6332 (-1) and 6636 (1)
    erase_piece
    if fits $((X + $1)) $Y; then
        local i; for i in 0 1 2 3; do ((DC[i] += 2 * $1)); done
        erase_is_draw
        ((X += $1))
        LANDED=0
    fi
    draw_piece
}

turn() { # 7142
    local -i was=SHAPE
    SHAPE=NXT[SHAPE]
    erase_piece
    if fits $X $Y; then
        cells; erase_is_draw
        LANDED=0
    else
        SHAPE=was
    fi
    draw_piece
}

drop() { # 7650: the erase string keeps the old place
    local -i y0=Y i
    while fits $X $((Y + 1)); do ((Y++)); done
    erase_is_draw
    for i in 0 1 2 3; do ((DR[i] += Y - y0)); done
    erase_piece
    draw_piece
    LANDED=1
}

look_hide() { out $'\eY+0        \eY,0        '; }       # 3400
look_show() { # 3620
    local -i i b=NEXT*4
    local s=''
    look_hide
    for i in 0 1 2 3; do s+=$'\eY'"${CHR[DY[b + i] + 43]}${CHR[2 * DX[b + i] + 52]}[]"; done
    out "$s"
    ((SCORE = (SCORE - 5) & 0xffff))
}

erase_help() { # 10200
    local -i i
    for ((i = 0; i < 4; i++)); do gotoxy $((i + 2)) 52; out '                          '; done
}

speed_up() { ((LEVEL++, N -= 30)); }                     # 10356

keys() { # 10372: a look; the key, if any
    poll || return 0
    case $KEY in
        ' '|5) drop ;;
        0) erase_help ;;
        1) ((LOOK ^= 1)); if ((LOOK)); then look_show; else look_hide; fi ;;
        4) ((LEVEL < 9)) && speed_up ;;
        7) side -1 ;;
        8) turn ;;
        9) side 1 ;;
    esac
    return 0
}

land() { # 11122
    local -i i b=SHAPE*4 y
    for i in 0 1 2 3; do ((y = Y + DY[b + i], F[22 * (X + DX[b + i]) + y] = 1, RC[y]++)); done
    ((SCORE = (SCORE + 25 + 3 * LEVEL) & 0xffff))
}

full_lines() { # 11412: the full rows go, those over them come down
    local -i bot=0 src dst r x
    for ((r = 20; r >= 1; r--)); do ((RC[r] == 10)) && { bot=r; break; }; done
    ((bot)) || return 0
    src=bot dst=bot
    while ((RC[src] != 0 && src > 0)); do
        if ((RC[src] != 10)); then
            for ((x = 1; x <= 10; x++)); do F[22 * x + dst]=F[22*x+src]; done
            RC[dst]=RC[src]
            ((dst--))
        else
            gotoxy $src 27; out ' . . . . . . . . . .'
            ((LINES++))
            if ((LINES > TH[LEVEL] && LEVEL < 9)); then out $'\a'; speed_up; fi
        fi
        ((src--))
    done
    for ((r = src + 1; r <= dst; r++)); do
        for ((x = 1; x <= 10; x++)); do F[22 * x + r]=0; done
        RC[r]=0
    done
    rows $src $bot
}

rows() { # 4642 FROM TO: the glass's rows redrawn
    local -i r x
    local s
    for ((r = $1; r <= $2; r++)); do
        s=''
        for ((x = 1; x <= 10; x++)); do if ((F[22 * x + r])); then s+='[]'; else s+=' .'; fi; done
        gotoxy $r 27; out "$s"
    done
}

status() { # 12546: SCORE's thousands as dollars, five a line
    local s
    local -i i
    printf -v s 'FULL LINES:%3d\r\nLEVEL:%1d\r\nSCORE:%3d\r\n' $LINES $LEVEL $((SCORE % 1000))
    for ((i = 1; i <= SCORE / 1000; i++)); do s+=' $'; ((i % 5)) || s+=$'\r\n'; done
    gotoxy 0 0; out "$s"
}

frame() { # 13124: the glass and the help
    local -i r
    for ((r = 1; r <= 20; r++)); do gotoxy $r 25; out '<! . . . . . . . . . .!>'; done
    gotoxy 21 25; out '<!====================!>'
    gotoxy 22 25; out '  \/\/\/\/\/\/\/\/\/\/'
    gotoxy 2 52; out '7:LEFT  8:TURN  9:RIGHT'
    gotoxy 3 52; out '4:SPEED UP  5:DROP  '
    gotoxy 4 52; out '1:LOOK AHEAD'
    gotoxy 5 52; out '0:ERASE THIS TRANSPARENT'
}

init() { # 4072
    local -i x y
    for ((x = 0; x <= 11; x++)); do
        for ((y = 0; y <= 21; y++)); do ((F[22 * x + y] = x == 0 || x == 11 || y == 0 || y == 21)); done
    done
    for ((y = 0; y <= 21; y++)); do RC[y]=0; done
    SCORE=0
    random 7; NEXT=R+1
    LOOK=0 LINES=0
}

level() { # 10710: "WHAT'S YOUR LEVEL?", the key (counting the looks: the seed)
    local -i l
    cls
    gotoxy 7 15; out "WHAT'S YOUR LEVEL? (0-9) - "
    getkey
    printf -v l '%d' "'$KEY"
    ((l -= 48, l < 0 && (l = 0), l > 9 && (l = 9)))
    LEVEL=l N=275-30*l
}

title() { # 17102: till a key, the TETRIS drawn in A, B, ... Y, @, A, ...
    local -i n=0 r s c
    local l t row
    cls
    gotoxy 17 25; out 'GAME BY PAJITNOV A.L.'
    gotoxy 18 25; out '(C)'$'\x0e'' wc an sssr. 1985'$'\x0f'
    while title_look; do
        ((n = (n + 1) % 26))
        l=${CHR[64 + n]}
        t=''
        for ((r = 0; r < 5; r++)); do
            row=''
            for ((c = 0; c < 24; c++)); do if [[ ${TITLE[r]:c:1} == '!' ]]; then row+=$l$l$l; else row+='   '; fi; done
            for ((s = 0; s < 2; s++)); do t+=$'\eY'"${CHR[2 * r + s + 37]}#$row"; done
        done
        out "$t"
    done
}

title_look() { # 16616: 1 when a key came (all the keys there read)
    SPECIAL=1
    poll || return 0
    while poll; do :; done
    return 1
}

# The table of the 20 best: TET.DAT's 400 bytes, HOF[k]: 20 records of 20 - the name (16), the level and the
# score (words); kept as the original's bytes
declare -ia HOF=()
rec_word() { ((V = HOF[$1] | HOF[$1 + 1] << 8)); }      # rec_word K: V - the word at K (unsigned)
declare -i V=0
rec_show() { # rec_show K: the record at K as the table shows it
    local s='' l
    local -i k
    for ((k = $1; k < $1 + 16; k++)); do s+=${CHR[(HOF[k] & 127) ? HOF[k] & 127 : 32]}; done
    rec_word $(($1 + 16)); ((V > 32767 && (V -= 65536)))
    printf -v l ' %1d ' $V; s+=$l
    rec_word $(($1 + 18)); ((V > 32767 && (V -= 65536)))
    printf -v l '%5d' $V; s+=$l
    out "$s"$'\r\n'
}

hof_load() {
    local l=''
    local -i k
    if [[ $TEST == 1 ]]; then
        l=$HOF_LINE
    elif [[ -r $HOF_FILE ]]; then
        read -r l < "$HOF_FILE" || l=''
    fi
    local -a b=($l)
    HOF=()
    if ((${#b[@]} == 400)); then
        for ((k = 0; k < 400; k++)); do [[ ${b[k]} =~ ^[0-9]{1,3}$ ]] && HOF[k]=$((10#${b[k]} & 255)) || HOF[k]=0; done
    else                                           # none: 20 records of a blank name, 0, 0
        for ((k = 0; k < 400; k++)); do ((HOF[k] = k % 20 < 16 ? 32 : 0)); done
    fi
}

hof_save() {
    local s="${HOF[*]}"
    if [[ $TEST == 1 ]]; then
        printf '\036D %s\n' "$s"
        HOF_LINE=$s
    else
        printf '%s\n' "$s" > "$HOF_FILE" 2>/dev/null
    fi
}

hall() { # 15016: the name; the table: the records better than this game, this one if named, the rest
    local -a mine=() new=()
    local -i i k j=0 sc lv
    hof_load
    gotoxy 15 0; out "WHAT'S YOUR NAME?"
    while poll; do :; done
    readline
    for ((k = 0; k < 16; k++)); do
        if ((k < ${#LINE})); then printf -v 'mine[k]' '%d' "'${LINE:k:1}"; else mine[k]=32; fi
    done
    ((mine[16] = LEVEL & 255, mine[17] = (LEVEL >> 8) & 255, mine[18] = SCORE & 255, mine[19] = SCORE >> 8))
    cls
    for ((i = 1; ; i++, j += 20)); do
        rec_word $((j + 18))
        ((V > SCORE && i <= 20 && HOF[j] != 32)) || break
        rec_show $j
        new+=("${HOF[@]:j:20}")
    done
    if ((mine[0] != 32)); then
        local -a save=("${HOF[@]}")
        HOF=("${mine[@]}"); rec_show 0; HOF=("${save[@]}")
        new+=("${mine[@]}")
        ((i++))
    fi
    for (( ; i <= 20; i++, j += 20)); do
        ((HOF[j] != 32)) && rec_show $j
        new+=("${HOF[@]:j:20}")
    done
    HOF=("${new[@]}")
    hof_save
}

game() { # 13754
    out $'\x17\x0f'
    title
    while :; do
        level
        init
        ((COUNT = !SMOOTH))
        cls
        frame
        status
        SPECIAL=1
        while new_piece; do
            LANDED=0
            while :; do
                delay
                keys
                fall
                keys
                ((LANDED)) && break
            done
            land
            full_lines
            status
        done
        COUNT=1
        out $'\a'
        while poll; do :; done
        hall
        out 'ONCE MORE? (Y/N) - '
        readline
        [[ ${LINE:0:1} == Y ]] || break
    done
}

# ---------------------------------------------------------------------------------------------------------
# The line: what the program writes goes out at BAUD (CT microseconds a character, 10 bits); the program
# runs on (its time PT) till RT-11's ring of 64 characters is full. DT: the game's character-time.
declare -i CT=0 DT=2083 PT=0 LF=0

delay() { # 20302: till the line takes the last character (RT-11's ring empty), then N character-times
    [[ $TEST == 1 ]] && return 0
    local -i e=PT
    ((LF - CT > e && (e = LF - CT), PT = e + N * DT))
    ((SMOOTH)) || return 0
    while key_by $PT; do                           # smoothed: a key typed meanwhile is taken at once, a look of
        LOOKNOW=1; keys; LOOKNOW=0                 # its own (the original looks twice a row, after the wait);
        if ((LANDED)); then now_us; PT=NOW; break; fi              # a drop ends the wait
    done
    return 0
}

out() {
    local -i i t
    if [[ $TEST == 1 ]]; then
        printf '%s' "$1"
        return
    fi
    vt52 "$1"
    if ((SMOOTH)); then                            # smoothed: into the shadow screen, drawn at the next wait
        [[ $1 == *$'\a'* ]] && BELLS+=$'\a'        # (render); the line's time counted as the original's for
        DIRTY=1                                    # the title, the questions and the rows of the fall only
        ((!COUNT || CT == 0)) && return 0
        now_us
        ((PT < NOW - 200000 && (PT = NOW - 200000), t = LF > PT ? LF : PT,
          LF = t + ${#1} * CT, LF - 64 * CT > PT && (PT = LF - 64 * CT)))
        return 0
    fi
    if ((CT == 0)); then
        printf '%s' "${U_TEXT[@]}"
        return 0
    fi
    now_us                                         # (bash's own time is not the program's: PT may lag
    ((PT < NOW - 200000 && (PT = NOW - 200000), t = LF > PT ? LF : PT))   # behind now, a little)
    for ((i = 0; i < ${#U_TEXT[@]}; i++)); do
        ((t += U_LEN[i] * CT, Q_DUE[QT] = t))
        Q_TEXT[QT++]=${U_TEXT[i]}
    done
    ((LF = t, LF - 64 * CT > PT && (PT = LF - 64 * CT)))
    return 0
}

declare -a Q_TEXT=() U_TEXT=() SCRIPT=()
declare -ia Q_DUE=() U_LEN=() T_KEY=()
declare -i QH=0 QT=0 SP=0 LOOKS=0 STOP_AT=-1 SMOOTH=0 COUNT=1 LOOKNOW=0 DIRTY=0 CURSOR=0
HOF_LINE=''
BELLS=''

flush_line() { # what the line has sent by now (NOW is now after it)
    local s=''
    if ((SMOOTH)); then render; now_us; return 0; fi
    now_us
    while ((QH < QT && Q_DUE[QH] <= NOW)); do s+=${Q_TEXT[QH++]}; done
    [[ -n $s ]] && printf '%s' "$s"
    ((QH == QT && QH)) && { Q_TEXT=() Q_DUE=() QH=0 QT=0; }
    return 0
}

line_wait() { # line_wait TIME: the program waits till then (microseconds), the line sending meanwhile
    local -i d
    while :; do
        flush_line
        ((NOW >= $1)) && return 0
        ((d = $1 - NOW, d > 3000 && (d = 3000)))
        ((QH < QT && Q_DUE[QH] - NOW < d)) && ((d = Q_DUE[QH] - NOW))
        snore_us $((d < 500 ? 500 : d))
    done
}

line_drop() { # Ctrl-Z, the end: what the line has not sent yet goes at once
    ((SMOOTH)) && { render; return 0; }
    flush_line
    ((QH < QT)) && printf '%s' "${Q_TEXT[@]:QH}"
    Q_TEXT=() Q_DUE=() QH=0 QT=0
    return 0
}

# Smoothed: what the program wrote is drawn at the next wait, only where the shadow screen differs from what the
# terminal shows (SHOWN), the old and the new place of a piece at once; the cursor only where you type.
declare -a SHOWN=()
render() {
    local s='' a b
    local -i r i j
    ((DIRTY)) || return 0
    DIRTY=0
    for ((r = 0; r < 24; r++)); do
        a=${SCREEN[r]} b=${SHOWN[r]-}
        [[ $a == "$b" ]] && continue
        for ((i = 0; i < 80; i++)); do [[ ${a:i:1} == "${b:i:1}" ]] || break; done
        for ((j = 79; j > i; j--)); do [[ ${a:j:1} == "${b:j:1}" ]] || break; done
        koi "${a:i:j-i+1}"
        s+=$'\e['"$((r + 1));$((i + 1))H$KT"
        SHOWN[r]=$a
    done
    ((CURSOR)) && s+=$'\e['"$((CR + 1));$((CC + 1))H"
    s+=$BELLS BELLS=''
    [[ -n $s ]] && printf '%s' "$s"
    return 0
}

cursor() { # cursor 1|0: smoothed, today's cursor seen where the program waits for typing, else hidden
    ((SMOOTH)) || return 0
    CURSOR=$1
    if ((CURSOR)); then DIRTY=1; render; printf '\e[?25h'; else printf '\e[?25l'; fi
}

key_by() { # key_by TIME: smoothed, a wait till then (microseconds) drawing the screen; 0 as soon as a key typed
    local -i d # is in the ring
    while :; do
        feed
        [[ -n $RING ]] && ((SPECIAL || RLINES)) && return 0
        render
        now_us
        ((NOW >= $1)) && return 1
        ((d = $1 - NOW, d > 3000 && (d = 3000)))
        snore_us $((d < 500 ? 500 : d))
    done
}

# ---------------------------------------------------------------------------------------------------------
# The keyboard, as RT-11 had it: the keys typed go into its ring (small letters as capitals: the job status
# word has no TTLC$). In the special mode (SPECIAL: the job status word's 010000, the game's; the runtime's
# reads turn it off and only the title and a game's start on) as they are; else into a line, echoed and
# edited (Delete, Ctrl-U), that the program gets after Return, with CR LF.
RING=''
declare -i RLINES=0 SPECIAL=1

typed() { # typed KEY: a key into the ring
    local k=$1 tail
    if ((SPECIAL)); then
        RING+=$k
        [[ $k == $'\n' ]] && ((RLINES++))
        return 0
    fi
    tail=${RING##*$'\n'}
    case $k in
        $'\r'|$'\n') RING+=$'\r\n'; ((RLINES++)); out $'\r\n' ;;
        $'\x7f'|$'\b') [[ -n $tail ]] && { RING=${RING%?}; out $'\b \b'; } ;;
        $'\x15') RING=${RING:0:${#RING}-${#tail}}; out $'^U\r\n' ;;
        *) [[ $k > $'\x1f' ]] && { RING+=$k; out "$k"; } ;;
    esac
    return 0
}

take() { # what .TTYIN gets from the ring: KEY; 1 if nothing
    [[ -n $RING ]] && ((SPECIAL || RLINES)) || return 1
    KEY=${RING:0:1} RING=${RING:1}
    [[ $KEY == $'\n' ]] && ((RLINES--))
    return 0
}

upper() { # upper CODE: the key typed, a capital
    local -i c=$1
    ((c >= 97 && c <= 122 && (c -= 32)))
    typed "${CHR[c]}"
}

poll() { # .TTYIN that does not wait: KEY, 1 if nothing
    if [[ $TEST == 1 ]]; then
        ((++LOOKS))
        printf '\037'
        ((STOP_AT >= 0 && LOOKS > STOP_AT)) && exit 0
        ((T_KEY[LOOKS])) && upper ${T_KEY[LOOKS]}
        take
        return
    fi
    if ((SMOOTH)); then                            # smoothed: a key typed ends a wait for the line (the
        if ((!LOOKNOW)) && key_by $PT; then        # screen is drawn already): the title goes at once
            now_us; ((PT > NOW && (PT = NOW, LF > NOW && (LF = NOW))))
        fi
    else
        line_wait $PT
    fi
    feed
    take
}

getkey() { # 14412: a look till a key, the looks counted into SEED (one a 114 instructions: 228 microseconds)
    local -i n=1 t0
    if [[ $TEST == 1 ]]; then
        until poll; do ((n++)); done
    else
        cursor 1
        line_wait $PT
        t0=PT
        feed
        until take; do
            while ! key_within_us 20000; do flush_line; done
            now_us; PT=NOW
            feed
        done
        now_us
        ((n = (NOW - t0) / 228 + 1, PT = NOW))
        cursor 0
    fi
    ((SEED = n & 0xffff))
    local k=$KEY
    while poll; do :; done
    KEY=$k
}

ttyin() { # the runtime's .TTYIN, that waits: KEY
    if [[ $TEST == 1 ]]; then
        until take; do
            ((SP < ${#SCRIPT[@]})) || exit 0
            upper ${SCRIPT[SP++]}
        done
        return
    fi
    line_wait $PT
    feed
    until take; do
        while ! key_within_us 20000; do flush_line; done
        now_us; PT=NOW
        feed
    done
    now_us; PT=NOW
}

readline() { # the runtime's read of a line (23512): LINE - up to the CR; its LF read too
    SPECIAL=0
    LINE=''
    [[ $TEST == 1 ]] || cursor 1
    while :; do
        ttyin
        [[ $KEY == $'\n' ]] && break
        [[ $KEY == $'\r' ]] || LINE+=$KEY
    done
    [[ $TEST == 1 ]] || cursor 0
    LINE=${LINE%%$'\r'*}
}
LINE=''

feed() { # the keys typed by now into the ring
    while key_there; do
        read_key
        [[ -n $KEY ]] || continue
        printf -v KC '%d' "'$KEY"
        ((KC < 128)) && upper $KC                  # (a 7-bit line)
    done
    return 0
}
declare -i KC=0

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

read_key() { # a key that is there: KEY as the program would have it ('' none); the arrows in the game's mode
    local k k2 seq=''
    IFS= read -rsn1 -d '' k || exit 0             # no terminal left: the end
    if [[ $k == $'\e' ]]; then
        if key_within_us 20000; then
            IFS= read -rsn1 -d '' k2 || exit 0
            if [[ $k2 == [[O] ]]; then
                while key_within_us 20000 && IFS= read -rsn1 -d '' k; do seq+=$k; [[ $k == [A-Za-z~] ]] && break; done
                KEY=''
                if ((SPECIAL)); then
                    case $seq in
                        *D) KEY=7 ;;
                        *C) KEY=9 ;;
                        *A) KEY=8 ;;
                        *B) KEY=5 ;;
                    esac
                fi
                return 0
            fi
        fi
        KEY=$'\e'
        return 0
    fi
    [[ $k == $'\n' ]] && k=$'\r'
    KEY=$k
    return 0
}

now_us() { local t=${EPOCHREALTIME/[.,]/}; NOW=$((10#$t)); }
declare -i NOW=0

# The screen as the VT52 has it, for Ctrl-Z and fg: SCREEN[row] (the characters after SO with their 8th bit
# set), the cursor at CR, CC
declare -a SCREEN=()
declare -i CR=0 CC=0 SO=0
clear_shadow() { local -i r; local s; printf -v s '%80s' ''; for ((r = 0; r < 24; r++)); do SCREEN[r]=$s; done; }

# KOI-7 N2 after SO (the 15IE-00-013's Russian): 0140-0176 capital Cyrillic letters, 0100-0137 small ones
KOI7=(Ю А Б Ц Д Е Ф Г Х И Й К Л М Н О П Я Р С Т У Ж В Ь Ы З Ш Э Щ Ч)
koi7=(ю а б ц д е ф г х и й к л м н о п я р с т у ж в ь ы з ш э щ ч ъ)
koi() { # koi TEXT: KT - as the terminal showed it (codes over 0177: after SO)
    local s=$1 c
    local -i i n
    KT=''
    for ((i = 0; i < ${#s}; i++)); do
        c=${s:i:1}
        printf -v n '%d' "'$c"
        if ((n >= 0340 && n < 0377)); then KT+=${KOI7[n - 0340]}
        elif ((n >= 0300 && n < 0340)); then KT+=${koi7[n - 0300]}
        elif ((n > 127)); then KT+=${CHR[n - 128]}
        else KT+=$c; fi
    done
}
KT=''

vt52() { # VT52 codes in $1 to today's ANSI: U_TEXT[i] - a piece, U_LEN[i] - its characters on the line; the
    local s=$1 run c a # shadow screen kept. A line address past the screen leaves the cursor on its line,
    local -i n k r      # a column past 79 puts it at 79 (the VT52's way); SO/SI: KOI-7's Russian and back
    U_TEXT=() U_LEN=()
    while [[ -n $s ]]; do
        run=${s%%[$'\e\b\n\r\a\x0e\x0f']*}
        if [[ -n $run ]]; then
            n=${#run}
            s=${s:n}
            if ((SO)); then
                local hi=''
                for ((k = 0; k < n; k++)); do printf -v r '%d' "'${run:k:1}"; hi+=${CHR[r | 128]}; done
                run=$hi
                koi "$run"; U_TEXT+=("$KT") U_LEN+=($n)
            else
                for ((k = 0; k < n; k += 4)); do U_TEXT+=("${run:k:4}") U_LEN+=(${#U_TEXT[-1]}); done
            fi
            if ((CC + n > 80)); then               # the VT52 stays at 79: the last character is what shows
                SCREEN[CR]=${SCREEN[CR]:0:CC}${run:0:80-CC-1}${run: -1}
            else
                SCREEN[CR]=${SCREEN[CR]:0:CC}$run${SCREEN[CR]:CC+n}
            fi
            ((CC = CC + n > 79 ? 79 : CC + n))
            continue
        fi
        c=${s:0:1} s=${s:1}
        a='' n=1
        case $c in
            $'\e')
                c=${s:0:1} s=${s:1} n=2
                case $c in
                    Y)  printf -v r '%d' "'${s:0:1}"; ((r -= 32))
                        printf -v k '%d' "'${s:1:1}"; ((k -= 32))
                        ((r >= 0 && r <= 23)) && CR=r
                        ((k < 0)) && k=0; ((k > 79)) && k=79
                        CC=k
                        s=${s:2} n=4
                        a=$'\e['"$((CR + 1));$((CC + 1))H" ;;
                    H) CR=0 CC=0 a=$'\e[H' ;;
                    J) clear_from; a=$'\e[J' ;;
                    K) SCREEN[CR]=${SCREEN[CR]:0:CC}${BLANKS:CC}; a=$'\e[K' ;;
                    A) ((CR > 0 && CR--)); a=$'\e[A' ;;
                esac ;;
            $'\b') ((CC > 0 && CC--)); a=$'\b' ;;
            $'\n') if ((CR < 23)); then ((CR++)); a=$'\e[B'; else SCREEN=("${SCREEN[@]:1}" "$BLANKS"); a=$'\n'; fi ;;
            $'\r') CC=0 a=$'\r' ;;
            $'\a') a=$'\a' ;;
            $'\x0e') SO=1 ;;
            $'\x0f') SO=0 ;;
        esac
        U_TEXT+=("$a") U_LEN+=($n)
    done
}
printf -v BLANKS '%80s' ''

clear_from() { # ESC J: from the cursor to the end of the screen
    local -i r
    SCREEN[CR]=${SCREEN[CR]:0:CC}${BLANKS:CC}
    for ((r = CR + 1; r < 24; r++)); do SCREEN[r]=$BLANKS; done
}

redraw() {
    local -i r
    local s=$'\e[H\e[2J'
    for ((r = 0; r < 24; r++)); do koi "${SCREEN[r]%"${SCREEN[r]##*[! ]}"}"; s+=$'\e['"$((r + 1));1H$KT"; done
    printf '%s\e[%d;%dH' "$s" $((CR + 1)) $((CC + 1))
    SHOWN=("${SCREEN[@]}") DIRTY=0
}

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

on_suspend() {
    line_drop
    printf '\e[?25h\e[?7h\e[24;1H\r\n'
    stty $stty_g
    trap - TSTP
    kill -TSTP $$
}

on_resume() { # (IFS may be read's empty one: a trap runs inside it; no read or $(...) in it - see GOALS)
    local IFS=$' \t\n'
    stty -echo -icanon -iexten
    printf '\e[?7l'
    ((SMOOTH && !CURSOR)) && printf '\e[?25l'
    Q_TEXT=() Q_DUE=() QH=0 QT=0                   # the screen as it is to be, at once
    now_us; LF=NOW PT=NOW
    redraw
    trap on_suspend TSTP
}

at_exit() {
    line_drop
    printf '\e[0m\e[?25h\e[?7h\e[24;1H\r\n'
    stty $stty_g 2>/dev/null
}

main() {
    init_chr
    if [[ $TEST == 1 ]]; then
        local l
        while IFS= read -r l; do
            case $l in
                t\ *) l=${l#t }; T_KEY[10#${l% *}]=10#${l#* } ;;
                k\ *) SCRIPT+=($((10#${l#k }))) ;;
                D\ *) HOF_LINE=${l#D } ;;
                e\ *) STOP_AT=10#${l#e } ;;
            esac
        done
        game
        exit 0
    fi
    [[ -t 0 && -t 1 ]] || { echo "tet85 needs a terminal"; exit 1; }
    local rows cols
    IFS=' ' read -r rows cols < <(stty size 2>/dev/null)
    ((${rows:-24} >= 24 && ${cols:-80} >= 80)) ||
        { echo "Terminal should be at least 80x24, current size is ${cols}x${rows}"; exit 1; }
    [[ -n ${EPOCHREALTIME:-} ]] || { echo "bash 5 or newer is needed (EPOCHREALTIME)"; exit 1; }
    ((BAUD)) && CT=10000000/BAUD DT=CT
    ((ORIG)) || SMOOTH=1
    clear_shadow
    stty_g=$(stty -g)
    trap at_exit EXIT
    trap exit TERM INT
    trap on_suspend TSTP
    trap on_resume CONT
    stty -echo -icanon -iexten
    printf '\e[?7l'                                # no wrapping at the last column, as on the VT52
    ((SMOOTH)) && { printf '\e[?25l\e[H\e[2J'; SHOWN=("${SCREEN[@]}"); }
    now_us; PT=NOW
    game
}

main "$@"
