mww phys 0x40018000 0x80000000
sleep 1
mww phys 0x40018000 0
# JEDEC
mww phys 0x40018010 0x100
mww phys 0x40018030 0x9F
mww phys 0x40018014 0x320
mww phys 0x40018000 0x2811
for {set k 0} {$k < 50} {incr k} { set s [read_memory 0x40018000 32 1]; if {[expr {$s & 2}]} { break }; sleep 1 }
echo "JEDEC data=[read_memory 0x40018034 32 1]"
# status
mww phys 0x40018000 0x80000000
sleep 1
mww phys 0x40018000 0
mww phys 0x40018010 0x100
mww phys 0x40018030 0x05
mww phys 0x40018014 0x120
mww phys 0x40018000 0x2811
for {set k 0} {$k < 50} {incr k} { set s [read_memory 0x40018000 32 1]; if {[expr {$s & 2}]} { break }; sleep 1 }
echo "STATUS data=[read_memory 0x40018034 32 1]"
# WREN
mww phys 0x40018000 0x80000000
sleep 1
mww phys 0x40018000 0
mww phys 0x40018010 0x100
mww phys 0x40018030 0x06
mww phys 0x40018000 0x2801
for {set k 0} {$k < 50} {incr k} { set s [read_memory 0x40018000 32 1]; if {[expr {$s & 2}]} { break }; sleep 1 }
# erase 0x20 at 0x60000: data 0x20,0x06,0x00,0x00 (LSB first)
mww phys 0x40018010 0x400
mww phys 0x40018030 0x00000620
mww phys 0x40018000 0x2801
for {set k 0} {$k < 50} {incr k} { set s [read_memory 0x40018000 32 1]; if {[expr {$s & 2}]} { break }; sleep 1 }
echo "ERASE start spcr=$s"
# status poll
for {set t 0} {$t < 200} {incr t} {
    mww phys 0x40018000 0x80000000
    mww phys 0x40018000 0
    mww phys 0x40018010 0x100
    mww phys 0x40018030 0x05
    mww phys 0x40018014 0x120
    mww phys 0x40018000 0x2811
    for {set k 0} {$k < 50} {incr k} { set s [read_memory 0x40018000 32 1]; if {[expr {$s & 2}]} { break }; sleep 1 }
    set st [read_memory 0x40018034 32 1]
    if {[expr {$st & 1}] == 0} { break }
    sleep 1
}
echo "STATUS after erase st=$st"
# read 4 bytes at 0x60100: 0x03,0x06,0x01,0x00
mww phys 0x40018000 0x80000000
mww phys 0x40018000 0
mww phys 0x40018010 0x400
mww phys 0x40018030 0x00010603
mww phys 0x40018014 0x420
mww phys 0x40018000 0x2811
for {set k 0} {$k < 50} {incr k} { set s [read_memory 0x40018000 32 1]; if {[expr {$s & 2}]} { break }; sleep 1 }
echo "READ60100 data=[read_memory 0x40018034 32 1]"
