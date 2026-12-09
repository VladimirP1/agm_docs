mww phys 0x40018000 0x80000000
sleep 1
mww phys 0x40018000 0
mww phys 0x40018010 0x100
mww phys 0x40018030 0x9F
mww phys 0x40018014 0x320
mww phys 0x40018000 0x8411
for {set k 0} {$k < 50} {incr k} { set s [read_memory 0x40018000 32 1]; if {[expr {$s & 2}]} { break }; sleep 1 }
echo "JEDEC spcr=$s data=[read_memory 0x40018034 32 1]"
mww phys 0x40018000 0x80000000
sleep 1
mww phys 0x40018000 0
mww phys 0x40018010 0x100
mww phys 0x40018030 0x05
mww phys 0x40018014 0x120
mww phys 0x40018000 0x8411
for {set k 0} {$k < 50} {incr k} { set s [read_memory 0x40018000 32 1]; if {[expr {$s & 2}]} { break }; sleep 1 }
echo "STATUS spcr=$s data=[read_memory 0x40018034 32 1]"
