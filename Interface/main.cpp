
#include "Vspi_secded_top.h"
#include "verilated.h"

#include <array>
#include <cstdint>
#include <iostream>
#include <regex>
#include <stdexcept>
#include <string>

using Byte = std::uint8_t;
using Frame = std::array<Byte, 5>;

Byte parity(Byte value) {
    Byte p = 0;
    for (int bit = 0; bit < 8; ++bit) p ^= (value >> bit) & 1;
    return p;
}

Byte encodeNibble(Byte nibble) {
    nibble &= 0x0F;
    const Byte d0 = (nibble >> 0) & 1;
    const Byte d1 = (nibble >> 1) & 1;
    const Byte d2 = (nibble >> 2) & 1;
    const Byte d3 = (nibble >> 3) & 1;
    const Byte p1 = d0 ^ d1 ^ d3;
    const Byte p2 = d0 ^ d2 ^ d3;
    const Byte p4 = d1 ^ d2 ^ d3;
    const Byte hamming = static_cast<Byte>((d3 << 6) | (d2 << 5) |
        (d1 << 4) | (p4 << 3) | (d0 << 2) | (p2 << 1) | p1);
    return static_cast<Byte>(hamming | (parity(hamming) << 7));
}

Byte decodeNibble(Byte received) {
    const int s1 = ((received >> 0) ^ (received >> 2) ^
                    (received >> 4) ^ (received >> 6)) & 1;
    const int s2 = ((received >> 1) ^ (received >> 2) ^
                    (received >> 5) ^ (received >> 6)) & 1;
    const int s4 = ((received >> 3) ^ (received >> 4) ^
                    (received >> 5) ^ (received >> 6)) & 1;
    const int syndrome = (s4 << 2) | (s2 << 1) | s1;
    const int odd = parity(received);
    if (syndrome != 0 && !odd)
        throw std::runtime_error("Uncorrectable error in SPI response");
    if (syndrome != 0 && odd)
        received ^= static_cast<Byte>(1u << (syndrome - 1));
    // syndrome==0 and odd means the overall parity bit was damaged; data OK.
    return static_cast<Byte>((((received >> 4) & 7) << 1) |
                              ((received >> 2) & 1));
}

struct Simulator {
    VerilatedContext context;
    Vspi_secded_top dut;

    Simulator() : dut(&context) {
        dut.clk = 0;
        dut.reset = 1;
        dut.spi_cs_n = 1;
        dut.spi_sclk = 0;
        dut.spi_mosi = 0;
        dut.inject_enable = 0;
        dut.error_mask = 0;
        dut.fault_codeword_id = 0;
        ticks(6);
        dut.reset = 0;
        ticks(8);
    }

    void tick() {
        dut.clk = 0;
        dut.eval();
        context.timeInc(5);
        dut.clk = 1;
        dut.eval();
        context.timeInc(5);
    }
    void ticks(int count) { for (int i=0; i<count; ++i) tick(); }

    // Mode 0: hold MOSI before rising SCLK and sample MISO while SCLK high.
    Byte transferByte(Byte transmitted) {
        Byte received = 0;
        for (int bit = 7; bit >= 0; --bit) {
            dut.spi_mosi = (transmitted >> bit) & 1;
            dut.spi_sclk = 0;
            ticks(8);
            dut.spi_sclk = 1;
            ticks(8);
            received = static_cast<Byte>((received << 1) | (dut.spi_miso & 1));
            dut.spi_sclk = 0;
            ticks(8);
        }
        return received;
    }

    void startFrame() {
        dut.spi_sclk = 0;
        dut.spi_cs_n = 0;
        ticks(10);
    }
    void endFrame() {
        dut.spi_sclk = 0;
        dut.spi_cs_n = 1;
        ticks(10);
    }

