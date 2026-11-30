#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""Simulated human player for terminal games.

Runs a game in a pseudo-terminal and renders its output with a terminal
emulator (pyte). The player only sees that screen, and like a person reacts
to what was shown a moment ago (reaction delay). Keys are pressed like a
person presses them: holding a key makes the terminal repeat it (after a
delay, then ~30 times a second), the player hesitates sometimes and makes
occasional mistakes.

While the game runs the screen is checked between frames by game specific
checks, the output is scanned for shell errors, frame timing is measured,
and at the end the terminal state is compared with the state before the game.
Every session is recorded as an asciicast v2 file (asciinema play file.cast).
"""
import fcntl, json, os, pty, random, re, select, signal, struct, sys, termios, time
import pyte

ERRORS = re.compile(rb'line \d+: |unbound variable|syntax error|command not found|bad array subscript|'
                    rb'division by 0|invalid arithmetic|not a valid identifier|value too great|'
                    rb'integer expression expected|bad substitution|ambiguous redirect|Segmentation|core dumped')

ESC = '\x1b'
KEYS = {'up': ESC + '[A', 'down': ESC + '[B', 'right': ESC + '[C', 'left': ESC + '[D'}


class Terminal:
    """Game running in a pseudo-terminal, seen through a terminal emulator."""

    def __init__(self, argv, cols=80, rows=24, tag='game', env=None):
        self.cols, self.rows, self.tag = cols, rows, tag
        self.state_file = f'/tmp/human-{os.getpid()}-' + re.sub(r'[^\w.-]', '_', tag)
        # the game runs inside a small shell that records terminal settings
        # before and after it, to check that the game restores them
        # (the INT trap keeps the shell alive when Ctrl-C kills a game that has no INT trap of its own;
        # a trapped signal is reset to the default in the game, so the game sees Ctrl-C as usual)
        wrapper = ('trap : INT; stty -a > "$0.before"; "$@"; echo "exit=$?" > "$0.exit"; '
                   'stty -a > "$0.after"; sleep 0.3')
        self.pid, self.fd = pty.fork()
        if self.pid == 0:
            os.environ.update(TERM='xterm', LANG='C.UTF-8', LC_ALL='C.UTF-8', COLUMNS=str(cols), LINES=str(rows))
            os.environ.update(env or {})
            os.execvp('bash', ['bash', '-c', wrapper, self.state_file] + argv)
        fcntl.ioctl(self.fd, termios.TIOCSWINSZ, struct.pack('HHHH', rows, cols, 0, 0))
        self.screen = pyte.Screen(cols, rows)
        self.stream = pyte.ByteStream(self.screen)
        self.t0 = time.time()
        self.chunks = []          # (time, bytes) for the recording and frame timing
        self.raw = bytearray()
        self.last_output = 0.0
        self.alive = True
        self.keys_sent = 0

    def now(self):
        return time.time() - self.t0

    def pump(self, timeout=0.0):
        """Read game output for up to timeout seconds."""
        end = time.time() + timeout
        while self.alive:
            r, _, _ = select.select([self.fd], [], [], max(0.0, end - time.time()))
            if not r:
                break
            try:
                data = os.read(self.fd, 65536)
            except OSError:
                data = b''
            if not data:
                self.alive = False
                break
            t = self.now()
            self.chunks.append((t, data))
            self.raw.extend(data)
            self.stream.feed(data)
            self.last_output = t
            if time.time() >= end:
                break

    def quiet_for(self):
        """Seconds since the last output (the screen is between frames when > 0.01)."""
        return self.now() - self.last_output

    def lines(self, rev_char=None):
        """Screen lines; with rev_char, spaces shown in reverse video are replaced by it."""
        lines = list(self.screen.display)
        if rev_char:
            for y in range(self.rows):
                row = self.screen.buffer[y]
                cells = [rev_char if row[x].reverse and row[x].data == ' ' else row[x].data or ' '
                         for x in range(self.cols)]
                lines[y] = ''.join(cells)
        return lines

    def reverse(self):
        """Set of (row, col) cells shown in reverse video."""
        out = set()
        for y in range(self.rows):
            line = self.screen.buffer[y]
            for x in range(self.cols):
                if line[x].reverse:
                    out.add((y, x))
        return out

    def send(self, s):
        if self.alive:
            try:
                os.write(self.fd, s.encode('latin-1'))
                self.keys_sent += 1
            except OSError:
                self.alive = False

    def wait_exit(self, timeout=8.0):
        end = time.time() + timeout
        while self.alive and time.time() < end:
            self.pump(0.1)
        status = None
        try:
            pid, st = os.waitpid(self.pid, os.WNOHANG if self.alive else 0)
            if pid:
                status = st
        except ChildProcessError:
            pass
        if self.alive:
            os.kill(self.pid, signal.SIGKILL)
            self.alive = False
        return status

    def errors(self):
        out = []
        for m in ERRORS.finditer(self.raw):
            start = self.raw.rfind(b'\n', 0, m.start()) + 1
            out.append(self.raw[start:m.end() + 60].decode('utf-8', 'replace'))
        return out

    def terminal_restored(self):
        """Compare terminal settings recorded before and after the game."""
        try:
            before = open(self.state_file + '.before').read()
            after = open(self.state_file + '.after').read()
        except OSError:
            return None
        return before == after

    def exit_code(self):
        try:
            return int(open(self.state_file + '.exit').read().strip().split('=')[1])
        except (OSError, ValueError, IndexError):
            return None

    def frame_gaps(self):
        """Intervals between output bursts (a burst is output separated by > 8 ms of quiet)."""
        starts, last = [], -1.0
        for t, _ in self.chunks:
            if t - last > 0.008:
                starts.append(t)
            last = t
        return [b - a for a, b in zip(starts, starts[1:])]

    def write_cast(self, path, title):
        with open(path, 'w') as f:
            f.write(json.dumps({'version': 2, 'width': self.cols, 'height': self.rows,
                                'timestamp': int(self.t0), 'title': title,
                                'env': {'TERM': 'xterm', 'SHELL': '/bin/bash'}}) + '\n')
            for t, data in self.chunks:
                f.write(json.dumps([round(t, 4), 'o', data.decode('utf-8', 'replace')]) + '\n')

    def cleanup(self):
        for ext in ('.before', '.after', '.exit'):
            try:
                os.unlink(self.state_file + ext)
            except OSError:
                pass


class Hands:
    """Presses keys like a person: tap() presses and releases a key,
    hold() keeps it pressed so the terminal repeats it."""

    def __init__(self, term, rng):
        self.term, self.rng = term, rng
        self.held = None
        self.next_repeat = 0.0
        self.sent = []  # (time, key) of every key press, the player knows what he pressed

    def _send(self, key):
        self.term.send(KEYS.get(key, key))
        self.sent.append((self.term.now(), key))
        if len(self.sent) > 400:
            del self.sent[:200]

    def presses_since(self, t, key):
        return sum(1 for ts, k in self.sent if ts > t and k == key)

    def tap(self, key):
        self.release()
        self._send(key)

    def hold(self, key):
        if self.held == key:
            return
        self._send(key)
        self.held = key
        self.next_repeat = self.term.now() + self.rng.uniform(0.35, 0.55)  # typematic delay

    def release(self):
        self.held = None

    def tick(self):
        now = self.term.now()
        if self.held and now >= self.next_repeat:
            self._send(self.held)
            self.next_repeat = now + self.rng.uniform(0.028, 0.038)  # ~30 repeats a second


class Eyes:
    """Remembers what was on the screen, so the player can react with a delay."""

    def __init__(self, term, view=None):
        self.term = term
        self.view = view or term.lines
        self.history = []

    def look(self):
        self.history.append((self.term.now(), self.view()))
        cutoff = self.term.now() - 2.0
        while len(self.history) > 2 and self.history[1][0] < cutoff:
            self.history.pop(0)

    def seen(self, delay):
        """Screen as it was delay seconds ago."""
        t = self.term.now() - delay
        best = self.history[0][1] if self.history else self.view()
        for ts, lines in self.history:
            if ts <= t:
                best = lines
            else:
                break
        return best


class Player:
    """Base class of game specific players and checks."""
    name = 'game'
    script = ''
    cycle = 0.1           # expected game cycle in seconds (for timing report), None if it varies
    reverse_char = None   # if set, spaces shown in reverse video are seen as this character
    reaction = (0.15, 0.3)  # reaction time range in seconds
    seen_at = 0.0         # time of the screen the player is looking at

    def __init__(self, mode, rng):
        self.mode, self.rng = mode, rng
        self.stats = {}
        self.events = []

    def start(self, hands):
        """Keys to press at the start (e.g. to leave a title screen)."""

    def decide(self, screen, hands, now):
        """Look at the (delayed) screen and press keys."""

    def check(self, screen, term):
        """Check the current screen, return list of problems."""
        return []

    def event(self, now, text):
        self.events.append((round(now, 2), text))


def play(player, argv, duration, seed=1, cast=None, mistakes=0.003, hesitation=0.005, tag=None, env=None):
    """Play one session. Returns a report dictionary."""
    rng = random.Random(seed)
    player.rng = rng
    term = Terminal(argv, tag=tag or player.name, env=env)
    view = lambda: term.lines(player.reverse_char)
    hands, eyes = Hands(term, rng), Eyes(term, view)
    problems = {}          # problem text -> [count, first time, screen]
    pending = {}           # problem seen once, reported if seen again on the next check
    next_look = next_decision = next_check = 0.0
    hesitate_until = 0.0
    last_checked_output = -1.0
    player.start(hands)
    while term.alive and term.now() < duration:
        term.pump(0.004)
        now = term.now()
        hands.tick()
        if now >= next_look:
            eyes.look()
            next_look = now + 0.02
        # check the screen only between frames, and report problems only
        # if they are still there on the next check (no half drawn frames)
        if now >= next_check and term.quiet_for() > 0.012 and term.last_output != last_checked_output:
            last_checked_output = term.last_output
            next_check = now + 0.05
            found = set(player.check(view(), term))
            for p in found:
                if p in pending:
                    rec = problems.setdefault(p, [0, round(now, 2), '\n'.join(view())])
                    rec[0] += 1
            pending = {p: now for p in found}
        if now >= next_decision:
            next_decision = now + rng.uniform(0.05, 0.12)
            if now < hesitate_until:
                continue
            if rng.random() < hesitation:  # player looks away for a moment
                hesitate_until = now + rng.uniform(0.4, 1.2)
                continue
            if rng.random() < mistakes:    # wrong key
                hands.tap(rng.choice(['up', 'down', 'left', 'right', '7', 'x', ' ', '1', '9']))
                continue
            delay = rng.uniform(*player.reaction)
            player.seen_at = now - delay
            player.decide(eyes.seen(delay), hands, now)
    timed_out = term.alive
    end = term.now()
    # the game tears its screen down when it ends: ignore what was seen only then
    problems = {k: v for k, v in problems.items() if timed_out or v[1] < end - 1.0 or v[0] > 20}
    final_screen = view()
    if term.alive:  # stop the game like a player would
        term.send('q')
    term.wait_exit()
    gaps = term.frame_gaps()
    gaps.sort()
    report = {
        'game': player.name, 'mode': ' '.join(argv[1:]) or 'default', 'seed': seed,
        'duration': round(term.now(), 1), 'ended': 'time limit' if timed_out else 'game over',
        'keys': term.keys_sent, 'exit_code': term.exit_code(),
        'terminal_restored': term.terminal_restored(),
        'cursor_shown': b'\x1b[?25h' in term.raw[-200:],
        'errors': term.errors(),
        'problems': {k: v for k, v in problems.items()},
        'frame_median': round(gaps[len(gaps) // 2], 4) if gaps else None,
        # share of frames that come on the cycle grid (a whole number of cycles after the previous one)
        'on_grid': round(sum(1 for g in gaps if g > player.cycle / 2 and
                             abs(g / player.cycle - round(g / player.cycle)) < 0.15) / len(gaps), 3)
                   if gaps and player.cycle else None,
        'expected_cycle': player.cycle,
        'stats': player.stats, 'events': player.events[:40],
        'final_screen': '\n'.join(final_screen),
    }
    if cast:
        term.write_cast(cast, f'{player.name} {report["mode"]} played by simulated human')
        report['cast'] = cast
    term.cleanup()
    return report


def summary(report):
    s = report['stats']
    lines = [f"{report['game']:9s} {report['mode']:8s} {report['duration']:6.1f}s {report['ended']:10s} "
             f"keys={report['keys']:5d} exit={report['exit_code']} restored={report['terminal_restored']} "
             f"cursor={report['cursor_shown']} errors={len(report['errors'])} problems={len(report['problems'])} " +
             (f"frames on cycle grid={report.get('on_grid')} (cycle {report['expected_cycle']:.3f}s)"
              if report['expected_cycle'] else f"median frame {report['frame_median']}s"),
             '          ' + ' '.join(f'{k}={v}' for k, v in s.items())]
    for e in report['errors'][:3]:
        lines.append('   ERROR: ' + e.strip())
    for p, (n, t, _) in list(report['problems'].items())[:8]:
        lines.append(f'   PROBLEM x{n} first at {t}s: {p}')
    return '\n'.join(lines)
