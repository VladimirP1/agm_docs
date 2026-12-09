#!/usr/bin/env python3
"""Convert an AGM .prg flash script to an OpenOCD TCL script."""
import re, sys

def main(src, dst):
    raw = open(src).read().splitlines()
    out = ['# generated from ' + src]
    i = 0
    while i < len(raw):
        line = raw[i].strip(); i += 1
        while line.endswith('\\'):
            line = line[:-1].strip() + ' ' + raw[i].strip(); i += 1
        m = re.match(r'^sir\s+\d+\s+-tdi\s+([0-9A-Fa-f]+)', line)
        if m:
            out.append(f'irscan agm.tap 0x{m.group(1)}'); continue
        m = re.match(r'^sdr\s+(\d+)\s+(.*)$', line)
        if m:
            bits = int(m.group(1)); rest = m.group(2)
            tdi = re.search(r'-tdi\s+([0-9A-Fa-f]+)', rest)
            tdo = re.search(r'-tdo\s+([0-9A-Fa-f]+)', rest)
            mask = re.search(r'-mask\s+([0-9A-Fa-f]+)', rest)
            wait = '-wait' in rest
            tdiv = tdi.group(1) if tdi else '0'
            out.append(f'set v [drscan agm.tap {bits} 0x{tdiv}]')
            if wait and mask:
                out.append(f'while {{[expr "0x$v & 0x{mask.group(1)}"] != 0}} {{ set v [drscan agm.tap {bits} 0x{tdiv}] }}')
            elif tdo and mask:
                mh = mask.group(1).lower()
                if bits <= 64:
                    out.append(f'if {{[expr "(0x$v ^ 0x{tdo.group(1)}) & 0x{mh}"] != 0}} {{ echo "MISMATCH line {i}" }}')
                elif set(mh) <= set('f'):
                    ndig = (bits + 3) // 4
                    out.append(f'set e [string tolower "{tdo.group(1)}"]')
                    out.append(f'while {{[string length $e] < {ndig}}} {{ set e "0$e" }}')
                    out.append(f'if {{[string tolower $v] ne $e}} {{ echo "PAGEMISMATCH line {i}" }}')
            continue
        m = re.match(r'^runtest\s+-tck\s+(\d+)', line)
        if m:
            out.append(f'runtest {m.group(1)}'); continue
    out.append('echo "done"')
    open(dst, 'w').write('\n'.join(out) + '\n')
    print(f'{dst}: {len(out)} lines')

if __name__ == '__main__':
    main(sys.argv[1], sys.argv[2])
