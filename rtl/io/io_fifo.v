module io_fifo(
    input wire clk, rst, push, pop,
    input wire [7:0] din,
    output wire [7:0] dout,
    output reg [7:0] count
);
    reg [7:0] mem [0:127];
    reg [6:0] head, tail;
    wire take = pop && count != 0;
    wire put = push && count < 128;
    assign dout = mem[head];
    always @(posedge clk) begin
        if (rst) begin
            head <= 0;
            tail <= 0;
            count <= 0;
        end else begin
            if (put) begin
                mem[tail] <= din;
                tail <= tail + 1'b1;
            end
            if (take) head <= head + 1'b1;
            if (put && !take) count <= count + 1'b1;
            if (take && !put) count <= count - 1'b1;
        end
    end
endmodule
