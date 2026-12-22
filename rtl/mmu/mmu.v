module mmu (
    input  wire [31:0] MDR,
    output wire [31:0] wdata [31:0],

    input  wire [31:0] MAR,
    output wire [31:0] PA,
    input  wire [25:0] PTBR,

    input  wire clk,
    input  wire rst,

    output wire [31:0] out_rdata,
    input  wire [31:0] in_rdata,

    input  wire req,
    input  wire [1:0] op,
    input  wire en,
    input  wire user,
    input  wire type,
    input  wire inv,

    input  wire ready,
    output wire rd,
    output wire wr,

    output wire stall,
    output wire fault,
    output wire [3:0] cause
);

    reg [31:0] VA;
    wire start;

    reg [31:0] PTE;
    wire pte_we;

    reg [1:0] i;
    wire init;
    wire load;
    wire inc;

    wire [31:0] to_mx_ppn;



    fsm_mmu u_fsm (
        .clk        (clk),
        .rst        (rst),
        .init       (init),
        .load       (load),
        .inc        (inc),
        .VA         (VA),
        .start      (start),
        .pte_we     (pte_we),
        .fill       (fill),
        .flush      (flush),
        .clk_en     (clk_en),
        .hit        (hit),
        .valid      (valid),
        .leaf       (leaf),
        .src        (src),
        .base       (base),
        .op         (op),
        .user       (user),
        .allow      (allow),
        .sel        (sel),
        .req        (req),
        .op_in      (op_in),
        .cfg        (cfg),
        .reset      (reset),
        .stall      (stall),
        .fault      (fault),
        .code       (code),
        .rd         (rd),
        .wr         (wr),
        .ready      (ready)
    );

    tlb u_tlb (
        .VPN(VA[29:6]),
        .PTE(PTE[31:2]),
        .WE(fill),
        .R(flush),
        .clk(clk)
        
        .hit(hit),
        .Q(to_mx_ppn)
    )

    always @(posedge clk) begin
        if (start)
            VA <= MDR;
        
        if (pte_we)
            PTE <= in_rdata;

        if (init)
            i <= 2'b0;
        else if (load & type)
            i <= 2'b0;
        else if (load & !type)
            i <= 2'b3;
        else if (inc)
            i <= i + 1;
    end

endmodule