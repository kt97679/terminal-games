#!/bin/sh
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
# humansim-runs.sh - the nine runs behind the table in ../STALK-RULES.md (Difficulty): three kinds of player at
# each difficulty, 50 evenings of up to five games each. About 25 minutes; the reports go to stdout.
#     sh stalk/tools/humansim-runs.sh > humansim-table.txt
set -eu
cd "$(dirname "$0")"
for d in original fair easy; do
    for p in novice informed expert; do
        python3 humansim.py --sessions 50 --games 5 --persona $p --difficulty $d
    done
done
