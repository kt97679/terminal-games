#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""bot.py - a captain for almy.sh: plays whole tournament games through almy.sh -T game, as a player would type
them, and fails a game in which bash complains or the game stops answering. It reads its short-range scans and
star charts; fights what is in the quadrant (shields up, phasers, torpedoes), docks when it is low, flies to the
nearest known Klingons, explores with long-range scans, and now and then does the rest: planets (orbit, sensors,
transport, mine, crystals, shuttle), probes, rest, the death ray, the computer, freeze, call. At the end it
counts the endings, wins among them.

usage: bot.py [-v] [FIRST [COUNT]]     (tournament games FIRST.. ; -v: the transcripts)
"""
import os
import random
import re
import select
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
SH = os.path.abspath(os.environ.get('SST_SH', os.path.join(HERE, '..', '..', 'almy.sh')))
VERBOSE = '-v' in sys.argv
ARGS = [int(a) for a in sys.argv[1:] if a.isdigit()]
FIRST = ARGS[0] if ARGS else 1
COUNT = ARGS[1] if len(ARGS) > 1 else 12


class Game:
    def __init__(self, seed):
        self.p = subprocess.Popen(['bash', SH, '-T', 'game'], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                  stderr=subprocess.PIPE, cwd=os.path.join(HERE, '..', '..'))
        self.out = ''
        self.err = ''
        self.seed = seed

    def read(self, quiet=0.08, limit=60.0):
        """the output until it stops for a while, or the game ends"""
        end, last = time.time() + limit, time.time()
        chunk = ''
        while time.time() < end:
            r, _, _ = select.select([self.p.stdout, self.p.stderr], [], [], 0.02)
            if self.p.stderr in r:
                self.err += os.read(self.p.stderr.fileno(), 65536).decode('latin-1')
            if self.p.stdout in r:
                data = os.read(self.p.stdout.fileno(), 65536).decode('latin-1')
                if not data:
                    break
                chunk += data
                last = time.time()
            elif self.p.poll() is not None:
                break
            elif chunk and time.time() - last > quiet:
                break
        self.out += chunk
        return chunk

    def send(self, s):
        if VERBOSE:
            sys.stdout.write(s if s == ' ' else s + '\n')
        try:
            self.p.stdin.write((s if s == ' ' else s + '\n').encode())
            self.p.stdin.flush()
        except BrokenPipeError:
            pass


def chart(text):
    """the star chart: {(qx, qy): value} of the known quadrants"""
    known = {}
    for m in re.finditer(r'^([1-8]) -((?:\s+(?:\.\.\.|\.1\.|\d+)){8})\s+-', text, re.M):
        for j, v in enumerate(m.group(2).split(), 1):
            if v not in ('...', '.1.'):
                known[(int(m.group(1)), j)] = int(v)
    return known


def scan(text):
    """the short-range scan: the quadrant's rows, and the status beside it"""
    rows = re.findall(r'^\s*(\d+)  ((?:. ){10})(.*)$', text, re.M)
    if len(rows) < 10:
        return None
    grid = {(int(n), j + 1): row[2 * j] for n, row, _ in rows[-10:] for j in range(10)}
    st = '\n'.join(r[2] for r in rows[-10:])
    num = lambda pat, d=0: float(re.search(pat, st).group(1)) if re.search(pat, st) else d
    pos = re.search(r'Position\s+(\d) - (\d), (\d+) - (\d+)', st)
    return {'grid': grid, 'energy': num(r'Energy\s+([\d.-]+)'), 'torps': int(num(r'Torpedoes\s+(\d+)')),
            'up': 'Shields       UP' in st, 'docked': 'DOCKED' in st,
            'pos': tuple(map(int, pos.groups())) if pos else None, 'left': int(num(r'Klingons Left (\d+)'))}


