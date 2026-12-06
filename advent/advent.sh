#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev

# ADVENT (Colossal Cave, in Russian) written in pure bash
#
# The original is ADVENT.SAV of the disk image rk6.dsk, with its data files AINDX.DAT and ATEXT.DAT: Crowther
# and Woods' Adventure of 1977, the 350-point version, translated into Russian ("ГДЕ-ТО НЕПОДАЛЕКУ ЕСТЬ
# КОЛОССАЛЬНАЯ ПЕЩЕРА...") by the terminal systems bureau of Kurganpribor, Kurgan, whose address the
# instructions give beside DECUS's - RT-11 FORTRAN IV, overlaid, for the DVK and its KOI-7 terminal. Its source
# is lost; this version is its machine code read back (advent/tools/README.md): Woods' FORTRAN, his labels and
# names, with the changes of the Russian one - its vocabulary matched by the first four letters, its random
# numbers (SYSLIB's RAN, seeded by the date), games saved and restored, its output by the FORTRAN runtime. The
# program's numbers and texts (the cave, its travel table and the 849 records of ATEXT.DAT) are its own, kept
# in its KOI-7: the terminal shows them in its Russian set (after SO: 0100-0137 the small Cyrillic letters,
# 0140-0176 the capitals), as the line here does too.
#
# Somewhere nearby is Colossal Cave: find its fifteen treasures and bring them to the building; mind the dwarves.
# Commands are a word or two: ВОЙДИ, ВОЗЬМИ ЛАМПУ, СВЕТ, ВНИЗ, С (north), ИМУЩЕСТВО ... - "ПОМОГИ" and
# "СПРАВКА" tell more; ЭФФЕКТ is the score, СЧЕТ quits. Lines are typed as RT-11 took them: echoed, Delete and Ctrl-U to correct, Return to end.
# The Cyrillic letters may be typed either way: as such, or as the Latin ones of KOI-7 (w - В, q - Я, ~ - Ч,
# { - Ш, } - Щ, ` - Ю, | - Э, x - Ь, y - Ы, j - Й, v - Ж, c - Ц, h - Х); Latin capitals are the small Cyrillic
# letters, as the terminal's own keyboard had them. ЗАПИШИ (or СОХРАНИ) saves the game in ~/.advent (the
# original's ASAVE.DAT: one from the disk image may be copied there), ВОССТАНОВИ restores it. Ctrl-Z suspends,
# Ctrl-C quits.

set -u
export LC_ALL=C

usage() {
    echo "usage: $0 [-b baud] [-h]"
    echo "  -b baud   the terminal line's speed: 4800 (the default, the DVK's), 9600, ...; 0 - no limit"
    echo "commands: one or two words in Russian (see the top of this file); Ctrl-C quits"
    echo "the saved game: ~/.advent (\$ADVENT_SAVE)"
    exit 0
}

declare -i BAUD=4800
while getopts ":b:h" opt; do
    case $opt in
        b) [[ $OPTARG =~ ^[0-9]{1,6}$ ]] || usage; BAUD=10#$OPTARG ;;
        *) usage ;;
    esac
done

# For tests: ADVENT_TEST=1 runs the program on a script from stdin instead of the keyboard, and prints its output
# as the terminal got it, its bytes as they were (advent/tools/adventorig.py runs the original the same way).
# Lines: "k c" a key (its code, as the KOI-7 keyboard sent it) typed when the program reads a line and the line is
# not finished; "d m d y" the date (month, day, year - 1900); "s b0 b1 ..." the saved game's bytes (the file is
# $ADVENT_SAVE). The script's end ends the run.
TEST=${ADVENT_TEST:-0}
SAVE_FILE=${ADVENT_SAVE:-$HOME/.advent}

declare -a CHR=()
init_chr() { local -i n; local h; for ((n = 1; n < 256; n++)); do printf -v h '%02x' $n; printf -v 'CHR[n]' "\\x$h"; done; }

