`default_nettype none

module tlb (
    input wire [23:0] VPN,
    input wire [29:0] PTE, // {PPN, U, X, W, R}
    input wire WE, R, clk,
    output reg [29:0] Q,
    output reg hit
);
    reg [23:0] tag [0:7];
    reg [29:0] data [0:7];
    reg [7:0] valid;
    reg [2:0] victim;
    reg [2:0] index;
    integer j;
    always @* begin
        hit = 1'b0;
        Q = 30'd0;
        index = victim;
        for (j = 0; j < 8; j = j + 1)
            if (valid[j] && tag[j] == VPN) begin
                hit = 1'b1;
                Q = data[j];
                index = j[2:0];
            end
    end

    always @(posedge clk) begin
        if (R) begin
            valid <= 8'd0;
            victim <= 3'd0;
        end else if (WE) begin
            valid[index] <= 1'b1;
            tag[index] <= VPN;
            data[index] <= PTE;
            if (!hit)
                victim <= victim + 3'd1;
        end
    end
endmodule
`default_nettype wire
