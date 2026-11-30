#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
# batch.sh first last : lockstep games with seeds first..last, in four test modes
mkdir -p runs
for s in $(seq $1 $2); do
  case $((s % 4)) in
    0) mode="" ;;
    1) mode="--rich" ;;
    2) mode="--level $((s % 9 / 2 + 4)) --rich" ;;
    3) mode="--home --rich" ;;
  esac
  (timeout 900 python3 lockstep.py --turns 4000 --seed $s --dive $((s % 3 * 60 + 20)) --quiet $mode > runs/$s.txt 2>&1; echo "exit $?" >> runs/$s.txt) &
  while [ $(jobs -r | wc -l) -ge 2 ]; do sleep 0.3; done
done
wait