def play(seed, length, skill):
    g = Game(seed)
    rnd = random.Random(seed)
    g.read()
    g.send('tournament %d' % seed)
    g.read()
    g.send('%s %s' % (length, skill))
    g.read()
    g.send('pw%d' % seed)
    text = g.read()
    bases = [tuple(map(int, b)) for b in re.findall(r'(\d) - (\d)', text.split('starbase')[1].split('\n')[0])] \
        if 'starbase' in text else []
    known, turns, ended, pending = {}, 0, False, []
    while turns < 900 and not ended:
        tail = g.out[-400:]
        if g.p.poll() is not None:
            break
        if re.search(r'\[(HIT SPACE BAR TO CONTINUE|CONTINUE\?|ANNOUNCEMENT ARRIVING\.\.\.|IMPORTANT ANNOUNCEMENT'
                     r' ARRIVING -- HIT SPACE BAR TO CONTINUE)\]\s*$', tail):
            g.send(' ')
            g.read()
            continue
        if tail.rstrip().endswith(('Do you want to play again?', 'Do you want your score recorded?')):
            g.send('n')
            g.read()
            ended = True
            break
        if tail.rstrip().endswith('File or device name for your plaque:'):
            g.send('/tmp/sst-bot-plaque.txt')
            g.read()
            continue
        if tail.rstrip().endswith('(up to 30 characters):'):
            g.send('Bot the Captain')
            g.read()
            continue
        if not tail.endswith('COMMAND> '):
            # some question: yes, or a number
            g.send('y' if re.search(r'\?\s*"?\s*$|"Y" or "N":\s*$|\? \s*$', tail) else '1')
            g.read()
            continue
        turns += 1
        if pending:
            g.send(pending.pop(0))
            g.read()
            continue
        g.send('srscan')
        s = scan(g.read())
        g.send('chart')
        known.update(chart(g.read()))
        if not s or not s['pos']:
            continue
        qx, qy, sx, sy = s['pos']
        enemies = [(i, j, c) for (i, j), c in s['grid'].items() if c in 'KCSR']
        roll = rnd.random()
        if enemies:
            if not s['up'] and not s['docked'] and s['energy'] > 600:
                cmd = 'shields up'
            elif s['torps'] > 0 and roll < 0.5:
                i, j, _ = min(enemies, key=lambda e: abs(e[0] - sx) + abs(e[1] - sy))
                cmd = 'photons %d %d %d' % (min(3, s['torps']), i, j)
            elif s['energy'] > 400:
                cmd = 'phasers %d' % int(min(s['energy'] - 300, 300 * len(enemies) + rnd.randint(0, 400)))
            elif roll < 0.97:
                cmd = rnd.choice(['call', 'dock', 'move automatic %d %d' % (rnd.randint(1, 10), rnd.randint(1, 10)), 'rest 1'])
            else:
                cmd = 'deathray'
        elif 100 <= known.get((qx, qy), 0) < 1000 and '-' in s['grid'].values():
            # the Klingons are here, but the short-range sensors are out: shoot blind, or rest and repair
            cmd = rnd.choice(['phasers 600', 'rest 2', 'rest 1', 'damages'])
        else:
            near = lambda q: max(abs(q[0] - qx), abs(q[1] - qy))
            targets = [q for q, v in known.items() if 100 <= v < 1000 and q != (qx, qy)]
            if s['energy'] < 1500 or s['torps'] < 3:
                if bases and not s['docked']:
                    b = min(bases, key=near)
                    if b == (qx, qy):
                        bx = [(i, j) for (i, j), c in s['grid'].items() if c == 'B']
                        if bx:
                            i, j = bx[0]
                            spots = [(i + a, j + c) for a in (-1, 0, 1) for c in (-1, 0, 1)
                                     if 1 <= i + a <= 10 and 1 <= j + c <= 10 and s['grid'].get((i + a, j + c)) == '.']
                            cmd = 'move automatic %d %d' % rnd.choice(spots) if spots and (abs(i - sx) > 1 or abs(j - sy) > 1) else 'dock'
                        else:
                            cmd = 'call'
                    else:
                        cmd = 'move automatic %d %d 5 5' % b
                else:
                    cmd = rnd.choice(['rest 2', 'move automatic %d %d 5 5' % (rnd.randint(1, 8), rnd.randint(1, 8))])
            elif roll < 0.08:
                cmd = rnd.choice(['orbit', 'sensors', 'transport', 'mine', 'crystals', 'shuttle', 'planets'])
                if 'P' in s['grid'].values() and roll < 0.06:
                    (i, j), = [(i, j) for (i, j), c in s['grid'].items() if c == 'P'][:1]
                    pending = ['orbit', 'sensors', 'transport', 'mine', 'transport', 'crystals']
                    cmd = 'move automatic %d %d' % (max(1, i - 1) if i > 1 else i + 1, j)
            elif roll < 0.12:
                cmd = rnd.choice(['probe armed automatic %d %d' % (rnd.randint(1, 8), rnd.randint(1, 8)), 'probe automatic %d %d' % (qx, qy),
                                  'computer %d %d 5 5' % (rnd.randint(1, 8), rnd.randint(1, 8)), 'report', 'damages',
                                  'request ti', 'status', 'lrscan', 'warp %d' % rnd.randint(3, 8), 'rest 0.5',
                                  'impulse automatic %d %d' % (rnd.randint(1, 10), rnd.randint(1, 10)), 'freeze botsave'])
            elif targets:
                t = min(targets, key=near)
                cmd = 'move automatic %d %d %d %d' % (t[0], t[1], rnd.randint(2, 9), rnd.randint(2, 9))
                if s['up']:
                    pending = [cmd]
                    cmd = 'shields down'
            else:
                g.send('lrscan')
                g.read()
                cmd = 'move automatic %d %d 5 5' % (min(8, max(1, qx + rnd.choice([-1, 1]))), min(8, max(1, qy + rnd.choice([-1, 1]))))
        g.send(cmd)
        g.read()
    if not ended:
        g.p.kill()
    g.read(limit=2)
    end = re.search(r'It is stardate [\d.]+ \.\n\n(.*)', g.out)
    try:
        os.remove(os.path.join(HERE, '..', '..', 'botsave.trk'))
    except OSError:
        pass
    return g, (end.group(1) if end else ('(quit after %d turns)' % turns)), ended


def main():
    lengths = ['short', 'medium', 'long']
    skills = ['novice', 'fair', 'good', 'expert', 'emeritus']
    bad, wins, endings = 0, 0, {}
    for seed in range(FIRST, FIRST + COUNT):
        length, skill = lengths[seed % 3], skills[seed % 5]
        g, end, ended = play(seed, length, skill)
        won = 'You have smashed the Klingon invasion fleet' in g.out
        wins += won
        endings[end[:60]] = endings.get(end[:60], 0) + 1
        ok = not g.err.strip() and (ended or end.startswith('(quit after'))
        bad += not ok
        print('%s game %3d %-6s %-8s %-60s %s' % ('ok  ' if ok else 'FAIL', seed, length, skill, end[:60],
                                                  g.err.strip()[:200]), flush=True)
        if VERBOSE:
            print(g.out)
    print('%d games: %d ended well, %d won; endings: %s' % (COUNT, COUNT - bad, wins, endings))
    sys.exit(1 if bad else 0)


if __name__ == '__main__':
    main()
