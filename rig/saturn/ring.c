#include "rig.h"

/* Room for a record of so many units, its first unit in at */
static bool
ring_room(uint32_t units, uint16_t *at)
{
        rig_control_t *control = RIG_CONTROL;
        const uint16_t write = control->ring_write;
        const uint16_t used = write - control->ring_read;

        /* One unit stays free: a full ring would look like an empty one */
        if (units > (uint32_t)(RIG_RING_UNITS - 1 - used)) {
                control->lost++;
                return false;
        }
        *at = write;
        return true;
}

bool
rig_send(uint16_t kind, const void *data, uint16_t size)
{
        const uint8_t *from = data;
        uint16_t at;

        if (!ring_room(1 + ((uint32_t)size + 3) / 4, &at)) {
                return false;
        }
        RIG_RING[at++] = (uint32_t)kind << 16 | size;
        for (uint32_t done = 0; done < size; done += 4) {
                uint32_t unit = 0;

                for (uint32_t i = 0; i < 4; i++) {
                        unit = unit << 8 | (done + i < size ? *from++ : 0);
                }
                RIG_RING[at++] = unit;
        }
        RIG_CONTROL->ring_write = at;
        return true;
}

bool
rig_send_ram(const volatile void *address, uint16_t size)
{
        const volatile uint32_t *from = address;
        uint16_t at;

        if (!ring_room(2 + size / 4, &at)) {
                return false;
        }
        RIG_RING[at++] = (uint32_t)RIG_RAM << 16 | (uint16_t)(size + 4);
        RIG_RING[at++] = (uint32_t)address;
        for (uint32_t left = size / 4; left; left--) {
                RIG_RING[at++] = *from++;
        }
        RIG_CONTROL->ring_write = at;
        return true;
}
