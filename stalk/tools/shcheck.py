#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""Plays stalk.sh (in a pseudo-terminal) and the reference model stalkref.py
(checked against the original) side by side with the same seed and keys.
After every turn it compares the whole game state (stalk.sh dumps it) and
the screen: the model's output goes through the 15IE-00-013 translation of
the emulator, stalk.sh's straight into a terminal emulator.

usage: shcheck.py [--turns N] [--seed S] [--number X] [--rich] [--level N] [--home] [--dive N] [--quiet]
                  [--difficulty original|fair|easy] [--original-screen] [--english]
  --difficulty       stalk.sh -d, and the model's rules for it
  --original-screen  stalk.sh -o: then the screens are compared too (the model draws the
                     original's screen, slips with the @ included); without it only the state
  --english          stalk.sh -e. The state is compared as ever; with --original-screen the screen is
                     the model's with codes 140-176 shown as ASCII (the 15IE-00-013's Latin set) and
                     the header and the labels in English: rows 0-16 must be the same (when the
                     messages have not scrolled the map away), the messages must take the same rows
                     (none wraps where the original's did not), and no Cyrillic may show
"""
import json, os, random, re, sys, tempfile, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import pyte
import rt11play as R
import stalkref as M
from human import Terminal

STALK = os.environ.get('STALK_SH', os.path.join(HERE, '..', 'stalk.sh'))   # the game beside this folder
R5 = M.R5
WORDS = dict(GAME=M.GAME, WEIGHT=M.WEIGHT, LEVEL=M.LEVEL, NR=M.NR, NC=M.NC, ROW=M.ROW, COL=M.COL, I=M.I, J=M.J,
             T22=M.T22, T24=M.T24, FATIGUE=M.FATIGUE, HARM=M.HARM, BATT=M.BATT, OLDROW=M.OLDROW, OLDCOL=M.OLDCOL,
             DRUNK=M.DRUNK, SEEDHI=M.SEEDHI, SEEDLO=M.SEEDLO, RATING=M.RATING, ENERGY=M.ENERGY, WEAPON=M.WEAPON,
             ARMOUR=M.ARMOUR, BANK=M.BANK)
BYTES = dict(BALL=M.BALL, LANTERN=M.LANTERN, FIGHT=M.FIGHT, FIELD=M.FIELD, TMP52=M.TMP52, KEY=M.KEY, UNDER=M.UNDER,
             OLDUNDER=M.OLDUNDER, DIRTY=M.DIRTY)


class Wild(Exception):
    pass


def watch_wild():
    """stalk.sh does not imitate the original outside its map: stop where the model goes there"""
    mo = M.Game.mo
    def map_(self, l, r, c):
        o = mo(l, r, c)
        if not 0o70 <= o < 0o11070:
            self.outside = 'reads level %d row %d col %d' % (l, r, c)
        return self.mem[o]
    def setmap(self, l, r, c, v):
        o = mo(l, r, c)
        if not 0o70 <= o < 0o11070:
            self.outside = 'writes level %d row %d col %d' % (l, r, c)
            return
        self.mem[o] = v & 0xff
    M.Game.map, M.Game.setmap = map_, setmap


def model_state(g):
    s = {}
    for k, o in WORDS.items():
        s[k] = g.w(o) & 0xffff
    for k, o in BYTES.items():
        s[k] = g.b(o)
    s['PI'] = (g.w(M.PCELL) - R5 - 0o70) & 0xffff
    s['NI'] = (g.w(M.NCELL) - R5 - 0o70) & 0xffff
    for i in range(1, 7):
        s['BP%d' % i] = g.b(M.BP + i)
        s['BPA%d' % i] = g.w(M.BPATTR + 2 * i) & 0xffff
    for i in range(1, 5):
        s['CH%d' % i] = g.b(M.CH + i)
        s['CHA%d' % i] = g.w(M.CHATTR + 2 * i) & 0xffff
        s['CHR%d' % i] = g.w(M.CHROW + 2 * i) & 0xffff
        s['CHC%d' % i] = g.w(M.CHCOL + 2 * i) & 0xffff
    s['MAP'] = [g.mem[0o70 + k] for k in range(4608)]
    s['ATTR'] = [g.w(0o11074 + 2 * k) & 0xffff for k in range(4608)]
    return s


def sh_state(line):
    f = line.split(' ')
    s = {'kind': f[0], 'turn': int(f[1])}
    i = 2
    while i < len(f):
        k, v = f[i].split('=', 1)
        if k in ('MAP', 'ATTR'):
            vals = [int(v)]
            i += 1
            while i < len(f) and '=' not in f[i]:
                vals.append(int(f[i]))
                i += 1
            s[k] = [x & 0xffff for x in vals]
            continue
        s[k] = int(v) & 0xffff
        i += 1
    return s


def differences(a, b):
    out = []
    for k in a:
        if k in ('kind', 'turn'):
            continue
        if k in ('MAP', 'ATTR'):
            if len(b.get(k, [])) != 4608:
                out.append('%s has %d cells' % (k, len(b.get(k, []))))
                continue
            for n, (x, y) in enumerate(zip(a[k], b[k])):
                if x != y:
                    out.append('%s level %d row %d col %d: model %d stalk.sh %d' % (k, n >> 9, (n >> 5 & 15) + 1, (n & 31) + 1, x, y))
        elif a[k] != b.get(k):
            out.append('%s: model %d stalk.sh %s' % (k, a[k], b.get(k)))
    return out


class ModelScreen:
    def __init__(self, latin=False):
        self.screen = pyte.Screen(80, 24)
        self.stream = pyte.Stream(self.screen)
        self.t = object.__new__(R.Terminal)
        self.t.esc, self.t.so, self.t.latin, self.t.row = 0, False, latin, 0

    def feed(self, out):
        s = ''.join(self.t.translate(b) for b in out).replace('\n', '\r\n')
        self.last = s
        self.stream.feed(s)

    def lines(self):
        return [l.rstrip() for l in self.screen.display]


CYR = re.compile('[\u0400-\u04ff]')
# --english: what the English screen has where the model's has the original's Russian, as (row, column, text)
EN_SCREEN = ((0, 8, 'DUNGEON    '), (1, 65, 'RATING   '), (2, 65, 'ENERGY   '), (3, 65, 'WEAPON   '),
             (4, 65, 'DEFENCE  '), (5, 65, 'IN BANK  '), (7, 65, 'HAZARD   '), (9, 66, 'BACKPACK:'))
HEADER = ''.join(chr(b & 0x7f) for b in 'ПОДЗЕМЕЛЬЕ'.encode('koi8-r'))   # as the Latin set shows it


def english_differences(model_lines, sh_lines):
    """--english: what differs between the model's screen and stalk.sh -e's, as text; and whether rows 0-16 were
    compared (not when the messages scrolled the map away)"""
    out = ['  row %2d shows Cyrillic: %r' % (n, l) for n, l in enumerate(sh_lines) if CYR.search(l)]
    shape = lambda ls: ''.join('x' if l else '.' for l in ls[17:])
    if shape(model_lines) != shape(sh_lines):
        out.append('  the messages take rows %s in the model, %s in stalk.sh (17-23, x: used)'
                   % (shape(model_lines), shape(sh_lines)))
    compared = model_lines[0][8:18] == HEADER
    if compared:
        exp = [list(l.ljust(80)) for l in model_lines]
        for r, c, t in EN_SCREEN:
            exp[r][c:c + len(t)] = t
        for n in range(17):
            e = ''.join(exp[n]).rstrip()
            if e != sh_lines[n]:
                out.append('  row %2d model    %r\n         stalk.sh %r' % (n, e, sh_lines[n]))
    return out, compared


def patch_spec(rng, rich, level, home):
    p = {}
    if level is not None:
        p['LEVEL'] = level
    if rich:
        for i, ch in enumerate('/?&,:$', 1):
            p['BP%d' % i] = ord(ch)
            p['BPA%d' % i] = rng.randrange(0, 0o20000)
        p['ENERGY'] = 50
        p['BANK'] = rng.randrange(-40, 200)
    if home:
        p.update(BALL=1, LEVEL=0, ROW=rng.randrange(2, 6), COL=rng.randrange(2, 6))
    return p


def apply_patch(g, p):
    def apply(mem):
        for k, v in p.items():
            if k.startswith('BPA'):
                g.setw(M.BPATTR + 2 * int(k[3:]), v)
            elif k.startswith('BP'):
                g.setb(M.BP + int(k[2:]), v)
            elif k in ('BALL', 'LANTERN'):
                g.setb(BYTES[k], v)
            else:
                g.setw(WORDS[k], v)
    g.patch = apply


def main():
    args = sys.argv[1:]
    turns, seed, number, quiet, dive, level, rich, home = 300, 1, None, False, 120, None, False, False
    difficulty, original_screen, english = 'original', False, False
    while args:
        a = args.pop(0)
        if a == '--turns': turns = int(args.pop(0))
        elif a == '--seed': seed = int(args.pop(0))
        elif a == '--number': number = args.pop(0)
        elif a == '--quiet': quiet = True
        elif a == '--dive': dive = int(args.pop(0))
        elif a == '--level': level = int(args.pop(0))
        elif a == '--rich': rich = True
        elif a == '--home': home = True
        elif a == '--difficulty': difficulty = args.pop(0)
        elif a == '--original-screen': original_screen = True
        elif a == '--english': english = True
    rng = random.Random(seed)
    if number is None:
        number = str(rng.randrange(-500, 3000))
    count = rng.randrange(0, 2501)
    spec = patch_spec(rng, rich, level, home)
    watch_wild()
    dumpf = tempfile.mktemp(prefix='stalkdump-')
    env = {'STALK_COUNT': str(count), 'STALK_DUMP': dumpf,
           'STALK_PATCH': ' '.join('%s=%d' % kv for kv in spec.items())}
    opts = ['-d', difficulty] + ['-o'] * original_screen + ['-e'] * english
    term = Terminal(['bash', STALK] + opts, tag='shcheck%d' % seed, env=env)
    def wait_for(pred, limit=20.0, what='?'):
        t0 = time.time()
        while not pred():
            if time.time() - t0 > limit:
                raise TimeoutError('waiting for ' + what)
            term.pump(0.01)
    def dumps():
        try:
            return open(dumpf).read().split('\n')[:-1]
        except FileNotFoundError:
            return []
    try:
        wait_for(lambda: ('THINK OF A NUMBER' if english else 'ЗАГАДАЙТЕ') in '\n'.join(term.lines()), what='the title')
        term.send('x')
        time.sleep(0.05)
        term.send(number + '\r')
        t_start = time.time()
        hi = int(number) & 0xffff
        model = M.Game(hi, count, difficulty)
        model.outside = None
        apply_patch(model, spec)
        mscreen = ModelScreen(latin=english)
        english_rows = english_skipped = 0
        gen = model.run()
        state = next(gen)
        mscreen.feed(model.out)
        model.out.clear()
        wait_for(lambda: len(dumps()) >= 1, what='the first turn')
        gen_time = time.time() - t_start
        target, visited, level_since, last_level, moves = None, set(), 0, 0, '12346789'
        turn_times = []
        cover = dict.fromkeys(('energy above 50', 'early rest warnings', 'hidden jelly in the light', 'lantern at the edge'), 0)
        boss = False
        last_keys, raw_mark, last_warn = [], 0, 0
        for turn in range(turns + 1):
            d = dumps()
            sh = sh_state(d[-1])
            if model.outside:
                print('turn %d: the model %s, outside the map, where stalk.sh does not follow the original: stopping' % (turn, model.outside))
                return 2
            diff = differences(model_state(model), sh) if state != 'end' else []
            if diff:
                print('turn %d: state differs (%d):' % (turn, len(diff)))
                for x in diff[:12]:
                    print('   ' + x)
                if os.environ.get('SHCHECK_DEBUG'):
                    print('keys', last_keys)
                    print('model output:', repr(mscreen.last))
                    print('stalk.sh output:', repr(bytes(term.raw[raw_mark:]).decode('utf-8', 'replace')))
                return 1
            term.pump(0.05)
            for _ in range(40):
                if (english_differences(mscreen.lines(), [l.rstrip() for l in term.lines()])[0] == [] if english
                        else mscreen.lines() == [l.rstrip() for l in term.lines()]):
                    break
                term.pump(0.02)
            if state == 'end':      # stalk.sh has exited: its last new line scrolled the screen
                wait_for(lambda: not term.alive, 5, 'the end')
                if mscreen.lines()[1:] == [l.rstrip() for l in term.lines()][:-1]:
                    mscreen.stream.feed('\x1b[24;1H\r\n')
            if original_screen and english and not boss:
                sh_lines = [l.rstrip() for l in term.lines()]
                if state == 'end':      # the last new line scrolled stalk.sh's screen: Cyrillic is all to look for
                    diff, compared = ['  row %2d shows Cyrillic: %r' % (n, l) for n, l in enumerate(sh_lines)
                                      if CYR.search(l)], False
                else:
                    diff, compared = english_differences(mscreen.lines(), sh_lines)
                english_rows += compared
                english_skipped += not compared
                if diff:
                    print('turn %d: the English screen differs' % turn)
                    print('\n'.join(diff))
                    if os.environ.get('SHCHECK_DEBUG'):
                        print('keys', last_keys)
                    return 1
            elif original_screen and not boss and mscreen.lines() != [l.rstrip() for l in term.lines()]:
                print('turn %d: the screen differs' % turn)
                for n, (x, y) in enumerate(zip(mscreen.lines(), term.lines())):
                    if x != y.rstrip():
                        print('  row %2d model    %r\n         stalk.sh %r' % (n, x, y.rstrip()))
                if os.environ.get('SHCHECK_DEBUG'):
                    print('keys', last_keys)
                    print('model output:', repr(mscreen.last))
                    print('stalk.sh output:', repr(bytes(term.raw[raw_mark:]).decode('utf-8', 'replace')))
                return 1
            if state == 'end':
                wait_for(lambda: not term.alive, 5, 'the end')
                print('game over after %d turns, score %d; dungeon in %.1fs, a turn in %.0f ms on average'
                      % (turn, model.final_score, gen_time, 1000 * sum(turn_times) / max(1, len(turn_times))))
                print('met:', ', '.join('%s %d' % kv for kv in cover.items()))
                if english and original_screen:
                    print('English screen: rows 0-16 compared on %d turns, not on %d (the messages had scrolled the map away, or the game had ended)'
                          % (english_rows, english_skipped))
                    print('texts met:', ' | '.join(sorted(t.strip() for t in model.seen)))
                return 0
            if turn == turns:
                break
            # the test player
            here = chr(model.pcell())
            L, r0, c0 = model.w(M.LEVEL), model.w(M.ROW), model.w(M.COL)
            if rng.random() < 0.7:
                if not target or (r0, c0) == target or rng.random() < 0.03:
                    want = [(abs(r - r0) + abs(c - c0) + rng.random() * 6, (r, c))
                            for r in range(2, 16) for c in range(2, 32)
                            if chr(model.map(L, r, c)) not in '.!-#' and (r, c) != (r0, c0)
                            and (chr(model.map(L, r, c)) == '%' or (r, c) not in visited)]
                    if model.b(M.BALL) and L == 0:
                        want = [(0, (2, 2))]
                    elif turn - level_since > dive or model.b(M.BALL):
                        want = [x for x in want if chr(model.map(L, *x[1])) == '%'] or want
                    target = min(want)[1] if want else None
                if here in '1AB' and rng.random() < 0.5:
                    k = 'A'
                elif here == '%' and (turn - level_since > dive or rng.random() < 0.3):
                    k = '.' if model.b(M.BALL) else rng.choice('5555.')
                    level_since = turn
                elif here not in '.!-#%' and (r0, c0) not in visited and rng.random() < 0.6:
                    k = 'T'
                    visited.add((r0, c0))
                elif target:
                    dr = (target[0] > r0) - (target[0] < r0)
                    dc = (target[1] > c0) - (target[1] < c0)
                    if rng.random() < 0.2:
                        dr, dc = rng.choice((-1, 0, 1)), rng.choice((-1, 0, 1))
                    k = {(1, -1): '1', (1, 0): '2', (1, 1): '3', (0, -1): '4', (0, 1): '6',
                         (-1, -1): '7', (-1, 0): '8', (-1, 1): '9', (0, 0): '0'}[(dr, dc)]
                else:
                    k = rng.choice(moves)
            else:
                k = rng.choice('QDZSETPLOWFJRIVAKYH/X0' + 'U' * (rng.random() < 0.15) + ':C' + 'MPEBLF' * 2 + '5.')
            if model.w(M.LEVEL) != last_level:
                last_level, level_since, visited = model.w(M.LEVEL), turn, set()
            keys = [k]
            state = gen.send(ord(k))
            while state == 'key':
                if k == 'D':
                    x = chr(rng.choice([model.b(M.BP + i) for i in range(1, 7)] + [ord('=')]))
                elif k == 'A':
                    x = rng.choice('()[]<>?&,$+:;=*/\\')
                elif k == 'K':
                    x = rng.choice('123456789.0Q')
                elif k == 'X':
                    x = rng.choice('N' * 18 + 'DY')
                elif k == 'U':
                    x = rng.choice('NY')
                elif k == 'N':
                    x = rng.choice('PPQ')
                elif k == 'H':
                    x = ' '
                else:
                    x = rng.choice('NY')
                keys.append(x)
                state = gen.send(ord(x))
            boss = k == 'N'
            # what the difficulty changes, as met in this game
            L, r0, c0, rad = model.w(M.LEVEL), model.w(M.ROW), model.w(M.COL), model.lantern_radius
            cover['energy above 50'] += model.w(M.ENERGY) > 50
            w = model.seen.get('ОТДОХНУТЬ-БЫ', 0)
            cover['early rest warnings'] += w > last_warn and model.w(M.FATIGUE) <= 200 and model.w(M.FATIGUE) != 50
            last_warn = w
            if model.b(M.LANTERN):
                cover['lantern at the edge'] += not (rad < r0 < 17 - rad and rad < c0 < 33 - rad)
                cover['hidden jelly in the light'] += any(
                    model.map(L, r, c) == ord('^') and model.w(model.ao(L, r, c)) & 6 != 4
                    for r in range(max(1, r0 - rad), min(16, r0 + rad) + 1) for c in range(max(1, c0 - rad), min(32, c0 + rad) + 1))
            mscreen.feed(model.out)
            model.out.clear()
            n = len(dumps())
            last_keys = keys
            raw_mark = len(term.raw)
            t0 = time.time()
            for x in keys:
                c = ord(x)
                if c >= 96:
                    os.write(term.fd, ' ЮАБЦДЕФГХИЙКЛМНОПЯРСТУЖВЬЫЗШЭЩЧЪ'[c - 95].encode())
                else:
                    term.send(x)
                term.pump(0.005)
            if state == 'end':
                wait_for(lambda: 'end' in (dumps()[-1].split(' ')[0] if dumps() else ''), 20, 'the score')
            else:
                wait_for(lambda: len(dumps()) > n, 20, 'turn %d of stalk.sh' % (turn + 1))
                turn_times.append(time.time() - t0)
            if not quiet and turn % 50 == 0:
                print('turn %d ok (level %d, energy %d)' % (turn, model.w(M.LEVEL), model.w(M.ENERGY)))
        print('%d turns the same; dungeon in %.1fs, a turn in %.0f ms on average'
              % (turns, gen_time, 1000 * sum(turn_times) / max(1, len(turn_times))))
        if english and original_screen:
            print('English screen: rows 0-16 compared on %d turns, not on %d (the messages had scrolled the map away, or the game had ended)'
                  % (english_rows, english_skipped))
            print('texts met:', ' | '.join(sorted(t.strip() for t in model.seen)))
        print('met:', ', '.join('%s %d' % kv for kv in cover.items()))
        return 0
    finally:
        term.send('\x03')
        term.wait_exit(3)
        term.cleanup()
        try:
            os.unlink(dumpf)
        except FileNotFoundError:
            pass


if __name__ == '__main__':
    sys.exit(main())
