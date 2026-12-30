/* The image is the header's 0x1000 bytes, linked where the boot ROM copies them, then the start-up
 * program, linked where the header's code copies it. Its stack is above it, up to 0x06002000. */
OUTPUT_FORMAT("elf32-sh")
ENTRY(ip)

SECTIONS
{
        .ip 0x06002000 : AT(0) { *(.ip) }
        .boot 0x06001000 : AT(0x1000) {
                boot_start = .;
                *(.text .text.* .rodata .rodata.* .data .data.*)
                . = ALIGN(4);
                boot_end = .;
        }
        /* Nothing clears it, so there is to be none */
        .bss (NOLOAD) : { *(.bss .bss.* COMMON) }
        ASSERT(SIZEOF(.bss) == 0, "the start-up program has zeroed data")
        ASSERT(boot_end <= 0x06001C00, "the start-up program runs into its stack")
        /DISCARD/ : { *(.comment .note .note.* .eh_frame) }
}
