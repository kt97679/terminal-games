#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""A STALK player with a sensible strategy, on the reference model (which plays exactly like
the original and stalk.sh). It knows what a player knows: the cells drawn on the screen
(seen), the 3x3 under the lantern, the messages, the panel and its own backpack, and what
it remembers (walls it bumped into, where things were).

usage: bot.py [--games N] [--seed S] [--cheat] [--verbose]
  --cheat  the player knows the whole map (an upper bound)
"""
import collections, os, random, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import stalkref as M

USEFUL = set(':;$+<>()[],&/\\?*=')
WALLS = set('!-')
MOVES = {(1, -1): '1', (1, 0): '2', (1, 1): '3', (0, -1): '4', (0, 1): '6', (-1, -1): '7', (-1, 0): '8', (-1, 1): '9'}


def ch(c):
    return chr(c) if c < 0x60 else bytes([c | 0x80]).decode('koi8-r')


def text(out):
    return ''.join(ch(b) if b >= 32 else ('\n' if b == 10 else '') for b in out)


class Bot:
    def __init__(self, g, rng, cheat=False):
        self.g, self.rng, self.cheat = g, rng, cheat
        self.blocked = collections.defaultdict(set)    # level -> cells found to be walls
        self.patches = collections.defaultdict(set)    # level -> mosquito patches seen
        self.hazards = collections.defaultdict(set)    # level -> jelly, cold hands, ghosts seen
        self.read_level = None
        self.ladder_hint = {}
        self.last_msgs = ''
        self.stuck = 0
        self.target = None
        self.pending = []
        self.log = collections.Counter()
        self.rest_rule, self.eat_below, self.buy = True, 30, True   # a simulated human sets its own

    # ---- what the player knows
    def known(self, l, r, c):
        g = self.g
        if not (1 <= r <= 16 and 1 <= c <= 32):
            return '!'
        if self.cheat or g.w(g.ao(l, r, c)) & 0o100 or (g.b(M.LANTERN) and abs(r - g.w(M.ROW)) <= 1 and abs(c - g.w(M.COL)) <= 1):
            return ch(g.map(l, r, c))
        if (r, c) in self.blocked[l]:
            return '!'
        return None

    def backpack(self):
        return [ch(self.g.b(M.BP + i)) for i in range(1, 7)]

    def has(self, items):
        return any(x in items for x in self.backpack())

    # ---- choosing a key
    def passable(self, l, r, c, ready):
        k = self.known(l, r, c)
        if k in WALLS:
            return False
        if (r, c) in self.hazards[l] and not self.g.b(M.BALL):
            return False
        if any(abs(r - pr) <= 1 and abs(c - pc) <= 1 for pr, pc in self.patches[l]):
            return False
        if k is not None and k in 'CHJT@^':
            return False
        if k is not None and k in 'DEFGIKLMNOPQRSUVWXYZ' and not ready:
            return False
        return True

    def path_to(self, goal_test, ready, allow_unknown=True):
        g = self.g
        l, start = g.w(M.LEVEL), (g.w(M.ROW), g.w(M.COL))
        prev = {start: None}
        q = collections.deque([start])
        while q:
            cur = q.popleft()
            if cur != start and goal_test(cur):
                while prev[cur] != start:
                    cur = prev[cur]
                return (cur[0] - start[0], cur[1] - start[1])
            dirs = list(MOVES)
            self.rng.shuffle(dirs)
            for dr, dc in dirs:
                n = (cur[0] + dr, cur[1] + dc)
                if n in prev or not (2 <= n[0] <= 15 and 2 <= n[1] <= 31):
                    continue
                k = self.known(l, *n)
                if k is None and not allow_unknown:
                    continue
                if not self.passable(l, *n, ready) and not goal_test(n):
                    continue
                prev[n] = cur
                if k is None:          # unknown: a goal for exploring, not a way through
                    if goal_test(n):
                        q.append(n)
                    continue
                q.append(n)
        return None

    def choose(self, msgs):
        g = self.g
        self.no_way = None
        l, row, col = g.w(M.LEVEL), g.w(M.ROW), g.w(M.COL)
        here = ch(g.pcell())
        ready = bool(g.b(M.FIGHT))
        energy, bp = g.w(M.ENERGY), self.backpack()
        # remember what was seen
        for r in range(row - 1, row + 2):
            for c in range(col - 1, col + 2):
                k = self.known(l, r, c)
                if k in ('"', "'"):
                    self.patches[l].add((r, c))
                if k in ('^', 'C', 'H', 'J', 'T', '@') and (r, c) != (row, col):
                    self.hazards[l].add((r, c))
        if 'Н Е Л Ь З Я' in msgs and self.last_move:
            self.blocked[l].add((row + self.last_move[0], col + self.last_move[1]))
        self.last_move = None
        if 'ЛЕСТНИЦА -' in msgs:
            try:
                a = msgs.split('ЛЕСТНИЦА -')[1].split()
                self.ladder_hint[l] = (int(a[0]), int(a[1]))
            except (IndexError, ValueError):
                pass
        if 'ЗОЛОТОЙ ШАР - 8' in msgs:
            try:
                a = msgs.split('ЗОЛОТОЙ ШАР - 8')[1].split()
                self.ladder_hint['ball'] = (int(a[0]), int(a[1]))
            except (IndexError, ValueError):
                pass
        beast_near = any(x in msgs for x in ('З В Е Р Ь', 'СЕЙЧАС ОН ВАМ', 'ЗАЩИЩАЙТЕСЬ')) or here in 'DEFGIKLMNOPQRSUVWXYZ'
        # stuck in a mosquito patch
        if here in '"\'':
            # stuck in a mosquito patch: try each way out once, the genie last
            self.log['patch'] += 1
            for key, items, pend in (('K', ',', ['5']), ('S', '?', []), ('W', '/\\', []), ('U', None, ['Y'])):
                if self.patch_tries.get(key, 0) >= 2:
                    continue
                if items is None and g.b(M.BALL):
                    continue
                if items is None or any(x in bp for x in items):
                    self.patch_tries[key] = self.patch_tries.get(key, 0) + 1
                    self.pending = pend
                    return key
            if self.rest_rule and ('ОТДОХНУТЬ-БЫ' in msgs or g.w(M.FATIGUE) + g.w(M.HARM) > 200):
                return '0'
            self.patch_tries.clear()
        else:
            self.patch_tries.clear()
        if beast_near and not ready:
            return 'F'
        # rest before fatigue costs energy (a player can count it: ВРЕДНОСТЬ is added every turn)
        if self.rest_rule and ('ОТДОХНУТЬ-БЫ' in msgs or g.w(M.FATIGUE) + g.w(M.HARM) > 200):
            return '0'
        if '=' in bp and not g.b(M.FIELD) and not self.tried.get('I'):
            self.tried['I'] = True
            return 'I'
        if energy < self.eat_below and (':' in bp or ';' in bp):
            return 'E'
        if energy < 12 and ('$' in bp or '+' in bp):
            return 'Q'
        if ('(' in bp or ')' in bp) and not self.tried.get('P'):
            self.tried['P'] = True
            return 'P'
        if ('[' in bp or ']' in bp) and not self.tried.get('M'):
            self.tried['M'] = True
            return 'M'
        if not g.b(M.LANTERN) and g.w(M.BATT) > 0:
            return 'L'
        if g.w(M.BATT) < 5 and ('<' in bp or '>' in bp) and not self.tried.get('B'):
            self.tried['B'] = True
            return 'B'
        if '*' in bp:
            return 'Z'
        if '&' in bp and self.read_level != l:
            self.read_level = l
            return 'R'
        if here in USEFUL and not (here == ',' and l == 8) and '.' in bp and not self.taken.get((l, row, col)):
            self.taken[(l, row, col)] = True
            self.tried.clear()
            return 'T'
        if self.buy and here in '1AB' and g.w(M.BANK) > 150 and '.' in bp:
            self.pending = [':']
            return 'A'
        # where to go
        if g.b(M.BALL):
            if l == 0:
                goal = lambda p: p == (2, 2)
            else:
                if ',' in bp:
                    self.pending = ['5']
                    return 'K'
                if here == '%':
                    return '.'
                goal = lambda p: self.known(l, *p) in ('%', ' ')
        else:
            if here == '%' and l < 8:
                return '5'
            if l == 8:
                hint = self.ladder_hint.get('ball')
                goal = lambda p: self.known(l, *p) == ',' or p == hint
            else:
                hint = self.ladder_hint.get(l)
                goal = lambda p: self.known(l, *p) in ('%', ' ') or p == hint
        # something useful close by first
        near = self.path_to(lambda p: self.known(l, *p) in USEFUL and not self.taken.get((l,) + p) and abs(p[0] - row) + abs(p[1] - col) <= 5
                            and not (l == 8 and self.known(l, *p) == ','), ready)
        step = near if near and '.' in bp and not g.b(M.BALL) else None
        step = step or self.path_to(goal, ready)
        if step is None:          # explore: the nearest unknown cell
            step = self.path_to(lambda p: self.known(l, *p) is None, ready)
        if step is None and ',' in bp:     # walled in: break a wall
            for d, key in MOVES.items():
                if self.known(l, row + d[0], col + d[1]) in WALLS and 2 <= row + d[0] <= 15 and 2 <= col + d[1] <= 31:
                    self.pending = [key]
                    return 'K'
        self.no_way = step is None          # nowhere to go: walled in, or the level has no way on
        if step is None:
            step = self.rng.choice(list(MOVES))
        self.last_move = step
        return MOVES[step]

    def answer(self, asked):
        if self.pending:
            return self.pending.pop(0)
        if 'ДАЛЬШЕ ПОЙДЕТЕ' in asked:
            return 'N'       # home with the ball: the game is won
        if 'ЗАКОНЧИТЬ' in asked:
            return 'N'
        return ' '

    def play(self, limit=8000):
        g = self.g
        self.taken, self.tried, self.last_move, self.patch_tries = {}, {}, None, {}
        self.energy, self.last_key = collections.Counter(), None
        gen = g.run()
        state = next(gen)
        turns, deepest, ball_turn, energy_low = 0, 0, None, 99
        history = collections.deque(maxlen=6)
        e_before = g.w(M.ENERGY)
        while state != 'end' and turns < limit:
            msgs = text(g.out)
            de = g.w(M.ENERGY) - e_before
            if de:
                for name, key in (('jelly', 'ВЕДЬМИН'), ('cold hand', 'ХОЛОДНАЯ'), ('bitten', 'ЗАЩИЩАЙТЕСЬ'),
                                  ('black hole', 'ЧЕРНАЯ ДЫРА'), ('bundle', 'НЕДУРСТВЕННО'), ('bundle', 'ТЬФУ'),
                                  ('food', 'СПАСИБО'), ('bottle', 'ПРИЛИВ СИЛ'), ('kill', 'ГОТОВ'), ('pick', 'НАПРАВЛЕНИЕ')):
                    if key in msgs:
                        self.energy[name] += de
                        break
                else:
                    self.energy['ladder up' if self.last_key == '.' else 'genie' if self.last_key == 'U' else
                                'fatigue' if de == -3 else 'weight' if de == -1 else 'other'] += de
            history.append(msgs)
            g.out.clear()
            deepest = max(deepest, g.w(M.LEVEL))
            if g.b(M.BALL) and ball_turn is None:
                ball_turn = turns
            energy_low = min(energy_low, g.w(M.ENERGY))
            k = self.choose(msgs)
            self.log[k] += 1
            self.last_key = k
            e_before = g.w(M.ENERGY)
            state = gen.send(ord(k))
            while state == 'key':
                state = gen.send(ord(self.answer(text(g.out))))
            turns += 1
        msgs = text(g.out)
        won = 'ВЕРНУЛИСЬ' in msgs
        died = 'ЖЕРТВОЙ' in msgs
        cause = None
        if died:
            last = ' '.join(history) + msgs
            for name, key in (('bitten', 'ЗАЩИЩАЙТЕСЬ'), ('cold hand', 'ХОЛОДНАЯ'), ('jelly', 'ВЕДЬМИН'),
                              ('black hole', 'ЧЕРНАЯ ДЫРА'), ('tired', 'ОТДОХНУТЬ'), ('a bad bundle', 'ТЬФУ')):
                if key in last:
                    cause = name
                    break
            cause = cause or 'starved'
        return dict(turns=turns, deepest=deepest, ball=ball_turn, won=won, died=died, cause=cause,
                    score=getattr(g, 'final_score', None), patch=self.log['patch'], kills=g.seen.get('ГОТОВ!', 0),
                    bites=g.seen.get('ЗАЩИЩАЙТЕСЬ ЖЕ!!!', 0), hands=g.seen.get('ХОЛОДНАЯ, СКОЛЬЗКАЯ РУКА СХВАТИЛА ВАС ЗА ГОРЛО...', 0),
                    energy=dict(self.energy))


def main():
    args = sys.argv[1:]
    games, seed, cheat, verbose = 50, 1, False, False
    while args:
        a = args.pop(0)
        if a == '--games': games = int(args.pop(0))
        elif a == '--seed': seed = int(args.pop(0))
        elif a == '--cheat': cheat = True
        elif a == '--verbose': verbose = True
    rng = random.Random(seed)
    res = []
    for n in range(games):
        g = M.Game(rng.randrange(65536), rng.randrange(2501))
        r = Bot(g, random.Random(rng.random()), cheat).play()
        res.append(r)
        if verbose:
            print(n, r, flush=True)
    won = sum(r['won'] for r in res)
    died = [r for r in res if r['died']]
    print('%d games%s: %d won, %d died, %d still going at the turn limit' % (games, ' (knowing the map)' if cheat else '', won, len(died), games - won - len(died)))
    t = sorted(r['turns'] for r in res)
    print('turns: median %d, quartiles %d-%d, max %d' % (t[len(t) // 2], t[len(t) // 4], t[3 * len(t) // 4], t[-1]))
    print('deepest level reached:', dict(sorted(collections.Counter(r['deepest'] for r in res).items())))
    print('got the golden ball: %d' % sum(r['ball'] is not None for r in res))
    print('causes of death:', dict(collections.Counter(r['cause'] for r in died).most_common()))
    print('stuck in a mosquito patch (games): %d' % sum(r['patch'] > 0 for r in res))
    print('kills per game %.1f, bites %.1f, cold hands %.1f' % tuple(sum(r[k] for r in res) / len(res) for k in ('kills', 'bites', 'hands')))
    tot = collections.Counter()
    for r in res:
        tot.update(r['energy'])
    print('energy per game, by source:', ', '.join('%s %+.1f' % (k, v / len(res)) for k, v in sorted(tot.items(), key=lambda kv: kv[1])))
    won = [r for r in res if r['won']]
    if won:
        print('won games took', sorted(r['turns'] for r in won), 'turns; ball reached at', sorted(r['ball'] for r in won))


if __name__ == '__main__':
    main()
