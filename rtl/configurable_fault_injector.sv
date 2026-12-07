
module configurable_fault_injector (
    input  logic [7:0] data_in,
    input  logic [7:0] error_mask,
    input  logic       inject_enable,
    output logic [7:0] data_out
);

    always_comb begin
        if (inject_enable == 0)
            data_out = data_in;
        else  
            data_out = error_mask ^ data_in;

    end

endmodule
