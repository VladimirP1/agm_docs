# global DMAC enable at 0x30
mww phys 0x40000030 1
echo "CFG30 [read_memory 0x40000030 32 1]"
# reclaim channels 0 and 1 (ROM residue), wait for disable
mww phys 0x40000110 0
mww phys 0x40000130 0
for {set k 0} {$k < 20} {incr k} {
    set en [read_memory 0x4000001C 32 1]
    if {[expr {$en & 0x3}] == 0} { break }
    sleep 1
}
echo "EN_AFTER_DISABLE [read_memory 0x4000001C 32 1]"
mww phys 0x40000008 0xFF
mww phys 0x40000010 0xFF
mww phys 0x40017048 0
mww phys 0x1FFF0900 0xAABBCCDD
mww phys 0x1FFF0904 0x11223344
mww phys 0x40018038 0xDEADBEEF

# flow 5 config (SDK DMAMemory2PeriFlash): DestPeripheral=2, SrcPeripheral=2, TS=0
mww phys 0x40000100 0x1FFF0900
mww phys 0x40000104 0x40018038
mww phys 0x40000108 0
mww phys 0x4000010C 0x85489000
mww phys 0x40000110 0xA885
sleep 1
echo "FLOW5_IDLE en=[read_memory 0x4000001C 32 1] tc=[read_memory 0x40000014 32 1] pd=[read_memory 0x40018038 32 1]"
mww phys 0x40000110 0
for {set k 0} {$k < 20} {incr k} { if {[expr {[read_memory 0x4000001C 32 1] & 1}] == 0} { break }; sleep 1 }

# flash TX transaction with flow 5
mww phys 0x40018000 0x80000000
sleep 1
mww phys 0x40018000 0
mww phys 0x40018038 0xDEADBEEF
mww phys 0x40000008 0xFF
mww phys 0x40000010 0xFF
mww phys 0x40000100 0x1FFF0900
mww phys 0x40000104 0x40018038
mww phys 0x40000108 0
mww phys 0x4000010C 0x85489000
mww phys 0x40000110 0xA885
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
echo "FLOW5_TX done=$done spcr=$spcr tc=[read_memory 0x40000014 32 1] er=[read_memory 0x40000018 32 1] en=[read_memory 0x4000001C 32 1] pd=[read_memory 0x40018038 32 1]"
mww phys 0x40000110 0

# flow 1 comparison (M2P DMAC-controlled, TS=2)
mww phys 0x40018000 0x80000000
sleep 1
mww phys 0x40018000 0
mww phys 0x40018038 0xDEADBEEF
mww phys 0x40000008 0xFF
mww phys 0x40000010 0xFF
mww phys 0x40000100 0x1FFF0900
mww phys 0x40000104 0x40018038
mww phys 0x40000108 0
mww phys 0x4000010C 0x85489002
mww phys 0x40000110 0xA881
mww phys 0x40018010 0x100
mww phys 0x40018030 0x03000000
mww phys 0x40018014 0x300
mww phys 0x40018034 0x0
mww phys 0x40018018 0x800
mww phys 0x40018000 0x8121
set done1 0
for {set k 0} {$k < 50} {incr k} {
    set spcr [read_memory 0x40018000 32 1]
    if {[expr {$spcr & 2}] != 0} { set done1 1; break }
    sleep 1
}
echo "FLOW1_TX done=$done1 spcr=$spcr tc=[read_memory 0x40000014 32 1] er=[read_memory 0x40000018 32 1] en=[read_memory 0x4000001C 32 1] pd=[read_memory 0x40018038 32 1]"
mww phys 0x40000110 0

# soft request positive control on requestor 2 (M2P)
mww phys 0x40018038 0xDEADBEEF
mww phys 0x40000008 0xFF
mww phys 0x40000010 0xFF
mww phys 0x40000100 0x1FFF0900
mww phys 0x40000104 0x40018038
mww phys 0x40000108 0
mww phys 0x4000010C 0x85489000
mww phys 0x40000110 0xA885
mww phys 0x40000020 0x4
sleep 1
echo "SOFT2 pd=[read_memory 0x40018038 32 1] tc=[read_memory 0x40000014 32 1] er=[read_memory 0x40000018 32 1] en=[read_memory 0x4000001C 32 1]"
mww phys 0x40000110 0
echo "tx fixed done"
