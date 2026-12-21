module datastack (
    input wire [31:0] FROM_NOS,
    input wire DStackPush,
    input wire DStackPop,
    input wire clk,
    input wire rst,
    output wire [31:0] TO_NOS
);
    reg [8:0] DSP;
    reg [31:0] stack [0:255];

    wire empty;
    wire full;
    assign empty = (DSP == 9'd0);
    assign full  = (DSP == 9'd256);

    reg [31:0] pop_data;
    reg pop_valid;

    wire push = !rst && DStackPush && !full;
    wire pop = !rst && !DStackPush && DStackPop && !empty;

    wire [7:0] addr = push ? DSP[7:0] :
                            (DSP[7:0] - 8'd1);


    always @(posedge clk) begin
        if (push)
            stack[addr] <= FROM_NOS;
        else if (pop)
            pop_data <= stack[addr];
    end

    always @(posedge clk) begin
        if (rst) begin
            DSP <= 9'd0;
            pop_valid <= 1'b0;
        end else if (push) begin
            DSP <= DSP + 9'd1;
        end else if (pop) begin
            DSP <= DSP - 9'd1;
            pop_valid <= 1'b1;
        end
    end

    assign TO_NOS = pop_valid ? pop_data : 32'd0;

endmodule