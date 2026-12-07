
module spi_slave_mode0 (
    input  logic       clk,
    input  logic       reset,
    input  logic       spi_sclk,//serial clock supplied by spi master
    input  logic       spi_cs_n,//  active low chip select
    input  logic       spi_mosi,//Master out slave in--incoming serial data
    output logic       spi_miso,// master in slave out--outgoing serial data

    // One pulse after each complete MOSI byte
    output logic [7:0] rx_byte, //the completed eight bit recieved value
    output logic       rx_valid, // clock indication that a complete byte was recieved
    output logic       cs_start, // indicates the start of a chip select frame--means a new spi transaction has started
    //get ready a new transation is starting- cs_start

    // TX bytes are selected by a zero-based byte index in the same CS frame.
    output logic [2:0] tx_index, // tells spi slave what outgoing byte is going to be transmitted next
    input  logic [7:0] tx_byte// the eight bit value to transmit
);
    //internal registers
    logic [2:0] sclk_sync, cs_sync, mosi_sync;//register incoming spi signals in the clock domain.
    //mosi sync is needed since the spi comes from an external device not synced with the fpga
    //clock so this syncs the external device and fpga clock
    logic [7:0] rx_shift, tx_shift;// stores bits arriving from mosi
    logic [2:0] bit_count;// counts how many bits have arrived in the current byte
    logic       tx_initial_load, tx_reload;//  tx_reload requests ladoing another bytre after completing the first one
    //tx_initial_load requests  loading the first outgoing byte at the start of a frame

    // Synchronize the three incoming pins before using them in the clk domain.
    always_ff @(posedge clk) begin
        if (reset) begin
            sclk_sync <= 3'b000;
            cs_sync   <= 3'b111;
            mosi_sync <= 3'b000;
        end else begin
            sclk_sync <= {sclk_sync[1:0], spi_sclk};
            cs_sync   <= {cs_sync[1:0], spi_cs_n};
            mosi_sync <= {mosi_sync[1:0], spi_mosi};
        end
    end
//detecing spi clock edges---- edge detection
// using position[2] and[1] to avoid metastability
// when i need to design a circuit that goes from low to high 
// i must know that i need to know the current and previous values to determine a signal change
//if the signal is external then i need to synchronous first
// once i have safely synchronised examples i can compare two consectuvie values
//rising edge means previous = 0 now = 1
    wire cs_fall   =  cs_sync[2] && !cs_sync[1];
    wire sclk_rise = !sclk_sync[2] &&  sclk_sync[1];
    wire sclk_fall =  sclk_sync[2] && !sclk_sync[1];//cs_fall means

    always_ff @(posedge clk) begin
        if (reset) begin
            bit_count       <= 3'd0;
            rx_shift        <= 8'd0;
            rx_byte         <= 8'd0;
            rx_valid        <= 1'b0;
            cs_start        <= 1'b0;
            tx_shift        <= 8'd0;
            tx_index        <= 3'd0;
            tx_initial_load <= 1'b0;
            tx_reload       <= 1'b0;
        end else begin
            rx_valid <= 1'b0;
            cs_start <= 1'b0;

            if (cs_fall) begin
                // Each chip-select frame starts at a byte boundary.
                cs_start        <= 1'b1;
                bit_count       <= 3'd0;
                rx_shift        <= 8'd0;
                tx_index        <= 3'd0;
                tx_initial_load <= 1'b1;
                tx_reload       <= 1'b0;
            end else if (cs_sync[1]) begin
                // Abort any incomplete byte when CS is inactive.
                bit_count       <= 3'd0;
                tx_initial_load <= 1'b0;
                tx_reload       <= 1'b0;
            end else begin
                // At CS assertion, index 0 becomes visible, then load byte 0.
                if (tx_initial_load) begin
                    tx_shift        <= tx_byte;
                    tx_initial_load <= 1'b0;
                end

                // Mode 0: capture MOSI on rising SCLK edge.// recieving 8 bits section
                if (sclk_rise) begin
                    rx_shift <= {rx_shift[6:0], mosi_sync[2]};
                    if (bit_count == 3'd7) begin
                        rx_byte   <= {rx_shift[6:0], mosi_sync[2]};
                        rx_valid  <= 1'b1;
                        bit_count <= 3'd0;
                        tx_index  <= tx_index + 3'd1;
                        tx_reload <= 1'b1;
                    end else begin
                        bit_count <= bit_count + 3'd1;
                    end
                end

                // Mode 0: prepare the next MISO bit at falling SCLK.
                if (sclk_fall && !tx_initial_load) begin
                    if (tx_reload) begin
                        tx_shift  <= tx_byte;   // tx_index now selects next byte
                        tx_reload <= 1'b0;
                    end else begin
                        tx_shift <= {tx_shift[6:0], 1'b0};
                    end
                end
            end
        end
    end

    // In a multiple-slave physical design MISO would normally be tri-stated
    // when not selected; this single-slave simulation drives zero instead.
    assign spi_miso = !spi_cs_n ? tx_shift[7] : 1'b0;
endmodule
