mww phys 0x40000030 1
mww phys 0x40000110 0
mww phys 0x40000130 0
for {set k 0} {$k < 20} {incr k} { if {[expr {[read_memory 0x4000001C 32 1] & 0x3}] == 0} { break }; sleep 1 }
mww phys 0x1FFF0900 0xAABBCCDD
mww phys 0x1FFF0904 0x11223344
foreach rst {1 0} {
    mww phys 0x40018000 [expr {$rst ? 0x80000000 : 0}]
    sleep 1
    mww phys 0x40000110 0
    for {set k 0} {$k < 20} {incr k} { if {[expr {[read_memory 0x4000001C 32 1] & 1}] == 0} { break }; sleep 1 }
    mww phys 0x40000008 0xFF
    mww phys 0x40000010 0xFF
    mww phys 0x40018038 0xDEADBEEF
    mww phys 0x40000100 0x1FFF0900
    mww phys 0x40000104 0x40018038
    mww phys 0x40000108 0
    mww phys 0x4000010C 0x85489000
    mww phys 0x40000110 0xA885
    sleep 1
    echo "RST=$rst en=[read_memory 0x4000001C 32 1] tc=[read_memory 0x40000014 32 1] pd=[read_memory 0x40018038 32 1]"
    mww phys 0x40000110 0
}
echo "reset test done"
