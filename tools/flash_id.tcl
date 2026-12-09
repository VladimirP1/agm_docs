mww phys 0x40018000 0x80000000
sleep 1
mww phys 0x40018000 0
# JEDEC ID 0x9F, 3 bytes RX
mww phys 0x40018010 0x100
mww phys 0x40018030 0x9F000000
mww phys 0x40018014 0x320
mww phys 0x40018000 0x8421
set done 0
for {set k 0} {$k < 50} {incr k} { set s [read_memory 0x40018000 32 1]; if {[expr {$s & 2}]} { set done 1; break }; sleep 1 }
echo "JEDEC done=$done spcr=$s data=[read_memory 0x40018034 32 1]"
# status register 0x05, 1 byte RX
mww phys 0x40018000 0x80000000
sleep 1
mww phys 0x40018000 0
mww phys 0x40018010 0x100
mww phys 0x40018030 0x05000000
mww phys 0x40018014 0x120
mww phys 0x40018000 0x8421
set done 0
for {set k 0} {$k < 50} {incr k} { set s [read_memory 0x40018000 32 1]; if {[expr {$s & 2}]} { set done 1; break }; sleep 1 }
echo "STATUS done=$done spcr=$s data=[read_memory 0x40018034 32 1]"
