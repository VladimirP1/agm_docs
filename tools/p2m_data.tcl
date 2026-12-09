for {set id 0} {$id < 16} {incr id} {
    mww phys 0x40000110 0
    mww phys 0x40000008 0xFFFFFFFF
    mww phys 0x4000000C 0xFFFFFFFF
    mww phys 0x40017048 0
    for {set k 0} {$k < 16} {incr k} { read_memory 0x40017000 32 1 }
    mww phys 0x1FFF0904 0x0
    mww phys 0x40000100 0x40017000
    mww phys 0x40000104 0x1FFF0904
    mww phys 0x40000108 0
    mww phys 0x4000010C 0x88000004
    set cfg [expr {1 | (1 << 15) | (2 << 11) | ($id << 6)}]
    mww phys 0x40000110 $cfg
    mww phys 0x40017048 0x1
    mww phys 0x40017000 0x41
    mww phys 0x40017000 0x42
    mww phys 0x40017000 0x43
    mww phys 0x40017000 0x44
    sleep 3
    set tc [read_memory 0x40000014 32 1]
    set fr [read_memory 0x40017018 32 1]
    set d [read_memory 0x1FFF0904 32 1]
    echo "P2M $id tc=$tc fr=$fr d=$d"
    mww phys 0x40000110 0
    mww phys 0x40017048 0
}
echo "p2m done"
