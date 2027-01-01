// The two ends of the simulation, called from ft2232h.v and rig_tb.v: a PC with its test script, and
// a Saturn that takes the cartridge's header as the boot ROM does and then runs what is in it. The
// Saturn's CPU is the CD block emulator's SH-1 core, so the programs are built for the SH-1, whose
// instructions are all the SH-2's too. With +beetle=CORE Beetle Saturn takes its place (beetle.cpp).
//
// Both run as coroutines: the PC gives way when it waits for an answer, the Saturn at each access to
// the cartridge.
//
// Beetle's Saturn can go on while the cartridge has nothing to do, which rig_tb.v then does not
// simulate. +pause=auto, the default, does so at any time, +pause=boot only until the start-up
// program is alive, +pause=never not at all.
#include <vpi_user.h>

#include <algorithm>
#include <cstdarg>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <functional>
#include <map>
#include <string>
#include <vector>

#include "saturn.h"
#include "sh1.h"

namespace rig
{

using Bytes = std::vector<uint8_t>;

Saturn &saturn();

double simulated_us()
{
    s_vpi_time time{};
    time.type = vpiSimTime;
    vpi_get_time(nullptr, &time);
    return (double(time.high) * 4294967296.0 + double(time.low)) / 1e6; // counts 1 ps
}

double now_us()
{
    return simulated_us() + saturn().skipped_us;
}

int failures = 0;

void say(const char *format, ...)
{
    char text[400];
    va_list args;
    va_start(args, format);
    vsnprintf(text, sizeof(text), format, args);
    va_end(args);
    vpi_printf(const_cast<char *>("[%9.1f us] %s\n"), now_us(), text);
}

void check(bool good, const char *what)
{
    if (!good)
        ++failures;
    say("%s %s", good ? "ok  " : "FAIL", what);
}

Bytes file(const char *name)
{
    Bytes bytes;
    FILE *f = fopen(name, "rb");
    if (!f)
    {
        vpi_printf(const_cast<char *>("no file %s\n"), name);
        vpi_control(vpiFinish, 1);
        return bytes;
    }
    int c;
    while ((c = fgetc(f)) != EOF)
        bytes.push_back(uint8_t(c));
    fclose(f);
    return bytes;
}

// The value of a +name=value argument, or null
const char *argument(const char *name)
{
    s_vpi_vlog_info info{};
    vpi_get_vlog_info(&info);
    const size_t size = strlen(name);
    for (int i = 0; i < info.argc; ++i)
        if (info.argv[i][0] == '+' && !strncmp(info.argv[i] + 1, name, size) && info.argv[i][1 + size] == '=')
            return info.argv[i] + size + 2;
    return nullptr;
}

// ---- The Saturn's stand-in ----

class StandIn : public Saturn, public cdblock::Sh1Port
{
  public:
    int clocks = 0;
    std::map<unsigned, int> exceptions;

    void restart() override
    {
        op = None;
        clocks = 0;
        waits = 15; // the boot ROM's setting
        thread.start([this] { boot(); });
    }

