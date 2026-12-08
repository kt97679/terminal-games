#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev

# Spacewar! 3.1 (24 Sep 1962) written in pure bash, drawn in braille dots
#
# Spacewar! was conceived in 1961 by Martin Graetz, Stephen Russell, and Wayne Wiitanen. It was first
# realized on the PDP-1 in 1962 by Stephen Russell, Peter Samson, Dan Edwards, and Martin Graetz,
# together with Alan Kotok, Steve Piner, and Robert A Saunders. Spacewar! is in the public domain, but
# this credit paragraph must accompany all distributed versions of the program.
#
# The original is the PDP-1 program on Steve Russell's paper tape "spacewar3.1_24-sep-62.bin", the
# last version of the original team; its Macro source is the listing "spacewar 3.1 24 sep 62". This
# version is that program routine by routine, with its names, and with its arithmetic: 18-bit words in
# ones' complement, as the PDP-1 had them, so that every position, every random number and every point
# put on the display is the original's (tools/compare.py runs the tape in an emulated PDP-1 beside it).
# The Type 30 display's 1024x1024 points become a square of braille dots as large as the terminal
# allows; the phosphor's glow is a frame long (a point stays lit for two frames, as the stars, drawn
# every second frame, need). The ships, their exhaust, the explosions and the sun are drawn magnified
# about their centres where the dots are coarse (-m 8 shows them true to scale); where things are and
# what hits what is the original's. A frame takes as long as it took on the PDP-1, reckoned from the work
# done in it (about 45 ms; more with more on the scope).
#
# Two ships, the Needle and the Wedge, duel around a star that pulls them in. 32 torpedoes and a
# limited fuel each; hyperspace (both turn buttons at once) jumps a ship away, at a growing risk of
# breaking up. A ship hit by a torpedo, or by the other ship, explodes; with both out of torpedoes or a
# ship gone, the game ends and the next begins; the survivor scores.
#
# Keys (the control boxes): the Needle - A left, D right, S thrust, W fire, Q hyperspace; the Wedge -
# J left, L right, K thrust, I fire, U hyperspace, or the arrows, Space to fire and the down arrow for
# hyperspace. 1-6 flip the sense switches, P stops and goes on (the console's stop and continue), Esc -
# the end. -n and -w: the computer flies the Needle or the Wedge (not in the original), at levels 1-5;
# the arrows then fly the other ship.

set -u
export LC_ALL=C

usage() {
    echo "usage: $0 [-n level] [-w level] [-s switches] [-g games] [-c] [-m scale] [-l] [-h]"
    echo "  -n level     the computer flies the Needle, -w the Wedge; levels 1 (a beginner) to 5 (an ace)"
    echo "  -s switches  the sense switches on, e.g. -s 15: 1 angular momentum, 2 a light star, 3 single shots"
    echo "               (in 3.1 the torpedoes come in salvoes all the same), 4 no stars, 5 the star kills"
    echo "               (else it throws a ship to the corners), 6 no star and no gravity; 1-6 flip them in play"
    echo "  -g games     a match of that many games (1-31; a tie adds one), then the score; -c: the score after"
    echo "               every game, the scores kept (the test word's switches)"
    echo "  -m scale     the ships, the explosions and the sun magnified by scale/8 (8 - true to scale);"
    echo "               by default as the terminal's size needs"
    echo "  -l           the keys as a terminal sends them, each press held a moment (by default the kitty"
    echo "               keyboard protocol is used where the terminal has it: a key is held as long as it is)"
    echo "keys: the Needle A D S W, Q hyperspace; the Wedge J L K I, U hyperspace, or the arrows, Space fire,"
    echo "      down hyperspace (they fly the Needle when the computer flies the Wedge); 1-6 the switches;"
    echo "      P stop/continue; Esc - the end"
    exit 0
}

