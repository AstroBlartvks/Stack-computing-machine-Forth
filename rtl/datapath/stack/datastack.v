module datastack (
    input wire [31:0] FROM_NOS,
    input wire DStackPush,
    input wire DStackPop,
    input wire clk,
    input wire rst,
    output reg [31:0] TO_NOS
);
    reg [8:0] DSP;
    reg [31:0] stack [0:255];

    wire empty;
    wire full;
    assign empty = (DSP == 9'd0);
    assign full  = (DSP == 9'd256);

     always @(posedge clk) begin
        if (rst) begin
            DSP <= 9'd0;
            TO_NOS <= 32'd0;
        end else if (DStackPush) begin
            if (!full) begin
                stack[DSP[7:0]] <= FROM_NOS;
                DSP <= DSP + 9'd1;
            end 
        end else if (DStackPop) begin
            if (!empty) begin
                TO_NOS <= stack[DSP[7:0] - 8'd1];
                DSP <= DSP - 9'd1;
            end
        end
    end


endmodule