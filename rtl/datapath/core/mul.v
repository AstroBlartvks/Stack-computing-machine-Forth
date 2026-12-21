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

    reg [31:0] multiplicand;
    reg [31:0] multiplier;
    reg [31:0] accumulator;

    reg [4:0] counter;
    wire [31:0] acc_next;

    assign acc_next = multiplier[0] ? accumulator + multiplicand : accumulator;

    always @(posedge clk) begin
        if (rst) begin
            busy <= 1'b0;
            done <= 1'b0;
            result <= 32'd0;

            multiplicand <= 32'd0;
            multiplier <= 32'd0;
            accumulator <= 32'd0;
            counter <= 5'd0;
        end else begin
            done <= 1'b0;

            if (start && !busy) begin
                multiplicand <= a;
                multiplier <= b;
                accumulator <= 32'd0;
                counter <= 5'd0;
                busy <= 1'b1;
            end else if (busy) begin
                accumulator <= acc_next;

                multiplicand <= multiplicand << 1;
                multiplier <= multiplier >> 1;
                if (counter == 5'd31)
                begin
                    result <= acc_next;
                    busy <= 1'b0;
                    done <= 1'b1;
                end else begin
                    counter <= counter + 1'b1;
                end
            end
        end
    end

endmodule