declare -i SS=0 TW=0 MAGN=0 LEGACY=0 LVN=0 LVW=0
while getopts ":n:w:s:g:cm:lh" opt; do
    case $opt in
        n) [[ $OPTARG =~ ^[1-5]$ ]] || usage; LVN=$OPTARG ;;
        w) [[ $OPTARG =~ ^[1-5]$ ]] || usage; LVW=$OPTARG ;;
        s) [[ $OPTARG =~ ^[1-6]+$ ]] || usage
           for ((i = 0; i < ${#OPTARG}; i++)); do ((SS |= 1 << (6 - ${OPTARG:i:1}))); done ;;
        g) [[ $OPTARG =~ ^[0-9]{1,2}$ ]] && ((10#$OPTARG >= 1 && 10#$OPTARG <= 31)) || usage
           ((TW |= 10#$OPTARG << 6)) ;;
        c) ((TW |= 040)) ;;
        m) [[ $OPTARG =~ ^[0-9]{1,2}$ ]] && ((10#$OPTARG >= 8)) || usage; MAGN=10#$OPTARG ;;
        l) LEGACY=1 ;;
        *) usage ;;
    esac
done

# For tests: SPACEWAR_TEST=1 runs the program on a script from stdin instead of the clock and the keyboard,
# and prints what it put on the display and its state. Lines: "s n" the sense switches (octal, switch 1 =
# 40), "t n" the test word (octal), "f n w" frames: n of them with the control word w (octal); "c" the
# console's continue after a halt. After each frame it prints "F n", "P" and the points as "x y i" (the
# top ten bits of AC and IO, the intensity; decimal), and "S" with the core it keeps (dump_state, octal);
# "H a i" at a halt (AC and IO). SPACEWAR_TEST=2: "T us" too, the time the frame took on the PDP-1. "n level" and
# "w level": the computer flies the Needle, the Wedge (its buttons replace those of the word), "C w" before each
# frame the word it made; "r n" seeds its random numbers; "v LV_NAME level value" changes a level's setting.
# SPACEWAR_TEST=3: only the halts printed.
TEST=${SPACEWAR_TEST:-0}

# ---- the machine: 18-bit words, ones' complement ----------------------------------------------------------
declare -i M=0777777 S=0400000 AC=0 IO=0 F5=0 F6=0
declare -i T=0 K=0

# add V and sub V as the PDP-1 does them: an end-around carry, and add makes no minus zero
add() { ((AC += $1, AC > M && (AC = (AC + 1) & M), AC == M && (AC = 0))); }
sub() { ((AC = (AC ^ M) + $1, AC > M && (AC = (AC + 1) & M), AC ^= M)); }
sar() { ((AC = AC & S ? (AC >> $1 | M << (18 - $1)) & M : AC >> $1)); }
sal() { ((AC = (AC & S) | (AC << $1 & 0377777) | (AC & S ? M >> (18 - $1) : 0))); }
scr() { ((T = AC & S ? M : 0, IO = (IO >> $1 | AC << (18 - $1)) & M, AC = (AC >> $1 | T << (18 - $1)) & M)); }
scl() { ((T = AC & S ? M : 0, AC = (AC & S) | (AC << $1 & 0377777) | IO >> (18 - $1),
          IO = (IO << $1 | T >> (18 - $1)) & M)); }
sir() { ((IO = IO & S ? (IO >> $1 | M << (18 - $1)) & M : IO >> $1)); }
ral() { ((AC = (AC << $1 | AC >> (18 - $1)) & M)); }
rar() { ((AC = (AC >> $1 | AC << (18 - $1)) & M)); }
ril() { ((IO = (IO << $1 | IO >> (18 - $1)) & M)); }
rir() { ((IO = (IO >> $1 | IO << (18 - $1)) & M)); }
swap() { ((T = AC, AC = IO, IO = T)); }    # rcl 9s, rcl 9s
idx() { (($1 += 1, $1 >= M && ($1 = ($1 + 1) & M), AC = $1)); }   # idx NAME
isp() { idx "$1"; ((!(AC & S))); }         # isp NAME: true (the skip) when the result is positive

# random: the macro, a shift register of sorts in ran
random() { ((AC = ((ran >> 1) | (ran & 1) << 17) ^ 0355670, AC += 0355670, AC > M && (AC = (AC + 1) & M),
             AC == M && (AC = 0), ran = AC)); }

# ---- the interesting and often changed constants (core 6-31; all executed, as instructions) -----------------
declare -i TNO=041 TVL=4 RLT=020 TLF=0140 FOO=0757777 MAA=010 SAC=4 STR=1 ME1=06000 ME2=03000 DDD=0777777
declare -i THE=9 MHS=010 HD1=040 HD2=0100 HD3=0200 HR1=9 HR2=4 HUR=040000 ran=0
# TNO: law i 41, the torpedoes + 1; TVL: sar 4s, their velocity; RLT: law i 20, the reload time; TLF: law i 140,
# their life; FOO: -20000, the fuel; MAA: 10, the angular acceleration; SAC: sar 4s, the acceleration; STR: 1,
# the star's capture radius; ME1: 6000, the collision "radius"; ME2: 3000, its half; DDD: -0 (0 to save space for
# ddt: both ships the Wedge); THE: sar 9s, the torpedoes' space warpage; MHS: law i 10, hyperspace shots; HD1, HD2,
# HD3: law i 40, 100, 200, the time in hyperspace, of the breakout, to recharge; HR1: scl 9s, the scale of the
# hyperspatial displacement; HR2: scl 4s, of the velocity it gives; HUR: 40000, the uncertainty; ran: the random
# number.

# the routines' addresses, as the object table holds them (a sign bit: the object does not collide)
declare -i SS1=02310 SS2=02314 TCR=02136 MEX=02052 HP1=02170 HP3=02246 NNN=03772 NOB=030

# ---- the core the program keeps ---------------------------------------------------------------------------
# the object table, mtb (03476): for each of 24 objects its calc routine, x, y, a count (of an explosion, a
# torpedo's life, a reload), the count of instructions its routine takes, dx, dy; for the two ships the angular
# velocity, the angle, the fuel, the torpedoes left, the outline (the compiled code's address), the old control
# word, and four for hyperspace: the routine to go back to, the shots left, the recharge count, the uncertainty
declare -ai MTB NX1 NY1 NA1 NB1 NDX NDY NOM NTH NFU NTR NOT NCO NH1 NH2 NH3 NH4
# the variables (03223-03275), by their names
declare -i ssn=0 scn=0 sx1=0 sy1=0 occ=0 oci=0 scm=0 ssm=0 csm=0 ssd=0 ssc=0 csn=0 ssa=0 ssi=0 bx=0 by=0
declare -i mtc=0 ntd=0 sc1=0 sc2=0 cwg=040 gct=0 moc=0 mt1=0 mas=0 mxc=0 hpt=0 scw=0 sn=0 t1=0 t2=0 cs=0
declare -i stx=0 sty=0 src=0 WAIT=0 F1=0 F2=0
# The time a frame took on the PDP-1, from the work done in it (tools/timing.py fitted it to the emulated tape's
# 5-microsecond cycles and the display's 50 microseconds a point, within a fifth of a millisecond on the average):
# collision tests (j loops, those past spq), stars looked at and shown, ship calcs, gravity, divides, points of
# outlines, exhaust, sun, explosions, torpedoes and hyperspace, calcs of each kind, new games, the busy wait.
declare -ai CT=()
declare -i C_ML2=0 C_MX1=1 C_FIN=2 C_STAR=3 C_SS=4 C_GRAV=5 C_IDV=6 C_SHIP=7 C_FLAME=8 C_SUN=9 C_MEXP=10 C_MEX=11
declare -i C_TCR=12 C_HP1=13 C_HP3=14 C_POF=15 C_A2=16 C_CALC=17 C_OTHER=18 C_ISP=19 FT=0
declare -ai CUS=(87 55 150 -21 4751 3661 898 62 158 59 205 -751 -824 -1025 -1071 -5675 33933 1080 157 15)
frame_time() { # FT: the frame's microseconds
    local -i k
    FT=5568
    for ((k = 0; k < 20; k++)); do ((FT += CT[k] * CUS[k])); done
}
declare -i fpr=010000 bcc=0 bkc=0 PTR=0       # PTR: how far the main loop's pointers (\mdx ...) went
declare -ai FLO=(0 06077 06121 06143 06405) FQ=(0 06121 06143 06405 07751)   # the four lists: their start, end
declare -i CW=0                               # the control boxes

# ---- the star catalog: core 06077-07750 as the tape loads it (tools/mkstars.py) --------------------------
STARS='
014777 271400 014436 641377 014072 124000 013430 503377 012751 076400 011231 215400 007071 606777 006426 340000
002645 142000 014345 107400 014244 761377 014212 750777 014141 621377 013630 464377 013512 273400 011577 642377
010133 254000 004251 220000 017722 246400 017226 605777 017026 251000 016712 504377 016623 347000 016404 730777
016174 040000 016021 052000 015445 614777 015320 542777 015051 330000 015050 262000 014656 115000 014624 032000
014505 704377 014445 506377 014415 660777 014347 743377 014315 422777 014274 773777 014264 464377 014255 160400
014250 673777 014241 360000 014144 526777 013436 224000 013144 276000 013132 374000 013057 140400 012151 115000
012070 110000 011240 304400 011130 347400 010654 515377 010443 357400 010442 266000 007744 404777 007703 476377
007564 512377 007460 765377 007340 055000 007273 203000 007002 776777 006617 327000 006123 515777 005676 631377
005440 114400 005423 263000 005403 734377 005312 401777 005255 441377 005167 730777 005140 715377 005027 367000
004767 611777 004474 516377 004434 245000 004240 521377 004141 037400 004045 620777 003761 154400 003644 736777
003331 416377 003246 234000 003245 706377 003225 416777 003066 041000 002677 166000 002566 332400 002462 763377
002376 523777 002232 242000 001552 673377 001441 153000 001424 503377 001247 766777 001215 101000 001044 771777
000733 165400 000622 505777 000527 247000 017777 670377 017712 337400 017712 442377 017656 624777 017441 600777
017410 120000 017357 754777 017267 123400 017210 351400 017076 634777 016734 070400 016706 142400 016655 600377
016642 604377 016631 326000 016627 036400 016560 412377 016547 032000 016451 137400 016335 556777 016323 133000
016272 515377 016222 776777 016165 525777 016164 156400 016157 447777 016115 414377 016060 625777 016040 141000
015736 334000 015714 353000 015701 627377 015660 042000 015652 404377 015621 143000 015604 153000 015560 217400
015556 702377 015537 620377 015531 405777 015513 001000 015424 562377 015350 732777 015306 213000 015267 101000
015262 370400 015203 656777 015172 146400 015161 142400 015156 646777 015152 347400 015132 257000 015111 305000
015102 304000 015074 373000 015073 311400 015065 257000 015063 245000 015051 263000 015035 266000 015022 774777
015012 246400 014777 161000 014770 727377 014761 214000 014754 263000 014753 532777 014735 435777 014704 730777
014652 143400 014646 076000 014632 677777 014622 162000 014612 230000 014573 022000 014560 557377 014551 654377
014546 431777 014546 364000 014534 255400 014477 260000 014474 632777 014452 567377 014447 037400 014444 553377
014400 550777 014371 414777 014367 772377 014361 047400 014350 645777 014346 024000 014332 370400 014332 042400
014305 103000 014277 322400 014273 653777 014256 153000 014252 672777 014250 707777 014243 151000 014225 741777
014224 056400 014224 655377 014213 273400 014160 400377 014133 217400 014112 422377 014102 346400 014056 536377
014034 734777 014022 156000 014020 607377 014013 345000 013767 525777 013765 250000 013734 270000 013734 242000
013707 670777 013700 544377 013627 065000 013575 347000 013575 712377 013570 660377 013544 124000 013510 445777
013501 461377 013473 537777 013466 161400 013446 227400 013415 034400 013351 227400 013350 433377 013346 570377
013334 433777 013332 477377 013266 721377 013265 353400 013257 517777 013204 773777 013105 451377 013051 150000
013041 213000 013001 404377 012733 625777 012560 461777 012553 763377 012546 036000 012501 741377 012473 450377
012460 557777 012426 154000 012340 726777 012235 105000 012227 052000 012202 516377 012200 370400 012175 052400
012171 661777 012167 322400 012150 551777 012140 106400 012050 213400 011714 037000 011653 574377 011647 627777
011567 745377 011547 767377 011503 072000 011472 767777 011466 541777 011464 166000 011366 534377 011307 141000
011251 560777 011234 167400 011233 001400 011212 570777 011131 343400 011062 505777 011033 776377 011016 157400
010562 465777 010550 751777 010546 353400 010526 131400 010457 402377 010423 734377 010404 535777 010372 113000
010353 176000 010344 474777 010241 626377 010240 774777 010163 465377 010156 120400 010142 354400 010123 032400
010030 121400 007777 151400 007654 776377 007647 321000 007547 515777 007476 652777 007457 172400 007350 631377
007315 314400 007217 706777 007216 315400 007140 465777 007055 517777 007022 676377 007005 057400 006671 314400
006655 271400 006551 027000 006454 041000 006452 620377 006430 700777 006407 554777 006400 277000 006322 753377
006210 277400 006206 241000 006176 704377 006157 306000 006153 032400 006113 336000 006056 722777 006014 034400
005733 442777 005535 621377 005526 533377 005525 173400 005462 443777 005455 343400 005423 127400 005404 322000
005373 066400 005365 362000 005356 504777 005331 266000 005325 540777 005261 601377 005245 427777 005242 425377
005207 445377 005205 620377 005112 016400 005107 334400 005103 436377 005064 242400 005062 460377 005053 642777
005032 505377 005027 031000 005026 415777 005014 205000 004657 607377 004622 165400 004575 154400 004521 222400
004424 773777 004400 420777 004377 556777 004334 706777 004333 060000 004235 644377 004212 555777 004200 411777
004033 725777 004033 061400 004031 276400 004031 041400 004023 017000 003776 034400 003762 143000 003746 354400
003724 417777 003646 046000 003645 371400 003631 631777 003622 425377 003621 367000 003572 531377 003527 641377
003425 350400 003422 710777 003416 315400 003334 056400 003307 252000 003277 674777 003262 406777 003147 361400
003120 462777 003120 507777 003061 001400 003005 121400 002777 336400 002767 756377 002740 312400 002733 304400
002666 320000 002655 327000 002635 010400 002622 135400 002614 106000 002436 251400 002420 555777 002416 555777
002377 553377 002322 461377 002264 175000 002247 243000 002231 757377 002224 355400 002216 261000 002171 247400
002146 263400 002145 617377 002144 702377 002110 625377 002007 431377 001776 467377 001750 571777 001741 157000
001711 155400 001702 067000 001641 473377 001635 334400 001575 402777 001515 435377 001507 641377 001473 474777
001455 443777 001436 300000 001265 741777 001247 064000 001245 534377 001151 641377 001115 752377 001114 205000
001070 012000 001051 060000 001032 600377 000777 770777 000721 443777 000675 205000 000657 537377 000635 643377
000615 136400 000534 045400 000512 145000 000476 410777 000441 664777 000431 652375 000415 620777 000360 424777
000337 416777 000331 010000 000323 102400 000314 213000 000266 413377 000217 072000 000205 456777 000203 016000
000200 523777 000041 110000 000022 665377 000000 000000 000000 000000'
declare -ai SM=()
init_stars() {
    local -i a=06077
    local w
    for w in $STARS; do SM[a++]=8#$w; done
}

# ---- sine and cosine: Adams Associates' -----------------------------------------------------------------
# the angle in AC, the binary point right of bit 3 (2 pi = 311040); the sine in AC, the point right of bit 0
mpy() { # mpy F1 F2: AC'IO = the product, 34 bits and two signs (BBN's, its 17 multiply steps)
    local -i p
    ((p = ($1 & S ? $1 ^ M : $1) * ($2 & S ? $2 ^ M : $2), AC = p >> 17, IO = (p & 0377777) << 1))
    ((($1 ^ $2) & S)) && ((AC ^= M, IO ^= M))
}
sin_() {
    local -i s c
    ((AC & S)) && add 0311040
    while :; do
        sub 062210
        if ((AC & S)); then add 062210; break; fi
        ((AC ^= M)); add 062210                    # si2
        ((AC & S)) || break
        add 062210
        if ! ((AC & S)); then sub 062210; break; fi
        sub 062210; add 0311040                    # si1
    done
    ral 2                                          # si3
    mpy $AC 0242763; s=AC
    mpy $AC $s; c=AC
    mpy $c 0756103; add 0121312
    mpy $AC $c; add 0532511
    mpy $AC $c; add 0144417
    mpy $AC $s; scl 3; c=AC
    (((c ^ s) & S)) || { AC=c; return; }
    AC=0377777
    ((s & S)) && ((AC ^= M))
}
cos_() { local -i a=AC; AC=062210; add $a; sin_; }

# ---- integer square root, BBN divide ---------------------------------------------------------------------
sqt() { # AC = the root of AC (an integer), the binary point between bits 8 and 9
    local -i sq1=0777754 sq2=0 rem=0
    IO=AC
    while :; do
        isp sq1 && break
        ((sq2 = sq2 << 1 & 0377777))              # sal 1s of a positive number
        AC=rem
        ((T = AC, AC = (AC << 2 | IO >> 16) & M, IO = (IO << 2 | T >> 16) & M))   # rcl 2s
        ((AC == 0)) && continue
        rem=AC
        ((AC = sq2 << 1 & 0377777)); add 1; sub $rem
        ((AC & S || AC == 0)) || continue
        ((AC & S)) && ((AC ^= M))
        rem=AC
        idx sq2
    done
    AC=sq2
}
idv() { # integer divide: AC the dividend, IO its continuation (the old IO, as the routine shifts it in),
    local -i v=$1 hi d sn   # $1 the divisor; AC the quotient, IO the remainder; 1 - an overflow (one skip only)
    scr 9; scr 8
    hi=AC                                          # dvd
    ((d = v & S ? v ^ M : v))
    AC=hi
    if ((AC & S)); then ((AC ^= M)); swap; ((AC ^= M)); swap; fi
    sub $d
    if ! ((AC & S)); then                          # dve: an overflow
        AC=d; ((IO & S)) && ((AC ^= M)); IO=hi; return 1
    fi
    for ((K = 0; K < 18; K++)); do                 # 22 (octal) divide steps
        ((T = AC >> 17, AC = (AC << 1 | IO >> 17) & M, IO = (IO << 1 | (T ^ 1)) & M,
          AC += IO & 1 ? d ^ M : d + 1, AC > M && (AC = (AC + 1) & M), AC == M && (AC = 0)))
    done
    add $d
    d=IO; IO=0                                     # dio idv, cli
    ((T = IO, IO = (IO >> 1 | AC << 17) & M, AC = (AC >> 1 | T << 17) & M))   # rcr 1s
    ((hi & S)) && ((AC ^= M))
    sn=AC                                          # dvd: the remainder
    ((AC = v ^ sn))
    swap
    AC=d
    ((IO & S)) && ((AC ^= M))
    IO=sn
    return 0
}

# ---- the computer pilot (not in the original) ---------------------------------------------------------------
# A pilot for either ship that presses that ship's buttons, as a person at its control box would, from what is on
# the scope: the places, speeds and angles in the table. The game stays the original's; only the buttons come from
# here (tools/compare.py checks games it flies against the tape). It turns to where its torpedo would meet the
# other ship and fires when it believes it is on target; it keeps out of the star by building an orbit. Levels 1-5
# differ in how often it looks again (its reaction time) and how well it judges the lead; level 1 aims at the ship
# itself and ignores the star, level 5 jumps to hyperspace when a torpedo is about to hit (tools/pilots.py plays
# them against each other: each beats those below). Its random numbers are its own.
declare -ai PILOT=($LVN $LVW)                  # the level flying each ship; 0: a person
declare -ai LV_REACT=(0 12 8 5 3 1)            # frames between looks
declare -ai LV_NOISE=(0 110 60 35 18 6)        # how far off it may judge the lead (in 1/4096 of a turn)
declare -ai LV_RANGE=(0 96 90 90 90 90)        # fires when a torpedo gets there in this many frames
declare -ai LV_LEAD=(0 0 1 1 1 1)              # aims ahead of the target
declare -ai LV_STAR=(0 0 3 3 3 3)              # keeps an orbit about the star this wide (in quarters)
declare -ai LV_HYPER=(0 0 0 0 0 1)             # hyperspace when a torpedo is about to hit
declare -ai LV_WILD=(0 20 6 0 0 0)             # a shot at random now and then (per 1000 frames)
declare -ai AP_WAIT=(0 0) AP_TURN=(0 0) AP_FIRE=(0 0) AP_THRUST=(0 0) AP_TGT=(0 0) AP_ORBIT=(0 0) PB=(0 0)
declare -ai ATANR=()
declare -i PRAN=12345 RN=0 RA=0 PHYP=0
prand() { ((PRAN = (PRAN * 1103515245 + 12345) & 0x7fffffff, RN = PRAN >> 16)); }   # RN: 0-32767

pilot_init() { # ATANR[r]: atan(r/1024) in 1/4096 of a turn (pi/4 z + z(1-z)(0.2447 + 0.0663 z))
    local -i r t
    for ((r = 0; r <= 1024; r++)); do
        ((t = r * (1024 - r) * (2447 * 1024 + 663 * r) * 651899 / 10737418240000,
          ATANR[r] = (r * 500 + t + 500) / 1000))
    done
}
atan2i() { # RA: the direction of (x, y), in 1/4096 of a turn from +x counterclockwise
    local -i x=$1 y=$2 ax ay a
    ((ax = x < 0 ? -x : x, ay = y < 0 ? -y : y))
    if ((ax >= ay)); then ((a = ax ? ATANR[ay * 1024 / ax] : 0)); else ((a = 1024 - ATANR[ax * 1024 / ay])); fi
    ((x < 0 && (a = 2048 - a), y < 0 && (a = 4096 - a), RA = a & 4095))
}

pilots() { # the computer's buttons into CW: the Needle's high four bits, the Wedge's low four
    if ((PILOT[0])); then pilot 0; ((CW = (CW & 037777) | PB[0] << 14)); fi
    if ((PILOT[1])); then pilot 1; ((CW = (CW & 0777760) | PB[1])); fi
}

pilot() { # pilot SHIP: PB[SHIP], the buttons it presses this frame: turn left 8, right 4, thrust 2, fire 1
    local -i i=$1 L=${PILOT[$1]} b=0 nose err nom e
    PB[i]=0
    if ((MTB[i] != SS1 && MTB[i] != SS2)); then AP_TURN[i]=0 AP_WAIT[i]=0 AP_FIRE[i]=0 AP_THRUST[i]=0; return; fi
    ((nose = (NTH[i] * 4096 / 102944 + 1024) & 4095))          # the nose: (-sin, cos) of the angle
    if ((AP_WAIT[i]-- <= 0)); then
        AP_WAIT[i]=LV_REACT[L]-1
        look $i $L $nose
        ((PHYP)) && { PB[i]=12; return; }                       # both turn buttons: hyperspace
    fi
    if ((SS & 040)); then                       # angular momentum: spin toward the aim, braking in time
        ((err = ((AP_TGT[i] - nose + 2048) & 4095) - 2048, e = err * 25,
          nom = NOM[i] & S ? -(NOM[i] ^ M) : NOM[i]))
        if ((e * nom > 0 && nom * nom >= 16 * (e < 0 ? -e : e))); then ((b |= nom > 0 ? 4 : 8))
        elif ((err > 8)); then ((b |= 8))
        elif ((err < -8)); then ((b |= 4))
        elif ((nom > 8 || nom < -8)); then ((b |= nom > 0 ? 4 : 8)); fi
        AP_TURN[i]=0
    elif ((AP_TURN[i] > 0)); then ((b |= 8, AP_TURN[i]--))
    elif ((AP_TURN[i] < 0)); then ((b |= 4, AP_TURN[i]++)); fi
    ((AP_THRUST[i])) && ((b |= 2))
    ((AP_FIRE[i] && AP_TURN[i] == 0)) && ((b |= 1))
    prand; ((RN % 1000 < LV_WILD[L])) && ((b |= 1))
    PB[i]=b
}

look() { # look SHIP LEVEL NOSE: a new plan - where to point, to thrust, to fire; PHYP: hyperspace now
    local -i i=$1 L=$2 nose=$3 e=$((1 - $1)) px py vx vy dx dy wx wy cx cy k t dw ww h tgt tgt0=-1 err dist
    local -i ax ay fuel fire=0
    PHYP=0 AP_FIRE[i]=0 AP_THRUST[i]=0
    ((px = NX1[i] & S ? -(NX1[i] ^ M) : NX1[i], py = NY1[i] & S ? -(NY1[i] ^ M) : NY1[i],
      vx = NDX[i] & S ? -(NDX[i] ^ M) : NDX[i], vy = NDY[i] & S ? -(NDY[i] ^ M) : NDY[i],
      fuel = NFU[i] & S ? NFU[i] ^ M : 0))
    if ((LV_HYPER[L] && NH2[i] != 0 && (!(NH3[i] & S) || NH3[i] == 0777776))); then
        for ((k = 0; k < NOB; k++)); do          # a torpedo about to hit?
            ((MTB[k] == TCR)) || continue
            ((dx = (NX1[k] & S ? -(NX1[k] ^ M) : NX1[k]) - px, dy = (NY1[k] & S ? -(NY1[k] ^ M) : NY1[k]) - py,
              dx > 131071 && (dx -= 262143), dx < -131071 && (dx += 262143),
              dy > 131071 && (dy -= 262143), dy < -131071 && (dy += 262143),
              wx = (NDX[k] & S ? -(NDX[k] ^ M) : NDX[k]) - vx, wy = (NDY[k] & S ? -(NDY[k] ^ M) : NDY[k]) - vy,
              dw = dx * wx + dy * wy, ww = wx * wx + wy * wy))
            ((dw < 0 && ww > 0)) || continue     # coming nearer
            ((t = -8 * dw / ww, t <= 4)) || continue
            ((cx = dx + wx * t / 8, cy = dy + wy * t / 8, ax = cx < 0 ? -cx : cx, ay = cy < 0 ? -cy : cy))
            ((ax < 3300 && ay < 3300 && ax + ay < 5000)) && { PHYP=1; AP_TURN[i]=0; return; }   # me1, me2
        done
    fi
    if ((MTB[e] == SS1 || MTB[e] == SS2 || MTB[e] == HP3)); then    # the other ship: where to aim, to fire
        ((dx = (NX1[e] & S ? -(NX1[e] ^ M) : NX1[e]) - px, dy = (NY1[e] & S ? -(NY1[e] ^ M) : NY1[e]) - py,
          dx > 131071 && (dx -= 262143), dx < -131071 && (dx += 262143),
          dy > 131071 && (dy -= 262143), dy < -131071 && (dy += 262143),
          wx = (NDX[e] & S ? -(NDX[e] ^ M) : NDX[e]) - vx, wy = (NDY[e] & S ? -(NDY[e] ^ M) : NDY[e]) - vy,
          ax = dx < 0 ? -dx : dx, ay = dy < 0 ? -dy : dy, dist = ax > ay ? ax + ay * 3 / 8 : ay + ax * 3 / 8,
          t = dist / 1024, cx = dx, cy = dy))
        if ((LV_LEAD[L])); then                  # where it will be when a torpedo (1024 a frame) gets there
            for ((k = 0; k < 2; k++)); do
                ((cx = dx + wx * t / 8, cy = dy + wy * t / 8, ax = cx < 0 ? -cx : cx, ay = cy < 0 ? -cy : cy,
                  h = ax > ay ? ax + ay * 3 / 8 : ay + ax * 3 / 8, h = h ? (h + (ax * ax + ay * ay) / h) / 2 : 0,
                  t = h / 1024))                 # the distance: a guess, one Newton step to its root
            done
        fi
        atan2i $cx $cy
        prand; ((tgt0 = (RA + RN % (2 * LV_NOISE[L] + 1) - LV_NOISE[L]) & 4095))   # the lead as it judges it
        ((fire = t <= LV_RANGE[L] && NTR[i] & S && (NTR[i] ^ M) >= 2))
    fi
    # the star: is the orbit wide enough? (its angular momentum h about the star, squared against 2 mu r for a
    # closest approach of 16000; mu = 9.1e9 a frame squared, a quarter for the light star; h counted 8 times over)
    if ((LV_STAR[L] && !(SS & 01) && fuel > 200)); then
        ((h = px * vy - py * vx, ww = (SS & 020 ? 4660000000000000 : 18640000000000000) / 4 * LV_STAR[L],
          AP_ORBIT[i] && (ww = ww * 3 / 2)))      # once at it, half as wide again before it stops
        AP_ORBIT[i]=0
        if ((h * h < ww)); then                  # too narrow: thrust along the orbit (and a little outward)
            AP_ORBIT[i]=1
            if ((h >= 0)); then atan2i $((-py + px / 3)) $((px + py / 3)); else atan2i $((py + px / 3)) $((-px + py / 3)); fi
            tgt=RA
            ((err = ((tgt - nose + 2048) & 4095) - 2048))
            ((AP_TURN[i] = (err * 1000 + (err < 0 ? -20372 : 20372)) / 40744, AP_TGT[i] = tgt))
            (((err < 0 ? -err : err) < 400)) && AP_THRUST[i]=1
            if ((tgt0 >= 0 && fire)); then       # and a shot, if the nose happens to be on the target
                ((ax = ((tgt0 - nose + 2048) & 4095) - 2048, ax < 0 && (ax = -ax), ax <= 30)) &&
                    AP_FIRE[i]=1 AP_TURN[i]=0
            fi
            return
        fi
    fi
    if ((tgt0 >= 0)); then                       # aim, and fire when the turn is done
        ((tgt = tgt0, err = ((tgt - nose + 2048) & 4095) - 2048))
        ((AP_TURN[i] = (err * 1000 + (err < 0 ? -20372 : 20372)) / 40744))      # 1024 of the angle a frame
        ((fire)) && AP_FIRE[i]=1
        ((dist > 80000 && fuel > 2000 && (err < 0 ? -err : err) < 150 && dx * wx + dy * wy > -dist * 1000)) &&
            AP_THRUST[i]=1                       # far and not closing: nearer
        AP_TGT[i]=tgt
    else
        AP_TURN[i]=0 AP_TGT[i]=nose
    fi
}

# ---- the display ----------------------------------------------------------------------------------------
# dpy I: the point (AC, IO) at intensity I. When MAG is set, the points within MR (in the display's units) of
# (MX, MY), across and up, are magnified MAGN/8 times, those beyond only moved out as far as the edge of that: a
# ship, the sun, an explosion's core larger, the sparks an explosion flings far kept where they fly (magnified,
# they would wrap round the scope to its corners).
declare -i MAG=0 MX=0 MY=0 MR=20 NPTS=0
PTS=''
declare -ai XC=() XS=() YC=() YS=() CA=() CB=() SHOWN=()
declare -n CUR=CA PREV=CB
DOT=(1 8 2 16 4 32 64 128)
dpy() {
    if ((TEST)); then PTS+=" $((AC >> 8)) $((IO >> 8)) $1"; return; fi
    local -i x y
    ((x = AC >> 8, y = IO >> 8))
    if ((MAG)); then
        local -i dx dy
        ((dx = ((x - MX + 512) & 1023) - 512, dy = ((y - MY + 512) & 1023) - 512,
          dx = dx > MR ? dx + (MR * (MAGN - 8) >> 3) : dx < -MR ? dx - (MR * (MAGN - 8) >> 3) : dx * MAGN >> 3,
          dy = dy > MR ? dy + (MR * (MAGN - 8) >> 3) : dy < -MR ? dy - (MR * (MAGN - 8) >> 3) : dy * MAGN >> 3,
          x = (MX + dx) & 1023, y = (MY + dy) & 1023))
    fi
    ((CUR[XC[x] + YC[y]] |= DOT[XS[x] + YS[y]]))
}

# ---- the outline compiler ---------------------------------------------------------------------------------
# The ships' outlines are tables of 3-bit codes: 1 a step down (along the ship), 2 down and out, 3 out, 4 up and
# out, 5 down and in, 6 to save and then to restore the point (a branch), 7 the end; drawn once and then
# mirrored. The original compiles them into code at nnn; this compiles them into bash functions, OL_addr, that
# draw what that code draws and leave what it leaves. Its addresses are counted as the original lays it out.
declare -ai OLN=()                                 # the points each outline draws
declare -a OT1=(0111131 0111111 0111111 0111163 0311111 0146111 0111114 0700000)
declare -a OT2=(0013113 0113111 0116313 0131111 0161151 0111633 0365114 0700000)
oc() { # oc ADDRESS TABLE...: compile at ADDRESS; AC = the address after it
    local -i at=$1 w c n=0 i f6=0
    local body='' step name=OL_$1 word
    local -i addr=$1
    shift
    ((at += 3))                                    # stf 5, lac \sx1, lio \sy1
    for word in "$@"; do
        occ=0777771                                # setup \occ,6
        ((w = 8#${word#0}))
        for ((i = 0; i < 6; i++)); do
            ((c = w >> 15 & 7, w = w << 3 & M))
            oci=w
            case $c in
                0|1) step='add $ssn; swap; sub $scn; swap' ;;
                2) step='add $scm; swap; add $ssm; swap' ;;
                3) step='add $ssc; swap; sub $csm; swap' ;;
                4) step='sub $scm; swap; sub $ssm; swap' ;;
                5) step='add $csn; swap; sub $ssd; swap' ;;
                6) if ((f6)); then step='AC=ssa IO=ssi'; f6=0; else step='ssa=AC ssi=IO'; f6=1; fi
                   body+="$step"$'\n'; ((at += 2)); isp occ; continue ;;
                7) ((at += 21)); break 2 ;;
            esac
            body+="$step; dpy 0"$'\n'
            ((at += 8, n += 2))
            isp occ
        done
    done
    eval "$name() {
        local -i pass
        for ((pass = 0; pass < 2; pass++)); do
            AC=sx1 IO=sy1
            $body
            ((pass)) && break
            ((scm ^= M, ssm ^= M, T = csm, csm = ssd, ssd = T, T = ssc, ssc = csn, csn = T))
        done
        sx1=AC sy1=IO
    }"
    OLN[addr]=n
    AC=at
}

