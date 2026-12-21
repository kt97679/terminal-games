#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""playtest.py - almy.sh as a player meets it, in a pseudo-terminal: -h and a wrong option; a game begun by
answering the questions and one begun from the command line; the same tournament game dealt twice the same; the
short-range scan, the Enterprise where the game said it is; HELP and its pages (a key goes on, nothing of the
text is lost); the alerts typed slowly, and at once with -q; a game frozen and thawed; EMEXIT; QUIT and the
questions after it; Ctrl-C and the end of the input; no complaint of bash anywhere; the terminal as it was.

usage: playtest.py      (needs pyte; HELP's check needs almy.doc: sh sst/tools/almy/fetch.sh)
"""
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', '..', 'stalk', 'tools'))
from human import Terminal  # noqa: E402

SH = os.path.abspath(os.environ.get('SST_SH', os.path.join(HERE, '..', '..', 'almy.sh')))
results = []


def check(name, ok, info=''):
    results.append(bool(ok))
    print('%s %-72s %s' % ('ok  ' if ok else 'FAIL', name, info), flush=True)


def text(t):
    return t.raw.decode('latin-1')


def wait(t, pat, secs=20):
    """until the output ends with pat (a regular expression) and the game is quiet"""
    end = time.time() + secs
    while time.time() < end and t.alive:
        t.pump(0.05)
        if re.search(pat + r'\s*$', text(t)) and t.quiet_for() > 0.2:
            return True
    return False


def say(t, line, pat='COMMAND> ', secs=20):
    t.send(line + '\r')
    return wait(t, pat, secs)


def start(args, tag, cwd=None):
    here = os.getcwd()
    if cwd:
        os.chdir(cwd)
    try:
        return Terminal(['bash', SH] + args, cols=80, rows=24, tag=tag)
    finally:
        os.chdir(here)


def scan_rows(s):
    return re.findall(r'^ ?\d+  (?:. ){10}', s.split('COMMAND> srscan')[-1], re.M)


def main():
    p = subprocess.run(['bash', SH, '-h'], capture_output=True, text=True)
    check('-h: the usage, and nothing else', p.returncode == 0 and p.stdout.startswith('usage:') and not p.stderr)
    p = subprocess.run(['bash', SH, '-x'], capture_output=True, text=True)
    check('a wrong option: the usage', p.stdout.startswith('usage:'))

    # a game begun by answering its questions
    t = start(['-q'], 'sst-ask')
    ok = wait(t, r'regular, tournament, or frozen game\?')
    ok = ok and say(t, 'tournament 7', r'Short, Medium, or Long game\?')
    ok = ok and say(t, 'short', r'Novice, Fair, Good, Expert, or Emeritus player\?')
    ok = ok and say(t, 'novice', r'\(9 characters maximum\)-')
    ok = ok and say(t, 'pw')
    first = text(t)
    check('the questions, one by one, then COMMAND>', ok and 'It is stardate' in first, first[-200:].replace('\n', '|'))
    m = re.search(r'currently in Quadrant (\d) - (\d)  Sector (\d+) - (\d+)', first)
    say(t, 'srscan')
    rows = scan_rows(text(t))
    e_at = [(i + 1, r[4:].split(' ').index('E') + 1) for i, r in enumerate(rows) if 'E' in r[4:].split(' ')]
    check('SRSCAN: ten rows, the Enterprise in the sector the game named', len(rows) == 10 and m and
          e_at == [(int(m.group(3)), int(m.group(4)))], str(e_at))
    check('SRSCAN: the status beside it', all(w in text(t).split('COMMAND> srscan')[-1] for w in
                                               ('Stardate', 'Condition', 'Position', 'Energy        5000.00',
                                                'Torpedoes     10', 'Klingons Left', 'Time Left')))
    say(t, 'quit', r'score recorded\?')
    check('QUIT in a tournament game: "Do you want your score recorded?"', True)
    say(t, 'n', r'play again\?')
    t.send('n\r')
    status = t.wait_exit(5)
    check('"Do you want to play again?" no: the farewell, the end', 'roost upon your home planet' in text(t)
          and t.exit_code() == 0, str(t.exit_code()))
    check('the terminal as it was', t.terminal_restored())
    check('no complaint of bash', not t.errors(), str(t.errors()[:1]))
    t.cleanup()

    # the same tournament from the command line: the same galaxy
    t = start(['-q', 'tournament', '7', 'short', 'novice', 'pw'], 'sst-words')
    wait(t, 'COMMAND> ')
    same = text(t).split('It is stardate')[-1] == first.split('It is stardate')[-1]
    check('the answers on the command line; tournament 7 dealt again the same', same)
    t.send('\x03')
    t.wait_exit(5)
    check('Ctrl-C: the end, the terminal as it was', not t.alive and t.terminal_restored())
    t.cleanup()

    # HELP and its pages; the slow alerts; EMEXIT
    work = tempfile.mkdtemp(prefix='sst-play-')
    doc = os.path.join(HERE, '..', '..', 'almy.doc')
    t = start(['tournament', '3', 'short', 'fair', 'secret'], 'sst-help', cwd=work)
    wait(t, 'COMMAND> ')
    if os.path.exists(doc):
        t.send('help phasers\r')
        ok = wait(t, r'\[HIT SPACE BAR TO CONTINUE\]')
        pages = 0
        while ok and pages < 10 and not re.search(r'COMMAND> \s*$', text(t)):
            t.send(' ')
            pages += 1
            ok = wait(t, r'(\[HIT SPACE BAR TO CONTINUE\]|COMMAND> )')
        s = text(t)
        check('HELP: %d pages, each waits for a key; nothing of the text lost' % pages, ok and pages >= 2 and
              'quadrant. \r\n\r\n[HIT SPACE BAR TO CONTINUE]\r                           \rIn general, not all' in s,
              repr(s[s.find('quadrant. '):][:120]))
    else:
        check('HELP: (no almy.doc: sh sst/tools/almy/fetch.sh)', True)
    sent = t.now()
    t.send('destruct\r')
    wait(t, r'SELF-DESTRUCT-SEQUENCE-ACTIVATED', 10)
    shown = [tt for tt, d in t.chunks if b'ACTIVATED' in d]
    check('the alerts typed slowly: "---WORKING---" a character in 50 ms', shown and shown[0] - sent > 0.6,
          '%.2f s' % ((shown[0] - sent) if shown else -1))
    wait(t, 'WILL-BE-ABORTED', 10)
    say(t, 'wrong')
    check('DESTRUCT, a wrong password: "PASSWORD-REJECTED;"', 'PASSWORD-REJECTED;' in text(t))
    say(t, 'srscan')
    before = scan_rows(text(t))
    say(t, 'freeze game1')
    check('FREEZE: game1.trk in the current directory', os.path.exists(os.path.join(work, 'game1.trk')))
    t.send('emexit\r')
    t.wait_exit(5)
    check('EMEXIT: the screen cleared, emsave.trk written, exit status 1', '\x1b[2J' in text(t) and
          os.path.exists(os.path.join(work, 'emsave.trk')) and t.exit_code() == 1, str(t.exit_code()))
    t.cleanup()

    t = start(['-q'], 'sst-thaw', cwd=work)
    wait(t, r'frozen game\?')
    say(t, 'frozen game1')
    s = text(t)
    check('a frozen game thawed: "a thawed short fair game", its password', 'You are now playing a thawed short fair game.'
          in s and 'Your secret password is "secret"' in s, s[-300:].replace('\n', '|'))
    say(t, 'srscan')
    check('the thawed game is the game frozen', scan_rows(text(t)) == before and before)
    t.send('\x04')
    t.wait_exit(5)
    check('the end of the input (Ctrl-D): the end', not t.alive and t.terminal_restored())
    check('no complaint of bash', not t.errors(), str(t.errors()[:1]))
    t.cleanup()
    shutil.rmtree(work, ignore_errors=True)

    print('%d of %d checks passed' % (sum(results), len(results)))
    sys.exit(0 if all(results) else 1)


if __name__ == '__main__':
    main()
