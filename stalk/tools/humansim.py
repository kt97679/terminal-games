#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""A simulated human playing STALK, to judge how the game feels and what difficulty
changes would do.

The human sees only the screen (hidden jelly looks like floor, black holes like the
unexplored dark), the messages, the panel and the backpack. It makes the mistakes people
make (forgets F, rests late, picks up junk, wanders), learns from what happens to it
(across the games of a session), and gives up when nothing happens for a long while.

usage: humansim.py [--persona novice|informed|expert] [--sessions N] [--games G] [--tweaks a,b,...]
                   [--difficulty original|fair|easy] [--seed S] [--until-win]
--difficulty: the tweaks of stalk.sh -d (fair: pick,energy,rest; easy: also jelly,lantern)
tweaks (none: the original rules):
  energy    start with 50 energy and hold up to 99
  food      one more food (:) on every level
  jelly     the lantern shows witch's jelly
  lantern   the lantern lights 5x5 instead of 3x3
  noweight  carrying weapon and armour costs no energy
  fightmark the panel shows when you are ready to fight (fewer forgotten F)
  pick      start with a magic pick in the backpack
  hands     cold hands grab only when you step on them (the lantern shows them)
  genie     the genie keeps your backpack and your level
  rest      ОТДОХНУТЬ-БЫ comes one turn before tiredness costs energy, always
