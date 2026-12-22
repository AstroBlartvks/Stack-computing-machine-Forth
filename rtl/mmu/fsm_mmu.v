module fsm_mmu (
    input  wire        clk,
    input  wire        rst,

    input  wire        init,
    input  wire        load,
    input  wire        inc,
    input  wire [31:0] VA,
    input  wire        start,
    input  wire        pte_we,
    input  wire        fill,
    input  wire        flush,
    input  wire        clk_en,
    input  wire        hit,
    input  wire        valid,
    input  wire        leaf,
    input  wire [31:0] src,
    input  wire [31:0] base,
    input  wire [1:0]  op,
    input  wire        user,
    input  wire        allow,
    input  wire        sel,

    input  wire        ready,
    output wire        rd,
    output wire        wr,

    input  wire        req,
    input  wire        op_in,
    input  wire        cfg,
    input  wire        reset,
    input  wire        stall,
    output wire        fault,
    output wire [3:0]  code
);


endmodule