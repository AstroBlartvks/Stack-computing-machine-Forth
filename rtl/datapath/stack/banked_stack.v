`default_nettype none

module banked_stack (
    input wire clk,
    input wire rst,

    // Активный контекст
    input wire [1:0] bank,

    input wire push,
    input wire pop,

    input wire [31:0] din,
    output wire [31:0] dout,

    output wire [8:0] depth,

    // Служебный порт
    input wire [1:0] slot,
    input wire [7:0] idx,

    input wire svc_rd,
    input wire svc_wr,
    input wire set_sp,

    input wire [31:0] wdata,

    output reg [31:0] svc_q,
    output wire [8:0] saved_depth
);

    reg [31:0] mem [0:1023];

    reg [8:0] sp [0:3];

    reg [31:0] q;
    reg [1:0] owner;
    reg valid;

    integer i;

    assign depth = sp[bank];
    assign saved_depth = sp[slot];

    wire full;
    wire empty;

    assign full = depth == 9'd256;
    assign empty = depth == 9'd0;

    wire put;
    wire get;

    assign put = !rst && push && !full;
    assign get = !rst && !push && pop && !empty;

    wire [7:0] pos;

    assign pos = put
        ? depth[7:0]
        : depth[7:0] - 8'd1;

    wire [9:0] addr_a;
    wire [9:0] addr_b;

    assign addr_a = {bank, pos};
    assign addr_b = {slot, idx};

    // CPU
    always @(posedge clk) begin
        if (put)
            mem[addr_a] <= din;
        else if (get)
            q <= mem[addr_a];
    end

    // OS / DMA
    always @(posedge clk) begin
        if (svc_wr && !rst)
            mem[addr_b] <= wdata;
        else if (svc_rd)
            svc_q <= mem[addr_b];
    end

    // Управление указателями
    always @(posedge clk) begin
        if (rst) begin
            for (i = 0; i < 4; i = i + 1)
                sp[i] <= 9'd0;

            valid <= 1'b0;
            owner <= 2'd0;

        end else begin

            if (set_sp)
                sp[slot] <= wdata[8:0];

            if (put)
                sp[bank] <= depth + 9'd1;

            if (get) begin
                sp[bank] <= depth - 9'd1;
                owner <= bank;
            end

            if (pop && !push)
                valid <= get;
            else if (owner != bank)
                valid <= 1'b0;
        end
    end

    assign dout = valid && owner == bank
        ? q
        : 32'd0;

endmodule

`default_nettype wire