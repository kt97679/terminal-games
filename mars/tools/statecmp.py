#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""statecmp.py SCRIPT.json - plays a script on the original and on mars.sh (MARS_DUMP=1) and finds the first
cycle where their state differs (random numbers used, saucers, bombs' supply, the launcher...)."""
import json, os, subprocess, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import marsorig as O, compare as C

def s16(v):
    return v - 0x10000 if v & 0x8000 else v

def orig_states(script):
    st = []
    class M(O.Machine):
        def step(self):
            if self.r[7] == O.FRAME_PC:
                w = self.rw
                slots = w(0o34444)
                l = 'tp=%d tocome=%d onscr=%d bcap=%d btmr=%d pcol=%d pdir=%d pper=%d pcnt=%d' % (
                    w(0o10620) - 0o10642, w(0o34756), s16(w(0o34760)), s16(w(0o35614)), s16(w(0o35612)), w(0o2326),
                    s16(w(0o10272)), w(0o2336), s16(w(0o2334)))
                l += ' auto=%d stun=%d rockets=%d reload=%d people=%d class=%d kpar=%d omode=%d wmode=%d mode=%d' % (
                    s16(w(0o10276)), s16(w(0o37556)), w(0o41272), s16(w(0o41276)), w(0o37600), w(0o42710), w(0o10274),
                    w(0o44106), w(0o10300), w(0o6670))
                for i in range(slots):
                    a = 0o34662 + 10 * i
                    l += ' s%d=%d,%d,%d,%d,%d' % (i, s16(w(a)), s16(w(a + 2)), s16(w(a + 4)), s16(w(a + 6)), s16(w(a + 8)))
                st.append(l)
            super().step()
    m = M(list(script), b'', None)
    try:
        m.run()
    except (O.Stop, O.R.Halt):
        pass
    return st

def bash_states(script):
    env = dict(os.environ, MARS_TEST='1', MARS_SCRIPT=C.script_words(script), MARS_DUMP='1', LC_ALL='C.UTF-8',
               MARS_FILE='/tmp/statecmp.dat')
    if os.path.exists('/tmp/statecmp.dat'):
        os.unlink('/tmp/statecmp.dat')
    p = subprocess.run(['bash', C.SH, '-o'], env=env, capture_output=True)
    return [l for l in p.stderr.decode().splitlines() if l.startswith('tp=')]

if __name__ == '__main__':
    script = [tuple(x) for x in json.load(open(sys.argv[1]))]
    a, b = orig_states(script), bash_states(script)
    print('cycles: original %d, bash %d' % (len(a), len(b)))
    for i, (x, y) in enumerate(zip(a, b)):
        if x != y:
            print('first difference at cycle start %d' % i)
            for j in range(max(0, i - 2), i + 1):
                print('orig', a[j]); print('bash', b[j])
            fa, fb = x.split(), y.split()
            print('fields:', [(p, q) for p, q in zip(fa, fb) if p != q])
            break
    else:
        print('the same')