    uint8_t read8(uint32_t a) override
    {
        const uint16_t word = read16(a & ~1u);
        return uint8_t(a & 1 ? word : word >> 8);
    }
    uint16_t read16(uint32_t a) override
    {
        if (uint8_t *at = ram(a))
            return uint16_t(at[0] << 8 | at[1]);
        if (cart(a))
            return bus(Read, a, 0);
        return 0;
    }
    uint32_t read32(uint32_t a) override
    {
        const uint32_t high = read16(a);
        return high << 16 | read16(a + 2);
    }
    void write8(uint32_t a, uint8_t value) override
    {
        if (uint8_t *at = ram(a))
            *at = value;
        else if (cart(a))
            bus(WriteByte, a, uint16_t(value << 8 | value));
    }
    void write16(uint32_t a, uint16_t value) override
    {
        if (uint8_t *at = ram(a))
        {
            at[0] = uint8_t(value >> 8);
            at[1] = uint8_t(value);
        }
        else if (cart(a))
            bus(Write, a, value);
    }
    void write32(uint32_t a, uint32_t value) override
    {
        if ((a & 0x1fffffff) == 0x05fe00b0)
        {
            waits = value >> 20 & 15;
            say("Saturn: A-Bus set to %08X, %d waits", value, waits);
            return;
        }
        write16(a, uint16_t(value >> 16));
        write16(a + 2, uint16_t(value));
    }
    uint16_t fetch(uint32_t a) override
    {
        return read16(a);
    }
    bool boundary(uint32_t) override
    {
        ++clocks;
        if (clocks >= 1000)
        {
            op = None;
            give_way();
        }
        return false;
    }
    void executing(uint32_t, uint16_t, bool) override
    {
    }
    void completed(bool) override
    {
    }
    unsigned interrupt_request(unsigned &) override
    {
        return 0;
    }
    void interrupt_accepted(unsigned, unsigned, unsigned) override
    {
    }
    void interrupt_entered(unsigned, uint32_t) override
    {
    }
    void mask_changed(unsigned, unsigned) override
    {
    }
    void exception_entered(unsigned vector) override
    {
        if (exceptions[vector]++ == 0)
        {
            say("Saturn: exception %u near PC %08X", vector, cpu.state.pc);
            ++failures;
        }
    }
    void entry_started(bool, uint32_t, bool) override
    {
    }
    void entry_completed() override
    {
    }
    unsigned address_error(uint32_t) override
    {
        return 0;
    }
    bool fetch_break(uint32_t) override
    {
        return false;
    }

  private:
    cdblock::Sh1 cpu{*this};
    Bytes high = Bytes(0x100000), low = Bytes(0x100000);

    uint8_t *ram(uint32_t a)
    {
        const uint32_t physical = a & 0x1fffffff;
        if (physical >= 0x06000000 && physical < 0x08000000)
            return &high[physical & 0xfffff];
        if (physical >= 0x00200000 && physical < 0x00300000)
            return &low[physical & 0xfffff];
        return nullptr;
    }
    static bool cart(uint32_t a)
    {
        const uint32_t physical = a & 0x1fffffff;
        return physical >= 0x02000000 && physical < 0x05000000;
    }
    void give_way()
    {
        delay = clocks * 35;
        thread.yield();
        clocks = 0;
    }
    // Sega measured about 25 clocks for a 16-bit read at 3 waits. The access itself is in the test
    // bench, the rest is spent here.
    uint16_t bus(Op what, uint32_t a, uint16_t value)
    {
        op = what;
        address = a & 0x1fffffff;
        out = value;
        clocks += 20;
        give_way();
        return in;
    }

    // bios_cartridge_check and the checks behind it, without the license screen
    void boot()
    {
        const Bytes expected = file("boot.bin");
        for (uint32_t i = 0; i < 0x100; i += 4)
            write32(0x06002000 + i, read32(0x22000000 + i));
        if (memcmp(&high[0x2000], "SEGA SEGASATURN ", 16) != 0)
        {
            say("Saturn: no cartridge game found");
            ++failures;
            return;
        }
        const uint32_t size = read32(0x060020e0), first_read = read32(0x060020f0);
        if (size < 0x1000 || size > 0x8000 || first_read != 0)
        {
            say("Saturn: header refused, size %X, 1st Read %08X", size, first_read);
            ++failures;
            return;
        }
        for (uint32_t i = 0x100; i < size; i += 4)
            write32(0x06002000 + i, read32(0x22000000 + i));
        if (memcmp(&high[0x2000], expected.data(), size) != 0)
        {
            say("Saturn: the header read from the cart is not the image's");
            ++failures;
            return;
        }
        say("Saturn: cartridge game found, starting it");
        cpu = cdblock::Sh1(*this);
        cpu.state.pc = 0x06002f00;
        cpu.state.r[15] = 0x06002000;
        cpu.run();
    }
};

Saturn &saturn()
{
    static const std::unique_ptr<Saturn> one = [] {
        std::unique_ptr<Saturn> made;
        if (const char *core = argument("beetle"))
        {
#ifdef BEETLE
            made = beetle(core);
#else
            fprintf(stderr, "built without Beetle, so not for %s\n", core);
            exit(1);
#endif
        }
        else
            made = std::make_unique<StandIn>();
        return made;
    }();
    return *one;
}

// ---- The PC ----

struct Packet
{
    uint8_t what, tag;
    Bytes data;
    double at;
};

struct Record
{
    uint16_t kind;
    Bytes data;
};

class Pc
{
  public:
    Coroutine thread;
    std::deque<uint8_t> to_fpga;
    bool saturn_runs = false, stall = false, done = false;
    bool alive = false; // the Saturn's program said so since the last restart
    uint64_t sent = 0, received = 0;

