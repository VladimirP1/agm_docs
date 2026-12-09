# OFF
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
mww phys 0x40017048 0
sleep 3
set tc [read_memory 0x40000014 32 1]
set fr [read_memory 0x40017018 32 1]
set d [read_memory 0x40017000 32 1]
echo "G2_OFF tc=$tc fr=$fr d=$d"
# ON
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
mww phys 0x40017048 0x2
sleep 3
set tc [read_memory 0x40000014 32 1]
set fr [read_memory 0x40017018 32 1]
set d [read_memory 0x40017000 32 1]
echo "G2_ON tc=$tc fr=$fr d=$d"
mww phys 0x40000110 0
mww phys 0x40017048 0