# ---- the data: made by tools/mkdata.py from the original (AINDX.DAT, ATEXT.DAT) ----
# The COMMON as the program has it when it first asks (Woods' names; arrays from 1): the texts' first records in
# ATEXT.DAT - RTEXT (messages), LTEXT and STEXT (the locations' long and short descriptions), PTEXT (the objects'),
# CTEXT (the classes of CVAL's scores); the vocabulary - KTAB the words' numbers (1-99 motions, 1000+ objects,
# 2000+ verbs, 3000+ messages; -1 its end) and ATAB1, ATAB2 their first four letters (KOI-7, two to a word); the
# travel table - KEY(L) its first entry for location L, each entry TRAVV (the motion; 1 any; negative: the
# location's last), TRAVC (the condition: 0 always, 1-99 a percentage, 100+K carrying K, 200+K K here, 300+K+100N
# PROP(K) not N) and TRAVD (where to: a location, 301-303 special, 500+M message M); the objects - PLACE, FIXED,
# ATLOC (the first one at a location), LINK (the next), PROP, PLAC and FIXD (where they start); COND (the
# locations' bits: lit, liquids, hints), ABB, ACTSPK, HINTS(H, 1-4) (H + 20 x (i - 1): turns, cost, question,
# hint), HINTLC, HINTED, the dwarves' DLOC, ODLOC, DSEEN; DSEEN, HINTED and the like are logicals: -1 true
declare -ia RTEXT=(0 505 521 522 524 525 526 527 528 529 530 531 533 534 535 536 538 539 540 541 543 544 547 548 549 550 551 553 554 555 556 558 559 560 561 562 563 564 565 566 567 568 569 570 571 572 573 574 575 576 577 578 597 598 599 600 601 603 605 606 609 610 611 612 615 620 621 623 624 625 628 629 630 631 633 634 635 636 637 638 639 640 642 646 648 650 652 0 0 0 653 654 655 656 657 658 659 660 661 662 663 665 666 667 669 670 671 672 673 674 675 676 677 679 680 682 683 684 686 687 688 690 692 694 697 698 699 701 702 706 709 711 713 716 720 723 724 727 728 729 731 732 733 755 756 757 759 760 761 762 764 765 766 767 768 770 771 774 776 779 780 781 782 785 787 789 790 791 792 794 795 796 797 798 799 800 801 802 803 804 806 807 808 809 812 813 815 820 821 822 824 825 826 828 830 831 832 833 834 835 837 838 0 0 0 0)
declare -ia KTAB=(0 2 2 3 4 5 6 7 7 7 8 8 8 9 10 11 11 11 11 12 12 13 14 15 16 17 18 19 19 20 21 22 23 23 24 25 26 27 28 29 29 29 29 30 30 30 31 32 33 34 35 36 37 38 39 40 41 42 43 43 44 44 45 45 46 46 47 48 49 50 51 52 53 54 55 56 57 57 57 57 58 59 60 61 62 63 64 65 66 67 69 70 71 72 73 74 75 76 76 77 1001 1001 1002 1002 1002 1003 1004 1005 1006 1007 1008 1008 1009 1010 1010 1011 1012 1013 1014 1015 1016 1016 1016 1016 1017 1018 1018 1019 1019 1019 1019 1020 1020 1021 1021 1022 1023 1024 1024 1025 1026 1027 1027 1028 1029 1030 1031 1032 1033 1034 1035 1036 1037 1037 1038 1038 1039 1040 1050 1050 1051 1052 1052 1053 1053 1053 1054 1055 1055 1055 1056 1056 1056 1057 1058 1058 1058 1059 1060 1060 1061 1062 1062 1063 1064 2001 2001 2001 2001 2001 2001 2001 2001 2002 2002 2002 2002 2002 2002 2002 2003 2003 2003 2003 2003 2004 2004 2005 2006 2006 2007 2007 2007 2008 2008 2009 2009 2009 2010 2010 2010 2011 2011 2011 2011 2011 2011 2011 2012 2012 2012 2012 2012 2013 2014 2014 2015 2016 2017 2017 2018 2019 2019 2020 2021 2022 2022 2023 2023 2023 2023 2024 2025 2025 2025 2025 2025 2026 2027 2028 2029 2030 2030 2030 2030 2030 2031 2031 2032 2032 3001 3002 3003 3004 3005 3050 3050 3050 3050 3050 3050 3050 3050 3051 3051 3064 3066 3066 3068 3069 3079 3079 3079 3079 3079 3079 3079 3139 3142 3147 -1)
declare -ia ATAB1=(0 28516 28520 26743 28528 28528 25964 28791 29296 24932 24942 25975 28535 28516 29811 28279 24942 31095 31095 25722 28516 30575 28528 27507 29291 28528 30050 28535 28279 28528 30064 25972 29296 30068 26990 24939 25966 26983 26999 30583 25975 30583 31095 28279 28787 28279 28017 29296 29300 24955 30059 25964 29296 28520 29296 28535 24942 25982 28535 8311 24954 8314 25971 8307 26464 8288 30579 30560 31328 31347 25199 31076 29811 24946 12889 28528 29551 29296 29300 29545 28528 28523 25981 27760 30056 28524 26743 27760 25971 25968 25982 30064 28518 29295 24939 28525 24954 27751 28523 24946 27755 27755 24940 30579 28518 25970 27755 29296 29296 24955 29808 29808 30564 28528 24930 28026 24946 24942 24946 29557 30070 31095 20563 21282 28263 28526 28526 26992 26992 25701 25701 30050 30064 28535 28535 24941 25978 24946 24934 24946 29811 25972 26982 28532 26994 26992 29284 29296 29300 29300 25965 28531 30071 25959 30561 28532 24930 24944 28538 24947 27745 25971 27763 24939 24939 29284 28525 30067 32113 24940 27249 27249 28263 29300 24951 29288 29551 31337 27760 26992 25974 28523 25968 29296 25955 25966 28535 25956 28528 29813 28528 24954 24948 29282 31095 29551 25203 29807 29551 29807 27507 28519 28528 29296 28514 29807 29807 26990 24954 24954 30579 27511 24954 28528 31095 28535 28026 28523 26996 29557 27509 29296 25954 28532 25705 29545 24932 28528 29793 25205 29299 25717 29296 25964 31589 30059 31095 29300 26987 25965 32371 32105 24942 28009 28523 24942 24942 31351 25956 28528 31351 26236 29291 25968 25958 30054 30054 29291 27006 24946 24946 28516 24944 24954 24954 28531 24958 29303 29559 28535 29291 25968 25958 30054 30054 26995 25185 24939 27003 28518 27763 26999 28528 28528 8255 25956 28523 31095 29296 30068 21830 30052 30052 29291 28534 27507 24954 29811 28787 27760 8224)
declare -ia ATAB2=(0 28530 28012 25711 30066 25972 8307 29285 25711 30828 24954 28274 30586 26988 28789 8293 30066 28520 25706 28257 8301 24946 28532 27745 30575 31340 31084 25706 29813 25975 29811 28269 26735 28270 27514 30830 27509 24935 8292 29285 26738 8224 25979 8224 29557 31337 8289 30565 29541 26983 28528 28535 30561 27756 26489 30828 8292 25970 29811 8224 24944 8224 25975 8224 8224 8224 8224 8224 8224 8224 28524 24946 28261 25210 8224 28260 28525 30575 28271 27763 8300 28269 30828 29801 26471 27005 25711 26720 29291 25981 25970 28520 26227 25961 25975 27756 24944 30561 29806 30586 32352 32352 28781 29797 24942 25979 29797 29813 29813 26983 25449 32361 29285 30052 26738 29029 32115 28772 28523 29300 28274 30064 19525 17744 28015 8310 26998 24957 30077 8289 8309 31092 31098 24932 30052 27763 27506 29811 28531 29811 27745 30830 30055 28528 30067 24946 27489 28783 27759 27759 30564 25199 27500 31338 28532 26482 24948 24940 28524 28525 24941 25970 29801 28269 25965 26465 25966 25710 27497 25970 24931 28515 31333 31333 30074 29557 28523 28021 29793 24946 32365 25975 29554 28273 30832 26995 30842 30322 28010 32097 30060 30568 27005 29551 29282 28535 28530 30064 24948 26987 30305 28535 8298 26991 28018 29291 28535 29822 29291 30580 29797 24684 26486 24935 27755 28268 29029 25964 28520 28528 28530 26479 26983 24944 8297 27763 30828 25975 27489 27237 31329 29281 25193 8298 8312 24955 25968 8297 30830 28276 29797 8297 25706 32117 28018 28528 25964 29295 28532 28516 31090 25958 27493 29547 29547 8224 8301 29793 24948 25210 29811 29811 31349 28528 26992 29288 31091 28005 28528 29555 27493 29547 29547 8224 8301 29549 24946 24948 24954 30059 30561 25703 30059 28525 8224 25970 24944 24939 26991 24941 19267 24946 24946 29797 24944 29042 28260 28783 24946 30585 8224)
declare -ia ATLOC=(0 0 0 1 0 0 0 0 3 103 4 5 0 8 7 107 0 12 50 11 0 0 0 25 0 24 0 51 52 53 54 0 0 0 0 27 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 125 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 56 0 9 57 10 29 0 0 59 13 0 14 0 0 16 0 0 23 127 26 0 0 0 0 0 32 0 31 0 131 132 0 0 0 37 63 0 0 35 0 0 0 0 0 0 0 0 0 38 0 0 0 0 0 0 0 0 0 0)
declare -ia LINK=(0 2 19 0 0 0 0 0 0 0 40 0 0 60 0 0 0 0 0 20 0 0 0 0 0 0 0 0 0 58 0 62 33 0 0 64 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 112 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 162 133 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0)
declare -ia PLACE=(0 3 3 8 10 11 0 14 13 94 96 19 17 101 103 0 106 0 0 3 3 0 0 109 25 23 111 35 0 97 0 119 117 117 0 130 0 126 140 0 96 0 0 0 0 0 0 0 0 0 18 27 28 29 30 0 92 95 97 100 101 0 119 127 130 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0)
declare -ia FIXED=(0 0 0 9 0 0 0 15 0 -1 0 -1 27 -1 0 0 0 -1 0 0 0 0 0 -1 -1 67 -1 110 0 -1 -1 121 122 122 0 -1 -1 -1 -1 0 -1 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 121 0 -1 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0)
declare -ia PTEXT=(0 358 360 363 366 368 370 372 375 378 381 383 386 390 393 395 398 0 0 400 402 406 407 408 410 418 422 424 426 429 431 433 438 442 446 448 453 456 458 461 464 0 0 0 0 0 0 0 0 0 466 468 470 472 474 476 478 482 484 489 491 493 495 498 500 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 502)
declare -ia ABB=(0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0)
declare -ia CVAL=(0 35 100 130 200 250 300 330 349 9999 0 0 0)
declare -ia KEY=(0 1 17 26 34 45 54 62 75 87 96 105 118 127 135 146 162 163 172 175 188 189 190 191 198 200 204 205 214 221 224 229 231 232 240 243 246 252 257 265 271 272 280 285 288 292 298 300 302 304 306 310 314 320 323 325 329 331 337 339 340 347 350 354 356 364 376 383 388 392 398 402 405 410 413 417 419 420 424 425 426 430 432 434 437 440 442 444 446 452 453 454 459 462 465 472 476 478 484 487 492 500 503 506 512 515 518 521 531 542 545 547 553 563 566 567 568 570 579 581 585 587 591 601 606 614 620 626 631 638 646 650 660 670 680 690 700 710 720 730 740 0 0 0 0 0 0 0 0 0 0)
declare -ia PLAC=(0 3 3 8 10 11 0 14 13 94 96 19 17 101 103 0 106 0 0 3 3 0 0 109 25 23 111 35 0 97 0 119 117 117 0 130 0 126 140 0 96 0 0 0 0 0 0 0 0 0 18 27 28 29 30 0 92 95 97 100 101 0 119 127 130 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0)
declare -ia FIXD=(0 0 0 9 0 0 0 15 0 -1 0 -1 27 -1 0 0 0 -1 0 0 0 0 0 -1 -1 67 -1 110 0 -1 -1 121 122 122 0 -1 -1 -1 -1 0 -1 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 121 0 -1 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0)
declare -ia ACTSPK=(0 24 29 0 33 0 33 38 38 42 14 43 110 29 110 73 75 29 13 59 59 174 109 67 13 147 155 195 146 110 13 13 13 0 0 0)
declare -ia COND=(0 5 1 5 5 1 1 5 17 1 1 0 0 32 0 0 2 0 0 64 2 2 2 0 6 0 2 0 0 0 0 2 2 0 0 0 0 0 4 0 2 0 128 128 128 128 136 136 136 128 128 128 128 128 136 128 136 0 8 2 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 2 128 128 136 0 0 8 136 128 0 2 2 0 0 0 0 4 0 0 0 256 257 256 0 0 0 0 0 0 512 0 0 0 0 4 0 1 1 0 0 0 0 0 8 8 8 8 9 8 8 8 8 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0)
declare -ia HINTS=(0 0 9999 9999 4 5 8 75 25 20 0 0 0 0 0 0 0 0 0 0 0 0 10 5 2 2 2 4 5 3 0 0 0 0 0 0 0 0 0 0 0 0 0 0 62 18 20 176 178 180 0 0 0 0 0 0 0 0 0 0 0 0 0 0 63 19 21 177 179 181 0 0 0 0 0 0 0 0 0 0 0)
declare -ia PROP=(0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 -1 -1 -1 -1 -1 -1 -1 -1 -1 -1 -1 -1 -1 -1 -1 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0)
declare -ia HINTLC=(0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0)
declare -ia DSEEN=(0 0 0 0 0 0 0)
declare -ia DLOC=(0 19 27 33 44 64 114)
declare -ia ODLOC=(0 0 0 0 0 0 0)
declare -ia CTEXT=(0 840 841 842 843 844 845 846 847 848 0 0 356)
declare -ia STEXT=(0 291 292 293 294 295 296 297 298 299 300 301 0 302 303 304 0 305 306 307 0 0 0 308 309 310 0 0 0 0 0 0 0 311 0 312 313 0 0 314 0 315 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 316 0 0 317 318 0 0 319 0 320 321 322 0 0 323 0 0 324 0 0 0 0 0 0 0 0 0 0 0 0 0 325 0 0 326 327 0 0 328 329 330 331 332 333 334 335 336 0 0 337 0 338 339 340 341 0 342 0 343 344 345 346 0 0 0 347 348 349 350 351 352 353 354 355 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0)
declare -ia LTEXT=(0 1 3 5 6 8 9 10 12 15 17 19 23 24 27 29 32 33 35 37 39 40 41 42 44 46 48 49 50 52 53 55 56 57 59 60 66 68 70 71 73 75 78 79 80 81 82 83 84 85 86 87 88 89 90 91 92 93 96 97 99 102 104 106 107 111 113 116 121 125 126 127 129 131 132 135 136 137 139 140 142 143 144 145 146 147 148 149 150 152 153 154 156 159 160 161 164 166 170 173 176 178 180 182 186 187 188 198 199 201 207 213 216 217 221 222 231 237 240 242 243 244 245 246 248 251 254 270 273 275 277 280 281 282 283 284 285 286 287 288 289 0 0 0 0 0 0 0 0 0 0)
declare -ia TRAVV=(0 2 44 29 3 12 19 43 5 13 14 46 30 6 45 43 -63 2 12 7 43 45 30 6 45 -46 3 11 32 44 62 65 5 -14 4 12 45 6 43 44 29 5 46 30 -63 9 43 30 6 7 45 6 44 -46 2 45 9 43 44 30 6 -46 12 4 45 6 43 44 5 15 16 46 60 14 -30 6 43 44 46 12 4 13 45 3 19 30 -3 11 29 11 17 18 19 44 31 -51 11 20 21 43 19 22 44 51 -31 63 64 17 18 23 24 43 25 19 29 44 62 -31 63 64 30 43 51 19 29 44 -31 63 64 51 25 43 23 31 -44 63 64 51 23 43 30 31 34 30 33 -44 36 46 7 38 44 10 30 45 29 31 34 35 23 43 29 -55 -1 38 43 39 7 41 42 44 69 -41 38 11 -45 10 29 43 45 36 46 37 44 7 45 49 49 -66 -1 -1 -1 43 42 44 61 30 31 -52 29 -11 29 11 56 -56 -1 39 7 41 42 43 69 41 45 -44 38 11 46 45 55 30 -52 38 11 -45 38 11 43 44 -29 1 -1 -1 65 46 43 53 54 44 71 -71 30 55 -29 43 55 -39 43 17 29 52 44 -70 44 17 30 31 -56 56 29 11 60 14 30 4 -5 43 23 30 52 58 -70 -1 46 29 23 56 43 45 44 -17 29 45 43 46 -44 44 46 -43 43 30 46 -45 44 45 43 46 29 -30 44 -11 43 -11 29 -11 43 -44 43 44 30 -46 44 29 43 -46 44 43 46 29 45 -30 44 45 -46 44 -11 44 45 30 -43 29 -11 30 56 44 46 45 -43 43 -11 -1 43 29 17 44 45 30 -52 43 45 -46 44 45 43 -46 46 -11 29 56 59 44 70 45 74 -43 43 44 46 61 29 29 29 45 45 45 30 -30 47 44 46 25 43 50 -72 43 44 42 30 -31 46 29 56 -45 30 61 46 46 45 -75 45 30 23 -46 48 46 -45 70 49 45 48 -72 46 17 -11 43 44 44 -30 46 -45 -45 43 44 45 -17 -46 -1 45 44 46 -43 44 -11 46 -11 46 43 -44 45 44 -50 43 -11 29 -11 29 -30 30 56 43 39 44 -27 -1 -1 45 73 23 30 -56 46 43 -45 46 27 -11 46 27 23 45 3 73 -45 46 11 27 -44 44 -11 48 44 17 29 45 -73 46 72 -44 50 73 43 23 -43 44 23 11 44 71 71 47 -22 46 71 -11 30 74 -11 29 38 30 46 46 -46 29 74 -30 29 11 -74 29 44 -43 46 49 47 48 29 50 43 44 45 -30 43 45 46 47 48 49 50 29 30 43 -44 46 45 -75 44 -39 45 30 39 56 30 -30 49 45 43 50 48 47 44 30 29 -46 46 11 -109 -48 -49 47 -30 49 41 42 69 47 41 41 39 -39 30 -29 45 11 43 -7 45 -43 43 11 45 -7 47 41 42 69 49 41 39 77 28 -40 44 43 77 28 -40 44 47 36 48 37 30 28 -40 46 77 45 28 43 -17 46 23 11 77 30 -39 44 11 17 77 -28 45 29 77 46 30 40 -28 44 29 77 43 19 40 3 -28 44 11 77 -28 44 48 50 49 47 29 30 45 46 -43 50 29 45 46 44 49 47 43 30 -48 29 30 44 47 49 43 45 50 48 -46 47 45 50 48 43 30 46 29 44 -49 45 48 30 46 43 44 49 47 50 -29 43 44 29 49 30 46 50 48 47 -45 48 47 46 30 29 50 45 49 43 -44 30 43 47 29 44 45 46 48 49 -50 49 50 43 44 45 30 48 29 46 -47 45 -11 0 0 0 0 0 0 0 0 0)
declare -ia TRAVC=(0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 50 50 50 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 303 303 303 0 303 303 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 303 0 0 0 0 0 0 0 0 0 0 0 0 303 0 0 0 0 0 0 0 0 303 0 0 0 0 0 0 0 303 0 0 0 0 150 150 150 0 0 0 0 0 0 0 0 0 0 0 150 150 150 150 150 150 0 0 0 0 0 312 412 412 412 412 412 0 0 0 0 0 0 0 311 311 311 311 311 311 0 35 211 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 724 0 0 312 412 412 412 412 412 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 524 0 0 0 0 0 0 0 0 159 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 100 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 80 0 80 50 0 60 75 0 80 0 0 0 80 0 0 50 0 0 0 0 0 0 0 0 0 0 0 0 331 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 331 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 309 309 309 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 159 0 0 0 0 0 0 0 0 0 0 0 0 114 115 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 95 95 95 95 95 95 95 95 95 0 0 0 0 0 0 0 0 40 40 40 50 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 233 233 233 233 332 0 332 0 0 0 0 0 0 0 0 0 0 0 0 0 0 233 233 233 233 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0)
declare -ia TRAVD=(0 2 2 2 3 3 3 3 4 4 4 4 4 5 5 5 8 1 1 1 1 1 1 5 5 5 1 1 1 1 11 33 79 79 1 1 1 5 5 5 5 7 7 7 8 4 4 4 5 5 5 6 5 5 1 1 4 4 4 4 5 5 1 4 4 5 5 5 8 8 8 8 595 595 595 5 5 5 5 1 7 7 7 9 9 9 593 8 8 593 10 10 10 10 14 11 9 9 9 9 11 11 11 11 14 8 9 10 10 10 10 10 12 12 12 12 3 14 8 9 11 11 11 13 13 13 14 8 9 11 12 12 14 14 14 8 9 11 13 13 20 20 20 15 16 16 18 18 17 17 17 19 19 19 22 22 22 22 22 22 14 34 14 15 15 596 21 597 597 597 597 27 15 15 15 15 15 15 28 28 29 29 30 30 32 74 32 74 0 0 15 67 67 68 68 25 25 648 67 67 23 23 31 26 88 596 21 597 597 597 597 17 40 41 19 19 19 33 33 36 36 19 19 19 19 19 19 62 62 89 90 19 3 28 34 34 34 35 302 100 33 33 15 33 33 20 37 37 28 28 39 65 36 36 38 38 38 37 37 37 595 595 595 595 595 36 36 64 64 64 65 41 42 42 42 42 27 59 60 60 41 42 43 45 80 42 44 45 43 48 50 82 42 43 46 47 87 87 45 45 45 45 44 44 50 51 44 49 51 52 49 50 52 53 50 51 52 53 55 86 51 52 54 53 53 52 55 56 57 55 55 13 13 55 58 83 84 57 57 27 41 41 41 61 62 62 62 60 62 107 60 63 30 61 62 62 39 39 39 65 65 103 103 106 64 66 556 68 556 70 39 556 72 71 556 106 65 67 556 77 96 556 97 66 23 23 24 24 23 69 69 65 68 68 120 119 109 113 71 65 65 111 65 70 110 65 118 73 97 97 72 72 72 19 120 121 75 76 77 75 75 78 66 66 77 3 42 80 80 81 80 80 44 44 57 84 85 57 83 114 83 83 52 52 45 45 25 25 25 20 92 92 25 23 95 95 95 72 72 88 93 94 92 92 92 92 92 92 95 95 95 611 94 94 92 91 66 66 66 72 72 98 98 98 97 97 99 98 98 301 301 100 301 301 301 99 302 33 101 101 100 100 100 103 103 103 102 102 104 618 619 64 103 103 105 104 104 103 64 65 108 131 132 133 134 135 136 137 138 139 61 556 556 556 556 556 556 556 556 556 106 626 69 113 113 71 20 70 50 50 50 53 45 131 132 133 134 135 136 137 138 139 140 109 109 109 84 116 115 593 118 660 660 660 660 661 303 21 596 72 117 69 69 653 653 69 74 74 74 653 653 123 660 660 660 660 303 596 124 126 129 122 124 124 126 129 123 125 125 128 128 128 126 129 124 124 126 126 127 127 125 125 125 124 610 610 125 125 125 124 126 124 124 124 129 129 129 126 128 128 124 130 130 130 130 126 129 129 124 126 107 132 133 134 135 136 137 138 139 112 107 131 133 134 135 136 137 138 139 112 107 131 132 134 135 136 137 138 139 112 107 131 132 133 135 136 137 138 139 112 107 131 132 133 134 136 137 138 139 112 107 131 132 133 134 135 137 138 139 112 107 131 132 133 134 135 136 138 139 112 107 131 132 133 134 135 136 137 139 112 107 131 132 133 134 135 136 137 138 112 112 112 0 0 0 0 0 0 0 0 0)
declare -ia HINTED=(0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0)
# the COMMON's words: the constants (the objects' and verbs' numbers, sizes) and the variables' first values
declare -i TABSIZ=300 HOLDNG=0 W42532=849 W42534=742 CLSSES=10 OLDLOC=-1 LOC=-1 NEWLOC=0
declare -i HNTMAX=9 TALLY=15 TALLY2=0 CHLOC=114 CHLOC2=140 DFLAG=0 DALTLC=18 KEYS=1
declare -i LAMP=2 GRATE=3 CAGE=4 ROD=5 ROD2=6 STEPS=7 BIRD=8 DOOR=9
declare -i PILLOW=10 SNAKE=11 FISSUR=12 TABLET=13 CLAM=14 OYSTER=15 MAGZIN=16 DWARF=17
declare -i KNIFE=18 FOOD=19 BOTTLE=20 WATER=21 OIL=22 PLANT=24 PLANT2=25 AXE=28
declare -i MIRROR=23 DRAGON=31 CHASM=32 TROLL=33 TROLL2=34 BEAR=35 MESSAG=36 VEND=38
declare -i BATTER=39 NUGGET=50 COINS=54 CHEST=55 EGGS=56 TRIDNT=57 VASE=58 EMRALD=59
declare -i PYRAM=30 PEARL=61 RUG=62 CHAIN=64 BACK=8 LOOK=57 CAVE=67 NULL=21
declare -i ENTRNC=3 DPRSSN=63 SAY=3 LOCK=6 THROW=17 FIND=19 INVENT=20 TURNS=0
declare -i LMWARN=0 KNFLOC=0 DETAIL=0 ABBNUM=5 NUMDIE=0 MAXDIE=3 DKILL=0 FOOBAR=0
declare -i BONUS=0 CLOCK1=30 CLOCK2=50 CLOSNG=0 PANIC=0 CLOSED=0 GAVEUP=0 SCORNG=0
declare -i STREAM=14 SPICES=63 MAXTRS=79 W60264=0 POUR1=20304 POUR2=21077 WEST1=17751 WEST2=21587
declare -i ENTE1=20037 ENTE2=17748
# ATEXT.DAT: its records' message numbers (XK; a new number - a new text) and texts (XT; KOI-7, the blank
# pairs at the end cut as SPEAK cuts them)
declare -ia XK=(0 1 1 2 2 3 4 4 5 6 7 7 8 8 8 9 9 10 10 11 11 11 11 12 13 13 13 14 14 15 15 15 16 17 17 18 18 19 19 20 21 22 23 23 24 24 25 25 26 27 28 28 29 30 30 31 32 33 33 34 35 35 35 35 35 35 36 36 37 37 38 39 39 40 40 41 41 41 42 43 44 45 46 47 48 49 50 51 52 53 54 55 56 57 57 57 58 59 59 60 60 60 61 61 62 62 63 64 64 64 64 65 65 66 66 66 67 67 67 67 67 68 68 68 68 69 70 71 71 72 72 73 74 74 74 75 76 77 77 78 79 79 80 81 82 83 84 85 86 87 88 88 89 90 91 91 92 92 92 93 94 95 95 95 96 96 97 97 97 97 98 98 98 99 99 99 100 100 101 101 102 102 103 103 103 103 104 105 106 106 106 106 106 106 106 106 106 106 107 108 108 109 109 109 109 109 109 110 110 110 110 110 110 111 111 111 112 113 113 113 113 114 115 115 115 115 115 115 115 115 115 116 116 116 116 116 116 117 117 117 118 118 119 120 121 122 123 123 124 124 124 125 125 125 126 126 126 126 126 126 126 126 126 126 126 126 126 126 126 126 127 127 127 128 128 129 129 130 130 130 131 132 133 134 135 136 137 138 139 140 -1 1 2 3 4 5 6 7 8 9 10 11 13 14 15 17 18 19 23 24 25 33 35 36 39 41 57 60 61 64 66 67 68 71 74 88 91 92 95 96 97 98 99 100 101 102 103 106 108 109 110 111 113 115 116 117 118 122 123 124 125 126 127 128 129 130 0 -1 1 0 2 0 100 3 0 100 4 0 5 0 6 0 7 0 100 8 0 100 9 0 100 10 0 11 0 100 12 0 100 200 13 0 0 14 0 15 0 100 16 0 19 0 20 0 100 200 21 22 23 0 24 0 100 200 200 300 400 500 25 0 100 200 26 0 27 0 28 0 100 29 0 30 0 31 0 100 100 200 32 0 0 100 33 0 100 200 34 0 35 0 100 200 300 36 0 0 37 0 38 0 0 39 0 100 40 0 50 0 51 0 52 0 53 0 54 0 55 0 56 0 100 200 57 0 58 0 100 200 300 59 0 60 0 61 0 62 0 100 63 0 64 0 100 200 -1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 2 3 3 4 5 6 7 8 9 10 11 11 12 13 14 15 15 16 17 18 19 19 20 21 21 21 22 23 24 25 26 26 27 28 29 30 30 31 32 33 34 35 36 37 38 39 40 41 42 43 44 45 46 47 48 49 50 51 51 51 51 51 51 51 51 51 51 51 51 51 51 51 51 51 51 51 52 53 54 55 56 56 57 57 58 59 59 59 60 61 62 63 63 63 64 64 64 64 64 65 66 66 67 68 69 69 69 70 71 72 73 73 74 75 76 77 78 79 80 81 81 82 82 82 82 83 83 84 84 85 85 86 90 91 92 93 94 95 96 97 98 99 100 100 101 102 103 103 104 105 106 107 108 109 110 111 112 112 113 114 114 115 116 117 117 118 119 120 120 121 121 122 122 123 123 123 124 125 126 126 127 128 128 128 128 129 129 129 130 130 131 131 132 132 132 133 133 133 133 134 134 134 135 136 136 136 137 138 139 139 140 141 142 142 142 142 142 142 142 142 142 142 142 142 142 142 142 142 142 142 142 142 142 142 143 144 145 145 146 147 148 149 149 150 151 152 153 154 154 155 156 156 156 157 157 158 158 158 159 160 161 162 162 162 163 163 164 164 165 166 167 168 168 169 170 171 172 173 174 175 176 177 178 179 179 180 181 182 183 183 183 184 185 185 186 186 186 186 186 187 188 189 189 190 191 192 192 193 193 194 195 196 197 198 199 199 200 201 -1 35 100 130 200 250 300 330 349 9999 -1 0)
XT=(''
$'ty stoi{x w konce dorogi pered nebolx{im kirpi~nym zdaniem. '
$'wokrug tebq les. nebolx{oj ru~ej wytekaet iz-pod stroeniq wniz po lo}ine'
$'ty wzo{el na holm, raspolovennyj w lesu. tropinka petlqet '
$'obratno wniz, k drugoj storone holma. wdali widneetsq zdanie. '
$'ty wnutri zdaniq, w prekrasnom dome dlq kladoiskatelej s rodnikom wnutri'
$'ty w lesnoj doline bliz ru~xq, ~xi wody pada`t wniz s kamenistogo '
$'plato.'
$'ty w otkrytom lesu s ob{irnoj dolinoj s odnoj storony.'
$'ty w otkrytom lesu wblizi doliny i dorogi.'
$'u twoih nog woda potoka whodit w 5 sm ras}elinu mevdu kamnqmi.'
$'nive po ruslu - golye kamni.'
$'ty w 7 metrowoj lo}ine, dno kotoroj sower{enno goloe. na powerhnosti'
$'ustanowlena krepkaq stalxnaq re{etka so starinnym zamkom, '
$'wmontirowannaq w beton.  suhoe ruslo wedet k nizine.'
$'ty w malenxkoj komnate, prikrytoj swerhu stalxnoj re{etkoj 1*1 m. '
$'nizkij laz wedet po walunam na zapad. '
$'ty polze{x po bulyvniku po tesnoj tropinke. ~to-to mercaet w'
$'wosto~noj storone prohoda.'
$'ty sredi razwalin. krugom hlam, namytyj s powerhnosti. nizkij,'
$'{irokij, bulyvnyj prohod zabit ilom i oblomkami. opasnyjj kanxon wedet'
$'wwerh na zapad. nadpisx na stene glasit:'
$'                "magi~eskoe slobo huggu". '
$'ty nahodi{xsq w neudobnom izwilistom wosto~no-zapadnom kanxone. '
$'ty w welikolepnoj palate 10 metrowoj wysoty. steny ee budto zamerz{ie '
$'reki oranvewogo kamnq. wyhod iz palaty wedet na wostok ~erez opasnyj'
$'kanxon i po udobnomu prohodu na zapad.'
$'u twoih nog malenxkaq qma, dy{a}aq klubami belogo tumana. wosto~nyj '
$'prohod zdesx kon~aetsq nebolx{oj tre}inoj wedu}ej nawerh. '
$'ty na terrase. wse storony otkryty. {irokaq kamennaq lestnica '
$'wedet wniz. holodnyj weter duet nad lestnicej. na terrase za toboj estx '
$'tropa.'
$'tre}ina sli{kom uzka, ~toby projti. '
$'ty na wosto~nom kra` ras}eliny, razdelq`}ej zal popolam.'
$'zdesx o~enx plotnyj tuman i ras}elina sli{kom {irokaq,~toby pereprygnutx'
$'ty w nizkoj komnate s nebrevnoj nadpisx` na stene. nadpisx glasit:'
$'       "tebe ne podnqtx |to po stupenqm " '
$'ty wo dworce korolq gor.ots`da movno wyjti w l`bu` storonu. '
$'estx prohody ne sewer, sewerozapad, zapad, `g, wwerh. '
$'ty levi{x na dne qmy so slomanoj {eej.'
$'tebe ne sleduet delatx |togo. '
$'po sklonu ne wskarabkatxsq. '
$'ty na zapadnoj storone komnaty s dwumq qmami. na |toj storone nad qmoj'
$'w stene estx bolx{oj proem. '
$'ty na dne wosto~noj qmy komnaty dwuh qm.'
$'w odnom uglu qmy nebolx{aq maslqnaq luva. '
$'ty na dne zapadnoj qmy, komnaty dwuh qm. nad toboj, na wysote 8 metrow'
$'w stene estx bolx{oj proem. '
$'ty karabkae{xsq wwerh po rasteni` i proleze{x ~erez proem wwerhu. '
$'ty na zapadnoj storone ras}eliny w zale tumanow.'
$'ty w nizkom pohode, idu}em s sewera na `g u otwerstiq w polu. '
$'otwerstie wedet wniz k prohodu, idu}emu s wostoka na zapad. '
$'ty w `vnoj komnate. '
$'ty w zapadnoj komnate zala gornogo korolq. tropa idet wwerh i na'
$'zapad.'
$'>$< '
$'zmeq ne puskaet was.'
$'ty w bolx{oj komnate s wyhodom na `g i na zapad. wosto~naq stena'
$'razru{ena. w centre komnaty wyse~eno "Y2".'
$'ty w kamennom zawale. pows`du tre}iny.'
$'ty u nizkogo okna, wyhodq}ego na ogromnu` qmu, konca kotoroj ne widno.'
$'dno qmy widneetsq 15 metrami nive. kluby belogo tumena zakrywa`t dno qmy'
$'stanowqsx plotnee k prawomu kra`. sledy w pyli goworqt o tom, ~to kto-to'
$'nedawno byl zdesx. prqmo naprotiw tebq w 8 metrah estx takoe ve okno, '
$'wyhodq}ee w oswe}ennu` komnatu. w nem widna priza~naq figura, '
$'smotrq}aq na tebq.'
$'ty w grqznom razru{ennom prohode. na wostok idet laz. na zapad'
$'bolx{oj prohod. nad wami perehod w drugoj prohod. '
$'ty na kra` nebolx{oj ~istoj qmy.'
$' laz wedet na zapad.'
$'ty na dne qmy s nebolx{im ru~ejkom, kotoryj so~itsq ~erez tre}iny.'
$'ty w bolx{oj komnate,zapolnenoj pylxnymi kamnqmi. w polu bolx{oe'
$'otwerstie. pows`du tre}iny i estx prohod wedu}ij na wostok. '
$'ty polze{x po o~enx nizkomu {irokomu prohodu, parallelxnomu zalu tumanow'
$'i nahod}emusq sewernee. '
$'ty na zapadnoj storone zala tumanow. nizkij, {irokij laz prdolvaetsq'
$'na zapad, a drugoj idet na sewer. na `ge w 2 metrah nad polom estx'
$'malenxkij prohod. '
$'ty w labirinte malyh prohodow. 00 '
$'ty w labirinte malyh prohodow. 01 '
$'ty w labirinte malyh prohodow. 02 '
$'ty w labirinte malyh prohodow. 03 '
$'   tupik  !!!! 04 '
$'   tupik  !!!! 05 '
$'   tupik  !!!! 06 '
$'ty labirinte iskriwlennyh prohodow. 07'
$'ty labirinte iskriwlennyh prohodow. 08'
$'ty labirinte iskriwlennyh prohodow. 09'
$'ty labirinte iskriwlennyh prohodow. 10'
$'ty labirinte iskriwlennyh prohodow. 11'
$'   tupik  !!!! 12 '
$'ty labirinte iskriwlennyh prohodow. 13'
$'   tupik  !!!! 14 '
$'ty u kraq 10 metrowoj qmy, wdolx steny kotoroj idet massiwnaq oranvewaq '
$'kolonna. ty move{x spolzti wniz po kolonne, no ne smove{x podnqtsq'
$'nawerh. labirint prodolvaetsq na |tom urowne. '
$'   tupik  !!!! 15 '
$'ty prolez po o~enx nizkomu {irokomu prohodu, parallelxnomu zalu tumanow '
$'i nahodq}emusq sewernee.'
$'ty w wosto~nom konce o~enx dlinnogo zala, po-widimomu bez bokowyh kom-'
$'nat.  na wostoke nizkij {irokij laz idet wwerh.  na sewere krugloe 60 sm'
$'OTwerstie wedet wniz. '
$'ty na zapadnoj storone o~enx dlinnogo ni~em ne prime~atelxnogo zala. on '
$'soedinqetsq s uzkim prohodom, idu}im s sewera na `g.'
$'ty na perekrestke wysokogo prohoda, idu}ego s sewera na `g i nizkogo, '
$'idu}ego s wostoka na zapad. '
$'tupik.'
$'ty u zaputannogo perekrestka.  nizkij laz s sewera, po kotoromu movno '
$'projti tolxko na korto~kah, soedinqetsq s bolee wysokim lazom s wostoka,'
$'obrazuq udobnyj prohod na zapad.  nad perekrestkom estx bolx{aq komnata.'
$'wozduh zdesx syroj. '
$'ty w puhowoj komnate, dlinnom prohode s wostoka na zapad so mnovestwom'
$'otwetwlenij. wyjti iz nego movno na sewer, `g, wwerh ili wniz.'
$'ty w komnate, steny kotoroj napomina`t {wejcarskij syr.  widny prohody, '
$'wedu}ie na wostok, zapad, sewero-wostok i sewero-zapad.  ~astx komnaty'
$'zawalena kamnqmi. '
$'ty u wosto~nogo konca komnaty dwuh qm.  pol pokryt tonkimi kamennymi'
$'plitami, kotorye obleg~a`t spusk w qmy.  mevdu qmami estx putx, soedinq-'
$'`}ij prohody s wostoka i zapada.  ws`du melkie dyry, no tolxko odin '
$'proem dostato~no welik. on w stene prqmo nad zapadnoj qmoj, no tebe do'
$'nego ne dotqnutsq.'
$'ty w {irokoj nizkoj okrugloj komnate, pol kotoroj gigantskaq plita, '
$'upaw{aq s potolka (komnata plity).  na wostoke i zapade byli kogda-to '
$'{irokie prohody, no teperx oni zawaleny walunami.  nizkie uzkie prohody '
$'wedut na sewer i `g.  `vnyj prohod uhodit na zapad, ogibaq waluny.'
$'ty w skrytom kanxone, idu}em s sewera na `g nad bolx{oj komnatoj. '
$'ty w skrytom kanxone, idu}em s sewera na `g nad {irokim prohodom. '
$'ty w skrytom kanxone na perekrestke treh kanxonow, wedu}ih na sewer, `g '
$'i `go-wostok.  sewernyj kanxon rawen po wysote ostalxnym wmeste wzqtym. '
$'ty w {irokoj nizkoj komnate.  lazy wedut na sewer, `go-wostok i '
$'`go-zapad.'
$'tupikowyj laz.'
$'ty w skrytom kanxone, wedu}em s wostoka na zapad.  on peresekaet drugoj,'
$'kotoryj o~enx uzok i nive perwogo na 5 metrow.  esli ty spusti{xsq wniz,'
$'to podnqtxsq nawerh uve ne smove{x. '
$'ty w ras{irenii o~enx uzkogo kanxona, idu}ego s sewera na `g. '
$'kanxon stanowitsq sli{kom uzkim, ~toby prodolvatx dwivenie na `g. '
$'ty w wysokom kanxone, wedu}em s wostoka na zapad.  uzkij laz wedet na '
$'sewer.  pohove, ~to ~erez metr on ras{irqetsq.'
$'kanxon upiraetsq w nagromovdenie walunow -- tupik. 16 '
$'potok wytekaet ~erez paru kanalizacionnyh trub, diametrom 0.3 metra.'
$'blagorazumnee wospolxzowatxsq wyhodom.'
$'ty w labirinte perepleta`}ihsq malenxkih hodow, wse pohovi. 17'
$'tupik. 18 '
$'tupik. 19 '
$'ty w labirinte perepleta`}ihsq malenxkih hodow, wse pohovi. 20'
$'ty w labirinte perepleta`}ihsq malenxkih hodow, wse pohovi. 21'
$'tupik. 22 '
$'tupik. 23 '
$'ty w labirinte perepleta`}ihsq malenxkih hodow, wse pohovi. 24'
$'ty w dlinnom tesnom koridore, tqnu}emsq na zapad.  w wosto~nom konce'
$'koridora dyra, ~erez kotoru` widna krona kakogo-to rasteniq.'
$'zdesx ne po ~emu wskarabkiwatxsq. '
$'ty wskarabkalsq po rasteni` i wylez iz qmy. '
$'ty na wer{ine krutogo sklona nad bolx{oj komnatoj. ty move{x spustitxsq,'
$'no ne smove{x wybratxsq obratno.  estx prohod, wedu}ij nazad na sewer.'
$'ty w gigantskoj komnate.  potolok sli{kom wysok, ~toby twoq lampa mogla '
$'oswetitx ego.  wyhody wedut na wostok, sewer i `g.  na zapadnoj stene '
$'nacarapana nadpisx: "kreks peks feks fu" (zaklinanie!!) '
$'prohod zdesx perekryt nedawnim obwalom. '
$'ty w konce ogromnogo prohoda, wedu}ego s sewera na `g.'
$'ty w bolx{om grote, gde stremitelxnyj potok padaet swerka`}ej wodqnoj '
$'stenoj w rewu}ij wodoworot i is~ezaet ~erez otwerstie w polu. '
$'prohody wedut na `g i zapad.'
$'ty w mqgkoj komnate.  steny uwe{any tqvelymi {torami, na polu worsistyj '
$'palas.  potolok zaros mhom. '
$'|to wosto~naq komnata.  drewnqq wosto~naq pe}ernaq rospisx pokrywaet'
$'steny.  slegka podnimaqsx, prohod wedet wpered na sewer, drugoj wedet '
$'na `go-wostok.  laz, po kotoromu movno projti tolxko na korto~kah, idet '
$'na zapad. '
$'ty sledue{x {irokoj tropinkoj wdolx wne{nego kraq bolx{ogo grota. daleko'
$'wnizu skwozx plotnyj belyj tuman donosqtsq strannye zwuki.  tuman podni-'
$'maetsq wwerh skwozx tre}inu w potolke.  tropinka wedet na `g i na zapad.'
$'ty w alxkowe.  kavetsq, ~to nepodaleku sewero-zapadnyj prohod ras{irqet-'
$'sq.  o~enx uzkij tunnelx wedet na wostok.  kavetsq, on sovmet tebq w'
$'lepe{ku, esli pojti po nemu. w konce tunnelq widen neestestwennyj swet. '
$'ty w malenxkoj komnate, oswe}ennoj neestestwennym zelenym swetom.  o~enx'
$'uzkij tunnelx wyhodit na zapad. temnyj koridor wedet na sewero-wostok.'
$'ty w temnoj komnate.  koridor, wedu}ij na `g, qwlqetsq edinstwennym '
$'wyhodom.'
$'ty w swod~atom zale. korallowyj prohod kogda-to prodolvalsq wwerh i na'
$'wostok ots`da, no teperx on zawalen.  wozduh pahnet morskoj wodoj.'
$'ty w bolx{oj komnate, wyse~ennoj w osado~noj porode.  potolok i steny '
$'pokryty okamenew{imi oblomkami rakowin moll`skow.  melkij prohod wedet'
$'wniz, a drugoj so stupenxkami wwerh.  nizkij laz, po kotoromu movno '
$'prodwigatxsq tolxko na korto~kah, whodit s `ga. '
$'ty w dlinnom naklonnom koridore s {erohowatymi stenami. '
$'ty w kamennom me{ke okolo treh metrow w okruvNosti. '
$'ty u whoda w bolx{oj prohod, wedu}ij na wostok. malenxkie prohody '
$'idut na zapad i wwerh. zametny sledy nedawnih zemlqnyh rabot. znak w'
$'w wozduhe glasit: '
$'----------------------------------------------------------------------'
$'                       prohod zapre}en !!!!!'
$'  ots`da idet stroitelxstwo nowoj  o~eredi kolossalxnoj pe}ery. '
$''
$'               ( stroitelxno - montavnoe  uprawlenie wigdor~ika)'
$'______________________________________________________________________'
$'               prodolvajte na swoj strah i risk '
$'ty w labirinte pereputannyh malenxkih hodow, wse raznye. 25 '
$'ty w konce wladenij s m u wigdor~ika. prohody wedut wo *wseh* '
$'naprawleniqh. '
$'ty w kanxone, idu}em s sewera na `g okolo 8 metrow {irinoj. pol pokryt'
$'belym tumanom, polzu}em s sewera. steny podnima`tsq wwerh bolee '
$'~em na 30 metrow. wysoko nad toboj, posredine kanxona paralelxno stenam '
$'wisit ogromnoe dwuhstoronnee zerkalo (zerkalo, o~ewidno, prednazna~eno'
$'dlq gnomow, kotorye, kak izwestno, krajne t}eslawny).  na wysote 15 m '
$'w obe steny wdelany nebolx{ie okna. '
$'ty u nizkogo okna, wyhodq}ego na ogromnu` qmu, konca kotoroj ne widno.'
$'dno qmy neqsno widneetsq 15 metrami nive. kluby belogo tumana zakrywa`t '
$'dno qmy, stanowqsx plotnee k lewomu kra`.  sledy w pyli u okna goworqt'
$'o tom, ~to kto-to nedawno byl zdesx.  prqmo naprotiw tebq w 8 metrah'
$'estx takoe ve okno, wyhodq}ee w oswe}ennu` komnatu.  w nem widna priz-'
$'ra~naq figura, smotrq}aq na tebq.                                      ,'
$'bolx{oj stalaktit opuskaetsq s potolka i po~ti dostigaet pola.'
$'ty move{x spustitxsq po nemu i sprygnutx na pol, no ty ne smove{x '
$'wskarabkatxsq nazad.'
$'ty w malenxkom labirinte pereputannyh hodow, wse razli~ny. 26 '
$'ty na kra` bolx{ogo podzemnogo wodoema. plotnye oblaka belogo tumana'
$'zapolnq`t komnatu i bystro podnima`tsq wwerh. ozero pitaetsq potokom, '
$'kotoryj wytekaet iz otwerstiq w stene s wysoty okolo treh metrow i {umno'
$'padaet w wodu gde-to w tumane.  edinstwennyj putx wedet nazad na `g.'
$'tupik. 27 '
$'ty w sewero-wosto~noj ~asti ogromnoj komnaty, e}e bolx{ej ~em gigant- '
$'skaq.  |to hranili}e dlq programmy "ADVENTURE". '
$'massiwnye fakely wysoko wwerhu zaliwa`t komnatu dymnym veltym swetom. '
$'wokrug tebq razbrosany butylki (wse pustye), tiho {elestit plantaciq'
$'molodyh bobowyh pobegow, mnovestwo ustric, swqzka ~ernyh prutxew s'
$'rvawymi zwezdami na koncah, a takve nabor lamp.  u odnoj steny na polu, '
$'gromko hrapq, spit ogromnoe mnovestwo gnomow.  rqdom napisano:'
$'"ne bespokoj gnomow!"  ogromnoe zerkalo wisit na protiwopolovnoj stene'
$'i otravaet drugoj konec komnaty, gde movno razglqdetx wsq~eskie we}i. '
$'ty w `go-zapadnom konce hranili}a. s odnoj storony qma, polnaq l`tyh'
$'zelenyh zmej. s drugoj-rqd malenxkih pletenyh kletok, w kavdoj iz koto- '
$'ryh sidit malenxkaq grustnaq pti~ka.  w uglu levit swqzka ~ernyh'
$'prutxew s rvawym sledom na koncah.  wokrug razbrosano mnogo barhatnyh '
$'podu{ek.  ogromnoe zerkalo tqnetsq na sewero-wostok.  u twoih nog bolx- '
$'{aq stalxnaq re{etka s nadpisx`: "sokrowi}nica. kl`~i w glawnoj kontore"'
$'ty na kra` bolx{oj glubokoj propasti.  tqvelyj belyj tuman podnimaetsq'
$'snizu, skrywaq protiwopolovnyj kraj. na `go-zapad, w storonu koridora '
$'wetrow, wedet tropinka. '
$'ty w koridore wetrow, kotoryj do beskone~nosti tqnetsq w oboih naprawle-'
$'niqh. '
$'ty w skrytom kanxone, wyhodq}em na sewer i wostok.'
$'ty w skrytom kanxone, wyhodq}em na sewer i wostok.'
$'ty w skrytom kanxone, wyhodq}em na sewer i wostok.'
$'ty na drugom kra` propasti. tropinka wedet na sewero-wostok.'
$'ty w dlinnom koridore, kotoryj tqnetsq s zapada na wostok.  wdali sly{no'
$'slaboe gromyhanie.'
$'ty na razwilke tropinok. lewaq tropinka idet na sewero-wostok.  tqve- '
$'loe gromyhanie kavetsq grom~e w |tom naprawlenii.  prawaq tropinka idet '
$'na `go-wostok po udobnomu sklonu.  osnownoj prohod whodit s zapada. '
$'zdesx teplye steny.  s sewera sly{en monotonnyj rew, nastolxko gromkij, '
$'~to, kavetsq, drovit wsq pe}era.  drugoj prohod wedet na `g, a na wostok'
$'nizkij laz. '
$'ty pered zahwatywa`}im duh zreli}em.  daleko wnizu aktiwnyj wulkan, '
$'izwerga`}ij ogromnye potoki raskalennoj lawy, pada`}ej wniz w bezdnu. '
$'raskalennye kamni napolnq`t samye otdalennye ugolki pe}ery krowawo- '
$'krasnym bleskom, pridawaq wsemu vutkij swerh\'estestwennyj wid.  wozduh'
$'napolnen merca`}imi iskrami pepla i tqvelym zapahom sery.  steny tak'
$'gorq~i, ~to nelxzq prikosnutxsq, a grom wulkana zaglu{aet wse ostalxnye '
$'zwuki.  miriady perepletenyh obrazowanij iz ~istogo belogo alebastra, '
$'sostawlq`}ih wysokij zub~atyj potolok, otbrasywa`t na steny zlowe}ie'
$'teni.  po odnu storonu glubokoe u}elxe, zapolnennoe pri~udliwym haosom'
$'kamnej, kotoryj kavetsq sooruveniem dxqwola.  ogromnyj potok pyla`}ih '
$'oblomkow iz nedr wulkana prokladywaet putx ~erez u}elxe i otwesno padaet'
$'w bezdonnu` qmu daleko slewa ot tebq.  sprawa, posredi zlowe}e puzyrq}e-'
$'gosq sernogo ozera, na golom ostrowe nepererywno izwergaetsq ogromnyj '
$'gejzer, okutannyj  klubami para.  daleko sprawa pylaet ognem stena, ~to '
$'pridaet dopolnitelxnoe adskoe welikolepie |toj dxqwolxskoj scene. temnyj'
$'zlowe}ij prohod wedet na `g.'
$'ty w nebolx{oj komnate, zapolnennoj bolx{imi walunami.  steny o~enx '
$'gorq~ie, i ot |togo wozduh w komnate udu{a`}e varok.  edinstwennyj'
$'wyhod wedet na zapad, otkuda donositsq slaboe gromyhanie. '
$'ty ide{x wdolx udobnogo pologogo prohoda sewer/`g, okajmlennogo '
$'izwestkowymi obrazowaniqmi pri~udliwoj formy. '
$'ty stoi{x pered whodom w bolx{u` pustu` komnatu.  nadpisx pered whodom'
$'glasit: "wnimanie!  w komnate medwedx!" '
$'ty wnutri pustoj komnaty.  za iskl`~eniem pyli w centre komnaty ni~ego'
$'net.  sledy w pyli idut k dalxnemu koncu komnaty.  edinstwennyj wyhod '
$'tam, otkuda ty pri{el.'
$'ty w labirinte perepleta`}ihsq malenxkih hodow, wse razli~ny. 27'
$'ty w malenxkom labirinte perepletennyh hodow, wse razli~ny. 28'
$'ty w perepleta`}emsq labirinte malenxkih hodow, wse razli~ny. 29'
$'ty w perepleta`}emsq malenxkom labirinte hodow, wse razli~ny. 30'
$'ty w perepletennom malenxkom labirinte hodow, wse razli~ny. 31'
$'ty w perepletennom labirinte malenxkih hodow, wse razli~ny. 32'
$'ty w malenxkom perepletennom labirinte hodow, wse razli~ny.  33 '
$'ty w labirinte malenxkih perepleta`}ihsq hodow, wse razli~ny. 34'
$'ty w labirinte malenxkih perepletennyh hodow, wse razli~ny. 35'
$'tupik. 36 '
$'END.'
$'ty snowa w konce dorogi.'
$'ty w holle. '
$'ty wnutri zdaniq. '
$'ty w doline.'
$'ty w lesu.'
$'ty w lesu.'
$'ty u }eli w rusle ru~xq.'
$'ty pered re{etkoj.'
$'ty pod re{etkoj.'
$'ty w bulyvnom laze. '
$'ty sredi razwalin.'
$'ty w pti~xej komnate. '
$'ty nawerhu nebolx{oj qmy. '
$'ty w tumane.'
$'ty na wosto~nom kra` ras}eliny. '
$'ty w komnate zolotogo samorodka.'
$'ty w holle gornogo korolq.'
$'ty w zapadnom kra` komnaty dwuh qm. '
$'ty w wosto~noj qme. '
$'ty w zapadnoj qme.'
$'ty w "Y2".'
$'ty u okna w propastx. '
$'ty w grqznom prohode. '
$'ty w komnate pylxnyh kamnej.'
$'ty w zapadnom konce zala tumanow. '
$'ty na kra` qmy. '
$'ty w wosto~noj ~asti dlinnogo zala. '
$'ty w zapadnoj ~asti dlinnogo zala.'
$'ty u zaputannogo perekrestka. '
$'ty w komnate so stenami kak iz {wejcarskogo syra. '
$'ty w wosto~noj ~asti komnaty dwuh qm. '
$'ty w komnate plity. '
$'ty u sliqniq treh skrytyh kanxonow. '
$'ty w skrytom kanxone idu}em s wostoka na zapad nad uzkim kanxonom.'
$'ty w uzkom koridore.'
$'ty u obrywa nad bolx{oj komnatoj. '
$'ty w gigantskoj komnate.'
$'ty w grote s wodopadom. '
$'ty w mqgkoj komnate.'
$'ty w wosto~noj komnate. '
$'ty w tumannom grote.'
$'ty w alxkowe. '
$'ty w izumrudnoj komnate.'
$'ty w temnoj komnate.'
$'ty w swod~atom zale.'
$'ty w moll`skowoj komnate. '
$'ty u whoda w bolx{oj prohod.'
$'ty w lowu{ke. '
$'ty w zerkalxnom kanxone.'
$'ty u okna w propastx. '
$'ty na wer{ine stalaktita. '
$'ty u podzemnogo wodoema.'
$'ty w sewero-wosto~nom konce.'
$'ty w `go-zapadnom konce.'
$'ty na `go-zapadnom kra` propasti. '
$'ty w naklonnom koridore.'
$'ty na sewero-wosto~nom kra` propasti. '
$'ty w koridore.'
$'ty u razwilki tropinok. '
$'ty u teplyh sten. '
$'ty pered zahwatywa`}im duh zreli}em.'
$'ty w komnate s walunami.'
$'ty w izwestnqkowom koridore.'
$'ty pered pustoj komnatoj. '
$'ty w pustoj komnate.'
$''
$''
$'swqzka kl`~ej '
$'na zemle neskolxko kl`~ej.'
$'mednyj fonarx '
$'lampa edwa swetit.'
$'swetit lampa. '
$'*re{etka'
$'re{etka zakryta.'
$'re{etka otkryta.'
$'pletenaq kletka '
$'rqdom s toboj walqetsq malenxkaq pletenaq kletka. '
$'~ernyj prut '
$'u twoih nog levit 1.5-metrowyj ~ernyj prut s rvawoj zwezdoj na konce. '
$'~ernyj prut '
$'u twoih nog levit 1.5-metrowyj ~ernyj prut s rvawym sledom na konce.'
$'*stupeni'
$'grubye kamennye stupeni wedut w glubx qmy.'
$'grubye kamennye stupeni wedut nawerh. '
$'malenxkaq pti~ka w kletke '
$'zdesx }ebe~et malenxkaq weselaq pti~ka. '
$'malenxkaq pti~ka w kletke.'
$'*zarvawlennaq dwerx '
$'putx na sewer pregravdaet massiwnaq rvawaq dwerx. '
$'putx na sewer idet ~erez massiwnu` rvawu` dwerx.'
$'barhatnaq podu{ka '
$'na polu levit malenxkaq barhatnaq podu{ka.'
$'*zmeq '
$'ogromnaq, zelenaq, l`taq zmeq pregravdaet putx! '
$'>$<   (prognana pro~x)'
$'*ras}elina'
$'>$< '
$'hrustalxnyj most perekinut ~erez ras}elinu. '
$'hrustalxnyj most is~ez! '
$'*nadpisx na kamne '
$'massiwnaq kamennaq plita, wdelannaq w stenu, glasit:'
$'"slawa prines{emu lu~ sweta w temnoe carstwo!"'
$'gigantskaq rakowina  >wor~it!<'
$'zdesx estx gromadnaq rakowina s plotno somknutymi stworkami.'
$'gigantskaq ustrica  >stonet!< '
$'zdesx estx gromadnaq ustrica s plotno somknutymi stworkami. '
$'interesno! kavetsq, ~to-to napisano na nivnej storone ustricy.'
$'"SPELUNKER TODAY" '
$'zdesx levit neskolxko swevih nomerow vurnala "SPELUNKER TODAY". '
$'wkusnaq pi}a'
$'zdesx estx pi}a.'
$'malenxkaq butylka '
$'zdesx estx butylka s wodoj. '
$'zdesx estx pustaq butylka.'
$'zdesx estx butylka s maslom.'
$'woda w butylke'
$'maslo w butylke '
$'zerkalo '
$'>$< '
$'*rastenie '
$'w qme rastet malenxkoe kro{e~noe rastenie, {ep~u}ee "wody, wody, ..." '
$'w te~enie neskolxkih sekaund rastenie be{eno rastet.'
$'s rewom "wody!! wody!!" bobowyj stebelx 4-h metrowoj wysoty '
$'wytqnulsq iz qmy. '
$'rastenie intensiwno rastet, po~ti zapolniw dno qmy. '
$'gigantskij bobowyj stebelx wytqnulsq na wsem puti do proema wwerhu. '
$'ty perepoliwal rastenie!  ono medlenno pogibaet, pogibaet, pogibaet...'
$'*lovnoe rastenie (widno w komnate dwuh qm kogda dostato~no wysokoe) '
$'>$< '
$'wer{ina 4-h metrowogo bobowogo steblq tqnetsq iz zapadnoj qmy.'
$'ogromnyj bobowyj stebelx wyros iz zapadnoj qmy do samogo proema.'
$'*stalaktit'
$'>$< '
$'*prizra~naq figura'
$'kavetsq, ~to prizra~naq figura pytaetsq priwle~x twoe wnimanie. '
$'topor gnoma '
$'zdesx levit malenxkij topor.'
$'malenxkij topor levit rqdom s medwedem. '
$'*naskalxnye risunki '
$'>$< '
$'*pirat'
$'>$< '
$'*drakon '
$'ogromnyj, zelenyj, l`tyj drakon pregravdaet putx. '
$'pozdrawlq` tebq!  ty tolxko ~to uni~tovil drakona swoimi golymi '
$'rukami!  (neweroqtno, ne prawda li?)'
$'telo mertwogo, ogromnogo, zelenogo drakona levit u steny. '
$'*propastx '
$'is~ezaq w tumane, ~erez propastx tqnetsq most, spletenyj iz prutxew.'
$'na mostu ustanowlen znak: "stop!  plati trolqm!"'
$'na dne propasti widny oblomki mosta i mertwyj medwedx.'
$'*trollx '
$'mogu~ij trollx ohranqet most i trebuet dragocennosti za prohod. '
$'trollx wyhodit iz-pod mosta i pregravdaet tebe putx.'
$'>$<   (prognan pro~x) '
$'*lovnyj trollx'
$'trolx nigde ne widen. '
$'>$<   (medwedx ispolxzuet soob}enie 141)'
$'iz dalxnego konca komnaty tebq razglqdywaet swirepyj pe}ernyj medwedx!'
$'w uglu spokojno sidit podobrew{ij pe}ernyj mi{ka. '
$'umirotworennyj mi{ka brodit nepodaleku. '
$'>$<   (mertw) '
$'*soob}enie wo wtorom labirinte'
$'razma{istym po~erkom na zemle nacarapano soob}enie: '
$'"|to ne tot labirint, gde pirat prq~et sunduk s sokrowi}ami." '
$'*wulkan i/ili gejzer'
$'>$< '
$'*awtomat'
$'zdesx nahoditsq bolx{oj awtomat.  instrukciq na nem glasit: '
$'"~toby polu~itx swevie batarei, opusti s`da monety".'
$'batarei '
$'zdesx ime`tsq swevie batarei. '
$'wokrug razbrosany ispolxzowannye batarei. '
$'*palas i/ili moh'
$'>$< '
$'krupnyj samorodok zolota'
$'zdesx levit krupnyj swerka`}ij samorodok zolota!'
$'rossypx almazow '
$'zdesx estx almazy!'
$'slitki serebra'
$'zdesx estx slitki serebra!'
$'dragocennosti '
$'zdesx estx dragocennosti! '
$'redkie monety '
$'zdesx mnogo monet!'
$'sunduk s sokrowi}ami'
$'zdesx piratskij sunduk s sokrowi}ami! '
$'zolotye qjca'
$'zdesx levit ogromnoe gnezdo, polnoe zolotyh qic!'
$'gnezdo s zolotymi qjcami is~ezlo! '
$'gotowo! '
$'inkrustirowannyj trezubec '
$'zdesx levit inkrustirowannyj dragocennostqmi trezubec!'
$'faqnsowaq waza'
$'zdesx estx izq}naq dragocennaq faqnsowaq waza!'
$'waza izq}no pokoitsq na barhatnoj podu{ke.'
$'pol usypan nik~emnymi oblomkami faqnsa. '
$'faqnsowaq waza rassypalasx s izq}nym zwonom.'
$'izumrud s qjco'
$'zdesx estx izumrud, razmerom s golubinoe qjco!'
$'platinowaq piramida '
$'zdesx estx platinowaq piramida, so storonoj 15 sm!'
$'swerka`}aq vem~uvina'
$'u steny levit swerka`}aq vem~uvina! '
$'persidskij kower'
$'na polu razostlan persidskij kower! '
$'na persidskom kowre rastqnulsq drakon!! '
$'redkie prqnosti '
$'zdesx estx redkie prqnosti! '
$'zolotaq cepx'
$'na polu levit zolotaq cepx! '
$'medwedx prikowan k stene zolotoj cepx`! '
$'k stene prikowana zolotaq cepx! '
$''
$'gde-to nepodaleku estx kolossalxnaq pe}era, w kotoroj odnim fortuna '
$'ulybalasx i oni nahodili dragocennosti i zoloto, no goworqt, byli i '
$'takie, kotorye wo{li w nee i bolx{e ih nikogda i nikto ne widel.  hodqt '
$'sluhi, ~to w pe}ere dejstwuet ne~istaq sila.  q budu twoimi glazami i '
$'rukami.  naprawlqj menq komandami iz odnogo-dwuh slow s neobhodimymi'
$'predlogami.  q raspozna` slowa po perwym {esti bukwam.  nekotorye slowa '
$'ty move{x sokra}atx, naprimer: sw wmesto sewero-wostok.  kogda ty bude{x'
$'w zatrudnenii nape~ataj "pomogi" dlq polu~eniq ob}ih ukazanij.  esli'
$'zaho~e{x uznatx kak kon~itx swoe pute{estwie i.t.d. nape~ataj "sprawka".'
$'swoi wpe~atleniq i povelaniq posylajte po l`bomu iz dwuh adresow: \x0f '
$'                      ================================'
$'      DIGITAL EQUIPMENT COMPUTER USERS SOCIETY ! 640008 g.kurgan'
$'      ONE IRON WAY, MR2-3/E55                  ! p/o kurganpribor '
$'      MARLBORO, MASS. 01752                    ! sko b`ro terminalxnyh'
$'      ATTN: ADVENTURE MAINTENANCE              ! sistem\x0e'
$'                           - - -'
$'malenxkij gnom s bolx{im novom pregravdaet tebe putx. '
$'malenxkij gnom proguliwalsq w uglu.  uwidel tebq, kinul w tebq'
$'malenxkij topor, no promahnulsq, osklabilsq i ubeval pro~x. '
$'w komnate malenxkij gnom, kotoryj ugrovaet tebe!'
$'w tebq bro{en odin ostryj nov!'
$'ni odin iz nih ne popal w tebq! '
$'odin iz nih popal w tebq! '
$'gulkij golos skazal: "pl`h".'
$'w |tom naprawlenii net puti.'
$'q ne zna` kak ty stoi{x.  ispolxzuj azimuty ili blivaj{ie predmety. '
$'q ne ponql kuda.  ispolxzuj azimuty ili nazowi ~to-to w tom naprawlenii '
$'kuda ty ho~e{x pojti. '
$'q ne zna` kak zdesx primenitx |to slowo.'
$'q |togo ne ponima`! '
$'idet!  ne ob\'qsni{x li kak? '
$'izwini, no mne ne pozwoleno uto~nqtx detali.  q powtor` polnoe opisanie '
$'twoego mestopoloveniq.'
$'krome{naq txma.  esli ty dwine{xsq, to move{x zaprosto ugoditx w qmu. '
$'esli predpo~itae{x, move{x pe~atatx z wmesto zapad. '
$'ty ho~e{x pojmatx pti~ku? '
$'pti~ka sej~as napugana i ty ne pojmae{x ee kak by ni staralsq.  ostawx'
$'na wremq |tu zate`. '
$'ty ho~e{x ~to-to sdelatx so zmeej?'
$'ty ne move{x ubitx zme`, prognatx ee pro~x, obezwreditx ili ~to-to'
$'podobnoe.  woob}e-to estx wozmovnostx |to sdelatx, no sej~as u tebq net '
$'neobhodimyh sredstw.'
$'ty dejstwitelxno ho~e{x zakon~itx sej~as? '
$'ty grohnulsq w qmu i slomal sebe wse kosti! '
$'u tebq uve estx |to!'
$'nelxzq li bytx poserxeznee! '
$'pti~ka byla spokojna, kogda ty wo{el, no kogda ty naprawilsq k nej, '
$'ona ispugalasx i teperx tebe ee ne pojmatx. '
$'ty move{x pojmatx pti~ku, no tebe ne w ~em ee nesti!'
$'zdesx net ni~ego zapertogo! '
$'u tebq |togo net! '
$'malenxkaq pti~ka atakuet zelenu` zme` i s porazitelxnoj legkostx` '
$'progonqet ee pro~x. '
$'u tebq net kl`~ej!'
$'ona ne zakryta. '
$'q ne zna` kak movno otkrywatx ili zakrywatx podobnu` we}x.'
$'ona uve zakryta.'
$'re{etka zakryta.'
$'re{etka otkryta.'
$'ona uve otkryta.'
$'u tebq net isto~nika sweta. '
$'twoq lampa wkl`~ena.'
$'twoq lampa wykl`~ena. '
$'ty ne move{x otomknutx cepx, minuq medwedq. '
$'ni~ego ne proizo{lo.'
$'kuda? '
$'zdesx ne na kogo napadatx.'
$'pti~ka sdohla.  ee trup is~ezaet. '
$'napadenie na zme` o~enx opasno i bespolezno.'
$'ty ubil malenxkogo gnoma. '
$'ty napal na malenxkogo gnoma, no on uklonilsq.'
$'~em?  twoimi golymi rukami? '
$'horo{aq popytka, no |to staromodnoe wol{ebnoe slowo.'
$'q zna` mesta, dejstwiq i predmety.  bolx{instwo moego slowarq opisywaet '
$'mesta i ispolxzuetsq dlq peredwiveniq tuda.  dlq peredwiveniq ispolxzuj '
$'takie slowa kak les, dom, po te~eni`, wojdi, wostok, zapad, sewer, `g,'
$'wwerh, wniz i t.d.  q zna` nekotorye osobye predmety, takie kak ~ernyj'
$'prut, zaterqnnyj gde-to w pe}ere.  s pomo}x` dejstwij, kotorye q zna`,'
$'ty move{x manipulirowatx s |timi predmetami.  oby~no ty dolven ukazywatx'
$'dejstwie i ob\'ekt, no inogda q mogu obojtisx odnim dejstwiem.  nekotorye'
$'ob\'ekty wkl`~a`t w sebq dejstwie, w ~astnosti "imu}estwo" ozna~aet'
$'"datx spisok predmetow". po |toj komande q pe~ata` spisok togo, ~to ty'
$'imee{x pri sebe.  ob\'ekty ime`t pobo~nye |ffekty, naprimer, prut pugaet '
$'pti~ku.  oby~no l`dqm, sower{a`}im takoe bespokojnoe pute{estwie, neob- '
$'hodimo mnogo slow.  ~asto oni bezuspe{no manipuliru`t kakim-libo ob\'ek- '
$'tom ili predprinima`t popytki, wyhodq}ie za predely swoih ili moih'
$'wozmovnostej.  w |tom slu~ae sleduet polnostx` izmenitx taktiku.'
$'~toby uskoritx igru, ty move{x inogda pereme}atxsq na bolx{oe rasstoqnie'
$'s pomo}x` odnogo slowa.  naprimer, "dom" priwodit tebq oby~no w dom iz'
$'l`bogo mesta na powerhnosti, esli tolxko ty ne zabludilsq w lesu.  takve'
$'zametim, ~to hody w pe}ere ne prqmye i to, ~to pokidae{x komnatu na se- '
$'wer, ne ozna~aet, ~to ty werne{xsq w nee, idq na `g.  uda~i!'
$'on proletel mimo! '
$'on popal w tebq!'
$'otli~no '
$'ty ne move{x otperetx kl`~i.'
$'ty propolz krugom ~erez neskolxko malenxkih hodow, i wernulsq w glawnyj '
$'prohod. '
$'q ne zna` gde nahoditsq pe}era, no wozle pe}ery ni odin ru~ej ne movet'
$'te~x dolgo po powerhnosti.  q by po{el po ru~x`.'
$'mne nuvny bolee to~nye komandy, ~toby sdelatx |to.'
$'q mogu goworitx tebe o tom, ~to ty widi{x tolxko po mere peredwiveniq i '
$'manipulirowatx predmetami.  q ne mogu skazatx gde nahodqtsq udalennye '
$'predmety. '
$'q ne zna` |togo slowa.'
$'~to?'
$'ty pytae{xsq popastx w pe}eru?'
$'re{etka o~enx pro~naq i na nej krepkij stalxnoj zamok.  ty ne smove{x '
$'wojti bez kl`~ej, a poblizosti ih net.  q by posowetowal poiskatx kl`~i '
$'gde-to w drugom meste.'
$'derewxq w lesu twerdyh porod: duby i kleny, izredka wstre~a`tsq sosnowye'
$'i elowye ro}i.  estx i podlesok, w osnownom iz berez i qsenq pl`s samye '
$'raznye kustarniki.  w dannoe wremq goda widimostx w lesu silxno ograni- '
$'~ena iz-za listxew, no pute{estwie budet dostato~no legkim, esli obhodi-'
$'tx elx i qgodnye kusty. '
$'\x0edobro povalowatx w pute{estwie! velaete instrukcii?'
$'kopatx bez lopaty - bespoleznoe zanqtie.  dave s lopatoj uspeh budet'
$'nezna~itelxnym. '
$'dlq wzrywa nuven dinamit. '
$'mne takve stydno kak i tebe.'
$'tuman - |to belyj par, oby~no wodqnoj, kotoryj movno widetx wremq ot'
$'wremeni w pe}erah.  on wstre~aetsq wezde, no ~a}e wsego |to priznak '
$'glubokoj qmy, wedu}ej k wode. '
$'ty zamo~il nogi.'
$'blagodar`, mne kavetsq u menq propal appetit. '
$'blagodar`, |to bylo woshititelxno!'
$'ty napilsq iz ru~xq.  woda silxno mineralizirowana, no ne li{ena priqt- '
$'nosti.  ona o~enx holodnaq. '
$'teperx butylka s wodoj pusta. '
$'neza~em teretx |lektri~esku` lampu.  |to ni k ~emu ne priwedet. '
$'stranno.  no ni~ego neovidannogo ne proizo{lo.'
$'twoq butylka pusta, a zemlq mokraq. '
$'ty ne move{x |to litx.'
$'sam ty |to slowo !!! sna~ala goworitx nau~isx skotina bezmozglaq !!!'
$'kakim obrazom?'
$'oh, dorogoj, ty kavetsq ubilsq.  q mogu tebe pomo~x, no nikogda '
$'|togo ranx{e ne delal.  ho~e{x ~toby q poprobowal woskresitx tebq?'
$'prekrasno.  no ne obwinqj menq esli ~to-to budet ne...... '
$'                    --- puff!! ---'
$'ty okutywae{xsq klubami oranvewogo dyma. ~ihaq i ka{lqq, ty woznikae{x'
$'iz dyma i widi{x....'
$'ah ty neukl`vaq derewen}ina, ty opqtx wlip!  q ne zna` skolxko q e}e'
$'mogu terpetx.  ho~e{x ~toby q poprobowal woskresitx tebq snowa? '
$'nu ladno, kuda q podewal swoj oranvewyj dym...... >puff!< '
$'wse skrywaetsq w plotnom oblake oranvewogo dyma.'
$'nu teperx ty dobilsq swoego!  u menq bolx{e net oranvewogo dyma.'
$'ty ~to dumae{x, q mogu prili~no woskresitx tebq bez oranvewogo dyma, a? '
$'prekrasno!  esli ty takoj umnyj sdelaj |to sam, a q udalq`sx! '
$'>>> soob}eniq s 81 po 90 rezerwirowany dlq "nekrologow". <<<'
$'izwini kone~no, no mne kavetsq, q uve ne pomn` kak ty okazalsq zdesx. '
$'ty ne w sostoqnii wzqtx ~to-to e}e.  ostawx ~to-nibudx sna~ala. '
$'ty ne w sostoqnii projti ~erez zakrytu` stalxnu` re{etku. '
$'mne kavetsq to, ~to tebe nuvno rqdom s toboj. '
$'tebe ne proleztx ~erez 5 sm }elx! '
$'q nastoqtelxno rekomendu` idti po mostu, a ne prygatx ~erez propastx. '
$'net puti ~toby preodoletx ras}elinu.'
$'u tebq net ni~ego s soboj.'
$'w dannyj moment u tebq estx:'
$'ona ne golodna (ona prosto grustit po rodnym mestam).  a krome togo,'
$'u tebq net dlq nee semqn. '
$'zmeq proglotila two` pti~ku.'
$'zdesx net nikogo, kto by hotel estx (bytx movet tolxko ty). '
$'nu i glupyj ve ty. gnomy edqt tolxko ugolx!  |tim ty tolxko *uvasno*'
$'wzbesil ego!! '
$'tebe ne w ~em nesti |to.'
$'twoq butylka uve i tak polna. '
$'zdesx net ni~ego takogo, ~em movno bylo by napolnitx butylku. '
$'twoq butylka napolnena wodoj. '
$'twoq butylka napolnena maslom.'
$'ty ne move{x napolnitx |tim.'
$'ne budx sme{nym!'
$'dwerx silxno zarvawela i ne poddaetsq.'
$'rastenie s negodowaniem strqhiwaet so swoih listxew maslo i prosit: '
$'"wody?" '
$'dwernye petli osnowatelxno zarvaweli i ih ne prowernutx nikakimi silami.'
$'maslo oswobodilo petli nastolxko, ~to dwerx movno sdwinutx, hotq dlq'
$'|togo trebuetsq nekotoryh usilij. '
$'rastenie imeet ~rezwy~ajno glubokie korni i ne movet bytx wyrwano.'
$'posle udara o steny pe}ery novi gnomow bessledno is~eza`t.'
$'~to-to iz togo, ~to ty nese{x s soboj, ne daet tebe protisnutxsq skwozx '
$'tunnelx.  q sowetu` tebe proweritx swoe imu}estwo i ~to-nibudx ostawitx.'
$'tebe ne udastsq pronesti 1.5 metrowu` rakowinu po takomu uzkomu prohodu.'
$'tebe ne udastsq pronesti 1.5 metrowu` ustricu po takomu uzkomu prohodu. '
$'~toby otkrytx rakowinu, q sowetu` tebe polovitx ee (esli ne ho~e{x'
$'polu~itx rastqveniq!).'
$'~toby otkrytx ustricu, q sowetu` tebe polovitx ee (esli ne ho~e{x wy- '
$'wihnutx ~to-nibudx!). '
$'u tebq net ni~ego dostato~no krepkogo dlq togo, ~toby otkrytx rakowinu. '
$'u tebq net ni~ego dostato~no krepkogo dlq togo, ~toby otkrytx ustricu.'
$'swerka`}aq vem~uvina wypadaet iz stworok rakowiny i kuda-to ukatywaetsq.'
$'gospodi, da |to ve byla ustrica!  (q nikogda tolkom ne ponimal w |tih '
$'moll`skah.)  ~toby |to ni bylo, ono snowa zahlopnulosx. '
$'ustrica so skripom otkrywaetsq, no wnutri, krome moll`ska, ni~ego net.'
$'posle |togo ona mgnowenno zahlopywaetsq.'
$'ty polz po kakim-to uzkim hodam i natknulsq na nedawnij obwal.  sej~as'
$'ty snowa w glawnom prohode. '
$'szadi iz temnoty do tebq donosqtsq neqsnye {elestq}ie zwuki.'
$'wnezapno iz temnoty na tebq nabrasywaetsq borodatyj pirat!  "ha, ha-a",-'
$'radostno zagogotal on,- "q tolxko zaberu two` doby~u i sprq~u ee gluboko'
$'w labirinte, w moem sunduke!"  on wyhwatywaet twoi sokrowi}a i is~ezaet '
$'wo mrake. '
$'zamogilxnyj golos, sotrqsa`}ij ws` pe}eru, proiznosit: "pe}era skoro'
$'zakrywaetsq.  wsem pute{estwennikam nemedlenno wyhoditx ~erez glawnu` '
$'kontoru". '
$'tainstwennyj zapisannyj golos oviwaet i ob\'qwlqet:'
$'"|tot wyhod zakryt.  pro{u wyhoditx ~erez glawnu` kontoru". '
$'ty wyglqdi{x tak, kak budto pomirae{x.  wo wsqkom slu~ae, tak wyglqdqt'
$'tolxko k koncu rabo~ego dnq.  dawaj kon~im na segodnq.'
$'woj zamogilxnogo golosa dones: "pe}era zakryta".  kak |ho zamercali '
$'wspy{ki sweta i nebolx{ie kluby oranvewogo dyma...... '
$'ty prihodi{x w sebq, osmatriwae{xsq i widi{x......... '
$'stra{nyj wzryw potrqsaet pe}eru.  na dalxnej stene poqwlqetsq {estimet- '
$'rowaq dyra, pogrebaq pod oblomkami }ebnq gnomow.  ty prohodi{x ~erez'
$'dyru i okazywae{xsq w glawnoj kontore, otkuda priwetstwennaq tolpa'
$'dobryh |lxfow wynosit pute{estwennika-pobeditelq na solnce. '
$'stra{nyj wzryw potrqsaet pe}eru.  na dalxnej stene poqwlqetsq {estimet- '
$'rowaq dyra, pogrebaq pod oblomkami }ebnq zmej.  reka raskalennoj lawy '
$'te~et ~erez dyru, razru{aq wse na swoem puti, wkl`~aq i tebq! '
$'stra{nyj wzryw potrqsaet pe}eru i razmazywaet tebq po stenam komnaty. '
$'w rezulxtate {uma prosnulisx gnomy.  nekotorye iz nih s toboj w komnate '
$'i ugrova`t tebe.  po~ti wse brosa`t w tebq nov!  i wse oni dostiga`t'
$'celi!!'
$'oh, ostawx nes~astnu` pti~ku w pokoe. '
$'q ~uwstwu`, ~to to, ~to tebe nuvno gde-to poblizosti. '
$'q ne ponima` slowa "stop".  upotreblqj "konec", esli ho~e{x zakon~itx '
$'pute{estwie.'
$'tebe ne dotqnutxsq ots`da.'
$'za toboj idet ogromnyj priru~ennyj medwedx. '
$'esli ty zaho~e{x kon~itx swoe pute{estwie, skavi "s~et".  ~toby prios-'
$'tanowitx pute{estwie i imetx wozmovnostx prodolvitx ego ~erez nekotoroe '
$'wremq, skavi "zapi{i" (ili "pauza", ili "zapomni").  uznatx w kakoe '
$'wremq pe}era otkryta movno s pomo}x` komandy "wremq", a o sostoqnii two-'
$'ih del s pomo}x` komandy "|ffekt".  dlq polnoj bezopasnosti najdennyh '
$'sokrowi} neobhodimo prqtatx ih w dom, tak kak, obnaruviw ih, ty ne mo-'
$'ve{x obespe~itx ih sohrannostx.  ty terqe{x o~ki, esli tebq ubiwa`t ili '
$'ty kon~ae{x igru.  w perwom slu~ae terqe{x bolx{e.  o~ki takve na~islq- '
$'`tsq w zawisimosti ot togo kak mnogo mest ty issledowal w pe}ere; '
$'w ~astnosti, na~islqetsq bolx{aq premiq tolxko za to, ~to ty wo{el w pe-'
$'}eru (|to sdelano, ~toby wydelitx na~ina`}ih iz osnownoj massy pute{est-'
$'wennikow), a takve su}estwu`t sposoby dlq opredeleniq byl li ty w teh '
$'ili inyh "hitryh" mestah.  dave esli ty s~itae{x, ~to na{el wse sokrowi-'
$'}a, prodolvaj pute{estwie e}e nekotoroe wremq.  esli ni~ego interesnogo '
$'ne proishodit, zna~it ty e}e ne wse na{el.  esli ve ~to-nibudx interes- '
$'noe *proizo{lo*, to |to zna~it, ~to ty zarabktal premi` i imee{x {ans '
$'zagresti e}e bolx{e o~kow po razrqdu masterow.  wremq ot wremeni q mogu '
$'predlovitx tebe podskazku, kogda wivu, ~to ty w zatrudnenii.  pered |tim'
$'q wsegda preduprevda` skolxko o~kow snimaetsq za |tu podskazku.  i nako-'
$'nec, ty move{x s\'|konomitx bumagu, daw komandu "kratko", posle kotoroj'
$'q ne powtorq` polnogo opisaniq mestopoloveniq, esli ty menq ob |tom ne'
$'poprosi{x.'
$'ty dejstwitelxno ho~e{x zakon~itx igru? '
$'zdesx ne~em napolnitx wazu. '
$'iz-za rezkogo izmeneniq temperatury waza s nevnym zwonom razwalilasx na '
$'kuski.'
$'|to tebe ne po silam. '
$'q ne zna` kak |to sdelatx.'
$'|to sli{kom daleko ot tebq. '
$'ty ubil malenxkogo gnoma.  ego telo prewra}aetsq w obla~ko maslqnogo'
$'~ernogo dyma. '
$'rakowina o~enx krepkaq i ne poddaetsq twoim usiliqm.'
$'w ~em delo, ty ~itatx ne umee{x?  budet lu~{e, esli ty na~ne{x zanowo.'
$'toporik otsko~il, ne pri~iniw wreda tolstoj drakonxej {kure.'
$'drakon wyglqdit dowolxno gadko.  lu~{e ne stoit |togo delatx. '
$'malenxkaq pti~ka atakuet zelenogo drakona i s porazitelxnoj legkostx` '
$'prewra}aetsq w ku~ku pepla.  weter raznosit ee po storonam. '
$'na ~to? '
$'otli~no, s dannogo momenta q budu polnostx` opisywatx twoe mestopolove- '
$'nie tolxko togda, kogda ty popade{x tuda wperwye.  dlq polnogo opisaniq '
$'skavi "osmotrisx".'
$'trolli krepki kak skala, a kova u nih tolsta, kak u nosoroga. '
$'po|tomu trollx bez osobyh usilij otravaet twoe napadenie. '
$'trollx lowko lowit toporik, t}atelxno osmatriwaet ego i wozwra}aet'
$'obratno, zaqwiw: "horo{ij instrument dlq raboty, no ne predstawlqet '
$'nikakoj cennosti".'
$'trollx lowit dragocennostx i ubegaet pro~x. '
$'trollx otkazywaetsq propustitx tebq po mostu. '
$'bolx{e net nikakogo puti ~erez propastx.'
$'ty po~ti dostig protiwopolovnoj storony, no w |to wremq most ru{itsq pod'
$'tqvestx` medwedq, kotoryj {el za toboj.  ty ot~aqnno karabkae{xsq, no '
$'most, padaq, tqnet tebq nazad, i ty leti{x w propastx.'
$'medwedx, perewaliwaqsx, dwinulsq na trollq.  ispuganno zakri~aw, trollx '
$'ubegaet pro~x.  mi{ka e}e nemnogo presleduet ego, a zatem bredet nazad. '
$'toporik proletaet mimo i padaet nepodaleku ot medwedq.  teperx tebe ego '
$'ne dostatx. '
$'~em?  twoimi golymi rukami?  protiw *ego* medwevxih lap?? '
$'mi{ka smu}en.  edinstwenno, ~to emu ho~etsq, tak |to statx twoim drugom.'
$'gromko pla~x, ibo bednyj mi{ka uve mertw! '
$'medwedx vadno nabrasywaetsq na edu, posle ~ego on zametno uspokaiwaetsq '
$'i stanowitsq dave dowolxno druvel`bnym. '
$'medwedx wse e}e prikowan k stene. '
$'cepx wse e}e zamknuta.'
$'cepx otomknuta. '
$'cepx zamknuta.'
$'zdesx ne k ~emu primknutx cepx. '
$'zdesx net ni~ego s\'edobnogo.'
$'nuvna podskazka?'
$'ho~e{x podskavu kak wyjti iz labirinta? '
$'ty move{x pome~atx hody, ostawlqq w nih we}i. '
$'ty ho~e{x posmotretx ~to nahoditsq za golubinoj komnatoj? '
$'estx sposob pobywatx w tom rajone, ne opasaqsx upastx w qmu.  odnako ni '
$'odin iz dostupnyh tebe predmetow ne pomovet w raskrytii |togo sekreta.'
$'ho~e{x podskavu kak wyjti ots`da? '
$'ne hodi na zapad. '
$'trolli ne strada`t obvorstwom, skupostx` - da.'
$'twoq lampa gasnet.  tebe pora smatywatx udo~ki, esli ne smove{x najti '
$'swevie batarei.  pomnitsq, gde-to w labirinte estx awtomat. '
$'wozxmi s soboj monety.'
$'twoq lampa pogasla. '
$'zdesx broditx net smysla, a bez lampy ty ne move{x issledowatx pe}eru.'
$'tak ~to dawaj zawqvem na segodnq. '
$'szadi tebq iz temnoty donosqtsq neqsnye {elestq}ie zwuki.  kak tolxko '
$'ty powora~iwae{xsq k nim, lu~ twoej lampy padaet na borodatogo pirata.'
$'on ta}it ogromnyj sunduk.  "grom i molniq!",- woskliknul on,- "q obnaru-'
$'ven!  mne lu~{e smytxsq ots`da w labirint i sprqtatx moj sunduk!".  s '
$'|timi slowami on is~ezaet wo mrake. '
$'twoq lampa gasnet.  wernisx-ka lu~{e za batareqmi.'
$'twoq lampa gasnet.  q pozwol` sebe zamenitx batarei.'
$'twoq lampa gasnet, a u tebq net zapasnyh batarej.  tebe lu~{e by zawq-'
$'zatx s pute{estwiem.'
$'bo`sx, ~to vurnal napisan na qzyke gnomow.'
$'"|to ne tot labirint, gde pirat prq~et sunduk s sokrowi}ami." '
$'hmmm, pohove |to kl`~ k razgadke, po|tomu tebe pridetsq zaplatitx 10'
$'o~kow, ~toby pro~itatx |to.  mogu q ~itatx? '
$'tam skazano: "|to strannoe mesto, nastolxko, ~to odno iz slow, kotorye'
$'q wsegda znal, imeet nowoe zna~enie". '
$'tam skazano to ve, o ~em q uve goworil. '
$'bo`sx, ~to q ne ponima`.'
$'"slawa prines{emu lu~ sweta w temnoe carstwo!"'
$'ty razbiwae{x zerkalo, i ono razletaetsq na miriady kro{e~nyh oskolkow. '
$'ty wzql wazu i nebrevno {wyrnul ee na zeml`.'
$'ty tknul blivaj{ego gnoma, kotoryj prosnulsq, br`zva, posmotrel na tebq,'
$'osklabilsq i shwatilsq za swoj topor. '
$'tebq |to ustraiwaet?'
$'kolossalxnaq pe}era wse wremq otkryta, blagodarq wa{ej PDP-11.'
$''
$'wy, o~ewidno, diletant. w sledu`}ij raz was vdet uda~a. '
$'wa{a igra harakterizuet was kak klassnogo iskatelq prikl`~enij. '
$'wy polu~ili zwanie "opytnogo iskatelq"'
$'wy movete nazywatx sebq "bywalym iskatelem" '
$'wy dostigli zwanie " `niora " '
$'po wa{emu s~etu wy iskatelx klassa s. '
$'po wa{emu s~etu wy iskatelx klassa w. '
$'po wa{emu s~etu wy iskatelx klassa a. '
$'wy welieij master ! wse awant`risty woshi}a`tsq wami. '
$''
)
# ---- the end of the data ----

