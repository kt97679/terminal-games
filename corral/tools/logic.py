#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""logic.py - the rules of corral.sh, each in a scene set up for it (CORRAL_TEST=1: the marker, tangles and sparks
placed, keys held frame by frame; see the comment above test_state in corral.sh). The field is 160 x 92 dots, its
rim an edge, 14220 open. The marker moves 1.25 dots a frame along edges; sent off them, it draws a line: fast at
1.25, slow (Z) at 0.625; the line it draws may not touch itself; when it reaches an edge, the part of the field
without the tangle is claimed, a point a dot (fast) or two (slow); edges no longer by the open field are edges no
more. Standing still while drawing lights a fuse that burns back along the line; the tangle touching the line,
the fuse or a spark reaching the marker, cost a life: the line rubbed out, the marker back where it left the edge,
the sparks to come again. Sparks come at the top, two at first and one more every 600 frames up to six, and keep
to the edges. 75% claimed ends a level, with 1000 points a percent more; a line parting two tangles (from level
3) ends it with 10000. No lives left: the game is over.

    python3 corral/tools/logic.py
"""
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
SH = os.environ.get('CORRAL_SH', os.path.join(HERE, '..', 'corral.sh'))
results = []


def check(name, ok, info=''):
    results.append(bool(ok))
    print('%s %-74s %s' % ('ok  ' if ok else 'FAIL', name, info))


class F:
    """a frame's state, as test_state prints it"""

    def __init__(self, line):
        parts = [p.split() for p in line.split('|')]
        (self.frame, self.mode, self.score, self.lives, self.level, self.open, self.pct) = map(int, parts[0][1:8])
        (self.x, self.y, self.drawing, self.n, self.fuse, self.still, self.dead, self.clear) = map(int, parts[1][1:])
        t = list(map(int, parts[2][1:]))
        self.nt = t[0]
        self.tangles = [tuple(t[k:k + 4]) for k in range(1, len(t), 4)]
        s = list(map(int, parts[3][1:]))
        self.nsparks = s[0]
        self.sparks = [tuple(s[k:k + 2]) for k in range(1, len(s), 2)]


def play(*lines, out=None):
    """the frames of a script; other lines (R, C) into out"""
    script = ['seed 5'] + list(lines)
    env = dict(os.environ, CORRAL_TEST='1', HOME='/nonexistent')
    r = subprocess.run(['bash', SH], input='\n'.join(script) + '\n', capture_output=True, text=True, env=env)
    if r.stderr:
        print(r.stderr[:600])
    frames = []
    for line in r.stdout.splitlines():
        if line.startswith('F '):
            frames.append(F(line))
        elif out is not None:
            out.append(line)
    return frames


QUIET = ('new', 'nosparks', 'set TFROZEN 1')     # a game, no sparks, the tangle standing still in the middle

# the field, the marker on the edges
out = []
fs = play('new', 'row 0', 'row 1', 'row 91', 'count O', 'f 1', out=out)
check('a new game: the field 160 x 92, its rim an edge, 14220 open dots', out[:2] == ['R 0 ' + 'L' * 160, 'R 1 L' +
      'O' * 158 + 'L'] and out[2] == 'R 91 ' + 'L' * 160 and out[3] == 'C 14220', out[3])
f = fs[0]
check('... three lives, level 1, one tangle in the middle, the marker at the bottom middle',
      (f.lives, f.level, f.nt, f.x, f.y, f.open, f.pct) == (3, 1, 1, 80, 91, 14220, 0), (f.lives, f.x, f.y))
fs = play(*QUIET, 'f 10 r', 'f 10 l')
check('along an edge: 1.25 dots a frame, either way', fs[9].x == 92 and fs[19].x == 79, (fs[9].x, fs[19].x))
fs = play(*QUIET, 'f 10 u')
check('sent off the edge: a line drawn behind it, by itself', fs[-1].y == 79 and fs[-1].drawing and fs[-1].n == 13)
fs = play(*QUIET, 'f 10 d', 'marker 159 40', 'f 10 r')
check('not off the field', (fs[9].x, fs[9].y, fs[-1].x, fs[-1].y) == (80, 91, 159, 40) and not fs[-1].drawing)
fs = play(*QUIET, 'marker 0 40', 'f 10 l', 'f 10 u')
check('not off the field either; round a corner with the other key', fs[9].x == 0 and fs[19].y == 28,
      (fs[9].x, fs[19].y))

