`default_nettype none

module context_unit (
    input wire clk,
    input wire rst,

    input wire machine,
    input wire freeze,

    input wire [1:0] bank,

    input wire dpush,
    input wire dpop,
    input wire rpush,
    input wire rpop,

    input wire we_tos,
    input wire we_nos,
    input wire we_tors,

    input wire [31:0] tos_next,
    input wire [31:0] nos_next,
    input wire [31:0] tors_next,

    output wire [31:0] tos,
    output wire [31:0] nos,
    output wire [31:0] tors,

    output wire [31:0] to_nos,
    output wire [31:0] to_tors,

    output wire [8:0] dsp,
    output wire [8:0] rsp,

    // ctx
    input wire capture,

    input wire [31:0] resume_pc,
    input wire [31:0] ptbr,
    input wire [31:0] status,
    input wire [31:0] cause,
    input wire [31:0] tval,
    input wire [31:0] scratch,

    // mmio
    input wire rd,
    input wire wr,

    input wire [4:0] addr,
    input wire [31:0] wdata,

    output wire [31:0] rdata,
    output reg error
);
    reg [31:0] h [0:3][0:10];

    assign tos  = h[bank][0];
    assign nos  = h[bank][1];
    assign tors = h[bank][2];

    integer i;
    integer j;

    reg [11:0] cursor;

    wire [1:0] slot;
    wire [9:0] off;

    assign slot = cursor[11:10];
    assign off  = cursor[9:0];

    wire ds;
    wire rs;
    wire hdr;

    assign ds  = off >= 16 && off < 272;
    assign rs  = off >= 272 && off < 528;
    assign hdr = off <= 10;

    wire [7:0] idx;

    assign idx = off[7:0] - 8'd16;

    wire allowed;
    wire busy_slot;
    wire bad_sp;
    wire access_ok;

    assign allowed = machine || freeze;
    assign busy_slot = slot == bank && !freeze;
    assign bad_sp = wr && (off == 3 || off == 4) && wdata > 256;

    assign access_ok =
        allowed &&
        !busy_slot &&
        !bad_sp &&
        (hdr || ds || rs) &&
        !error &&
        !rst &&
        !capture;

    wire read_data;
    wire write_data;

    assign read_data = rd && !wr && addr == 9 && access_ok;
    assign write_data = wr && !rd && addr == 9 && access_ok;

    wire run;
    assign run = !freeze && !capture;

    wire [31:0] dq;
    wire [31:0] rq;

    wire [8:0] sd;
    wire [8:0] sr;

    banked_stack data_stack (
        .clk(clk),
        .rst(rst),

        .bank(bank),

        .push(dpush && run),
        .pop(dpop && run),

        .din(nos),
        .dout(to_nos),

        .depth(dsp),

        .slot(slot),
        .idx(idx),

        .svc_rd(read_data && ds),
        .svc_wr(write_data && ds),

        .set_sp(write_data && off == 3),

        .wdata(wdata),

        .svc_q(dq),
        .saved_depth(sd)
    );

    banked_stack return_stack (
        .clk(clk),
        .rst(rst),

        .bank(bank),

        .push(rpush && run),
        .pop(rpop && run),

        .din(tors),
        .dout(to_tors),

        .depth(rsp),

        .slot(slot),
        .idx(idx),

        .svc_rd(read_data && rs),
        .svc_wr(write_data && rs),

        .set_sp(write_data && off == 4),

        .wdata(wdata),

        .svc_q(rq),
        .saved_depth(sr)
    );

    reg [1:0] source;
    reg [31:0] local_q;

    assign rdata =
        source == 1 ? dq :
        source == 2 ? rq :
        local_q;

    always @(posedge clk) begin
        if (rst) begin

            for (i = 0; i < 4; i = i + 1)
                for (j = 0; j <= 10; j = j + 1)
                    h[i][j] <= 32'd0;

            cursor <= 12'd0;
            error <= 1'b0;

            local_q <= 32'd0;
            source <= 2'd0;

        end else begin

            // Exception || IRQ
            if (capture && !freeze) begin
                h[bank][5]  <= resume_pc;
                h[bank][6]  <= ptbr;
                h[bank][7]  <= status;
                h[bank][8]  <= cause;
                h[bank][9]  <= tval;
                h[bank][10] <= scratch;
            end

            if (run) begin
                if (we_tos)
                    h[bank][0] <= tos_next;

                if (we_nos)
                    h[bank][1] <= nos_next;

                if (we_tors)
                    h[bank][2] <= tors_next;
            end

            // rg -> mmio
            if (write_data && hdr &&
                off != 3 && off != 4)
                h[slot][off[3:0]] <= wdata;

            if (allowed && wr && !rd &&
                addr == 10 && wdata[0])
                error <= 1'b0;

            if (allowed && (rd || wr) &&
                addr == 9 &&
                (!access_ok || (rd && wr)))
                error <= 1'b1;

            if (allowed && wr && !rd && addr == 8) begin
                if (wdata > 4095)
                    error <= 1'b1;
                else
                    cursor <= wdata[11:0];

            end else if (read_data || write_data) begin
                cursor[9:0] <= off + 10'd1;
            end

            if (rd) begin
                local_q <= 32'd0;
                source <= 2'd0;

                if (allowed && !wr) begin

                    if (addr == 8)
                        local_q <= {20'd0, cursor};

                    if (addr == 10)
                        local_q <= {31'd0, error};

                    if (read_data) begin

                        if (off == 3)
                            local_q <= {23'd0, sd};

                        else if (off == 4)
                            local_q <= {23'd0, sr};

                        else if (hdr)
                            local_q <= h[slot][off[3:0]];

                        else if (ds && {1'b0, idx} < sd)
                            source <= 2'd1;

                        else if (rs && {1'b0, idx} < sr)
                            source <= 2'd2;
                    end
                end
            end
        end
    end

endmodule

`default_nettype wire