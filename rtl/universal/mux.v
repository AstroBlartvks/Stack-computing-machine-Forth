module mux2 #(
    parameter WIDTH = 32
)
(
    input wire [WIDTH-1:0] A,
    input wire [WIDTH-1:0] B,
    input wire SEL,
    output reg [WIDTH-1:0] Y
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