# ---- the main control routine for spaceships --------------------------------------------------------------
# a frame: ml0 to its jmp ml0; 1 when the game ended and the next was set up (nothing was drawn)
ml0() {
    local -i i j
    mtc=0773777                                    # load \mtc, -4000
    PTR=0 CT=(0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0)
    if ((MTB[0] != SS1 || MTB[1] != SS2)); then
        mdn || return 1
    else                                           # both ships out of torpedoes?
        AC=1; add ${NTR[0]}
        if ((AC & S)); then
            md1
        else
            AC=1; add ${NTR[1]}
            if ((AC & S)); then md1; else mdn || return 1; fi
        fi
    fi
    # ml1: each object: its collisions with those after it, then its calc routine
    for ((i = 0; i < NOB - 1; i++)); do
        if ((MTB[i] != 0)); then
            AC=MTB[i]; swap; idx moc
            if ! ((IO & S)); then
                for ((j = i + 1; j < NOB; j++)); do
                    AC=MTB[j]
                    ((CT[C_ML2]++))
                    ((AC & S || AC == 0)) && continue                         # spq: can it collide?
                    ((CT[C_MX1]++))
                    AC=NX1[i]; sub ${NX1[j]}; ((AC & S)) && ((AC ^= M))
                    mt1=AC; sub $ME1; ((AC & S)) || continue
                    AC=NY1[i]; sub ${NY1[j]}; ((AC & S)) && ((AC ^= M))
                    sub $ME1; ((AC & S)) || continue
                    add $mt1; sub $ME2; ((AC & S)) || continue
                    ((AC = MEX | S, MTB[i] = AC, MTB[j] = AC))               # explode
                    AC=NB1[i]; add ${NB1[j]}; ((AC ^= M)); sar 8; add 1
                    ((NA1[i] = AC, NA1[j] = AC))
                done
            fi
            ((CT[C_CALC]++))
            calc $i
            AC=NB1[i]; add $mtc; mtc=AC
        fi
        ((mas += 1, mas >= M && (mas = (mas + 1) & M)))
    done
    PTR=NOB-1
    if ((MTB[NOB - 1] != 0)); then
        calc $((NOB - 1))
        AC=NB1[NOB - 1]; add $mtc; mtc=AC
    fi
    bck                                            # mq3: the heavens
    blp                                            # the massive star
    if ((mtc & S)); then WAIT=mtc^M; mtc=0; else WAIT=1; idx mtc; fi   # count \mtc, .: the rest of the time
    CT[C_ISP]=WAIT
    return 0
}