"""
import collections, multiprocessing, os, random, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from bot import Bot, text, ch, USEFUL, MOVES, WALLS
import stalkref as M
from shcheck import ModelScreen

SECONDS_PER_TURN = 1.5        # a human's pace in a turn-based game: read, think, press

PERSONAS = {
    # learn_bites: bites before the player finds out about F (0: knows it); forget: chance to
    # miss F when a beast turns up; rest: when the player rests; junk: picks up junk;
    # noise: a careless step; eat: eats below this energy; patience: turns without
    # anything happening before giving up; tricks: knows the pick/whistle/genie ways out
    # of a mosquito patch and buying food
    # stuck_wait: turns with nowhere left to go before the player tries the wand, the
    # whistle and then the genie (the help says: U - ONLY IN A HOPELESS CASE!)
    'novice':   dict(learn_bites=3, forget=0.30, rest='learn', junk=0.5, noise=0.25, eat=12, patience=250, tricks=False, stuck_wait=60),
    'informed': dict(learn_bites=0, forget=0.12, rest='message', junk=0.15, noise=0.12, eat=22, patience=400, tricks=True, stuck_wait=20),
    'expert':   dict(learn_bites=0, forget=0.02, rest='predict', junk=0.0, noise=0.04, eat=30, patience=800, tricks=True, stuck_wait=6),
}


# the tweaks that stalk.sh -d fair and -d easy have (the model has them built in)
DIFFICULTY = {'original': set(), 'fair': {'pick', 'energy', 'rest'}, 'easy': {'pick', 'energy', 'rest', 'jelly', 'lantern'}}


class Variant(M.Game):
    """the original rules, with some difficulty changes switched on"""
    def __init__(self, hi, lo, tweaks, rng):
        super().__init__(hi, lo)
        self.tw, self.trng = tweaks, rng
        # those stalk.sh has, as the model does them
        if 'energy' in tweaks:
            self.start_energy, self.energy_cap = 50, 99
        self.start_pick = 'pick' in tweaks
        self.early_rest = 'rest' in tweaks
        self.show_jelly = 'jelly' in tweaks
        self.lantern_radius = 2 if 'lantern' in tweaks else 1

    def new_dungeon(self):
        yield from super().new_dungeon()
        if 'food' in self.tw:
            for l in range(9):
                cells = [(r, c) for r in range(2, 16) for c in range(2, 32) if self.map(l, r, c) == ord('.')]
                r, c = self.trng.choice(cells)
                self.setmap(l, r, c, ord(':'))

    def cell(self, ch):
        if 'hands' in self.tw and ch in b'CHJT' and not self.own():
            return
        yield from super().cell(ch)

    def genie(self):
        if 'genie' not in self.tw or self.b(M.BALL):
            return (yield from super().genie())
        # as the original, but the backpack is kept and you stay on your level
        self.out += M.IMAGE[0o47350:0o47350 + 0o140]
        k = yield from self.readkey()
        if k == ord('N'):
            return
        for i in range(1, 6):
            self.setw(M.I, i)
            self.add(0o54 + 2 * i, -self.rnd(0, 15))
        self.setw(M.I, 7)
        self.setw(M.ROW, self.rnd(2, 15))
        self.setw(M.COL, self.rnd(2, 31))
        self.point_player()
        yield from self.level_change(ord('J'))

    def end_of_turn(self):
        if 'noweight' not in self.tw:
            return (yield from super().end_of_turn())
        self.setw(M.WEIGHT, 0)
        w, a = self.w(M.WEAPON), self.w(M.ARMOUR)
        self.setw(M.WEAPON, 0)
        self.setw(M.ARMOUR, 0)
        r = yield from super().end_of_turn()
        self.setw(M.WEAPON, w + self.w(M.WEAPON))
        self.setw(M.ARMOUR, a + self.w(M.ARMOUR))
        return r


class Human(Bot):
    def __init__(self, g, rng, persona, memory):
        super().__init__(g, rng)
        self.p = PERSONAS[persona]
        self.mem = memory              # what the player has learned in earlier games
        self.screen = ModelScreen()
        self.lines = [''] * 24
        self.beast_skip = 0
        self.hopeless, self.escape_tried = 0, set()
        self.rest_rule, self.eat_below, self.buy = False, self.p['eat'], self.p['tricks']

    def known(self, l, r, c):
        g = self.g
        if not (1 <= r <= 16 and 1 <= c <= 32):
            return '!'
        if l != g.w(M.LEVEL):
            return None
        if (r, c) in self.blocked[l]:
            return '!'
        if (r, c) == (g.w(M.ROW), g.w(M.COL)):
            return ch(g.pcell())
        if r == 1 and c == 1:
            return '-'
        line = self.lines[r]
        s = line[2 * c] if 2 * c < len(line) else ' '
        if s == ' ':
            rad = g.lantern_radius
            if g.b(M.LANTERN) and abs(r - g.w(M.ROW)) <= rad and abs(c - g.w(M.COL)) <= rad:
                return ' '            # lit and empty: a black hole
            return None
        return s

    def choose(self, msgs):
        g, p, mem = self.g, self.p, self.mem
        if 'ЗАЩИЩАЙТЕСЬ' in msgs:
            mem['bites'] += 1
        knows_fight = p['learn_bites'] == 0 or mem['bites'] >= p['learn_bites'] or mem['knows_fight']
        if knows_fight:
            mem['knows_fight'] = True
        if 'ОТДОХНУТЬ-БЫ' in msgs:
            mem['saw_tired'] += 1
        here = ch(g.pcell())
        bp = self.backpack()
        l, row, col = g.w(M.LEVEL), g.w(M.ROW), g.w(M.COL)
        if 'Н Е Л Ь З Я' in msgs and self.last_move:      # a bump, whichever move caused it
            self.blocked[l].add((row + self.last_move[0], col + self.last_move[1]))
        self.last_move = None
        beast_near = any(x in msgs for x in ('З В Е Р Ь', 'СЕЙЧАС ОН ВАМ', 'ЗАЩИЩАЙТЕСЬ')) or here in 'DEFGIKLMNOPQRSUVWXYZ'
        # the human's own ways, before the careful player's
        if beast_near and not g.b(M.FIGHT):
            forget = p['forget'] / (4 if 'fightmark' in getattr(g, 'tw', ()) else 1)
            if not knows_fight or self.beast_skip or self.rng.random() < forget:
                self.beast_skip = 1 if knows_fight else 0
                return self.step_somewhere(msgs)
        self.beast_skip = 0
        rest_due = 'ОТДОХНУТЬ-БЫ' in msgs
        if p['rest'] == 'learn' and mem['saw_tired'] < 2:
            rest_due = False             # the first warning goes unheeded
        if p['rest'] == 'predict':
            rest_due = rest_due or g.w(M.FATIGUE) + g.w(M.HARM) > 200
        if rest_due:
            return '0'
        if self.hopeless > p['stuck_wait'] and here not in '"\'':
            # nowhere left to go: the wand and the whistle (unknown kinds), then the genie
            for key, items, pend in (('W', '/\\', []), ('S', '?', []), ('U', None, ['Y'])):
                if key in self.escape_tried or not p['tricks'] and key != 'U':
                    continue
                if items is None and g.b(M.BALL) or items is not None and not any(x in bp for x in items):
                    continue
                self.escape_tried.add(key)
                self.pending = pend
                self.log['escape ' + key] += 1
                return key
            self.hopeless, self.escape_tried = 0, set()
        if here in '"\'' and not p['tricks']:
            self.log['patch'] += 1
            self.stuck_in_patch += 1
            if self.stuck_in_patch > 40 and not g.b(M.BALL):
                self.stuck_in_patch = 0
                self.pending = ['Y']
                return 'U'               # after a while even a novice calls the genie
            return self.step_somewhere(msgs)
        if p['junk'] and here not in USEFUL and here not in '.!-#%"\' @DEFGIKLMNOPQRSUVWXYZ' and bp.count('.') >= 2 \
                and not self.taken.get((g.w(M.LEVEL), g.w(M.ROW), g.w(M.COL))) and self.rng.random() < p['junk']:
            self.taken[(g.w(M.LEVEL), g.w(M.ROW), g.w(M.COL))] = True
            return 'T'
        if self.rng.random() < p['noise']:
            return self.step_somewhere(msgs)
        k = super().choose(msgs)
        if self.no_way:
            self.hopeless += 1
        elif self.no_way is False:
            self.hopeless, self.escape_tried = 0, set()
        return k

    def step_somewhere(self, msgs):
        g = self.g
        l, row, col = g.w(M.LEVEL), g.w(M.ROW), g.w(M.COL)
        opts = [d for d in MOVES if self.known(l, row + d[0], col + d[1]) not in WALLS]
        d = self.rng.choice(opts or list(MOVES))
        self.last_move = d
        return MOVES[d]

    def play(self, limit=5000):
        g, p = self.g, self.p
        self.taken, self.tried, self.last_move, self.patch_tries = {}, {}, None, {}
        self.energy, self.last_key, self.stuck_in_patch = collections.Counter(), None, 0
        self.genie_calls = 0
        gen = g.run()
        state = next(gen)
        turns, deepest, ball_turn, shallowest = 0, 0, None, 9
        last_progress, longest_dry, seen_cells = 0, 0, 0
        stuck_turns = 0
        hist = collections.deque(maxlen=4)
        result = None
        e_before, last_key = g.w(M.ENERGY), None
        while state != 'end':
            de = g.w(M.ENERGY) - e_before
            if de:
                self.energy[self.energy_source(text(g.out), last_key, de)] += de
            out = bytes(g.out)
            self.screen.feed(out)
            self.lines = [l.ljust(80) for l in (self.screen.lines() + [''] * 24)[:24]]
            msgs = text(out)
            hist.append(msgs)
            g.out.clear()
            # progress, as a player feels it
            progressed = False
            if g.w(M.LEVEL) > deepest:
                deepest, progressed = g.w(M.LEVEL), True
            if g.b(M.BALL) and ball_turn is None:
                ball_turn, progressed, shallowest = turns, True, g.w(M.LEVEL)
            if g.b(M.BALL) and g.w(M.LEVEL) < shallowest:
                shallowest, progressed = g.w(M.LEVEL), True      # on the way home
            if any(x in msgs for x in ('БЕРЕМ', 'ГОТОВ!', 'СПАСИБО', 'ТАМ!', 'ЧУВСТВУЕТЕ')):
                progressed = True
            cells = sum(1 for r in range(1, 17) for c in range(1, 33) if self.lines[r][2 * c] != ' ')
            if cells >= seen_cells + 25:
                seen_cells, progressed = cells, True
            elif cells < seen_cells - 50:
                seen_cells = cells           # another level
            if progressed:
                longest_dry = max(longest_dry, turns - last_progress)
                last_progress = turns
            if ch(g.pcell()) in '"\'':
                stuck_turns += 1
            if turns - last_progress > p['patience'] or turns >= limit:
                result = 'gave up'
                longest_dry = max(longest_dry, turns - last_progress)
                break
            k = self.choose(msgs)
            if k == 'U':
                self.genie_calls += 1
            e_before, last_key = g.w(M.ENERGY), k
            state = self.gen_send(gen, k)
            turns += 1
        msgs = text(g.out)
        de = g.w(M.ENERGY) - e_before
        if de and result is None:
            self.energy[self.energy_source(msgs, last_key, de)] += de
        if result is None:
            result = 'won' if 'ВЕРНУЛИСЬ' in msgs else 'died' if 'ЖЕРТВОЙ' in msgs else 'quit'
        cause = None
        if result == 'died':
            last = ' '.join(hist) + msgs
            for name, key in (('genie', 'ВЛИП'), ('jelly', 'ВЕДЬМИН'), ('cold hand', 'ХОЛОДНАЯ'), ('bitten', 'ЗАЩИЩАЙТЕСЬ'),
                              ('black hole', 'ЧЕРНАЯ ДЫРА'), ('a bad bundle', 'ТЬФУ'), ('tired', 'ОТДОХНУТЬ')):
                if key in last:
                    cause = name
                    break
            cause = cause or 'starved'
        return dict(result=result, cause=cause, turns=turns, deepest=deepest, ball=ball_turn is not None,
                    dry=longest_dry, stuck=stuck_turns, genie=self.genie_calls, energy=dict(self.energy), kills=g.seen.get('ГОТОВ!', 0), bites=g.seen.get('ЗАЩИЩАЙТЕСЬ ЖЕ!!!', 0))

    @staticmethod
    def energy_source(msgs, key, de):
        if key == 'U':
            return 'genie'
        found = [name for name, m in (('jelly', 'ВЕДЬМИН'), ('cold hand', 'ХОЛОДНАЯ'), ('bitten', 'ЗАЩИЩАЙТЕСЬ'),
                                      ('black hole', 'ЧЕРНАЯ ДЫРА'), ('bundle', 'НЕДУРСТВЕННО'), ('bundle', 'ТЬФУ'),
                                      ('food', 'СПАСИБО'), ('bottle', 'ПРИЛИВ СИЛ'), ('kill', 'ГОТОВ!'), ('wall broken', 'НАПРАВЛЕНИЕ'))
                 if m in msgs]
        if found:
            return found[0]
        return ('ladder up' if key == '.' else 'genie' if key == 'U' else 'tired (-3)' if de == -3 else
                'weight (-1)' if de == -1 else 'other')

    def gen_send(self, gen, k):
        state = gen.send(ord(k))
        while state == 'key':
            state = gen.send(ord(self.answer(text(self.g.out))))
        return state


def session(args):
    """one person sitting down to play: up to `games` games, stops when won or fed up"""
    seed, persona, games, tweaks, until_win = args
    rng = random.Random(seed)
    mem = collections.Counter()
    played, fed_up = [], 0
    for n in range(games):
        g = Variant(rng.randrange(65536), rng.randrange(2501), tweaks, random.Random(rng.random()))
        r = Human(g, random.Random(rng.random()), persona, mem).play()
        played.append(r)
        if r['result'] == 'won':
            break
        unfair = r['result'] == 'gave up' or r['cause'] in ('jelly', 'cold hand') and 'jelly' not in tweaks or r['turns'] < 150
        fed_up += 1 if unfair else 0
        if not until_win and fed_up >= 3:
            break
    return played


# Feelings, as game design usually reads them: a win is the best thing; deaths you can't
# see coming (hidden jelly, cold hands in the dark, dying in the first minutes) and
# long stretches where nothing happens drive people away; a death you understand
# (you forgot F, you starved) is accepted if progress was made.
def report(name, sessions):
    games = [g for s in sessions for g in s]
    n = len(games)
    res = collections.Counter(g['result'] for g in games)
    died = [g for g in games if g['result'] == 'died']
    causes = collections.Counter(g['cause'] for g in died)
    unfair = sum(1 for g in died if g['cause'] in ('jelly', 'cold hand'))
    won_sessions = sum(1 for s in sessions if any(g['result'] == 'won' for g in s))
    mins = sorted(g['turns'] * SECONDS_PER_TURN / 60 for g in games)
    to_win = [sum(g['turns'] for g in s) * SECONDS_PER_TURN / 3600 for s in sessions if any(g['result'] == 'won' for g in s)]
    happy = engaged = frustrated = 0
    for s in sessions:
        if any(g['result'] == 'won' for g in s):
            happy += 1
        elif max(g['deepest'] for g in s) >= 5 and sum(1 for g in s if g['result'] == 'gave up' or g['cause'] in ('jelly', 'cold hand') or g['turns'] < 150) <= 1:
            engaged += 1
        else:
            frustrated += 1
    S = len(sessions)
    print('== %s: %d sessions, %d games' % (name, S, n))
    print('   sessions with a win: %d%% (happy) | no win but real progress, fair deaths: %d%% (engaged) | frustrated: %d%%'
          % (100 * happy / S, 100 * engaged / S, 100 * frustrated / S))
    print('   games: won %d%%, died %d%%, gave up (nothing happening) %d%%; a game lasts %d min (median), %d-%d (quartiles)'
          % (100 * res['won'] / n, 100 * res['died'] / n, 100 * res['gave up'] / n, mins[n // 2], mins[n // 4], mins[3 * n // 4]))
    print('   deaths: %s; unseen causes %d%%' % (', '.join('%s %d' % kv for kv in causes.most_common()), 100 * unfair / max(1, len(died))))
    print('   deepest level per game: %s; got the ball in %d%% of games' % (
        ' '.join('%d:%d' % kv for kv in sorted(collections.Counter(g['deepest'] for g in games).items())), 100 * sum(g['ball'] for g in games) / n))
    print('   longest stretch with nothing happening: median %d turns; stuck in a mosquito patch in %d%% of games'
          % (sorted(g['dry'] for g in games)[n // 2], 100 * sum(g['stuck'] > 20 for g in games) / n))
    tot = collections.Counter()
    for g in games:
        tot.update(g['energy'])
    print('   energy per game: %s' % ', '.join('%s %+.1f' % (k, v / n) for k, v in sorted(tot.items(), key=lambda kv: kv[1])))
    print('   genie called in %d%% of games (%.1f times per game)' % (100 * sum(g['genie'] > 0 for g in games) / n, sum(g['genie'] for g in games) / n))
    if to_win:
        print('   time played until the first win (sessions that won): median %.1f h' % sorted(to_win)[len(to_win) // 2])
    return dict(happy=happy / S, engaged=engaged / S, frustrated=frustrated / S, win=res['won'] / n)


def main():
    args = sys.argv[1:]
    persona, sessions, games, tweaks, seed, until_win, name = 'informed', 40, 5, [], 1, False, None
    while args:
        a = args.pop(0)
        if a == '--persona': persona = args.pop(0)
        elif a == '--sessions': sessions = int(args.pop(0))
        elif a == '--games': games = int(args.pop(0))
        elif a == '--tweaks': tweaks += [t for t in args.pop(0).split(',') if t]
        elif a == '--difficulty':
            d = args.pop(0)
            tweaks += sorted(DIFFICULTY[d])
            name = d
        elif a == '--seed': seed = int(args.pop(0))
        elif a == '--until-win': until_win = True
    jobs = [(seed * 100000 + i, persona, games, set(tweaks), until_win) for i in range(sessions)]
    with multiprocessing.Pool(2) as pool:
        res = pool.map(session, jobs)
    report('%s, %s' % (persona, name and '-d ' + name or '+'.join(tweaks) or 'original rules'), res)


if __name__ == '__main__':
    main()
