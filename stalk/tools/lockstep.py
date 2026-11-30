#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""Plays the original STALK (in the emulator) and the reference model side by
side with the same keys, and after every turn compares the game's memory and
everything it sent to the terminal.

usage: lockstep.py [--turns N] [--seed S] [--number X] [--quiet]
"""
import json, random, sys, time
import os
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import rt11play as R
import stalkref as M

R5 = M.R5
NAMES = {v: k for k, v in vars(M).items() if k.isupper() and isinstance(v, int) and v < M.SIZE}


class Stub:
    fout = 1

    def __init__(self):
        self.keys, self.out = [], bytearray()
        self.sched = [(0.2, b'7'), (0.4, None)]
        self.t = time.time()
        self.number = b'42\r\n'

    def poll(self):
        while self.sched and time.time() - self.t > self.sched[0][0]:
            k = self.sched.pop(0)[1]
            self.keys += list(k if k is not None else self.number)

    def ready(self):
        self.poll()
        return bool(self.keys)

    def getkey(self):
        self.poll()
        return self.keys.pop(0) if self.keys else None

    def getline_char(self):
        return self.getkey()

    def put(self, b):
        self.out.append(b & 0x7f)

    def busy(self):
        return -1

    def flush(self, force=False):
        pass


def where(off):
    for base, name, size in ((M.BP, 'backpack', 7), (M.BPATTR, 'backpack attr', 14), (M.CH, 'chaser', 5),
                             (M.CHATTR, 'chaser attr', 10), (M.CHROW, 'chaser row', 10), (M.CHCOL, 'chaser col', 10)):
        if base <= off < base + size:
            return '%s+%d' % (name, off - base)
    if 0o70 <= off < 0o11070:
        x = off - 0o27
        return 'map L%d r%d c%d' % (x >> 9, x >> 5 & 15, x & 31)
    if 0o11074 <= off < 0o33074:
        x = (off - 0o10772) >> 1
        return 'attr L%d r%d c%d' % (x >> 9, x >> 5 & 15, x & 31)
    for o in (off, off - 1):
        if o in NAMES:
            return NAMES[o] + ('' if o == off else '+1')
    return 'g%o' % off


class Original:
    def __init__(self, number):
        self.st = Stub()
        self.st.number = number.encode() + b'\r\n'
        self.m = R.Machine(open(os.path.join(HERE, 'STALK.SAV'), 'rb').read(), self.st, 0)
        self.n = 0
        self.ended = False

    def run_to(self, pcs, limit=20_000_000):
        m = self.m
        for k in range(limit):
            if m.r[7] in pcs and k:
                return m.r[7]
            try:
                m.step()
            except R.Halt:
                self.ended = True
                return None
            self.n += 1
            if self.n % 2000 == 0:
                m.interrupts()
            if m.r[7] == 0o1174 and not self.st.keys and m.rw(0o44) & 0o100 == 0:
                return 'waits'      # it wants a key nobody gave
        raise RuntimeError('original runs away')

    def w(self, off):
        a = R5 + off
        return self.m.mem[a] | self.m.mem[a + 1] << 8


def report(keys, cells, model):
    def ch(c):
        return chr(c) if c < 0x60 else bytes([c | 0x80]).decode('koi8-r')
    print('levels seen up to %d; commands: %s' % (model.w(M.LEVEL), ' '.join('%s%d' % kv for kv in sorted(keys.items()))))
    print('next to: ' + ''.join(ch(c) for c in sorted(cells) if c not in (0o56,)))
    print('messages: ' + json.dumps(model.seen, ensure_ascii=False))


def main():
    args = sys.argv[1:]
    turns, seed, number, quiet, dive = 300, 1, '42', False, 120
    start_level, rich, home = None, False, False
    while args:
        a = args.pop(0)
        if a == '--turns': turns = int(args.pop(0))
        elif a == '--seed': seed = int(args.pop(0))
        elif a == '--number': number = args.pop(0)
        elif a == '--quiet': quiet = True
        elif a == '--dive': dive = int(args.pop(0))
        elif a == '--level': start_level = int(args.pop(0))
        elif a == '--rich': rich = True
        elif a == '--home': home = True
    rng = random.Random(seed)
    orig = Original(number)
    orig.run_to({0o6622})              # the key that ends the count: make the count repeatable
    count = rng.randrange(0, 2501)
    orig.m.mem[R5 + 0o44], orig.m.mem[R5 + 0o45] = count & 0xff, count >> 8
    orig.run_to({0o6650})
    if orig.m.r[7] != 0o6650:
        sys.exit('the original did not start')
    model = M.Game(orig.w(M.SEEDHI), orig.w(M.SEEDLO))
    orig.st.out.clear()
    pv = [rng.randrange(0, 0o20000) for _ in range(6)] + [rng.randrange(2, 6), rng.randrange(2, 6), rng.randrange(-40, 200)]

    def patch(mem, base=0):
        def setb(o, v): mem[base + o] = v & 0xff
        def setw(o, v): setb(o, v); setb(o + 1, v >> 8)
        if start_level is not None:
            setw(M.LEVEL, start_level)
        if rich:
            for i, ch in enumerate('/?&,:$', 1):
                setb(M.BP + i, ord(ch))
                setw(M.BPATTR + 2 * i, pv[i - 1])
            setw(M.ENERGY, 50)
            setw(M.BANK, pv[8])
        if home:
            setb(M.BALL, 1)
            setw(M.LEVEL, 0)
            setw(M.ROW, pv[6])
            setw(M.COL, pv[7])
    model.patch = patch
    gen = model.run()
    state = next(gen)
    orig.run_to({0o12254})
    patch(orig.m.mem, R5)
    orig.run_to({0o20544})
    moves = '12346789'
    target, visited, level_since, last_level = None, set(), 0, 0
    cov_keys, cov_cells = {}, {}
    for turn in range(turns + 1):
        # compare
        bad = []
        mem = orig.m.mem
        for off in range(0, M.SIZE):
            if M.TITLE <= off < M.TITLE + 0o40:
                continue
            if mem[R5 + off] != model.mem[off]:
                bad.append(off)
        if model.wild:
            print('turn %d: the original %s (outside its arrays): stopping here' % (turn, model.wild))
            report(cov_keys, cov_cells, model)
            return 2
        if orig.st.out != model.out:
            o, mo = bytes(orig.st.out), bytes(model.out)
            i = next((k for k in range(min(len(o), len(mo))) if o[k] != mo[k]), min(len(o), len(mo)))
            print('turn %d: output differs at byte %d:\n  original %r\n  model    %r' % (turn, i, o[max(0, i - 40):i + 40], mo[max(0, i - 40):i + 40]))
            return 1
        if bad:
            print('turn %d: memory differs at %d places:' % (turn, len(bad)))
            for off in bad[:12]:
                print('   %-24s original %03o model %03o' % (where(off), mem[R5 + off], model.mem[off]))
            return 1
        if state == 'end' or orig.ended:
            if state == 'end' and orig.ended:
                print('both ended after %d turns, score %d' % (turn, model.final_score))
                report(cov_keys, cov_cells, model)
                return 0
            print('turn %d: only one ended (model %s, original %s)' % (turn, state, orig.ended))
            return 1
        if turn == turns:
            break
        orig.st.out.clear()
        model.out.clear()
        # choose a command: walk with some purpose, take things, use them
        here = chr(model.pcell())
        L, r0, c0 = model.w(M.LEVEL), model.w(M.ROW), model.w(M.COL)
        if rng.random() < 0.7:
            if not target or (r0, c0) == target or rng.random() < 0.03:
                # the nearest thing on this level (the test player cheats: it knows the map)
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
            k = rng.choice('QDZSETPLOWFJRIVAKYH/X0' + 'NU' * (rng.random() < 0.15) + ':C' + 'MPEBLF' * 2 + '5.')
        if model.w(M.LEVEL) != last_level:
            last_level, level_since, visited = model.w(M.LEVEL), turn, set()
        cov_keys[k] = cov_keys.get(k, 0) + 1
        for di in (-1, 0, 1):
            for dj in (-1, 0, 1):
                ch = model.map(model.w(M.LEVEL), model.w(M.ROW) + di, model.w(M.COL) + dj)
                cov_cells[ch] = cov_cells.get(ch, 0) + 1
        keys = [ord(k)]
        state = gen.send(ord(k))
        while state == 'key':
            if k == 'D':
                x = rng.choice([model.b(M.BP + i) for i in range(1, 7)] + [ord('=')])
            elif k == 'A':
                x = ord(rng.choice('()[]<>?&,$+:;=*/\\'))
            elif k == 'K':
                x = ord(rng.choice('123456789.0Q'))
            elif k == 'X':
                x = ord(rng.choice('N' * 18 + 'DY'))
            elif k == 'U':
                x = ord(rng.choice('NY'))
            elif k == 'N':
                x = ord(rng.choice('PPQ'))
            elif k == 'H':
                x = ord(' ')
            else:
                x = ord(rng.choice('NY'))   # "А ДАЛЬШЕ ПОЙДЕТЕ?"
            keys.append(x)
            state = gen.send(x)
        orig.st.keys += keys
        r = orig.run_to({0o20544})
        if r == 'waits':
            print('turn %d: the original waits for more keys than the model read (%r)' % (turn, bytes(keys)))
            return 1
        if orig.st.keys:
            print('turn %d: the original left keys unread: %r' % (turn, bytes(orig.st.keys)))
            return 1
        if not quiet and turn % 50 == 0:
            print('turn %d ok (level %d, energy %d, rating %d)' % (turn, model.w(M.LEVEL), model.w(M.ENERGY), model.w(M.RATING)))
    print('%d turns identical' % turns)
    report(cov_keys, cov_cells, model)
    return 0


if __name__ == '__main__':
    sys.exit(main())
