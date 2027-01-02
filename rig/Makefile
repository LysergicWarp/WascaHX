# The rig's gateware and its simulation. Each part runs in the image that has its tools:
#   make saturn    the start-up program and the simulation's test programs (hx/toolchain, LibHX's image)
#   make blank     zeros for the parts of the BIOS, before a make saturn without BIOS. The boot ROM does
#                  not start the result, the simulation's stand-in does (any of these)
#   make netlist   the FPGA CPU's program and the synthesised design (dosei/rig-synth)
#   make lint      Verilator's checks of the gateware (dosei/rig-synth)
#   make beetle    Beetle Saturn, which the simulation can run as its Saturn (dosei/beetle-build:trixie-1)
#   make system    puts a US BIOS where Beetle looks for it
#   make sim       the simulation (dosei/rig-place)
#   make place SEED=n, make bitstream SEED=n   (dosei/rig-place)
#
#   BIOS           a dump with the Security Code where v1.01a has it, for make saturn and make system
#   EMULATOR       the CD block emulator's clone, for make sim
#
# Beetle is the submodule beetle-saturn. It needs LF line ends, so on Windows:
#   git -c core.autocrlf=false submodule update --init rig/beetle-saturn
# Without it make sim leaves Beetle out.
OUT ?= build
BEETLE ?= beetle-saturn
WASCA := ../fpga_firmware_lattice/hdl
SEED ?= 0

SH := sh1eb-elf-
# Built for the SH-1, whose instructions the SH-2 has too: the simulation's core is one
SH_FLAGS := -m1 -mb -std=c2x -Os -ffreestanding -fomit-frame-pointer -Wall -Wextra -Werror \
	-Wl,--no-warn-rwx-segments
RV := riscv64-unknown-elf-
RV_FLAGS := -march=rv32i -mabi=ilp32 -std=gnu23 -Os -ffreestanding -nostdlib -Wall -Wextra -Werror

RIG_HDL := hdl/rig_top.v hdl/rig_core.v hdl/usb_fifo.v hdl/byte_fifo.v hdl/mem_arbiter.v \
	hdl/block_reader.v hdl/commands.v hdl/stream.v hdl/monitor.v hdl/sdram_bridge.v
WASCA_HDL := $(addprefix $(WASCA)/,picorv32.v pulsesync.v sniff_fifo.v)

ifneq ($(wildcard $(BEETLE)/mednafen/ss/cart/host.h),)
BEETLE_SOURCE := sim/beetle.cpp
BEETLE_FLAGS := -DBEETLE -I$(BEETLE)/libretro-common/include -I$(BEETLE)/mednafen/ss/cart
endif

.PHONY: saturn blank netlist lint beetle sim system place bitstream
.DELETE_ON_ERROR:

saturn: $(OUT)/boot.bin $(OUT)/payload.bin $(OUT)/hang.bin
system: $(OUT)/system/mpr-17933.bin
netlist: $(OUT)/rig.json
sim: $(OUT)/rig_tb.vvp $(OUT)/small_queue.vvp $(OUT)/world.vpi

$(OUT)/security.bin $(OUT)/areas.bin &: $(BIOS)
	dd if='$(BIOS)' of=$(OUT)/security.bin status=none iflag=skip_bytes,count_bytes skip=25088 count=3328
	dd if='$(BIOS)' of=$(OUT)/areas.bin status=none iflag=skip_bytes,count_bytes skip=28416 count=256
	printf '%s  %s\n' \
	    96b8ea48819cfa589f24c40aa149c224c420dccf38b730f00156efe25c9bbc8f $(OUT)/security.bin \
	    e1a1993ad0c16a87653c5f48bc9426170a8da530943b66257e8ab85ec255f487 $(OUT)/areas.bin \
	    | sha256sum --check --status

# Dated 1970, so a make saturn with BIOS cuts the real parts again. The program goes, since it may
# hold those.
blank:
	rm -f $(OUT)/boot.elf $(OUT)/boot.bin
	head -c 3328 /dev/zero > $(OUT)/security.bin
	head -c 256 /dev/zero > $(OUT)/areas.bin
	touch -d @0 $(OUT)/security.bin $(OUT)/areas.bin

$(OUT)/boot.elf: saturn/start.sx saturn/boot.c saturn/ring.c saturn/rig.h saturn/boot.ld $(OUT)/security.bin
	$(SH)gcc $(SH_FLAGS) -nostdlib -Wa,-I$(OUT) -T saturn/boot.ld -Wl,-Map,$(OUT)/boot.map \
	    -o $@ saturn/start.sx saturn/boot.c saturn/ring.c

