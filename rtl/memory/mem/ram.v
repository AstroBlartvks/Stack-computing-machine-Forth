module ram
(
    input wire [31:0] addr,
    input wire [31:0] data_in,
    input wire mem_write,
    input wire mem_read,
    input wire clk,
    output reg [31:0] data_out
);
    reg [31:0] memory [0:4095];
    localparam ADDR_WIDTH = 12;

    always @(posedge clk) begin
        if (addr < 2**ADDR_WIDTH) begin
            if (mem_write && !mem_read)  begin 
                memory[addr[ADDR_WIDTH-1:0]] <= data_in;
            end else if (mem_read && !mem_write) begin
                data_out <= memory[addr[ADDR_WIDTH-1:0]];
            end
        end
    end
endmodule