# drawing
out = []
fs = play(*QUIET, 'f 10 uF', 'row 85', out=out)
check('a fast line: 1.25 dots a frame, drawn D', fs[-1].drawing and fs[-1].y == 79 and fs[-1].n == 13 and
      out[0][5 + 80] == 'D', (fs[-1].y, fs[-1].n))
fs = play(*QUIET, 'f 10 uS')
check('a slow one: 0.625 dots a frame', fs[-1].y == 85 and fs[-1].n == 7, fs[-1].y)
fs = play(*QUIET, 'f 6 u', 'f 10', 'f 6 r')
check('stopped while drawing: it stands; sent on: on', fs[15].y == fs[5].y and fs[15].x == 80 and fs[15].drawing
      and fs[-1].x == 87, (fs[5].y, fs[15].y, fs[-1].x))
fs = play(*QUIET, 'f 8 uF', 'f 4 rF', 'f 4 dF', 'f 10 lF')
check('the line may not touch itself (nor its corners)', (fs[-1].x, fs[-1].y) == (82, 86) and fs[-1].drawing and
      not fs[-1].dead, (fs[-1].x, fs[-1].y))

# claiming
out = []
fs = play(*QUIET, 'f 16 uF', 'f 70 lF', 'count F', 'count l', 'row 80', out=out)
f = fs[-1]
check('the line reaches an edge: the side without the tangle claimed (80 x 20), the line an edge',
      out[0] == 'C 1501' and out[2] == 'R 80 l' + 'F' * 79 + 'L' + 'O' * 78 + 'L' and not f.drawing, out[:1])
check('... a point a dot, line and all (1600: 11%); edges inside it edges no more',
      (f.score, f.open, f.pct) == (1600, 12620, 11) and out[1] == 'C 99', (f.score, f.open, f.pct, out[1]))
out = []
fs = play(*QUIET, 'f 32 uS', 'f 140 lS', 'count S', out=out)
check('drawn slow: claimed S, two points a dot', fs[-1].score == 3200 and out[0] == 'C 1501', fs[-1].score)
out = []
fs = play(*QUIET, 'f 32 uS', 'f 70 lF', 'count F', out=out)
check('slow, then fast: a fast claim', fs[-1].score == 1600 and out[0] == 'C 1501', fs[-1].score)
out = []
fs = play(*QUIET, 'tangle 0 30 40 38 46', 'f 80 uF', 'row 0', 'row 45', 'count L', out=out)
check('the tangle on the left: the right half claimed; the edges now the left half\'s rim and the line',
      fs[-1].pct == 50 and out[0] == 'R 0 ' + 'L' * 81 + 'l' * 79 and out[1] == 'R 45 L' + 'O' * 79 + 'L' + 'F' * 78
      + 'l' and out[2] == 'C %d' % (81 * 2 + 92 * 2 - 4), (fs[-1].pct, out[2]))

# lives lost
fs = play(*QUIET, 'f 10 uF', 'f 60 F', 'f 50')
lit = next(k for k, f in enumerate(fs) if f.fuse > 0)
lost = next(k for k, f in enumerate(fs) if f.lives == 2)
check('standing still while drawing: the fuse lit 12 frames on, burning back 0.375 dots a frame', fs[9].still == 0
      and 13 <= fs[lit].still <= 15 and fs[lit].fuse == 1 and fs[lit + 16].fuse == 7, (lit, fs[lit].still))
check('... the fuse at the marker: a life lost', fs[lost].fuse == 12 and fs[lost].dead == 45, (lost, fs[lost].fuse))
f = fs[lost + 45]
check('... 45 frames later the line rubbed out, the marker back where it left the edge',
      (f.drawing, f.x, f.y, f.dead) == (0, 80, 91, 0), (f.x, f.y))
fs = play(*QUIET, 'f 10 uF', 'f 20 F', 'f 4 uF', 'f 10 F')
check('moving again, the fuse waits where it is; standing still again, it goes on', fs[29].fuse > 0 and
      fs[33].fuse == fs[29].fuse and fs[-1].fuse == fs[29].fuse and fs[-1].still == 10,
      (fs[29].fuse, fs[33].fuse, fs[-1].fuse))
