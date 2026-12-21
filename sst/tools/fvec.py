#!/usr/bin/env python3
"""fvec.py - sst.sh's floating point (its f* functions, taken out of it) against f11.py, the model that ftest.py
checks against the runtime: random operands through both, the results compared bit for bit.

    python3 fvec.py [N] [SEED]       N sets of cases (default 2000): + - * / compare AINT IFIX FLOAT SQRT SIN COS
                                     ALOG EXP ATAN2 X**N X**Y
"""
import os, random, subprocess, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import f11, fharness as H

SH = os.environ.get('SST_SH', os.path.join(HERE, '..', 'sst.sh'))
DRIVER = r'''
ots_error() { :; }        # (the runtime's errors: not here)
bad=0 n=0
while read -r op a b want; do
    case $op in
        add) fadd $a $b; got=$F ;; sub) fsub $a $b; got=$F ;; mul) fmul $a $b; got=$F ;; div) fdiv $a $b; got=$F ;;
        cmp) fcmp $a $b; got=$C ;; aint) faint $a; got=$F ;; ifix) fifix $a; got=$I ;; float) ffloat $a; got=$F ;;
        sqrt) fsqrt $a; got=$F ;; sin) fsin $a; got=$F ;; cos) fcos $a; got=$F ;; alog) falog $a; got=$F ;;
        exp) fexp $a; got=$F ;; atan2) fatan2 $a $b; got=$F ;; powi) fpowi $a $b; got=$F ;; pow) fpow $a $b; got=$F ;;
    esac
    (( n++ ))
    if (( got != want )); then (( bad++ )); (( bad < 10 )) && printf '%s %x %x: model %x, sst.sh %x\n' $op $a $b $want $got; fi
done
echo "$bad of $n differ"
'''


def vectors(n, rng):
    def g():
        k = rng.random()
        if k < 0.4: return H.py2f(rng.uniform(-20, 20))
        if k < 0.5: return H.py2f(rng.choice([0.0, 1.0, -1.0, 2.0, 0.5, 3.0, -3.0, 1e-9]))
        if k < 0.7: return H.randf(rng, 120, 140)
        return H.randf(rng, 100, 156)
    out = []
    for i in range(n):
        a, b = g(), g()
        out.append('add %d %d %d' % (a, b, f11.fadd(a, b)))
        out.append('sub %d %d %d' % (a, b, f11.fsub(a, b)))
        out.append('mul %d %d %d' % (a, b, f11.fmul(a, b)))
        out.append('div %d %d %d' % (a, b, f11.fdiv(a, b)))
        out.append('cmp %d %d %d' % (a, b, f11.fcmp(a, b)))
        out.append('aint %d 0 %d' % (a, f11.faint(a)))
        out.append('ifix %d 0 %d' % (a, f11.ifix(a)))
        iv = rng.randint(-32768, 32767)
        out.append('float %d 0 %d' % (iv, f11.float_(iv)))
        pa = a & 0x7fffffff
        out.append('sqrt %d 0 %d' % (pa, f11.fsqrt(pa)))
        out.append('sin %d 0 %d' % (a, f11.fsin(a)))
        out.append('cos %d 0 %d' % (a, f11.fcos(a)))
        out.append('alog %d 0 %d' % (pa, f11.falog(pa)))
        x = H.py2f(rng.uniform(-20, 20))
        out.append('exp %d 0 %d' % (x, f11.fexp(x)))
        out.append('atan2 %d %d %d' % (a, b, f11.fatan2(a, b)))
        k = rng.randint(-8, 8)
        out.append('powi %d %d %d' % (x, k, f11.fpowi(x, k)))
        y = H.py2f(rng.uniform(-3, 3))
        out.append('pow %d %d %d' % (pa, y, f11.fpow(pa, y)))
    return out


if __name__ == '__main__':
    n = int(sys.argv[1]) if len(sys.argv) > 1 else 2000
    rng = random.Random(int(sys.argv[2]) if len(sys.argv) > 2 else 1)
    src = open(SH).read()
    a = src.index('declare -i F=0 I=0 C=0')
    b = src.index('\n# ---- the terminal')
    p = subprocess.run(['bash', '-c', 'set -u\n' + src[a:b] + DRIVER], input='\n'.join(vectors(n, rng)) + '\n',
                       capture_output=True, text=True)
    sys.stdout.write(p.stdout + p.stderr)
    sys.exit(0 if p.stdout.startswith('0 of') else 1)
