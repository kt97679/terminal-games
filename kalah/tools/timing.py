#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""timing.py - how long a game of the computer against itself takes, in real time: the original in
rt11play.py (a DVK's 500000 instructions a second, a 4800 baud line) and kalah.sh, side by side.
The time is from the answer of who goes first to the questions of the next game; the time of every
move from its "ХОДИТ :" to the next one.

usage: timing.py [DEPTH_A [DEPTH_B]]      (3 3 by default; needs pyte)
"""
import os, sys, time, threading
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'stalk', 'tools'))
from human import Terminal

SAV = os.path.join(HERE, 'KALAH.SAV')
SH = os.path.join(HERE, '..', 'kalah.sh')


def play(cmd, tag, da, db, res):
    t = Terminal(cmd, tag=tag)
    answers = ['M\r', da + '\r', 'M\r', db + '\r', 'A\r']
    t.pump(2)
    for a in answers:
        t.send(a)
        t.pump(0.5)
    start = time.time()
    moves, last = [], None
    while time.time() - start < 3600:
        t.pump(0.05)
        screen = t.lines()
        row = screen[1] if len(screen) > 1 else ''
        if 'ЗА A?' in ''.join(screen[:3]) and time.time() - start > 5:
            break
        if row != last:
            last = row
            moves.append(time.time())
    res[tag] = (time.time() - start, len(moves))
    t.send('\x03'); t.pump(0.3); t.send('\x03')
    t.cleanup()


def main():
    da, db = (sys.argv[1:] + ['3', '3'])[:2] if len(sys.argv) > 1 else ('3', '3')
    if len(sys.argv) == 2:
        db = da
    res = {}
    th = [threading.Thread(target=play, args=(['python3', os.path.join(HERE, '..', '..', 'stalk', 'tools', 'rt11play.py'),
                                               SAV], 'original', da, db, res)),
          threading.Thread(target=play, args=(['bash', SH, '-o'], 'kalah.sh', da, db, res))]
    for x in th:
        x.start()
    for x in th:
        x.join()
    for k, (secs, n) in res.items():
        print('%-9s %6.1f s for the game (%d changes of the move line)' % (k, secs, n))


if __name__ == '__main__':
    main()