    void take(uint8_t byte)
    {
        ++received;
        incoming.push_back(byte);
        if (incoming.size() < 4)
            return;
        const size_t size = size_t(incoming[2]) << 8 | incoming[3];
        if (incoming.size() < 4 + size)
            return;
        Packet packet{incoming[0], incoming[1], Bytes(incoming.begin() + 4, incoming.end()), now_us()};
        incoming.clear();
        if (packet.what == 0x90)
            stream_bytes(packet.data);
        else if (packet.what == 0x91)
            ++restarts;
        else if (packet.what == 0x92)
            game_writes(packet.data);
        else if (packet.what == 0x93)
        {
            const size_t block = size_t(packet.data[0]) << 8 | packet.data[1];
            std::copy(packet.data.begin() + 2, packet.data.end(), copy.begin() + long(block * 256));
            ++blocks;
        }
        else
            packets.push_back(packet);
    }

    // The RAM cartridge's 4 MB as the monitor tells it (monitor.v). The PC knows nothing of it at first.
    Bytes copy = Bytes(0x400000, 0x5a);
    uint64_t writes = 0, blocks = 0;

    void game_writes(const Bytes &data)
    {
        for (size_t i = 0; i + 5 <= data.size(); i += 5, ++writes)
        {
            const size_t at = size_t(data[i] & 0x1f) << 17 | size_t(data[i + 1]) << 9 | size_t(data[i + 2]) << 1;
            if (!(data[i] & 0x40))
                copy[at] = data[i + 3];
            if (!(data[i] & 0x20))
                copy[at + 1] = data[i + 4];
        }
    }
    // The cartridge's monitor and nothing else
    void watch()
    {
        send(4, 0, 3, {0, 0, 0, 1});
        wait_for([&] { return now_us() > 300; }, 400); // the memory is initialised by then
        saturn_runs = true;
    }

    void functions();
    void flood();
    uint64_t flood_errors = 0, flood_checks = 0;
    double worst_reply = 0;

  private:
    Bytes incoming, stream;
    std::deque<Packet> packets;
    std::deque<Record> records;
    int restarts = 0; // that the FPGA told of
    bool silent = false; // the Saturn did not answer in time, and every later step would wait for it in vain
    uint8_t next_tag = 1;
    uint32_t random_state = 1;
    uint16_t commands = 0;

    uint32_t random()
    {
        random_state = random_state * 1664525u + 1013904223u;
        return random_state >> 8;
    }
    Bytes random_bytes(size_t size)
    {
        Bytes bytes(size);
        for (uint8_t &byte : bytes)
            byte = uint8_t(random());
        return bytes;
    }

    void stream_bytes(const Bytes &bytes)
    {
        stream.insert(stream.end(), bytes.begin(), bytes.end());
        while (stream.size() >= 4)
        {
            const uint16_t kind = uint16_t(stream[0] << 8 | stream[1]), size = uint16_t(stream[2] << 8 | stream[3]);
            const size_t whole = 4 + ((size + 3u) & ~3u);
            if (stream.size() < whole)
                return;
            alive = alive || kind == 1;
            records.push_back({kind, Bytes(stream.begin() + 4, stream.begin() + 4 + size)});
            stream.erase(stream.begin(), stream.begin() + long(whole));
        }
    }

