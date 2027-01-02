`ifdef SDRAM_SIM
// Simulation only. Hold req until done. One outstanding request.
module sdram_model #(parameter integer LATENCY = 5, parameter MASKED = 0) (
    input wire clk, rst, req, we,
    input wire [20:0] addr,
    input wire [31:0] wdata,
    output wire done,
    output reg [31:0] rdata,
    input wire [3:0] byte_en
);
    reg [31:0] memory [0:2097151];
    reg [20:0] address_q;
    reg [31:0] data_q;
    reg write_q;
    reg [3:0] lanes;
    integer left;

    assign done = !rst && left == 1;
    always @(posedge clk) begin
        if (rst) begin
            left <= 0;
            rdata <= 0;
        end else if (left == 0) begin
            if (req) begin
                address_q <= addr;
                lanes <= byte_en;
                data_q <= wdata;
                write_q <= we;
                left <= LATENCY;
            end
        end else if (left > 1) begin
            left <= left - 1;
        end else if (req) begin
            if (write_q) begin
                for (integer b = 0; b < 4; b = b + 1)
                    if (MASKED == 0 || lanes[b])
                        memory[address_q][b*8 +: 8] <= data_q[b*8 +: 8];
            end
            else
                rdata <= memory[address_q];
            left <= 0;
        end
    end
endmodule
`endif

