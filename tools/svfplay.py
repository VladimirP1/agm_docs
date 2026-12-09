#!/usr/bin/env python3
"""Minimal SVF player over pyftdi (FT232H/FT2232 MPSSE)."""
import re, sys, time
from pyftdi.jtag import JtagEngine
from pyftdi.bits import BitSequence

CHUNK_BITS = 256 * 8

def mkseq(hexstr, length):
    k = (length + 7) // 8
    raw = int(hexstr, 16).to_bytes(k, 'little')
    bs = BitSequence(bytes_=raw, length=8 * k)
    return bs[:length] if 8 * k != length else bs

def split_cmds(text):
    out, cur, depth = [], '', 0
    for ch in text:
        cur += ch
        if ch == '(':
            depth += 1
        elif ch == ')':
            depth -= 1
        elif ch == ';' and depth == 0:
            out.append(cur.strip()); cur = ''
    if cur.strip():
        out.append(cur.strip())
    return out

STATES = {'IDLE': 'run_test_idle', 'DRPAUSE': 'pause_dr',
          'IRPAUSE': 'pause_ir', 'RESET': 'test_logic_reset'}

class Player:
    def __init__(self, url, freq):
        self.eng = JtagEngine(frequency=freq)
        self.eng.configure(url)
        try:
            self.eng.controller.ftdi.set_latency_timer(1)
        except Exception:
            pass
        self.eng.reset()
        self.eng.go_idle()
        self.enddr = 'run_test_idle'
        self.endir = 'run_test_idle'
        self.mismatches = 0

    def _shift(self, bs, read):
        eng, res, pos = self.eng, BitSequence(), 0
        n = len(bs)
        while pos < n:
            part = bs[pos:pos + CHUNK_BITS]
            if read:
                eng.controller.write_with_read(part)
                eng.sync()
                res.append(eng.controller.read_from_buffer(len(part)))
            else:
                eng.controller.write(part, use_last=False)
            pos += len(part)
        eng.sync()
        return res

    def _goto(self, name):
        try:
            self.eng.change_state(name)
        except Exception as e:
            if 'Invalid TMS length' not in str(e):
                raise

    def sir(self, length, tdi):
        bs = mkseq(tdi, length)
        self.eng.write_ir(bs)
        self._goto(self.endir)

    def sdr(self, length, tdi, tdo=None, mask=None):
        out = mkseq(tdi, length)
        self.eng.change_state('shift_dr')
        compare = tdo is not None and mask is not None and int(mask, 16) != 0
        got = self._shift(out, read=compare)
        self.eng.change_state('update_dr')
        self._goto(self.enddr)
        if compare:
            g = int(got); e = int(tdo, 16); m = int(mask, 16)
            bad = (g ^ e) & m
            if bad:
                self.mismatches += 1
                pos = (bad & -bad).bit_length() - 1
                print(f'  TDO mismatch at bit {pos}', flush=True)
                return False
        return True

    def runtest(self, n):
        self._goto('run_test_idle')
        left = n
        while left > 0:
            k = min(left, CHUNK_BITS)
            self.eng.controller.write(BitSequence(0, length=k), use_last=False)
            left -= k
        self.eng.sync()
        self._goto('run_test_idle')

def main():
    url, freq, path = sys.argv[1], float(sys.argv[2]), sys.argv[3]
    stop = '--stop' in sys.argv
    p = Player(url, freq)
    t0 = time.time(); total = 0; done = 0
    cmds = split_cmds(open(path).read())
    total = len(cmds)
    for i, c in enumerate(cmds):
        c = re.sub(r'\(([^)]*)\)', lambda mm: '(' + re.sub(r'\s+', '', mm.group(1)) + ')', c)
        m = re.match(r'END(DR|IR)\s+(\w+)', c)
        if m:
            st = STATES.get(m.group(2), 'run_test_idle')
            if m.group(1) == 'DR': p.enddr = st
            else: p.endir = st
            continue
        m = re.match(r'STATE\s+(\w+)', c)
        if m:
            p._goto(STATES.get(m.group(1), 'run_test_idle')); continue
        m = re.match(r'RUNTEST\s+(\d+)\s+TCK', c)
        if m:
            p.runtest(int(m.group(1))); continue
        m = re.match(r'(SIR|SDR)\s+(\d+)\s+TDI\s*\(([0-9A-Fa-f]+)\)'
                     r'(?:\s+TDO\s*\(([0-9A-Fa-f]+)\)\s+MASK\s*\(([0-9A-Fa-f]+)\))?', c, re.S)
        if not m:
            continue
        kind, length, tdi = m.group(1), int(m.group(2)), m.group(3)
        if '--verbose' in sys.argv:
            print(f'cmd {i}: {kind} {length} tdo={m.group(4) is not None}', flush=True)
        ok = True
        if kind == 'SIR':
            p.sir(length, tdi)
        else:
            ok = p.sdr(length, tdi, m.group(4), m.group(5))
        if not ok and stop:
            print(f'Stopped at command {i}: TDO mismatch'); break
        if i % 10 == 0:
            print(f'{100*i//total:3d}%', flush=True)
    print(f'done in {time.time()-t0:.1f}s, mismatches={p.mismatches}, cmds={len(cmds)}')
    p.eng.close()
    return 1 if p.mismatches else 0

if __name__ == '__main__':
    sys.exit(main())