    static void long_into(Bytes &bytes, uint32_t value)
    {
        for (int shift = 24; shift >= 0; shift -= 8)
            bytes.push_back(uint8_t(value >> shift));
    }
    static uint32_t long_at(const Bytes &bytes, size_t at)
    {
        return at + 4 > bytes.size() ? 0xdeaddead
                                     : uint32_t(bytes[at]) << 24 | uint32_t(bytes[at + 1]) << 16
                                           | uint32_t(bytes[at + 2]) << 8 | bytes[at + 3];
    }

    uint8_t send(uint8_t what, size_t count, uint32_t address, const Bytes &data = {})
    {
        const uint8_t tag = next_tag++;
        Bytes bytes{what, tag, uint8_t(count >> 8), uint8_t(count)};
        long_into(bytes, address);
        bytes.insert(bytes.end(), data.begin(), data.end());
        to_fpga.insert(to_fpga.end(), bytes.begin(), bytes.end());
        sent += bytes.size();
        return tag;
    }
    bool wait_for(const std::function<bool()> &condition, double limit_us)
    {
        const double end = now_us() + limit_us;
        while (!condition())
        {
            if (now_us() > end)
                return false;
            thread.yield();
        }
        return true;
    }
    // The reply's data, from as many packets as it takes
    bool reply(uint8_t what, uint8_t tag, size_t size, Bytes &data, double limit_us = 20000)
    {
        data.clear();
        bool any = false;
        return wait_for(
            [&] {
                while (!packets.empty())
                {
                    const Packet packet = packets.front();
                    if (packet.what != what || packet.tag != tag)
                        return false;
                    packets.pop_front();
                    data.insert(data.end(), packet.data.begin(), packet.data.end());
                    any = true;
                    if (data.size() >= size)
                        return true;
                }
                return any && data.size() >= size;
            },
            limit_us);
    }
    bool write(uint32_t address, const Bytes &data)
    {
        Bytes none;
        return reply(0x82, send(2, data.size() / 2, address, data), 0, none);
    }
    bool read(uint32_t address, size_t size, Bytes &data)
    {
        return reply(0x83, send(3, size / 2, address), size, data);
    }
    bool record(Record &out, double limit_us = 20000)
    {
        if (!wait_for([&] { return !records.empty(); }, limit_us))
        {
            silent = true;
            return false;
        }
        out = records.front();
        records.pop_front();
        return true;
    }

    // Has the Saturn load a program and call it
    void give(const Bytes &program, uint32_t sum_error = 0)
    {
        uint32_t sum = sum_error;
        for (size_t i = 0; i < program.size(); i += 4)
            sum += long_at(program, i);
        Bytes command;
        long_into(command, 0x22100000);
        long_into(command, 0x06010000);
        long_into(command, uint32_t(program.size()));
        long_into(command, sum);
        long_into(command, 0x06010000);
        check(write(0x02100000, program), "program written to the cart");
        write(0x03f00010, command);
        ++commands;
        write(0x03f00004, {uint8_t(commands >> 8), uint8_t(commands)});
    }

