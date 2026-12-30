#include "rig.h"

/* A-Bus set register, CS0 and CS1. CS0 gets 4 waits, one more than Sega's cartridges, the wait
 * line and a clock between a read and the next access. CS1 keeps the boot ROM's setting. */
#define SCU_ASR0 (*(volatile uint32_t *)0x25FE00B0)
#define ASR0_RIG 0x34401FF0

/* Cache control: purge every line */
#define SH2_CCR (*(volatile uint8_t *)0xFFFFFE92)
#define CCR_PURGE 0x10

typedef uint32_t rig_program_t(void);

static void
take_command(rig_control_t *control)
{
        const volatile uint32_t *from = (const volatile uint32_t *)control->source;
        volatile uint32_t *to = (volatile uint32_t *)control->target;
        const uint32_t longs = control->size / 4;
        const uint32_t expected = control->sum;
        rig_program_t *program = (rig_program_t *)control->entry;
        uint32_t sum = 0;
        uint32_t result;

        /* Taken before it runs: a program that never returns is not run again after a restart */
        control->state = RIG_STATE_LOADING;
        control->saturn_count = control->pc_count;

        for (uint32_t i = 0; i < longs; i++) {
                to[i] = from[i];
        }
        /* Over the copy, so the cart, the bus and work RAM are all behind it */
        for (uint32_t i = 0; i < longs; i++) {
                sum += to[i];
        }
        if (sum != expected) {
                rig_send(RIG_BAD_SUM, &sum, sizeof(sum));
                control->state = RIG_STATE_BAD_SUM;
                return;
        }
        SH2_CCR |= CCR_PURGE;

        control->state = RIG_STATE_RUNNING;
        result = program();
        control->result = result;
        rig_send(RIG_RESULT, &result, sizeof(result));
        control->state = RIG_STATE_DONE;
}

/* Entered from start.sx with interrupts masked and the stack below 0x06002000 */
[[noreturn]] void
boot_main(void)
{
        rig_control_t *control = RIG_CONTROL;
        uint32_t alive[3];

        /* The A-Bus has to be idle after a read when this is written (SCU caution 11) */
        (void)control->alive;
        SCU_ASR0 = ASR0_RIG;

        alive[0] = RIG_BOOT_VERSION;
        alive[1] = control->state;
        alive[2] = control->lost;
        rig_send(RIG_ALIVE, alive, sizeof(alive));
        control->state = RIG_STATE_READY;
        control->alive = 1;

        for (;;) {
                if (control->pc_count != control->saturn_count) {
                        take_command(control);
                }
        }
}
