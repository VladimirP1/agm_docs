# Sweep PL080 destination-peripheral IDs for a UART-TX request (M2P).
# Requires UART configured and DMACR.TXDMAE set by the caller.
for {set id 0} {$id < 16} {incr id} {
    mww phys 0x40000008 0xFFFFFFFF
    mww phys 0x40000110 0
    mww phys 0x40000100 0x1FFF0900
    mww phys 0x40000104 0x40017000
    mww phys 0x40000108 0
    mww phys 0x4000010C 0x84000001
    set cfg [expr {1 | (1 << 15) | (1 << 11) | ($id << 6)}]
    mww phys 0x40000110 $cfg
    mww phys 0x40017048 0x2
    sleep 2
    set tc [read_memory 0x40000014 32 1]
    echo "TC $id $tc"
    mww phys 0x40000008 0xFFFFFFFF
    mww phys 0x40000110 0
    mww phys 0x40017048 0
}
echo "sweep done"
