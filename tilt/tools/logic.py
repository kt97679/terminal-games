#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""logic.py - the table of tilt.sh, scene by scene, with TILT_TEST=1 (no terminal, no clock): the mask (its walls,
their way out), gravity, a bounce, no ball through a wall (random balls, the flippers at random), a pop bumper, a
slingshot, a flipper's shot, a ball cradled on a raised flipper, the drain and the bonus, the plunger (a full pull
into the table, a weak one back), the one-way gate, the top lanes (lit, all three: the multiplier; their lights
moved round by the flippers' keys), the drop targets (all three: the special), the kickout hole (held, kicked out;
lit: an extra ball, the same player again), a tilt (the flippers dead, no bonus), the game's balls and its end,
two players taking turns; the demo: the computer at the flippers for 20000 frames.

usage: logic.py
"""
import os
import random
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
SH = os.path.abspath(os.environ.get('TILT_SH', os.path.join(HERE, '..', 'tilt.sh')))
results = []


def check(name, ok, info=''):
    results.append(bool(ok))
    print('%s %-74s %s' % ('ok  ' if ok else 'FAIL', name, info), flush=True)


def parse(line):
    p = line.split('|')
    h, b, f, r, d = p[0].split(), p[1].split(), p[2].split(), p[3].split(), p[4].split()
    return dict(frame=int(h[1]), mode=int(h[2]), player=int(h[3]), ballno=int(h[4]), bs=int(h[5]), score=int(h[6]),
                x=int(b[0]), y=int(b[1]), vx=int(b[2]), vy=int(b[3]), fl=int(f[0]), fr=int(f[1]), pull=int(f[2]),
                mult=int(r[0]), bonus=int(r[1]), lanes=r[2], targets=r[3], special=int(r[4]), tilted=int(r[5]),
                extra=int(r[6]), deep=int(d[0]), escaped=int(d[1]), ev=p[5].split())


def run(script):
    r = subprocess.run(['bash', SH], input=script, capture_output=True, text=True, env=dict(os.environ, TILT_TEST='1'))
    if r.stderr:
        print(r.stderr)
    out = []
    for ln in r.stdout.splitlines():
        if ln.startswith('F '):
            out.append(parse(ln))
        elif ln.startswith('M '):
            out.append([int(v) for v in ln.split()[1:]])
    return out


def events(out):
    return [e for o in out if isinstance(o, dict) for e in o['ev']]


def main():
    m = run('mask 2 50\nmask 30 50\nmask 24 21\nmask 66 87\nmask 26 30\nmask 4 36\n')
    check('the mask: the left wall (out: right), open, a bumper (out: up), the plunger (up)',
          m[0][0] == 1 and m[0][2] == 4096 and m[1][0] == 0 and m[2][0] == 11 and m[2][3] == -4096 and m[3][0] == 1
          and m[3][3] < -4000 and m[5][0] == 0, str(m))
    out = run('new\nball 1600 4000 0 0\nf 20\n')
    check('gravity: from rest, 9/256 of a dot a frame more each frame (20: 180, 7.38 dots down)', out[-1]['vy'] == 180
          and abs(out[-1]['y'] - 4738) <= 2, '%d %d' % (out[-1]['vy'], out[-1]['y']))
    out = run('new\nball 600 3000 -400 0\nf 6\n')
    check('a bounce off the left wall: back at half the speed', out[-1]['vx'] == 200 and out[-1]['x'] >= 350,
          str(out[-1]['vx']))

    rnd = random.Random(7)
    script = ''
    for k in range(120):
        x, y = rnd.choice([(rnd.randint(1400, 5000), rnd.randint(4300, 5600)), (rnd.randint(500, 2000), rnd.randint(1500, 2500)),
                           (rnd.randint(3000, 5500), rnd.randint(1300, 1800)), (rnd.randint(1500, 4800), rnd.randint(6000, 7200))])
        script += 'new\nball %d %d %d %d\n' % (x, y, rnd.randint(-1024, 1024), rnd.randint(-1024, 1024))
        for j in range(4):
            script += 'f 50 %s\n' % rnd.choice(['', 'l', 'r', 'lr', 'lrn'])
    out = run(script)
    last = out[-1]
    hits = events(out)
    check('120 random balls, 200 frames each, the flippers at random: none into a wall or off the table',
          last['deep'] == 0 and last['escaped'] == 0, 'deep %d, escaped %d; %d bumpers, %d slingshots, %d drains' % (
              last['deep'], last['escaped'], sum(e.startswith('bumper') for e in hits),
              sum(e.startswith('sling') for e in hits), hits.count('drain')))

    out = run('new\nball 2400 3400 0 -300\nf 3\n')
    hit = [o for o in out if 'bumper1' in o['ev']]
    check('a pop bumper: 100, the ball kicked back hard', hit and hit[0]['score'] == 100 and hit[0]['vy'] > 300,
          str(hit[0]['vy'] if hit else None))
    out = run('new\nball 1800 6200 -300 200\nf 8\n')
    hit = [o for o in out if 'sling1' in o['ev']]
    check('a slingshot: 10, the ball kicked away from its face', hit and hit[0]['score'] == 10 and hit[0]['vx'] > 200,
          str(hit[0]['vx'] if hit else None))
    out = run('new\nball 2600 7800 0 0\nf 20\nf 40 l\n')
    top = min(o['y'] for o in out[20:])
    check('the left flipper\'s shot: up the table (above the bumpers, 30 dots)', top < 3000, 'up to %.1f' % (top / 100))
    out = run('new\nball 2000 7000 0 0\nf 150 l\n')
    rest = out[-50:]
    check('a ball on the raised left flipper: rolled down to its pivot, cradled there',
          all(o['bs'] == 2 and 1500 < o['x'] < 2200 and 7600 < o['y'] < 8000 for o in rest), '%d %d' % (rest[-1]['x'], rest[-1]['y']))
    out = run('new\nset BONUS 3000\nset MULT 2\nball 3200 7000 0 0\nf 50\n')
    d = [i for i, o in enumerate(out) if 'drain' in o['ev']]
    steps = sorted(set(o['score'] for o in out[d[0]:])) if d else []
    check('between the flippers: the drain, the bonus counted in, 1000 x2 every third frame (3000 x2)',
          d and out[d[0]]['bs'] == 4 and steps == [0, 2000, 4000, 6000] and out[-1]['bonus'] == 0, str(steps))

    out = run('new\nf 50 p\nf 120\n')
    check('the plunger, its full pull (50 frames): the ball at 900/256 dots a frame, out of its lane',
          out[50]['vy'] == -900 and any(o['x'] < 6200 for o in out[60:]), str(out[50]['vy']))
    out = run('new\nf 8 p\nf 200\n')
    check('a weak pull (8 frames): up the lane a little, back on the plunger', 'back' in events(out) and
          out[-1]['bs'] == 1, str(min(o['y'] for o in out)))
    out = run('new\nball 6700 800 0 300\nf 120\n')
    check('the one-way gate: a ball coming down the right of the arch rolls into the table, not the lane',
          all(not (o['x'] > 6350 and o['y'] > 2000) for o in out) and out[-1]['x'] < 6200, '%d %d' % (out[-1]['x'], out[-1]['y']))

    out = run('new\nball 2600 300 0 100\nf 15\n')
    check('a top lane rolled through: lit, 300, the bonus 1000 more', out[-1]['lanes'] == '100' and
          out[-1]['score'] == 300 and out[-1]['bonus'] == 1000, '%s %d' % (out[-1]['lanes'], out[-1]['score']))
    out = run('new\nset LANE[0] 1\nset LANE[2] 1\nball 3400 300 0 100\nf 15\n')
    check('the third: 3000, the multiplier x2, the lanes out again', out[-1]['lanes'] == '000' and out[-1]['mult'] == 2
          and out[-1]['score'] == 3300, '%s x%d %d' % (out[-1]['lanes'], out[-1]['mult'], out[-1]['score']))
    out = run('new\nset LANE[0] 1\nturn 1\nf 1\nturn 1\nf 1\nturn -1\nf 1\n')
    check('a flipper\'s key moves the lights round: right, right, left', [o['lanes'] for o in out] == ['010', '001', '010'],
          str([o['lanes'] for o in out]))
    out = run('new\nball 1000 3600 -400 0\nf 10\n')
    check('a drop target hit: down, 500, the bonus 1000 more', out[-1]['targets'] == '011' and out[-1]['score'] == 500
          and out[-1]['bonus'] == 1000, out[-1]['targets'])
    out = run('new\nset TGT[0] 0\nset TGT[1] 0\nball 1000 5000 -400 0\nf 10\nf 60\n')
    t = [o for o in out if 'target3' in o['ev']][0]
    check('all three down: 5000 more, the special lit; the targets up again a second later', t['score'] == 5500 and
          t['special'] == 1 and t['targets'] == '000' and out[-1]['targets'] == '111', '%d %s' % (t['score'], out[-1]['targets']))
    out = run('new\nset SPECIAL 1\nball 5300 3300 100 60\nf 80\n')
    h = [i for i, o in enumerate(out) if 'hole' in o['ev']]
    held = [o['bs'] for o in out[h[0]:h[0] + 50]] if h else []
    check('the kickout hole: held a second, 1000; lit, an extra ball', h and held == [3] * 50 and
          out[h[0]]['score'] == 1000 and out[h[0]]['extra'] == 1 and out[h[0] + 51]['bs'] == 2 and out[h[0] + 51]['vx'] < 0,
          str(held[:3]))
    out = run('new\nset EXTRA 1\nball 3200 8500 0 200\nf 70\n')
    check('the extra ball: after the drain, the same player and ball again on the plunger', out[-1]['bs'] == 1 and
          out[-1]['ballno'] == 1 and out[-1]['extra'] == 0, str(out[-1]['ballno']))
    out = run('new\nset BONUS 5000\nball 1600 4800 0 0\nf 1 n\nf 10\nf 1 n\nf 5\nf 1 n\nf 30 l\nball 3200 8000 0 200\nf 30\n')
    tl = [o for o in out if 'tilt' in o['ev']]
    check('three nudges in half a second: TILT - the flippers dead, no bonus', tl and max(o['fl'] for o in out) == 0 and
          [o for o in out if 'drain' in o['ev']][0]['score'] == 0, str([o['ev'] for o in out if 'nudge' in o['ev']]))
    out = run('new\nf 1 n\nf 40\nf 1 n\nf 5\n')
    check('two, slower: no tilt', not any('tilt' in o['ev'] for o in out) and out[-1]['tilted'] == 0)

    script = 'new\n' + 'ball 3200 8500 0 200\nf 70\n' * 3
    out = run(script)
    b = [o['ballno'] for o in out if o['bs'] == 1]
    check('three balls, then the game over', sorted(set(b)) == [2, 3] and out[-1]['mode'] == 2 and
          'over' in events(out), str(sorted(set(b))))
    out = run('players 2\nnew\n' + 'ball 3200 8500 0 200\nf 70\n' * 6)
    turns = [(o['player'], o['ballno']) for o in out if o['bs'] == 1]
    seq = []
    for t in turns:
        if not seq or seq[-1] != t:
            seq.append(t)
    check('two players: turns ball by ball - 1/1 2/1 1/2 2/2 1/3 2/3, then the game over',
          seq == [(1, 1), (0, 2), (1, 2), (0, 3), (1, 3)] and out[-1]['mode'] == 2, str(seq))

    out = run('seed 3\ndemo\nf 20000\n')
    ev = events(out)
    drains = [o['frame'] for o in out if 'drain' in o['ev']]
    life = (drains[-1] - drains[0]) / max(1, len(drains) - 1) / 50
    check('the demo, 20000 frames: launched, flipped, scored; no ball into a wall or off the table',
          out[-1]['deep'] == 0 and out[-1]['escaped'] == 0 and ev.count('launch') >= 10 and life > 8,
          '%d balls, %.0f s a ball; %d bumpers, %d lanes, %d targets, %d holes, %d extra balls' % (
              len(drains), life, sum(e.startswith('bumper') for e in ev), sum(e.startswith('lane') for e in ev),
              sum(e.startswith('target') for e in ev), ev.count('hole'), ev.count('extra')))
    print('%d checks, %d failed' % (len(results), results.count(False)))
    return 0 if all(results) else 1


if __name__ == '__main__':
    sys.exit(main())
