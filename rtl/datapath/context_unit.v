`default_nettype none

module context_unit (
    input wire clk,
    input wire rst,

    input wire machine,
    input wire freeze,

    input wire [1:0] bank,

    input wire [3:0] stack_op,
    input wire [23:0] imm,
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
    reg [31:0] h [0:3][5:10];

    wire [31:0] st, sn, str_top;
    wire [8:0] sl;
    wire [7:0] se;
    wire df, rf;

    integer i;
    integer j;

    reg [11:0] cursor;

    wire [1:0] slot;
    wire [9:0] off;

    assign slot = cursor[11:10];
    assign off  = cursor[9:0];

    wire [8:0] sd;
    wire ds;
    wire rs;
    wire hdr;

    assign ds  = off >= 16 && off < 272;
    assign rs  = off >= 272 && off < 528;
    assign hdr = off <= 12;

    wire [7:0] idx;

    assign idx = off[7:0] - 8'd16;

    wire allowed;
    wire busy_slot;
    wire bad_sp;
    wire access_ok;

    assign allowed = machine || freeze;
    assign busy_slot = slot == bank && !freeze;
    assign bad_sp = wr && ((off == 3 && wdata > {23'd0,sl}) ||
        (off == 4 && wdata > 256) || (off == 12 && wdata > 255) ||
        (off == 11 && (wdata > 256 || wdata < {23'd0,sd})));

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


    wire [8:0] sr;

    banked_stack #(.CACHE(2)) data_stack (
        .op(run ? stack_op : 4'd0), .imm(imm), .fault(df),
        .wt(run && we_tos), .wn(run && we_nos),
        .next_t(tos_next), .next_n(nos_next),
        .top(tos), .second(nos), .saved_t(st), .saved_n(sn),
        .saved_l(sl), .saved_e(se), .lsp(), .esp(),
        .set_t(write_data && off == 0), .set_n(write_data && off == 1),
        .set_l(write_data && off == 11), .set_e(write_data && off == 12),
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

    banked_stack #(.CACHE(1)) return_stack (
        .op(4'd0), .imm(24'd0), .fault(rf),
        .wt(run && we_tors), .wn(1'b0),
        .next_t(tors_next), .next_n(32'd0),
        .top(tors), .second(), .saved_t(str_top), .saved_n(),
        .saved_l(), .saved_e(), .lsp(), .esp(),
        .set_t(write_data && off == 2), .set_n(1'b0),
        .set_l(1'b0), .set_e(1'b0),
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
                for (j = 5; j <= 10; j = j + 1)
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

            // rg -> mmio
            if (write_data && hdr &&
                off >= 5 && off <= 10)
                h[slot][off[3:0]] <= wdata;

            if (allowed && wr && !rd &&
                addr == 10 && wdata[0])
                error <= 1'b0;

            if (df || rf) error <= 1'b1;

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

                        if (off == 0) local_q <= st;
                        else if (off == 1) local_q <= sn;
                        else if (off == 2) local_q <= str_top;
                        else if (off == 11) local_q <= {23'd0,sl};
                        else if (off == 12) local_q <= {24'd0,se};
                        else if (off == 3)
                            local_q <= {23'd0, sd};

                        else if (off == 4)
                            local_q <= {23'd0, sr};

                        else if (hdr)
                            local_q <= h[slot][off[3:0]];

                        else if (ds && ({1'b0,idx} < sd || {1'b0,idx} >= sl))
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