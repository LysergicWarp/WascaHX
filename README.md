# WascaHX

WascaHX is an experimental hard fork of [wasca][5], a multipurpose Sega Saturn cartridge. Both use a Lattice ECP5 FPGA with a PicoRV32 RISC-V soft CPU core ([`picorv32`][2]).

**WascaHX does not run on actual hardware yet.** Its gateware has run only in simulation. The board in `board/` does not have the USB chip that this gateware needs.

The goal is a cartridge that lets a PC control a Saturn over USB, with nobody at the console. The finished cartridge will let the PC do these tasks:

- Load a program into the Saturn, run it, and receive its output while it runs.
- Read and write cartridge memory, even when a program hangs.
- Monitor the memory of a RAM cartridge while a game uses it.
- Restart the Saturn and load the next program.

In simulation, the gateware already does all of these tasks except the restart. [Test rig](#test-rig) describes this gateware.

WascaHX does not have wasca's own gateware or its RISC-V firmware. Both are in [wasca][5]. The sections from [Quick Start](#quick-start) to [Troubleshooting](#troubleshooting) describe a wasca cartridge that runs that gateware and firmware. Such a cartridge can operate in these modes:

- Backup memory cartridge
- RAM expansion cartridge
- ROM cartridge
- Homebrew software compiled as a cartridge ROM

---

# Quick Start

1. Prepare the SD card formatted as FAT32. Other filesystems like NTFS and exFAT are not supported.
2. Copy `wasca.ss` and `wasca.rv` to the SD card root directory. Note that the file names should be in lowercase on the card, check FAT32 LFN support or reformat the card if they are not.
3. Insert the SD card into wasca, plug wasca into the cartridge slot, power on the console
4. Verify that the front LED on the cartridge turns red, then blue.
5. wasca menu should appear on screen after boot logo. Some ODEs can bypass wasca boot process entirely. In this case, consult your ODE documentation to learn how to return to cartridge boot mode after selecting a game.

---

# LED Status Reference

| Color | Meaning |
|---|---|
| Red | Reading SD card at startup or system error. |
| Red, blinking | Boot error, either `wasca.ss` and `wasca.rv` was not found on SD card, refer to on-screen error message. |
| Blue | Firmware found on SD card, boot successful, waiting for menu selection. |
| Green, blinking | Write access in RAM or Homebrew mode. |
| Magenta, blinking | Write access to backup memory in backup mode or filesystem write access. |
| Cyan, blinking | Massive write access to backup memory (happens during format) or filesystem read access. |
| Yellow, blinking | Preparing backup memory |
| White, blinking | Filesystem open, close, seek etc.|

---

# Backup Memory Support

wasca supports four backup memory sizes:

- 0.5 MB (official Sega Saturn size)
- 1 MB
- 2 MB
- 4 MB

If not already present, the following backup files are created automatically on the SD card when selected from the menu:

- `backup05.bin`
- `backup1.bin`
- `backup2.bin`
- `backup4.bin`

Syncronization is done automatically, led blinking with magenta color signals write access, led blinking with cyan signals massive write access and usually happens during cart format in BIOS.

---

# RAM Expansion Support

wasca supports these RAM expansion modes:

- 1 MB official RAM expansion (timings not 100% compatible)
- 4 MB official RAM expansion
- Heart of Darkness mode (HoD will work in homebrew mode as well)

---

# ROM Support

The following games require corresponding ROM files placed in the SD card root directory:

| Game | Required File |
|---|---|
| King of Fighters '95 | `kof95.bin` |
| Ultraman | `ultraman.bin` |

When present on SD card, ROM will appear in menu and should be selected prior to launching the game.

---

# Homebrew Support

Any Sega Saturn homebrew compiled for cartridge can be placed into the SD card root directory. `.ss` and `.bin` extensions are supported. wasca automatically scans and lists `.bin` and `.ss` files found in the SD card root directory.

In homebrew mode, wasca exposes:

- 32 MB of CS0 space
- 16 MB of CS1 space

These regions are available to the developer as RAM.

[`Yaul`][1] system library supports compiling sortware for cartridge with a special makefile include (build.post.ss.mk) that should be added to the project's Makefile instead of the default one (build.post.iso-cue.mk).

---

# Menu limit

Currently, wasca menu is limited to 18 items. If more `.bin` and `.ss` files that fit on screen are present in the SD card root, only first items will be shown. Use wasca commander (still under development) file manager to load extra files or files in non-root folders.

---

# Firmware update

wasca firmware consists of 3 parts:

- FPGA gateware: `attosoc.bit`
- RISC-V firmware: `wasca.rv`
- SH-2 firmware: `wasca.ss`

### Updating FPGA gateware

1. Disconnect wasca from the console
2. Remove two screws on the back of the cartridge
3. Open the cartridge shell
4. Connect wasca to PC using USB-C cable
5. A removable drive will appear
6. Copy `attosoc.bit` onto the drive
7. Wait for 2 minutes before disconnecting the cartridge
8. Assemble the cartridge and connect to the console.

### Updating RISC-V and SH-2 Firmware

1. Remove SD card from wasca
2. Replace the existing `wasca.rv` and `wasca.ss` files on the SD card with a newer version.
3. Re-insert the card. Console power cycle is necessary for wasca to load the new firmware.

---

# SD card removal
Removing the SD card when console is powered up is only recommended when the front LED is not lit and not blinking. Re-inserting the card without reset is possible if LED did not blink while the card was removed, but data integrity is not tested and not guaranteed.

---

# Troubleshooting

### Lit red LED and/or "wasca : boot error" on screen

Possible causes:
- Unsupported filesystem
- Bad SD card
- Unstable SD card connection

Try:
- Re-insert the SD card
- Reformat the SD card as FAT32
- Replace SD card

### Blinking red LED and/or missing file message on screen

Possible causes:
- Missing `wasca.ss` or `wasca.rv` in the SD card root
- Unsupported filesystem
- Bad SD card

Try:
- Verify that both `wasca.ss` and `wasca.rv` exists in the SD card root directory, named in lowercase
- Reformat the SD card as FAT32
- Replace the SD card

### Lit blue LED, wasca boot menu does not appear during boot

Possible causes:
- Poor cartridge connection
- Dirty cartridge connector
- ODE bypassing cartridge initialization

Try:
- Reseating the cartridge
- Cleaning the cartridge and connector
- Consulting your ODE documentation for cartridge boot instructions

### Game ROM of homebrew .ss file present in root folder, but does not appear in the menu

Possible causes:
- Too many files in SD card root
- Wrong charset

Try:
- Verify that there is enough place on the screen to print necessary menu item. If last menu item is 18, it's probably overfilled and extra items are not shown.
- Verify that the file extension is `.bin` or `.ss`, lowercase, latin1 characters.



---

# Test rig

`rig/` holds the gateware. It lets a PC run programs on a Saturn through the cartridge slot. The PC sends a program over USB and receives its output while the program runs.

The rig has run only in simulation. Its gateware needs an FT2232H USB chip, which the board in `board/` does not have. The pins for this chip in `rig/hdl/rig.lpf` are provisional. The rig does not use the SD card.

## How the rig runs a program

1. At each restart, the FPGA writes a start-up program to cartridge memory. The boot ROM starts it as a cartridge game.
2. The PC writes a program and its checksum to cartridge memory.
3. The start-up program copies the PC's program to work RAM. If the checksum matches, it runs the copy.
4. The PC's program writes its output to a 256 KB ring buffer in cartridge memory. The FPGA sends the output to the PC.

The PC can also read cartridge memory, write to it, and set the cartridge ID. The FPGA carries out these commands without the Saturn, so they still work when a program hangs.

The gateware cannot restart the Saturn. In the simulation, the PC's script restarts it.

## Monitor a RAM cartridge

The monitor keeps a copy of a RAM cartridge's memory on the PC. It covers the 4 MB from `0x22400000` to `0x227FFFFF` and needs no code on the Saturn.

1. The PC writes 1 to register 3 to start the monitor.
2. The FPGA sends the 4 MB to the PC in blocks of 256 bytes.
3. The FPGA also sends each write that the Saturn makes to this memory.

The writes wait for USB in a queue of 16,384. If the queue is full, the FPGA drops the write and sends its whole block later. The PC's copy of the block is out of date until then, and the FPGA does not report it.

A game sets its own bus timing for a RAM cartridge, so its reads cannot wait for the PC's traffic. The SDRAM bridge, `rig/hdl/sdram_bridge.v`, started as wasca's bridge and is changed for these reads. While the Saturn's read strobe is low, the bridge holds back the PC's accesses and the memory refreshes. They run right after a Saturn access instead.

The comments at the top of `commands.v`, `monitor.v`, and `sdram_bridge.v` in `rig/hdl/` describe the commands, the monitor's packets, and the changes to the bridge.

## Folders

| Folder | Contents |
|---|---|
| `rig/hdl/` | The gateware: the USB link, the commands, the output stream, the RAM cartridge monitor, and the SDRAM bridge, which started as wasca's |
| `fpga_firmware_lattice/` | The files that the gateware uses from wasca: the PicoRV32 core, the PLL, two small modules, a model of the SDRAM, and `makehex.py` |
| `rig/cpu/` | The program for the PicoRV32 CPU in the FPGA |
| `rig/saturn/` | The start-up program and the ring buffer code |
| `rig/sim/` | The simulation: the PC's script, the test programs, a simulated game, and a model of the USB chip |
| `rig/image/` | The Dockerfile for the build tools |
| `rig/beetle-saturn/` | A submodule: [Beetle Saturn][3] with a cartridge type that the simulation supplies |

## Run the simulation

The simulation connects the rig's Verilog to a scripted PC and to Beetle Saturn, which runs the real boot ROM.

You need:

- Docker.
- A dump of the US boot ROM, at a path without spaces. [Run without a boot ROM dump](#run-without-a-boot-rom-dump) describes the simulation that does not need one.
- A clone of the [CD block emulator][4]. The simulation uses its SH-1 core.

Run steps 1 to 3 in the root of the repository:

1. Fetch Beetle Saturn. It needs LF line endings, so turn off the conversion that Git for Windows makes:

   ```sh
   git -c core.autocrlf=false submodule update --init rig/beetle-saturn
   ```

2. Build the three images. The first is the toolchain image of [LibHX][6], which has GCC for the SH-1. Its build compiles GCC from source.

   ```sh
   docker build -t hx/toolchain:gcc-16.2.0-binutils-2.47 "https://github.com/LysergicWarp/LibHX.git#02226d5e831970dfa147d60c320d8fffa8c9b97a:tools/image"
   docker build --target synth -t dosei/rig-synth rig/image
   docker build --target place -t dosei/rig-place rig/image
   ```

3. Create the folder `rig/build/`. The build puts parts of your boot ROM there, so do not share the folder. Git ignores it.

4. In `rig/`, run these commands in order. Mount the whole repository in each container, because the rig uses files from `fpga_firmware_lattice/`.

   | Command | Builds | Runs in |
   |---|---|---|
   | `make saturn BIOS=<dump>` | The programs for the Saturn | `hx/toolchain:gcc-16.2.0-binutils-2.47` |
   | `make netlist` | The FPGA CPU's program and the synthesized gateware | `dosei/rig-synth` |
   | `make beetle` | The Beetle Saturn library | Debian 13 with `build-essential`, because `dosei/rig-place` is Debian 13 too |
   | `make system BIOS=<dump>` | A copy of the boot ROM for Beetle Saturn | Any of these |
   | `make sim EMULATOR=<clone>` | The simulation | `dosei/rig-place` |

   `make saturn` runs `sh1eb-elf-gcc`. To use another GCC for the SH-1, version 13 or later, pass its prefix, such as `SH=/usr/local/bin/sh-elf-`.

5. In `rig/build/`, start the simulation in `dosei/rig-place`:

   ```sh
   vvp -M. -mworld rig_tb.vvp +beetle=../beetle-saturn/mednafen_saturn_libretro.so
   ```

A run takes about two minutes on a recent desktop CPU. If every check passes, the output contains `RESULT 0 checks failed`. The exit code of `vvp` is 0 only if every check passes and the output shows `0 timing errors`.

Most of a run is the boot ROM's start-up, which hardly uses the cartridge. Beetle Saturn can continue alone while the Verilog is paused. These arguments control the run:

| Argument | Effect |
|---|---|
| `+beetle=<library>` | Uses Beetle Saturn. Without this argument, a smaller stand-in checks the cartridge header as the boot ROM does and runs the programs on an SH-1 core. |
| `+pause=auto` | Pauses the Verilog when the cartridge has been idle for 300 µs. This is the default. |
| `+pause=boot` | Pauses the Verilog when the cartridge is idle, but only until the start-up program runs. |
| `+pause=never` | Never pauses the Verilog. The boot ROM's start-up then takes much longer to simulate. |

The simulation has these limits:

- Beetle Saturn uses a fixed time for each cartridge access, so a program's timing differs from its timing on a console.
- CD block accesses, the cartridge interrupt, and the sound input do not reach the simulated cartridge.

### Run without a boot ROM dump

Without a dump, the simulation can use the stand-in, but not Beetle Saturn. In the steps above, make these changes:

- Skip step 1, `make beetle`, and `make system`.
- In place of `make saturn BIOS=<dump>`, run `make blank` and then `make saturn`.
- In step 5, leave out `+beetle`.

`make blank` puts zeros in place of the parts that the build takes from the dump. One of them is Sega's Security Code, so a real boot ROM does not start this build.

## Simulate a game on a RAM cartridge

The game tests replace the Saturn with a simulated game. The game fills 4096 words of the RAM cartridge, then reads and writes them in random order. At the end, the simulation compares the cartridge memory and the PC's copy with the words that the game wrote.

`make sim` builds two versions of the simulation. In `rig_tb.vvp`, the monitor has its real queue. In `small_queue.vvp`, the queue holds only 256 writes, so it overflows. Run either one in `rig/build/`, in `dosei/rig-place`:

```sh
vvp -M. -mworld rig_tb.vvp +stress=3000
vvp -M. -mworld small_queue.vvp +stress=2000 +watch +dense +passes=3
```

Each run takes less than a minute on a recent desktop CPU. A run passes if its `RESULT` lines show 0 for every `wrong` count and for `timing errors`. The exit code of `vvp` is 0 only for a run that passes.

These arguments control the game and the PC:

| Argument | Effect |
|---|---|
| `+stress=<n>` | Runs the game instead of the Saturn. The game makes `<n>` random accesses after it fills its words. |
| `+watch` | The PC starts the monitor, receives its data, and does nothing else. Without this argument, the PC also reads and writes cartridge memory during the whole run. |
| `+cs=<ns>` | Sets how long chip select stays low in each access. The default is 150. |
| `+lead=<ns>` | Sets how long before chip select the read strobe falls. The default is 35 and the maximum is 50. |
| `+passes=<n>` | Sets how many times the game fills its words. The default is 1. |
| `+pace=<ns>` | Sets the time from one write to the next while the game fills its words. Without this argument, chip select is high for 59 to 83 ns between writes. |
| `+dense` | Places the words next to each other. Without this argument, they are spread over the 4 MB. |
| `+seed=<n>` | Selects the random data and accesses. The default is 1. |

The game tests have these limits:

- The game's bus signals have the timing of CD block accesses. The timing of the read strobe on a cartridge access is unknown.
- A write's data reaches the bus 50 ns after chip select. This time is an assumption.
- The monitor sends 16 KB at the start, not the whole 4 MB.

[1]: https://github.com/ijacquez/libyaul
[2]: https://github.com/YosysHQ/picorv32
[3]: https://github.com/LysergicWarp/beetle-saturn-libretro-cd-block-emulator/tree/host-cart
[4]: https://github.com/LysergicWarp/Sega-Saturn-CDB-Emulator
[5]: https://github.com/hitomi2500/wasca
[6]: https://github.com/LysergicWarp/LibHX
