`ifdef SDRAM_SIM

// Временно, потом заменю на контроллер SDRAM с похожим интерфейсом

module sdram_model #(
    parameter integer LATENCY = 5
)(
    input wire clk, rst, req, we,
    input wire [20:0] addr,
    input wire [31:0] wdata,

    output wire done,
    output reg [31:0] rdata
);

    reg [31:0] memory [0:2097151];

    reg [20:0] address_q;
    reg [31:0] data_q;
    reg write_q;

    integer left;

    assign done = !rst && left == 1;

    always @(posedge clk) begin
        if (rst) begin
            left <= 0;
            rdata <= 0;

        end else if (left == 0) begin
            if (req) begin
                address_q <= addr;
                data_q <= wdata;
                write_q <= we;
                left <= LATENCY;
            end

        end else if (left > 1) begin
            left <= left - 1;

        end else if (req) begin
            if (write_q)
                memory[address_q] <= data_q;
            else
                rdata <= memory[address_q];

            left <= 0;
        end
    end

endmodule

`endif