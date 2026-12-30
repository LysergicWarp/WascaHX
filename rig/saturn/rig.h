#pragma once
/* What the Saturn, the PC and the FPGA share in cart memory. The top megabyte of CS0, away from
 * what a RAM cartridge uses. stream.v has the places of the ring and its indexes. */
#ifndef __ASSEMBLER__

#include <stdbool.h>
#include <stdint.h>

/* All addresses are cache-through */
#define RIG_CONTROL ((rig_control_t *)0x23F00000)
#define RIG_RING    ((volatile uint32_t *)0x23F40000)

/* The ring's size in units of 4 bytes. The indexes count units and wrap with their 16 bits. */
#define RIG_RING_UNITS 0x10000

enum {
        RIG_STATE_NONE,
        RIG_STATE_READY,
        RIG_STATE_LOADING,
        RIG_STATE_RUNNING,
        RIG_STATE_DONE,
        RIG_STATE_BAD_SUM,
};

typedef struct {
        volatile uint16_t ring_write;   /* the Saturn's: where its next record goes */
        volatile uint16_t ring_read;    /* the FPGA's: all before this has been sent */
        volatile uint16_t pc_count;     /* the PC's: commands given, written after the command */
        volatile uint16_t saturn_count; /* the Saturn's: commands taken */
        volatile uint16_t state;        /* RIG_STATE_, kept over a restart */
        volatile uint16_t alive;        /* 0 from a restart until the start-up program runs */
        volatile uint32_t lost;         /* records that found no room */

        /* The PC's command: copy a program from the cart, check it, call it */
        volatile uint32_t source;       /* in the cart */
        volatile uint32_t target;       /* in work RAM */
        volatile uint32_t size;         /* in bytes, a multiple of 4 */
        volatile uint32_t sum;          /* of its longwords */
        volatile uint32_t entry;

        volatile uint32_t result;       /* what the program returned */
} rig_control_t;

/* A record in the ring: its kind (16 bits), its size in bytes (16 bits), its data, and filler up
 * to a multiple of 4 */
enum {
        RIG_ALIVE = 1,          /* version, the state before, records lost so far */
        RIG_RESULT = 2,         /* what the program returned */
        RIG_BAD_SUM = 3,        /* the sum found, the program was not started */
        RIG_TEXT = 0x10,
        RIG_RAM = 0x20,         /* an address, then the bytes from there */
};

#define RIG_BOOT_VERSION 1

/* Both return false, and count the record as lost, when the ring has no room */
bool rig_send(uint16_t kind, const void *data, uint16_t size);

/* size is a multiple of 4 and 4096 at most, address a multiple of 4 */
bool rig_send_ram(const volatile void *address, uint16_t size);

#endif
