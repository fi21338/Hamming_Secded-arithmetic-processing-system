
module secded_channel (
    input  logic [3:0] data_in,
    input  logic [7:0] error_mask,
    input  logic       inject_enable,

    output logic [3:0] data_out,
    output logic       single_error,
    output logic       double_error,
    output logic       parity_error,
    output logic [6:0] syndrome
);

    // Connections between modules
    logic [6:0] encoded_hamming;
    logic       encoded_parity;
    logic [7:0] corrupted_codeword;

    // Hamming encoder
    hamming74_enc u_encoder (
        .i_data(data_in),
        .o_hamming_code(encoded_hamming),
        .o_parity(encoded_parity)
    );

    //fault injector
    configurable_fault_injector u_fault (
        .data_in({encoded_parity, encoded_hamming}),
        .error_mask(error_mask),
        .inject_enable(inject_enable),
        .data_out(corrupted_codeword)
    );

    // Hamming decoder
    hamming74_dec u_decoder (
        .i_data(corrupted_codeword[6:0]),
        .i_parity(corrupted_codeword[7]),
        .o_syndrome(syndrome),
        .o_data(data_out),
        .o_1bit_error(single_error),
        .o_2bit_error(double_error),
        .o_parity_error(parity_error)
    );

endmodule
