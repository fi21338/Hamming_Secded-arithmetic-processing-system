# Run with cocotb 2.x and Verilator.
SIM = verilator
TOPLEVEL_LANG = verilog

RTL_DIR := $(abspath ../../rtl)

VERILOG_SOURCES = \
    $(RTL_DIR)/hamming74_enc.v \
    $(RTL_DIR)/hamming74_dec.v \
    $(RTL_DIR)/configurable_fault_injector.sv \
    $(RTL_DIR)/secded_channel.sv \
    $(RTL_DIR)/alu8.sv \
    $(RTL_DIR)/controller_fsm.sv \
    $(RTL_DIR)/processor_registers.sv \
    $(RTL_DIR)/secded_alu_top.sv

COCOTB_TOPLEVEL = secded_alu_top
COCOTB_TEST_MODULES = test_secded_alu_top

include $(shell cocotb-config --makefiles)/Makefile.sim