    // The records of one run of payload.c, with commands going the other way meanwhile
    void follow_payload(uint32_t id, bool with_stall)
    {
        Record r;
        check(record(r) && r.kind == 0x10 && std::string(r.data.begin(), r.data.end()) == "hello from work RAM",
              "text from the program");
        if (silent)
            return;
        check(record(r) && r.kind == 0x10 && long_at(r.data, 0) == id, "the program sees the cartridge ID the PC set");
        if (silent)
            return;

        const Bytes pattern = random_bytes(1024);
        check(write(0x02200000, pattern), "memory for the reads meanwhile");
        const double from = now_us();
        double last_block = from;
        uint32_t x = 0x12345678;
        int blocks = 0, commands_run = 0, bad_commands = 0;
        double slowest = 0;
        bool good = true, stalled = false;
        while (blocks < 8 && good && !silent)
        {
            // A small command as the harness would send, timed
            const uint32_t at = (random() % 480) * 2;
            const double start = now_us();
            Bytes data;
            if (!read(0x02200000 + at, 64, data) || !std::equal(data.begin(), data.end(), pattern.begin() + at))
                ++bad_commands;
            if (!stalled)
                slowest = std::max(slowest, now_us() - start);
            ++commands_run;
            while (!records.empty() && blocks < 8)
            {
                r = records.front();
                records.pop_front();
                good = good && r.kind == 0x20 && r.data.size() == 1028 && long_at(r.data, 0) == 0x06040000;
                for (size_t i = 0; good && i < 256; ++i)
                {
                    x ^= x << 13;
                    x ^= x >> 17;
                    x ^= x << 5;
                    good = long_at(r.data, 4 + 4 * i) == x;
                }
                ++blocks;
                last_block = now_us();
            }
            silent = now_us() - last_block > 20000;
            if (with_stall && blocks == 3 && !stalled)
            {
                stalled = true;
                stall = true;
                const double end = now_us() + 1000;
                wait_for([&] { return now_us() > end; }, 2000);
                stall = false;
            }
        }
        check(good && blocks == 8, with_stall ? "8 KB of work RAM streamed, whole and in order, over a 1 ms stop of the PC"
                                              : "8 KB of work RAM streamed, whole and in order");
        check(bad_commands == 0, "commands meanwhile");
        say("     %d commands in %.0f us, the slowest answered after %.1f us", commands_run, now_us() - from, slowest);
        if (silent)
            return;
        check(record(r) && r.kind == 2 && long_at(r.data, 0) == x, "the program's result");
    }
};

void Pc::functions()
{
    Bytes data;
    Record r;

    // A PC that starts anew sends zeros until any command left half sent is over
    to_fpga.insert(to_fpga.end(), 300, 0);
    check(reply(0x81, send(1, 0, 0xcafef00d), 4, data) && long_at(data, 0) == 0xcafef00d, "ping");
    check(reply(0x85, send(5, 0, 0), 4, data) && long_at(data, 0) == 0x52494701, "version register");
    check(reply(0xff, send(0x77, 0, 0), 0, data), "an unknown command is refused");
    check(reply(0x84, send(4, 0, 2, {0, 0, 0xff, 0x5c}), 0, data), "cartridge ID set");

    for (const uint32_t base : {0x02345678u & ~1u, 0x03e00000u, 0x04012346u})
    {
        const Bytes bytes = random_bytes(1500);
        check(write(base, bytes) && read(base, 1500, data) && data == bytes, "1500 bytes written and read back");
    }
    {
        const Bytes bytes = random_bytes(16384);
        double start = now_us();
        const bool written = write(0x02300000, bytes);
        const double write_time = now_us() - start;
        start = now_us();
        const bool same = read(0x02300000, 16384, data) && data == bytes;
        const double read_time = now_us() - start;
        check(written && same, "16 KB written and read back");
        say("     PC to cart %.2f MB/s, cart to PC %.2f MB/s", 16384 / write_time, 16384 / read_time);
    }

    // Given before the Saturn is on, and with a wrong sum
    const Bytes program = file("payload.bin"), hanging = file("hang.bin");
    give(program, 1);
    say("PC: lets the Saturn start");
    saturn_runs = true;
    check(record(r, saturn().start_us) && r.kind == 1 && long_at(r.data, 0) == 1 && long_at(r.data, 4) == 0,
          "the start-up program is alive");
    if (silent)
        return;
    check(record(r) && r.kind == 3, "a program with a wrong sum is refused");
    if (silent)
        return;

    give(program);
    follow_payload(0xff5c, false);
    if (silent)
        return;
    give(program);
    follow_payload(0xff5c, true);
    if (silent)
        return;

    say("PC: a program that hangs, then a wrecked cart and a restart");
    give(hanging);
    check(record(r) && r.kind == 0x10 && std::string(r.data.begin(), r.data.end()) == "stuck", "the program hangs");
    if (silent)
        return;
    write(0x02000000, Bytes(6000, 0xee));
    restarts = 0;
    alive = false;
    saturn_runs = false;
    check(wait_for([&] { return restarts == 1; }, 100), "the FPGA reports the restart");
    double end = now_us() + 5000;
    wait_for([&] { return now_us() > end; }, 6000);
    saturn_runs = true;
    check(record(r, saturn().start_us) && r.kind == 1 && long_at(r.data, 4) == 3,
          "alive again, and says the last program never returned");
    if (silent)
        return;
    end = now_us() + 300;
    wait_for([&] { return now_us() > end; }, 400);
    check(records.empty(), "the hung program is not started again");
    give(program);
    follow_payload(0xff5c, false);
}

// Both directions as fast as they go: commands of 256 bytes, always eight on their way, and the ring's
// index moved on so that the stream has something to send all the time
void Pc::flood()
{
    struct Expected
    {
        uint8_t what, tag;
        Bytes data;
        double sent;
    };
    std::deque<Expected> expected;
    std::map<uint32_t, Bytes> memory;
    uint16_t ring = 0;
    // Behind the start-up image, which the FPGA puts back at a restart, and below the game's memory
    for (uint32_t i = 0; i < 16; ++i)
    {
        memory[0x02010000 + i * 0x31000] = random_bytes(256);
        write(0x02010000 + i * 0x31000, memory[0x02010000 + i * 0x31000]);
    }
    Bytes none;
    check(reply(0x84, send(4, 0, 3, {0, 0, 0, 1}), 0, none), "monitor started");
    saturn_runs = true;
    for (;;)
    {
        while (expected.size() < 8)
        {
            const uint32_t address = 0x02010000 + (random() % 16) * 0x31000;
            const unsigned kind = random() % 8;
            if (kind == 0)
            {
                ring = uint16_t(ring + 256);
                expected.push_back({0x82, send(2, 1, 0x03f00000, {uint8_t(ring >> 8), uint8_t(ring)}), {}, now_us()});
            }
            else if (kind < 5)
            {
                memory[address] = random_bytes(256);
                expected.push_back({0x82, send(2, 128, address, memory[address]), {}, now_us()});
            }
            else
                expected.push_back({0x83, send(3, 128, address), memory[address], now_us()});
        }
        wait_for([&] { return !packets.empty(); }, 5000);
        if (packets.empty())
        {
            say("FAIL no answer for 5 ms");
            ++failures;
            done = true;
            return;
        }
        const Packet packet = packets.front();
        packets.pop_front();
        const Expected wanted = expected.front();
        expected.pop_front();
        ++flood_checks;
        if (packet.what != wanted.what || packet.tag != wanted.tag || packet.data != wanted.data)
        {
            if (++flood_errors < 4)
                say("command %02X tag %d: %zu bytes, wanted %02X tag %d, %zu bytes", packet.what, packet.tag,
                    packet.data.size(), wanted.what, wanted.tag, wanted.data.size());
        }
    }
}

Pc pc;
double flood_start = 0;

bool may_pause()
{
    static const std::string pause = argument("pause") ? argument("pause") : "auto";
    return pause == "auto" || (pause == "boot" && !pc.alive);
}

bool pc_turn()
{
    pc.thread.resume();
    return !pc.to_fpga.empty() || pc.stall || pc.done || !pc.saturn_runs;
}

// ---- Calls from Verilog ----

std::vector<vpiHandle> arguments()
{
    std::vector<vpiHandle> list;
    vpiHandle call = vpi_handle(vpiSysTfCall, nullptr);
    if (vpiHandle all = vpi_iterate(vpiArgument, call))
        while (vpiHandle one = vpi_scan(all))
            list.push_back(one);
    return list;
}

uint32_t get(vpiHandle handle)
{
    s_vpi_value value{};
    value.format = vpiIntVal; // unknown bits come as 0
    vpi_get_value(handle, &value);
    return uint32_t(value.value.integer);
}

void put(vpiHandle handle, uint32_t number)
{
    s_vpi_value value{};
    value.format = vpiIntVal;
    value.value.integer = PLI_INT32(number);
    vpi_put_value(handle, &value, nullptr, vpiNoDelay);
}

PLI_INT32 host_next(PLI_BYTE8 *)
{
    const auto args = arguments();
    put(args[0], !pc.to_fpga.empty());
    if (!pc.to_fpga.empty())
    {
        put(args[1], pc.to_fpga.front());
        pc.to_fpga.pop_front();
    }
    return 0;
}

PLI_INT32 host_take(PLI_BYTE8 *)
{
    pc.take(uint8_t(get(arguments()[0])));
    return 0;
}

PLI_INT32 host_tick(PLI_BYTE8 *)
{
    const auto args = arguments();
    static bool started = false;
    if (!started)
    {
        started = true;
        switch (get(args[0]))
        {
        case 0:
            pc.thread.start([] {
                pc.functions();
                pc.done = true;
            });
            break;
        case 1:
            pc.thread.start([] { pc.flood(); });
            break;
        case 3:
            pc.thread.start([] { pc.watch(); });
            break;
        default:
            break;
        }
    }
    pc.thread.resume();
    if (get(args[0]) == 2 && now_us() > 300) // once the memory is initialised
        pc.saturn_runs = true;
    if (pc.saturn_runs && flood_start == 0)
    {
        flood_start = now_us();
        pc.sent = pc.received = 0;
    }
    put(args[1], pc.saturn_runs);
    put(args[2], pc.stall);
    put(args[3], pc.done);
    return 0;
}

// A word of the PC's copy, as the bus would have it
PLI_INT32 host_copy(PLI_BYTE8 *)
{
    const auto args = arguments();
    const size_t at = get(args[0]) & 0x3ffffe;
    put(args[1], uint32_t(pc.copy[at] << 8 | pc.copy[at + 1]));
    return 0;
}

bool summarised = false;

// Gives the test bench the number of failures
PLI_INT32 host_summary(PLI_BYTE8 *)
{
    summarised = true;
    put(arguments()[0], uint32_t(failures + pc.flood_errors));
    say("RESULT monitor: %llu writes and %llu blocks came, %.2f MB/s over the whole run", (unsigned long long)pc.writes,
        (unsigned long long)pc.blocks, double(pc.received) / (now_us() - flood_start));
    if (pc.flood_checks)
    {
        const double time = now_us() - flood_start;
        say("RESULT PC: %llu commands, %llu wrong, %.2f MB/s to the cart and %.2f MB/s from it at once",
            (unsigned long long)pc.flood_checks, (unsigned long long)pc.flood_errors, double(pc.sent) / time,
            double(pc.received) / time);
    }
    else
        say("RESULT %d checks failed", failures);
    say("RESULT the cartridge was simulated for %.0f us and stood still for %.0f us", simulated_us(),
        saturn().skipped_us);
    saturn().finish();
    return 0;
}

PLI_INT32 saturn_reset(PLI_BYTE8 *)
{
    saturn().restart();
    return 0;
}

PLI_INT32 saturn_next(PLI_BYTE8 *)
{
    const auto args = arguments();
    Saturn &one = saturn();
    one.in = uint16_t(get(args[0]));
    one.idle = get(args[6]);
    one.op = None;
    if (one.thread.live)
        one.thread.resume();
    else
        one.delay = 35000;
    put(args[1], one.op);
    put(args[2], one.address);
    put(args[3], one.out);
    put(args[4], uint32_t(one.delay));
    put(args[5], uint32_t(one.waits));
    return 0;
}

void add(const char *name, PLI_INT32 (*call)(PLI_BYTE8 *))
{
    s_vpi_systf_data data{};
    data.type = vpiSysTask;
    data.tfname = const_cast<PLI_BYTE8 *>(name);
    data.calltf = call;
    vpi_register_systf(&data);
}

// A run that ends before the summary has not made all its checks. Its exit code would be 0
PLI_INT32 ended(s_cb_data *)
{
    if (!summarised)
        vpip_set_return_value(1);
    return 0;
}

void start()
{
    s_cb_data at_end{};
    at_end.reason = cbEndOfSimulation;
    at_end.cb_rtn = ended;
    vpi_register_cb(&at_end);
    add("$host_next", host_next);
    add("$host_take", host_take);
    add("$host_tick", host_tick);
    add("$host_copy", host_copy);
    add("$host_summary", host_summary);
    add("$saturn_reset", saturn_reset);
    add("$saturn_next", saturn_next);
}

}

extern "C" void (*vlog_startup_routines[])() = {rig::start, nullptr};
