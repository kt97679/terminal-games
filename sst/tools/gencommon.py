"""gencommon.py - the part of sst.sh that holds the COMMON (2412-6703, the 1117 words FREEZE saves) as words:
common_load sets the variables from CW[0..1116], common_save sets CW from them (words the game has no variable for -
DEVICE's names, words never used - are kept in CWX), CW_IMG is the COMMON as SST.SAV holds it (the variables' first
values: much of it is text the linker left there). It is printed; in sst.sh it is the section "the COMMON as
words", made with this.

    python3 gencommon.py > common.sh
"""
import os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import routines as R

g = {'SYMS': {}}
exec(open(os.path.join(HERE, 'syms.py')).read(), g)
EXT = {a: (n, sz, ds) for a, e, n, sz, ds in g['EXTENT']}
SYMS = g['SYMS']
REALS = g['REALS']
mem, lo, hi = R.segmem('root')
w = lambda a: mem[a] | mem[a + 1] << 8
BASE, END = 0o2412, 0o6704
NW = (END - BASE) // 2
assert NW == 1117

PLN = ['PLNETX', 'PLNETY', 'PLNCLS', 'PLNCRY', 'PLNKNO']
EXTRA = {0o6574: ('IRHERE', 'i'), 0o6610: ('CRYPROB', 'r'), 0o6614: ('ICITE', 'i'), 0o6630: ('SHUTUP', 'r'),
         0o6634: ('NOPLAQ', 'i'), 0o6624: ('HIT', 'r'), 0o6644: ('HEIGHT', 'r')}

load, save = [], []
covered = set()


def off(a): return (a - BASE) // 2


def item(a, name, prefix=''):
    """the code for the variable at address a"""
    k = off(a)
    nm = prefix + name
    if a in EXT:
        _, sz, ds = EXT[a]
        if name == 'SNAPSHT':
            return 0                                             # (done as the region DATE-NPLANKL, prefixed)
        if name == 'DEVICE':
            n = sz // 2 * ds[0] * ds[1]
            load.append('    for ((i = 0; i < %d; i++)); do ((CWX[%d + i] = CW[%d + i])); done' % (n, k, k))
            save.append('    for ((i = 0; i < %d; i++)); do ((CW[%d + i] = CWX[%d + i])); done' % (n, k, k))
            return n
        if name == 'PLNETS':
            for j, pn in enumerate(PLN):
                load.append('    for ((i = 1; i <= 10; i++)); do ((%s%s[i] = (CW[%d + i] ^ 0x8000) - 0x8000)); done'
                            % (prefix, pn, k + 10 * j - 1))
                save.append('    for ((i = 1; i <= 10; i++)); do ((CW[%d + i] = %s%s[i] & 0xffff)); done'
                            % (k + 10 * j - 1, prefix, pn))
            return 50
        if len(ds) == 1:
            n = ds[0]
            if sz == 2:
                load.append('    for ((i = 1; i <= %d; i++)); do ((%s[i] = (CW[%d + i] ^ 0x8000) - 0x8000)); done'
                            % (n, nm, k - 1))
                save.append('    for ((i = 1; i <= %d; i++)); do ((CW[%d + i] = %s[i] & 0xffff)); done' % (n, k - 1, nm))
                return n
            load.append('    for ((i = 1; i <= %d; i++)); do ((%s[i] = CW[%d + 2 * i] << 16 | CW[%d + 2 * i])); done'
                        % (n, nm, k - 2, k - 1))
            save.append('    for ((i = 1; i <= %d; i++)); do ((CW[%d + 2 * i] = %s[i] >> 16 & 0xffff, CW[%d + 2 * i] = %s[i] & 0xffff)); done'
                        % (n, k - 2, nm, k - 1, nm))
            return 2 * n
        n1, n2 = ds
        assert sz == 2
        load.append('    for ((j = 1; j <= %d; j++)); do for ((i = 1; i <= %d; i++)); do ((%s[i + %d * j] = (CW[%d + %d * j + i] ^ 0x8000) - 0x8000)); done; done'
                    % (n2, n1, nm, n1, k - n1 - 1, n1))
        save.append('    for ((j = 1; j <= %d; j++)); do for ((i = 1; i <= %d; i++)); do ((CW[%d + %d * j + i] = %s[i + %d * j] & 0xffff)); done; done'
                    % (n2, n1, k - n1 - 1, n1, nm, n1))
        return n1 * n2
    if name == 'PASSWD':
        load.append("    printf -v %s '%%02x%%02x%%02x%%02x%%02x%%02x%%02x%%02x' $((CW[%d] & 255)) $((CW[%d] >> 8)) $((CW[%d] & 255)) $((CW[%d] >> 8)) $((CW[%d] & 255)) $((CW[%d] >> 8)) $((CW[%d] & 255)) $((CW[%d] >> 8))"
                    % (nm, k, k, k + 1, k + 1, k + 2, k + 2, k + 3, k + 3))
        for i in range(4):
            save.append('    CW[%d]=$((16#${%s:%d:2} | 16#${%s:%d:2} << 8))' % (k + i, nm, 4 * i, nm, 4 * i + 2))
        return 4
    if a in REALS:
        load.append('    %s=$((CW[%d] << 16 | CW[%d]))' % (nm, k, k + 1))
        save.append('    CW[%d]=$((%s >> 16 & 0xffff)) CW[%d]=$((%s & 0xffff))' % (k, nm, k + 1, nm))
        return 2
    load.append('    %s=$(((CW[%d] ^ 0x8000) - 0x8000))' % (nm, k))
    save.append('    CW[%d]=$((%s & 0xffff))' % (k, nm))
    return 1


