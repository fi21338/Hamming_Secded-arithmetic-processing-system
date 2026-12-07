"""cocotb tests for a complete simulated SPI-to-SECDED-to-ALU path.

SPI mode 0, MSB first, one outstanding command (five protected bytes).
"""
import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, Timer


def parity(byte):
    return byte.bit_count() & 1


def encode(nibble):
    d0, d1, d2, d3 = [(nibble >> k) & 1 for k in range(4)]
    p1, p2, p4 = d0 ^ d1 ^ d3, d0 ^ d2 ^ d3, d1 ^ d2 ^ d3
    code = (d3 << 6) | (d2 << 5) | (d1 << 4) | (p4 << 3) | (d0 << 2) | (p2 << 1) | p1
    return code | (parity(code) << 7)


def decode(byte):
    s1 = ((byte >> 0) ^ (byte >> 2) ^ (byte >> 4) ^ (byte >> 6)) & 1
    s2 = ((byte >> 1) ^ (byte >> 2) ^ (byte >> 5) ^ (byte >> 6)) & 1
    s4 = ((byte >> 3) ^ (byte >> 4) ^ (byte >> 5) ^ (byte >> 6)) & 1
    syndrome = s1 | (s2 << 1) | (s4 << 2)
    if syndrome and not parity(byte):
        raise AssertionError(f"uncorrectable SPI response: {byte:02x}")
    if syndrome and parity(byte):
        byte ^= 1 << (syndrome - 1)
    return (((byte >> 4) & 7) << 1) | ((byte >> 2) & 1)


async def setup(dut):
    dut.clk.value = 0
    dut.reset.value = 1
    dut.spi_cs_n.value = 1
    dut.spi_sclk.value = 0
    dut.spi_mosi.value = 0
    dut.inject_enable.value = 0
    dut.error_mask.value = 0
    dut.fault_codeword_id.value = 0
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    await ClockCycles(dut.clk, 6)
    dut.reset.value = 0
    await ClockCycles(dut.clk, 8)


async def start_frame(dut):
    dut.spi_sclk.value = 0
    dut.spi_cs_n.value = 0
    await ClockCycles(dut.clk, 12)


async def end_frame(dut):
    dut.spi_sclk.value = 0
    dut.spi_cs_n.value = 1
    await ClockCycles(dut.clk, 12)


async def byte_xfer(dut, value):
    received = 0
    for bit in range(7, -1, -1):
        dut.spi_sclk.value = 0
        dut.spi_mosi.value = (value >> bit) & 1
        await ClockCycles(dut.clk, 8)
        dut.spi_sclk.value = 1
        await ClockCycles(dut.clk, 8)
        await Timer(1, unit="ns")
        received = (received << 1) | int(dut.spi_miso.value)
        dut.spi_sclk.value = 0
        await ClockCycles(dut.clk, 8)
    return received


async def transaction(dut, a, b, op, inject_at=None, mask=0, internal=False):
    command = [encode(op), encode(a >> 4), encode(a & 15), encode(b >> 4), encode(b & 15)]
    if inject_at is not None:
        if internal:
            dut.inject_enable.value = 1
            dut.fault_codeword_id.value = inject_at
            dut.error_mask.value = mask
        else:
            # Real corruption of the serially transmitted codeword.
            command[inject_at] ^= mask
            dut.inject_enable.value = 0

    await start_frame(dut)
    for byte in command:
        await byte_xfer(dut, byte)
    await end_frame(dut)

    # Wait for the hardware FSM to prepare its registered result.
    for _ in range(100):
        await ClockCycles(dut.clk, 1)
        await Timer(1, unit="ns")
        if int(dut.response_valid.value):
            break
    else:
        raise AssertionError("No response from processor")

    # verifying the response is held while the SPI master is not fetching it.
    held_result = int(dut.result_out.value)
    await ClockCycles(dut.clk, 5)
    assert int(dut.response_valid.value) == 1, "valid dropped before ACK"
    assert int(dut.result_out.value) == held_result, "result changed under stall"

    await start_frame(dut)
    response = [await byte_xfer(dut, 0) for _ in range(5)]
    await end_frame(dut)
    await ClockCycles(dut.clk, 3)
    assert int(dut.response_valid.value) == 0, "response did not acknowledge"
    dut.inject_enable.value = 0
    return [decode(b) for b in response]


@cocotb.test()
async def test_clean_arithmetic(dut):
    await setup(dut)
    for a, b, op, expected in [(9, 10, 0, 19), (100, 45, 1, 55), (12, 10, 2, 8),
                               (12, 10, 3, 14), (12, 10, 4, 6), (255, 1, 0, 0)]:
        status, upper, lower, location, count = await transaction(dut, a, b, op)
        assert status == 0, f"unexpected status {status}"
        assert (upper << 4 | lower) == expected, "wrong ALU result over SPI"
        assert location == 15 and count == 0


@cocotb.test()
async def test_single_bit_corrected_serial_data(dut):
    await setup(dut)
    # Corrupt the lower four bits of operand B while transmitting over SPI.
    status, hi, lo, location, count = await transaction(dut, 9, 10, 0, inject_at=4, mask=0x04)
    assert (status, (hi << 4) | lo, location, count) == (1, 19, 4, 1)


@cocotb.test()
async def test_double_bit_rejected_serial_data(dut):
    await setup(dut)
    status, hi, lo, location, count = await transaction(dut, 9, 10, 0, inject_at=4, mask=0x05)
    assert status == 2 and location == 4
    assert int(dut.rejected_out.value) == 1


@cocotb.test()
async def test_internal_fault_injector_hook(dut):
    await setup(dut)
    status, hi, lo, location, count = await transaction(
        dut, 15, 9, 0, inject_at=2, mask=0x20, internal=True)
    assert (status, (hi << 4) | lo, location, count) == (1, 24, 2, 1)


@cocotb.test()
async def test_unsupported_opcode_rejected(dut):
    await setup(dut)
    status, hi, lo, location, count = await transaction(dut, 9, 10, 5)
    assert status == 3 and location == 0