md1() { AC=0777777^TLF; sal 1; ntd=AC; }          # the restart delay: twice a torpedo's life

mdn() { # count \ntd, ml1: on, or the game is over: the score, and the next game set up (return 1)
    isp ntd || return 0
    F1=1 F2=1
    if ((MTB[0] != SS1)); then F1=0; else idx sc1; fi
    if ((MTB[1] != SS2)); then F2=0; else idx sc2; fi
    F2=0
    a
    return 1
}

calc() { # mq4: the object's calc routine, by its address
    case $((MTB[$1] & 07777)) in
        $SS1) ((CT[C_SS]++)); ss $1 0 ;;
        $SS2) ((CT[C_SS]++)); ss $1 1 ;;
        $TCR) ((CT[C_TCR]++)); tcr $1 ;;
        $MEX) ((CT[C_MEX]++)); mex $1 ;;
        $HP1) ((CT[C_HP1]++)); hp1 $1 ;;
        $HP3) ((CT[C_HP3]++)); hp3 $1 ;;
    esac
}

# a: the end of a game: a match (\gct counts its games), the score shown (the halt) or not, the next game
a() {
    if ((gct & S)); then
        if isp gct; then
            if ((sc1 != sc2)); then a4; return; fi
            gct=0777776
        fi
    fi
    if ((TW & 040)); then a4; else a2; fi
}
a4() {
    AC=sc1 IO=sc2
    halt
    if ((TW & 040)); then a2; return; fi
    sc1=0 sc2=0
    a6
}
a6() { AC=TW; rar 6; ((AC &= 037, AC && (AC ^= M))); gct=AC; a2; }
a2() { # a new game: the tables cleared, the ships set up
    local -i i
    ((CT[C_A2]++))
    for ((i = 0; i < NOB; i++)); do MTB[i]=0 NX1[i]=0 NY1[i]=0 NA1[i]=0 NB1[i]=0 NDX[i]=0 NDY[i]=0; done
    NOM=(0 0) NTH=(0 0) NFU=(0 0) NTR=(0 0) NOT=(0 0) NCO=(0 0) NH1=(0 0) NH2=(0 0) NH3=(0 0) NH4=(0 0)
    MTB[0]=SS1 MTB[1]=SS2
    NX1[0]=0200000 NY1[0]=0200000 NX1[1]=0577777 NY1[1]=0577777
    NTH[0]=0144420
    NOT[0]=NNN
    if ((DDD & S)); then oc $NNN "${OT1[@]}"; else AC=NNN; fi
    NOT[1]=AC
    oc $AC "${OT2[@]}"
    ((NTR[0] = NTR[1] = TNO ^ M, NFU[0] = NFU[1] = FOO, NB1[0] = NB1[1] = 02000, NH2[0] = NH2[1] = MHS ^ M))
}

