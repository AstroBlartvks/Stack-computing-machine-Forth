module divider (
    input wire clk,
    input wire rst,
    input wire start,

    input wire [31:0] a,
    input wire [31:0] b,

    output reg busy,
    output reg done,

    output reg [31:0] quotient,
    output reg [31:0] remainder
);

    reg [31:0] q;
    reg [31:0] r;
    reg [31:0] divisor;

    reg [4:0] counter;

    reg neg_q;
    reg neg_r;

    wire [32:0] trial;
    wire take;

    wire [31:0] q_next;
    wire [31:0] r_next;

    assign trial = {r, q[31]};

    assign take = trial >= {1'b0, divisor};

    assign r_next = take ? trial[31:0] - divisor : trial[31:0];

    assign q_next = {q[30:0], take};

    always @(posedge clk) begin
        if (rst) begin
            busy <= 1'b0;
            done <= 1'b0;

            quotient <= 32'd0;
            remainder <= 32'd0;

            q <= 32'd0;
            r <= 32'd0;
            divisor <= 32'd0;

            counter <= 5'd0;

            neg_q <= 1'b0;
            neg_r <= 1'b0;
        end else begin
            done <= 1'b0;

            if (start && !busy) begin
                if (b == 32'd0) begin
                    quotient <= 32'hFFFFFFFF;
                    remainder <= a;

                    busy <= 1'b0;
                    done <= 1'b1;
                end
                else begin
                    q <= a[31] ? -a : a;
                    divisor <= b[31] ? -b : b;

                    neg_q <= a[31] ^ b[31];
                    neg_r <= a[31];

                    r <= 32'd0;
                    counter <= 5'd0;

                    busy <= 1'b1;
                end
            end             else if (busy) begin
                q <= q_next;
                r <= r_next;

                if (counter == 5'd31) begin
                    quotient <= neg_q ? -q_next : q_next;
                    remainder <= neg_r ? -r_next : r_next;

                    busy <= 1'b0;
                    done <= 1'b1;
                end
                else begin
                    counter <= counter + 1'b1;
                end
            end
        end
    end

endmodule