# ---------------------------------------------------------------------------------------------------------
# The main program's variables that are not in the COMMON (its locals), the words typed (WD1, WD2: three words of
# two letters each), Woods' TK (the dwarves' choices), V - a routine's value
declare -i OLDLC2=0 WZDARK=0 LIMIT=0 DTOTAL=0 ATTACK=0 STICK=0 SCORE=0 MXSCOR=0 V=0
declare -ia WD1=(0 0 0) WD2=(0 0 0) TK=()

# The routines of the root, by their addresses in ADVENT.SAV (Woods' names; tools/README.md)

# The random numbers (22734 INIRND, 22760 RND): SYSLIB's RAN, S = S x 65539 mod 2^31 (S1 the high word, S2 the
# low; S2 = 0: S1+1, 3), its value S/2^31 cut to 24 bits; RND(N) = IFIX(RAN x FLOAT(N)), FIS's FMUL chopping
declare -i S1=0 S2=0 R=0
inirnd() { S1=$1 S2=$2; }
rnd() { # rnd N: R
    local -i s v b
    if ((S2 == 0)); then
        ((S1 = (S1 + 1) & 0xffff, S2 = 3))
    else
        ((s = ((S1 << 16 | S2) * 65539) & 0x7fffffff, S1 = s >> 16, S2 = s & 0xffff))
    fi
    ((v = S1 << 16 | S2))
    for ((b = 31; b > 0 && !(v >> (b - 1) & 1); b--)); do :; done
    ((b > 24 && (v = v >> (b - 24) << (b - 24))))
    ((R = v * $1 >> 31))
}
pct() { rnd 100; ((R < $1)); }                    # 61470

