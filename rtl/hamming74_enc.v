
/*
	Project name: 
		Hamming74 SECDED to LEDs
		
	Description:
		This is a Hamming74 encoder with an extra parity bit.
		
		o_hamming_code = Hamming74(i_data[3:0])
		Resources:  https://www.youtube.com/watch?v=8VXA021mHcM
		
	Author: 
		Ovidiu Plugariu / www.ovisign.com
		
    Disclaimer: 
		Please note that all the source codes are provided "as-is" with no warranty for further usage.
		For further support or modification, please send an email to ovidiu@ovisign.com
*/

module hamming74_enc(
    input  [3:0] i_data,
	output [6:0] o_hamming_code,
	output       o_parity              // optional
    );

    reg p1, p2, p4;

	always @(*) begin
	    p1 = i_data[0] ^ i_data[1] ^ i_data[3];
		p2 = i_data[0] ^ i_data[2] ^ i_data[3];
		p4 = i_data[1] ^ i_data[2] ^ i_data[3];
	end
	
	// Rearrange the data bits for the output
	// Input:   d3 d2 d1    d0 
	// Output:  d7 d6 d5 p4 d3 p2 p1
	assign o_hamming_code = {i_data[3:1],p4,i_data[0],p2,p1};
	
	// Create the optional parity bit
	assign o_parity = ^o_hamming_code;
	
endmodule