# ---- misc calculation routines --------------------------------------------------------------------------
mex() { # an explosion
    local -i i=$1 msh=1
    AC=0; add ${NDX[i]}; NDX[i]=AC; sar 3; add ${NX1[i]}; NX1[i]=AC
    AC=0; add ${NDY[i]}; NDY[i]=AC; sar 3; add ${NY1[i]}; NY1[i]=AC
    ((AC = NB1[i] ^ M, IO = 0)); sar 3; mxc=AC
    sub 0140; ((AC & S)) || msh=3                  # idx msh: scr 3s for scr 1s
    ((MAG = MAGN > 8, MX = NX1[i] >> 8, MY = NY1[i] >> 8))
    while :; do
        random; ((K = 0667000 | (AC & 0777)))      # mi1: scl, its count random
        random; scr 9; sir 9
        scr $msh                                   # msh: xct mst (scr 1s), or mst+1 (scr 3s)
        scl ${POP[K & 0777]}                       # mi1
        add ${NY1[i]}; swap; add ${NX1[i]}
        dpy 3; ((CT[C_MEXP]++))
        isp mxc && break
    done
    MAG=0
    isp "NA1[i]" || return 0
    MTB[i]=0
}
declare -a POP=()                                  # a shift's count: the ones in its nine bits
for ((K = 0; K < 512; K++)); do T=K; POP[K]=0; while ((T)); do ((POP[K] += T & 1, T >>= 1)); done; done

