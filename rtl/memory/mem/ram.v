module ram #(parameter MASKED = 0)
(
    input wire [31:0] addr,
    input wire [31:0] data_in,
    input wire mem_write,
    input wire mem_read,
    input wire clk,
    output reg [31:0] data_out,
    input wire [3:0] byte_en
);
    reg [31:0] memory [0:4095];
    localparam ADDR_WIDTH = 12;

    integer b;
    always @(posedge clk) begin
        if (addr < 2**ADDR_WIDTH) begin
            if (mem_write && !mem_read)  begin 
                for (b = 0; b < 4; b = b + 1)
                    if (MASKED == 0 || byte_en[b])
                        memory[addr[ADDR_WIDTH-1:0]][b*8 +: 8] <= data_in[b*8 +: 8];
            end else if (mem_read && !mem_write) begin
                data_out <= memory[addr[ADDR_WIDTH-1:0]];
            end
        end
    end
endmodule
