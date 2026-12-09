#!/usr/bin/env python3
import sys, usb.core, time
from pyftdi.jtag import JtagEngine, JtagController
from pyftdi.bits import BitSequence

def recover():
    d = usb.core.find(idVendor=0x0403, idProduct=0x6014)
    if d:
        try: d.reset()
        except Exception: pass
        time.sleep(0.4)
        for ep in (0x81, 0x02):
            try: d.clear_halt(ep)
            except Exception: pass
        time.sleep(0.4)

swap = 'swap' in sys.argv
if swap:
    JtagController.TDI_BIT, JtagController.TDO_BIT = JtagController.TDO_BIT, JtagController.TDI_BIT
recover()
eng = JtagEngine(frequency=1e6)
eng.configure('ftdi://0x0403:0x6014/1')
try: eng.controller.ftdi.set_latency_timer(1)
except Exception: pass
eng.reset(); eng.go_idle()
eng.write_ir(BitSequence(6, length=10))
data = eng.read_dr(32)
print(('swap ' if swap else 'default ') + f'IDCODE = 0x{int(data):08x}')
eng.close()
