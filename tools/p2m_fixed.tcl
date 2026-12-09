mww phys 0x40000000 1
set dcfg [read_memory 0x40000000 32 1]
set pid [read_memory 0x400000FE0 32 4]
echo "DMACCFG=$dcfg PID=$pid"
mww phys 0x40000008 0xFFFFFFFF
mww phys 0x4000000C 0xFFFFFFFF
foreach flow {2 6} {
    for {set id 0} {$id < 16} {incr id} {
        mww phys 0x40000110 0
        mww phys 0x40000008 0xFFFFFFFF
        mww phys 0x4000000C 0xFFFFFFFF
        mww phys 0x40017048 0
        for {set k 0} {$k < 16} {incr k} { read_memory 0x40017000 32 1 }
        mww phys 0x1FFF0904 0
        mww phys 0x40000100 0x40017000
        mww phys 0x40000104 0x1FFF0904
        mww phys 0x40000108 0
        mww phys 0x4000010C 0x88000004
        set cfg [expr {1 | (1 << 15) | ($flow << 11) | ($id << 1)}]
        mww phys 0x40000110 $cfg
        mww phys 0x40017048 1
        for {set k 0} {$k < 12} {incr k} { mww phys 0x40017000 [expr {0x41 + $k}] }
        sleep 1
        set tc [read_memory 0x40000014 32 1]
        set er [read_memory 0x40000018 32 1]
        set en [read_memory 0x4000001C 32 1]
        set ctl [read_memory 0x4000010C 32 1]
        set d [read_memory 0x1FFF0904 32 1]
        set fr [read_memory 0x40017018 32 1]
        set dm [read_memory 0x40017048 32 1]
        echo "P2MF id=$id flow=$flow tc=$tc er=$er en=$en ctl=$ctl d=$d fr=$fr dm=$dm"
        mww phys 0x40000110 0
        mww phys 0x40017048 0
        for {set k 0} {$k < 16} {incr k} { read_memory 0x40017000 32 1 }
    }
}
echo "p2m fixed done"
