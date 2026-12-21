#!/usr/bin/env python3
"""compare.py - the original SST.SAV (sstorig.py, in rt11play's PDP-11) and sst.sh's test mode (SST_TEST=1)
on the same script: their output, byte for byte (the echo of the lines typed in it).

    compare.py [-t TICKS] [-v] LINE...      the lines typed; TICKS the time of day the clock starts at
    compare.py -f FILE [-v]                 the lines of a file (as bot.py and fuzz.py save them)
"""
import argparse, os, subprocess, sys, tempfile
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import sstorig

SH = os.environ.get('SST_SH', os.path.join(HERE, '..', 'sst.sh'))


def keys(lines):
    out = []
    for l in lines:
        out += ['k %d' % c for c in l.encode('latin-1')] + ['k 13']
    return out


def run_orig(script, limit=400_000_000):
    with tempfile.TemporaryDirectory() as d:          # the program's files (FREEZE, THAW): a directory of its own
        os.environ['SST_FILES'] = d
        try:
            m = sstorig.run(script, limit=limit)
        finally:
            del os.environ['SST_FILES']
    return bytes(m.term.out)


def run_sh(script):
    env = dict(os.environ, SST_TEST='1')
    with tempfile.TemporaryDirectory() as d:
        p = subprocess.run(['bash', SH], input=('\n'.join(script) + '\n').encode(), capture_output=True, env=env,
                           timeout=3000, cwd=d)
    if p.stderr:
        sys.stderr.write(p.stderr.decode('latin-1')[-3000:])
    return p.stdout


def first_diff(a, b):
    n = min(len(a), len(b))
    for i in range(n):
        if a[i] != b[i]:
            return i
    return n if len(a) != len(b) else -1


def show(b):
    return b.decode('latin-1').replace('\r', '')


def compare(script, verbose=False, ctx=600):
    a = run_orig(script)
    b = run_sh(script)
    d = first_diff(a, b)
    if d < 0:
        if verbose:
            print(show(a))
        return True
    lo = max(0, d - ctx)
    print('--- DIFF at byte %d (orig %d bytes, sh %d bytes)' % (d, len(a), len(b)))
    print('--- original:')
    print(show(a[lo:d + 300]))
    print('--- sst.sh:')
    print(show(b[lo:d + 300]))
    return False


if __name__ == '__main__':
    ap = argparse.ArgumentParser()
    ap.add_argument('-t', type=int, default=65536 * 7 + 1234)
    ap.add_argument('-v', action='store_true')
    ap.add_argument('-f', help='the lines from this file')
    ap.add_argument('lines', nargs='*')
    o = ap.parse_args()
    lines = open(o.f).read().split('\n') if o.f else o.lines
    if o.f and lines and lines[-1] == '': lines.pop()
    script = ['g %d' % o.t] + keys(lines)
    ok = compare(script, o.v)
    print('SAME' if ok else 'DIFFERENT')
    sys.exit(0 if ok else 1)
