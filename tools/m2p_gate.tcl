# id 0, DMACR=0 (TXDMAE off)
mww phys 0x40000110 0
mww phys 0x40000008 0xFFFFFFFF
mww phys 0x40017048 0
for {set k 0} {$k < 16} {incr k} { read_memory 0x40017000 32 1 }
mww phys 0x1FFF0900 0x44434241
mww phys 0x40000100 0x1FFF0900
mww phys 0x40000104 0x40017000
mww phys 0x40000108 0
mww phys 0x4000010C 0x84000004
mww phys 0x40000110 0x8801
sleep 3
set tc [read_memory 0x40000014 32 1]
set d0 [read_memory 0x40017000 32 1]
echo "GATE_OFF tc=$tc d=$d0"
mww phys 0x40000110 0
# id 0, DMACR=2 (TXDMAE on)
mww phys 0x40000008 0xFFFFFFFF
for {set k 0} {$k < 16} {incr k} { read_memory 0x40017000 32 1 }
mww phys 0x1FFF0900 0x44434241
mww phys 0x40000110 0x8801
mww phys 0x40017048 0x2
sleep 3
set tc [read_memory 0x40000014 32 1]
set d0 [read_memory 0x40017000 32 1]
echo "GATE_ON tc=$tc d=$d0"
mww phys 0x40000110 0
mww phys 0x40017048 0
