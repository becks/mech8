#!/usr/bin/env python3
"""mechd: the MECH8 v1.1 board on this Pi's I2C, driven over OSC.

Wiring (board J4 -> Pi): GND -> pin 6, 3V3 -> pin 1, SDA -> pin 3, SCL -> pin 5. Needs dtparam=i2c_arm=on.
Runs as a service (mechd.service). Listens on UDP 9000:

  /mech/note  out(1-8) vel(0-127)  what the norns mod `mech` sends for MIDI notes; each output has a mode:
                                     pulse  note-on fires pulse_min..pulse_max ms by velocity, note-off ignored
                                     hold   on from note-on to note-off, hold_max ms at most
                                     lamp   on at velocity/127 (gamma 2.2) until note-off
  /mech/cc    out(1-8) val(0-127)  lamp outputs: level (0 = off)
  /mech/level out(1-8) x(0..1)     steady level, any mode (mechtest)
  /mech/pulse out(1-8) ms          full on for 5-200 ms (mechtest)
  /mech/off                        everything off
  /mech/reload                     read the settings again
  /mech/ping                       keepalive; answered with /mech/status board(0|1) on(count) to the norns (10111)

Settings: ~/dust/data/mech/mech.cfg (key=value, written by the mod's menu): ch, base (the mod's MIDI filter),
limit (outputs on at once, past it a new one is refused), pulse_min, pulse_max, hold_max, mode1..mode8.

Safety: everything off at start and exit; when pings stopped for 5 s after they had come (matron gone);
when a write fails (the board is looked for again every 2 s).
"""
import os, socket, struct, threading, time
import smbus2

ADDR, PORT, NORNS = 0x40, 9000, ('127.0.0.1', 10111)
CFG = os.path.expanduser('~/dust/data/mech/mech.cfg')
PING_TIMEOUT, RETRY = 5.0, 2.0
DEFAULTS = {'ch': 16, 'base': 36, 'limit': 8, 'pulse_min': 5, 'pulse_max': 50, 'hold_max': 2000}
DEFAULTS.update({'mode%d' % n: 'lamp' for n in range(1, 9)})
RANGES = {'ch': (0, 16), 'base': (0, 120), 'limit': (1, 8), 'pulse_min': (5, 200), 'pulse_max': (5, 200),
          'hold_max': (100, 5000)}
MODES = ('pulse', 'hold', 'lamp')


def log(*a):
    print('mechd:', *a, flush=True)


# ---------------------------------------------------------------- settings

cfg = dict(DEFAULTS)


def load_cfg():
    new = dict(DEFAULTS)
    try:
        with open(CFG) as f:
            for line in f:
                k, _, v = line.strip().partition('=')
                if k in RANGES:
                    lo, hi = RANGES[k]
                    try:
                        new[k] = min(max(int(float(v)), lo), hi)
                    except ValueError:
                        pass
                elif k in new and v in MODES:
                    new[k] = v
    except FileNotFoundError:
        pass
    if new['pulse_max'] < new['pulse_min']:
        new['pulse_max'] = new['pulse_min']
    cfg.clear(); cfg.update(new)
    log('settings', ' '.join('%s=%s' % (k, cfg[k]) for k in DEFAULTS))


# ---------------------------------------------------------------- board

class Board:
    def __init__(self):
        self.bus, self.ok, self.lock = None, False, threading.RLock()
        self.missing_logged = False
        self.levels = [0.0] * 8

    def open(self):
        with self.lock:
            try:
                if self.bus is None:
                    self.bus = smbus2.SMBus(1)
                w = self.bus.write_byte_data
                # sleep, all off, 200 Hz (the optocouplers are slow), totem-pole, wake with auto-increment
                w(ADDR, 0x00, 0x10)
                self.bus.write_i2c_block_data(ADDR, 0xFA, [0, 0, 0, 0x10])
                w(ADDR, 0xFE, 30); w(ADDR, 0x01, 0x04); w(ADDR, 0x00, 0x20)
                time.sleep(0.001)
                self.levels = [0.0] * 8
                if not self.ok:
                    log('board at 0x%02X' % ADDR)
                self.ok, self.missing_logged = True, False
            except OSError as e:
                if not self.missing_logged:
                    log('no board (looking again every %d s):' % RETRY, e)
                    self.missing_logged = True
                if self.bus is not None and isinstance(e, FileNotFoundError):
                    self.bus = None
                self.ok = False
            return self.ok

    def set(self, out, x):
        with self.lock:
            if not self.ok:
                return False
            if x <= 0:
                data = [0, 0, 0, 0x10]
            elif x >= 1:
                data = [0, 0x10, 0, 0]
            else:
                off = max(1, int(4095 * x ** 2.2))
                data = [0, 0, off & 0xFF, off >> 8]
            try:
                self.bus.write_i2c_block_data(ADDR, 0x06 + 4 * out, data)
                self.levels[out] = min(max(x, 0.0), 1.0)
                return True
            except OSError as e:
                log('write failed, board lost:', e)
                self.ok = False
                return False

    def all_off(self):
        with self.lock:
            self.levels = [0.0] * 8
            if self.ok:
                try:
                    self.bus.write_i2c_block_data(ADDR, 0xFA, [0, 0, 0, 0x10])
                except OSError as e:
                    log('write failed, board lost:', e)
                    self.ok = False


