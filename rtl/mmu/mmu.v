`default_nettype none

module mmu #(
`ifdef SDRAM_SIM
    parameter [31:0] RAM_END = 32'h201000,
`else
    parameter [31:0] RAM_END = 32'h1000,
`endif
    parameter [31:0] MMIO_START = 32'hFFFF0000
) (
    input wire [31:0] MDR, MAR,
    output wire [31:0] wdata, PA,
    input wire [25:0] PTBR,
    input wire clk, rst,
    output wire [31:0] out_rdata,
    input wire [31:0] in_rdata,
    input wire req,
    input wire [1:0] op, 
    input wire en, user, page_type, inv, ready,
    output wire rd, wr, stall, fault,
    output wire [3:0] cause
);
    reg [31:0] VA, PTE;
    reg [1:0] i;
    wire [1:0] init, sel;
    wire start, pte_we, load, inc, fill, flush, hit, src, base;
    wire [29:0] cached;
    wire [29:0] entry = src ? PTE[31:2] : cached;
    wire va_ok = page_type ? (VA[31:30] == 0) : (VA[31:12] == 0);
    wire leaf = PTE[1];
    wire valid = PTE[0] && (leaf == (i == 2'd3));
    wire allow = entry[3] && ((op == 0 && entry[2]) ||
                              (op == 1 && entry[0]) ||
                              (op == 2 && entry[1]));
    wire [5:0] vpn_i = i == 0 ? VA[29:24] : i == 1 ? VA[23:18] :
                       i == 2 ? VA[17:12] : VA[11:6];
    wire [25:0] table_ppn = base ? PTE[31:6] : PTBR;
    wire [31:0] pte_addr = {table_ppn, vpn_i};
    wire [31:0] target = {entry[29:4], VA[5:0]};
    wire table_ok = {table_ppn, 6'h3f} < RAM_END;
    wire target_ok = target < RAM_END || (op != 0 && target >= MMIO_START);

    assign PA = sel == 2 ? pte_addr : sel == 1 ? target : MAR;
    assign wdata = MDR;
    assign out_rdata = in_rdata;

    tlb u_tlb (
        .VPN(VA[29:6]), .PTE(PTE[31:2]), .WE(fill), .R(flush),
        .clk(clk), .hit(hit), .Q(cached)
    );
    fsm_mmu u_fsm (
        .clk(clk), .rst(rst), .req(req), .op(op), .en(en), .user(user),
        .page_type(page_type), .inv(inv), .ready(ready),
        .va_ok(va_ok), .hit(hit), .valid(valid), .leaf(leaf), .allow(allow),
        .physical_ok(MAR < RAM_END || (op != 0 && MAR >= MMIO_START)),
        .table_ok(table_ok), .target_ok(target_ok),
        .start(start), .load(load), .init(init), .inc(inc), .pte_we(pte_we),
        .fill(fill), .flush(flush), .src(src), .base(base), .sel(sel),
        .rd(rd), .wr(wr), .stall(stall), .fault(fault), .code(cause)
    );

    always @(posedge clk) begin
        if (rst) begin
            VA <= 0;
            PTE <= 0;
            i <= 0;
        end else begin
            if (start)
                VA <= MAR;
            if (pte_we)
                PTE <= in_rdata;
            if (load)
                i <= init;
            else if (inc)
                i <= i + 2'd1;
        end
    end
endmodule
`default_nettype wire
