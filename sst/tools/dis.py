"""dis.py - PDP-11 disassembly of SST.SAV's native code (the runtime, the MACRO routines), with stalk's
disassembler.

    python3 dis.py [SEG] ADDR N      N instructions from ADDR (octal); SEG root (the default) or ov1 .. ov9
"""
import os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, '..', '..', 'stalk', 'tools', 'disasm'))
import pdp11dis as P
import routines as R


def lines(seg, a, n):
    mem, lo, hi = R.segmem(seg)
    img = P.Image(bytes(mem))
    out = []
    for _ in range(n):
        txt, ln, tg, ft = P.decode(img, a)
        raw = ' '.join('%06o' % img.w(a + i) for i in range(0, ln, 2))
        out.append('%06o %-22s %s' % (a, raw, txt))
        a += ln
    return out


if __name__ == '__main__':
    args = sys.argv[1:]
    seg = args.pop(0) if args and not args[0][0].isdigit() else 'root'
    print('\n'.join(lines(seg, int(args[0], 8), int(args[1]))))