fs = play(*QUIET, 'tangle 0 70 60 90 60', 'f 40 uF', 'f 50')
lost = next(k for k, f in enumerate(fs) if f.lives == 2)
check('the line drawn into the tangle: a life lost', (fs[lost].x, fs[lost].y) == (80, 60), (fs[lost].x, fs[lost].y))
fs = play(*QUIET, 'tangle 0 75 60 85 60 0 255 0 255', 'f 16 u', 'f 5', 'set TFROZEN 0', 'f 30')
lost = next((k for k, f in enumerate(fs) if f.lives == 2), None)
check('the tangle moving into the line: a life lost', lost is not None and fs[lost].y == 71 and 21 < lost < 40, lost)
fs = play('new', 'set TFROZEN 1', 'f 400')
check('sparks: two from the top middle, one each way along the edges', fs[29].nsparks == 1 and fs[59].nsparks == 2 and
      fs[89].sparks[0][0] > 90 and fs[89].sparks[1][0] < 70 and all(y == 0 for x, y in fs[89].sparks), fs[89].sparks)
lost = next(k for k, f in enumerate(fs) if f.lives == 2)
check('... at 0.81 dots a frame; one reaching the marker: a life lost', 330 < lost < 370 and fs[lost].nsparks == 2
      and fs[lost + 45].nsparks == 0, lost)
fs = play(*QUIET, 'spark 70 91 2 -1', 'f 30 uS')
check('... not a marker off the edges, drawing: it passes where the line left the edge',
      fs[-1].lives == 3 and fs[-1].drawing and fs[-1].sparks[0][0] > 85, (fs[-1].lives, fs[-1].sparks))
fs = play('new', 'set TFROZEN 1', 'tangle 0 30 40 38 46', 'f 80 uF', 'f 300')
check('sparks on edges that are edges no more: gone, and coming again from the top',
      fs[71].nsparks == 2 and fs[72].nsparks == 0 and fs[-1].nsparks == 2 and all(x <= 80 for x, y in fs[-1].sparks),
      (fs[71].sparks, fs[-1].sparks))
fs = play(*QUIET, *['set LTIME %d' % (600 * k - 1) + '\nf 40' for k in range(1, 8)])
n = [f.nsparks for f in fs]
check('a spark more every 600 frames of a level, up to six', n[39::40] == [1, 2, 3, 4, 5, 6, 6], n[39::40])

# levels
out = []
fs = play(*QUIET, 'tangle 0 10 40 14 44', 'f 80 uF', 'f 32 l', 'f 80 dF', 'f 92', out=out)
done = next(k for k, f in enumerate(fs) if f.clear)
f = fs[done]
check('75% claimed: the level done', f.pct == 75 and f.score == 14220 - 3510 and f.open == 3510, (f.pct, f.score))
fs2 = play(*QUIET, 'tangle 0 10 40 14 44', 'f 80 uF', 'f 40 l', 'f 80 dF')
f2 = fs2[-1]
check('... 1000 points for each percent more', f2.clear and f2.pct == 81 and f2.score == 14220 - f2.open + 6000,
      (f2.pct, f2.score))
f = fs[done + 90]
check('... 90 frames later the next: a new field, level 2',
      (f.level, f.open, f.clear, f.x, f.y) == (2, 14220, 0, 80, 91), (f.level, f.open))
fs = play('new', 'level 3', 'nosparks', 'set TFROZEN 1', 'f 80 uF', 'f 1')
f = fs[-1]
check('level 3: two tangles; a line between them ends it, 10000', f.nt == 2 and f.clear and f.score == 90 + 10000 and
      f.open == 14220 - 90, (f.nt, f.score))
fs = play('new', 'level 2', 'f 1')
check('level 2: one tangle', fs[0].nt == 1)
fs = play('new', 'set TFROZEN 1', 'set LIVES 1', 'f 10 uF', 'f 60 F', 'f 50')
check('the last life lost: the game over', fs[-1].mode == 2 and fs[-1].lives == 0)
out = []
fs = play('new', 'nosparks', 'tangle 0 30 40 38 46', 'f 80 uF', 'f 600', 'count O', out=out)
ends = [e for f in fs[80:] for t in f.tangles for e in ((t[0], t[1]), (t[2], t[3]))]
check('the tangle keeps to the open field, its line no longer than 30 dots', all(0 < x < 80 and 0 < y < 91
      for x, y in ends) and all((t[0] - t[2]) ** 2 + (t[1] - t[3]) ** 2 <= 31 ** 2 for f in fs for t in f.tangles),
      max(x for x, y in ends))
moved = len(set(ends))
check('... moving all the while', moved > 100, moved)

print('logic: %d of %d checks passed' % (sum(results), len(results)))
sys.exit(0 if all(results) else 1)
