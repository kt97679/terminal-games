#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""compare.py - typist.sh against model.py: the script runs in a pseudo-terminal seen through a terminal emulator
(pyte), the model beside it, a simulated pupil types into both, and the two screens - characters, reverse video,
the cursor, the bells - are compared before every line's RETURN, at every "hit any key" and at the end. The pupil
makes mistakes, types past a line's end, rubs out with DEL and Ctrl-U, ends a line with LF; TIME(0) is given
to both (TYPIST_TIMES). Also: the lessons in typist.sh against the original file, byte for byte.

The runs: each of the 23 lessons; the terminal types HP, Heath, none and others; the questions' errors - not a
number, no such lesson, a line ended by LF or by 80 characters; a speed test of 0 seconds (Division by 0) and one
across midnight; many mistakes.

usage: compare.py [-k] [NAME...]   (needs pyte and orig/ - fetch.sh; -k: keep going after a difference;
                                    NAME: only these runs, e.g. t1 hp)
"""
import os, random, sys, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, '..', '..', 'stalk', 'tools'))
from human import Terminal
import model

SH = os.environ.get('TYPIST_SH', os.path.join(HERE, '..', 'typist.sh'))
ORIG = os.path.join(HERE, 'orig', 'typist')
LESSONS = ['T%d' % i for i in range(1, 17)] + ['N1', 'N2', 'N3', 'S1', 'S2', 'S3', 'S4']
PRINTABLE = [chr(c) for c in range(32, 127)]


class Pupil:
    """Types the drills with mistakes now and then; sometimes more before RETURN, DEL, Ctrl-U, LF."""

    def __init__(self, rng, answers, p_err=0.04, p_extra=0.12, p_lf=0.03):
        self.rng, self.answers = rng, list(answers)
        self.p_err, self.p_extra, self.p_lf = p_err, p_extra, p_lf
        self.queue = []

    def key(self, kind, hint, full):
        rng = self.rng
        if kind == 'key':
            if rng.random() < self.p_err:
                return rng.choice([c for c in PRINTABLE if c != hint] + ['\r'])
            return hint
        if kind == 'wait':
            return rng.choice('x \rq1')
        if not self.queue:  # a new line read
            if not full:
                self.queue = list(self.answers.pop(0))
            else:
                extra = []
                if rng.random() < self.p_extra:
                    extra = [rng.choice(PRINTABLE) for _ in range(rng.randint(1, 2))]
                    if rng.random() < 0.5:
                        extra.append('\x7f')
                    if rng.random() < 0.3:
                        extra.append('\x15')
                    if rng.random() < 0.3:
                        extra.append('\x7f')
                self.queue = extra + ['\n' if rng.random() < self.p_lf else '\r']
        return self.queue.pop(0)


def screens(term, t):
    """The differences between pyte's screen and the model's, as lines of text ('' if none)."""
    out = []
    got = [l.ljust(80)[:80] for l in term.lines()]
    want = t.lines()
    for y in range(24):
        if got[y] != want[y]:
            out.append('line %2d sh    %r' % (y + 1, got[y].rstrip()))
            out.append('        model %r' % want[y].rstrip())
        rg = [term.screen.buffer[y][x].reverse for x in range(80)]
        if rg != t.rv[y] and got[y] == want[y]:
            out.append('line %2d reverse video: sh %s model %s' % (
                y + 1, ''.join('1' if v else '.' for v in rg), ''.join('1' if v else '.' for v in t.rv[y])))
    cur = (term.screen.cursor.y, min(term.screen.cursor.x, 79))
    if cur != (t.r, t.c):
        out.append('cursor: sh %s model %s' % ((cur[0] + 1, cur[1] + 1), (t.r + 1, t.c + 1)))
    bells = term.raw.count(b'\a')
    if bells != t.bells:
        out.append('bells: sh %d model %d' % (bells, t.bells))
    return '\n'.join(out)


def settle_and_compare(term, t, timeout=4.0):
    end = time.time() + timeout
    diff = 'nothing yet'
    while time.time() < end:
        term.pump(0.05)
        if term.quiet_for() > 0.12:
            diff = screens(term, t)
            if not diff:
                return ''
    return diff


def run(name, answers, times, seed, lessons_lines, **pupil):
    """One run: the answers to the two questions, TIME(0)'s values. Returns (ok, message)."""
    rng = random.Random(seed)
    p = Pupil(rng, answers, **pupil)
    env = {'TYPIST_TIMES': ' '.join(str(x) for x in times)}
    term = Terminal(['bash', SH], tag='typist-' + name, env=env)
    gen = model.run(lessons_lines, times)
    req = next(gen)
    prev = None
    pending = ''
    checks = 0
    try:
        while req[0] != 'end':
            kind, hint = req
            if kind == 'wait' or (kind == 'line' and prev != 'line'):
                if pending:
                    term.send(pending)
                    pending = ''
                diff = settle_and_compare(term, model.TTY)
                checks += 1
                if diff:
                    return False, 'at check %d (%s):\n%s' % (checks, kind, diff)
            k = p.key(kind, hint, model.TTY.full)
            pending += k
            prev = kind
            req = gen.send(k)
        if pending:
            term.send(pending)
        status = req[1]
        diff = settle_and_compare(term, model.TTY)
        st = term.wait_exit(8.0)
        term.pump(0.2)
        checks += 1
        if diff:
            return False, 'at the end:\n' + diff
        if term.exit_code() != status:
            return False, 'exit code %r, the model %r' % (term.exit_code(), status)
        if not term.terminal_restored():
            return False, 'the terminal was not restored'
        if term.errors():
            return False, 'shell errors: %r' % term.errors()[:3]
        return True, '%d checks, %d keys, exit %d' % (checks, term.keys_sent, status)
    finally:
        if term.alive:
            term.wait_exit(0.5)
        term.cleanup()


