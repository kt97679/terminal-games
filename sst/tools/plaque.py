#!/usr/bin/env python3
"""plaque.py - sst.sh's citation (PLAQUE) against its source and a page it printed.

SST.SAV chains to DK:PLAQUE.SAV, which is not kept with it; sst.sh's PLAQUE is the one of the RSX-11 build on
the DECUS RSX SIG tape of spring 1978 (orig/plaque.ftn: sh fetch.sh). This takes the text out of that source -
its Hollerith constants, read as the compilers read the file's lines - and checks that sst.sh prints the same:

  - the picture, line by line, and the other lines of the page (PROUT's constants, CRAM's);
  - a whole page: orig/plaque.dat is one a later build of the routine printed (a VMS one, 1992: the same
    constants, the words in lower case) - sst.sh's PLAQUE given its name, date and numbers prints it again,
    letter for letter but the case, up to where the printer met the 0 byte that ends each constant.

    python3 plaque.py
"""
import os, re, subprocess, sys, tempfile
HERE = os.path.dirname(os.path.abspath(__file__))
SH = os.environ.get('SST_SH', os.path.join(HERE, '..', 'sst.sh'))
ORIG = os.path.join(HERE, 'orig')


def statements(text):
    """the statements of fixed-form FORTRAN: (label, text). A C in column 1 is a comment; a tab in columns 1-6
    takes the line on to column 7 (a digit 1-9 after it: a continuation); otherwise columns 1-5 are the label,
    column 6 marks a continuation, 7-72 are the statement. A line shorter than 72 columns is not padded: the
    source's constants continued from such a line count only the characters there."""
    out = []
    for raw in text.replace('\r', '').split('\n'):
        if not raw or raw[0] in 'Cc*':
            continue
        if '\t' in raw[:6]:
            i = raw.index('\t')
            label, rest = raw[:i].strip(), raw[i + 1:]
            cont = rest[:1] in tuple('123456789')
            body = (rest[1:] if cont else rest)[:66]
        else:
            label, cont, body = raw[:5].strip(), len(raw) > 5 and raw[5] not in ' 0', raw[6:72]
        if cont:
            out[-1][1] += body
        else:
            out.append([label, body])
    return out


def calls(text):
    """the CALLs: (routine, [Hollerith constants], the rest of the arguments without blanks)"""
    out = []
    for label, s in statements(text):
        m = re.match(r'\s*(?:IF\s*\(.*?\)\s*)?CALL\s*(\w+)\s*\(', s)
        if not m:
            continue
        holl, rest, i = [], '', m.end()
        while i < len(s):
            h = re.match(r'\s*(\d+)H', s[i:])
            if h and rest.rstrip()[-1:] in (',', ''):
                n = int(h.group(1))
                j = i + h.end()
                holl.append(s[j:j + n])
                i = j + n
                continue
            rest += s[i]
            i += 1
        out.append((m.group(1), holl, rest.replace(' ', '').rstrip(')')))
    return out


def main():
    src = open(os.path.join(ORIG, 'plaque.ftn'), 'rb').read().decode('latin-1')
    sh = open(SH).read()
    bad = 0
    cs = calls(src)
    prouts = [(h[0][:int(r.split(',')[-1])]) for c, h, r in cs if c == 'PROUT' and h]
    m = re.search(r'\nPLQ_PIC=\(\n(.*?)\n\)\n', sh, re.S)
    pic = [l[1:-1] for l in m.group(1).split('\n')]
    if pic != prouts[:16]:
        bad += 1
        print('the picture differs from PROUT\'s first 16 lines')
    body = sh[sh.index('\nplaque() {'):sh.index('\n}', sh.index('\nplaque_page() {'))]
    texts = prouts[16:] + [h[0] for c, h, r in cs if c in ('CRAM', 'CRAMDMP', 'PROMPT') and h and h[0].strip()]
    for t in texts:
        # sh writes a constant whole, or as '%nsTEXT' (n blanks before it) or 'TEXT' after its blanks
        t2 = t.strip(' ')
        n = len(t) - len(t.lstrip(' '))
        if "'%s'" % t not in body and "'%%%ds%s" % (n, t.lstrip(' ')) not in body and t2 not in body:
            bad += 1
            print('not in sst.sh: %r' % t)
    print('PLAQUE.FTN: the picture (16 lines) %s; %d other constants, %d not found in sst.sh' %
          ('the same' if pic == prouts[:16] else 'DIFFERENT', len(texts), bad - (pic != prouts[:16])))

    # the page of plaque.dat, again: the name, the date and the numbers it shows
    dat = open(os.path.join(ORIG, 'plaque.dat'), 'rb').read().decode('latin-1')
    page = [r.split('\r')[0].lstrip('\x0c').split('\x00')[0].upper() for r in dat[dat.index('\x0c'):].split('\n')]
    name = page[next(i for i, l in enumerate(page) if 'BESTOWS TO YOU' in l) + 2].strip()
    date = re.search(r'THIS DAY OF (\S+)', '\n'.join(page)).group(1)
    score = int(re.search(r'YOUR SCORE:\s+(-?\d+)', '\n'.join(page)).group(1))
    skill = 5 if any('EMERITUS LEVEL' in l for l in page) else 4
    # 3.28 as a REAL a little over it: SST's CRAMF cuts the digits (3.27999997 would show 3.27), that PLAQUE's
    # rounded them
    perdate = 0x4151eb86
    n = 65 - len(name) // 2
    drv = sh[:sh.rindex('\nmain "$@"')] + '\nTEST=1 plaque_page %s %d %s %d %d %d\n' % (
        "'%s'" % name, n, date, score, perdate, skill)
    with tempfile.NamedTemporaryFile('w', suffix='.sh') as f:
        f.write(drv); f.flush()
        p = subprocess.run(['bash', f.name], capture_output=True, text=True)
    mine = p.stdout.split('\n')
    if mine[-1] == '': mine.pop()
    if p.stderr: print(p.stderr)
    diff = [i for i in range(max(len(page), len(mine))) if page[i:i + 1] != mine[i:i + 1]]
    for i in diff[:5]:
        print('line %d: plaque.dat %r' % (i + 1, page[i:i + 1]))
        print('line %d: sst.sh     %r' % (i + 1, mine[i:i + 1]))
    bad += bool(diff)
    print('plaque.dat\'s page (%d lines, %s, %s): %s' % (len(page), name, date,
                                                          'the same' if not diff else '%d lines differ' % len(diff)))
    return bad


if __name__ == '__main__':
    sys.exit(1 if main() else 0)