tcr() { # a torpedo
    local -i i=$1
    if ! isp "NA1[i]"; then :
    else
        ((MTB[i] = MEX | S, NA1[i] = 0777775))
        return
    fi
    AC=NX1[i]; sar 9; sar $THE
    add ${NDY[i]}; NDY[i]=AC; sar 3; add ${NY1[i]}; NY1[i]=AC
    sar 9; sar $THE
    add ${NDX[i]}; NDX[i]=AC; sar 3; add ${NX1[i]}; NX1[i]=AC
    IO=NY1[i]; dpy 1; ((CT[C_OTHER]++))
}

# ---- hyperspace ------------------------------------------------------------------------------------------
hp1() { # a ship in hyperspace, unseen, not colliding
    local -i i=$1
    if ! isp "NA1[i]"; then return; fi
    MTB[i]=HP3 NB1[i]=7
    random; scr 9; sir 9; scl $HR1
    add ${NX1[i]}; NX1[i]=AC
    swap; add ${NY1[i]}; NY1[i]=AC
    random; scr 9; sir 9; scl $HR2
    NDY[i]=AC NDX[i]=IO
    hpt=0777774
    NTH[i]=ran
    while :; do
        AC=NTH[i]
        ((AC & S)) || sub 0311040
        ((AC & S)) && add 0311040
        NTH[i]=AC
        isp hpt && break
    done
    NA1[i]=0777777^HD2
}
hp3() { # a ship breaking out of hyperspace
    local -i i=$1
    if isp "NA1[i]"; then
        MTB[i]=NH1[i] NB1[i]=02000
        isp "NH2[i]" && NH2[i]=0
        NH3[i]=0777777^HD3
        AC=NH4[i]; add $HUR; NH4[i]=AC
        random; ((AC |= S)); add ${NH4[i]}
        ((AC & S)) && return                       # it holds together
        ((MTB[i] = MEX | S, NA1[i] = 0777767, NB1[i] = 02000))
    fi
    AC=NX1[i] IO=NY1[i]; dpy 2; ((CT[C_OTHER]++))
}

# ---- the spaceship calc --------------------------------------------------------------------------------
ss() { # ss SLOT SECOND: ss1 or ss2
    local -i i=$1
    IO=CW                                          # jsp i \cwg: cli, iot 11
    (($2)) && rir 4
    scw=IO
    IO=scw; F6=0 AC=0                              # sc1: the angle
    ((IO & S)) && add $MAA
    ril 1
    ((IO & S)) && sub $MAA
    add ${NOM[i]}; NOM[i]=AC
    if ! ((SS & 040)); then NOM[i]=0; ral 7; fi
    ril 1                                          # sr8
    ((IO & S)) && F6=1
    IO=NFU[i]
    ((IO & S)) || F6=0
    add ${NTH[i]}                                  # mth
    ((AC & S)) || sub 0311040
    ((AC & S)) && add 0311040
    NTH[i]=AC
    sin_; sn=AC
    bx=0 by=0
    if ! ((SS & 01)); then                         # the star's gravity (switch 6 off)
        ((CT[C_GRAV]++))
        AC=NX1[i]; sar 9; sar 2; t1=AC
        mpy $t1 $t1; ((AC = IO >> 1 | (IO & 1) << 17))    # jda imp: the low 17 bits and the sign
        t2=AC
        AC=NY1[i]; sar 9; sar 2; t1=AC
        mpy $t1 $t1; ((AC = IO >> 1 | (IO & 1) << 17))
        add $t2; sub $STR
        if ((AC & S || AC == 0)); then pof $i; return; fi
        add $STR; t1=AC
        sqt; sar 9
        mpy $AC $t1
        scr 2
        ((SS & 020)) || scr 2                      # switch 2: a light star
        if ((AC == 0)); then
            ((CT[C_IDV]++))
            t1=IO
            AC=NX1[i]; ((AC ^= M)); idv $t1; bx=AC
            AC=NY1[i]; ((AC ^= M)); idv $t1; by=AC
        fi
    fi
    AC=0                                           # bsg
    ((NFU[i] == 0)) && F6=0
    AC=NTH[i]; cos_; cs=AC
    sar 9; sar $SAC
    ((F6)) || AC=0
    add $by
    add ${NDY[i]}; NDY[i]=AC; sar 3; add ${NY1[i]}; NY1[i]=AC
    AC=sn; sar 9; sar $SAC; ((AC ^= M))
    ((F6)) || AC=0
    add $bx
    add ${NDX[i]}; NDX[i]=AC; sar 3; add ${NX1[i]}; NX1[i]=AC
    AC=sn; sar 5; ssn=AC                           # sp1
    AC=cs; sar 5; scn=AC
    AC=NX1[i]; sub $ssn; sx1=AC; sub $ssn; stx=AC
    AC=NY1[i]; add $scn; sy1=AC; add $scn; sty=AC
    AC=sn; sar 9; ssn=AC
    AC=cs; sar 9; scn=AC
    AC=ssn; ssm=AC; add $scn; ssc=AC; ssd=AC
    AC=ssn; sub $scn; csn=AC; ((AC ^= M)); csm=AC
    AC=scn; scm=AC
    AC=0 IO=0
    ((MAG = MAGN > 8, MX = NX1[i] >> 8, MY = NY1[i] >> 8))
    dpy 0
    OL_${NOT[i]}                                   # sp5: the outline
    ((CT[C_SHIP] += OLN[NOT[i]]))
    random; sar 9; sar 4; ((AC & S)) || ((AC ^= M)); src=AC   # sq6: ranct
    IO=scw; ril 2
    if ((IO & S)); then                            # blasting: the tail
        while :; do
            AC=sn; sar 8; ssn=AC                   # sq7
            AC=cs; sar 8; scn=AC
            if isp "NFU[i]"; then NFU[i]=0; break; fi
            AC=sy1; sub $scn; sy1=AC; AC=sx1; add $ssn; sx1=AC    # st2: yincr
            IO=sy1; dpy 0; ((CT[C_FLAME]++))
            isp src && break
        done
    fi
    MAG=0
    if isp "NA1[i]"; then                          # sq9: the torpedo tube reloaded?
        NA1[i]=0
        AC=NCO[i]; ((AC ^= M))                     # mco: the previous control word
        ((SS & 010)) || AC=M
        ((AC &= scw)); ral 3
        if ((AC & S)); then                        # a launch
            if ! isp "NTR[i]"; then
                st1 $i
            else
                NTR[i]=0
            fi
        fi
    fi
    if ! isp "NH3[i]"; then return; fi             # sr5: the hyperbutton active?
    NH3[i]=0
    ((NH2[i] == 0)) && return
    ((AC = (scw ^ M | NCO[i]) & 0600000))
    ((AC)) && return
    ((NH1[i] = MTB[i], MTB[i] = HP1 | S, NA1[i] = 0777777 ^ HD1, NB1[i] = 3))
}
st1() { # a torpedo launched: an unused object
    local -i i=$1 k
    for ((k = 0; k < NOB; k++)); do ((MTB[k] == 0)) && break; done
    ((k < NOB)) || { halt_forever; return; }
    MTB[k]=TCR NX1[k]=stx NY1[k]=sty
    AC=sn; sar $TVL; ((AC ^= M)); add ${NDX[i]}; NDX[k]=AC
    AC=cs; sar $TVL; add ${NDY[i]}; NDY[k]=AC
    ((NA1[i] = RLT ^ M, NA1[k] = TLF ^ M, NB1[k] = NB1[k] & 0770000 | 020))
}
pof() { # a ship dragged into the star
    local -i i=$1
    ((CT[C_POF]++))
    NDX[i]=0 NDY[i]=0
    if ((SS & 02)); then
        ((MTB[i] = MEX | S, NA1[i] = 0777767))     # po1: now go bang
        return
    fi
    NX1[i]=0377777 NY1[i]=0377777                  # else to the antipode, unseen
    ssn=NB1[i]
    while ! isp ssn; do :; done
}

# ---- the massive star --------------------------------------------------------------------------------
blp() {
    ((SS & 01)) && return
    random; rar 9; ((AC &= 0400340, AC & S && (AC ^= 0377777))); bx=AC
    AC=ran; ral 4; ((AC &= 0400340, AC & S && (AC ^= 0377777))); by=AC
    local -i n pass
    random; sar 9; sar 5; ((AC & S)) && ((AC ^= M))
    ((n = 16 - (AC & 7)))
    ((MAG = MAGN > 8, MX = 0, MY = 0))
    AC=0 IO=0; dpy 0
    ((CT[C_SUN] += 2 * n + 1))
    for ((pass = 0; pass < 2; pass++)); do
        for ((K = 0; K < n; K++)); do add $bx; swap; add $by; swap; dpy 0; done
        ((pass)) || ((AC ^= M, IO ^= M))
    done
    MAG=0
}

