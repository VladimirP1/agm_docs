for {set id 0} {$id < 16} {incr id} {
    mww phys 0x40017048 0
    mww phys 0x40000008 0xFFFFFFFF
    mww phys 0x40000110 0
    for {set k 0} {$k < 16} {incr k} { read_memory 0x40017000 32 1 }
    mww phys 0x40000100 0x40017000
    mww phys 0x40000104 0x1FFF0904
    mww phys 0x40000108 0
    mww phys 0x4000010C 0x88000001
    set cfg [expr {1 | (1 << 15) | (2 << 11) | ($id << 6)}]
    mww phys 0x40000110 $cfg
    mww phys 0x40017048 0x1
    for {set k 0} {$k < 8} {incr k} { mww phys 0x40017000 0x41 }
    sleep 2
    set tc [read_memory 0x40000014 32 1]
    echo "RXTC $id $tc"
    mww phys 0x40000008 0xFFFFFFFF
    mww phys 0x40000110 0
    mww phys 0x40017048 0
}
echo "rx sweep done"
