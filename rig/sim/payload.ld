OUTPUT_FORMAT("elf32-sh")
ENTRY(_payload_main)

SECTIONS
{
        .all 0x06010000 : {
                *(.entry)
                *(.text .text.* .rodata .rodata.* .data .data.*)
                . = ALIGN(4);
        }
        .bss (NOLOAD) : { *(.bss .bss.* COMMON) }
        ASSERT(SIZEOF(.bss) == 0, "zeroed data, which nothing clears")
        /DISCARD/ : { *(.comment .note .note.* .eh_frame) }
}
