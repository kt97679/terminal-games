#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""encheck.py - stalk.sh -e, read from the script: every Russian text it prints has its English, and the English fits
where the Russian stood. The game itself in English is shcheck.py --english's; this is what can be checked without
playing.

usage: encheck.py [--list]
  --list  print every Russian text and its English, side by side (a review)

Checked, for every string literal of stalk.sh with Cyrillic in it that the game prints (not the comments, the
Russian keyboard layout or the English table itself):
  - the English table EN has it;
  - its English is ASCII: no Cyrillic, nothing but printable characters, TAB, CR, LF and ESC (and the title's
    blocks, code 177, which the 15IE-00-013 showed as █ and ASCII has no glyph for);
  - it has as many lines as the Russian, each starting with the same TABs and CRs (the layout);
  - every line fits the screen (79 columns, TABs counted to the next multiple of 8), and is at most 10 characters
    longer than the Russian, 8 where more text follows on the same line (shcheck.py --english finds any line that
    then wraps where the original's did not);
  - no English is in the table for nothing (a key no literal has);
  - every row of ENGLISH.md's tables that quotes a Russian text and its English quotes them as the table has them.
Exit 0 when all hold, 1 with a list of what does not."""
import os, re, subprocess, sys
HERE = os.path.dirname(os.path.abspath(__file__))
STALK = os.environ.get('STALK_SH', os.path.join(HERE, '..', 'stalk.sh'))   # the game beside this folder
CYR = re.compile('[Ѐ-ӿ]')
LITERAL = re.compile(r"\$'((?:[^'\\]|\\.)*)'|'([^']*)'")
ESCAPES = {'r': '\r', 'n': '\n', 't': '\t', 'e': '\x1b', "'": "'", '\\': '\\', '"': '"'}


def ansi_c(s):
    return re.sub(r'\\(.)', lambda m: ESCAPES.get(m.group(1), '\\' + m.group(1)), s)


def table():
    """EN as bash reads it: the block from 'declare -A EN=(' to its ')' line, run alone"""
    src = open(STALK).read()
    m = re.search(r'^declare -A EN=\($.*?^\)$', src, re.M | re.S)
    if not m:
        return None, (0, 0)
    first = src[:m.start()].count('\n') + 1
    out = subprocess.run(['bash', '-c', m.group(0) + '\nfor k in "${!EN[@]}"; do printf "%s\\0%s\\0" "$k" "${EN[$k]}"; done'],
                         capture_output=True, check=True).stdout.decode('utf-8')
    parts = out.split('\0')[:-1]
    return dict(zip(parts[0::2], parts[1::2])), (first, first + m.group(0).count('\n'))


def literals(skip):
    """(line number, text, followed by more text on its line) of every printed Russian literal"""
    found = []
    for n, line in enumerate(open(STALK).read().split('\n'), 1):
        if skip[0] <= n <= skip[1] or line.lstrip().startswith('#') or not CYR.search(line):
            continue
        if re.match(r"\s*local ru=", line) or "[ёЁ]" in line or line.startswith('for c in ') or 'KOI=(' in line:
            continue                                   # the Russian keyboard layout, the KOI-7 letters
        code = re.sub(r'\s+#[^\'"]*$', '', line)
        if re.match(r'\s*echo "', code):               # usage: English that names a Russian message
            continue
        for m in LITERAL.finditer(code):
            text = ansi_c(m.group(1)) if m.group(1) is not None else m.group(2)
            if not CYR.search(text):
                continue
            rest = code[m.end():]
            if re.match(r'\s*(msg|junk) ', code) or 'msg ' in code[:m.start()]:
                chained = not re.match(r'\s*1\b', rest) and not text.endswith('\n')
                if code.lstrip().startswith('junk '):
                    chained = re.match(r'\s*junk \d+ 0 ', code) is not None
            else:
                chained = False
            found.append((n, text, chained))
    return found


def width(line):
    col = 0
    for ch in line:
        if ch == '\t':
            col = col // 8 * 8 + 8
        elif ch == '\x1b':
            continue
        elif ch >= ' ':
            col += 1
    return col


def lead(line):
    return re.match(r'[\t\r]*', line).group(0)


def main():
    en, span = table()
    bad = []
    if en is None:
        print('encheck: stalk.sh has no English table (declare -A EN=( ... ))')
        return 1
    lits = literals(span)
    used = set()
    for n, ru, chained in lits:
        used.add(ru)
        if ru not in en:
            bad.append('line %d: no English for %r' % (n, ru))
            continue
        e = en[ru]
        if CYR.search(e) or re.search(r'[^\t\r\n\x1b\x20-\x7e█]', e):
            bad.append('line %d: not plain ASCII: %r' % (n, e))
        rl, el = ru.split('\n'), e.split('\n')
        if len(rl) != len(el):
            bad.append('line %d: %d lines, the Russian has %d: %r' % (n, len(el), len(rl), e))
            continue
        for i, (a, b) in enumerate(zip(rl, el)):
            if lead(a) != lead(b):
                bad.append('line %d: line %d starts with %r, the Russian with %r' % (n, i + 1, lead(b), lead(a)))
            room = 8 if chained and i == len(rl) - 1 else 10
            if width(b) > 79 or width(b) > width(a) + room:
                bad.append('line %d: %r is %d columns, the Russian %d (at most +%d, and 79)'
                           % (n, b, width(b), width(a), room))
    for k in sorted(set(en) - used):
        bad.append('the table has an English nothing prints: %r' % k)
    doc = os.path.join(os.path.dirname(STALK), 'ENGLISH.md')
    if os.path.exists(doc):
        pairs = {(k.strip('\t\r\n '), v.strip('\t\r\n ')) for k, v in en.items() if '\n' not in k}
        words = {(a.strip(), b.strip()) for k, v in en.items() if '\n' in k
                 for a, b in zip(k.split('\n'), v.split('\n'))}      # the labels: a word of a longer text
        for n, row in enumerate(open(doc).read().split('\n'), 1):
            m = re.match(r'\| `([^`]*)` \| `([^`]*)` \|', row)
            if m and CYR.search(m.group(1)):
                ru, e = m.group(1).strip(), m.group(2).strip()
                if (ru, e) not in pairs and (ru, e) not in words and not any(
                        k.strip().startswith(ru) and v.strip().startswith(e) for k, v in pairs):
                    bad.append('ENGLISH.md line %d: %r / %r is not as the table has it' % (n, ru, e))
    if '--list' in sys.argv:
        for n, ru, chained in lits:
            print('%5d  %-60r %r' % (n, ru, en.get(ru)))
    for b in bad:
        print('encheck: ' + b)
    print('encheck: %d texts, %d English, %d problems' % (len(lits), len(en), len(bad)))
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main())
