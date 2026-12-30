// Beetle Saturn in the stand-in's place: the real boot ROM, both SH-2s and the rest of the console,
// with rig_tb.v's cartridge in its slot (Beetle's cart/host.h).
//
// Beetle runs until it accesses the cartridge or 1000 of its clocks have gone by, then rig_tb.v
// catches up. While the cartridge is idle rig_tb.v is left where it is, all but KEEP ahead of an
// access, so that the bridge sees the access with its own surroundings.
#include <dlfcn.h>
#include <sys/stat.h>

#include <algorithm>
#include <cstdarg>
#include <cstdio>
#include <cstdlib>
#include <cstring>

#include <libretro.h>

#include "host.h"
#include "saturn.h"

namespace rig
{

namespace
{

constexpr int64_t CLOCK = 35; // ns
constexpr int64_t KEEP = 1000;

class Beetle : public Saturn
{
  public:
    explicit Beetle(const char *core)
    {
        self = this;
        start_us = 30e6;
        library = dlopen(core, RTLD_NOW | RTLD_LOCAL);
        if (!library)
        {
            fprintf(stderr, "%s\n", dlerror());
            exit(1);
        }
    }

    void restart() override
    {
        if (thread.live)
            off = true;
        else
            thread.start([this] { main(); }, 16 << 20);
    }

    // The last picture, for a look at a start that failed
    void finish() override
    {
        FILE *f = picture.empty() ? nullptr : fopen("saturn.ppm", "wb");
        if (!f)
            return;
        fprintf(f, "P6 %u %u 255\n", width, height);
        for (const uint32_t pixel : picture)
        {
            const uint8_t rgb[3] = {uint8_t(pixel >> 16), uint8_t(pixel >> 8), uint8_t(pixel)};
            fwrite(rgb, 1, 3, f);
        }
        fclose(f);
    }

  private:
    static inline Beetle *self;
    void *library;
    int64_t done = 0; // the Saturn's time, in ns, that rig_tb.v has been through
    bool off = false; // the console is off: what is left of the frame runs without a cartridge
    bool resync = true;
    bool own_reset = false;
    std::vector<uint32_t> picture;
    unsigned width = 0, height = 0;

    template <typename T> T symbol(const char *name)
    {
        void *at = dlsym(library, name);
        if (!at)
        {
            fprintf(stderr, "%s\n", dlerror());
            exit(1);
        }
        return reinterpret_cast<T>(at);
    }

    void main()
    {
        symbol<void (*)(retro_environment_t)>("retro_set_environment")(environment);
        symbol<void (*)(retro_video_refresh_t)>("retro_set_video_refresh")(video);
        symbol<void (*)(retro_audio_sample_t)>("retro_set_audio_sample")([](int16_t, int16_t) {});
        symbol<void (*)(retro_audio_sample_batch_t)>("retro_set_audio_sample_batch")(
            [](const int16_t *, size_t frames) { return frames; });
        symbol<void (*)(retro_input_poll_t)>("retro_set_input_poll")([] {});
        symbol<void (*)(retro_input_state_t)>("retro_set_input_state")(
            [](unsigned, unsigned, unsigned, unsigned) { return int16_t(0); });
        const auto run = symbol<void (*)()>("retro_run");
        const auto reset = symbol<void (*)()>("retro_reset");

        mkdir("saves", 0777);
        symbol<void (*)()>("retro_init")();
        // A disc that is not there leaves Beetle with the boot ROM alone
        retro_game_info game{};
        game.path = "no disc.cue";
        own_reset = true;
        if (!symbol<bool (*)(const retro_game_info *)>("retro_load_game")(&game))
        {
            fprintf(stderr, "Beetle does not start\n");
            exit(1);
        }
        own_reset = false;
        for (;;)
        {
            while (!off)
                run();
            off = false;
            resync = true;
            own_reset = true;
            reset();
            own_reset = false;
        }
    }

    void give_way(Op what, int64_t ns)
    {
        op = what;
        delay = int(ns);
        done += ns;
        thread.yield();
    }

