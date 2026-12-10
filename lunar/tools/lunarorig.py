#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""lunarorig.py - the original: LUNAR of 1969 typed into FOCAL, 1969, in the emulated PDP-8 (pdp8.py).

FOCAL's paper tape (focal69.bin) is loaded and started at 0200; its "=" before each number is patched out (the
PRINTC at 6002 made a CLA, as its source says, "(CLA)- TO SUPPRESS "="": the printouts of 1969 have no "="), and
its extended functions are dropped as its dialogue does when they are not wanted (the memory they free is needed:
with them FOCAL runs out of room for the program's text at line 05.90). Then lunar1969.fc is typed in, line by
line, and G; each answer is typed when FOCAL asks (":"), a character at a teletype's pace.

    python3 lunar/tools/lunarorig.py 0 0 0 0 0 0 0 170 200 ...    a game with these answers: its printout
    python3 lunar/tools/lunarorig.py --check                      the two games printed in 1969, checked

(Needs focal69.bin and lunar1969.fc: sh lunar/tools/fetch.sh.)
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import pdp8     # noqa: E402

PROMPTS = ('K=:', 'NO):', '\n*')

# The two games of the 1969 printouts (doc/LunarLanderSampleOutputPage1.jpg and Page2 in jhinrichsen/lunar-lander):
# the answers typed, and what was printed at the end of each, as the scans show it.
GAMES_1969 = (
    '0 0 0 0 0 0 0 170 200 200 200 200 200 200 190 0 0 0 0 0 0 20 YES '
    '0 0 0 0 0 0 0 170 200 200 200 200 200 200 170 0 0 30 0 8 10 9 100 N0 NO').split()
PRINTED_1969 = [
    '     140              0   5040         556.96      2300.0      K=:190',
    '     150              0   1581       -  97.44       400.0      K=:0',
    '     210              0    652         118.56       400.0      K=:20',
    'ON THE MOON AT   214.03 SECS',
    'IMPACT VELOCITY OF   102.10 M.P.H.',
    'FUEL LEFT:   319.47 LBS',
    'IN FACT YOU BLASTED A NEW LUNAR CRATER    28.36 FT. DEEP',
    '     150              0   1040       -  21.21       600.0      K=:0',
    '     180              0    436       -  27.90       300.0      K=:0',
    '     220              0     96          11.11        30.0      K=:100',
    'FUEL OUT AT   220.30 SECS',
    'ON THE MOON AT   226.12 SECS',
    'IMPACT VELOCITY OF    21.36 M.P.H.',
    'FUEL LEFT:     0.00 LBS',
    'CONGRATULATIONS ON A POOR LANDING',
    '(ANS. YES OR NO):N0',
    'CONTROL OUT',
]


def boot():
    """FOCAL, 1969, started and set up as for the printouts; at its first "*" """
    m = pdp8.PDP8()
    m.load_bin(open(os.path.join(HERE, 'focal69.bin'), 'rb').read())
    m.pc = 0o200
    m.run('', until='*')
    m.m[0o6002] = 0o7200                   # FLOUTP: no "="
    m.m[0o35] = 0o5377                     # BOTTOM: TGO-1, the extended functions' room given to the text,
    for a in range(0o401, 0o406):          # and their entries in the function table made ERROR5, as the
        m.m[a] = 0o2725                    # dialogue does when they are not kept
    return m


def load(m, text):
    for line in text.splitlines():
        if line.strip():
            out = m.run(line + '\r', until='\n*')
            if '\n?' in out:
                raise RuntimeError('FOCAL refused %r: %s' % (line, out))


def program_text():
    return open(os.path.join(HERE, 'lunar1969.fc')).read()


class Game:
    """LUNAR in FOCAL, played an answer at a time"""

    def __init__(self, m=None):
        self.m = m or boot()
        if m is None:
            load(self.m, program_text())
        self.m.pace = 20000                    # a character every 30 ms or so of the PDP-8's time
        self.out = '*' + self.m.run('G\r', until=PROMPTS, idle=30000000)

    def answer(self, text):
        self.out += self.m.run(text + '\r', until=PROMPTS, idle=30000000)
        return self.out

    def asking(self):
        """'K', 'YN' (try again?), or '' (back at "*": the game has ended)"""
        t = self.out.rstrip(' ')
        if t.endswith('K=:'):
            return 'K'
        if t.endswith('NO):'):
            return 'YN'
        return ''


def transcript(text):
    """the printout as the paper shows it: no carriage returns, and no NUL or RUBOUT (FOCAL types those before an
    error and at its start, and a teletype prints nothing for them)"""
    return text.replace('\r', '').replace('\0', '').replace('\x7f', '')


def play(answers):
    g = Game()
    for a in answers:
        if not g.asking():
            break
        g.answer(a)
    return transcript(g.out)


def main():
    if sys.argv[1:] == ['--check']:
        out = play(GAMES_1969)
        lines = out.split('\n')
        missing = [p for p in PRINTED_1969 if p not in lines]
        for p in missing:
            print('not as printed in 1969:', p)
        print('the 1969 games: %d lines checked, %d differ' % (len(PRINTED_1969), len(missing)))
        return 1 if missing else 0
    sys.stdout.write(play(sys.argv[1:]) + '\n')
    return 0


if __name__ == '__main__':
    sys.exit(main())
