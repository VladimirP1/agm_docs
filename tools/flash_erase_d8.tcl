mww phys 0x40018000 0x80000000
sleep 1
mww phys 0x40018000 0
# WREN
mww phys 0x40018010 0x100
mww phys 0x40018030 0x06
mww phys 0x40018000 0x2401
for {set k 0} {$k < 50} {incr k} { set s [read_memory 0x40018000 32 1]; if {[expr {$s & 2}]} { break }; sleep 1 }
# 64KB block erase 0xD8 at 0x60000
mww phys 0x40018000 0x80000000
mww phys 0x40018000 0
mww phys 0x40018010 0x400
mww phys 0x40018030 0x000006D8
mww phys 0x40018000 0x2401
for {set k 0} {$k < 50} {incr k} { set s [read_memory 0x40018000 32 1]; if {[expr {$s & 2}]} { break }; sleep 1 }
echo "D8 spcr=$s"
sleep 100
