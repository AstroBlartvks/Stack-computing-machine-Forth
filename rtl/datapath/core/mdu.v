module mdu (
    input wire clk,
    input wire rst,
    input wire start,

    input wire [3:0] alu_op,

    input wire [31:0] a,
    input wire [31:0] b,

    output wire busy,
    output wire done,

    output wire [31:0] result
);

    localparam MUL = 4'hD;
    localparam DIV = 4'hE;
    localparam MOD = 4'hF;

    reg [3:0] op;

    wire mul_busy;
    wire div_busy;

    wire mul_done;
    wire div_done;

    wire start_mul;
    wire start_div;

    wire [31:0] product;
    wire [31:0] quotient;
    wire [31:0] remainder;

    assign busy = mul_busy | div_busy;
    assign done = mul_done | div_done;

    assign start_mul = start && !busy &&
                       (alu_op == MUL);

    assign start_div = start && !busy &&
                       ((alu_op == DIV) || (alu_op == MOD));

    always @(posedge clk) begin
        if (rst)
            op <= MUL;
        else if (start_mul || start_div)
            op <= alu_op;
    end

    mul u_mul (
        .clk(clk),
        .rst(rst),
        .start(start_mul),

        .a(a),
        .b(b),

        .busy(mul_busy),
        .done(mul_done),

        .result(product)
    );

    divider u_divider (
        .clk(clk),
        .rst(rst),
        .start(start_div),

        .a(a),
        .b(b),

        .busy(div_busy),
        .done(div_done),

        .quotient(quotient),
        .remainder(remainder)
    );

    assign result = (op == MUL) ? product :
                    (op == DIV) ? quotient :
                                  remainder;

endmodule