# The texts (23034 SPEAK): ATEXT.DAT's records from N while their number stays the same; a record that begins
# with ">$" says nothing
speak() { # speak N
    local -i n=$1 k
    ((n)) || return 0
    [[ ${XT[n]:0:2} == '>$' ]] && return 0
    k=XK[n]
    while :; do
        rec "${XT[n]:-  }"                       # (a blank record: one word of it)
        ((n++))
        ((XK[n] == k)) || break
    done
}
pspeak() { # 23356 MSG SKIP: object MSG's message SKIP (-1: its inventory line): past SKIP+1 changes of the number
    local -i m=PTEXT[$1] prev=$1 cnt k
    if (($2 >= 0)); then
        cnt=$2+1
        while :; do
            k=XK[m]
            ((m++, k == prev)) && continue
            prev=k
            ((--cnt > 0)) || break
        done
        ((m--))
    fi
    speak $m
}
rspeak() { (($1)) && speak ${RTEXT[$1]}; return 0; }     # 23554

# The objects' lists (21712-22666): ATLOC(LOC) the first object at LOC, LINK(OBJ) the next; PLACE(OBJ+100) is
# FIXED(OBJ) (the arrays lie so in memory)
place() { if (($1 > 100)); then V=FIXED[$1-100]; else V=PLACE[$1]; fi; }
setplace() { if (($1 > 100)); then FIXED[$1-100]=$2; else PLACE[$1]=$2; fi; }
carry() { # 22316 OBJ WHERE
    local -i obj=$1 where=$2 t
    if ((obj <= 100)); then
        ((PLACE[obj] == -1)) && return 0
        PLACE[obj]=-1
        ((HOLDNG++))
    fi
    if ((ATLOC[where] == obj)); then
        ATLOC[where]=LINK[obj]
        return 0
    fi
    t=ATLOC[where]
    while ((LINK[t] != obj)); do t=LINK[t]; done
    LINK[t]=LINK[obj]
}
drop() { # 22524 OBJ WHERE
    local -i obj=$1 where=$2
    if ((obj <= 100)); then
        ((PLACE[obj] == -1 && HOLDNG--))
        PLACE[obj]=where
    else
        FIXED[obj - 100]=where
    fi
    ((where > 0)) || return 0
    LINK[obj]=ATLOC[where]
    ATLOC[where]=obj
}
move() { # 22060 OBJ WHERE
    local -i from
    place $1; from=V
    ((from > 0 && from <= 300)) && carry $1 $from
    drop $1 $2
}
put() { move $1 $2; ((V = -1 - $3)); }           # 22240: V the value
dstroy() { move $1 0; }                          # 21712
juggle() { # 21750
    local -i i=PLACE[$1] j=FIXED[$1]
    move $1 $i
    move $(($1 + 100)) $j
}

