#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""mkdata.py - the data block of advent.sh, made from the original: the program's COMMON as RSTRGM leaves it after
reading AINDX.DAT (the original is run in rt11play to its first question and its memory read: the arrays, and the
words by their names), and the 849 records of ATEXT.DAT (the message number, the text: KOI-7, its blank pairs at
the end cut as SPEAK cuts them; the two records after them are NULs). advent.sh holds it from "# ---- the data" to
"# ---- the end of the data ----".

    mkdata.py > data.sh        (needs ADVENT.SAV, AINDX.DAT, ATEXT.DAT here: fetch.sh)
    mkdata.py --check          advent.sh's block the same as it would make
"""
import os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import adventorig

# the COMMON's arrays (address, words, name) and its words (address, name), as RSTRGM reads them
ARRAYS = [(0o33022, 205, 'RTEXT'), (0o34016, 300, 'KTAB'), (0o35146, 300, 'ATAB1'), (0o36276, 300, 'ATAB2'),
          (0o37430, 150, 'ATLOC'), (0o40104, 200, 'LINK'), (0o40724, 100, 'PLACE'), (0o41234, 100, 'FIXED'),
          (0o41546, 100, 'PTEXT'), (0o42056, 150, 'ABB'), (0o42544, 12, 'CVAL'), (0o42646, 150, 'KEY'),
          (0o43322, 100, 'PLAC'), (0o43632, 100, 'FIXD'), (0o44142, 35, 'ACTSPK'), (0o44250, 150, 'COND'),
          (0o44724, 80, 'HINTS'), (0o45166, 100, 'PROP'), (0o45502, 20, 'HINTLC'), (0o45556, 6, 'DSEEN'),
          (0o45610, 6, 'DLOC'), (0o46064, 6, 'ODLOC'), (0o46116, 12, 'CTEXT'), (0o46146, 150, 'STEXT'),
          (0o46622, 150, 'LTEXT'), (0o47300, 750, 'TRAVV'), (0o52234, 750, 'TRAVC'), (0o55170, 750, 'TRAVD'),
          (0o60144, 20, 'HINTED')]
# its words: the constants (the objects' and verbs' numbers ovl1 finds with VOCAB, sizes) and the variables'
# first values; Woods' names, and W... for two words of the saved games the play never uses
WORDS = [(0o37426, 'TABSIZ'), (0o41544, 'HOLDNG'), (0o42532, 'W42532'), (0o42534, 'W42534'), (0o42536, 'CLSSES'),
         (0o42540, 'OLDLOC'), (0o42542, 'LOC'), (0o42644, 'NEWLOC'), (0o45164, 'HNTMAX'), (0o45476, 'TALLY'),
         (0o45500, 'TALLY2'), (0o45552, 'CHLOC'), (0o45554, 'CHLOC2'), (0o45606, 'DFLAG'), (0o45624, 'DALTLC')] + [
    (0o45626 + 2 * i, n) for i, n in enumerate(
        'KEYS LAMP GRATE CAGE ROD ROD2 STEPS BIRD DOOR PILLOW SNAKE FISSUR TABLET CLAM OYSTER MAGZIN DWARF KNIFE FOOD '
        'BOTTLE WATER OIL PLANT PLANT2 AXE MIRROR DRAGON CHASM TROLL TROLL2 BEAR MESSAG VEND BATTER NUGGET COINS '
        'CHEST EGGS TRIDNT VASE EMRALD PYRAM PEARL RUG CHAIN BACK LOOK CAVE NULL ENTRNC DPRSSN SAY LOCK THROW FIND '
        'INVENT'.split())] + [
    (0o46006, 'TURNS'), (0o46010, 'LMWARN'), (0o46014, 'KNFLOC'), (0o46016, 'DETAIL'), (0o46020, 'ABBNUM'),
    (0o46022, 'NUMDIE'), (0o46024, 'MAXDIE'), (0o46026, 'DKILL'), (0o46030, 'FOOBAR'), (0o46032, 'BONUS'),
    (0o46034, 'CLOCK1'), (0o46036, 'CLOCK2'), (0o46040, 'CLOSNG'), (0o46044, 'PANIC'), (0o46050, 'CLOSED'),
    (0o46054, 'GAVEUP'), (0o46060, 'SCORNG'), (0o46100, 'STREAM'), (0o46102, 'SPICES'), (0o60142, 'MAXTRS'),
    (0o60264, 'W60264'), (0o34002, 'POUR1'), (0o34004, 'POUR2'), (0o34006, 'WEST1'), (0o34010, 'WEST2'),
    (0o34012, 'ENTE1'), (0o34014, 'ENTE2')]


def common():
    """the memory when the program first waits for a line"""
    m = adventorig.Machine(['d 1 1 94'], os.path.join(HERE))
    try:
        for _ in range(200_000_000):
            m.step()
    except adventorig.Stop:
        pass
    return m


def main():
    m = common()
    s = lambda a: (lambda v: v - 65536 if v > 32767 else v)(m.rw(a))
    print('''# ---- the data: made by tools/mkdata.py from the original (AINDX.DAT, ATEXT.DAT) ----
# The COMMON as the program has it when it first asks (Woods' names; arrays from 1): the texts' first records in
# ATEXT.DAT - RTEXT (messages), LTEXT and STEXT (the locations' long and short descriptions), PTEXT (the objects'),
# CTEXT (the classes of CVAL's scores); the vocabulary - KTAB the words' numbers (1-99 motions, 1000+ objects,
# 2000+ verbs, 3000+ messages; -1 its end) and ATAB1, ATAB2 their first four letters (KOI-7, two to a word); the
# travel table - KEY(L) its first entry for location L, each entry TRAVV (the motion; 1 any; negative: the
# location's last), TRAVC (the condition: 0 always, 1-99 a percentage, 100+K carrying K, 200+K K here, 300+K+100N
# PROP(K) not N) and TRAVD (where to: a location, 301-303 special, 500+M message M); the objects - PLACE, FIXED,
# ATLOC (the first one at a location), LINK (the next), PROP, PLAC and FIXD (where they start); COND (the
# locations' bits: lit, liquids, hints), ABB, ACTSPK, HINTS(H, 1-4) (H + 20 x (i - 1): turns, cost, question,
# hint), HINTLC, HINTED, the dwarves' DLOC, ODLOC, DSEEN; DSEEN, HINTED and the like are logicals: -1 true''')
    for a, n, name in ARRAYS:
        vals = [s(a + 2 * i) for i in range(n)]
        print('declare -ia %s=(0 %s)' % (name, ' '.join(map(str, vals))))
    print('# the COMMON\'s words: the constants (the objects\' and verbs\' numbers, sizes) and the variables\' first values')
    for i in range(0, len(WORDS), 8):
        print('declare -i ' + ' '.join('%s=%d' % (name, s(a)) for a, name in WORDS[i:i + 8]))
    d = open(os.path.join(HERE, 'ATEXT.DAT'), 'rb').read()
    ks, xs = [], []
    for i in range(s(0o42532)):             # the records the texts fill (the rest: NULs)
        rec = d[74 * i:74 * i + 74]
        ks.append(int.from_bytes(rec[:2], 'little', signed=True))
        t = rec[2:]
        while len(t) >= 2 and t[-2:] == b'  ':
            t = t[:-2]
        lit = ''.join('\\\\' if c == 0x5c else "\\'" if c == 0x27 else chr(c) if 32 <= c < 127 else '\\x%02x' % c
                      for c in t)
        xs.append("$'%s'" % lit)
    print('# ATEXT.DAT: its records\' message numbers (XK; a new number - a new text) and texts (XT; KOI-7, the blank')
    print('# pairs at the end cut as SPEAK cuts them)')
    print('declare -ia XK=(0 %s 0)' % ' '.join(map(str, ks)))
    print('XT=(\'\'')
    for x in xs:
        print(x)
    print(')')
    print('# ---- the end of the data ----')


if __name__ == '__main__':
    if sys.argv[1:] == ['--check']:
        import contextlib, io
        f = io.StringIO()
        with contextlib.redirect_stdout(f):
            main()
        sh = open(os.path.join(HERE, '..', 'advent.sh'), encoding='latin-1').read()
        i = sh.index('# ---- the data:')
        j = sh.index('# ---- the end of the data ----\n') + len('# ---- the end of the data ----\n')
        same = sh[i:j] == f.getvalue()
        print('advent.sh: the data block is %s' % ('the same' if same else 'DIFFERENT'))
        sys.exit(0 if same else 1)
    main()
