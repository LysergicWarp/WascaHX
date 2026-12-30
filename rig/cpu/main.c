/* The FPGA's CPU: sets the memory bridge up, puts the Saturn's start-up program in the cart at each
 * restart, and keeps the cartridge ID. The USB link runs without it. */
#include <stdint.h>

#define BRIDGE          ((volatile uint32_t *)0x01000000)
#define BRIDGE_SNIFFER          0x8
#define BRIDGE_READ_CS0         0x9
#define BRIDGE_READ_CS1_CS2     0xa
#define BRIDGE_WRITE_CS0        0xb
#define BRIDGE_WRITE_CS1_CS2    0xc
#define BRIDGE_ID               0xf

#define LED             (*(volatile uint32_t *)0x02000000)
#define STATUS          (*(volatile uint32_t *)0x02000004)
#define STATUS_RUNNING  1u
#define PC_CART_ID      (*(volatile uint32_t *)0x02000008)

/* A 16-bit word at each longword, the byte at the even address in its low half */
#define CART            ((volatile uint32_t *)0x10000000)
#define CART_CONTROL    (CART + 0xf80000)       /* rig.h's rig_control_t, at 23F00000h */
#define CONTROL_ALIVE   5
#define CONTROL_WORDS   20

/* An ID of C0h to DFh makes the boot ROM cut its animation short, skip the language and clock
 * screens and still look for a cartridge game. The PC's ID is put in once that game runs. */
#define ID_START        0xffc0u

_Alignas(4) static const uint8_t boot_image[] = {
#embed "boot.bin"
};

static void
put_boot_image(void)
{
        const uint16_t *image = (const uint16_t *)boot_image;

        for (uint32_t i = 0; i < sizeof(boot_image) / 2; i++) {
                CART[i] = image[i];
        }
}

void
main(void)
{
        uint32_t restarts = STATUS >> 16;
        bool alive = false;

        BRIDGE[BRIDGE_SNIFFER] = 0;
        BRIDGE[BRIDGE_READ_CS0] = 0xffffffff;
        /* The CD block answers in CS2, the cart never */
        BRIDGE[BRIDGE_READ_CS1_CS2] = 0x0000ffff;
        BRIDGE[BRIDGE_WRITE_CS0] = 0xffffffff;
        BRIDGE[BRIDGE_WRITE_CS1_CS2] = 0x0000ffff;
        BRIDGE[BRIDGE_ID] = ID_START;

        /* The ring's two indexes are the stream's to clear */
        for (uint32_t i = 2; i < CONTROL_WORDS; i++) {
                CART_CONTROL[i] = 0;
        }
        put_boot_image();
        LED = 1;

        for (;;) {
                const uint32_t status = STATUS;

                if (status >> 16 != restarts) {
                        restarts = status >> 16;
                        LED = 0;
                        BRIDGE[BRIDGE_ID] = ID_START;
                        CART_CONTROL[CONTROL_ALIVE] = 0;
                        put_boot_image();
                        alive = false;
                        LED = 1;
                }
                /* Cart memory is left alone once the Saturn's program runs, for the others' sake */
                else if (alive) {
                        BRIDGE[BRIDGE_ID] = PC_CART_ID;
                }
                else if (status & STATUS_RUNNING) {
                        for (volatile int pause = 0; pause < 200; pause++) {
                        }
                        alive = CART_CONTROL[CONTROL_ALIVE] != 0;
                }
        }
}
