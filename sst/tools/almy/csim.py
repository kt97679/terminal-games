#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""csim.py - the C of Almy's setup.c (choose(), setup(), newqad()) in Python's doubles, with the C library's
rand() through ctypes: setup(tournament, length, skill) gives the lines almy.sh -T setup prints (logic.py setup)."""
import ctypes
import ctypes.util
import math

libc = ctypes.CDLL(ctypes.util.find_library('c') or 'libc.so.6')
def Rand(): return libc.rand() / (1.0 + 2147483647)
def expran(a): return -a * math.log(1e-7 + Rand())
def iran8(): i = int(Rand() * 8.0 + 1.0); j = int(Rand() * 8.0 + 1.0); return i, j
def iran10(): i = int(Rand() * 10.0 + 1.0); j = int(Rand() * 10.0 + 1.0); return i, j
SNOVICE, SFAIR, SGOOD, SEXPERT, SEMERITUS = 1, 2, 3, 4, 5

def setup(tourn, length, skill):
    g = {}
    libc.srand(ctypes.c_uint(tourn & 0xffffffff))
    thingx = -1
    # choose(), after the password
    damfac = 0.5 * skill
    rembase = int(3.0 * Rand() + 2.0); inbase = rembase
    inplan = int(5 + 6 * Rand())
    nromrem = int((2.0 + Rand()) * skill)
    nscrem = 1 if skill > SFAIR else 0
    remtime = 7.0 * length; intime = remtime
    remkl = int(2.0 * intime * ((skill + 1 - 2 * Rand()) * skill * 0.1 + .15)); inkling = remkl
    incom = int(skill + 0.0625 * inkling * Rand())
    remcom = min(10, incom); incom = remcom
    remres = (inkling + 4 * incom) * intime
    if inkling > 50: rembase += 1; inbase = rembase
    # setup()
    quadx, quady = iran8(); sectx, secty = iran10()
    nprobes = int(3.0 * Rand() + 2.0)
    date = 100.0 * int(31.0 * Rand() + 20.0)
    future = [0.0] * 9
    future[1] = date + expran(0.5 * intime)
    future[2] = date + expran(1.5 * (intime / remcom))
    future[3] = date + 1.0 + Rand()
    future[4] = date + expran(0.3 * intime)
    future[6] = date + 0.2777 if nscrem else 1e30
    galaxy = [[0] * 9 for _ in range(9)]; newstuf = [[0] * 9 for _ in range(9)]
    instar = 0
    for i in range(1, 9):
        for j in range(1, 9):
            k = int(Rand() * 9.0 + 1.0); instar += k; galaxy[i][j] = k
    bqx = [0] * 7; bqy = [0] * 7
    for i in range(1, inbase + 1):
        while True:
            while True:
                ix, iy = iran8()
                if not galaxy[ix][iy] >= 10: break
            cont = False
            for j in range(i - 1, 0, -1):
                distq = (ix - bqx[j]) ** 2.0 + (iy - bqy[j]) ** 2.0
                if distq < 6.0 * (6 - inbase) and Rand() < 0.75:
                    cont = True; break
            if not cont: break
        bqx[i] = ix; bqy[i] = iy; galaxy[ix][iy] += 10
    krem = inkling - incom - nscrem
    klumper = int(0.25 * skill * (9.0 - length) + 1.0)
    if klumper > 9: klumper = 9
    while True:
        r = Rand()
        klump = int((1.0 - r * r) * klumper)
        if klump > krem: klump = krem
        krem -= klump; klump *= 100
        while True:
            ix, iy = iran8()
            if not galaxy[ix][iy] + klump >= 1000: break
        galaxy[ix][iy] += klump
        if not krem > 0: break
    cx = [0] * 11; cy = [0] * 11
    for i in range(1, incom + 1):
        while True:
            while True:
                ix, iy = iran8()
                if not ((galaxy[ix][iy] < 99 and Rand() < 0.75) or galaxy[ix][iy] > 899): break
            j = 1
            while j < i:
                if cx[j] == ix and cy[j] == iy: break
                j += 1
            if not j < i: break
        galaxy[ix][iy] += 100; cx[i] = ix; cy[i] = iy
    planets = []
    for i in range(1, inplan + 1):
        while True:
            ix, iy = iran8()
            if not newstuf[ix][iy] > 0: break
        newstuf[ix][iy] = 1
        pc = int(Rand() * 3.0 + 1.0); cr = int(1.5 * Rand())
        planets.append((ix, iy, pc, cr))
    for i in range(1, nromrem + 1):
        ix, iy = iran8(); newstuf[ix][iy] += 10
    isx = isy = 0
    if nscrem > 0:
        while True:
            ix, iy = iran8()
            if not galaxy[ix][iy] >= 900: break
        isx, isy = ix, iy; galaxy[ix][iy] += 100
    if Rand() < 0.1 and thingx != -1: thingx, thingy = iran8()
    else: thingx = thingy = 0
    # newqad(0)
    quad = [['.'] * 11 for _ in range(11)]
    quadnum = galaxy[quadx][quady]; newnum = newstuf[quadx][quady]
    klhere = quadnum // 100; irhere = newnum // 10; nplan = newnum % 10; nenhere = klhere + irhere
    quad[sectx][secty] = 'E'
    ithere = ithx = ithy = 0
    if (skill < SGOOD and Rand() <= 0.02) or (skill == SGOOD and Rand() <= 0.05) or (skill > SGOOD and Rand() <= 0.08):
        while True:
            ithx = 10 if Rand() > 0.5 else 1
            ithy = 10 if Rand() > 0.5 else 1
            if not quad[ithx][ithy] != '.': break
        quad[ithx][ithy] = 'T'; ithere = 1
        for a, b in ((1, 1), (1, 10), (10, 1), (10, 10)):
            if quad[a][b] == '.': quad[a][b] = 'X'
    def dropin(c):
        while True:
            ix, iy = iran10()
            if not quad[ix][iy] != '.': break
        quad[ix][iy] = c
        return ix, iy
    kx = [0] * 21; ky = [0] * 21; kpower = [0.0] * 21; kdist = [0.0] * 21
    ix = iy = 0
    if quadnum >= 100:
        quadnum -= 100 * klhere
        for i in range(1, klhere + 1):
            ix, iy = dropin('K'); kx[i] = ix; ky[i] = iy
            kdist[i] = math.sqrt((sectx - ix) ** 2.0 + (secty - iy) ** 2.0)
            kpower[i] = Rand() * 150.0 + 300.0 + 25.0 * skill
        i = 1
        while i <= remcom:
            if cx[i] == quadx and cy[i] == quady: break
            i += 1
        if i <= remcom:
            quad[ix][iy] = 'C'; kpower[klhere] = 950.0 + 400.0 * Rand() + 50.0 * skill
        if quadx == isx and quady == isy:
            quad[kx[1]][ky[1]] = 'S'; kpower[1] = 1175.0 + 400.0 * Rand() + 125.0 * skill
    for i in range(klhere + 1, nenhere + 1):
        ix, iy = dropin('R'); kx[i] = ix; ky[i] = iy
        kdist[i] = math.sqrt((sectx - ix) ** 2.0 + (secty - iy) ** 2.0)
        kpower[i] = Rand() * 400.0 + 450.0 + 50.0 * skill
    if nenhere >= 2:
        while True:
            sw = False
            for j in range(1, nenhere):
                if kdist[j] > kdist[j + 1]:
                    sw = True
                    for arr in (kdist, kx, ky, kpower): arr[j], arr[j + 1] = arr[j + 1], arr[j]
            if not sw: break
    if quadnum >= 10:
        quadnum -= 10; dropin('B')
    if nplan:
        for n, p in enumerate(planets, 1):
            if p[0] == quadx and p[1] == quady: dropin('P'); break
    for i in range(1, quadnum + 1): dropin('*')
    if thingx == quadx and thingy == quady: dropin('?')
    for i in range(3):
        if Rand() > 0.5: dropin(' ')
    if ithere:
        for a, b in ((1, 1), (1, 10), (10, 1), (10, 10)):
            if quad[a][b] == 'X': quad[a][b] = '.'
    out = []
    out.append(f'pos {quadx} {quady} {sectx} {secty}')
    out.append(f'counts {inkling} {incom} {inbase} {inplan} {nromrem} {nscrem} {remkl} {remcom} {nprobes} {instar}')
    fx = lambda v: str(int(round(v * 1e6))) if v < 1e29 else 'FAR'
    out.append('time ' + ' '.join(fx(v) for v in (date, intime, remres, future[1], future[2], future[3], future[4], future[6])))
    out.append('galaxy ' + ' '.join(str(galaxy[i][j]) for i in range(1, 9) for j in range(1, 9)))
    out.append('newstuf ' + ' '.join(str(newstuf[i][j]) for i in range(1, 9) for j in range(1, 9)))
    out.append('bases ' + ' '.join(f'{bqx[i]},{bqy[i]}' for i in range(1, inbase + 1)))
    out.append('coms ' + ' '.join(f'{cx[i]},{cy[i]}' for i in range(1, remcom + 1)))
    out.append(f'sc {isx} {isy} thing {thingx} {thingy} tholian {ithere} {ithx} {ithy}')
    out.append('planets ' + ' '.join(f'{a},{b},{c},{d}' for a, b, c, d in planets))
    out.append('quad ' + ''.join(quad[i][j] for i in range(1, 11) for j in range(1, 11)))
    out.append('enemies ' + ' '.join(f'{kx[i]},{ky[i]},{fx(kpower[i])},{fx(kdist[i])}' for i in range(1, nenhere + 1)))
    return out
