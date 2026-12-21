"""raw.py - the threaded code as words, with the names of the runtime's ops.

    python3 raw.py SEG ADDR N
"""
import sys
sys.argv, args = sys.argv[:1], sys.argv[1:]
import routines as R, decomp as DC
seg, a, n = args[0], int(args[1], 8), int(args[2])
mem, lo, hi = R.segmem(seg)
w = lambda a: mem[a] | mem[a + 1] << 8
out = []
for i in range(n):
    x = w(a + 2 * i)
    out.append('%06o%s' % (x, ('(' + DC.OPS[x][1] + ')') if x in DC.OPS else ''))
print(' '.join(out))