board = Board()
timers = [None] * 8
refused = {'count': 0, 'logged': 0.0}


def cancel(out):
    if timers[out]:
        timers[out].cancel()
        timers[out] = None


def off(out):
    cancel(out)
    board.set(out, 0)


def all_off():
    for out in range(8):
        cancel(out)
    board.all_off()


def turn_on(out, x, ms=None):
    others = sum(1 for i, level in enumerate(board.levels) if level > 0 and i != out)
    if others >= cfg['limit']:
        refused['count'] += 1
        if time.time() - refused['logged'] > 1:
            log('limit %d: refused %d' % (cfg['limit'], refused['count']))
            refused['logged'], refused['count'] = time.time(), 0
        return
    cancel(out)
    if board.set(out, x) and ms:
        timers[out] = threading.Timer(ms / 1000.0, off, (out,))
        timers[out].daemon = True
        timers[out].start()


def note(out, vel):
    mode = cfg['mode%d' % (out + 1)]
    if vel > 0:
        if mode == 'pulse':
            turn_on(out, 1, cfg['pulse_min'] + (cfg['pulse_max'] - cfg['pulse_min']) * vel / 127.0)
        elif mode == 'hold':
            turn_on(out, 1, cfg['hold_max'])
        else:
            turn_on(out, vel / 127.0)
    elif mode != 'pulse':
        off(out)


# ---------------------------------------------------------------- OSC

def osc_string(data, i):
    end = data.index(b'\0', i)
    return data[i:end].decode(), (end + 4) & ~3


def parse(data):
    path, i = osc_string(data, 0)
    tags, i = osc_string(data, i) if i < len(data) else (',', i)
    args = []
    for t in tags[1:]:
        if t == 'i': args.append(struct.unpack('>i', data[i:i + 4])[0]); i += 4
        elif t == 'f': args.append(struct.unpack('>f', data[i:i + 4])[0]); i += 4
        elif t == 'd': args.append(struct.unpack('>d', data[i:i + 8])[0]); i += 8
        elif t == 's': s, i = osc_string(data, i); args.append(s)
    return path, args


def pad(b):
    return b + b'\0' * (4 - len(b) % 4)


def message(path, *ints):
    return pad(path.encode()) + pad((',' + 'i' * len(ints)).encode()) + b''.join(struct.pack('>i', v) for v in ints)


def output(a):
    out = int(a[0]) - 1
    if not 0 <= out < 8:
        raise ValueError('output %s' % a[0])
    return out


def handle(path, a, sock):
    if path == '/mech/note' and len(a) >= 2: note(output(a), int(a[1]))
    elif path == '/mech/cc' and len(a) >= 2:
        out = output(a)
        if cfg['mode%d' % (out + 1)] == 'lamp':
            turn_on(out, int(a[1]) / 127.0) if int(a[1]) > 0 else off(out)
    elif path == '/mech/level' and len(a) >= 2:
        out = output(a)
        turn_on(out, float(a[1])) if float(a[1]) > 0 else off(out)
    elif path == '/mech/pulse' and len(a) >= 2: turn_on(output(a), 1, min(max(float(a[1]), 5), 200))
    elif path == '/mech/off': all_off()
    elif path == '/mech/reload': load_cfg()
    elif path == '/mech/ping':
        sock.sendto(message('/mech/status', int(board.ok), sum(1 for l in board.levels if l > 0)), NORNS)
        return True
    return False


def main():
    load_cfg()
    board.open()
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.bind(('0.0.0.0', PORT))
    sock.settimeout(0.5)
    log('listening on UDP %d' % PORT)
    last_ping, last_retry = None, time.time()
    try:
        while True:
            now = time.time()
            if not board.ok and now - last_retry > RETRY:
                last_retry = now
                board.open()
            if last_ping is not None and now - last_ping > PING_TIMEOUT:
                log('no ping for %d s: all off' % PING_TIMEOUT)
                all_off()
                last_ping = None
            try:
                data, _ = sock.recvfrom(1024)
            except socket.timeout:
                continue
            try:
                path, args = parse(data)
                if handle(path, args, sock):
                    last_ping = time.time()
            except (ValueError, IndexError, struct.error, UnicodeDecodeError) as e:
                log('skip:', e)
    finally:
        all_off()


if __name__ == '__main__':
    main()
