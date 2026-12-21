module mux2 #(
    parameter WIDTH = 32
)(
    input wire [WIDTH-1:0] A,
    input wire [WIDTH-1:0] B,
    input wire SEL,
    output wire [WIDTH-1:0] Y
);

    assign Y = SEL ? B : A;
endmodule


module mux4 #(
    parameter WIDTH = 32
)
(
    input wire [WIDTH-1:0] A,
    input wire [WIDTH-1:0] B,
    input wire [WIDTH-1:0] C,
    input wire [WIDTH-1:0] D,
    input wire [1:0] SEL,
    output reg [WIDTH-1:0] Y
);
    
    always  @(*)  begin
        case (SEL)
            2'b00: Y = A;
            2'b01: Y = B;
            2'b10: Y = C;
            2'b11: Y = D;
            default: Y = {WIDTH{1'b0}};
        endcase
    end
endmodule

module mux8 #(
    parameter WIDTH = 32
)
(
    input wire [WIDTH-1:0] A,
    input wire [WIDTH-1:0] B,
    input wire [WIDTH-1:0] C,
    input wire [WIDTH-1:0] D,
    input wire [WIDTH-1:0] E,
    input wire [WIDTH-1:0] F,
    input wire [WIDTH-1:0] G,
    input wire [WIDTH-1:0] H,
    input wire [2:0] SEL,
    output reg [WIDTH-1:0] Y
);

    always @(*) begin
        case (SEL)
            3'b000: Y = A;
            3'b001: Y = B;
            3'b010: Y = C;
            3'b011: Y = D;
            3'b100: Y = E;
            3'b101: Y = F;
            3'b110: Y = G;
            3'b111: Y = H;
            default: Y = {WIDTH{1'b0}};
        endcase
    end
endmodule