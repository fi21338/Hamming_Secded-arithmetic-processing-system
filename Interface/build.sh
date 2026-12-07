#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

# Mac workaround for missing standard C++ header search paths, if needed.
if [[ "$(uname -s)" == "Darwin" ]] && command -v xcrun >/dev/null 2>&1; then
    export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"
    export CPLUS_INCLUDE_PATH="$SDKROOT/usr/include/c++/v1${CPLUS_INCLUDE_PATH:+:$CPLUS_INCLUDE_PATH}"
fi

verilator --cc --exe --build --top-module spi_secded_top \
    -Mdir sim_build -o spi_calc \
    -CFLAGS '-std=c++17' \
    ../rtl/spi_slave_mode0.sv \
    ../rtl/spi_secded_top.sv \
    ../rtl/configurable_fault_injector.sv \
    ../rtl/controller_fsm.sv \
    ../rtl/processor_registers.sv \
    ../rtl/alu8.sv \
    ../rtl/hamming74_enc.v \
    ../rtl/hamming74_dec.v \
    main.cpp

echo 'Build successful. Run: ./sim_build/spi_calc'
