module returnstack (
    input wire [31:0] FROM_TORS,
    input wire RStackPush,
    input wire RStackPop,
    input wire clk,
    input wire rst,

    output wire [31:0] TO_TORS
);

    reg [8:0] RSP;
    reg [31:0] stack [0:255];

    wire empty;
    wire full;

    assign empty = (RSP == 9'd0);
    assign full = (RSP == 9'd256);

    reg [31:0] pop_data;
    reg pop_valid;

    wire push = !rst && RStackPush && !full;
    wire pop = !rst && !RStackPush && RStackPop && !empty;

    wire [7:0] addr = push ? RSP[7:0] :
                             (RSP[7:0] - 8'd1);

    always @(posedge clk) begin
        if (push)
            stack[addr] <= FROM_TORS;
        else if (pop)
            pop_data <= stack[addr];
    end

    always @(posedge clk) begin
        if (rst) begin
            RSP <= 9'd0;
            pop_valid <= 1'b0;
        end else if (push) begin
            RSP <= RSP + 9'd1;
        end else if (pop) begin
            RSP <= RSP - 9'd1;
            pop_valid <= 1'b1;
        end
    end

    assign TO_TORS = pop_valid ? pop_data : 32'd0;

endmodule