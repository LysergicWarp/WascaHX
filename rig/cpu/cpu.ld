/* 16 KB of block RAM, loaded with the gateware. 1 KB at its end is the stack's. */
ENTRY(_start)
_start = 0;

SECTIONS
{
        .all 0 : {
                *(.start)
                *(.text .text.* .rodata .rodata.* .srodata .srodata.* .data .data.* .sdata .sdata.*)
                . = ALIGN(4);
        }
        .bss (NOLOAD) : { *(.bss .bss.* .sbss .sbss.* COMMON) }
        ASSERT(SIZEOF(.bss) == 0, "the program has zeroed data, and nothing clears it")
        ASSERT(SIZEOF(.all) <= 0x3C00, "the program runs into its stack")
        /DISCARD/ : { *(.comment .note .note.* .eh_frame .riscv.attributes) }
}