vocab() { # 21372 A B INIT: V - the word's number (by its first 4 letters: two words); INIT >= 0: of that kind
    local -i i
    for ((i = 1; i <= TABSIZ; i++)); do
        ((KTAB[i] == -1)) && break
        (($3 >= 0 && KTAB[i] / 1000 != $3)) && continue
        if ((ATAB1[i] == $1 && ATAB2[i] == $2)); then
            ((V = KTAB[i], $3 >= 0 && (V %= 1000)))
            return 0
        fi
    done
    ((i > TABSIZ)) && bug 21
    V=-1
    (($3 < 0)) && return 0
    bug 5                                          # (never: the program's own words)
}

bug() { # 22666: the FATAL ERROR and STOP
    local n
    printf -v n '%3d' "$1"
    rec ''
    rec "FATAL ERROR $n.konsulxtirujtesx u mestnogo maga."
    rec ''
    the_end
}

# The input (23622 GETIN): the prompt '>'; a line (20 characters: FORTRAN's A1); its first two words, each as
# three words of two characters (DECODE '(3A2)' of at most 6 characters - from the line's first character: with
# blanks before the word they are what is decoded); a line of blanks is read again, no prompt
declare -ia W1=(0 0 0) W2=(0 0 0)
getin() {
    local buf c
    local -i i l1=0 l2=0 p1=1
    recd '>'
    while :; do
        readline
        buf=${LINE:0:20}
        printf -v c '%-20s' "$buf"; buf=$c
        [[ $buf != '                    ' ]] && break
    done
    i=0
    while ((i < 20)) && [[ ${buf:i:1} == ' ' ]]; do ((i++)); done
    while ((i < 20)) && [[ ${buf:i:1} != ' ' ]]; do ((i++, l1++)); done
    while ((i < 20)) && [[ ${buf:i:1} == ' ' ]]; do ((i++)); done
    ((p1 = i + 1))
    while ((i < 20)) && [[ ${buf:i:1} != ' ' ]]; do ((i++, l2++)); done
    ((l1 > 6 && (l1 = 6), l2 > 6 && (l2 = 6)))
    decode "${buf:0:l1}"; W1=("${DW[@]}")
    W2[0]=0
    ((l2)) || return 0
    decode "${buf:p1-1:l2}"; W2=("${DW[@]}")
}
decode() { # decode TEXT: DW - three words of two characters, blanks after the text
    local t
    local -i i a b
    printf -v t '%-6s' "$1"
    DW=()
    for ((i = 0; i < 6; i += 2)); do
        printf -v a '%d' "'${t:i:1}"; printf -v b '%d' "'${t:i+1:1}"
        DW+=($((a | b << 8)))
    done
}
declare -ia DW=()

declare -i YEA=0
yes() { # 24346 X Y Z: a question (message X) answered: YE Y ДА Д - yes (message Y), NO N НЕ Н - no (Z); YEA
        # the answer as the program's logical (-1 true)
    while :; do
        rspeak $1
        getin
        case ${W1[0]} in
            $((0x4559))|$((0x2059))|$((0x6164))|$((0x2064))) rspeak $2; YEA=-1; return 0 ;;
            $((0x4f4e))|$((0x204e))|$((0x656e))|$((0x206e))) rspeak $3; YEA=0; return 1 ;;
        esac
        rec 'povalujsta, otwetxte na wopros.'
    done
}
# ---------------------------------------------------------------------------------------------------------
# The program's own lines (its FORMATs: the texts in its KOI-7, the numbers as their I fields print them)
i_() { printf -v F "%$1d" "$2"; }                    # Iw: F
declare F=''

a5toa1() { # 21172 W1 W2 W3 TAIL NUL: a word as typed (its pairs of letters, none that is two blanks), then TAIL - a
    local w                                          # record of its own; NUL: TAIL's second byte is a NUL, where
    local -i i                                       # .PRINT stops, with CR LF
    for w in "$1" "$2" "$3"; do
        ((w == 0x2020)) && continue
        plus "${CHR[w & 255]}${CHR[w >> 8 & 255]}"
    done
    if (($5)); then plus "$4"$'\r\n'; else plus "$4"$'\r'; fi
    LFDUE=1
}

