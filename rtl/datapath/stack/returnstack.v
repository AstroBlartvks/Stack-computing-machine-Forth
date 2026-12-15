module returnstack (
    input wire [31:0] FROM_TORS,
    input wire RStackPush,
    input wire RStackPop,
    input wire clk,
    input wire rst,
    output reg [31:0] TO_TORS
);
    reg [8:0] RSP;
    reg [31:0] stack [0:255];

    wire empty;
    wire full;
    assign empty = (RSP == 9'd0);
    assign full  = (RSP == 9'd256);

     always @(posedge clk) begin
        if (rst) begin
            RSP <= 9'd0;
            TO_TORS <= 32'd0;
        end else if (RStackPush) begin
            if (!full) begin
                stack[RSP[7:0]] <= FROM_TORS;
                RSP <= RSP + 9'd1;
            end 
        end else if (RStackPop) begin
            if (!empty) begin
                TO_TORS <= stack[RSP[7:0] - 8'd1];
                RSP <= RSP - 9'd1;
            end
        end
    end


endmodule