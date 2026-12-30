# The gateware's tools in two stages, a tag each:
#   docker build --target synth -t dosei/rig-synth image      the FPGA CPU's compiler and yosys
#   docker build --target place -t dosei/rig-place image      nextpnr, and the simulation's tools
#
# yosys comes from Debian testing, for its GCC 15 beside it: the FPGA CPU's program has the start-up
# image put in with #embed. Icarus stays at 12, since 13 refuses Wasca's sources.
FROM debian:forky-slim AS synth
RUN apt-get update \
 && apt-get install -y --no-install-recommends make python3 yosys gcc-riscv64-unknown-elf \
    picolibc-riscv64-unknown-elf \
 && rm -rf /var/lib/apt/lists/*
# Only the C library's headers are used
ENV C_INCLUDE_PATH=/usr/lib/picolibc/riscv64-unknown-elf/include

FROM debian:trixie-slim AS place
RUN apt-get update \
 && apt-get install -y --no-install-recommends make python3 nextpnr-ecp5 fpga-trellis iverilog g++ \
 && rm -rf /var/lib/apt/lists/*