t_dwarves() { rec "w komnate TEbE ugrova\`t $1 malenxkih gnomow."; }            # 115032 (I1)
t_knives() { rec "$1 brosa\`t w tebq novi!"; }                                  # 115116
t_getyou() { rec "$1 iz nih dostiga\`t tebq !"; }                               # 115152
t_whatdo() { recd '~to Ty sobiraete{sq delatx s '; a5toa1 "${WD1[@]}" '?' 1; }  # 115211 (and A5TOA1's)
t_seeno() { recd 'q ne wivu nikakih '; a5toa1 "${WD1[@]}" '.' 1; }             # 115256
t_what() { recd 'q tebq ne ponima` "'; a5toa1 "${WD1[@]}" '".' 0; }            # 115310
t_okay() { recd 'horo{o, "'; a5toa1 "${WD1[@]}" '".' 0; }                       # 115343
t_ifquit() { # 115365
    local s
    i_ 4 $SCORE; s=$F
    i_ 4 $MXSCOR
    rec "esli ty sobirae{sq kon~itx sej~as, to ty nabere{x$s iz $F  wozmovnyh."
}
t_hintcost() { i_ 2 $1; rec "q gotow datx tebe sowet , no |to budet stoitx $F ballow."; }   # 115502
t_score() { # 115600
    local s m
    i_ 4 $SCORE; s=$F
    i_ 4 $MXSCOR; m=$F
    i_ 5 $TURNS
    rec ''
    rec "ty nabral $s iz$m wozmovnyh"$'\t'" ballow, ispolxzowaw$F slow."
}
t_offscale() { rec 'ty prewzo{el wse moi ovidaniq!!'; rec ''; }               # 115703
t_nextrating() { i_ 3 $1; recd '~toby dostignutx sledu`}ego urownq tebe neobhodimo '$'\t''nabratx e}e'"$F ballow"; }
t_congrats() { # 116066
    rec '~toby dostignutx sledu`}ego klassa tebe neobhodimo bytx pohitree!'
    rec 'pozdrawleniq!!'
    rec ''
}

# ---------------------------------------------------------------------------------------------------------
# The main program (overlay 2): Woods' main loop, label by label (his numbers; the port's changes noted)
toting() { ((PLACE[$1] == -1)); }
here() { ((PLACE[$1] == LOC || PLACE[$1] == -1)); }
at() { ((PLACE[$1] == LOC || FIXED[$1] == LOC)); }
liq2() { ((V = (1 - $1) * WATER + ($1 / 2) * (WATER + OIL))); }
liq() { local -i p=PROP[BOTTLE]; ((p < -1 - p && (p = -1 - p))); liq2 $p; }
liqloc() { local -i c=COND[$1]; liq2 $(((c / 2 * 2 % 8 - 5) * (c / 4 % 2) + 1)); }
bitset() { ((COND[$1] & (1 << $2))); }
forced() { ((COND[$1] == 2)); }
dark() { ((COND[LOC] % 2 == 0 && (PROP[LAMP] == 0 || !(PLACE[LAMP] == LOC || PLACE[LAMP] == -1)))); }
dwarf_here() { local -i i; for ((i = 1; i <= 5; i++)); do ((DLOC[i] == LOC && DFLAG >= 2)) && return 0; done; return 1; }

game() {
    local -i I J K KK LL K2 SPK KQ OBJ=0 VERB=0 HINT LC LD m c
    local L=1
    while :; do
        case $L in
        1)  rnd 1
            yes 65 1 0; HINTED[3]=YEA
            NEWLOC=1 LOC=NEWLOC
            LIMIT=330; ((HINTED[3])) && LIMIT=1000
            L=2 ;;
        2)  if ((NEWLOC < 9 && NEWLOC != 0 && CLOSNG)); then
                rspeak 130
                NEWLOC=LOC
                ((PANIC)) || CLOCK2=15
                PANIC=-1
            fi
            L=71 ;;
        71) L=74
            if ! ((NEWLOC == LOC)) && ! forced $LOC && ! bitset $LOC 3; then
                for ((I = 1; I <= 5; I++)); do
                    if ((ODLOC[I] == NEWLOC && DSEEN[I] & 255)); then
                        NEWLOC=LOC
                        rspeak 2
                        break
                    fi
                done
            fi ;;
        74) LOC=NEWLOC
            L=2000
            ((LOC == 0)) && continue
            forced $LOC && continue
            bitset $NEWLOC 3 && continue
            if ((DFLAG == 0)); then ((LOC >= 15 && (DFLAG = 1))); continue; fi
            L=6000 ;;
        6000)
            if ((DFLAG != 1)); then L=6010; continue; fi
            L=2000
            pct 95 && continue                     # (PCT is called first: FORTRAN's .OR. calls both)
            ((LOC < 15)) && continue
            DFLAG=2
            for ((I = 1; I <= 2; I++)); do
                rnd 5; J=R+1
                pct 50 && DLOC[J]=0
            done
            for ((I = 1; I <= 5; I++)); do
                ((DLOC[I] == LOC && (DLOC[I] = DALTLC)))
                ODLOC[I]=DLOC[I]
            done
            rspeak 3
            drop $AXE $LOC ;;
        6010)
            DTOTAL=0 ATTACK=0 STICK=0
            for ((I = 1; I <= 6; I++)); do
                ((DLOC[I] == 0)) && continue
                J=1
                KK=KEY[DLOC[I]]
                if ((KK != 0)); then
                    while :; do
                        NEWLOC=TRAVD[KK]
                        if ! ((NEWLOC > 300 || NEWLOC < 15 || NEWLOC == ODLOC[I] || (J > 1 && NEWLOC == TK[J - 1])
                               || J >= 20 || NEWLOC == DLOC[I])) && ! forced $NEWLOC &&
                           ! { ((I == 6)) && bitset $NEWLOC 3; } && ((TRAVC[KK] != 100)); then
                            TK[J]=NEWLOC
                            ((J++))
                        fi
                        ((KK++))
                        ((TRAVV[KK - 1] >= 0)) || break
                    done
                fi
                TK[J]=ODLOC[I]
                ((J >= 2 && J--))
                rnd $J; J=R+1
                ODLOC[I]=DLOC[I]
                DLOC[I]=TK[J]
                ((m = LOC >= 15 ? 255 : 0, c = DLOC[I] == LOC || ODLOC[I] == LOC ? 255 : 0))
                ((DSEEN[I] = (DSEEN[I] & 0xff00) | (DSEEN[I] & m) | c))   # (MOVB, BISB: the low byte; 0377 true)
                ((DSEEN[I] & 255)) || continue
                DLOC[I]=LOC
                if ((I != 6)); then                # 6027: this threatening little dwarf
                    ((DTOTAL++))
                    ((ODLOC[I] == DLOC[I])) || continue
                    ((ATTACK++))
                    ((KNFLOC >= 0 && (KNFLOC = LOC)))
                    rnd 1000; ((R < 95 * (DFLAG - 2) && STICK++))
                    continue
                fi
                pirate                             # 6020-6025
            done
            L=2000
            ((DTOTAL == 0)) && continue
            if ((DTOTAL == 1)); then rspeak 4; else t_dwarves $DTOTAL; fi
            ((ATTACK == 0)) && continue
            ((DFLAG == 2 && (DFLAG = 3)))
            if ((ATTACK == 1)); then rspeak 5; K=52; else t_knives $ATTACK; K=6; fi
            if ((STICK > 1)); then
                t_getyou $STICK
            else
                rspeak $((K + STICK))
                ((STICK == 0)) && continue
            fi
            OLDLC2=LOC
            L=99 ;;
        2000)
            if ((LOC == 0)); then L=99; continue; fi
            KK=STEXT[LOC]
            ((ABB[LOC] % ABBNUM == 0 || KK == 0)) && KK=LTEXT[LOC]
            if ! forced $LOC && dark; then
                if pct 35 && ((WZDARK)); then L=90; continue; fi
                KK=RTEXT[16]
            fi
            toting $BEAR && rspeak 141
            speak $KK
            K=1
            if forced $LOC; then L=8; continue; fi
            pct 25 && ((LOC == 33 && !CLOSNG)) && rspeak 8
            L=2012
            dark && continue
            ((ABB[LOC]++))
            I=ATLOC[LOC]
            while ((I != 0)); do
                OBJ=I; ((OBJ > 100 && (OBJ -= 100)))
                if ! ( ((OBJ == STEPS)) && toting $NUGGET ); then
                    if ((PROP[OBJ] < 0)); then
                        if ((CLOSED)); then I=LINK[I]; continue; fi
                        PROP[OBJ]=0
                        ((OBJ == RUG || OBJ == CHAIN)) && PROP[OBJ]=1
                        ((TALLY--))
                        ((TALLY == TALLY2 && TALLY != 0 && LIMIT > 35 && (LIMIT = 35)))
                    fi
                    KK=PROP[OBJ]
                    ((OBJ == STEPS && LOC == FIXED[STEPS] && (KK = 1)))
                    pspeak $OBJ $KK
                fi
                I=LINK[I]
            done ;;
        2009) K=54; L=2010 ;;
        2010) SPK=K; L=2011 ;;
        2011) rspeak $SPK; L=2012 ;;
        2012) VERB=0 OBJ=0; L=2600 ;;
        2600)
            L=2605
            for ((HINT = 4; HINT <= HNTMAX; HINT++)); do
                ((HINTED[HINT])) && continue
                bitset $LOC $HINT || HINTLC[HINT]=-1
                ((HINTLC[HINT]++))
                if ((HINTLC[HINT] >= HINTS[HINT])); then hint; fi
            done ;;
        2605)
            if ((CLOSED)); then
                ((PROP[OYSTER] < 0)) && toting $OYSTER && pspeak $OYSTER 1
                for ((I = 1; I <= 100; I++)); do
                    toting $I && ((PROP[I] < 0)) && PROP[I]=$((-1 - PROP[I]))
                done
            fi
            dark && WZDARK=1 || WZDARK=0
            ((KNFLOC > 0 && KNFLOC != LOC && (KNFLOC = 0)))
            rnd 1; I=R
            getin; WD1=("${W1[@]}") WD2=("${W2[@]}")
            L=2608 ;;
        2608)
            ((FOOBAR = -FOOBAR < 0 ? -FOOBAR : 0))
            ((TURNS++))                            # (no SAY's second chance: the port has none)
            ((TALLY == 0 && LOC >= 15 && LOC != 33 && CLOCK1--))
            if ((CLOCK1 == 0)); then L=10000; continue; fi
            ((CLOCK1 < 0 && CLOCK2--))
            if ((CLOCK2 == 0)); then L=11000; continue; fi
            ((PROP[LAMP] == 1 && LIMIT--))
            if ((LIMIT <= 30)) && here $BATTER && ((PROP[BATTER] == 0)) && here $LAMP; then L=12000; continue; fi
            if ((LIMIT == 0)); then L=12400; continue; fi
            if ((LIMIT < 0 && LOC <= 8)); then L=12600; continue; fi
            if ((LIMIT <= 30)); then L=12200; continue; fi
            L=19999 ;;
        19999)
            K=43
            liqloc $LOC; ((V == WATER && (K = 70)))
            vocab ${WD1[0]} ${WD1[1]} -1; I=V
            vocab ${WD2[0]} ${WD2[1]} -1; J=V
            if ((WD1[0] == ENTE1 && WD1[1] == ENTE2)); then
                if ((J == WATER + 1000 || J == STREAM)); then L=2010; continue; fi
                if ((WD2[0] != 0)); then L=2800; continue; fi
            fi
            if ((I == WATER + 1000 || I == OIL + 1000)) && ((J == PLANT + 1000 || J == DOOR + 1000)); then
                WD2[0]=POUR1 WD2[1]=POUR2
            fi
            L=2610 ;;
        2610)
            pct 10 && ((WD1[0] == WEST1 && WD1[1] == WEST2)) && rspeak 17
            L=2630 ;;
        2630)
            vocab ${WD1[0]} ${WD1[1]} -1; I=V
            if ((I == -1)); then L=3000; continue; fi
            ((K = I % 1000, KQ = I / 1000 + 1))
            case $KQ in 1) L=8 ;; 2) L=5000 ;; 3) L=4000 ;; 4) L=2010 ;; *) bug 22 ;; esac ;;
        2800) WD1=("${WD2[@]}"); WD2[0]=0; L=2610 ;;
        3000)
            SPK=60
            pct 20 && SPK=61
            pct 20 && SPK=13
            rspeak $SPK
            L=2600 ;;
        *)  verbs ;;                               # 4000 on: the verbs, the motions, the end
        esac
    done
}

# The verbs, the motions, the dwarves' pirate, death, hints, closing, the score (Woods' labels)
verbs() {
    case $L in
    4000)
        VERB=K
        SPK=ACTSPK[VERB]
        if ((WD2[0] != 0 && VERB != SAY)); then L=2800; return; fi
        ((VERB == SAY)) && OBJ=WD2[0]
        if ((OBJ != 0)); then L=4090; else L=4080; fi ;;
    4080)
        local -a T=(0 8010 8000 8000 8040 2009 8040 9070 9080 8000 8000 2011 9120 9130 8140 9150 8000 8000 8180 8000
                    8200 8000 9220 9230 8240 8250 8260 8270 8000 8000 8300 8310 8320)
        ((VERB >= 1 && VERB <= 32)) || bug 23
        L=${T[VERB]} ;;
    4090)
        local -a T=(0 9010 9020 9030 9040 2009 9040 9070 9080 9090 2011 2011 9120 9130 9140 9150 9160 9170 2011 9190
                    9190 9210 9220 9230 2011 2011 2011 9270 9280 9290 2011 2011 2011)
        ((VERB >= 1 && VERB <= 32)) || bug 24
        L=${T[VERB]} ;;
    5000)
        OBJ=K
        if ((FIXED[K] != LOC)) && ! here $K; then L=5100; else L=5010; fi ;;
    5010)
        if ((WD2[0] != 0)); then L=2800; return; fi
        if ((VERB != 0)); then L=4090; return; fi
        t_whatdo
        L=2600 ;;
    5100)
        L=5110
        if ((K == GRATE)); then
            ((LOC == 1 || LOC == 4 || LOC == 7)) && K=DPRSSN
            ((LOC > 9 && LOC < 15)) && K=ENTRNC
            ((K != GRATE)) && L=8
        fi ;;
    5110)
        L=5120
        ((K == DWARF)) && dwarf_here && L=5010 ;;
    5120)
        liq; local -i lq=$V; liqloc $LOC
        if { ((lq == K)) && here $BOTTLE; } || ((K == V)); then L=5010; return; fi
        L=5130
        if ((OBJ == PLANT)) && at $PLANT2 && ((PROP[PLANT2] != 0)); then OBJ=PLANT2 L=5010; fi ;;
    5130)
        L=5140
        if ((OBJ == KNIFE && KNFLOC == LOC)); then KNFLOC=-1 SPK=116 L=2011; fi ;;
    5140)
        L=5190
        if ((OBJ == ROD)) && here $ROD2; then OBJ=ROD2 L=5010; fi ;;
    5190)
        if ((VERB == FIND || VERB == INVENT)) && ((WD2[0] == 0)); then L=5010; return; fi
        t_seeno
        L=2012 ;;
    8)  KK=KEY[LOC]
        NEWLOC=LOC
        ((KK == 0)) && bug 26
        if ((K == NULL)); then L=2; return; fi
        if ((K == BACK)); then L=20; return; fi
        if ((K == LOOK)); then L=30; return; fi
        if ((K == CAVE)); then L=40; return; fi
        OLDLC2=OLDLOC OLDLOC=LOC
        L=9 ;;
    9)  local -i v=TRAVV[KK]
        ((v < 0 && (v = -v)))
        if ((v == 1 || v == K)); then L=10; return; fi
        if ((TRAVV[KK] < 0)); then L=50; return; fi
        ((KK++)) ;;
    10|11)                                         # the condition TRAVC, the destination TRAVD
        LC=TRAVC[KK] LD=TRAVD[KK]
        L=111 ;;
    111)
        NEWLOC=LC
        ((K = NEWLOC % 100))
        if ((NEWLOC > 300)); then
            if ((PROP[K] != NEWLOC / 100 - 3)); then L=16; else L=12; fi
        elif ((NEWLOC > 100)); then
            if toting $K || { ((NEWLOC > 200)) && at $K; }; then L=16; else L=12; fi
        else
            pct $NEWLOC; local -i p=$?              # (FORTRAN's .AND.: PCT is called whatever NEWLOC is)
            if ((NEWLOC != 0 && p != 0)); then L=12; else L=16; fi
        fi ;;
    12) ((TRAVV[KK] < 0)) && bug 25
        ((KK++))
        if ((TRAVC[KK] == LC && TRAVD[KK] == LD)); then return; fi
        LC=TRAVC[KK] LD=TRAVD[KK]
        L=111 ;;
    16) NEWLOC=LD
        if ((NEWLOC <= 300)); then L=2; return; fi
        if ((NEWLOC <= 500)); then L=30000; return; fi
        rspeak $((NEWLOC - 500))
        NEWLOC=LOC
        L=2 ;;
    30000)
        case $((NEWLOC - 300)) in
        1)  NEWLOC=$((199 - LOC))                  # 30100: the plover passage
            if ! ((HOLDNG == 0)) && ! { ((HOLDNG == 1)) && toting $EMRALD; }; then NEWLOC=LOC; rspeak 117; fi
            L=2 ;;
        2)  drop $EMRALD $LOC; L=12 ;;             # 30200
        3)  if ((PROP[TROLL] == 1)); then          # 30300: the troll bridge
                pspeak $TROLL 1
                PROP[TROLL]=0
                move $TROLL2 0; move $((TROLL2 + 100)) 0
                move $TROLL ${PLAC[TROLL]}; move $((TROLL + 100)) ${FIXD[TROLL]}
                juggle $CHASM
                NEWLOC=LOC L=2
                return
            fi
            ((NEWLOC = PLAC[TROLL] + FIXD[TROLL] - LOC))
            ((PROP[TROLL] == 0 && (PROP[TROLL] = 1)))
            L=2
            toting $BEAR || return
            rspeak 162
            PROP[CHASM]=1 PROP[TROLL]=2
            drop $BEAR $NEWLOC
            FIXED[BEAR]=-1 PROP[BEAR]=3
            ((PROP[SPICES] < 0 && TALLY2++))
            OLDLC2=NEWLOC
            L=99 ;;
        *)  bug 20 ;;
        esac ;;
    20) K=OLDLOC
        forced $K && K=OLDLC2
        OLDLC2=OLDLOC OLDLOC=LOC
        K2=0
        if ((K == LOC)); then rspeak 91; L=2; return; fi
        while :; do                                # 21
            LL=TRAVD[KK]
            if ((LL == K)); then L=25; return; fi
            if ((LL <= 300)); then
                J=KEY[LL]
                forced $LL && ((TRAVD[J] == K)) && K2=KK
            fi
            ((TRAVV[KK] < 0)) && break
            ((KK++))
        done
        KK=K2
        if ((KK != 0)); then L=25; return; fi
        rspeak 140
        L=2 ;;
    25) ((K = TRAVV[KK] < 0 ? -TRAVV[KK] : TRAVV[KK]))
        KK=KEY[LOC]
        L=9 ;;
    30) ((DETAIL < 3)) && rspeak 15
        ((DETAIL++))
        WZDARK=0 ABB[LOC]=0
        L=2 ;;
    40) if ((LOC < 8)); then rspeak 57; else rspeak 58; fi
        L=2 ;;
    50) SPK=12
        ((K >= 43 && K <= 50 && (SPK = 9)))
        ((K == 29 || K == 30)) && SPK=9
        ((K == 7 || K == 36 || K == 37)) && SPK=10
        ((K == 11 || K == 19)) && SPK=11
        ((VERB == FIND || VERB == INVENT)) && SPK=59
        ((K == 62 || K == 65)) && SPK=42
        ((K == 17)) && SPK=80
        rspeak $SPK
        L=2 ;;
    90) rspeak 23; OLDLC2=LOC; L=99 ;;
    99) if ((CLOSNG)); then rspeak 131; ((NUMDIE++)); L=20000; return; fi
        local -i yea=0
        yes $((81 + NUMDIE * 2)) $((82 + NUMDIE * 2)) 54 && yea=1
        ((NUMDIE++))
        if ((NUMDIE == MAXDIE || !yea)); then L=20000; return; fi
        PLACE[WATER]=0 PLACE[OIL]=0
        toting $LAMP && PROP[LAMP]=0
        for ((J = 1; J <= 100; J++)); do
            ((I = 101 - J))
            toting $I || continue
            K=OLDLC2
            ((I == LAMP)) && K=1
            drop $I $K
        done
        LOC=3 OLDLOC=LOC
        L=2000 ;;
    *)  verbs2 ;;
    esac
}