names = dict(SYMS)
for a, (n, t) in EXTRA.items():
    names[a] = n
    if t == 'r': REALS.add(a)
a = BASE
while a < END:
    if a in names:
        n = item(a, names[a])
        if names[a] == 'SNAPSHT':
            # the snapshot: the words of DATE-NPLANKL, as SNAP_ variables
            b = 0o3326
            while b < 0o4240:
                m = item(b, names[b], 'SNAP_')
                for i in range(m): covered.add(off(a) + off(b) - off(0o3326) + i)
                b += 2 * m
            # the code above used the DATE-NPLANKL offsets: move them down by 229 words
            n = 229
            fix = lambda s: s
        for i in range(n): covered.add(off(a) + i)
        a += 2 * n
    else:
        k = off(a)
        load.append('    CWX[%d]=CW[%d]' % (k, k))
        save.append('    CW[%d]=CWX[%d]' % (k, k))
        covered.add(k)
        a += 2
assert covered == set(range(NW)), sorted(set(range(NW)) - covered)

# The SNAP_ code was generated with DATE's offsets; the snapshot's words are 229 lower.
import re
def shift(lines):
    out = []
    for s in lines:
        if 'SNAP_' in s:
            s = re.sub(r'CW\[(\d+)', lambda m: 'CW[%d' % (int(m.group(1)) - 229), s)
        out.append(s)
    return out
load, save = shift(load), shift(save)

img = ''.join('%04x' % w(BASE + 2 * i) for i in range(NW))
f = sys.stdout
f.write('''
# ---- the COMMON as words (generated by gencommon.py) ---------------------------------------------------------
# FREEZE writes the COMMON's 1117 words from 2412 (to HOLLER) as they are in memory, and THAW reads them back:
# common_save puts the variables into CW[0..1116], common_load takes them from there (the words the game keeps no
# variable for in CWX). CW_IMG: the words as SST.SAV holds them - the variables' first values, much of them text
# the linker left there.
declare -ia CW=() CWX=()
''')
f.write('CW_IMG=' + img + '\n')
f.write('common_load() {\n    local -i i j\n' + '\n'.join(load) + '\n}\n')
f.write('common_save() {\n    local -i i j\n' + '\n'.join(save) + '\n}\n')
f.write('''common_img() { # the variables' first values
    local -i i
    for ((i = 0; i < 1117; i++)); do CW[i]=16#${CW_IMG:4*i:4}; done
    common_load
}
''')