    Frame calculate(Byte a, Byte b, Byte op, int fault_id, Byte mask) {
        Frame request{
            encodeNibble(op), encodeNibble(a >> 4), encodeNibble(a),
            encodeNibble(b >> 4), encodeNibble(b)
        };
        // Demonstrate corruption DURING serial transmission.
        
        if (fault_id >= 0 && fault_id < 5)
            request[static_cast<std::size_t>(fault_id)] ^= mask;

        startFrame();
        for (Byte codeword : request) (void)transferByte(codeword);
        endFrame();

        // Simulation-only completion polling
        int timeout = 1000;
        while (!dut.response_valid && --timeout > 0) tick();
        if (!dut.response_valid)
            throw std::runtime_error("Timed out waiting for hardware response");

        Frame reply{};
        startFrame();
        for (Byte& codeword : reply) codeword = transferByte(0x00);
        endFrame();
        ticks(8);
        if (dut.response_valid)
            throw std::runtime_error("Response handshake did not complete");
        return reply;
    }
};

const char* codewordName(int id) {
    switch (id) {
        case 0: return "opcode";
        case 1: return "operand A, upper nibble";
        case 2: return "operand A, lower nibble";
        case 3: return "operand B, upper nibble";
        case 4: return "operand B, lower nibble";
        default: return "none";
    }
}

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    Simulator sim;
    std::cout << "SECDED-Protected SPI Arithmetic Processor (Verilator)\n"
              << "Supported: +  -  &  |  ^   (unsigned operands 0..255)\n"
              << "The ALU produces 8-bit wrapped results. Type quit to exit.\n\n";
    const std::regex expression(R"(^\s*(\d+)\s*([+\-&|^])\s*(\d+)\s*$)");
    std::string line;
    while (true) {
        std::cout << "Calculation (e.g. 9 + 10): ";
        if (!std::getline(std::cin, line) || line == "quit" || line == "exit") break;
        std::smatch match;
        if (!std::regex_match(line, match, expression)) {
            std::cout << "Invalid expression or unsupported operator.\n\n";
            continue;
        }
        try {
            const unsigned long a = std::stoul(match[1].str());
            const unsigned long b = std::stoul(match[3].str());
            if (a > 255 || b > 255) {
                std::cout << "Operands must be 0..255.\n\n";
                continue;
            }
            const char operation = match[2].str()[0];
            Byte op = 0;
            switch (operation) {
                case '+': op=0; break;
                case '-': op=1; break;
                case '&': op=2; break;
                case '|': op=3; break;
                case '^': op=4; break;
            }

            std::cout << "Fault mode (0=none, 1=one-bit, 2=two-bit): ";
            std::string fault_mode_str;
            if (!std::getline(std::cin, fault_mode_str)) break;
            int mode = std::stoi(fault_mode_str);
            if (mode < 0 || mode > 2) {
                std::cout << "Choose 0, 1 or 2.\n\n";
                continue;
            }
            int target = -1;
            Byte mask = 0;
            if (mode != 0) {
                std::cout << "Codeword ID (0 opcode, 1 A-hi, 2 A-lo, "
                             "3 B-hi, 4 B-lo): ";
                std::string id_str;
                if (!std::getline(std::cin, id_str)) break;
                target = std::stoi(id_str);
                if (target < 0 || target > 4) {
                    std::cout << "Invalid codeword ID.\n\n";
                    continue;
                }
                // Easily demonstrable errors. 
                mask = (mode == 1) ? 0x04 : 0x05;
            }

            const Frame reply = sim.calculate(static_cast<Byte>(a),
                static_cast<Byte>(b), op, target, mask);
            Frame payload{};
            for (std::size_t i=0; i<5; ++i)
                payload[i] = decodeNibble(reply[i]);

            const Byte status = payload[0];
            const unsigned result = (payload[1] << 4) | payload[2];
            std::cout << "\n";
            if (status == 0 || status == 1) {
                std::cout << "Result: " << result << "\n";
                std::cout << "Errors corrected: " << unsigned(payload[4]) << "\n";
                if (status == 1)
                    std::cout << "Affected codeword: " << codewordName(payload[3]) << "\n";
                std::cout << "Status: SUCCESS\n";
            } else if (status == 2) {
                std::cout << "REJECTED: SECDED detected an uncorrectable error\n"
                          << "Affected codeword: " << codewordName(payload[3]) << "\n";
            } else if (status == 3) {
                std::cout << "REJECTED: Invalid opcode\n";
            } else {
                std::cout << "Unexpected status code: " << unsigned(status) << "\n";
            }
            std::cout << "\n";
        } catch (const std::exception& ex) {
            std::cout << "Error: " << ex.what() << "\n\n";
        }
    }
    sim.dut.final();
    return 0;
}
