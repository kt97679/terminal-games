#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""Reference model of STALK (БРОДЯГА, 1989), written from the disassembly.

The game's globals are kept in a byte array laid out as in the original
(offsets from R5), so that the model can be compared with the original's
memory, and the model writes the same bytes to the terminal. Addresses in
the comments are those of the original code.

Use: g = Game(seed_hi, seed_lo); run = g.run(); then run.send(key) each time
the model yields 'key' (it yields 'cmd' when it waits for a command, 'end'
when the game is over).

Game(hi, lo, 'fair') and Game(hi, lo, 'easy') are the easier levels of stalk.sh -d
(not in the original): fair starts with a magic pick and 50 energy, holds up to 99,
and says ОТДОХНУТЬ-БЫ in time; easy also lets the lantern show witch's jelly and
light 5x5. The score line then ends with the difficulty's name.
"""
import json, os
from fractions import Fraction as F

R5 = 0o60016
HERE = os.path.dirname(os.path.abspath(__file__))
STR = {k: tuple(v) for k, v in json.load(open(os.path.join(HERE, 'strings.json'))).items()}
IMAGE = open(os.path.join(HERE, 'STALK.MEM'), 'rb').read()

# globals (offsets from R5)
GAME, WEIGHT, LEVEL, NR, NC, ROW, COL, I, J, T22, T24 = 0, 2, 4, 6, 0o10, 0o12, 0o14, 0o16, 0o20, 0o22, 0o24
FATIGUE, HARM, BATT, OLDROW, OLDCOL, DRUNK, SEEDHI, SEEDLO = 0o26, 0o30, 0o32, 0o34, 0o36, 0o40, 0o42, 0o44
BALL, LANTERN, FIGHT, FIELD, TMP52, KEY, UNDER, OLDUNDER = 0o46, 0o47, 0o50, 0o51, 0o52, 0o53, 0o54, 0o55
RATING, ENERGY, WEAPON, ARMOUR, BANK = 0o56, 0o60, 0o62, 0o64, 0o66
PCELL, NCELL, PATTR, NATTR = 0o11070, 0o11072, 0o33074, 0o33076
BP, BPATTR, CH, CHATTR, CHROW, CHCOL, DIRTY, TITLE = 0o33077, 0o33104, 0o33121, 0o33124, 0o33134, 0o33144, 0o33156, 0o33160
SIZE = 0o33220


def trunc24(v):
    if v == 0:
        return v
    s = -1 if v < 0 else 1
    v = abs(v)
    e = 0
    while v >= 2 ** 24:
        v /= 2
        e += 1
    while v < 2 ** 23:
        v *= 2
        e -= 1
    return s * F(int(v)) * F(2) ** e


def s16(v):
    v &= 0xffff
    return v - 0x10000 if v & 0x8000 else v


class GameOver(Exception):
    pass


DIFFICULTIES = ('original', 'fair', 'easy')


class Game:
    def __init__(self, hi, lo, difficulty='original'):
        assert difficulty in DIFFICULTIES
        self.difficulty = difficulty
        easier = difficulty != 'original'
        # the rules the easier levels change (each one can be set on its own, for experiments)
        self.start_energy = 50 if easier else 25
        self.energy_cap = 99 if easier else 50
        self.start_pick = easier          # a magic pick in backpack slot 4 of the first dungeon
        self.early_rest = easier          # ОТДОХНУТЬ-БЫ also when the next turn would cost energy
        self.show_jelly = difficulty == 'easy'
        self.lantern_radius = 2 if difficulty == 'easy' else 1
        self.mem = bytearray(65536)   # offsets from R5, modulo 2^16
        self.out = bytearray()
        self.wild = None              # where the original would write outside its globals
        self.seen = {}                # messages written, for test coverage
        self.setw(SEEDHI, hi)
        self.setw(SEEDLO, lo)
        self.setw(GAME, 1)

    # ---------------------------------------------------------------- memory
    def b(self, o):
        return self.mem[o]

    def setb(self, o, v):
        self.mem[o] = v & 0xff

    def w(self, o):
        return s16(self.mem[o] | self.mem[o + 1] << 8)

    def setw(self, o, v):
        o &= 0xffff
        if o >= SIZE and self.wild is None:
            self.wild = 'writes a word at R5+%o' % o
        v &= 0xffff
        self.mem[o], self.mem[o + 1] = v & 0xff, v >> 8

    def add(self, o, v):
        self.setw(o, self.w(o) + v)

    @staticmethod
    def mo(l, r, c):      # map byte
        return 0o27 + ((l & 0xff) << 9) + (r << 5) + c & 0xffff

    @staticmethod
    def ao(l, r, c):      # attribute word
        return 0o10772 + ((l & 0xff) << 10) + (r << 6) + (c << 1) & 0xffff

    def map(self, l, r, c):
        o = self.mo(l, r, c)
        if o >= SIZE and self.wild is None:
            self.wild = 'reads the map at level %d row %d col %d' % (l, r, c)
        return self.mem[o]

    def setmap(self, l, r, c, v):
        o = self.mo(l, r, c)
        if not 0o70 <= o < 0o11070 and self.wild is None:
            self.wild = 'writes the map at level %d row %d col %d' % (l, r, c)
        self.mem[o] = v & 0xff

    def ptr(self, p):     # a pointer global as an offset
        return (self.w(p) - R5) & 0xffff

    def pcell(self):
        return self.mem[self.ptr(PCELL)]

    def set_pcell(self, v):
        self.mem[self.ptr(PCELL)] = v & 0xff

    def ncell(self):
        return self.mem[self.ptr(NCELL)]

    def set_ncell(self, v):
        self.mem[self.ptr(NCELL)] = v & 0xff

    def pattr(self):
        return self.w(self.ptr(PATTR))

    def set_pattr(self, v):
        self.setw(self.ptr(PATTR), v)

    def nattr(self):
        return self.w(self.ptr(NATTR))

    def set_nattr(self, v):
        self.setw(self.ptr(NATTR), v)

    def point_player(self):
        l, r, c = self.w(LEVEL), self.w(ROW), self.w(COL)
        self.setw(PCELL, R5 + self.mo(l, r, c))
        self.setw(PATTR, R5 + self.ao(l, r, c))

    def point_neighbour(self):
        l, r, c = self.w(LEVEL), self.w(NR), self.w(NC)
        self.setw(NCELL, R5 + self.mo(l, r, c))
        self.setw(NATTR, R5 + self.ao(l, r, c))

    # ---------------------------------------------------------------- random
    def random(self):
        """runtime 050232"""
        hi, lo = self.mem[SEEDHI] | self.mem[SEEDHI + 1] << 8, self.mem[SEEDLO] | self.mem[SEEDLO + 1] << 8
        if lo == 0:
            hi, lo = (hi + 1) & 0xffff, 3
        else:
            x = (hi << 16 | lo) * 65539 & 0x7fffffff
            hi, lo = x >> 16, x & 0xffff
        self.setw(SEEDHI, hi)
        self.setw(SEEDLO, lo)
        return trunc24(F(hi << 16 | lo, 2 ** 31))

    def rnd(self, a, b):
        """001046: round(a + (b - a) * random)"""
        r = self.random()
        s = trunc24(trunc24((b - a) * r) + a)
        return int(s + F(1, 2) if s >= 0 else s - F(1, 2))

    # ---------------------------------------------------------------- output
    def put(self, *bs):
        for x in bs:
            self.out.append(x & 0x7f)

    def m(self, text, ln=False):
        self.seen[text] = self.seen.get(text, 0) + 1
        a, n = STR[text]
        self.out += IMAGE[a:a + n]
        if ln:
            self.writeln()

    def writeln(self):
        self.out += b'\r\n'

    def putc(self, ch, width=0):
        if width > 1:
            self.out += b' ' * (width - 1)
        self.put(ch if isinstance(ch, int) else ord(ch))

    def write_int(self, v, width):
        s = str(s16(v)).encode()
        if width == 0:
            width = 13
        self.out += b' ' * max(0, width - len(s)) + s

    def gotoxy(self, r, c):          # 001216
        self.put(27, ord('Y'), r + 32, c + c + 32)

    def clear_messages(self):        # 001320
        self.gotoxy(16, 0)
        for _ in range(7):
            self.put(10, 27, ord('K'))
        self.gotoxy(17, 0)

    def beep(self):
        self.put(7)

    # ---------------------------------------------------------------- the game
    def readkey(self, what='key'):
        k = yield what
        self.setb(KEY, k)
        return k

    def run(self):
        while True:
            yield from self.new_dungeon()
            try:
                while True:
                    yield from self.turn()
            except NextDungeon:
                self.add(GAME, 1)
                self.add(RATING, 50)
            except GameOver:
                break
        yield 'end'

    def new_dungeon(self):           # 006650
        self.put(27, ord('H'), 27, ord('J'))
        self.gotoxy(10, 1)
        sw, w = self.setw, self.w
        for l in range(9):
            sw(LEVEL, l)
            a = self.rnd(0, 0o130)
            sw(T22, a)
            for c in range(1, 33):
                sw(J, c)
                self.setmap(l, 1, c, ord('-'))
            sw(J, 33)
            for r in range(2, 16):
                sw(I, r)
                self.setmap(l, r, 1, ord('!'))
                for c in range(2, 32):
                    sw(J, c)
                    self.setmap(l, r, c, ord('.'))
                    self.setw(self.ao(l, r, c), a)
                sw(J, 32)
                self.setmap(l, r, 32, ord('!'))
            sw(I, 16)
            for c in range(1, 33):
                sw(J, c)
                self.setmap(l, 16, c, ord('-'))
            sw(J, 33)
        sw(LEVEL, 9)
        self.m('   ДЛЯ ПОДСКАЗКИ НАЖИМАЙТЕ "H" ', True)
        for l in range(1, 9):              # horizontal walls
            sw(LEVEL, l)
            sw(I, self.rnd(2, 7))
            while w(I) < 16:
                sw(T22, 2)
                sw(T24, self.rnd(1, 7))
                while w(T24) < 32:
                    for c in range(w(T22), w(T24) + 1):
                        sw(J, c)
                        self.setmap(l, w(I), c, ord('-'))
                    sw(J, max(w(T22), w(T24) + 1))
                    sw(T22, self.rnd(1, 5) + w(T24))
                    sw(T24, self.rnd(3, 10) + w(T24))
                sw(I, self.rnd(0, 7) + w(I))
        sw(LEVEL, 9)
        self.put(13)
        self.m('\t\tТЕМНЫЙ  КОРИДОР ...     ')
        for l in range(1, 9):              # vertical walls
            sw(LEVEL, l)
            sw(J, self.rnd(2, 7))
            while w(J) < 32:
                sw(T22, 2)
                sw(T24, self.rnd(1, 7))
                while w(T24) < 16:
                    for r in range(w(T22), w(T24) + 1):
                        sw(I, r)
                        c = w(J)
                        self.setmap(l, r, c, ord('!') if self.map(l, r, c) == ord('.') else ord('#'))
                    sw(I, max(w(T22), w(T24) + 1))
                    sw(T22, self.rnd(1, 5) + w(T24))
                    sw(T24, self.rnd(2, 7) + w(T24))
                sw(J, self.rnd(2, 5) + w(J))
        sw(LEVEL, 9)
        self.put(13)
        self.m('\t\tС К Е Л Е Т Ы . . .   ')
        for j in range(1, w(GAME) + 1):
            sw(J, j)
            for ch in range(0o40, 0o200):
                sw(I, ch)
                sw(LEVEL, self.rnd(0, 8))
                self.place(ch)
            sw(I, 0o200)
        sw(J, w(GAME) + 1)
        self.put(13)
        self.m('\tА-А-А-А-А-А-А-А-А-А-А-А-А . . . . . . .')
        for l in range(9):
            self.setw(LEVEL, l)
            for ch in b'^*%':
                self.place(ch)
        self.setw(LEVEL, 8)
        self.place(ord('%'))
        self.place(ord(','))
        if self.w(GAME) == 1:
            for i in range(1, 7):
                self.setb(BP + i, ord('.'))
            self.setb(BP + 1, ord(']'))
            self.setb(BP + 2, ord('('))
            self.setb(BP + 3, ord('<'))
            if self.start_pick:
                self.setb(BP + 4, ord(','))
            for i in range(1, 6):
                self.setw(0o54 + 2 * i, 0)
            self.setw(I, 6)
            self.setw(ENERGY, self.start_energy)
            for o in (LANTERN, FIELD, FIGHT):
                self.setb(o, 0)
            self.setw(DRUNK, 0)
            self.setw(BATT, 400)
            self.setw(FATIGUE, 0)
            self.setb(DIRTY, 1)
        for i in range(1, 7):
            self.setw(BPATTR + 2 * i, self.rnd(0, 0o17777) & ~0o2000)
        self.setb(BALL, 0)
        for i in range(1, 5):
            self.setb(CH + i, ord(' '))
        self.setw(I, 5)
        self.setw(LEVEL, 0)
        yield from self.level_change(ord('J'))
        self.clear_messages()
        self.m('ПРОГНИВШИЙ ПОЛ ПРОВАЛИЛСЯ...')
        self.setw(WEIGHT, 0)
        self.setw(ROW, 2)
        self.setw(COL, 2)
        self.setw(HARM, 1)

    def place(self, ch):             # 005702
        r = self.rnd(2, 15)
        self.setw(ROW, r)
        c = self.rnd(2, 31)
        self.setw(COL, c)
        l = self.w(LEVEL)
        self.setmap(l, r, c, ch)
        self.setw(self.ao(l, r, c), self.rnd(0, 0o77777) & ~0o100)

    # ------------------------------------------------------------ one turn
    def turn(self):                  # 012266
        if getattr(self, 'patch', None):
            self.patch(self.mem)
            self.patch = None
        self.point_player()
        yield from self.look_around()
        self.draw_player()
        self.draw_panel()
        self.gotoxy(0, 0)
        k = yield from self.readkey('cmd')
        self.clear_messages()
        yield from self.command(k)
        yield from self.end_of_turn()

    def own(self):
        return self.w(I) == 0 and self.w(J) == 0

    def look_around(self):           # 012422: the 3x3 cells, row by row
        self.setw(I, -1)
        while self.w(I) <= 1:
            self.setw(J, -1)
            while self.w(J) <= 1:
                self.setw(NR, self.w(ROW) + self.w(I))
                self.setw(NC, self.w(COL) + self.w(J))
                self.point_neighbour()
                yield from self.cell(self.ncell())
                self.add(J, 1)
            self.add(I, 1)

    def cell(self, ch):              # case table at 017452
        c = chr(ch) if ch < 0x60 else bytes([ch | 0x80]).decode('koi8-r')
        own = self.own()
        if not 0o40 <= ch <= 0o176:
            c = '_'
        if c == '%':
            self.m('ЛЕСТНИЦА.')
        elif c == '*':
            self.m('ЗОЛОТО.')
        elif c == ',':
            if self.w(LEVEL) == 8:
                self.m('ЗОЛОТОЙ ШАР!!!')
                self.setb(BALL, 1)
            else:
                self.m('ВОЛШЕБНАЯ КИРКА.')
        elif c in '$+':
            self.m('ПУЗЫРЕК С НАДПИСЬЮ "DRINK ME!"', True)
        elif c == ' ':
            self.m('ЧЕРНАЯ ДЫРА', True)
            if own:
                if self.b(BALL):
                    if self.w(LEVEL) > 0:
                        self.add(LEVEL, -1)
                elif self.w(LEVEL) < 8:
                    self.add(LEVEL, 1)
                self.add(ENERGY, -3)
                self.add(HARM, 7)
                yield from self.level_change(ord('J'))
                self.m('ОЙ, КАК БОЛЬНО!...', True)
        elif c == '=':
            self.m('КОЛЬЦО.')
        elif c == '^':
            if own:
                self.m('ВЕДЬМИН СТУДЕНЬ!', True)
                self.add(ENERGY, -self.rnd(3, 15))
                self.add(HARM, self.rnd(0, 5))
                self.set_nattr(4)
        elif c == '#':
            if own:
                self.set_pcell(ord('!') if self.rnd(1, 2) == 1 else ord('-'))
        elif c in '()':
            self.m('ДОСПЕХИ.')
        elif c in '[]':
            self.m('ОРУЖИЕ.')
        elif c == '?':
            self.m('СВИСТОК.')
        elif c in ':;':
            self.m('ЕДА!!!')
        elif c in '/\\':
            self.m('"ВП".')
        elif c in '<>':
            self.m('БАТАРЕИ.')
        elif c in '"\'':
            self.m('КОМАРИНАЯ ПЛЕШЬ', True)
            self.setw(ROW, self.w(NR))
            self.setw(COL, self.w(NC))
            self.point_player()
            if self.b(BALL):
                self.set_pcell(ord('.'))
        elif c == '&':
            self.m('ПАПИРУС.')
        elif c in 'CHJT':
            self.beep()
            self.m('ХОЛОДНАЯ, СКОЛЬЗКАЯ РУКА СХВАТИЛА ВАС ЗА ГОРЛО...', True)
            self.add(ENERGY, -self.rnd(2, 8))
            self.set_ncell(ord('.'))
        elif c in 'DEFGIKLMNOPQRSUVWXYZ':
            if own:
                self.monster_here()
            else:
                self.monster_near(self.w(LEVEL), self.w(NR), self.w(NC))
        elif c in '023456789Шщ' or ch in (0o173, 0o175):
            if own:
                t = self.rnd(-7, 7)
                self.setw(T22, t)
                self.add(ENERGY, t)
                if t > 0:
                    self.m('НЕДУРСТВЕННО!', True)
                    self.set_pcell(0o172)
                else:
                    self.m('ТЬФУ...', True)
                    self.set_ncell(0o171)
            else:
                self.m('СВЕРТОК. С"ЕДИМ?', True)
        elif c in '!-.':
            pass
        elif c in '1AB':
            self.m('БРОДЯЧИЙ ТОРГОВЫЙ АВТОМАТ', True)
        elif c == '@':
            self.m('ПРИЗРАК.')
            t = self.find(ord('.'), ord('.'))
            self.setw(T22, t)
            if t < 7:
                self.add(HARM, 1)
            self.setb(BP + t, ord('@'))
        elif c in JUNK:
            text, ln = JUNK[c]
            self.m(text, ln)
        else:                        # 017302: a bag
            if own:
                self.set_pcell(self.rnd(0o40, 0o176))
                self.set_pattr(self.rnd(1, 0o17777))
            else:
                self.m('МЕШОК С НАДПИСЬЮ "TAKE ME!"', True)

    def monster_here(self):          # 014440
        if self.pattr() & 6 == 0:
            self.set_nattr(self.nattr() | 6)
            self.m('НУ, СЕЙЧАС ОН ВАМ ПОКАЖЕТ...', True)
        elif self.nattr() & 6 == 2:  # it runs away
            r = self.rnd(1, 3) - 2 + self.w(ROW)
            self.setw(T22, r)
            c = self.rnd(1, 3) - 2 + self.w(COL)
            self.setw(T24, c)
            if chr(self.map(self.w(LEVEL), r, c)) not in '!-':
                self.setb(KEY, self.pcell())
                self.set_pcell(ord('.'))
                self.setmap(self.w(LEVEL), r, c, self.b(KEY))
                self.setw(self.ao(self.w(LEVEL), r, c), self.pattr())
        elif not self.b(FIELD):
            if not self.b(FIGHT):    # it bites
                if self.w(ARMOUR) > 1:
                    self.add(ARMOUR, -self.rnd(2, 15))
                else:
                    self.add(ENERGY, -self.rnd(2, 15))
                self.beep()
                self.m('ЗАЩИЩАЙТЕСЬ ЖЕ!!!', True)
            else:                    # you kill it
                self.add(WEAPON, -self.rnd(2, 11))
                self.add(ARMOUR, -2)
                self.setb(FIGHT, 0)
                self.setb(UNDER, ord('.'))
                self.beep()
                self.m('ГОТОВ!', True)
                self.add(RATING, 10)
                if self.w(ARMOUR) < 0:
                    self.add(ENERGY, self.w(ARMOUR))
                    self.setw(ARMOUR, 0)
                if self.w(WEAPON) < 0:
                    self.add(RATING, self.w(WEAPON))
                    self.setw(WEAPON, 0)
                self.setw(I, 1)      # the scan's own row counter, as in the original
                while self.b(CH + self.w(I)) != self.pcell() and self.w(I) < 4:
                    self.add(I, 1)
                self.setb(CH + self.w(I), ord(' '))
                self.set_pcell(0o155)

    def monster_near(self, l, r, c):  # 002574
        ch, a = self.map(l, r, c), self.w(self.ao(l, r, c))
        self.m('З В Е Р Ь !', True)
        if a & 4 and ch not in (self.b(CH + 1), self.b(CH + 2), self.b(CH + 3)):
            self.setw(I, 0)
            self.setw(J, 1)
            while self.w(J) <= 3:
                self.add(I, 1)
                if self.b(CH + self.w(I)) == ord(' '):
                    break
                self.add(J, 1)
            i = self.w(I)
            self.setb(CH + i, ch)
            self.setw(CHATTR + 2 * i, a)
            self.setw(CHROW + 2 * i, r)
            self.setw(CHCOL + 2 * i, c)

    def find(self, a, b):            # 002332: first backpack slot with a or b, 7 if none
        i = 1
        while self.b(BP + i) != a and self.b(BP + i) != b and i < 7:
            i += 1
        self.setb(DIRTY, 1)
        return i

    def draw_player(self):           # 017774
        self.setb(UNDER, self.pcell())
        self.set_pcell(ord('@'))
        if self.b(LANTERN):
            self.lantern_view(self.w(LEVEL), self.w(ROW), self.w(COL))
        else:
            self.gotoxy(self.w(ROW), self.w(COL))
            self.putc('@')
            self.set_pattr(self.pattr() | 0o100)
            self.gotoxy(self.w(OLDROW), self.w(OLDCOL))
            self.putc(self.b(OLDUNDER))
        self.set_pcell(self.b(UNDER))
        self.setw(OLDROW, self.w(ROW))
        self.setw(OLDCOL, self.w(COL))
        self.setb(OLDUNDER, self.b(UNDER))

    def lantern_view(self, l, row, col):   # 001460
        rad = self.lantern_radius
        for di in range(-rad, rad + 1):
            for dj in range(-rad, rad + 1):
                r, c = row + di, col + dj
                if rad > 1 and not (1 <= r <= 16 and 1 <= c <= 32):
                    continue                       # the 5x5 lantern (easy) stops at the edge
                self.setw(T22, r)
                self.setw(T24, c)
                if self.map(l, r, c) == ord('^') and self.w(self.ao(l, r, c)) & 6 != 4 and not self.show_jelly:
                    self.gotoxy(r, c)
                    self.putc('.')
                else:
                    self.setw(self.ao(l, r, c), self.w(self.ao(l, r, c)) | 0o100)
                    self.gotoxy(r, c)
                    self.putc(self.map(l, r, c))
        if rad > 1:                                # and leaves T22, T24 as the 3x3 does
            self.setw(T22, row + 1)
            self.setw(T24, col + 1)

    def draw_panel(self):            # 020166
        self.gotoxy(1, 0)
        self.write_int(self.w(LEVEL), 3)
        for i in range(1, 6):
            self.setw(I, i)
            self.gotoxy(i, 0o45)
            self.write_int(self.w(0o54 + 2 * i), 3)
            self.putc(' ')
        self.setw(I, 6)
        self.gotoxy(7, 0o45)
        self.write_int(self.w(HARM), 3)
        self.gotoxy(10, 0o41)
        if self.b(DIRTY):
            for i in range(1, 7):
                self.putc(self.b(BP + i), 2)
            self.setw(I, 7)
        self.setb(DIRTY, 0)

    def level_change(self, k):       # 003362
        self.setb(DIRTY, 1)
        if k != ord('J'):
            if self.pcell() != ord('%'):
                self.m(' БЕЗ ЛЕСТНИЦЫ?', True)
                return
            for i in range(1, 5):
                self.setb(CH + i, ord(' '))
            self.setw(I, 5)
            if k == ord('.') and self.w(LEVEL) != 0:
                self.add(LEVEL, -1)
                self.add(ENERGY, -2)
                self.add(RATING, 1)
            elif self.w(LEVEL) != 8:
                self.add(LEVEL, 1)
                self.add(RATING, 3)
            else:
                self.point_player()
                self.point_neighbour()
                return
        self.redraw()
        if False:
            yield

    def redraw(self):                # 004172
        self.put(27, ord('H'), 27)
        self.m('J\tПОДЗЕМЕЛЬЕ ')
        self.write_int(self.w(GAME), 0)
        a, n = 0o5164, 0o203
        self.out += IMAGE[a:a + n]
        for i in range(1, 6):
            self.gotoxy(i, 0o45)
            self.write_int(self.w(0o54 + 2 * i), 3)
            self.putc(' ')
        self.gotoxy(7, 0o45)
        self.write_int(self.w(HARM), 3)
        self.gotoxy(10, 0o41)
        for i in range(1, 7):
            self.putc(self.b(BP + i), 2)
        self.gotoxy(0, 0)
        l = self.w(LEVEL)
        for r in range(1, 17):
            for c in range(1, 33):
                if self.w(self.ao(l, r, c)) & 0o100:
                    self.gotoxy(r, c)
                    self.putc(self.map(l, r, c))
        self.setw(I, 17)
        self.setw(J, 33)
        self.clear_messages()

    def move(self, dr, dc):          # 005370
        l, r, c = self.w(LEVEL), self.w(ROW) + dr, self.w(COL) + dc
        if chr(self.map(l, r, c)) in '!-':
            self.m(' Н Е Л Ь З Я ! ! !', True)
        else:
            self.setw(ROW, r)
            self.setw(COL, c)
            self.point_player()

    # ------------------------------------------------------------ commands
    def command(self, k):            # case table at 035142
        moves = {'1': (1, -1), '2': (1, 0), '3': (1, 1), '4': (0, -1), '6': (0, 1),
                 '7': (-1, -1), '8': (-1, 0), '9': (-1, 1)}
        c = chr(k)
        if c in moves:
            self.move(*moves[c])
        elif c in '5.':
            yield from self.level_change(k)
        elif c == '0':
            self.setw(FATIGUE, 0)
        elif c == 'Q':
            self.drink()
        elif c == 'D':
            yield from self.drop()
        elif c == 'Z':
            i = self.find(ord('*'), ord('*'))
            self.setw(I, i)
            if i < 7:
                self.add(RATING, 1)
                self.add(HARM, -1)
                self.setb(BP + i, ord('.'))
                self.add(BANK, self.rnd(10, 70))
                self.m('ТАМ!', True)
            else:
                self.m('ГДЕ ЗОЛОТО-ТО?', True)
        elif c == 'S':
            self.whistle()
        elif c == 'E':
            i = self.find(ord(':'), ord(';'))
            self.setw(I, i)
            if i < 7:
                self.add(ENERGY, 18)
                self.setb(BP + i, ord('.'))
                self.add(HARM, -1)
                self.m('СПАСИБО!', True)
            else:
                self.m('ЕДА ЮК!', True)
        elif c == 'T':
            i = self.find(ord('.'), ord('.'))
            self.setw(I, i)
            if i < 7:
                if chr(self.pcell()) in '"\'':
                    self.m(' Н Е Л Ь З Я ! ! !', True)
                else:
                    self.m('БЕРЕМ', True)
                    self.add(HARM, 1)
                    self.setb(BP + i, self.pcell())
                    self.setw(BPATTR + 2 * i, self.pattr())
                    self.set_pcell(ord('.'))
            else:
                self.m('РЮКЗАК ПОЛОН', True)
        elif c == 'P':
            self.use(')', '(', ARMOUR, 11, 'ДОСПЕХИ НАДЕТЫ', 'НЕТУ', harm=False)
        elif c == 'M':
            self.use(']', '[', WEAPON, 15, 'ОРУЖИЕ ПРИГОТОВЛЕНО', 'НЕТУ!', harm=False)
        elif c == 'B':
            self.use('>', '<', None, 0, 'БАТАРЕИ ЗАМЕНЕНЫ', 'БАТАРЕЙ НЕТ', harm=True)
        elif c == 'L':
            if self.w(BATT) > 0:
                self.setb(LANTERN, 1)
                self.m('ФОНАРЬ ВКЛЮЧЕН', True)
            else:
                self.m('БАТАРЕИ СЕЛИ.НАДО БЫЛО ЭКОНОМИТЬ ... ', True)
        elif c == 'O':
            self.setb(LANTERN, 0)
            self.m('ФОНАРЬ ВЫКЛЮЧЕН', True)
        elif c == 'W':
            yield from self.wand()
        elif c in '/?':
            self.setb(TMP52, self.b(BP + 6))
            self.setw(J, self.w(BPATTR + 12))
            for i in range(1, 7):
                self.setb(BP + 7 - i, self.b(BP + 6 - i))
                self.setw(BPATTR + 2 * (7 - i), self.w(BPATTR + 2 * (6 - i)))
            self.setw(I, 7)
            self.setb(BP + 1, self.b(TMP52))
            self.setw(BPATTR + 2, self.w(J))
            self.setb(DIRTY, 1)
            self.m('ПЕРЕСТРОЙКА В РЮКЗАКЕ', True)
        elif c == 'F':
            self.setb(FIGHT, 1)
            self.m('У-Р-Р-Р-А-А ! ! !', True)
        elif c == 'N':
            self.put(27, ord('E'))
            for _ in range(19):
                self.put(0o22)
            while (yield from self.readkey()) != ord('P'):
                pass
            for _ in range(19):
                self.put(0o26)
            self.put(0o27)
            self.setw(I, 20)
        elif c == 'X':
            self.m('ЗАКОНЧИТЬ ИЗВОЛИТЕ? ')
            k2 = yield from self.readkey()
            if chr(k2) in 'DY':
                self.m('А ВЕДЬ ПРЕДУПРЕЖДАЛИ...', True)
                self.score()
        elif c == 'J':
            yield from self.level_change(ord('J'))
        elif c == 'R':
            self.read_papyrus()
        elif c == 'I':
            i = self.find(ord('='), ord('='))
            self.setw(I, i)
            if i < 7:
                if self.w(BPATTR + 2 * i) & 0o2000:
                    self.m('НА ЭТОЙ ШТУКЕ ЗАКЛЯТИЕ', True)
                else:
                    self.m('СИЛОВОЕ ПОЛЕ ВКЛЮЧЕНО!', True)
                    self.setb(FIELD, 1)
                    self.setb(BP + i, ord('.'))
            else:
                self.m('НЕТУ', True)
        elif c == 'V':
            if self.b(FIELD):
                i = self.find(ord('.'), ord('.'))
                self.setw(I, i)
                if i < 7:
                    self.setb(BP + i, ord('='))
                    self.setw(BPATTR + 2 * i, 0o2000)
                    self.setb(FIELD, 0)
                else:
                    self.m('РЮКЗАК ПОЛОН', True)
            else:
                self.m('КОЛЬЦА НЕТ', True)
        elif c == 'A':
            yield from self.buy()
        elif c == 'K':
            yield from self.pick()
        elif c == 'Y':
            if self.pattr() & 6 == 2 and ord('A') <= self.pcell() <= ord('Z'):
                self.set_pcell(ord(':'))
            else:
                self.m(' Н Е Л Ь З Я ! ! !', True)
        elif c == 'H':
            self.put(27, ord('H'), 27)
            a, n = 0o45016, 0o1376
            self.out += IMAGE[a:a + n]
            if (yield from self.readkey()) == 13:
                yield from self.readkey()
            a, n = 0o46416, 0o731
            self.out += IMAGE[a:a + n]
            if (yield from self.readkey()) == 13:
                yield from self.readkey()
            yield from self.level_change(ord('J'))
            self.add(RATING, -2)
        elif c == 'U':
            yield from self.genie()
        else:
            self.m('ЧТО-ЧТО?', True)

    def use(self, a, b, stat, amount, ok, none, harm):
        # P (035242), M (027742), B (030136): the item must not be cursed
        i = self.find(ord(b), ord(a)) if stat != ARMOUR else self.find(ord(a), ord(b))
        self.setw(I, i)
        if i < 7:
            if self.w(BPATTR + 2 * i) & 0o2000:
                self.m('НА ЭТОЙ ШТУКЕ ЗАКЛЯТИЕ', True)
            else:
                self.setb(BP + i, ord('.'))
                if stat is None:
                    self.add(HARM, -1)
                    self.setw(BATT, 400)
                else:
                    self.add(stat, amount)
                self.m(ok, True)
        else:
            self.m(none, True)

    def drink(self):                 # 021042
        i = self.find(ord('$'), ord('+'))
        self.setw(I, i)
        if i >= 7:
            self.m('ПИТЬ НЕЧЕГО', True)
            return
        self.setb(BP + i, ord('.'))
        self.add(HARM, -1)
        kind = self.w(BPATTR + 2 * i) & 6
        if kind == 0:                # everything shows, as nonsense
            self.scan_level(reveal=False)
        elif kind == 2:
            self.add(ENERGY, 20)
            self.setw(FATIGUE, 0)
            self.m('ЧУВСТВУЕТЕ ПРИЛИВ СИЛ?', True)
        elif kind == 4:              # the level shows as it is
            self.scan_level(reveal=True)
        else:
            self.setw(DRUNK, 20)
            self.m('ТРЕЗВОСТЬ-НОРМА НАШЕЙ ЖИЗНИ !', True)

    def scan_level(self, reveal):
        l = self.w(LEVEL)
        for r in range(2, 16):
            self.setw(I, r)
            for c in range(2, 32):
                self.setw(J, c)
                ch = self.map(l, r, c)
                if ch == ord('.'):
                    continue
                self.gotoxy(r, c)
                if reveal:
                    self.putc(ch)
                    self.setw(self.ao(l, r, c), self.w(self.ao(l, r, c)) | 0o100)
                else:
                    self.setb(KEY, ch)
                    if chr(ch) not in '!#-.':
                        self.setb(KEY, self.rnd(0o41, 0o176))
                    self.putc(self.b(KEY))
            self.setw(J, 32)
        self.setw(I, 16)
        self.clear_messages()

    def drop(self):                  # 022466
        self.m('ЧТО ВЫБРОСИТЬ? ')
        k = yield from self.readkey()
        self.clear_messages()
        i = self.find(k, k)
        self.setw(I, i)
        if i >= 7:
            self.m('НЕТУ', True)
        elif self.w(BPATTR + 2 * i) & 0o2000:
            self.m('НА ЭТОЙ ШТУКЕ ЗАКЛЯТИЕ', True)
        elif k != ord('.'):
            self.add(HARM, -1)
            self.setb(BP + i, ord('.'))
            if chr(self.pcell()) not in '"\'':
                self.set_pcell(k)
                self.set_pattr(self.w(BPATTR + 2 * i))

    def whistle(self):               # 023200
        t = self.find(ord('?'), ord('?'))
        self.setw(T22, t)
        if t >= 7:
            self.m('ОДНАКО, СВИСТОК НУЖЕН', True)
            return
        kind = self.w(BPATTR + 2 * t) & 6
        l = self.w(LEVEL)
        if kind == 4:
            self.beep()
        elif kind == 2:              # black holes all around
            for i in range(-2, 3):
                self.setw(I, i)
                for j in range(-2, 3):
                    self.setw(J, j)
                    r, c = self.w(ROW) + i, self.w(COL) + j
                    if 2 <= r <= 15 and 2 <= c <= 31:
                        self.setmap(l, r, c, ord(' '))
                self.setw(J, 3)
            self.setw(I, 3)
            self.setb(BP + t, ord('.'))
        elif kind == 0:
            self.m('Б А М - М - М ! ! !', True)
            self.setw(ROW, self.rnd(2, 15))
            self.setw(COL, self.rnd(2, 31))
            self.point_player()
        else:
            self.m('УНИЧТОЖЕНИЕ ЗВЕРЯ', True)
            for i in range(1, 5):
                self.setb(CH + i, ord(' '))
            for i in range(-1, 2):
                self.setw(I, i)
                for j in range(-1, 2):
                    self.setw(J, j)
                    r, c = self.w(ROW) + i, self.w(COL) + j
                    if ord('A') <= self.map(l, r, c) <= ord('Z'):
                        self.setmap(l, r, c, ord('*'))
                self.setw(J, 2)
            self.setw(I, 2)

    def wand(self):                  # 025564
        i = self.find(ord('/'), ord('\\'))
        self.setw(I, i)
        if i >= 7:
            self.m('МАХАТЬ-ТО НЕЧЕМ !', True)
            return
        kind = self.w(BPATTR + 2 * i) & 3
        l = self.w(LEVEL)
        if kind == 3:
            self.m('ВЫПУСТИЛИ ДО ГОСПРИЕМКИ...', True)
        elif kind == 2:              # light: the whole level, seen
            for c in range(2, 32):
                self.setw(J, c)
                for r in range(2, 16):
                    self.setw(T22, r)
                    self.gotoxy(r, c)
                    self.putc(self.map(l, r, c))
                    self.setw(self.ao(l, r, c), self.w(self.ao(l, r, c)) | 0o100)
                self.setw(T22, 16)
            self.setw(J, 32)
            self.setb(BP + i, ord('.'))
            self.clear_messages()
            self.m('"ДА БУДЕТ СВЕТ..."', True)
        elif kind == 1:              # flight through three floors
            if self.b(BALL):
                self.add(LEVEL, -3)
                if self.w(LEVEL) < 0:
                    self.setw(LEVEL, 0)
            else:
                self.add(LEVEL, 3)
                if self.w(LEVEL) > 8:
                    self.setw(LEVEL, 8)
            self.setb(BP + i, ord('.'))
            yield from self.level_change(ord('J'))
            self.m('ПОКА ВЫ ЛЕТЕЛИ СКВОЗЬ ЭТАЖИ, "ВП" ПОТЕРЯЛАСЬ', True)
            self.add(HARM, -1)
        else:                        # the chasing beasts turn into things
            self.m('ПРЕВРАЩЕНИЕ ДОГОНЯЮЩЕГО ЗВЕРЯ', True)
            for t in range(1, 4):
                self.setw(T22, t)
                if self.b(CH + t) != ord(' '):
                    self.setb(CH + t, ord(' '))
                    self.setmap(l, self.w(CHROW + 2 * t), self.w(CHCOL + 2 * t), self.rnd(0o44, 0o77))
            self.setw(T22, 4)

    def read_papyrus(self):          # 030352
        i = self.find(ord('&'), ord('&'))
        self.setw(I, i)
        if i >= 7:
            self.m('А ЧИТАТЬ-ТО И НЕЧЕГО', True)
            return
        kind = self.w(BPATTR + 2 * i) & 6
        if kind == 0:                # curses off (the loop goes 2 words too far)
            for j in range(1, 9):
                self.setw(BPATTR + 2 * j, self.w(BPATTR + 2 * j) & ~0o2000)
            self.setw(J, 9)
            self.m('"APCHXYZZYURR!!!"... ЗАКЛЯТИЕ СНЯТО', True)
        elif kind == 2:
            self.m('НАДПИСЬ ГЛАСИТ: "САМ ДУРАК"', True)
        elif kind == 4:              # where the ladder is
            l = self.w(LEVEL)
            r = 2
            while r < 16:
                c = 2
                while c < 32 and self.map(l, r, c) != ord('%'):
                    c += 1
                if self.map(l, r, c) == ord('%'):
                    break
                r += 1
            self.setw(T22, r)
            self.setw(T24, c)
            self.m('ЛЕСТНИЦА -')
            self.write_int(r, 4)
            self.write_int(c, 4)
            self.writeln()
        else:                        # where the golden ball is
            r = 1
            while r < 16:
                c = 2
                while c < 32 and self.map(8, r, c) != ord(','):
                    c += 1
                if self.map(8, r, c) == ord(','):
                    break
                r += 1
            self.setw(T22, r)
            self.setw(T24, c)
            if r == 16 and c == 32:
                self.m('ЗОЛОТОЙ ШАР УКРАДЕН!', True)
            else:
                self.m('ЗОЛОТОЙ ШАР - 8')
                self.write_int(r, 4)
                self.write_int(c, 4)
                self.writeln()

    def buy(self):                   # 032222
        if chr(self.pcell()) not in '1AB':
            self.m('ПОДОЙДИ БЛИЖЕ К АВТОМАТУ!', True)
        elif self.w(BANK) > 0:
            self.m('ЧЕГО ИЗВОЛИТЕ?')
            k = yield from self.readkey()
            i = self.find(ord('.'), ord('.'))
            self.setw(I, i)
            if i < 7:
                self.setb(BP + i, k)
                self.setw(BPATTR + 2 * i, self.rnd(1, 0o17777))
                self.add(BANK, -self.rnd(10, 250))
                self.put(13)
                self.m('П О Л У Ч И Т Е !', True)
                self.set_pcell(0o153)
        else:
            self.m('ПОДАЮ ТОЛЬКО ПО ПЯТНИЦАМ!', True)

    def pick(self):                  # 032600
        i = self.find(ord(','), ord(','))
        self.setw(I, i)
        if i >= 7:
            self.m('А СТЕНКУ ВЫ БУДЕТЕ ЛБОМ ПРОШИБАТЬ...', True)
            return
        self.m('НАПРАВЛЕНИЕ? ')
        k = yield from self.readkey()
        self.clear_messages()
        row, col = self.w(ROW), self.w(COL)
        self.setw(T22, row)
        self.setw(T24, col)
        d = {'1': (1, -1), '2': (1, None), '3': (1, 1), '4': (None, -1), '6': (None, 1),
             '7': (-1, -1), '8': (-1, None), '9': (-1, 1)}
        c = chr(k)
        if c in d:
            dr, dc = d[c]
            if dr is not None:
                self.setw(T22, row + dr)
            if dc is not None:
                self.setw(T24, col + dc)
        elif c == '5':
            self.set_pcell(ord(' '))
        elif c == '.':
            if self.w(LEVEL) > 0:
                self.setmap(self.w(LEVEL) - 1, row, col, ord(' '))
                self.m('КУСОК СВОДА ОБРУШИЛСЯ И РАСКОЛОЛСЯ О ВАШУ ГЛУПУЮ ГОЛОВУ', True)
        else:
            self.m(' Н Е Л Ь З Я ! ! !', True)
        r, cc = self.w(T22), self.w(T24)
        if 2 <= r <= 15 and 2 <= cc <= 31 and chr(self.map(self.w(LEVEL), r, cc)) in '!-':
            self.setmap(self.w(LEVEL), r, cc, 0o143)
            self.add(ENERGY, -1)
        else:
            self.m('НУ, ЧЕГО РАЗМАХАЛСЯ?', True)

    def genie(self):                 # 034272
        if self.b(BALL):
            self.m('ДЖИНН В ОТГУЛЕ', True)
            return
        a, n = 0o47350, 0o140
        self.out += IMAGE[a:a + n]
        k = yield from self.readkey()
        if k == ord('N'):
            return
        for i in range(1, 6):
            self.setw(I, i)
            self.add(0o54 + 2 * i, -self.rnd(0, 15))
        for i in range(1, 7):
            self.setb(BP + i, ord('.'))
        self.setw(I, 7)
        self.setw(ROW, self.rnd(2, 15))
        self.setw(COL, self.rnd(2, 31))
        t = self.rnd(0, 8)
        self.setw(T22, t)
        self.point_player()
        if t > self.w(LEVEL):
            self.setw(T22, self.w(LEVEL))
        self.setw(LEVEL, self.w(T22))
        yield from self.level_change(ord('J'))

    # ------------------------------------------------------------ end of the turn
    def end_of_turn(self):           # 035274
        if self.w(DRUNK) > 0:
            r = self.rnd(1, 3) + self.w(ROW) - 2
            self.setw(T22, r)
            c = self.rnd(1, 3) + self.w(COL) - 2
            self.setw(T24, c)
            if 2 <= r <= 15 and 2 <= c <= 31:
                self.setw(ROW, r)
                self.setw(COL, c)
                self.add(DRUNK, -1)
            self.point_player()
        self.setw(J, 1)
        self.add(FATIGUE, self.w(HARM))
        if self.b(LANTERN):
            self.add(BATT, -1)
        self.add(WEIGHT, int((self.w(WEAPON) + self.w(ARMOUR)) / 10))
        if self.w(WEIGHT) > 200:
            self.setw(WEIGHT, 0)
            self.add(RATING, 1)
            self.add(ENERGY, -1)
        if self.w(ENERGY) < 5:
            self.m('СИЛЫ НА ИСХОДЕ', True)
        if self.w(ENERGY) > self.energy_cap:
            self.setw(ENERGY, self.energy_cap)
        if self.b(LANTERN) and 1 < self.w(BATT) < 10:
            self.m('ФОНАРЬ ГАСНЕТ', True)
        if self.w(BATT) == 1:
            self.add(RATING, -1)
            self.setb(LANTERN, 0)
            self.setw(BATT, 0)
        if self.w(FATIGUE) > 200 or self.early_rest and self.w(FATIGUE) + self.w(HARM) > 215:
            self.m('ОТДОХНУТЬ-БЫ', True)
        if self.w(FATIGUE) > 215:
            self.add(ENERGY, -3)
            self.setw(FATIGUE, 50)
        self.chasers()
        if self.w(ENERGY) < 0:
            i = self.rnd(10, 1000)
            self.setw(I, i)
            self.m('\tВОТ ВЫ И СТАЛИ')
            self.write_int(i, 4)
            self.m('-ОЙ ЖЕРТВОЙ ЭТОГО ПОДЗЕМЕЛЬЯ.', True)
            self.score()
        if self.w(LEVEL) == 0 and self.b(BALL) and self.w(ROW) == 2 and self.w(COL) == 2:
            if self.w(BANK) >= 0:
                self.m('КАК, ВЫ ВЕРНУЛИСЬ?! НУ И НУ !!!\nА ДАЛЬШЕ ПОЙДЕТЕ?')
                if (yield from self.readkey()) == ord('Y'):
                    raise NextDungeon()
                self.score()
            else:
                self.m('А РАСПЛАЧИВАТЬСЯ КТО БУДЕТ?', True)

    def chasers(self):               # 036262
        l = self.w(LEVEL)
        for i in range(1, 5):
            self.setw(I, i)
            ch = self.b(CH + i)
            if ch == ord(' '):
                continue
            cr, cc = self.w(CHROW + 2 * i), self.w(CHCOL + 2 * i)
            row, col = self.w(ROW), self.w(COL)
            if cr == row and cc == col:
                continue
            if row > cr:                 # when level, T22 and T24 keep what they had
                self.setw(T22, cr + 1)
            elif row < cr:
                self.setw(T22, cr - 1)
            if col > cc:
                self.setw(T24, cc + 1)
            elif col < cc:
                self.setw(T24, cc - 1)
            r, c = self.w(T22), self.w(T24)
            a = self.w(CHATTR + 2 * i)
            if chr(self.map(l, r, c)) in '!-' and a & 6 == 4:
                self.setb(CH + i, ord(' '))      # it gives up at the wall
                continue
            self.setmap(l, cr, cc, ord('.'))
            self.gotoxy(cr, cc)
            self.putc('.')
            self.setmap(l, r, c, ch)
            self.gotoxy(r, c)
            self.putc(ch)
            self.setw(self.ao(l, r, c), a)
            self.setw(CHROW + 2 * i, r)
            self.setw(CHCOL + 2 * i, c)
            self.gotoxy(18, 0)
            self.put(27, ord('K'))
        self.setw(I, 5)

    def score(self):                 # 040120
        t = self.w(ENERGY) + self.w(WEAPON) + self.w(ARMOUR) + int(self.w(BANK) / 5)
        s = self.w(RATING) + int(t / 3)
        self.setw(I, s)
        self.m('ВАШ СЧЕТ -')
        self.write_int(s, 5)
        if self.difficulty != 'original':
            self.out += b'  (' + self.difficulty.upper().encode() + b')'    # stalk.sh -d fair or easy
        self.final_score = s16(s)
        raise GameOver()


class NextDungeon(Exception):
    pass


JUNK = {'Б': ('НАДПИСЬ "ЗДЕСЬ БЫЛ ВАСЯ"(ЗДЕСЬ ВАСЯ И ОСТАЛСЯ)', True), 'Ц': ('ГРУДА КАМНЕЙ.', False),
        'Д': ('МЕТЛА БАБЫ ЯГИ (СЛОМАНА)', True), 'Е': ('ЧЕРЕП.', False),
        'Ф': ('ПОЛУИСТЛЕВШИЙ СКЕЛЕТ', True), 'Г': ('СГОРЕВШАЯ ПЛАТА ПРОЦЕССОРА M2', True),
        'Х': ('КУСОЧЕК НОЕВА КОВЧЕГА', True), 'И': ('ЗАПИСКА:" АВТОРЫ ЖЕЛАЮТ ВАМ ВЕРНУТЬСЯ ЖИВЫМ..."', True),
        'Й': ('ЧЕРНЫЙ ЯЩИК.', False), 'К': ('ЛУЖА МАШИНHОГО МАСЛА', True),
        'Л': ('ДИСТРИБУТ ОС "HOLOGRAPHYX V07" ДЛЯ ЭВМ PDP-12', True), 'М': ('ДОХЛАЯ КРЫСА.', False),
        'Н': ('ЗУДА.', False), 'О': ('ПУСТЫШКА.', False), 'П': ('КУЧА СЕПУЛЕК.', False),
        'Р': ('НАДПИСЬ "ЗДЕСЬ ВЫ И ОСТАНЕТЕСЬ!"', True), 'С': ('УКАЗАТЕЛЬ:\t"КАК, ВЫ ЕЩЕ ЖИВЫ? ==> 158 М."', True),
        'Т': ('ЗАЧИТАННЫЙ ЖУРНАЛ "ИЛЕКТРОНИКС ЭНД УАЙРЛЕСС УОРЛД(РАДИО)"', True),
        'У': ('ЖУРНАЛ "JUZHNYE DEWOCHKY" ЗА 21 АПРЕЛЯ 1989 ГОДА', True), 'Ж': ('АРТЕФАКТ.', False),
        'В': ('НАДПИСЬ "ЗДЕСЬ-ТО МЫ ЕГО И С"ЕЛИ"', True), 'Ь': ('НАДПИСЬ "ПРИВЕТ СИВОМУ"', True),
        'Ы': ('ЧТО-ТО ОЧЕНЬ МЕРЗКОЕ', True), 'З': ('СЛЕДЫ ПИКНИКА.', False),
        'Я': ('ОСТАНКИ ПРЕДЫДУЩЕГО ПУТЕШЕСТ...', True), 'Ч': ('ЧЕРТ-ТЕ ЧТО.', False),
        'Э': ('ОСЦИЛЛОГРАФ "ИО-4Б"', True), 'Ю': ('МЫШЕЛОТ (В СОБСТВЕННОМ СОКУ)', True)}
