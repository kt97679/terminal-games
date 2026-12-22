#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""model.py - TYPIST.BAS of 1982 written again in Python from the BASIC source, for compare.py: the program's pages,
VMS's terminal reads, VAX BASIC's SINGLE arithmetic and NUM1$ (in exact fractions), and a VT100 that shows it all.

run(lines, times) is a generator. It yields (kind, hint) whenever the program reads a key - kind 'key' (a character
of a drill or speed line: hint is the one the line has there), 'line' (a character of a line read: hint None) or
'wait' ("hit any key to continue") - and ('end', status) at the end; send() gives it the key. Its screen, a VT100,
is the attribute .tty of the generator's frame: model.TTY after each step.

    python3 model.py --arith     the arithmetic alone: NUM1$ of a few known numbers (the manual's examples)
"""
import re, sys
from fractions import Fraction

TTY = None  # the screen of the run going on


class BasicError(Exception):
    def __init__(self, mnemonic, text, line):
        self.mnemonic, self.text, self.line = mnemonic, text, line


class VT100:
    """The screen: characters, reverse video, the cursor (0-based) and its pending wrap at the margin."""

    def __init__(self):
        self.ch = [[' '] * 80 for _ in range(24)]
        self.rv = [[False] * 80 for _ in range(24)]
        self.r = self.c = 0
        self.wrap = False
        self.bells = 0
        self.full = False  # the program's screen: from its first clear on

    def linefeed(self):
        if self.r < 23:
            self.r += 1
        else:
            self.ch = self.ch[1:] + [[' '] * 80]
            self.rv = self.rv[1:] + [[False] * 80]

    def write(self, s, rev=False):
        for x in s:
            if x == '\r':
                self.c, self.wrap = 0, False
            elif x == '\n':
                self.linefeed()
            elif x == '\b':
                self.c, self.wrap = max(0, self.c - 1), False
            elif x == '\t':
                self.c = min(79, (self.c // 8 + 1) * 8)
            elif x == '\a':
                self.bells += 1
            elif ord(x) < 32 or ord(x) == 127:
                pass
            else:
                if self.wrap:
                    self.c, self.wrap = 0, False
                    self.linefeed()
                self.ch[self.r][self.c], self.rv[self.r][self.c] = x, rev
                if self.c == 79:
                    self.wrap = True
                else:
                    self.c += 1

    def goto(self, r, c):  # 1-based, kept within the screen
        self.r, self.c, self.wrap = min(max(r, 1), 24) - 1, min(max(c, 1), 80) - 1, False

    def erase_below(self, r, c):
        self.full = True
        self.goto(r, c)
        for x in range(self.c, 80):
            self.ch[self.r][x], self.rv[self.r][x] = ' ', False
        for y in range(self.r + 1, 24):
            self.ch[y], self.rv[y] = [' '] * 80, [False] * 80

    def lines(self):
        return [''.join(row) for row in self.ch]


# ---------------------------------------------------------------------- VAX BASIC
def single(x):
    """x rounded to a VAX F_floating: 24 significant bits, halfway away from zero."""
    x = Fraction(x)
    if x == 0:
        return x
    sign, a = (-1 if x < 0 else 1), abs(x)
    e = 0
    while a >= 2 ** 24:
        a, e = a / 2, e + 1
    while a < 2 ** 23:
        a, e = a * 2, e - 1
    m = int(a + Fraction(1, 2))  # floor(a + 1/2): halfway up
    if m == 2 ** 24:
        m, e = 2 ** 23, e + 1
    return sign * m * Fraction(2) ** e


def num1(x):
    """NUM1$: up to 6 significant digits, rounded halfway up, no exponent, no blanks (.5, not 0.5)."""
    x = Fraction(x)
    if x == 0:
        return '0'
    a, k = abs(x), 0
    while a * Fraction(10) ** k >= 10 ** 6:
        k -= 1
    while a * Fraction(10) ** k < 10 ** 5:
        k += 1
    q = int(a * Fraction(10) ** k + Fraction(1, 2))
    if q == 10 ** 6:
        q, k = 10 ** 5, k - 1
    digits = str(q)
    if k <= 0:
        s = digits + '0' * -k
    elif k < 6:
        s = digits[:6 - k] + ('.' + digits[6 - k:]).rstrip('0').rstrip('.')
    else:
        s = '.' + ('0' * (k - 6) + digits).rstrip('0')
    return ('-' if x < 0 else '') + s


def val(s):
    """VAL: spaces and tabs ignored; a string that is not a number: Illegal number."""
    s = s.replace(' ', '').replace('\t', '')
    if s == '':
        return Fraction(0)
    m = re.fullmatch(r'([+-]?)([0-9]*)(?:\.([0-9]*))?(?:E([+-]?[0-9]+))?', s)
    if not m or not (m.group(2) or m.group(3)):
        raise BasicError('ILLNUM', 'Illegal number', 400)
    frac = m.group(3) or ''
    v = Fraction(int((m.group(2) or '') + frac or '0'), 10 ** len(frac)) * Fraction(10) ** int(m.group(4) or 0)
    return -v if m.group(1) == '-' else v


def upper(s):  # edit$ 32: a-z only
    return ''.join(chr(ord(c) - 32) if 'a' <= c <= 'z' else c for c in s)


def edit4(s):  # edit$ 4: no CR, LF, FF, DEL, ESC, NUL
    return ''.join(c for c in s if c not in '\r\n\f\x7f\x1b\x00')


# ---------------------------------------------------------------------- the program
def run(lines, times):
    """lines: the lessons file's lines; times: the values TIME(0) gives, one by one."""
    global TTY
    t = TTY = VT100()
    times = list(times)
    vis = ['', '']  # what rev$ and unrev$ show on a VT100

    def fnpr(s, r, c, flag):
        if flag == 2:
            s = vis[0] + s + vis[1]
        t.goto(r, c)
        t.write(s, flag == 2)

    def read_line():  # VMS: echo, DEL, Ctrl-U, CR or LF ends it, 80 characters end it
        line = ''
        while len(line) < 80:
            k = yield ('line', None)
            if k in ('\r', '\n'):  # (bash's read makes a CR a LF: both are RETURN - on the VAX LF left no CR)
                return line, '\r'
            if k == '\x7f':
                if line:
                    if 32 <= ord(line[-1]) < 127:
                        t.write('\b \b')
                    line = line[:-1]
            elif k == '\x15':
                t.write('\b \b' * sum(32 <= ord(c) < 127 for c in line))
                line = ''
            elif ord(k) < 32 or ord(k) == 127:
                line += k
            else:
                line += k
                t.write(k)
        return line, ''

    def wait_key():
        fnpr('hit any key to continue', 24, 10, 2)
        yield ('wait', None)

    def body():
        t.write('enter teminal type [ HP(1) , DEC(2) , Heath(3) ] ? ')
        line, term = yield from read_line()
        t.write('\r\n')
        v = val(upper(line) if term == '\r' else '')
        if v == 1:
            vis[:] = ['A', '@']
        t.write('  several lessons are available: \r\n        speed drills (s1 - s4) \r\n'
                '        touch typing (t1 - t16)\r\n        calculator keypad (n1 - n3)\r\n \r\n')
        t.write(' enter the desired lesson name ? ')
        line, term = yield from read_line()
        t.write('\r\n')
        lesson = upper(line) if term == '\r' else ''
        pos = None
        for i in range(1500):
            if i >= len(lines):
                raise BasicError('ENDFILDEV', 'End of file on device', 1310)
            if edit4(lines[i]).rstrip(' ') == '*' + lesson + '*':
                pos = i + 1
                break
        lin = [None]
        while pos < len(lines):
            lin.append(edit4(lines[pos]))
            pos += 1
            if lin[-1].startswith('*'):
                break
        tot = len(lin) - 1
        oldtyp = 4
        L = 1
        while L <= tot:
            start = L
            while '\\' not in lin[L] and not lin[L].startswith('*'):
                L += 1
            if lin[L].startswith('*'):
                return
            k = lin[L].index('\\')
            com = lin[L][k + 1:k + 2]
            lin[L] = lin[L][:k]
            text = lin[L]
            typ = oldtyp if com == '' else 'BPITD'.find(com) + 1
            oldtyp = typ
            if typ == 1:  # B
                t.erase_below(1, 1)
                fnpr(text, 2, 30, 0)
                yield from wait_key()
            elif typ == 3:  # I
                t.erase_below(1, 1)
                fnpr(text, 5, 1, 0)
            elif typ == 4:  # T
                t.erase_below(1, 1)
                for n in range(start, L + 1):
                    fnpr(lin[n], n + 2 - start, 1, 0)
                yield from wait_key()
                t.erase_below(1, 1)
            elif typ == 5:  # D
                fnpr(text, 10, 1, 0)
                fnpr('', 11, 1, 0)
                for i, want in enumerate(text, 1):
                    got = yield ('key', want)
                    if got != want:
                        fnpr('X\a', 11, i, 0)
                    else:
                        fnpr('', 11, i + 1, 0)
                yield from read_line()
                t.erase_below(1, 1)
            elif typ == 2:  # P
                for n in range(start, L + 1):
                    fnpr(lin[n], n + 7 - start, 1, 0)
                t0 = times.pop(0)
                chars = errors = 0
                for n in range(start, L + 1):
                    row = n + 7 - start
                    chars += len(lin[n])
                    fnpr('', row, 1, 0)
                    for i, want in enumerate(lin[n], 1):
                        got = yield ('key', want)
                        if got != want:
                            fnpr(want, row, i, 2)
                            errors += 1
                        else:
                            fnpr('', row, i + 1, 0)
                    yield from read_line()
                testtime = single(Fraction(times.pop(0) - t0) / 60)
                words = single(Fraction(chars) / 5)
                if testtime == 0:
                    raise BasicError('DIVBY_ZER', 'Division by 0', 2185)
                speed = single(words / testtime)
                fnpr('typing speed (words per minute) = ' + num1(speed), 20, 40, 2)
                fnpr('with ' + num1(single(Fraction(100 * errors) / chars)) + ' percent errors', 21, 40, 2)
                yield from wait_key()
                t.erase_below(1, 1)
            else:
                raise ValueError('command %r' % com)
            L += 1

    gen = body()
    try:
        req = next(gen)
        while True:
            k = yield req
            req = gen.send(k)
    except StopIteration:
        yield ('end', 0)
    except BasicError as e:  # the run-time library's message; on the program's screen on a new line
        if t.full:
            t.write('\r\n')
        t.write('%%BAS-F-%s, %s\r\n-BAS-I-FROLINMOD, from line %d in module TYPIST\r\n' % (e.mnemonic, e.text, e.line))
        yield ('end', 1)


def lessons_file(path):
    data = open(path, 'rb').read().decode('ascii')
    assert data.endswith('\n')
    return data[:-1].split('\n')


if __name__ == '__main__':
    if sys.argv[1:] == ['--arith']:
        from math import pi
        f = lambda a: single(Fraction(a))
        for x, want in ((f(pi), '3.14159'), (single(f(f(97.5) * f(Fraction('30456.23'))) + f(Fraction('30385.1'))),
                                            '2999870'),
                        (Fraction(1, 2), '.5'), (Fraction(-3, 2), '-1.5'), (Fraction(30), '30'),
                        (Fraction(93843750, 1000000), '93.8438')):
            print('%-10s %-10s %s' % (num1(x), want, 'ok' if num1(x) == want else 'DIFFERENT'))
    else:
        print(__doc__)
