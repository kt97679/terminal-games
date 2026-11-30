#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""A few set-up situations the random games rarely reach, each played in the
original and in the model with fixed keys and compared after every turn."""
import sys
import lockstep as L
import stalkref as M

R5 = M.R5


def run(name, setup, keys, want):
    orig = L.Original('42')
    orig.run_to({0o6622})
    orig.m.mem[R5 + 0o44] = 7
    orig.run_to({0o6650})
    model = M.Game(orig.w(M.SEEDHI), orig.w(M.SEEDLO))
    model.patch = lambda mem: setup(mem, 0)
    gen = model.run()
    state = next(gen)
    orig.run_to({0o12254})
    setup(orig.m.mem, R5)
    orig.st.out.clear()
    orig.run_to({0o20544})
    for t, k in enumerate(keys):
        orig.st.out.clear(); model.out.clear()
        ks = [ord(c) for c in k]
        state = gen.send(ks[0])
        for x in ks[1:]:
            state = gen.send(x)
        orig.st.keys += ks
        orig.run_to({0o20544})
        same_mem = all(orig.m.mem[R5 + o] == model.mem[o] for o in range(M.SIZE) if not M.TITLE <= o < M.TITLE + 0o40)
        if orig.st.out != model.out or not same_mem or orig.st.keys:
            print('%s: differs after key %r' % (name, k))
            return False
    shown = [k for k in model.seen if k in want]
    print('%s: the same in both; %s' % (name, ', '.join(shown) or 'expected message missing!'))
    return bool(shown)


def b(mem, base, o, v): mem[base + o] = v & 0xff
def w(mem, base, o, v): b(mem, base, o, v); b(mem, base, o + 1, v >> 8)


def shop(bank):
    def setup(mem, base):
        mem[base + M.Game.mo(0, 2, 2)] = ord('A')
        w(mem, base, M.BANK, bank)
    return setup


def stolen(mem, base):
    for r in range(1, 17):
        for c in range(1, 33):
            if mem[base + M.Game.mo(8, r, c)] == ord(','):
                mem[base + M.Game.mo(8, r, c)] = ord('.')
    b(mem, base, M.BP + 4, ord('&'))
    w(mem, base, M.BPATTR + 8, 6)


ok = all([run('buy with an empty bank', shop(0), ['A'], ['ПОДАЮ ТОЛЬКО ПО ПЯТНИЦАМ!']),
          run('buy with money', shop(100), ['A?', '6', 'A'], ['П О Л У Ч И Т Е !', 'ПОДОЙДИ БЛИЖЕ К АВТОМАТУ!']),
          run('the golden ball is gone', stolen, ['R', 'R'], ['ЗОЛОТОЙ ШАР УКРАДЕН!'])])
sys.exit(0 if ok else 1)
