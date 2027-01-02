# The gateware's tools in two stages, a tag each:
#   docker build --target synth -t dosei/rig-synth image      the FPGA CPU's compiler, yosys and Verilator
#   docker build --target place -t dosei/rig-place image      nextpnr, and the simulation's tools
#
# yosys comes from Debian testing, for its GCC 15 beside it: the FPGA CPU's program has the start-up
# image put in with #embed. Icarus stays at 12, since 13 refuses Wasca's sources.
#
# The base images are pinned by digest, and their packages by the snapshot that each one names in its
# sources, the day it was made. A snapshot's release files are past their date, so apt does not check it.
FROM debian:forky-slim@sha256:bb5ddb306e3f22778718ecf5a431d5238d01301ff307429a3f0ca9f3fbd0015c AS synth
RUN sed -i -e '/^URIs:/d' -e 's|^# http://snapshot|URIs: http://snapshot|' /etc/apt/sources.list.d/debian.sources \
 && printf 'Acquire::Check-Valid-Until "false";\n' > /etc/apt/apt.conf.d/99snapshot \
 && apt-get update \
 && apt-get install -y --no-install-recommends make python3 yosys verilator gcc-riscv64-unknown-elf \
    picolibc-riscv64-unknown-elf \
 && rm -rf /var/lib/apt/lists/*
# Only the C library's headers are used
ENV C_INCLUDE_PATH=/usr/lib/picolibc/riscv64-unknown-elf/include

FROM debian:trixie-slim@sha256:faa19aad47c2bab02ff384beff2e98af8a452d6a089015a639b502e123d48979 AS place
RUN sed -i -e '/^URIs:/d' -e 's|^# http://snapshot|URIs: http://snapshot|' /etc/apt/sources.list.d/debian.sources \
 && printf 'Acquire::Check-Valid-Until "false";\n' > /etc/apt/apt.conf.d/99snapshot \
 && apt-get update \
 && apt-get install -y --no-install-recommends make python3 nextpnr-ecp5 fpga-trellis iverilog g++ \
 && rm -rf /var/lib/apt/lists/*
