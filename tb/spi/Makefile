SIM ?= verilator
TOPLEVEL_LANG = verilog

VERILOG_SOURCES = $(addprefix $(abspath ../../rtl)/, \
    spi_slave_mode0.sv \
    spi_secded_top.sv \
    alu8.sv \
    configurable_fault_injector.sv \
    controller_fsm.sv \
    processor_registers.sv \
    hamming74_enc.v \
    hamming74_dec.v \
)

COCOTB_TOPLEVEL = spi_secded_top
COCOTB_TEST_MODULES = test_spi_secded

include $(shell cocotb-config --makefiles)/Makefile.sim
