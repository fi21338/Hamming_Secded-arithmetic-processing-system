
module processor_registers (
    input logic clk,
    input logic reset,

    // Control signals from the FSM
    input logic capture_command,
    input logic capture_result,
    input logic capture_error,

    // Recovered operands and opcode
    input logic [7:0] decoded_a,
    input logic [7:0] decoded_b,
    input logic [2:0] decoded_op,

    // alu outputs
    input logic [7:0] alu_result,
    input logic       alu_zero,

    // registered operands
    output logic [7:0] a_reg,
    output logic [7:0] b_reg,
    output logic [2:0] op_reg,

    // registered response
    output logic [7:0] result_reg,
    output logic       zero_reg,
    output logic       rejected_reg
);

    // COMMAND REGISTERS
    always_ff @(posedge clk) begin
        if (reset) begin
            a_reg  <= 8'd0;
            b_reg  <= 8'd0;
            op_reg <= 3'd0;
        end
        else if (capture_command) begin
            a_reg  <= decoded_a;
            b_reg  <= decoded_b;
            op_reg <= decoded_op;
        end
    end

    // RESPONSE REGISTERS
    always_ff @(posedge clk) begin
        if (reset) begin
            result_reg   <= 8'd0;
            zero_reg     <= 1'b0;
            rejected_reg <= 1'b0;
        end

        else if (capture_command) begin
            result_reg   <= 8'd0;
            zero_reg     <= 1'b0;
            rejected_reg <= 1'b0;
        end

        else if (capture_result) begin
            result_reg   <= alu_result;
            zero_reg     <= alu_zero;
            rejected_reg <= 1'b0;
        end

        else if (capture_error) begin
            result_reg   <= 8'd0;
            zero_reg     <= 1'b0;
            rejected_reg <= 1'b1;
        end
    end

endmodule

