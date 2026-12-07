"""cocotb 2.x tests for the five-channel SECDED ALU processor.

Assumes the five-state controller discussed in the project:
IDLE -> CHECK -> EXECUTE/ERROR -> RESPOND -> IDLE.
"""

from itertools import combinations

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer


async def tick(dut):
    """Wait for a rising edge and let registered outputs settle."""
    await RisingEdge(dut.clk)
    await Timer(1, unit="ns")


def read(signal):
    return int(signal.value)


async def initialize(dut):
    """Reset the DUT and start a 10 ns system clock."""
    dut.clk.value = 0
    dut.reset.value = 1
    dut.start.value = 0
    dut.response_ready.value = 0
    dut.a_in.value = 0
    dut.b_in.value = 0
    dut.op_in.value = 0
    dut.inject_enable.value = 0
    dut.error_mask.value = 0
    dut.fault_codeword_id.value = 0

    clock = Clock(dut.clk, 10, unit="ns")
    clock.start()
    await tick(dut)
    await tick(dut)

    assert read(dut.response_valid) == 0, "response_valid must be low after reset"
    assert read(dut.rejected_out) == 0, "rejected_out must be reset"
    dut.reset.value = 0
    return clock


async def transaction(
    dut, a, b, op, *, expected_result=None,
    inject=False, mask=0, codeword=0, expect_reject=False,
    hold_cycles=0, change_inputs_after_capture=False,
):
    """Submit one command, check response, then acknowledge it."""
    assert read(dut.response_valid) == 0, "Previous response not acknowledged"

    dut.a_in.value = a
    dut.b_in.value = b
    dut.op_in.value = op
    dut.inject_enable.value = int(inject)
    dut.error_mask.value = mask
    dut.fault_codeword_id.value = codeword
    dut.response_ready.value = 0
    dut.start.value = 1   
 # Edge 1: IDLE -> CHECK, store command and error information.
    await tick(dut)
    dut.start.value = 0

    if change_inputs_after_capture:
        # Prove the accepted command/error status were registered.
        dut.a_in.value = a ^ 0xFF
        dut.b_in.value = b ^ 0xFF
        dut.op_in.value = (op + 1) & 0x7
        dut.inject_enable.value = 0 if inject else 1
        dut.error_mask.value = 0 if inject else 0b00000011
        dut.fault_codeword_id.value = 0

    # Edge 2: CHECK -> EXECUTE or ERROR.
    await tick(dut)
    assert read(dut.response_valid) == 0, "Response became valid too early"

    # Edge 3: EXECUTE/ERROR -> RESPOND, store response.
    await tick(dut)

    def check_response():
        assert read(dut.response_valid) == 1, "Response not produced"
        assert read(dut.rejected_out) == int(expect_reject), (
            f"Wrong rejection status for a={a}, b={b}, op={op}, "
            f"mask=0x{mask:02x}, codeword={codeword}"
        )
        if expect_reject:
            assert read(dut.result_out) == 0, "Rejected command has a nonzero result"
            assert read(dut.failed_codeword_id) == codeword, (
                f"Wrong failed codeword: expected {codeword}"
            )
        else:
            assert expected_result is not None
            assert read(dut.result_out) == expected_result, (
                f"Expected {expected_result}, got {read(dut.result_out)} "
                f"for a={a}, b={b}, op={op}, mask=0x{mask:02x}, "
                f"codeword={codeword}"
            )
            assert read(dut.zero_out) == int(expected_result == 0), (
                "Incorrect ALU zero flag"
            )

    check_response()

    #response must remain valid and unchanged until acknowledged.
    for _ in range(hold_cycles):
        await tick(dut)
        check_response()

    dut.response_ready.value = 1
    await tick(dut)  # RESPOND -> IDLE
    assert read(dut.response_valid) == 0, "Response did not clear after handshake"
    dut.response_ready.value = 0


@cocotb.test()
async def test_arithmetic_without_faults(dut):
    await initialize(dut)
    cases = [
        (9, 10, 0, 19),       # ADD
        (100, 45, 1, 55),    # SUB
        (12, 10, 2, 8),      # AND
        (12, 10, 3, 14),     # OR
        (12, 10, 4, 6),      # XOR
        (255, 1, 0, 0),      # Eight-bit overflow wraps to zero
        (0, 1, 1, 255),      # Eight-bit subtraction wraps
    ]
    for a, b, op, expected in cases:
        await transaction(dut, a, b, op, expected_result=expected)


@cocotb.test()
async def test_every_single_bit_fault(dut):
    await initialize(dut)
    
    for codeword in range(5):
        for bit in range(8):
            await transaction(
                dut, 9, 10, 0,
                expected_result=19,
                inject=True,
                mask=1 << bit,
                codeword=codeword,
            )


@cocotb.test()
async def test_every_double_bit_fault(dut):
    await initialize(dut)
    
    for codeword in range(5):
        for bit_a, bit_b in combinations(range(8), 2):
            await transaction(
                dut, 15, 9, 0,
                inject=True,
                mask=(1 << bit_a) | (1 << bit_b),
                codeword=codeword,
                expect_reject=True,
            )


@cocotb.test()
async def test_latched_inputs_and_response_handshake(dut):
    await initialize(dut)
    
    await transaction(
        dut, 9, 10, 0, expected_result=19,
        hold_cycles=3,
        change_inputs_after_capture=True,
    )
    
    await transaction(
        dut, 15, 9, 0,
        inject=True, mask=0b00000101, codeword=4,
        expect_reject=True,
        hold_cycles=3,
        change_inputs_after_capture=True,
    )
