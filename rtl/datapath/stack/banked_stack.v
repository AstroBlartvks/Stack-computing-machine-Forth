`default_nettype none

module banked_stack #(parameter CACHE = 0) (
    input wire clk,
    input wire rst,

    // Активный контекст
    input wire [1:0] bank,

    input wire wt, wn, set_t, set_n, set_l, set_e,
    input wire [31:0] next_t, next_n,
    input wire [3:0] op,
    input wire [23:0] imm,
    output wire [31:0] top, second, saved_t, saved_n,
    output wire [8:0] saved_l, lsp,
    output wire [7:0] saved_e, esp,
    output wire fault,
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

    output wire [31:0] svc_q,
    output wire [8:0] saved_depth
);

    (* ram_style = "block", no_rw_check *) reg [31:0] mem [0:1023];

    reg [8:0] sp [0:3];

    reg [31:0] ram_a, ram_b, small_a, small_b;
    reg [31:0] padding [0:7];
    reg use_a, use_b;
    wire [31:0] q = use_a ? small_a : ram_a;
    assign svc_q = use_b ? small_b : ram_b;
    reg [1:0] owner;
    reg valid;

    integer i;

    assign depth = sp[bank];
    assign saved_depth = sp[slot];

    reg [31:0] t [0:3], n [0:3];
    reg [8:0] lp [0:3];
    reg [7:0] ep [0:3];
    reg refill, loaded;
    reg [1:0] last;

    assign saved_l = lp[slot];
    assign saved_e = ep[slot];
    assign lsp = lp[bank];
    assign esp = ep[bank];

    reg [9:0] byte_addr;
    reg partial_load, half_q, pending, cached;
    reg [31:0] previous;
    wire [31:0] prior = cached ? previous : svc_q;
    wire [4:0] shift = {~byte_addr[1],~byte_addr[0] & ~half_q,3'b0};
    wire [31:0] mask = half_q ? 32'hffff : 32'hff;
    wire [31:0] extracted = (prior >> shift) & mask;

    function [31:0] current_t(input [1:0] b);
        current_t = last == b && partial_load ? extracted :
                    last == b && loaded ? svc_q :
                    last == b && refill && CACHE == 1 ? q : t[b];
    endfunction
    function [31:0] current_n(input [1:0] b);
        current_n = last == b && refill && CACHE == 2 ? q : n[b];
    endfunction
    assign top = current_t(bank);
    assign second = current_n(bank);
    assign saved_t = current_t(slot);
    assign saved_n = current_n(slot);

    wire load = op == 3 || op == 5;
    wire sample = op == 9 || op == 10;
    wire prepare = op == 13 || op == 14;
    wire finish = op == 11 || op == 12;
    wire store = op == 4 || op == 6 || finish;
    wire [31:0] merged = (prior & ~(mask << shift)) | ((top & mask) << shift);
    wire [31:0] stored = finish ? merged : top;
    wire add = push || load || op == 1 || op == 8;
    wire sub = pop || prepare || store || op == 2;
    wire [24:0] adjusted = {16'd0,lsp} + {imm[23],imm};
    wire [24:0] relative = {16'd0,lsp} + {1'b0,imm};
    wire [8:0] target = sample || prepare ? {1'b0,top[9:2]} :
                        finish ? {1'b0,byte_addr[9:2]} : op == 5 || op == 6 ? relative[8:0] : {1'b0,esp};
    wire hit_t = depth != 0 && target + 9'd1 == depth;
    wire hit_n = depth >= 2 && target + 9'd2 == depth;
    assign fault = !rst && ((add && depth >= lsp) ||
        (sub && !add && depth == 0) ||
        (op == 2 && top > 255) ||
        ((op == 5 || op == 6) && relative >= 256) ||
        (op == 7 && (adjusted > 256 || adjusted < {16'd0,depth})) ||
        ((sample || prepare) && (depth == 0 || top >= 1024 ||
            ((op == 10 || op == 14) && top[0]))) ||
        (prepare && depth < 2) ||
        (finish && (!pending || last != bank || half_q != (op == 12))) ||
        ((load || store || sample || prepare) && (svc_rd || svc_wr)));

    wire put = !rst && add && !fault;
    wire get = !rst && !add && sub && !fault;
    wire bypass = store && get && target + 9'd3 == depth;
    wire [7:0] pos = put ? depth[7:0] : depth[7:0] - 8'd1;
    // В образе ОС первые два слова предшествуют вытесненным данным.
    wire padded = CACHE == 2 && pos < 2;
    wire old_slot = CACHE == 2 && {1'b0,idx} < saved_l;
    wire service_pad = old_slot && idx < 2;
    wire [7:0] cpu_idx = CACHE == 2 ? pos - 8'd2 : pos;
    wire [7:0] svc_idx = old_slot ? idx - 8'd2 : idx;
    wire [9:0] addr_a = {bank,cpu_idx};
    wire [9:0] addr_b = svc_rd || svc_wr ? {slot,svc_idx} : {bank,target[7:0]};
    wire read_b = ((load && put) || ((sample || prepare) && !fault)) && !hit_t && !hit_n;
    wire write_b = store && get && !hit_n && !bypass;
    wire [31:0] data_b = svc_wr ? wdata : stored;

    // CPU
    always @(posedge clk) begin
        if (put && !padded)
            mem[addr_a] <= din;
        else if (get && !padded && !bypass)
            ram_a <= mem[addr_a];
    end

    // OS / DMA
    always @(posedge clk) begin
        if (((svc_wr && !service_pad) || write_b) && !rst)
            mem[addr_b] <= data_b;
        else if ((svc_rd && !service_pad) || read_b)
            ram_b <= mem[addr_b];
    end

    always @(posedge clk) begin
        if (put && padded)
            padding[{bank,pos[0]}] <= din;
        if (svc_wr && service_pad && !rst)
            padding[{slot,idx[0]}] <= wdata;
        if (get) begin
            use_a <= padded;
            small_a <= padding[{bank,pos[0]}];
        end
        if (svc_rd || read_b) begin
            use_b <= svc_rd && service_pad;
            small_b <= padding[{slot,idx[0]}];
        end
    end

    always @(posedge clk) begin
        if (rst) begin
            for (i=0; i<4; i=i+1) begin
                sp[i] <= 0;
                lp[i] <= 256;
                ep[i] <= 0;
                t[i] <= 0;
                n[i] <= 0;
            end
            valid <= 0;
            owner <= 0;
            last <= 0;
            refill <= 0;
            loaded <= 0;
            partial_load <= 0;
            pending <= 0;
            half_q <= 0;
            byte_addr <= 0;
            cached <= 0;
            previous <= 0;
        end else begin
            if (loaded || partial_load || (refill && CACHE == 1)) t[last] <= current_t(last);
            if (refill && CACHE == 2) n[last] <= q;
            last <= bank;
            refill <= get && !bypass;
            loaded <= load && read_b;
            partial_load <= sample && !fault;
            pending <= prepare && !fault;
            if ((sample || prepare) && !fault) begin
                byte_addr <= top[9:0];
                half_q <= op == 10 || op == 14;
                previous <= hit_t ? top : second;
                cached <= hit_t || hit_n;
            end
            if (set_sp && wdata <= {23'd0,saved_l}) sp[slot] <= wdata[8:0];
            if (set_l && wdata <= 256 && wdata >= {23'd0,saved_depth}) lp[slot] <= wdata[8:0];
            if (set_e && wdata < 256) ep[slot] <= wdata[7:0];
            if (set_t) t[slot] <= wdata;
            if (set_n) n[slot] <= wdata;
            if (!fault) begin
                if (wt) t[bank] <= next_t;
                if (wn) n[bank] <= next_n;
                if (op == 7) lp[bank] <= adjusted[8:0];
                if (op == 2) ep[bank] <= top[7:0];
                if (op == 1) t[bank] <= {24'd0,esp};
                if (op == 8) t[bank] <= {23'd0,lsp};
                if (load) t[bank] <= hit_t ? top : second;
                if (op != 0 && put) n[bank] <= top;
                if (get && CACHE == 2 && !wt) t[bank] <= store && hit_n ? stored : second;
                if (bypass) n[bank] <= stored;
            end
            if (put) sp[bank] <= depth + 9'd1;
            if (get) begin
                sp[bank] <= depth - 9'd1;
                owner <= bank;
            end
            if (sub && !add) valid <= get;
            else if (owner != bank) valid <= 0;
        end
    end

    assign dout = valid && owner == bank ? q : 0;
endmodule

`default_nettype wire