    uint16_t access(Op what, int64_t clock, uint32_t at, uint16_t value, unsigned wait_states)
    {
        if (off)
            return 0xffff;
        // As long as rig_tb.v's bus_read and bus_write take
        const int64_t length = 190 + (int64_t(wait_states) - 3) * CLOCK;
        const int64_t start = clock * CLOCK - length;
        if (resync)
            done = start;
        resync = false;
        // DMA's accesses all come at one time, and then rig_tb.v is ahead for a while
        int64_t gap = std::max<int64_t>(start - done, 0);
        if (idle && may_pause() && gap > KEEP)
        {
            skipped_us += double(gap - KEEP) / 1000;
            done += gap - KEEP;
            gap = KEEP;
        }
        address = at;
        out = value;
        waits = int(wait_states);
        give_way(what, gap);
        done += length;
        return in;
    }

    void pass(int64_t clock)
    {
        if (off)
            return;
        const int64_t now = clock * CLOCK;
        if (resync)
            done = now;
        resync = false;
        if (idle && may_pause())
        {
            if (now > done)
            {
                skipped_us += double(now - done) / 1000;
                done = now;
            }
            if (!pc_turn())
                return;
            idle = false;
            give_way(None, KEEP);
        }
        else if (now > done)
            give_way(None, now - done);
    }

    static void video(const void *data, unsigned columns, unsigned rows, size_t pitch)
    {
        if (!data)
            return;
        self->width = columns;
        self->height = rows;
        self->picture.resize(size_t(columns) * rows);
        for (unsigned y = 0; y < rows; ++y)
            memcpy(&self->picture[size_t(y) * columns], static_cast<const char *>(data) + y * pitch, columns * 4);
    }

    static void log(enum retro_log_level level, const char *format, ...)
    {
        if (level < RETRO_LOG_WARN)
            return;
        va_list args;
        va_start(args, format);
        fprintf(stderr, "Beetle: ");
        vfprintf(stderr, format, args);
        va_end(args);
    }

    static bool environment(unsigned command, void *data)
    {
        static const ss_host_cart cart = {
            nullptr,
            [](void *, int64_t clock, uint32_t at, unsigned wait_states) {
                return self->access(Read, clock, at, 0, wait_states);
            },
            [](void *, int64_t clock, uint32_t at, uint16_t value, unsigned lanes, unsigned wait_states) {
                self->access(lanes == 3 ? Write : WriteByte, clock, at, value, wait_states);
            },
            [](void *, int64_t clock) { self->pass(clock); },
            [](void *, bool) {
                if (!self->own_reset && !self->off)
                {
                    say("Saturn: SYSRES");
                    self->give_way(Reset, 0);
                }
            },
        };

        switch (command)
        {
        case SS_ENVIRONMENT_GET_HOST_CART:
            *static_cast<const ss_host_cart **>(data) = &cart;
            return true;
        case RETRO_ENVIRONMENT_GET_SYSTEM_DIRECTORY:
            *static_cast<const char **>(data) = "system";
            return true;
        case RETRO_ENVIRONMENT_GET_SAVE_DIRECTORY:
            *static_cast<const char **>(data) = "saves";
            return true;
        case RETRO_ENVIRONMENT_GET_LOG_INTERFACE:
            static_cast<retro_log_callback *>(data)->log = log;
            return true;
        case RETRO_ENVIRONMENT_SET_PIXEL_FORMAT:
            return *static_cast<retro_pixel_format *>(data) == RETRO_PIXEL_FORMAT_XRGB8888;
        case RETRO_ENVIRONMENT_GET_CAN_DUPE:
            *static_cast<bool *>(data) = true;
            return true;
        case RETRO_ENVIRONMENT_GET_VARIABLE:
        {
            auto *variable = static_cast<retro_variable *>(data);
            static const char *const options[][2] = {
                {"beetle_saturn_cart", "Host"},
                {"beetle_saturn_region", "North America"},
                // Instructions come through the cartridge too with this
                {"beetle_saturn_cpucache_emumode", "full"},
            };
            for (const auto &option : options)
                if (!strcmp(variable->key, option[0]))
                {
                    variable->value = option[1];
                    return true;
                }
            return false;
        }
        default:
            return false;
        }
    }
};

}

std::unique_ptr<Saturn> beetle(const char *core)
{
    return std::make_unique<Beetle>(core);
}

}
