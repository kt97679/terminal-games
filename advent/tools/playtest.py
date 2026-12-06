#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""playtest.py - advent.sh as a player meets it, in a pseudo-terminal: -h and a wrong option, no terminal, the first
question in Russian, Latin letters typed as KOI-7's Cyrillic, Latin capitals shown small, Delete and Ctrl-U, the
instructions at the line's pace (4800 and 9600 baud), Cyrillic typed, a game saved in ~/.advent and restored, Ctrl-Z
and fg, the score and the end; a restore with no saved game (the runtime's error); Ctrl-C; the terminal as it was.

usage: playtest.py      (needs pyte)
"""
import os, subprocess, sys, tempfile, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'stalk', 'tools'))
from human import Terminal

SH = os.environ.get('ADVENT_SH', os.path.join(HERE, '..', 'advent.sh'))
HOME = tempfile.mkdtemp(prefix='advent-home-')
ENV = {'HOME': HOME}
results = []


def run(t, secs):
    end = time.time() + secs
    while time.time() < end:
        t.pump(0.01)


def send(t, s, secs=0.3):
    os.write(t.fd, s.encode())
    run(t, secs)


def check(name, ok, info=''):
    results.append(bool(ok))
    print('%s %-62s %s' % ('ok  ' if ok else 'FAIL', name, info))


def wait_for(t, pred, secs):
    end = time.time() + secs
    while time.time() < end:
        t.pump(0.01)
        if pred(t):
            return True
    return False


def text(t):
    return '\n'.join(l.rstrip() for l in t.lines())


def last(t):
    """the last line that is not empty"""
    return ([l.rstrip() for l in t.lines() if l.strip()] or [''])[-1]


def prompt(t):
    return last(t) == '>'


def answer(t, line, secs=10):
    """a line typed (and Return); till the next prompt: the time it took"""
    send(t, line, 0.2)
    t0 = time.time()
    send(t, '\r', 0)
    run(t, 0.05)
    ok = wait_for(t, prompt, secs)
    return ok, time.time() - t0


# 1. options, no terminal
p = subprocess.run(['bash', SH, '-h'], capture_output=True, text=True)
check('-h: usage', p.returncode == 0 and 'usage' in p.stdout and '-b baud' in p.stdout and '.advent' in p.stdout)
p = subprocess.run(['bash', SH, '-x'], capture_output=True, text=True)
check('a wrong option: usage', 'usage' in p.stdout)
p = subprocess.run(['bash', SH], capture_output=True, text=True, stdin=subprocess.DEVNULL)
check('no terminal: refused', 'needs a terminal' in p.stdout)

# 2. a game at 4800 baud, in a shell (for Ctrl-Z and fg)
t = Terminal(['bash', '--norc', '-i'], tag='advent', env=ENV)
run(t, 0.5)
t.send('bash %s; exit\r' % SH)
ok = wait_for(t, prompt, 10)
check('the first question, in Russian, and the prompt', ok and
      'ДОБРО ПОЖАЛОВАТЬ В ПУТЕШЕСТВИЕ! ЖЕЛАЕТЕ ИНСТРУКЦИИ?' in text(t), repr(last(t)))
send(t, 'da', 0.4)
check("Latin letters typed: KOI-7's Cyrillic ones (da - ДА)", last(t) == '>ДА', repr(last(t)))
send(t, 'X\x7f', 0.4)
check('Delete takes a letter back', last(t) == '>ДА', repr(last(t)))
send(t, 'AB', 0.4)
check('Latin capitals: the small Cyrillic letters the terminal showed', last(t) == '>ДАаб', repr(last(t)))
send(t, '\x15', 0.4)
lines = [l.rstrip() for l in t.lines() if l.strip()]
check('Ctrl-U: the line away, its echo (^U: чу after SO), a new line', lines[-1] == '>ДАабчу', repr(lines[-1]))
ok, secs = answer(t, 'да', 15)
# the echo of Return, the instructions, the first description and the prompt: 1211 characters, 2.52 s at 4800 baud
check('ДА: the instructions at the line\'s pace', ok and 'ГДЕ-ТО НЕПОДАЛЕКУ ЕСТЬ КОЛОССАЛЬНАЯ ПЕЩЕРА' in text(t) and
      abs(secs - 2.52) < 0.4, '%.2f s (the line: 2.52)' % secs)
check('the address in Latin (SI) and in Russian (SO) again', 'ATTN: ADVENTURE MAINTENANCE              ! СИСТЕМ'
      in text(t) and 'ТЫ СТОИШЬ В КОНЦЕ ДОРОГИ ПЕРЕД НЕБОЛЬШИМ КИРПИЧНЫМ ЗДАНИЕМ.' in text(t))
ok, secs = answer(t, 'войди')
check('Cyrillic typed: ВОЙДИ, the building', ok and 'ТЫ ВНУТРИ ЗДАНИЯ, В ПРЕКРАСНОМ ДОМЕ' in text(t) and
      'ЗДЕСЬ ЕСТЬ БУТЫЛКА С ВОДОЙ.' in text(t))
answer(t, 'возьми лампу')
check('ВОЗЬМИ ЛАМПУ: ОТЛИЧНО', 'ОТЛИЧНО' in t.lines()[-2] or 'ОТЛИЧНО' in text(t).split('>ВОЗЬМИ ЛАМПУ')[-1])
ok, secs = answer(t, 'сохрани')
check('СОХРАНИ: ЗАПИСАНО, ~/.advent written (ASAVE.DAT, 21 blocks)', ok and 'ЗАПИСАНО.' in text(t) and
      os.path.getsize(os.path.join(HOME, '.advent')) == 10752)
answer(t, 'брось лампу')
answer(t, 'выйди')
ok, secs = answer(t, 'восстанови')
check('ВОССТАНОВИ: ВОССТАНОВЛЕНО', ok and 'ВОССТАНОВЛЕНО.' in text(t))
ok, secs = answer(t, 'имущество')
check('the lamp carried again, as saved', ok and 'МЕДНЫЙ ФОНАРЬ' in text(t).split('>ИМУЩЕСТВО')[-1])
send(t, '\x1a', 0.6)
t.send('clear; fg\r')
run(t, 1.5)
ok, secs = answer(t, 'осмотрись')
check('Ctrl-Z and fg: the game goes on', ok and 'ТЫ ВНУТРИ ЗДАНИЯ' in text(t).split('>ОСМОТРИСЬ')[-1])
ok, secs = answer(t, 'эффект')
check('ЭФФЕКТ: the score so far and the question', ok and
      'ЕСЛИ ТЫ СОБИРАЕШСЯ КОНЧИТЬ СЕЙЧАС, ТО ТЫ НАБЕРЕШЬ' in text(t) and 'ЗАКОНЧИТЬ ИГРУ?' in text(t))
send(t, 'да\r', 2.0)
check('ДА: the score, the rating, the next one', 'ТЫ НАБРАЛ' in text(t) and 'ДИЛЕТАНТ' in text(t) and
      'НАБРАТЬ ЕЩЕ' in text(t), repr(last(t)))
run(t, 1.0)
t.send('exit\r')
check('the end, the terminal as it was', t.wait_exit(5) is not None and t.terminal_restored())
t.cleanup()

# 3. 9600 baud: twice as fast; a restore with no game saved; Ctrl-C
os.remove(os.path.join(HOME, '.advent'))
t = Terminal(['bash', SH, '-b', '9600'], tag='advent-9600', env=ENV)
wait_for(t, prompt, 10)
ok, secs = answer(t, 'да', 15)
check('9600 baud: the instructions in half the time', ok and abs(secs - 1.26) < 0.3, '%.2f s (1.26)' % secs)
send(t, 'восстанови\r', 2.0)
check('ВОССТАНОВИ with no game saved: the runtime\'s error, the end', '?ерр 28 опен фаилед фор филе' in text(t) and
      'ин   роутине "рстргм"  лине ?' in text(t) and t.wait_exit(5) is not None)
check('the terminal as it was', t.terminal_restored())
t.cleanup()
t = Terminal(['bash', SH, '-b', '0'], tag='advent-0', env=ENV)
ok = wait_for(t, prompt, 10)
check('-b 0: no limit', ok)
t.send('\x03')
check('Ctrl-C: the end, the terminal as it was', t.wait_exit(5) is not None and t.terminal_restored())
t.cleanup()

print('all %d passed' % len(results) if all(results) else '%d of %d failed' % (results.count(False), len(results)))
sys.exit(0 if all(results) else 1)
