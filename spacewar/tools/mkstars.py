#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""mkstars.py - the star catalog of Spacewar! 3.1 (the Expensive Planetarium's, Peter Samson's, 13 Mar 1962) as
spacewar.sh keeps it: the words of core from 06077 to 07750, read from the paper tape spacewar3.1_24-sep-62.bin.

The tape is the authority here, not the printed listing: its last block ends at 07744, so the catalog it loads
lacks 6 Pisc (mark 7919, 62) and 2 Ceti (mark 8188, -407) and has 91 Aqar's y as 652375, not 622377; the four
words up to 07750, where the fourth list ends, stay as core was (zero here, as in the emulators).

    python3 spacewar/tools/mkstars.py            print the block for spacewar.sh
    python3 spacewar/tools/mkstars.py --check    compare it with the block in spacewar.sh
"""
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from pdp1 import PDP1, load_tape  # noqa: E402

FIRST, LAST = 0o6077, 0o7750


def tape_core():
    m = PDP1()
    m.read_in(load_tape(os.path.join(HERE, 'spacewar3.1_24-sep-62.bin')))
    m.run(until=lambda m: m.pc < 0o7000, limit=10 ** 6)
    return m.m


def block(core):
    words = ['%06o' % core[a] for a in range(FIRST, LAST + 1)]
    lines = [' '.join(words[i:i + 16]) for i in range(0, len(words), 16)]
    return "STARS='\n" + '\n'.join(lines) + "'\n"


def main():
    b = block(tape_core())
    if '--check' not in sys.argv:
        sys.stdout.write(b)
        return 0
    sh = open(os.path.join(HERE, '..', 'spacewar.sh')).read()
    found = re.search(r"^STARS='\n.*?'\n", sh, re.S | re.M)
    if not found or found.group(0) != b:
        print('mkstars: the STARS block in spacewar.sh differs from the tape')
        return 1
    print('mkstars: STARS is the tape\'s, %d words' % (LAST - FIRST + 1))
    return 0


if __name__ == '__main__':
    sys.exit(main())
