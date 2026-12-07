
module secded_alu_top (
    input logic clk,
    input logic reset,
    input logic start,
    input logic response_ready,

    // Original calculation inputs
    input logic [7:0] a_in,
    input logic [7:0] b_in,
    input logic [2:0] op_in,

    // Fault injection controls
    input logic inject_enable,
    input logic [7:0] error_mask,
    input logic [2:0] fault_codeword_id,

    // Final response outputs
    output logic [7:0] result_out,
    output logic zero_out,
    output logic rejected_out,
    output logic response_valid,
    output logic [2:0] failed_codeword_id
);

    
    // 1. internal wires/signals
    

    // Decoded four-bit data
    logic [3:0] decoded_opcode;
    logic [3:0] decoded_a_upper;
    logic [3:0] decoded_a_lower;
    logic [3:0] decoded_b_upper;
    logic [3:0] decoded_b_lower;

    // Error flags from each codeword
    logic [4:0] single_error_flags;
    logic [4:0] double_error_flags;
    logic [4:0] parity_error_flags;

    
    // 2. SECDED CHANNELS
    

    // Channel 0: Protecting opcode
    secded_channel u_opcode_channel (
        .data_in({1'b0, op_in}),
        .error_mask(error_mask),
        .inject_enable(
            inject_enable && (fault_codeword_id == 3'd0)
        ),
        .data_out(decoded_opcode),
        .single_error(single_error_flags[0]),
        .double_error(double_error_flags[0]),
        .parity_error(parity_error_flags[0]),
        .syndrome()
    );

    // Channel 1: Operand A upper nibble
    secded_channel u_a_upper (
        .data_in(a_in[7:4]),
        .error_mask(error_mask),
        .inject_enable(
            inject_enable && (fault_codeword_id == 3'd1)
        ),
        .data_out(decoded_a_upper),
        .single_error(single_error_flags[1]),
        .double_error(double_error_flags[1]),
        .parity_error(parity_error_flags[1]),
        .syndrome()
    );

    // Channel 2: Operand A lower nibble
    secded_channel u_a_lower (
        .data_in(a_in[3:0]),
        .error_mask(error_mask),
        .inject_enable(
            inject_enable && (fault_codeword_id == 3'd2)
        ),
        .data_out(decoded_a_lower),
        .single_error(single_error_flags[2]),
        .double_error(double_error_flags[2]),
        .parity_error(parity_error_flags[2]),
        .syndrome()
    );

    // Channel 3: Operand B upper nibble
    secded_channel u_b_upper (
        .data_in(b_in[7:4]),
        .error_mask(error_mask),
        .inject_enable(
            inject_enable && (fault_codeword_id == 3'd3)
        ),
        .data_out(decoded_b_upper),
        .single_error(single_error_flags[3]),
        .double_error(double_error_flags[3]),
        .parity_error(parity_error_flags[3]),
        .syndrome()
    );

    // Channel 4: Operand B lower nibble
    secded_channel u_b_lower (
        .data_in(b_in[3:0]),
        .error_mask(error_mask),
        .inject_enable(
            inject_enable && (fault_codeword_id == 3'd4)
        ),
        .data_out(decoded_b_lower),
        .single_error(single_error_flags[4]),
        .double_error(double_error_flags[4]),
        .parity_error(parity_error_flags[4]),
        .syndrome()
    );

    
    // 3. reconstructing the byte
    

    logic [7:0] decoded_a;
    logic [7:0] decoded_b;
    logic [2:0] decoded_op;

    assign decoded_a =
        {decoded_a_upper, decoded_a_lower};

    assign decoded_b =
        {decoded_b_upper, decoded_b_lower};

    assign decoded_op = decoded_opcode[2:0];

    
    // 4. error detection and error identification
    

    logic any_uncorrectable;
    logic [2:0] first_failed_id;

    // check for any double-bit error.
    assign any_uncorrectable = |double_error_flags;

    // Find the first failed codeword
    always_comb begin
        first_failed_id = 3'd0;

        if (double_error_flags[0])
            first_failed_id = 3'd0;
        else if (double_error_flags[1])
            first_failed_id = 3'd1;
        else if (double_error_flags[2])
            first_failed_id = 3'd2;
        else if (double_error_flags[3])
            first_failed_id = 3'd3;
        else if (double_error_flags[4])
            first_failed_id = 3'd4;
    end

    
    // 5. FSM CONTROL SIGNALS
    

    logic capture_command;
    logic capture_result;
    logic capture_error;

    controller_fsm u_controller (
        .clk(clk),
        .reset(reset),
        .start(start),

        .uncorrectable_error(any_uncorrectable),
        .error_codeword_id(first_failed_id),

        .response_ready(response_ready),

        .capture_command(capture_command),
        .capture_result(capture_result),
        .capture_error(capture_error),
        .response_valid(response_valid),

        .failed_codeword_id(failed_codeword_id)
    );

    
    // 6. REGISTERED COMMAND AND RESPONSE
    

    logic [7:0] a_reg;
    logic [7:0] b_reg;
    logic [2:0] op_reg;

    logic [7:0] alu_result;
    logic alu_zero;

    processor_registers u_registers (
        .clk(clk),
        .reset(reset),

        .capture_command(capture_command),
        .capture_result(capture_result),
        .capture_error(capture_error),

        .decoded_a(decoded_a),
        .decoded_b(decoded_b),
        .decoded_op(decoded_op),

        .alu_result(alu_result),
        .alu_zero(alu_zero),

        .a_reg(a_reg),
        .b_reg(b_reg),
        .op_reg(op_reg),

        .result_reg(result_out),
        .zero_reg(zero_out),
        .rejected_reg(rejected_out)
    );

    
    // 7. 8-bit alu instantiation
    

    alu8 u_alu (
        .a(a_reg),
        .b(b_reg),
        .op(op_reg),

        .result(alu_result),
        .zero(alu_zero)
    );

endmodule

