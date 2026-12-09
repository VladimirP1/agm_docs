ENTRY(Reset_Handler)

MEMORY
{
    SRAM (rwx) : ORIGIN = 0x1FFF0000, LENGTH = 56K
}

PHDRS
{
    code PT_LOAD FLAGS(5);
    data PT_LOAD FLAGS(6);
    stack PT_GNU_STACK FLAGS(6);
}

__stack_top__ = ORIGIN(SRAM) + LENGTH(SRAM);
__stack_limit__ = __stack_top__ - 8192;

SECTIONS
{
    .vectors ORIGIN(SRAM) : ALIGN(256)
    {
        __vector_table__ = .;
        KEEP(*(.vectors))
    } > SRAM :code

    .text : ALIGN(4)
    {
        *(.text .text.*)
        *(.rodata .rodata.*)
        . = ALIGN(4);
    } > SRAM :code

    /* ROM copies the entire raw payload to SRAM: VMA equals LMA. */
    .data : ALIGN(4)
    {
        __data_start__ = .;
        *(.data .data.*)
        . = ALIGN(4);
        __data_end__ = .;
    } > SRAM :data
    __payload_end__ = .;

    .bss (NOLOAD) : ALIGN(4)
    {
        __bss_start__ = .;
        *(.bss .bss.*)
        *(COMMON)
        . = ALIGN(8);
        __bss_end__ = .;
    } > SRAM :data

    /DISCARD/ :
    {
        *(.comment)
        *(.note*)
        *(.eh_frame*)
        *(.ARM.exidx*)
        *(.ARM.extab*)
    }
}

ASSERT(__vector_table__ == 0x1FFF0000, "vector base must match ROM load destination")
ASSERT(__bss_end__ <= __stack_limit__, "image and BSS must leave at least 8 KiB for stack")
ASSERT(__payload_end__ <= __stack_limit__, "payload overlaps reserved stack")
ASSERT(__stack_top__ == 0x1FFFE000, "stack must end at ROM workspace")