# ---- the heavens: the Expensive Planetarium, 3/13/62, prs ----------------------------------------------------
bck() {
    ((SS & 04)) && return
    isp bcc || return 0
    bcc=0777775
    dislis 1 3; dislis 2 2; dislis 3 1; dislis 4 0
    isp bkc || return 0
    bkc=0777757
    AC=0777776; add $fpr; ((AC & S)) && add 020000; fpr=AC
}
dislis() { # dislis LIST BRIGHTNESS: the stars of a list that are in the window, from flo on
    local -i l=$1 b=$2 fpo fin fyn j=${FLO[$1]} q=${FQ[$1]}
    F5=0
    fpo=FLO[l] fin=FLO[l] fyn=FLO[l]+1
    while :; do
        ((CT[C_FIN]++))
        AC=SM[fin]; sub $fpr                       # fin
        if ((AC & S)); then add 02000; else add 0761777; fi
        if ((!(AC & S) && AC != 0)); then          # frr: spq
            sub 01000; sal 8
            IO=SM[fyn]; dpy $b; ((CT[C_STAR]++))
            F5=1
        else                                       # fuu
            ((F5)) && return
            ((FLO[l] += 2))
            ((FLO[l] == q)) && FLO[l]=j
        fi
        ((fyn += 1))                               # fid
        if ((fyn == q)); then                      # flp: around to the list's start
            ((fpo == j)) && return
            fin=j fyn=j+1
            continue
        fi
        ((fyn == fpo)) && return
        fin=fyn
        ((fyn += 1))
    done
}

# ---- halts --------------------------------------------------------------------------------------------
halt() { # the machine stops, AC and IO in the console's lights, until the continue switch
    if ((TEST)); then
        echo "H $(printf %o $AC) $(printf %o $IO)"
        local l
        while IFS= read -r l; do [[ $l == c ]] && return; done
        exit 0
    fi
    score_halt
}
halt_forever() { # no space for new objects
    ((TEST)) && { echo "H no space for new objects"; exit 0; }
    the_end "the PDP-1 halted: no space for new objects"
}

# ---- tests --------------------------------------------------------------------------------------------
dump_state() {
    local s t i
    printf -v s ' %o' "${MTB[@]:0:NOB}" "${NX1[@]:0:NOB}" "${NY1[@]:0:NOB}" "${NA1[@]:0:NOB}" "${NB1[@]:0:NOB}" \
        "${NDX[@]:0:NOB}" "${NDY[@]:0:NOB}" ${NOM[0]} ${NOM[1]} ${NTH[0]} ${NTH[1]} ${NFU[0]} ${NFU[1]} ${NTR[0]} \
        ${NTR[1]} ${NOT[0]} ${NOT[1]} ${NCO[0]} ${NCO[1]} ${NH1[0]} ${NH1[1]} ${NH2[0]} ${NH2[1]} ${NH3[0]} \
        ${NH3[1]} ${NH4[0]} ${NH4[1]}
    printf -v t ' %o' $ssn $scn $sx1 $sy1 $occ $oci $scm $ssm $csm $ssd $ssc $csn $ssa $ssi $bx $by $mtc \
        $((03666 + PTR)) $((03716 + PTR)) $((03752 + PTR)) $((03754 + PTR)) $((03762 + PTR)) $((03764 + PTR)) \
        $((03766 + PTR)) $((03770 + PTR)) $ntd $sc1 $sc2 $cwg $gct $moc $mt1 $mas $mxc $hpt $scw $sn $t1 $t2 \
        $cs $stx $sty $src $ran $bcc $bkc $fpr ${FLO[1]} ${FLO[2]} ${FLO[3]} ${FLO[4]}
    echo "S$s$t"         # the table (03476-03771), the variables (03223-03275), ran, bcc, bkc, fpr, the flo
}

test_main() {
    local l w
    local -i n f=0 started=0
    init_stars
    pilot_init
    while IFS= read -r l; do
        case $l in
            s\ *) SS=8#${l#s } ;;
            t\ *) TW=8#${l#t } ;;
            n\ *) PILOT[0]=${l#n } ;;
            w\ *) PILOT[1]=${l#w } ;;
            r\ *) PRAN=${l#r } ;;
            v\ LV_[A-Z]*\ [1-5]\ [0-9]*) set -- $l; eval "$2[$3]=$4" ;;     # a level's setting, to try it
            f\ *) set -- $l; n=$2 w=$3
                  ((started++)) || a6                # started at 4: a40, a6
                  while ((n-- > 0)); do
                      CW=8#$w PTS=''
                      ((PILOT[0] || PILOT[1])) && { pilots; ((TEST != 3)) && printf 'C %o\n' $CW; }
                      ml0
                      ((TEST == 3)) && continue
                      ((TEST == 2)) && { frame_time; echo "T $FT ${CT[*]}"; }
                      echo "F $((f++))"
                      echo "P$PTS"
                      dump_state
                  done ;;
        esac
    done
}

