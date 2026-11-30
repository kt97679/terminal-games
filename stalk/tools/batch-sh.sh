#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
# batch-sh.sh first last [shcheck options]: shcheck games (stalk.sh against the model), two at a
# time, in four modes; more options (--difficulty fair, --original-screen) go to every game
mkdir -p runs-sh
first=$1 last=$2
shift 2
for s in $(seq $first $last); do
  case $((s % 4)) in
    0) mode="" ;;
    1) mode="--rich" ;;
    2) mode="--level $((s % 9 / 2 + 4)) --rich" ;;
    3) mode="--home --rich" ;;
  esac
  (timeout 1200 python3 shcheck.py --turns 1500 --seed $s --dive $((s % 3 * 60 + 20)) --quiet $mode "$@" > runs-sh/$s.txt 2>&1; echo "exit $?" >> runs-sh/$s.txt) &
  while [ $(jobs -r | wc -l) -ge 2 ]; do sleep 0.3; done
done
wait
