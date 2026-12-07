
module controller_fsm (
    input  logic clk,
    input  logic reset,
    input  logic start,

    input  logic uncorrectable_error,
    input  logic [2:0] error_codeword_id,

    input  logic response_ready,

    output logic capture_command,
    output logic capture_result,
    output logic capture_error,
    output logic response_valid,

    output logic [2:0] failed_codeword_id
);

typedef enum logic [2:0] { 
    IDLE,
    CHECK,
    EXECUTE,
    RESPOND,
    ERROR

} state_t;
state_t state , next_state;

//state register:

always_ff @(posedge clk) begin
    if (reset)
        state <= IDLE;
    else
        state <= next_state;
    
end

//next state logic:

always_comb begin
    next_state = state;

    case (state) 

    IDLE: begin 
        if(start)
            next_state = CHECK;
    end

    CHECK: begin
        if (stored_error)
            next_state = ERROR;//command is rejected
        else  
            next_state = EXECUTE;//command is accepted
        end

    RESPOND: begin
        if (response_ready)
            next_state = IDLE;
    end
    
    EXECUTE: next_state = RESPOND;

    ERROR: next_state = RESPOND;

    default: next_state = IDLE;
        
    endcase
end
    
assign capture_command = (state == IDLE) && start && !reset;
assign capture_result = (state == EXECUTE);
assign capture_error = (state == ERROR);
assign response_valid = (state == RESPOND);
assign failed_codeword_id = stored_codeword_id;

//registers to store what hte accepted command contains- internal registers

logic stored_error;
logic[2:0] stored_codeword_id;

always_ff @(posedge clk) begin
    if (reset) begin 
        stored_error <= 1'b0;
        stored_codeword_id <= 3'd0;
    end
    else if (capture_command) begin
        stored_error<= uncorrectable_error;
        stored_codeword_id <= error_codeword_id;
    end
    
end

endmodule




