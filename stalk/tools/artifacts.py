#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""Plays games with the bot and looks at every screen (the original's output, as the
15IE-00-013 would show it; stalk.sh's is the same byte for byte) for artifacts.

usage: artifacts.py [--games N] [--seed S] [--sh | --fixed] [--max-turns N] [--difficulty D]
  --sh          play through stalk.sh -o in a terminal as well, and compare its screen every turn
  --fixed       play through stalk.sh (the @ slips mended) and look at its own screen instead
  --difficulty  original, fair or easy (stalk.sh -d)
"""
import collections, os, random, sys, tempfile, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import stalkref as M
from shcheck import ModelScreen
from bot import Bot, text, ch

LABELS = {1: 'РЕЙТИНГ', 2: 'ЭНЕРГИЯ', 3: 'ОРУЖИЕ', 4: 'ЗАЩИТА', 5: 'В БАНКЕ', 7: 'ВРЕДНОСТЬ'}


def disp(c):
    return '█' if c == 127 else ch(c) if c >= 32 else ' '


def inspect(g, lines, counts, examples, turn, msgs):
    """what on the screen is not what it should be"""
    def note(kind, info):
        counts[kind] += 1
        if len(examples[kind]) < 3:
            examples[kind].append('turn %d: %s' % (turn, info))
    if not lines[0].startswith('        ПОДЗЕМЕЛЬЕ'):
        note('screen scrolled (more than 7 message lines)', repr(lines[0][:40]))
        return
    for r, lab in LABELS.items():
        if lines[r][65:65 + len(lab)] != lab:
            note('panel label overwritten', 'row %d: %r' % (r, lines[r][60:80]))
    for r in range(1, 6):
        v = lines[r][73:78]
        if v[:1] not in (' ', '') or not v[1:4].strip().lstrip('-').isdigit():
            note('panel value too wide', 'row %d: %r' % (r, lines[r][64:80]))
    l, row, col = g.w(M.LEVEL), g.w(M.ROW), g.w(M.COL)
    rad = g.lantern_radius
    for r in range(1, 17):
        for c in range(1, 33):
            if r == 1 and c == 1:
                continue                     # the level number is there
            s = lines[r][2 * c] if 2 * c < len(lines[r]) else ' '
            if s == ' ':
                continue
            m = disp(g.map(l, r, c))
            if s == m or (r, c) == (row, col):
                continue
            if s == '@':
                note('a second @ (where you were)', 'row %d col %d shows @, there is %r; you are at %d,%d; %s'
                     % (r, c, m, row, col, msgs.strip()[:60].replace('\n', ' ')))
            lit = g.b(M.LANTERN) and abs(r - row) <= rad and abs(c - col) <= rad
            if s == '@':
                pass
            elif s == '.' and m == '^' and not (lit and g.show_jelly):
                counts['witch\'s jelly shown as floor (on purpose)'] += 1
            elif m == ' ':
                note('a black hole that the screen does not show', 'row %d col %d shows %r' % (r, c, s))
            elif lit:
                note('a cell in the lantern light shows the wrong thing', 'row %d col %d shows %r, there is %r' % (r, c, s, m))
            else:
                counts['out of sight: a cell shows what was there when last seen'] += 1
    if '@' not in lines[row][2 * col:2 * col + 1]:
        counts['you are not shown (the dark, no move: on purpose)'] += 1


def main():
    args = sys.argv[1:]
    games, seed, sh, fixed, max_turns, difficulty = 10, 1, False, False, 6000, 'original'
    script = os.environ.get('STALK_SH', os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'stalk.sh'))
    while args:
        a = args.pop(0)
        if a == '--games': games = int(args.pop(0))
        elif a == '--seed': seed = int(args.pop(0))
        elif a == '--sh': sh = True
        elif a == '--fixed': sh, fixed = True, True
        elif a == '--max-turns': max_turns = int(args.pop(0))
        elif a == '--difficulty': difficulty = args.pop(0)
    rng = random.Random(seed)
    counts, examples = collections.Counter(), collections.defaultdict(list)
    turns_total = 0
    same_screens = 0
    for n in range(games):
        hi, lo = rng.randrange(65536), rng.randrange(2501)
        g = M.Game(hi, lo, difficulty)
        bot = Bot(g, random.Random(rng.random()))
        bot.taken, bot.tried, bot.last_move, bot.patch_tries = {}, {}, None, {}
        bot.energy, bot.last_key = collections.Counter(), None
        screen = ModelScreen()
        gen = g.run()
        state = next(gen)
        term = None
        if sh:
            from human import Terminal
            dumpf = tempfile.mktemp(prefix='stalkdump-')
            opts = ['-d', difficulty] + ([] if fixed else ['-o'])
            term = Terminal(['bash', script] + opts, tag='art%d' % n,
                            env={'STALK_COUNT': str(lo), 'STALK_DUMP': dumpf})
            t0 = time.time()
            while 'ЗАГАДАЙТЕ' not in '\n'.join(term.lines()) and time.time() - t0 < 10:
                term.pump(0.02)
            term.send('x')
            time.sleep(0.05)
            term.send('%d\r' % hi)
            t0 = time.time()
            while not os.path.exists(dumpf) and time.time() - t0 < 10:
                term.pump(0.05)
        turn = 0
        while state != 'end' and turn < max_turns:
            out = bytes(g.out)
            screen.feed(out)
            g.out.clear()
            msgs = text(out)
            lines = screen.lines() + [''] * 24
            lines = [l.ljust(80) for l in lines[:24]]
            if not fixed:
                inspect(g, lines, counts, examples, turn, msgs)
            if term and fixed:      # stalk.sh's own screen, mended: look at it instead
                t0 = time.time()
                n_dump = turn + 1
                while time.time() - t0 < 10:
                    term.pump(0.02)
                    try:
                        if open(dumpf).read().count('\n') >= n_dump:
                            break
                    except FileNotFoundError:
                        pass
                term.pump(0.1)
                sl = [l.ljust(80) for l in [x.rstrip() for x in term.lines()][:24]]
                inspect(g, sl, counts, examples, turn, msgs)
                diff = sum(1 for a_, b_ in zip(sl, lines) if a_.rstrip() != b_.rstrip())
                if diff:
                    counts['turns where the mended screen differs from the original'] += 1
            elif term:
                t0 = time.time()
                while time.time() - t0 < 10:
                    term.pump(0.02)
                    if [l.rstrip() for l in term.lines()] == screen.lines():
                        same_screens += 1
                        break
                else:
                    print('game %d turn %d: stalk.sh shows another screen' % (n, turn))
                    for a, b in zip(screen.lines(), term.lines()):
                        if a != b.rstrip():
                            print('   model    %r\n   stalk.sh %r' % (a, b.rstrip()))
                    return 1
            k = bot.choose(msgs)
            keys = [k]
            state = gen.send(ord(k))
            while state == 'key':
                a = bot.answer(text(g.out))
                keys.append(a)
                state = gen.send(ord(a))
            if term:
                for x in keys:
                    term.send(x)
            turn += 1
        turns_total += turn
        if term:
            term.send('\x03')
            term.wait_exit(3)
            term.cleanup()
        print('game %d: %d turns, deepest level %d, %s' % (n, turn, max(0, g.w(M.LEVEL)), 'won' if 'ВЕРНУЛИСЬ' in text(g.out) else 'died' if 'ЖЕРТВОЙ' in text(g.out) else 'stopped'), flush=True)
    print('\n%d turns looked at%s' % (turns_total, ', stalk.sh showed the same screen at every one (%d)' % same_screens if sh else ''))
    for k, v in counts.most_common():
        print('%6d  %s' % (v, k))
        for e in examples.get(k, []):
            print('          ' + e)
    return 0


if __name__ == '__main__':
    sys.exit(main())
