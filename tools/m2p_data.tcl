for {set id 0} {$id < 16} {incr id} {
    mww phys 0x40000110 0
    mww phys 0x40000008 0xFFFFFFFF
    mww phys 0x4000000C 0xFFFFFFFF
    mww phys 0x40017048 0
    for {set k 0} {$k < 16} {incr k} { read_memory 0x40017000 32 1 }
    mww phys 0x1FFF0900 0x44434241
    mww phys 0x40000100 0x1FFF0900
    mww phys 0x40000104 0x40017000
    mww phys 0x40000108 0
    mww phys 0x4000010C 0x84000004
    set cfg [expr {1 | (1 << 15) | (1 << 11) | ($id << 6)}]
    mww phys 0x40000110 $cfg
    mww phys 0x40017048 0x2
    sleep 3
    set tc [read_memory 0x40000014 32 1]
    set fr [read_memory 0x40017018 32 1]
    set d0 [read_memory 0x40017000 32 1]
    set d1 [read_memory 0x40017000 32 1]
    set d2 [read_memory 0x40017000 32 1]
    set d3 [read_memory 0x40017000 32 1]
    echo "M2P $id tc=$tc fr=$fr d=$d0,$d1,$d2,$d3"
    mww phys 0x40000110 0
    mww phys 0x40017048 0
}
echo "m2p done"