# ---- the terminal --------------------------------------------------------------------------------------
# The scope: a square of N x N braille dots (N/2 columns, N/4 rows) at R0, C0; the panel (the console) beside it
# or under it. A cell's dots: CUR (this frame) | PREV (the last one, the phosphor still glowing); SHOWN what the
# terminal has.
declare -i ROWS=24 COLS=80 N=96 W=48 R0=1 C0=1 PR=1 PC=0 PANEL=1 MAGSET=0
SCORES='' stty_g=''
declare -a BR=()
now_us() { local t=${EPOCHREALTIME/[.,]/}; NOW=$((10#$t)); }
declare -i NOW=0

init_braille() { # BR[v]: the braille character of dots v, as UTF-8 bytes (U+2800 + v)
    local -i v
    for ((v = 1; v < 256; v++)); do
        printf -v 'BR[v]' "\\xe2\\x$(printf %x $((0xa0 + (v >> 6))))\\x$(printf %x $((0x80 + (v & 63))))"
    done
    BR[0]=' '
}

layout() { # the scope and the panel for the terminal's size: the panel at the right (24 columns) or a line under
    local -i x d nr nb # the scope, whichever leaves the scope larger
    IFS=' ' read -r ROWS COLS < <(stty size 2>/dev/null)
    ((ROWS > 0 && COLS > 0)) || { ROWS=24 COLS=80; }
    ((nr = 4 * ROWS < 2 * COLS - 48 ? 4 * ROWS : 2 * COLS - 48, nr &= ~3))
    ((nb = 4 * (ROWS - 1) < 2 * COLS ? 4 * (ROWS - 1) : 2 * COLS, nb &= ~3))
    if ((nr >= nb)); then
        ((PANEL = 1, N = nr < 16 ? 16 : nr, W = N / 2))
        ((R0 = (ROWS - N / 4) / 2 + 1, C0 = (COLS - W - 24) / 2 + 1, PR = R0 + 1, PC = C0 + W + 2))
    else
        ((PANEL = 0, N = nb < 16 ? 16 : nb, W = N / 2))
        ((R0 = 1, C0 = (COLS - W) / 2 + 1, PR = ROWS, PC = 1))
    fi
    ((R0 < 1 && (R0 = 1), C0 < 1 && (C0 = 1)))
    for ((x = 0; x < 1024; x++)); do               # the display's ten bits to a dot: across, then up
        ((d = (x ^ 512) * N >> 10, XC[x] = d >> 1, XS[x] = d & 1))
        ((d = (1023 - (x ^ 512)) * N >> 10, YC[x] = (d >> 2) * W, YS[x] = (d & 3) * 2))
    done
    ((MAGSET)) || ((MAGN = 3107 / N, MAGN < 8 && (MAGN = 8), MAGN > 40 && (MAGN = 40)))
}

redraw() { # the whole screen anew
    SHOWN=()
    printf '\e[0m\e[H\e[2J'
    panel
}

panel() { # the console: the scores (in the lights at a halt in the original), the switches, the keys
    local sw='' t n w a='or      \xe2\x86\x90 \xe2\x86\x92  \xe2\x86\x91 Spc \xe2\x86\x93'
    local -i k
    for ((k = 1; k <= 6; k++)); do
        if ((SS & 1 << (6 - k))); then sw+=" $k"; else sw+=' .'; fi
    done
    printf -v a "$a"
    if ((PILOT[0])); then n="Needle  computer, ${PILOT[0]}"; else n='Needle  A D  S  W  Q'; fi
    if ((PILOT[1])); then w="Wedge   computer, ${PILOT[1]}"; else w='Wedge   J L  K  I  U'; fi
    if ((PANEL)); then
        t=$'\e['"$PR;${PC}H"'SPACEWAR! 3.1  24 sep 62'
        t+=$'\e['"$((PR + 2));${PC}H""Needle  $(printf %4d $sc1)"
        t+=$'\e['"$((PR + 3));${PC}H""Wedge   $(printf %4d $sc2)"
        t+=$'\e['"$((PR + 5));${PC}H""switches$sw"
        ((PR + 15 <= ROWS)) && {
            if ((PILOT[0] && PILOT[1])); then
                t+=$'\e['"$((PR + 7));${PC}H$n"$'\e['"$((PR + 8));${PC}H$w"
            elif ((PILOT[1])); then
                t+=$'\e['"$((PR + 7));${PC}H$n"$'\e['"$((PR + 8));${PC}H$a"$'\e['"$((PR + 9));${PC}H$w"
            else
                t+=$'\e['"$((PR + 7));${PC}H$n"$'\e['"$((PR + 8));${PC}H$w"$'\e['"$((PR + 9));${PC}H$a"
            fi
            ((PILOT[0] && PILOT[1])) || {
                t+=$'\e['"$((PR + 10));${PC}H"'       turn  thrust'
                t+=$'\e['"$((PR + 11));${PC}H"'          fire  hyper'
            }
            t+=$'\e['"$((PR + 13));${PC}H"'1-6 switches'
            t+=$'\e['"$((PR + 14));${PC}H"'P stop  Esc end'
        }
        ((LEGACY)) && ((PR + 16 <= ROWS)) && t+=$'\e['"$((PR + 16));${PC}H"'(keys held a moment)'
    else
        t=$'\e['"$PR;1H"$'\e[2K'"Needle $sc1  Wedge $sc2  switches$sw  "
        if ((PILOT[0] && PILOT[1])); then t+="computers ${PILOT[0]}:${PILOT[1]}  P Esc"
        elif ((PILOT[0])); then t+="Needle: computer ${PILOT[0]}  JLKIU/arrows Spc  1-6 P Esc"
        elif ((PILOT[1])); then t+="Wedge: computer ${PILOT[1]}  ADSWQ/arrows Spc  1-6 P Esc"
        else t+="ADSWQ JLKIU/arrows Spc  1-6 P Esc"; fi
    fi
    printf '%s' "$t"
    SCORES="$sc1 $sc2 $SS"
}

render() { # the frame's dots to the terminal: only the cells that changed
    local out='' c
    local -i v r col last=-2
    for c in ${!CUR[@]} ${!PREV[@]} ${!SHOWN[@]}; do
        ((v = ${CUR[c]:-0} | ${PREV[c]:-0}))
        ((v == ${SHOWN[c]:-0})) && continue
        if ((v)); then SHOWN[c]=v; else unset 'SHOWN[c]'; fi
        if ((c != last + 1 || c % W == 0)); then out+=$'\e['"$((R0 + c / W));$((C0 + c % W))H"; fi
        out+=${BR[v]}
        last=c
    done
    [[ -n $out ]] && printf '%s' "$out"
    [[ $SCORES == "$sc1 $sc2 $SS" ]] || panel
    ((STATS)) && printf '\e[%d;%dHcw %06o' $((PANEL ? PR + 17 : PR)) $((PANEL ? PC : COLS - 10)) $CW
    if [[ ${!CUR} == CA ]]; then declare -gn CUR=CB PREV=CA; else declare -gn CUR=CA PREV=CB; fi
    CUR=()
}

message() { # a line over the scope's bottom
    local m=$1
    printf '\e[%d;%dH\e[7m %s \e[0m' $((R0 + N / 4 - 1)) $((C0 + (W - ${#m} - 2) / 2)) "$m"
}

# ---- the keys -------------------------------------------------------------------------------------------
# The control boxes' word: the Needle's buttons in its high four bits (turn left, right, thrust, fire), the
# Wedge's in the low four; hyperspace is both turns at once. The arrows, Space (fire) and the down arrow
# (hyperspace) are a second set for the Wedge - or for the Needle when the computer flies the Wedge. With the kitty
# keyboard protocol a key is down from its press to its release; without it each key counts as down for HOLD
# microseconds after it came (its auto-repeat keeps it down).
declare -Ai KEYBITS=([a]=0400000 [d]=0200000 [s]=0100000 [w]=040000 [q]=0600000
                     [j]=010 [l]=04 [k]=02 [i]=01 [u]=014 [left]=010 [right]=04 [up]=02 [space]=01 [down]=014)
declare -Ai DOWN=() UNTIL=()
declare -i KITTY=0 HOLD=150000 PAUSED=0 GO=0 QUIT=0
arrows_to_needle() { local k; for k in left right up space down; do ((KEYBITS[$k] <<= 14)); done; }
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
    local k=$1
    [[ $k == ' ' ]] && k=space
    case $k in
        [adswqjlkiu]|left|right|up|down|space)
            (($2 != 3)) && let_go_turn $k
            if ((KITTY)); then
                if (($2 == 3)); then unset "DOWN[$k]"; else DOWN[$k]=1; fi
            else
                now_us; UNTIL[$k]=NOW+HOLD
            fi
            [[ $k == space ]] && (($2 == 1)) && GO=1 ;;
        [1-6]) (($2 == 1)) && ((SS ^= 1 << (6 - $k))) ;;
        p) (($2 == 1)) && PAUSED=1 GO=1 ;;
        enter) (($2 == 1)) && GO=1 ;;
        esc) (($2 == 1)) && QUIT=1 ;;
    esac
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

let_go_turn() { # a turn key pressed lets go of the keys turning that ship the other way: a keyboard's keys overlap
    local k o    # as a hand moves from one to the other (and a key here is held a moment after it came), and both
    local -i b=${KEYBITS[$1]} p    # turn buttons at once are hyperspace; that is Q, U and the down arrow here
    if ((b == 0400000 || b == 0200000)); then ((p = b ^ 0600000))
    elif ((b == 010 || b == 04)); then ((p = b ^ 014))
    else return; fi
    for k in "${!DOWN[@]}"; do ((KEYBITS[$k] == p)) && unset "DOWN[$k]"; done
    for k in "${!UNTIL[@]}"; do ((KEYBITS[$k] == p)) && unset "UNTIL[$k]"; done
}

arrow() { # arrow A|B|C|D KIND
    case $1 in A) key_event up $2 ;; B) key_event down $2 ;; C) key_event right $2 ;; D) key_event left $2 ;; esac
}

control_word() { # CW from the keys down now
    local k
    CW=0
    if ((KITTY)); then
        for k in "${!DOWN[@]}"; do ((CW |= KEYBITS[$k])); done
    else
        now_us
        for k in "${!UNTIL[@]}"; do
            if ((UNTIL[$k] > NOW)); then ((CW |= KEYBITS[$k])); else unset "UNTIL[$k]"; fi
        done
    fi
}

kitty_probe() { # does the terminal speak the kitty keyboard protocol? (its flags asked, then the device; half
    local r='' k     # a second for the answers, the keys typed meanwhile dropped)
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

# ---- halts and the end --------------------------------------------------------------------------------------
score_halt() { # the scores in AC and IO, the machine stopped until Space, Enter or P (the continue switch)
    panel
    message "Needle $AC  Wedge $IO - Space goes on"
    wait_go
    redraw
}
wait_go() {
    DOWN=() UNTIL=()
    GO=0
    while ((!QUIT)); do
        key_within_us 200000 || continue
        read_keys
        ((GO)) && break
        panel
    done
    PAUSED=0 GO=0 DOWN=() UNTIL=()
    ((QUIT)) && exit 0
}
the_end() { [[ -n ${1:-} ]] && ENDMSG=$1; exit 0; }
ENDMSG=''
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
    [[ -n $ENDMSG ]] && echo "$ENDMSG"
    ((STATS && FRAMES)) && echo "frames $FRAMES, bash's own time $((BUSY / FRAMES)) us a frame"
    return 0
}
on_suspend() { terminal_off; trap - TSTP; kill -TSTP $$; }
on_resume() { local IFS=$' \t\n'; terminal_on; redraw; trap on_suspend TSTP; now_us; NEXT=NOW; }
declare -i RESIZED=0 NEXT=0 T0=0 BUSY=0 FRAMES=0 STATS=${SPACEWAR_STATS:-0}   # STATS: bash's own time, at the end

play() {
    local -i behind
    init_braille
    init_stars
    ((PILOT[0] || PILOT[1])) && pilot_init
    ((PILOT[1] && !PILOT[0])) && arrows_to_needle
    now_us; ((PRAN = NOW & 0x7fffffff))
    layout
    redraw
    a6                                             # started at 4: a40, a6
    now_us; NEXT=NOW
    while ((!QUIT)); do
        if ((RESIZED)); then RESIZED=0; layout; CA=() CB=(); redraw; fi
        read_keys
        if ((PAUSED)); then message 'stopped - P goes on'; wait_go; redraw; now_us; NEXT=NOW; continue; fi
        control_word
        pilots
        ((STATS)) && now_us && ((T0 = NOW))
        ml0
        render
        ((STATS)) && now_us && ((BUSY += NOW - T0, FRAMES++))
        frame_time
        ((NEXT += FT))
        now_us
        ((NOW > NEXT + 250000)) && NEXT=NOW         # too far behind: from now on
        while ((NOW < NEXT)); do                   # the rest of the frame's time: keys taken as they come
            ((behind = NEXT - NOW, behind > 3000 && (behind = 3000)))
            snore_us $behind
            read_keys
            now_us
        done
    done
}

main() {
    if ((TEST)); then test_main; exit 0; fi
    [[ -t 0 && -t 1 ]] || { echo "spacewar needs a terminal"; exit 1; }
    [[ -n ${EPOCHREALTIME:-} ]] || { echo "bash 5 or newer is needed (EPOCHREALTIME)"; exit 1; }
    local rows cols
    IFS=' ' read -r rows cols < <(stty size 2>/dev/null)
    ((${rows:-24} >= 24 && ${cols:-80} >= 80)) ||
        { echo "Terminal should be at least 80x24, current size is ${cols}x${rows}"; exit 1; }
    ((MAGN)) && MAGSET=1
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
