module mul (
    input wire clk,
    input wire rst,
    input wire start,

    input wire [31:0] a,
    input wire [31:0] b,

    output reg busy,
    output reg done,
    output reg [31:0] result
);

    reg [31:0] a_q, b_q;

    wire [63:0] product = a_q * b_q;

    always @(posedge clk) begin
        if (rst) begin
            busy <= 1'b0;
            done <= 1'b0;
            result <= 32'd0;
        end else begin
            done <= busy;

            if (busy) begin
                result <= product[31:0];
                busy <= 1'b0;
            end else if (start) begin
                a_q <= a;
                b_q <= b;
                busy <= 1'b1;
            end
        end
    end

endmodule