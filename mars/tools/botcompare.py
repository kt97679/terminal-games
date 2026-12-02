#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""botcompare.py - whole sessions: the bot (marsbot.py) plays the original through menus, passwords,
classes, marathons and results, its keys are recorded, then the same script is played on mars.sh and the
screens are compared (compare.py).

usage: botcompare.py [SESSIONS [SEED]]
"""
import os, sys, random, tempfile
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import marsorig as O, marsbot as B, compare as C


def session(rng, rounds):
    """the questions of several rounds: random games, players and classes, sometimes a marathon"""
    s, known = [], set()
    for r in range(rounds):
        name = rng.choice(['ABC', 'IVAN', 'ABCD'])
        s += [('k', rng.choice('NOKSW')), ('l', name)]
        if not any(name.startswith(k) for k in known):   # a known name (or one it begins with) is not asked about
            s.append(('k', 'Y'))
            known.add(name)
        klass = rng.choice('0123455M')
        s.append(('seed', rng.randrange(1, 65536), klass))
        if klass == 'M':
            s += [('k', ' ')] * 6          # the marathon's invitations
    return s


def play(script, bot):
    """the bot plays the original; returns the script with the bot's keys in it, cut where the original stopped"""
    m = O.Machine(list(script), b'', None)
    keys = []                              # (questions answered before the key, key item)

    def hook(mm, frame):
        k = bot(mm, frame)
        if k:
            keys.append((len(script) - len(mm.script), ('f', frame, k)))
        return k
    m.bot = hook
    try:
        m.run()
    except (O.Stop, O.R.Halt):
        pass
    used = len(script) - len(m.script)
    out = []
    for i in range(used + 1):
        out += [item for pos, item in keys if pos == i]
        if i < used:
            out.append(script[i])
    return out, len(m.frames)


if __name__ == '__main__':
    n = int(sys.argv[1]) if len(sys.argv) > 1 else 5
    rng = random.Random(int(sys.argv[2]) if len(sys.argv) > 2 else 1)
    bad = 0
    for i in range(n):
        rounds = rng.randrange(1, 4)
        skill = rng.choice([0.5, 0.8, 0.95])
        script, frames = play(session(rng, rounds), B.Bot(rng.randrange(1000), skill))
        fd, dat = tempfile.mkstemp(prefix='mars-test-')
        os.close(fd)
        os.unlink(dat)                    # the game makes it
        ok = C.compare(script, quiet=True, datfile=dat)
        if os.path.exists(dat):
            os.unlink(dat)
        asked = ''.join(it[1] if it[0] == 'k' else it[2] for it in script if it[0] in ('k', 'seed'))
        print('%3d: %d rounds, skill %.2f, %s, %d cycles: %s' % (i, rounds, skill, asked, frames,
                                                               'same' if ok else 'DIFFERENT'))
        sys.stdout.flush()
        if not ok:
            bad += 1
            break
    sys.exit(1 if bad else 0)
