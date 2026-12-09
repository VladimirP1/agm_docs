mww phys 0x40000000 1
mww phys 0x40017048 0
mww phys 0x40000110 0
mww phys 0x40000008 0xFF
mww phys 0x40000010 0xFF
for {set id 0} {$id < 16} {incr id} {
    set cfg [expr {1 | (1 << 15) | (2 << 11) | ($id << 6)}]
    # idle control
    mww phys 0x40000110 0
    mww phys 0x40000008 0xFF
    mww phys 0x40000010 0xFF
    mww phys 0x1FFF0900 0xAABBCCDD
    mww phys 0x1FFF0904 0x11223344
    mww phys 0x40000100 0x1FFF0900
    mww phys 0x40000104 0x40018038
    mww phys 0x40000108 0
    mww phys 0x4000010C 0x84480002
    mww phys 0x40000110 $cfg
    sleep 1
    set idle_tc [read_memory 0x40000014 32 1]
    mww phys 0x40000110 0
    # flash TX final phase
    mww phys 0x40018000 0x80000000
    sleep 1
    mww phys 0x40018000 0
    mww phys 0x40000008 0xFF
    mww phys 0x40000010 0xFF
    mww phys 0x40000110 0
    mww phys 0x40000100 0x1FFF0900
    mww phys 0x40000104 0x40018038
    mww phys 0x40000108 0
    mww phys 0x4000010C 0x84480002
    mww phys 0x40000110 $cfg
    mww phys 0x40018010 0x100
    mww phys 0x40018030 0x03000000
    mww phys 0x40018014 0x300
    mww phys 0x40018034 0x0
    mww phys 0x40018018 0x800
    mww phys 0x40018000 0x8121
    set done 0
    for {set k 0} {$k < 50} {incr k} {
        set spcr [read_memory 0x40018000 32 1]
        if {[expr {$spcr & 2}] != 0} { set done 1; break }
        sleep 1
    }
    set tc [read_memory 0x40000014 32 1]
    set er [read_memory 0x40000018 32 1]
    set en [read_memory 0x4000001C 32 1]
    set ctl [read_memory 0x4000010C 32 1]
    set pd [read_memory 0x40018038 32 1]
    echo "FTX id=$id idle=$idle_tc done=$done spcr=$spcr tc=$tc er=$er en=$en ctl=$ctl pd=$pd"
    mww phys 0x40000110 0
}
echo "flash tx sweep done"
