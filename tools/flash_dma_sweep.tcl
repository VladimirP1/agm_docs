mww phys 0x40018000 0x80000000
mww phys 0x40018000 0
foreach flow {2 6} {
    for {set id 0} {$id < 16} {incr id} {
        mww phys 0x40000110 0
        mww phys 0x40000008 0xFFFFFFFF
        mww phys 0x4000000C 0xFFFFFFFF
        mww phys 0x1FFF0904 0
        mww phys 0x1FFF0908 0
        mww phys 0x40000100 0x40018038
        mww phys 0x40000104 0x1FFF0904
        mww phys 0x40000108 0
        mww phys 0x4000010C 0x8C480002
        set cfg [expr {1 | (1 << 15) | ($flow << 11) | ($id << 1)}]
        mww phys 0x40000110 $cfg
        mww phys 0x40018010 0x100
        mww phys 0x40018030 0x03000000
        mww phys 0x40018014 0x300
        mww phys 0x40018034 0x0
        mww phys 0x40018018 0x820
        mww phys 0x40018000 0x108121
        sleep 2
        set spcr [read_memory 0x40018000 32 1]
        set tc [read_memory 0x40000014 32 1]
        set er [read_memory 0x40000018 32 1]
        set d0 [read_memory 0x1FFF0904 32 1]
        set d1 [read_memory 0x1FFF0908 32 1]
        echo "FLDM id=$id flow=$flow spcr=$spcr tc=$tc er=$er d0=$d0 d1=$d1"
        mww phys 0x40000110 0
    }
}
echo "flash dma sweep done"