$(OUT)/payload.elf: sim/payload.c saturn/ring.c saturn/rig.h sim/payload.ld
	$(SH)gcc $(SH_FLAGS) -nostdlib -T sim/payload.ld -o $@ sim/payload.c saturn/ring.c

$(OUT)/hang.elf: sim/payload.c saturn/ring.c saturn/rig.h sim/payload.ld
	$(SH)gcc $(SH_FLAGS) -DHANG -nostdlib -T sim/payload.ld -o $@ sim/payload.c saturn/ring.c

$(OUT)/%.bin: $(OUT)/%.elf
	$(SH)objcopy -O binary $< $@

$(OUT)/rig_cpu.elf: cpu/start.S cpu/main.c cpu/cpu.ld $(wildcard $(OUT)/boot.bin)
	$(RV)gcc $(RV_FLAGS) --embed-dir=$(OUT) -T cpu/cpu.ld -o $@ cpu/start.S cpu/main.c

$(OUT)/rig_cpu.hex: $(OUT)/rig_cpu.elf
	$(RV)objcopy -O binary $< $(OUT)/rig_cpu.raw
	python3 -I ../fpga_firmware_lattice/makehex.py $(OUT)/rig_cpu.raw 4096 > $@

# Without -e, a register driven from two blocks is only a warning to yosys, which carries on
$(OUT)/rig.json: $(RIG_HDL) $(WASCA_HDL) $(WASCA)/pll.v $(OUT)/rig_cpu.hex
	cd $(OUT) && yosys -q -e 'conflicting drivers' -l yosys.log -p "read_verilog -I$(abspath $(WASCA)) \
	    $(abspath $(RIG_HDL) $(WASCA_HDL) $(WASCA)/pll.v); synth_ecp5 -json rig.json -top rig_top; stat"

lint:
	verilator --lint-only -Wall --top-module rig_top -I$(WASCA) hdl/lint.vlt $(RIG_HDL) $(WASCA_HDL) \
	    $(WASCA)/pll.v -v /usr/share/yosys/ecp5/cells_bb.v

# The memory model looks every 0.5 ns whether a write's precharge is due. At each clock edge is enough,
# if anything later, and saves most of the simulation's time.
$(OUT)/sdram_model.v: $(WASCA)/mt48lc16m16a2.v
	sed 's/always RAS_clk = #0.5 ~RAS_clk;/always @(Clk) RAS_clk = #0.5 ~RAS_clk;/' $< > $@
	grep -q 'always @(Clk) RAS_clk' $@

$(OUT)/rig_tb.vvp: sim/rig_tb.v sim/ft2232h.v sim/parts.v $(RIG_HDL) $(WASCA_HDL) $(OUT)/sdram_model.v
	iverilog -g2012 -s rig_tb -I $(WASCA) -o $@ $^

# The same with a monitor queue of 256 writes, which overflows
$(OUT)/small_queue.vvp: sim/rig_tb.v sim/ft2232h.v sim/parts.v $(RIG_HDL) $(WASCA_HDL) $(OUT)/sdram_model.v
	iverilog -g2012 -s rig_tb -DQUEUE_BITS=8 -I $(WASCA) -o $@ $^

$(OUT)/world.vpi: sim/world.cpp $(BEETLE_SOURCE) $(EMULATOR)/src/cpu/sh1.cpp $(EMULATOR)/src/cpu/instructions.cpp \
    $(EMULATOR)/src/state.cpp sim/saturn.h
	g++ -std=c++20 -O2 -fPIC -shared -Wall -Wextra $(BEETLE_FLAGS) -I$(EMULATOR)/src/cpu -I$(EMULATOR)/include \
	    -I/usr/include/iverilog -o $@ $(filter %.cpp,$^)

beetle:
	$(MAKE) -C $(BEETLE) platform=unix

$(OUT)/system/mpr-17933.bin: $(BIOS)
	mkdir -p $(@D)
	cp '$(BIOS)' $@

# For a -7 FPGA. Wasca's v1.10 board has the slower -6.
# Without --parallel-refine, which gives a seed another placement each time
$(OUT)/seed_$(SEED).config: $(OUT)/rig.json hdl/rig.lpf
	nextpnr-ecp5 --speed 7 --seed $(SEED) --json $(OUT)/rig.json --lpf hdl/rig.lpf --textcfg $@ \
	    --25k --freq 145 --package CABGA256 > $(OUT)/seed_$(SEED).log 2>&1

place: $(OUT)/seed_$(SEED).config

bitstream: $(OUT)/seed_$(SEED).config
	ecppack $< $(OUT)/rig.bit
