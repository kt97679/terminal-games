# global names: SYMS[address] = name; ARRS[base] = name for arrays (base = the address the index scales from:
# 1-D: &A(1) - size; 2-D A(n1, *): &A(1,1) - size * (1 + n1))
for i, n in enumerate('IHEOL IHREAL IHALPHA IHS IHR IHC IHK IHGREEN IHRED IHYELLO IHDOCKD IHE IHF IHBLANK IHDOT IHQUEST IHP IHSTAR IHB'.split()):
    SYMS[0o6704 + 2 * i] = n
SYMS[0o16442] = 'SEED'
ARRS = {}
EXTENT = []     # (start, end, name, size, dims)
REALS = set()   # the addresses of REALs (each word of arrays included)
def common(start, decl):
    a = start
    for item in decl.split():
        name, t, dims = item.split(':') if item.count(':') == 2 else (item.split(':') + [''])
        sz = {'i': 2, 'r': 4, 'd': 8}[t]
        n = 1
        ds = [int(x) for x in dims.split(',')] if dims else []
        for x in ds: n *= x
        SYMS[a] = name
        if t == 'r':
            for k in range(n): REALS.add(a + 4 * k)
        if ds: EXTENT.append((a, a + sz * n, name, sz, ds))
        if len(ds) == 1:
            ARRS[a - sz] = name
        elif len(ds) == 2:
            ARRS[a - sz * (1 + ds[0])] = name
        a += sz * n
    return a
end = common(0o2412, '''SNAP:i SNAPSHT:i:229 DATE:r REMKL:i REMCOM:i REMBASE:i REMRES:r REMTIME:r STARKL:i BASEKL:i KILLK:i KILLC:i
 GALAXY:i:8,8 CX:i:10 CY:i:10 BASEQX:i:5 BASEQY:i:5 NEWSTUF:i:8,8 PLNETS:i:10,5 ISX:i ISY:i NSCREM:i NROMKL:i NROMREM:i
 NSCKILL:i ICRYSTL:i NPLANKL:i QUAD:i:10,10 KX:i:20 KY:i:20 KPOWER:r:20 KDIST:r:20 KAVGD:r:20
 INKLING:i INBASE:i INRESOR:r INCOM:i INTIME:r INSTAR:i INENRG:r INSHLD:r INTORPS:i INLSR:r INDATE:r ENERGY:r SHIELD:r
 SHLDUP:i CONDIT:i TORPS:i SHIP:i QUADX:i QUADY:i SECTX:i SECTY:i WARPFAC:r WFACSQ:r LSUPRES:r DAMAGE:r:20
 LENGTH:i SKILL:i PASSWD:d DIST:r DIREC:r TIME:r BASEX:i BASEY:i DOCKFAC:r KLHERE:i COMHERE:i CASUAL:i NHELP:i NKINKS:i
 STARCH:i:8,8 FUTURE:r:10 DEVICE:d:2,20 IDIDIT:i GAMEWON:i ALIVE:i JUSTIN:i RESTING:i ALLDONE:i DAMFAC:r SHLDCHG:i
 THINGX:i THINGY:i NDEVICE:i PLANETX:i PLANETY:i INORBIT:i LANDED:i IPLANET:i IMINE:i INPLAN:i NENHERE:i''')
# the COMMON's end is laid out as the RSX-11 build's of 1978 (not the CDC one): ... NENHERE, ISHERE, NEUTZ, IRHERE,
# ICRAFT, IENTESC, ISCRAFT, ISATB, ISCATE, CRYPROB, ICITE, IPHWHO (here DEBUG's switch), BATX, BATY, CRACKS(12) -
# REALs each routine names by EQUIVALENCE. The names are the RSX source's, but for IDEBUG, NOPLAQ, ATTACKED
# and IFINSH: this program's.
for a, n in ((0o6570, 'ISHERE'), (0o6572, 'NEUTZ'), (0o6574, 'IRHERE'), (0o6576, 'ICRAFT'), (0o6600, 'IENTESC'),
             (0o6602, 'ISCRAFT'), (0o6604, 'ISATB'), (0o6606, 'ISCATE'), (0o6610, 'CRYPROB'), (0o6614, 'ICITE'),
             (0o6616, 'IDEBUG'), (0o6620, 'BATX'), (0o6622, 'BATY'), (0o6624, 'HIT'), (0o6630, 'SHUTUP'),
             (0o6634, 'NOPLAQ'), (0o6640, 'ATTACKED'), (0o6644, 'HEIGHT'),
             # after /HOLLER/: the FINISH HELP and ABANDN leave for MAIN; /PLAQ/; MOVCOM's sidesteps (RSX: DATA)
             (0o6752, 'IFINSH'), (0o6754, 'ISCORE'), (0o6756, 'PERDATE'), (0o6762, 'ISKILL'), (0o6764, 'KRAWLX'),
             (0o6766, 'KRAWLY')):
    SYMS[a] = n
for a in (0o6610, 0o6624, 0o6630, 0o6644, 0o6756):   # CRYPROB, HIT, SHUTUP, HEIGHT, PERDATE: REALs outside common()
    REALS.add(a)
