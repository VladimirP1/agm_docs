mww phys 0x40018000 0x80000000
sleep 1
mww phys 0x40018000 0
# JEDEC: 0x9F, RX 3, SPCR divider2|LE|phase1|start = 0x2411
mww phys 0x40018010 0x100
mww phys 0x40018030 0x9F
mww phys 0x40018014 0x320
mww phys 0x40018000 0x2411
for {set k 0} {$k < 50} {incr k} { set s [read_memory 0x40018000 32 1]; if {[expr {$s & 2}]} { break }; sleep 1 }
echo "JEDEC spcr=$s data=[read_memory 0x40018034 32 1]"
# status: 0x05, RX 1
mww phys 0x40018000 0x80000000
mww phys 0x40018000 0
mww phys 0x40018010 0x100
mww phys 0x40018030 0x05
mww phys 0x40018014 0x120
mww phys 0x40018000 0x2411
for {set k 0} {$k < 50} {incr k} { set s [read_memory 0x40018000 32 1]; if {[expr {$s & 2}]} { break }; sleep 1 }
echo "STATUS spcr=$s data=[read_memory 0x40018034 32 1]"
# WREN
mww phys 0x40018000 0x80000000
mww phys 0x40018000 0
mww phys 0x40018010 0x100
mww phys 0x40018030 0x06
mww phys 0x40018000 0x2401
for {set k 0} {$k < 50} {incr k} { set s [read_memory 0x40018000 32 1]; if {[expr {$s & 2}]} { break }; sleep 1 }
# erase 0x20 at 0x60000
mww phys 0x40018000 0x80000000
mww phys 0x40018000 0
mww phys 0x40018010 0x400
mww phys 0x40018030 0x00000620
mww phys 0x40018000 0x2401
for {set k 0} {$k < 50} {incr k} { set s [read_memory 0x40018000 32 1]; if {[expr {$s & 2}]} { break }; sleep 1 }
echo "ERASE spcr=$s"
sleep 50
# read 4 bytes at 0x60100
mww phys 0x40018000 0x80000000
mww phys 0x40018000 0
mww phys 0x40018010 0x400
mww phys 0x40018030 0x00010603
mww phys 0x40018014 0x420
mww phys 0x40018000 0x2411
for {set k 0} {$k < 50} {incr k} { set s [read_memory 0x40018000 32 1]; if {[expr {$s & 2}]} { break }; sleep 1 }
echo "READ60100 spcr=$s data=[read_memory 0x40018034 32 1]"
