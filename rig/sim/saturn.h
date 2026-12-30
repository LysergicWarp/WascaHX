// What rig_tb.v needs of a Saturn, and what the two of them share: the stand-in in world.cpp and
// Beetle Saturn in beetle.cpp.
#pragma once

#include <ucontext.h>

#include <cstdint>
#include <functional>
#include <memory>
#include <vector>

namespace rig
{

class Coroutine
{
  public:
    void start(std::function<void()> body, size_t stack_size = 1 << 20)
    {
        run = std::move(body);
        stack.assign(stack_size, 0);
        getcontext(&own);
        own.uc_stack.ss_sp = stack.data();
        own.uc_stack.ss_size = stack.size();
        own.uc_link = &caller;
        const auto self = reinterpret_cast<uintptr_t>(this);
        makecontext(&own, reinterpret_cast<void (*)()>(&Coroutine::enter), 2, unsigned(self), unsigned(self >> 32));
        live = true;
    }
    void resume()
    {
        if (live)
            swapcontext(&caller, &own);
    }
    void yield()
    {
        swapcontext(&own, &caller);
    }
    bool live = false;

  private:
    static void enter(unsigned low, unsigned high)
    {
        auto *self = reinterpret_cast<Coroutine *>(uintptr_t(low) | uintptr_t(high) << 32);
        self->run();
        self->live = false;
    }
    std::function<void()> run;
    std::vector<char> stack;
    ucontext_t own{}, caller{};
};

enum Op
{
    None,
    Read,
    Write,
    WriteByte,
    Reset // the Saturn pulls SYSRES low itself
};

// A coroutine that gives way at each access to the cartridge: rig_tb.v lets delay go by, then does op
class Saturn
{
  public:
    virtual ~Saturn() = default;
    // SYSRES has gone high
    virtual void restart() = 0;
    virtual void finish()
    {
    }

    Coroutine thread;
    Op op = None;
    uint32_t address = 0;
    uint16_t out = 0, in = 0;
    int delay = 0; // ns
    int waits = 15;
    double start_us = 20000; // until its program is alive, at the most

    // From rig_tb.v: the cartridge has nothing to do until it is accessed or the PC sends something
    bool idle = false;
    // Time the Saturn and the PC went through while the cartridge stood still
    double skipped_us = 0;
};

// The cartridge may stand still now (+pause)
bool may_pause();
// Lets the PC's program run. True if it wants something of the cartridge.
bool pc_turn();

void say(const char *format, ...);

// core is Beetle's library. Its BIOS is in system/, saves go to saves/.
std::unique_ptr<Saturn> beetle(const char *core);

}
