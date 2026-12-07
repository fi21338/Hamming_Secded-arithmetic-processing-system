
module spi_secded_top (
    input  logic       clk,
    input  logic       reset,
    input  logic       spi_sclk,
    input  logic       spi_cs_n,
    input  logic       spi_mosi,
    output logic       spi_miso,

    
    // on-wire fault tests
    input  logic       inject_enable,
    input  logic [7:0] error_mask,
    input  logic [2:0] fault_codeword_id,

    // Debug/status pins for simulation. returns by MISO.
    output logic       response_valid,
    output logic [7:0] result_out,
    output logic       rejected_out,
    output logic [2:0] failed_codeword_id
);
    
    
 
    logic [7:0] spi_rx_byte, spi_tx_byte;
    logic       spi_rx_valid, spi_cs_start;
    logic [2:0] spi_tx_index;

    spi_slave_mode0 u_spi (
        .clk(clk), .reset(reset),
        .spi_sclk(spi_sclk), .spi_cs_n(spi_cs_n), .spi_mosi(spi_mosi),
        .spi_miso(spi_miso),
        .rx_byte(spi_rx_byte), .rx_valid(spi_rx_valid),
        .cs_start(spi_cs_start),
        .tx_index(spi_tx_index), .tx_byte(spi_tx_byte)
    );

    logic [7:0] command_word [0:4];
    logic [2:0] frame_byte_count;
    logic       read_response_frame;
    logic       start_request;
    logic       response_ready_internal;

    always_ff @(posedge clk) begin
        if (reset) begin
            frame_byte_count       <= 3'd0;
            read_response_frame    <= 1'b0;
            start_request          <= 1'b0;
            response_ready_internal <= 1'b0;
            for (int i=0; i<5; i++)
                command_word[i] <= 8'd0;
        end else begin
            start_request           <= 1'b0;
            response_ready_internal <= 1'b0;

            if (spi_cs_start) begin
                // The host waits for response_valid before fetching response.
                read_response_frame <= response_valid;
                frame_byte_count    <= 3'd0;
            end

            if (spi_rx_valid) begin
                if (!read_response_frame) begin
                    if (frame_byte_count < 3'd5) begin
                        command_word[frame_byte_count] <= spi_rx_byte;
                        if (frame_byte_count == 3'd4)
                            start_request <= 1'b1;
                        frame_byte_count <= frame_byte_count + 3'd1;
                    end
                end else begin
                    // During response fetch, MOSI bytes are ignored.
                    // Acknowledge after the host clocks all five result bytes.
                    if (frame_byte_count == 3'd4)
                        response_ready_internal <= 1'b1;
                    if (frame_byte_count < 3'd5)
                        frame_byte_count <= frame_byte_count + 3'd1;
                end
            end
        end
    end

  
    // Five SECDED decoders: sender has  encoded the SPI bytes alreadty.
    //no ecnoder on the incoming spi path
    
    logic [3:0] decoded_nibble [0:4];
    logic [4:0] single_flags, double_flags, parity_flags;
    logic [7:0] faulted_word [0:4];

    for (genvar g=0; g<5; g++) begin : receive_channels
        localparam logic [2:0] CHANNEL_ID = 3'(g);
        configurable_fault_injector u_fault (
            .data_in(command_word[g]),
            .error_mask(error_mask),
            .inject_enable(inject_enable && (fault_codeword_id == CHANNEL_ID)),
            .data_out(faulted_word[g])
        );
        hamming74_dec u_decoder (
            .i_data(faulted_word[g][6:0]),
            .i_parity(faulted_word[g][7]),
            .o_syndrome(),
            .o_data(decoded_nibble[g]),
            .o_1bit_error(single_flags[g]),
            .o_2bit_error(double_flags[g]),
            .o_parity_error(parity_flags[g])
        );
    end

    wire [7:0] decoded_a = {decoded_nibble[1], decoded_nibble[2]};
    wire [7:0] decoded_b = {decoded_nibble[3], decoded_nibble[4]};
    wire [2:0] decoded_op = decoded_nibble[0][2:0];
    wire invalid_opcode = decoded_nibble[0][3] || (decoded_op > 3'd4);
    wire any_double = |double_flags;
    wire any_rejection = any_double || invalid_opcode;

    logic [2:0] first_failed_id, first_corrected_id;
    logic [2:0] correction_count;

    always_comb begin
        first_failed_id    = 3'd0;
        first_corrected_id = 3'd7; 
        correction_count   = 3'd0;

        // Lowest-numbered affected channel takes priority.
        for (int i=0; i<5; i++) begin
            correction_count = correction_count +
                {2'b00, (single_flags[i] | parity_flags[i])};
        end
        if (double_flags[0])      first_failed_id = 3'd0;
        else if (double_flags[1]) first_failed_id = 3'd1;
        else if (double_flags[2]) first_failed_id = 3'd2;
        else if (double_flags[3]) first_failed_id = 3'd3;
        else if (double_flags[4]) first_failed_id = 3'd4;

        if (single_flags[0] || parity_flags[0])      first_corrected_id = 3'd0;
        else if (single_flags[1] || parity_flags[1]) first_corrected_id = 3'd1;
        else if (single_flags[2] || parity_flags[2]) first_corrected_id = 3'd2;
        else if (single_flags[3] || parity_flags[3]) first_corrected_id = 3'd3;
        else if (single_flags[4] || parity_flags[4]) first_corrected_id = 3'd4;
    end

    
    // Existing user FSM, register bank and ALU.
    
    logic capture_command, capture_result, capture_error;
    logic [7:0] a_reg, b_reg, alu_result;
    logic [2:0] op_reg;
    logic alu_zero, zero_out;

    controller_fsm u_fsm (
        .clk(clk), .reset(reset), .start(start_request),
        .uncorrectable_error(any_rejection),
        .error_codeword_id(first_failed_id),
        .response_ready(response_ready_internal),
        .capture_command(capture_command),
        .capture_result(capture_result),
        .capture_error(capture_error),
        .response_valid(response_valid),
        .failed_codeword_id(failed_codeword_id)
    );

    processor_registers u_registers (
        .clk(clk), .reset(reset),
        .capture_command(capture_command),
        .capture_result(capture_result),
        .capture_error(capture_error),
        .decoded_a(decoded_a), .decoded_b(decoded_b), .decoded_op(decoded_op),
        .alu_result(alu_result), .alu_zero(alu_zero),
        .a_reg(a_reg), .b_reg(b_reg), .op_reg(op_reg),
        .result_reg(result_out), .zero_reg(zero_out),
        .rejected_reg(rejected_out)
    );

    alu8 u_alu (
        .a(a_reg), .b(b_reg), .op(op_reg),
        .result(alu_result), .zero(alu_zero)
    );

    // Preserving metadata.
    logic [2:0] correction_count_reg, corrected_id_reg;
    logic       invalid_opcode_reg, double_error_reg;
    always_ff @(posedge clk) begin
        if (reset) begin
            correction_count_reg <= 3'd0;
            corrected_id_reg     <= 3'd7;
            invalid_opcode_reg   <= 1'b0;
            double_error_reg     <= 1'b0;
        end else if (capture_command) begin
            correction_count_reg <= correction_count;
            corrected_id_reg     <= first_corrected_id;
            invalid_opcode_reg   <= invalid_opcode;
            double_error_reg     <= any_double;
        end
    end

    
    // Response
    
    logic [3:0] response_payload [0:4];
    logic [7:0] response_codeword [0:4];
    logic [6:0] response_hamming [0:4];
    logic       response_parity [0:4];

    always_comb begin
        // 0 clean; 1 corrected; 2 detected uncorrectable; 3 invalid op.
        if (rejected_out) begin
            response_payload[0] = double_error_reg ? 4'd2 : 4'd3;
        end else begin
            response_payload[0] = (correction_count_reg != 3'd0) ? 4'd1 : 4'd0;
        end
        response_payload[1] = result_out[7:4];
        response_payload[2] = result_out[3:0];
        if (rejected_out)
            response_payload[3] = double_error_reg ? {1'b0, failed_codeword_id} : 4'd0;
        else if (correction_count_reg != 3'd0)
            response_payload[3] = {1'b0, corrected_id_reg};
        else
            response_payload[3] = 4'hF;
        response_payload[4] = {1'b0, correction_count_reg};
    end

    for (genvar j=0; j<5; j++) begin : reply_channels
        hamming74_enc u_encoder (
            .i_data(response_payload[j]),
            .o_hamming_code(response_hamming[j]),
            .o_parity(response_parity[j])
        );
        assign response_codeword[j] = {response_parity[j], response_hamming[j]};
    end

    assign spi_tx_byte = (response_valid && spi_tx_index < 3'd5) ?
        response_codeword[spi_tx_index] : 8'h00;
endmodule