verbs2() {
    case $L in
    8000) t_what; OBJ=0; L=2600 ;;
    8010)
        if ((ATLOC[LOC] == 0 || LINK[ATLOC[LOC]] != 0)) || dwarf_here; then L=8000; return; fi
        OBJ=ATLOC[LOC]
        L=9010 ;;
    9010)                                          # take
        if toting $OBJ; then L=2011; return; fi
        SPK=25
        ((OBJ == PLANT && PROP[PLANT] <= 0)) && SPK=115
        ((OBJ == BEAR && PROP[BEAR] == 1)) && SPK=169
        ((OBJ == CHAIN && PROP[BEAR] != 0)) && SPK=170
        if ((FIXED[OBJ] != 0)); then L=2011; return; fi
        if ((OBJ == WATER || OBJ == OIL)); then
            liq
            if here $BOTTLE && ((V == OBJ)); then
                OBJ=BOTTLE
            else
                OBJ=BOTTLE
                if toting $BOTTLE && ((PROP[BOTTLE] == 1)); then L=9220; return; fi
                ((PROP[BOTTLE] != 1)) && SPK=105
                toting $BOTTLE || SPK=104
                L=2011
                return
            fi
        fi
        if ((HOLDNG >= 7)); then rspeak 92; L=2012; return; fi
        if ((OBJ == BIRD && PROP[BIRD] == 0)); then
            if toting $ROD; then rspeak 26; L=2012; return; fi
            if ! toting $CAGE; then rspeak 27; L=2012; return; fi
            PROP[BIRD]=1
        fi
        ((OBJ == BIRD || OBJ == CAGE)) && ((PROP[BIRD] != 0)) && carry $((BIRD + CAGE - OBJ)) $LOC
        carry $OBJ $LOC
        liq; K=V
        ((OBJ == BOTTLE && K != 0)) && PLACE[K]=-1
        L=2009 ;;
    9020)                                          # drop
        toting $ROD2 && ((OBJ == ROD)) && ! toting $ROD && OBJ=ROD2
        if ! toting $OBJ; then L=2011; return; fi
        L=9024
        if ((OBJ == BIRD)) && here $SNAKE; then
            rspeak 30
            if ((CLOSED)); then L=19000; return; fi
            dstroy $SNAKE
            PROP[SNAKE]=1
            L=9021
        fi ;;
    9021)
        liq; K=V
        ((K == OBJ)) && OBJ=BOTTLE
        ((OBJ == BOTTLE && K != 0)) && PLACE[K]=0
        ((OBJ == CAGE && PROP[BIRD] != 0)) && drop $BIRD $LOC
        ((OBJ == BIRD)) && PROP[BIRD]=0
        drop $OBJ $LOC
        L=2012 ;;
    9024)
        if ((OBJ == COINS)) && here $VEND; then
            dstroy $COINS; drop $BATTER $LOC; pspeak $BATTER 0
            L=2012
            return
        fi
        if ((OBJ == BIRD)) && at $DRAGON && ((PROP[DRAGON] == 0)); then
            rspeak 154; dstroy $BIRD; PROP[BIRD]=0
            ((PLACE[SNAKE] == PLAC[SNAKE] && TALLY2++))
            L=2012
            return
        fi
        if ((OBJ == BEAR)) && at $TROLL; then
            rspeak 163
            move $TROLL 0; move $((TROLL + 100)) 0
            move $TROLL2 ${PLAC[TROLL]}; move $((TROLL2 + 100)) ${FIXD[TROLL]}
            juggle $CHASM
            PROP[TROLL]=2
            L=9021
            return
        fi
        if ((OBJ != VASE || LOC == PLAC[PILLOW])); then rspeak 54; L=9021; return; fi
        PROP[VASE]=2
        at $PILLOW && PROP[VASE]=0
        pspeak $VASE $((PROP[VASE] + 1))
        ((PROP[VASE] != 0 && (FIXED[VASE] = -1)))
        L=9021 ;;
    9030)                                          # say
        ((WD2[0] != 0)) && WD1=("${WD2[@]}")
        vocab ${WD1[0]} ${WD1[1]} -1; I=V
        if ((I == 62 || I == 65 || I == 71 || I == 2025)); then
            WD2[0]=0 OBJ=0 L=2630
            return
        fi
        t_okay
        L=2012 ;;
    8040)
        SPK=28
        here $CLAM && OBJ=CLAM
        here $OYSTER && OBJ=OYSTER
        at $DOOR && OBJ=DOOR
        at $GRATE && OBJ=GRATE
        if ((OBJ != 0)) && here $CHAIN; then L=8000; return; fi
        here $CHAIN && OBJ=CHAIN
        if ((OBJ == 0)); then L=2011; return; fi
        L=9040 ;;
    9040)                                          # open, lock
        if ((OBJ == CLAM || OBJ == OYSTER)); then L=9046; return; fi
        ((OBJ == DOOR)) && SPK=111
        ((OBJ == DOOR && PROP[DOOR] == 1)) && SPK=54
        ((OBJ == CAGE)) && SPK=32
        ((OBJ == KEYS)) && SPK=55
        ((OBJ == GRATE || OBJ == CHAIN)) && SPK=31
        if ((SPK != 31)) || ! here $KEYS; then L=2011; return; fi
        if ((OBJ == CHAIN)); then L=9048; return; fi
        if ((CLOSNG)); then
            K=130
            ((PANIC)) || CLOCK2=15
            PANIC=-1 L=2010
            return
        fi
        ((K = 34 + PROP[GRATE]))
        PROP[GRATE]=1
        ((VERB == LOCK)) && PROP[GRATE]=0
        ((K += 2 * PROP[GRATE]))
        L=2010 ;;
    9046)
        K=0; ((OBJ == OYSTER)) && K=1
        ((SPK = 124 + K))
        toting $OBJ && ((SPK = 120 + K))
        toting $TRIDNT || ((SPK = 122 + K))
        ((VERB == LOCK)) && SPK=61
        L=2011
        ((SPK != 124)) && return
        dstroy $CLAM; drop $OYSTER $LOC; drop $PEARL 105 ;;
    9048)
        L=2011
        if ((VERB == LOCK)); then
            SPK=172
            ((PROP[CHAIN] != 0)) && SPK=34
            ((LOC != PLAC[CHAIN])) && SPK=173
            ((SPK != 172)) && return
            PROP[CHAIN]=2
            toting $CHAIN && drop $CHAIN $LOC
            FIXED[CHAIN]=-1
            return
        fi
        SPK=171
        ((PROP[BEAR] == 0)) && SPK=41
        ((PROP[CHAIN] == 0)) && SPK=37
        ((SPK != 171)) && return
        PROP[CHAIN]=0 FIXED[CHAIN]=0
        ((PROP[BEAR] != 3 && (PROP[BEAR] = 2)))
        ((FIXED[BEAR] = 2 - PROP[BEAR])) ;;
    9070)                                          # light
        L=2011
        here $LAMP || return
        SPK=184
        ((LIMIT < 0)) && return
        PROP[LAMP]=1
        rspeak 39
        if ((WZDARK)); then L=2000; else L=2012; fi ;;
    9080)                                          # extinguish
        L=2011
        here $LAMP || return
        PROP[LAMP]=0
        rspeak 40
        dark && rspeak 16
        L=2012 ;;
    9090)                                          # wave
        ! toting $OBJ && ! { ((OBJ == ROD)) && toting $ROD2; } && SPK=29
        L=2011
        ((OBJ == ROD)) && at $FISSUR && toting $OBJ && ((!CLOSNG)) || return
        ((PROP[FISSUR] = 1 - PROP[FISSUR]))
        pspeak $FISSUR $((2 - PROP[FISSUR]))
        L=2012 ;;
    9120) attack ;;                                # 9120-9126
    9130)                                          # pour
        if ((OBJ == BOTTLE || OBJ == 0)); then liq; OBJ=V; fi
        if ((OBJ == 0)); then L=8000; return; fi
        L=2011
        toting $OBJ || return
        SPK=78
        ((OBJ != OIL && OBJ != WATER)) && return
        PROP[BOTTLE]=1 PLACE[OBJ]=0
        SPK=77
        at $PLANT || at $DOOR || return
        if at $DOOR; then
            PROP[DOOR]=0
            ((OBJ == OIL)) && PROP[DOOR]=1
            ((SPK = 113 + PROP[DOOR]))
            return
        fi
        SPK=112
        ((OBJ != WATER)) && return
        pspeak $PLANT $((PROP[PLANT] + 1))
        ((PROP[PLANT] = (PROP[PLANT] + 2) % 6, PROP[PLANT2] = PROP[PLANT] / 2))
        K=NULL L=8 ;;
    8140) if ! here $FOOD; then L=8000; return; fi; L=8142 ;;
    8142) dstroy $FOOD; SPK=72; L=2011 ;;
    9140)                                          # eat
        if ((OBJ == FOOD)); then L=8142; return; fi
        ((OBJ == BIRD || OBJ == SNAKE || OBJ == CLAM || OBJ == OYSTER || OBJ == DWARF || OBJ == DRAGON ||
          OBJ == TROLL || OBJ == BEAR)) && SPK=71
        L=2011 ;;
    9150)                                          # drink
        liq; local -i lq=$V; liqloc $LOC
        if ((OBJ == 0 && V != WATER)) && { ((lq != WATER)) || ! here $BOTTLE; }; then L=8000; return; fi
        ((OBJ != 0 && OBJ != WATER)) && SPK=110
        L=2011
        { ((SPK == 110 || lq != WATER)) || ! here $BOTTLE; } && return
        PROP[BOTTLE]=1 PLACE[WATER]=0 SPK=74 ;;
    9160) ((OBJ != LAMP)) && SPK=76; L=2011 ;;     # rub
    9170) throw ;;                                 # 9170-9178
    8180) yes 22 54 54; ((GAVEUP = GAVEUP & 0xff00 | YEA & 255)); L=8185 ;;   # (MOVB: its low byte)
    8185) if ((GAVEUP)); then L=20000; else L=2012; fi ;;
    9190)                                          # find, inventory with an object
        liq; local -i lq=$V; liqloc $LOC
        if at $OBJ || { ((lq == OBJ)) && at $BOTTLE; } || ((K == V)); then SPK=94; fi
        for ((I = 1; I <= 5; I++)); do ((DLOC[I] == LOC && DFLAG >= 2 && OBJ == DWARF && (SPK = 94))); done
        ((CLOSED)) && SPK=138
        toting $OBJ && SPK=24
        L=2011 ;;
    8200)                                          # inventory
        SPK=98
        for ((I = 1; I <= 100; I++)); do
            ((I == BEAR)) && continue
            toting $I || continue
            ((SPK == 98)) && rspeak 99
            pspeak $I -1
            SPK=0
        done
        toting $BEAR && SPK=141
        L=2011 ;;
    9210) feed ;;                                  # 9210-9215
    9220)                                          # fill
        if ((OBJ == VASE)); then L=9222; return; fi
        L=2011
        ((OBJ != 0 && OBJ != BOTTLE)) && return
        if ((OBJ == 0)) && ! here $BOTTLE; then L=8000; return; fi
        SPK=107
        liqloc $LOC; ((V == 0 && (SPK = 106)))
        liq; ((V != 0 && (SPK = 105)))
        ((SPK != 107)) && return
        ((PROP[BOTTLE] = COND[LOC] % 4 / 2 * 2))
        liq; K=V
        toting $BOTTLE && PLACE[K]=-1
        ((K == OIL)) && SPK=108 ;;
    9222)
        SPK=29
        liqloc $LOC; ((V == 0 && (SPK = 144)))
        L=2011
        ((V == 0)) && return
        toting $VASE || return
        rspeak 145
        PROP[VASE]=2 FIXED[VASE]=-1
        L=9024 ;;
    9230)                                          # blast
        L=2011
        ((PROP[ROD2] < 0 || !CLOSED)) && return
        BONUS=133
        ((LOC == 115)) && BONUS=134
        here $ROD2 && BONUS=135
        rspeak $BONUS
        L=20000 ;;
    8240) SCORNG=-1; L=20000 ;;
    8241) SCORNG=0; t_ifquit; yes 143 54 54; ((GAVEUP = GAVEUP & 0xff00 | YEA & 255)); L=8185 ;;
    8250)                                          # fee fie foe foo
        vocab ${WD1[0]} ${WD1[1]} 3; K=V
        SPK=42
        L=2011
        if ((FOOBAR != 1 - K)); then ((FOOBAR != 0 && (SPK = 151))); return; fi
        FOOBAR=K
        if ((K != 4)); then L=2009; return; fi
        FOOBAR=0
        ((PLACE[EGGS] == PLAC[EGGS])) && return
        toting $EGGS && ((LOC == PLAC[EGGS])) && return
        ((PLACE[EGGS] == 0 && PLACE[TROLL] == 0 && PROP[TROLL] == 0 && (PROP[TROLL] = 1)))
        K=2
        here $EGGS && K=1
        ((LOC == PLAC[EGGS])) && K=0
        move $EGGS ${PLAC[EGGS]}
        pspeak $EGGS $K
        L=2012 ;;
    8260) SPK=156 ABBNUM=10000 DETAIL=3 L=2011 ;; # brief
    8270)                                          # read
        here $MAGZIN && OBJ=MAGZIN
        here $TABLET && ((OBJ = OBJ * 100 + TABLET))
        here $MESSAG && ((OBJ = OBJ * 100 + MESSAG))
        ((CLOSED)) && toting $OYSTER && OBJ=OYSTER
        if ((OBJ > 100 || OBJ == 0)) || dark; then L=8000; return; fi
        L=9270 ;;
    9270)
        if dark; then L=5190; return; fi
        ((OBJ == MAGZIN)) && SPK=190
        ((OBJ == TABLET)) && SPK=196
        ((OBJ == MESSAG)) && SPK=191
        ((OBJ == OYSTER && HINTED[2])) && toting $OYSTER && SPK=194
        L=2011
        ((OBJ == OYSTER && !HINTED[2])) && toting $OYSTER && ((CLOSED)) || return
        yes 192 193 54; HINTED[2]=YEA
        L=2012 ;;
    9280)                                          # break
        ((OBJ == MIRROR)) && SPK=148
        if ((OBJ == VASE && PROP[VASE] == 0)); then
            SPK=198
            toting $VASE && drop $VASE $LOC
            PROP[VASE]=2 FIXED[VASE]=-1
            L=2011
            return
        fi
        L=2011
        ((OBJ == MIRROR && CLOSED)) || return
        rspeak 197
        L=19000 ;;
    9290)                                          # wake
        L=2011
        ((OBJ == DWARF && CLOSED)) || return
        rspeak 199
        L=19000 ;;
    8300) save_game 1; L=2012 ;;                   # the port's: SAVEGM, "ЧАСЫ" (message 201), RSTRGM
    8310) rspeak 201; L=2012 ;;
    8320) restore_game 1; L=2012 ;;
    10000|11000|12000|12200|12400|12600|19000|20000|20020|25000) closing ;;
    *)  bug 99 ;;
    esac
}

attack() { # 9120-9126: kill, attack (and throw's leftovers)
    for ((I = 1; I <= 5; I++)); do ((DLOC[I] == LOC && DFLAG >= 2)) && break; done
    ((I > 5 && (I = 0)))
    if ((OBJ == 0)); then
        ((I != 0 && (OBJ = DWARF)))
        here $SNAKE && ((OBJ = OBJ * 100 + SNAKE))
        at $DRAGON && ((PROP[DRAGON] == 0)) && ((OBJ = OBJ * 100 + DRAGON))
        at $TROLL && ((OBJ = OBJ * 100 + TROLL))
        here $BEAR && ((PROP[BEAR] == 0)) && ((OBJ = OBJ * 100 + BEAR))
        if ((OBJ > 100)); then L=8000; return; fi
        if ((OBJ == 0)); then
            here $BIRD && ((VERB != THROW)) && OBJ=BIRD
            { here $CLAM || here $OYSTER; } && ((OBJ = 100 * OBJ + CLAM))
            if ((OBJ > 100)); then L=8000; return; fi
        fi
    fi
    L=2011
    if ((OBJ == BIRD)); then                       # 9124
        SPK=137
        ((CLOSED)) && return
        dstroy $BIRD; PROP[BIRD]=0
        ((PLACE[SNAKE] == PLAC[SNAKE] && TALLY2++))
        SPK=45
    fi
    ((OBJ == 0)) && SPK=44                         # 9125
    ((OBJ == CLAM || OBJ == OYSTER)) && SPK=150
    ((OBJ == SNAKE)) && SPK=46
    ((OBJ == DWARF)) && SPK=49
    if ((OBJ == DWARF && CLOSED)); then L=19000; return; fi
    ((OBJ == DRAGON)) && SPK=167
    ((OBJ == TROLL)) && SPK=157
    ((OBJ == BEAR)) && ((SPK = 165 + (PROP[BEAR] + 1) / 2))
    ((OBJ != DRAGON || PROP[DRAGON] != 0)) && return
    rspeak 49                                      # the dragon: with bare hands?
    VERB=0 OBJ=0
    getin; WD1=("${W1[@]}") WD2=("${W2[@]}")
    if ! dragon_yes; then L=2608; return; fi
    pspeak $DRAGON 1
    PROP[DRAGON]=2 PROP[RUG]=0
    ((K = (PLAC[DRAGON] + FIXD[DRAGON]) / 2))
    move $((DRAGON + 100)) -1; move $((RUG + 100)) 0
    move $DRAGON $K; move $RUG $K
    for ((OBJ = 1; OBJ <= 100; OBJ++)); do
        ((PLACE[OBJ] == PLAC[DRAGON] || PLACE[OBJ] == FIXD[DRAGON])) && move $OBJ $K
    done
    LOC=K K=NULL L=8
}

throw() { # 9170-9178
    toting $ROD2 && ((OBJ == ROD)) && ! toting $ROD && OBJ=ROD2
    L=2011
    toting $OBJ || return
    if ((OBJ >= 50 && OBJ <= MAXTRS)) && at $TROLL; then   # 9178
        SPK=159
        drop $OBJ 0
        move $TROLL 0; move $((TROLL + 100)) 0
        drop $TROLL2 ${PLAC[TROLL]}; drop $((TROLL2 + 100)) ${FIXD[TROLL]}
        juggle $CHASM
        return
    fi
    if ((OBJ == FOOD)) && here $BEAR; then OBJ=BEAR; L=9210; return; fi
    if ((OBJ != AXE)); then L=9020; return; fi
    for ((I = 1; I <= 5; I++)); do ((DLOC[I] == LOC)) && break; done
    if ((I <= 5)); then                            # 9172
        SPK=48
        rnd 3
        if ((R != 0)); then
            DSEEN[I]=0 DLOC[I]=0
            SPK=47
            ((DKILL++))
            ((DKILL == 1)) && SPK=149
        fi
    else
        SPK=152
        if ! { at $DRAGON && ((PROP[DRAGON] == 0)); }; then
            SPK=158
            if ! at $TROLL; then
                if here $BEAR && ((PROP[BEAR] == 0)); then          # 9176
                    SPK=164
                    drop $AXE $LOC
                    FIXED[AXE]=-1 PROP[AXE]=1
                    juggle $BEAR
                    return
                fi
                OBJ=0 L=9120
                return
            fi
        fi
    fi
    rspeak $SPK                                    # 9175
    drop $AXE $LOC
    K=NULL L=8
}

feed() { # 9210-9215
    L=2011
    if ((OBJ == BIRD)); then SPK=100; return; fi
    if ((OBJ == SNAKE || OBJ == DRAGON || OBJ == TROLL)); then
        SPK=102
        ((OBJ == DRAGON && PROP[DRAGON] != 0)) && SPK=110
        ((OBJ == TROLL)) && SPK=182
        ((OBJ != SNAKE || CLOSED)) && return
        here $BIRD || return
        SPK=101
        dstroy $BIRD; PROP[BIRD]=0
        ((TALLY2++))
        return
    fi
    if ((OBJ == DWARF)); then
        here $FOOD || return
        SPK=103
        ((DFLAG++))
        return
    fi
    if ((OBJ == BEAR)); then
        ((PROP[BEAR] == 0)) && SPK=102
        ((PROP[BEAR] == 3)) && SPK=110
        here $FOOD || return
        dstroy $FOOD
        PROP[BEAR]=1 FIXED[AXE]=0 PROP[AXE]=0
        SPK=168
        return
    fi
    SPK=14
}

pirate() { # 6020-6025: dwarf 6 has seen him
    local -i j k=0
    ((LOC == CHLOC || PROP[CHEST] >= 0)) && return
    for ((j = 50; j <= MAXTRS; j++)); do
        ((j == PYRAM && (LOC == PLAC[PYRAM] || LOC == PLAC[EMRALD]))) && continue
        if toting $j; then                         # 6022
            rspeak 128
            ((PLACE[MESSAG] == 0)) && move $CHEST $CHLOC
            move $MESSAG $CHLOC2
            for ((j = 50; j <= MAXTRS; j++)); do
                ((j == PYRAM && (LOC == PLAC[PYRAM] || LOC == PLAC[EMRALD]))) && continue
                at $j && ((FIXED[j] == 0)) && carry $j $LOC
                toting $j && drop $j $CHLOC
            done
            pirate_back
            return
        fi
        here $j && k=1
    done
    if ((TALLY == TALLY2 + 1 && k == 0 && PLACE[CHEST] == 0)) && here $LAMP && ((PROP[LAMP] == 1)); then
        rspeak 186                                 # 6025
        move $CHEST $CHLOC; move $MESSAG $CHLOC2
        pirate_back
        return
    fi
    pct 20 && ((ODLOC[6] != DLOC[6])) && rspeak 127
}
pirate_back() { DLOC[6]=CHLOC ODLOC[6]=CHLOC DSEEN[6]=0; }   # 6024

