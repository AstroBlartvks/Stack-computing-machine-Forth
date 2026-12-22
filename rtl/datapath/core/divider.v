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

    reg [3:0] counter;

    reg neg_q;
    reg neg_r;

    // Первый бит
    wire [32:0] trial_1 = {r, q[31]};

    wire take_1 = trial_1 >= {1'b0, divisor};

    wire [31:0] r_mid = take_1 ?
        trial_1[31:0] - divisor :
        trial_1[31:0];

    // Второй бит
    wire [32:0] trial_2 = {r_mid, q[30]};

    wire take_2 = trial_2 >= {1'b0, divisor};

    wire [31:0] r_next = take_2 ?
        trial_2[31:0] - divisor :
        trial_2[31:0];

    wire [31:0] q_next = {q[29:0], take_1, take_2};

    always @(posedge clk) begin
        if (rst) begin
            busy <= 1'b0;
            done <= 1'b0;

            quotient <= 32'd0;
            remainder <= 32'd0;

            q <= 32'd0;
            r <= 32'd0;
            divisor <= 32'd0;

            counter <= 4'd0;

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
                    counter <= 4'd0;

                    busy <= 1'b1;
                end
            end else if (busy) begin
                q <= q_next;
                r <= r_next;

                if (counter == 4'd15) begin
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