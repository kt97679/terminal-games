"""routines.py - SST.SAV's segments (the root and its 9 overlays) and the FORTRAN routines in each.

SST.SAV is read from $SST_SAV, or sst/tools/orig/sst.sav (fetch.sh says where it comes from).
    python3 routines.py        lists the routines: name@address(number of formals)
"""
import os, struct
HERE = os.path.dirname(os.path.abspath(__file__))
SAV = os.environ.get('SST_SAV', os.path.join(HERE, 'orig', 'sst.sav'))
R50 = ' ABCDEFGHIJKLMNOPQRSTUVWXYZ$.%0123456789'
r50 = lambda w: R50[w // 1600 % 40] + R50[w // 40 % 40] + R50[w % 40]
d = open(SAV, 'rb').read()
SEGS = [('root', 0, 0, 0o124642)] + [('ov%d' % (i + 1), la, blk, wc) for i, (la, blk, wc) in enumerate(
    [(0o64004,0o65,0o11057),(0o64004,0o110,0o7555),(0o64004,0o130,0o7046),(0o64004,0o147,0o5122),(0o64004,0o162,0o10725),
     (0o106142,0o204,0o5640),(0o106142,0o220,0o7077),(0o106142,0o237,0o7240),(0o106142,0o256,0o5605)])]
def segmem(name):
    mem = bytearray(65536)
    mem[:0o124642] = d[:0o124642]
    for n, la, blk, wc in SEGS[1:]:
        if n == name:
            mem[la:la + 2 * wc] = d[blk * 512: blk * 512 + 2 * wc]
            return mem, la, la + 2 * wc
    return mem, 0o1000, 0o64004
def routines(name):
    mem, lo, hi = segmem(name)
    w = lambda a: mem[a] | mem[a + 1] << 8
    out = []
    for a in range(lo, hi - 4, 2):
        if w(a) == 0o004467 and (a + 4 + w(a + 2)) & 0xffff == 0o45472:
            out.append((a, w(a + 4), r50(w(a + 6)) + r50(w(a + 8)), w(a + 10)))
    return out
if __name__ == '__main__':
    for s in SEGS:
        rs = routines(s[0])
        print(s[0], ' '.join('%s@%o(%d)' % (n.strip(), a, k) for a, c, n, k in rs))