hint() { # 40000: hint HINT is due (the 2600 loop goes on after it)
    local -i due=0
    case $((HINT - 3)) in
        1) ((PROP[GRATE] == 0)) && ! here $KEYS && due=1 ;;
        2) here $BIRD && toting $ROD && ((OBJ == BIRD)) && due=1 ;;
        3) here $SNAKE && ! here $BIRD && due=1 ;;
        4) ((ATLOC[LOC] == 0 && ATLOC[OLDLOC] == 0 && ATLOC[OLDLC2] == 0 && HOLDNG > 1)) && due=1 ;;
        5) ((PROP[EMRALD] != -1 && PROP[PYRAM] == -1)) && due=1 ;;
        6) due=1 ;;
        *) bug 27 ;;
    esac
    if ((due)); then                               # 40010
        HINTLC[HINT]=0
        yes ${HINTS[HINT + 40]} 0 54 || return 0
        t_hintcost ${HINTS[HINT + 20]}
        yes 175 ${HINTS[HINT + 60]} 54; HINTED[HINT]=YEA
        ((HINTED[HINT] && LIMIT > 30 && (LIMIT += 30 * HINTS[HINT + 20])))
        HINTLC[HINT]=0
    elif ((HINT != 5)); then
        HINTLC[HINT]=0                             # 40020 (40500's way out is 40030: no reset)
    fi
    return 0
}

closing() { # 10000-25000: the cave closing, the lamp, the end, the score
    local -i i k
    case $L in
    10000)
        PROP[GRATE]=0 PROP[FISSUR]=0
        for ((i = 1; i <= 6; i++)); do DSEEN[i]=0 DLOC[i]=0; done
        move $TROLL 0; move $((TROLL + 100)) 0
        move $TROLL2 ${PLAC[TROLL]}; move $((TROLL2 + 100)) ${FIXD[TROLL]}
        juggle $CHASM
        ((PROP[BEAR] != 3)) && dstroy $BEAR
        PROP[CHAIN]=0 FIXED[CHAIN]=0 PROP[AXE]=0 FIXED[AXE]=0
        rspeak 129
        CLOCK1=-1 CLOSNG=-1
        L=19999 ;;
    11000)
        put $BOTTLE 115 1; PROP[BOTTLE]=V
        put $PLANT 115 0; PROP[PLANT]=V
        put $OYSTER 115 0; PROP[OYSTER]=V
        put $LAMP 115 0; PROP[LAMP]=V
        put $ROD 115 0; PROP[ROD]=V
        put $DWARF 115 0; PROP[DWARF]=V
        LOC=115 OLDLOC=115 NEWLOC=115
        put $GRATE 116 0
        put $SNAKE 116 1; PROP[SNAKE]=V
        put $BIRD 116 1; PROP[BIRD]=V
        put $CAGE 116 0; PROP[CAGE]=V
        put $ROD2 116 0; PROP[ROD2]=V
        put $PILLOW 116 0; PROP[PILLOW]=V
        put $MIRROR 115 0; PROP[MIRROR]=V
        FIXED[MIRROR]=116
        for ((i = 1; i <= 100; i++)); do toting $i && dstroy $i; done
        rspeak 132
        CLOSED=-1
        L=2 ;;
    12000)
        rspeak 188
        PROP[BATTER]=1
        toting $BATTER && drop $BATTER $LOC
        ((LIMIT += 2500))
        LMWARN=0
        L=19999 ;;
    12200)
        L=19999
        ((LMWARN)) && return
        here $LAMP || return
        LMWARN=-1
        SPK=187
        ((PLACE[BATTER] == 0)) && SPK=183
        ((PROP[BATTER] == 1)) && SPK=189
        rspeak $SPK ;;
    12400)
        LIMIT=-1 PROP[LAMP]=0
        here $LAMP && rspeak 184
        L=19999 ;;
    12600) rspeak 185; GAVEUP=-1; L=20000 ;;
    19000) rspeak 136; L=20000 ;;
    20000)
        SCORE=0 MXSCOR=0
        for ((i = 50; i <= MAXTRS; i++)); do
            ((PTEXT[i] == 0)) && continue
            k=12
            ((i == CHEST)) && k=14
            ((i > CHEST)) && k=16
            ((PROP[i] >= 0 && (SCORE += 2)))
            ((PLACE[i] == 3 && PROP[i] == 0 && (SCORE += k - 2)))
            ((MXSCOR += k))
        done
        ((SCORE += (MAXDIE - NUMDIE) * 10, MXSCOR += MAXDIE * 10))
        ((!(SCORNG || GAVEUP) && (SCORE += 4)))
        ((MXSCOR += 4))
        ((DFLAG != 0 && (SCORE += 25)))
        ((MXSCOR += 25))
        ((CLOSNG && (SCORE += 25)))
        ((MXSCOR += 25))
        if ((CLOSED)); then
            ((BONUS == 0 && (SCORE += 10)))
            ((BONUS == 135 && (SCORE += 25)))
            ((BONUS == 134 && (SCORE += 30)))
            ((BONUS == 133 && (SCORE += 45)))
        fi
        ((MXSCOR += 45))
        ((PLACE[MAGZIN] == 108 && (SCORE += 1)))
        ((MXSCOR += 1, SCORE += 2, MXSCOR += 2))
        for ((i = 1; i <= HNTMAX; i++)); do ((HINTED[i] && (SCORE -= HINTS[i + 20]))); done
        if ((SCORNG)); then L=8241; return; fi
        t_score
        for ((i = 1; i <= CLSSES; i++)); do ((CVAL[i] >= SCORE)) && break; done
        if ((i > CLSSES)); then t_offscale; L=25000; return; fi
        speak ${CTEXT[i]}
        if ((i == CLSSES - 1)); then t_congrats; L=25000; return; fi
        t_nextrating $((CVAL[i] + 1 - SCORE))
        L=25000 ;;
    25000) the_end ;;
    esac
}
# ---------------------------------------------------------------------------------------------------------
# The saved game (24702 SAVEGM, 26440 RSTRGM): the COMMON in 13 unformatted records, as RT-11 FORTRAN writes them
# - 256-word blocks: the records' words, and from the block's end the byte offsets where records end in it and
# their count (0100000 in the last block; its buffer is not cleared between blocks: the last one ends with the
# block before's words). NAME - a word, NAME:N - an array's N words, @ - LOGICAL*4 (a word and a zero)
SAVE_LAYOUT=(
    'STAMP1 STAMP2 STAMP3'
    'RTEXT:205 KTAB:300 ATAB1:300 ATAB2:300'
    'ATLOC:150 LINK:200 PLACE:100 FIXED:100 HOLDNG'
    'PTEXT:100 ABB:150 W42532 W42534 CLSSES'
    'OLDLOC LOC CVAL:12 NEWLOC KEY:150'
    'PLAC:100 FIXD:100 ACTSPK:35 COND:150 HINTS:80'
    'HNTMAX PROP:100 TALLY TALLY2 HINTLC:20'
    'CHLOC CHLOC2 DSEEN:6@ DFLAG DLOC:6 DALTLC'
    'TURNS LMWARN@ KNFLOC DETAIL ABBNUM'
    'NUMDIE MAXDIE DKILL FOOBAR BONUS'
    'CLOCK1 CLOCK2 CLOSNG@ PANIC@ CLOSED@'
    'GAVEUP@ SCORNG@ ODLOC:6 CTEXT:12 STEXT:150 LTEXT:150'
    'TRAVV:750 TRAVC:750 TRAVD:750 MAXTRS HINTED:20@ W60264'
)
declare -i STAMP1=3 STAMP2=0 STAMP3=8257              # (33014: the program's; AINDX.DAT has the same)

save_words() { # SAVE_LAYOUT's record $1: SW - its words
    local item name ref t
    local -i n i l
    SW=()
    for item in ${SAVE_LAYOUT[$1]}; do
        name=${item%%[:@]*} t=${item%@} n=1 l=0
        [[ $item == *@ ]] && l=1
        [[ $t == *:* ]] && n=${t#*:}
        if [[ $item == *:* ]]; then
            for ((i = 1; i <= n; i++)); do ref="$name[$i]"; SW+=($((${!ref} & 0xffff))); ((l)) && SW+=(0); done
        else
            SW+=($((${!name} & 0xffff))); ((l)) && SW+=(0)
        fi
    done
}

load_words() { # load_words R: record R's variables from RW (its words)
    local item name t
    local -i n i l p=0
    for item in ${SAVE_LAYOUT[$1]}; do
        name=${item%%[:@]*} t=${item%@} n=1 l=0
        [[ $item == *@ ]] && l=1
        if [[ $item == *:* ]]; then
            n=${t#*:}
            for ((i = 1; i <= n; i++)); do printf -v "$name[$i]" '%d' $((RW[p] - (RW[p] >> 15) * 65536)); ((p += 1 + l)); done
        else
            printf -v "$name" '%d' $((RW[p] - (RW[p] >> 15) * 65536)); ((p += 1 + l))
        fi
    done
}
declare -ia SW=() RW=()

save_game() { # 24702 FLAG: the game into SAVE_FILE; FLAG: "ЗАПИСАНО."
    local s='' h
    local -ia buf=() ends=()
    local -i r n=0 w i
    for ((i = 0; i < 256; i++)); do buf[i]=0; done
    for ((r = 0; r < ${#SAVE_LAYOUT[@]}; r++)); do
        save_words $r
        for w in "${SW[@]}"; do
            if ((n >= 255 - ${#ends[@]})); then save_block 0; n=0 ends=(); fi
            buf[n++]=w
        done
        if ((n > 254 - ${#ends[@]})); then save_block 0; n=0 ends=(); fi
        ends+=($n)
    done
    save_block 1
    if ! printf "$s" 2>/dev/null > "$SAVE_FILE"; then fortran_error SAVEGM; fi
    (($1)) && rec 'zapisano.'
    I=0
}
save_block() { # (save_game's) the block in buf, the last if $1
    local -i i
    for ((i = 0; i < ${#ends[@]}; i++)); do buf[254 - i]=$((2 * ends[i])); done
    buf[255]=$((${#ends[@]} | $1 << 15))
    for ((i = 0; i < 256; i++)); do printf -v h '\\x%02x\\x%02x' $((buf[i] & 255)) $((buf[i] >> 8)); s+=$h; done
}

restore_game() { # 26440 FLAG: the game from SAVE_FILE (none: the runtime's error, the end); FLAG: what came of it
    local c
    local -ia bytes=() words=()
    local -i i n b k e p r
    [[ -f $SAVE_FILE && -r $SAVE_FILE ]] || fortran_error RSTRGM
    while IFS= read -r -d '' -n 1 c; do
        if [[ -z $c ]]; then bytes+=(0); else bytes+=(${ORD["$c"]}); fi
    done < "$SAVE_FILE"
    for ((i = 0; i + 1 < ${#bytes[@]}; i += 2)); do words+=($((bytes[i] | bytes[i + 1] << 8))); done
    RECS=() n=0                                    # the records: RECS[r] - their words
    local rec=''
    for ((b = 0; b + 256 <= ${#words[@]}; b += 256)); do
        ((k = words[b + 255] & 0x7fff, p = 0))
        for ((i = 0; i < k; i++)); do
            ((e = words[b + 254 - i] / 2))
            for (( ; p < e && p < 255; p++)); do rec+=" ${words[b + p]}"; done
            RECS[n++]=$rec rec=''
        done
        for (( ; p < 255 - k; p++)); do rec+=" ${words[b + p]}"; done
        ((words[b + 255] & 0x8000)) && break
    done
    RW=(${RECS[0]:-})
    if ((${#RW[@]} < 2 || RW[0] != STAMP1 || RW[1] != STAMP2)); then
        (($1)) && rec 'fajl staryj , wosstanowite fajly.'
        I=-1
        return
    fi
    for ((r = 1; r < ${#SAVE_LAYOUT[@]}; r++)); do  # (a record too short: as if none)
        save_words $r
        RW=(${RECS[r]:-})
        ((${#RW[@]} >= ${#SW[@]})) || fortran_error RSTRGM
    done
    for ((r = 1; r < ${#SAVE_LAYOUT[@]}; r++)); do RW=(${RECS[r]}); load_words $r; done
    (($1)) && rec 'wosstanowleno.'
    I=0
}
declare -a RECS=()
declare -A ORD=()
init_ord() { local -i n; for ((n = 1; n < 256; n++)); do ORD["${CHR[n]}"]=$n; done; }

fortran_error() { # the runtime's error 28 (OPEN FAILED) in routine $1, and the end
    plus $'\r\n?ERR 28 OPEN FAILED FOR FILE\r\nIN   ROUTINE "'"$1"$'"  LINE ?\r\n\r\nFROM ROUTINE "MAIN  "  LINE ?\r\n'
    plus $'\r\nFROM ROUTINE "ADVENT"  LINE ?\r\n\r\n'
    the_end
}
# ---------------------------------------------------------------------------------------------------------
# The output, as the FORTRAN runtime makes it: a record (carriage control blank) owes its line feed to the next
# one - which sends it first - and ends with CR; '$' ends a record with neither (the prompt, the start of a line
# A5TOA1 finishes), '+' adds to the line. A READ leaves no line feed owed (the echo of Return ended the line).
declare -i LFDUE=0

rec() { # rec TEXT: a record
    ((LFDUE)) && emit $'\n'
    [[ -n $1 ]] && emit "$1"$'\r'
    LFDUE=1
}
recd() { ((LFDUE)) && emit $'\n'; emit "$1"; LFDUE=0; }   # recd TEXT: a record ended with '$'
plus() { emit "$1"; }                                # plus TEXT: '+' (with '$': TEXT alone)

# The terminal: KOI-7, Latin (SI) or Russian (SO: the program's first text begins with it): 0100-0137 the Latin
# capitals or the small Cyrillic letters, 0140-0176 the capital Cyrillic ones in both
K_FROM=(@ A B C D E F G H I J K L M N O P Q R S T U V W X Y Z '[' '\' ']' '^' _)
K_SMALL=(ю а б ц д е ф г х и й к л м н о п я р с т у ж в ь ы з ш э щ ч ъ)
K_CAP=(Ю А Б Ц Д Е Ф Г Х И Й К Л М Н О П Я Р С Т У Ж В Ь Ы З Ш Э Щ Ч)
declare -i SHIFT=0

koi() { # koi TEXT: U - as the terminal showed it (SHIFT: SO on)
    local s=$1 seg
    U=''
    while :; do
        seg=${s%%[$'\x0e\x0f']*}
        koi_seg "$seg"
        U+=$KS
        s=${s:${#seg}}
        [[ -z $s ]] && return
        [[ ${s:0:1} == $'\x0e' ]] && SHIFT=1 || SHIFT=0
        s=${s:1}
    done
}
koi_seg() { # KS: $1 (no SO, SI in it) as shown
    local s=$1
    local -i i
    if [[ $s == *[$'\x60'-$'\x7e']* ]]; then
        for ((i = 0; i < 31; i++)); do s=${s//"${CHR[0x60 + i]}"/${K_CAP[i]}}; done
    fi
    if ((SHIFT)) && [[ $s == *[@-_]* ]]; then
        for ((i = 0; i < 32; i++)); do s=${s//"${K_FROM[i]}"/${K_SMALL[i]}}; done
    fi
    KS=$s
}
U='' KS=''

# The line: what is written goes out at BAUD (CT microseconds a character, 10 bits), a few characters at a time
declare -i CT=0 CHUNK=8 LT=0

emit() { # emit TEXT: the program's bytes to the terminal
    local s=$1 piece
    local -i n
    if [[ $TEST == 1 ]]; then
        printf '%s' "$s"
        return 0
    fi
    if ((CT == 0)); then
        koi "$s"; printf '%s' "$U"
        return 0
    fi
    while [[ -n $s ]]; do
        piece=${s:0:CHUNK} s=${s:CHUNK}
        n=${#piece}
        koi "$piece"
        now_us
        ((LT < NOW && (LT = NOW), LT += n * CT))
        ((LT > NOW + 1000)) && snore_us $((LT - NOW))
        printf '%s' "$U"
    done
    return 0
}

# ---------------------------------------------------------------------------------------------------------
# The keyboard, as RT-11 had it: a line typed, echoed and edited (Delete, Ctrl-U), that the program gets after
# Return. The KOI-7 keyboard's codes: Cyrillic letters 0140-0176 (here typed as such, or as the Latin small
# letters of the same codes), Latin capitals 0101-0132 (the small Cyrillic ones after SO)
LINE='' CH=''
declare -a SCRIPT=()
declare -i SP=0

readline() { # LINE: a line as the TT handler gave it (without CR LF)
    LINE=''
    while :; do
        getkey
        case $CH in
            $'\r'|$'\n') emit $'\r\n'; break ;;
            $'\x7f'|$'\b') [[ -n $LINE ]] && { LINE=${LINE%?}; emit $'\b \b'; } ;;
            $'\x15') LINE=''; emit $'^U\r\n' ;;
            *) [[ $CH > $'\x1f' ]] && { LINE+=$CH; emit "$CH"; } ;;
        esac
    done
    LFDUE=0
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

# Cyrillic letters typed (UTF-8: 0320 0220-0257 А-Я, 0320 0260-0277 а-п, 0321 0200-0217 р-я; Ё ё as Е) ->
# KOI-7: the capital letters' codes (Ъ: 0177, Delete - the KOI-7 keyboard's)
KEYMAP=(97 98 119 103 100 101 118 122 105 106 107 108 109 110 111 112 114 115 116 117 102 104 99 126 123 125
        127 121 120 124 96 113)

read_key() { # a key: CH as the KOI-7 keyboard sent it ('' none: an arrow, a key it had not)
    local k k2
    local -i b c
    IFS= read -rsn1 -d '' k || exit 0             # no terminal left: the end
    CH=''
    case $k in
        $'\e')                                     # (an arrow's or a function key's sequence away)
            if key_within_us 20000; then
                IFS= read -rsn1 -d '' k2 || exit 0
                if [[ $k2 == [[O] ]]; then
                    while key_within_us 20000 && IFS= read -rsn1 -d '' k; do [[ $k == [A-Za-z~] ]] && break; done
                fi
            fi ;;
        $'\n') CH=$'\r' ;;
        $'\xd0'|$'\xd1')
            key_within_us 20000 && IFS= read -rsn1 -d '' k2 || return 0
            printf -v b '%d' "'$k2"
            if [[ $k == $'\xd0' ]]; then
                ((b == 0x81)) && b=0x95
                ((b >= 0x90 && b <= 0xbf)) && CH=${CHR[KEYMAP[(b - 0x90) % 32]]}
            else
                ((b == 0x91)) && b=0xb5
                ((b >= 0x80 && b <= 0x8f)) && CH=${CHR[KEYMAP[b - 0x80 + 16]]}
                ((b == 0xb5)) && CH=${CHR[KEYMAP[5]]}
            fi ;;
        *) printf -v c '%d' "'$k"; ((c > 0 && c < 128)) && CH=$k ;;
    esac
    return 0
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
declare -i NOW=0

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

the_end() { exit 0; }                              # (the runtime's exit: the last line's line feed never sent)

on_suspend() {
    printf '\r\n'
    stty $stty_g
    trap - TSTP
    kill -TSTP $$
}

on_resume() { # (IFS may be read's empty one: a trap runs inside it; no read or $(...) in it - see GOALS)
    local IFS=$' \t\n'
    stty -echo -icanon -iexten
    now_us; LT=NOW
    trap on_suspend TSTP
}

at_exit() {
    printf '\r\n'
    stty $stty_g 2>/dev/null
}

main() {
    init_chr
    init_ord
    local d m day y
    if [[ $TEST == 1 ]]; then
        local l
        d='1 1 94'
        while IFS= read -r l; do
            case $l in
                k\ *) SCRIPT+=($((10#${l#k }))) ;;
                d\ *) d=${l#d } ;;
                s\ *) save_bytes "${l#s }" ;;
            esac
        done
    else
        [[ -t 0 && -t 1 ]] || { echo "advent needs a terminal"; exit 1; }
        [[ -n ${EPOCHREALTIME:-} ]] || { echo "bash 5 or newer is needed (EPOCHREALTIME)"; exit 1; }
        ((BAUD)) && CT=10000000/BAUD CHUNK=BAUD/600+1
        printf -v d '%(%m %d %Y)T' -1
        read -r m day y <<< "$d"
        d="$((10#$m)) $((10#$day)) $((10#$y - 1900))"
        stty_g=$(stty -g)
        trap at_exit EXIT
        trap exit TERM INT
        trap on_suspend TSTP
        trap on_resume CONT
        stty -echo -icanon -iexten
        now_us; LT=NOW
    fi
    idate $d
    game
}

save_bytes() { # (tests) the saved game's file: the bytes in $1
    local s='' b
    for b in $1; do printf -v b '\\x%02x' "$b"; s+=$b; done
    printf "$s" > "$SAVE_FILE"
}

idate() { # 5402 M D Y (the year - 1900): IDATE's month, day and year, which seed the random numbers: INIRND(month
    local -i y=$(((($3 - 72) & 31) + 72)) m      # OR year, day OR year). RT-11's date: 5 bits of the year from
    ((m = $1 | ((($3 - 72) >> 5) & 1) << 4))       # 1972, the age (32 years more) in bits 14-15 - and IDATE takes
    inirnd $((m | y)) $(($2 | y))                  # the month's 5 bits from bit 10: in 2004-2035 it is 16 more
}

main "$@"
