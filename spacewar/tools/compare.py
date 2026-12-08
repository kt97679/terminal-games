#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""compare.py - spacewar.sh against the original: the paper tape run in pdp1.py, both on the same script, frame by
frame: every point put on the display (its place and intensity, in order) and the core the game keeps (the object
table, the variables, the random number, the heavens' counters and pointers).

A script (as spacewar.sh's SPACEWAR_TEST takes it): "s n" the sense switches, "t n" the test word (octal),
"f n w" n frames with the control boxes' word w (octal), "c" continue after a halt. Made up here: --seed N plays
two pilots who press their buttons at random (holding them for a while, as people do); --script FILE plays a file;
--needle L, --wedge L: spacewar.sh's computer pilot flies that ship (not in the original: its buttons, as it pressed
them frame by frame, are then given to the tape).

    sh spacewar/tools/fetch.sh
    python3 spacewar/tools/compare.py --seed 1 --frames 2000 [--switches 15] [--testword 300]
"""
import argparse
import os
import random
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from pdp1 import PDP1, Halt, load_tape  # noqa: E402

ML0 = 0o1444
TABLE = (0o3476, 0o3772)            # mtb ... nh4+1
VARS = (0o3223, 0o3276)
MORE = (0o31, 0o1441, 0o1442, 0o1443, 0o1214, 0o1272, 0o1350, 0o1426)   # ran, bcc, bkc, fpr, the four flo


def dump(m):
    words = m.m[TABLE[0]:TABLE[1]] + m.m[VARS[0]:VARS[1]] + [m.m[a] for a in MORE]
    return 'S ' + ' '.join('%o' % w for w in words)


def run_original(script):
    m = PDP1()
    m.read_in(load_tape(os.path.join(HERE, 'spacewar3.1_24-sep-62.bin')))
    m.run(until=lambda m: m.pc < 0o7000, limit=10 ** 6)        # the loader: then jmp 4
    out, started, f = [], False, 0
    times = []
    cw = [0]
    m.controls = lambda m: cw[0]
    lines = iter(script)

    def go(until):
        while True:
            try:
                m.run(until=until)
                return True
            except Halt as e:
                if not m.halted:
                    raise
                out.append('H %o %o' % (m.ac, m.io))
                for line in lines:
                    if line == 'c':
                        break
                else:
                    return False
                m.halted = False

    for line in lines:
        p = line.split()
        if not p:
            continue
        if p[0] == 's':
            m.ss = int(p[1], 8)
        elif p[0] == 't':
            m.tw = int(p[1], 8)
        elif p[0] == 'f':
            if not started:
                started = True
                if not go(lambda m: m.pc == ML0):
                    return out
            cw[0] = int(p[2], 8)
            for _ in range(int(p[1])):
                m.points = []
                t0 = m.t
                m.step()
                if not go(lambda m: m.pc == ML0):
                    return out
                times.append(m.t - t0)
                out.append('F %d' % f)
                f += 1
                out.append('P' + ''.join(' %d %d %d' % (x, y, i) for x, y, i, t in m.points))
                out.append(dump(m))
    run_original.times = times
    return out


def run_bash(script, test='1'):
    env = dict(os.environ, SPACEWAR_TEST=test)
    r = subprocess.run(['bash', os.path.join(HERE, '..', 'spacewar.sh')], input='\n'.join(script) + '\n',
                       capture_output=True, text=True, env=env)
    if r.stderr:
        sys.stderr.write(r.stderr[:2000])
    return r.stdout.splitlines()


def made_up(seed, frames, switches, testword):
    """Two pilots: each holds a turn, the thrust, the fire button for a while, now and then hyperspace."""
    R = random.Random(seed)
    script = ['s %o' % switches, 't %o' % testword]
    held = [[0, 0], [0, 0]]        # per pilot: (bits, frames left)
    f = 0
    while f < frames:
        n = R.randint(1, 12)
        for p in (0, 1):
            if held[p][1] <= 0:
                b = 0
                if R.random() < 0.5:
                    b |= R.choice((8, 4))                 # a turn
                if R.random() < 0.3:
                    b |= 2                                # thrust
                if R.random() < 0.35:
                    b |= 1                                # fire
                if R.random() < 0.02:
                    b |= 12                               # hyperspace
                held[p] = [b, R.randint(1, 40)]
        w = held[0][0] << 14 | held[1][0]
        n = min(n, held[0][1], held[1][1], frames - f)
        script.append('f %d %o' % (n, w))
        held[0][1] -= n
        held[1][1] -= n
        f += n
        if R.random() < 0.01:
            script.append('c')
    script.append('c')
    return script


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--seed', type=int, default=1)
    ap.add_argument('--frames', type=int, default=500)
    ap.add_argument('--switches', default='', help='the sense switches on, as digits 1-6')
    ap.add_argument('--testword', default='0', help='the test word, octal')
    ap.add_argument('--script', help='a script file instead of the made-up pilots')
    ap.add_argument('--needle', type=int, default=0, help='spacewar.sh\'s computer pilot flies the Needle at '
                    'this level (its buttons, frame by frame, then go to the tape)')
    ap.add_argument('--wedge', type=int, default=0, help='and the Wedge')
    ap.add_argument('--show', type=int, default=3, help='how many differences to show')
    ap.add_argument('--time', action='store_true', help='and the frame times: spacewar.sh\'s model of the '
                    'PDP-1\'s time against the emulated tape\'s')
    a = ap.parse_args()
    ss = 0
    for c in a.switches:
        ss |= 1 << (6 - int(c))
    if a.script:
        script = [l.strip() for l in open(a.script) if l.strip()]
    else:
        script = made_up(a.seed, a.frames, ss, int(a.testword, 8))
    if a.needle or a.wedge:                   # the pilots fly in spacewar.sh; the tape gets their buttons
        script = script[:2] + ['n %d' % a.needle, 'w %d' % a.wedge, 'r %d' % a.seed] + script[2:]
        port = run_bash(script, '2' if a.time else '1')
        tape = script[:2]                     # its frames as it flew them, a continue at each halt
        for line in port:
            if line.startswith('C '):
                tape.append('f 1 ' + line.split()[1])
            elif line.startswith('H '):
                tape.append('c')
        port = [l for l in port if not l.startswith('C ')]
        orig = run_original(tape)
    else:
        orig = run_original(script)
        port = run_bash(script, '2' if a.time else '1')
    if a.time:
        model = [int(l.split()[1]) for l in port if l.startswith('T ')]
        port = [l for l in port if not l.startswith('T ')]
        real = run_original.times
        err = [abs(x - y) for x, y in zip(model, real)]
        if err:
            print('frame times: the original %.1f ms on the average (%.1f-%.1f), the model off by %.2f ms on the '
                  'average, %.1f at most; in total %.2f%%' % (sum(real) / len(real) / 1000, min(real) / 1000,
                  max(real) / 1000, sum(err) / len(err) / 1000, max(err) / 1000,
                  100.0 * (sum(model) - sum(real)) / sum(real)))
    bad = 0
    for i in range(max(len(orig), len(port))):
        o = orig[i] if i < len(orig) else '<none>'
        b = port[i] if i < len(port) else '<none>'
        if o != b:
            bad += 1
            if bad <= a.show:
                frame = next((l for l in reversed(orig[:i + 1]) if l.startswith('F ')), '?')
                print('line %d (%s) differs:' % (i, frame))
                if o.startswith('S ') and b.startswith('S '):
                    ow, bw = o.split()[1:], b.split()[1:]
                    d = [(k, x, y) for k, (x, y) in enumerate(zip(ow, bw)) if x != y]
                    print('  state words differ at', ' '.join('%d:%s/%s' % t for t in d[:12]),
                          '(lengths %d/%d)' % (len(ow), len(bw)))
                else:
                    print('  original: %s' % o[:400])
                    print('  bash:     %s' % b[:400])
    seen = {'torpedo': 0, 'explosion': 0, 'hyperspace': 0, 'breakout': 0, 'new game': 0, 'halt': 0}
    for k, l in enumerate(orig):
        if l.startswith('S '):
            table = [int(w, 8) for w in l.split()[1:25]]
            seen['torpedo'] += 0o2136 in table
            seen['explosion'] += 0o402052 in table
            seen['hyperspace'] += 0o402170 in table
            seen['breakout'] += 0o2246 in table
        elif l == 'P':
            seen['new game'] += 1
        elif l.startswith('H '):
            seen['halt'] += 1
    print('frames with:', ', '.join('%s %d' % kv for kv in seen.items()))
    frames = sum(1 for l in orig if l.startswith('F '))
    pts = sum(len(l.split()) // 3 for l in orig if l.startswith('P'))
    print('compare: %d frames, %d points, %d lines differ (original %d lines, bash %d)' %
          (frames, pts, bad, len(orig), len(port)))
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main())