def times_for(rng, n=400, dt=(20, 400)):
    out, t = [], rng.randint(30000, 60000)
    for _ in range(n // 2):
        out += [t, t + rng.randint(*dt)]
        t = out[-1] + rng.randint(1, 30)
    return out


def runs():
    rng = random.Random(83)
    r = []
    for i, les in enumerate(LESSONS):
        r.append((les.lower(), ['2\r', les.lower() + '\r'], times_for(rng), 1000 + i, {}))
    r += [
        ('hp', ['1\r', 's1\r'], times_for(rng), 1, {}),
        ('hp-t5', ['1\r', 't5\r'], times_for(rng), 2, {'p_err': 0.1}),
        ('heath', ['3\r', 't3\r'], times_for(rng), 3, {}),
        ('none', ['\r', 'n2\r'], times_for(rng), 4, {}),
        ('zero', ['0\r', 's2\r'], times_for(rng), 5, {}),
        ('dec-forms', ['+02.0E0\r', 'T16\r'], times_for(rng), 6, {}),
        ('lf-term', ['1\n', 's3\r'], times_for(rng), 7, {}),
        ('rubout', ['9\x7f2\r', 'x\x15s4\r'], times_for(rng), 8, {}),
        ('many-errors', ['2\r', 't2\r'], times_for(rng), 9, {'p_err': 0.5, 'p_extra': 0.4}),
        ('illnum', ['dec\r'], [], 10, {}),
        ('no-lesson', ['2\r', 'x9\r'], [], 11, {}),
        ('blank-lesson', ['2\r', ' t1\r'], [], 12, {}),
        ('lf-lesson', ['2\r', 't1\n'], [], 13, {}),
        ('full-buffer', ['2\r', 't' * 80], [], 14, {}),
        ('div0', ['2\r', 's1\r'], [40000, 40000], 15, {}),
        ('midnight', ['2\r', 's4\r'], [86390, 25] + times_for(rng), 16, {}),
        ('whole-day', ['2\r', 's2\r'], [3, 86399] + times_for(rng), 17, {}),
    ]
    return r


def main():
    args = sys.argv[1:]
    keep = '-k' in args
    names = [a for a in args if a != '-k']
    lines = model.lessons_file(ORIG)
    # the lessons in typist.sh: the original file, byte for byte
    src = open(SH, 'rb').read()
    a = src.index(b"<< 'END_OF_THE_FILE_TYPIST'\n") + len(b"<< 'END_OF_THE_FILE_TYPIST'\n")
    b = src.index(b'\nEND_OF_THE_FILE_TYPIST\n', a) + 1
    same = src[a:b] == open(ORIG, 'rb').read()
    print('%s the lessons in typist.sh and the file TYPIST' % ('ok  ' if same else 'FAIL'))
    bad = 0 if same else 1
    for name, answers, times, seed, pupil in runs():
        if names and name not in names:
            continue
        t0 = time.time()
        ok, msg = run(name, answers, times, seed, lines, **pupil)
        print('%s %-13s %5.1fs %s' % ('ok  ' if ok else 'FAIL', name, time.time() - t0, msg), flush=True)
        if not ok:
            bad += 1
            if not keep:
                break
    print('all the same' if not bad else '%d different' % bad)
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main())
