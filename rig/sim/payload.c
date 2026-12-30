#include "../saturn/rig.h"

/* What the simulated PC pushes: it streams a block of work RAM that changes every round, as a test
 * would every frame. world.cpp makes the same numbers and compares. */

#define ROUNDS 8
#define BLOCK_LONGS 256

/* Not part of the image: written before it is read */
#define BLOCK ((uint32_t *)0x06040000)

#define CART_ID (*(volatile uint16_t *)0x24FFFFFE)

[[gnu::section(".entry")]] uint32_t
payload_main(void)
{
        uint32_t x = 0x12345678;
        uint32_t id = CART_ID;

#ifdef HANG
        rig_send(RIG_TEXT, "stuck", 5);
        for (;;) {
        }
#endif
        rig_send(RIG_TEXT, "hello from work RAM", 19);
        rig_send(RIG_TEXT, &id, sizeof(id));
        for (int round = 0; round < ROUNDS; round++) {
                for (int i = 0; i < BLOCK_LONGS; i++) {
                        x ^= x << 13;
                        x ^= x >> 17;
                        x ^= x << 5;
                        BLOCK[i] = x;
                }
                rig_send_ram(BLOCK, BLOCK_LONGS * 4);
        }
        return x;
}
