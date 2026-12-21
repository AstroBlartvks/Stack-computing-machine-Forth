module alu (
    input wire [31:0] a,
    input wire [31:0] b,
    input wire [3:0] alu_op,

    output reg [31:0] result,
    output reg carry_out
);

    always @(*) begin
        result = 32'd0;
        carry_out = 1'b0;

        case (alu_op)
            4'b0000: {carry_out, result} = {1'b0, a} + {1'b0, b};
            4'b0001: {carry_out, result} = {1'b0, a} - {1'b0, b};

            4'b0010: result = a & b;
            4'b0011: result = a | b;
            4'b0100: result = a ^ b;
            4'b1011: result = ~b;

            4'b0101: result = a << b[4:0];
            4'b0110: result = a >> b[4:0];
            4'b1100: result = $signed(a) >>> b[4:0];

            4'b0111: result = ($signed(a) < $signed(b)) ? 32'hFFFFFFFF : 32'd0;
            4'b1000: result = ($signed(a) > $signed(b)) ? 32'hFFFFFFFF : 32'd0;
            4'b1001: result = (a == b) ? 32'hFFFFFFFF : 32'd0;
            4'b1010: result = (a != b) ? 32'hFFFFFFFF : 32'd0;          

            default: result = 32'd0;
        endcase
    end

endmodule