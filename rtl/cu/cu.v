module cu (
    input wire clk,
    input wire rst,
    input wire stall,
    input wire [7:0] opcode,

    output wire DStackPush,
    output wire DStackPop,
    output wire RStackPush,
    output wire RStackPop,

    output wire [3:0] alu_op,
    output wire [1:0] NosSel,
    output wire [1:0] TosSel,
    output wire MarSel,
    output wire [1:0] MdrSel,
    output wire [2:0] PcSel,
    output wire [1:0] TorsSel,

    output wire latchNOS,
    output wire latchTOS,
    output wire latchIR,
    output wire latchMAR,
    output wire latchMDR,
    output wire latchPC,
    output wire latchTORS,

    output wire [1:0] mem_request_wr_rd
    output wire [1:0] stall_sel,
    output wire Halt
);
    reg [63:0] MPROGRAM [0:511];
    wire [63:0] microinstruction;
    reg [8:0] mpc;
    wire [8:0] next_to_mpc;

    wire [1:0] mpc_sel;
    wire latchMpc;

    assign microinstruction = MPROGRAM[mpc];

    assign latchPC = microinstruction[0];
    assign latchIR = microinstruction[1];
    assign latchMAR = microinstruction[2];
    assign latchMDR = microinstruction[3];
    assign latchTOS = microinstruction[4];
    assign latchNOS = microinstruction[5];
    assign DStackPush = microinstruction[6];
    assign DStackPop = microinstruction[7];
    assign RStackPush = microinstruction[8];
    assign RStackPop = microinstruction[9];
    assign alu_op = microinstruction[13:10];
    assign mem_request_wr_rd = microinstruction[15:14];

    assign mpc_sel = microinstruction[17:16];
    assign latchMpc = microinstruction[18];
    assign stall_sel = microinstruction[20:19];

    assign NosSel = microinstruction[22:21];
    assign TosSel = microinstruction[24:23];
    assign MarSel = microinstruction[25];
    assign MdrSel = microinstruction[27:26];
    assign PcSel = microinstruction[30:28];
    assign TorsSel = microinstruction[32:31];
    assign Halt = microinstruction[33];
    assign latchTORS = microinstruction[34];

    localparam LATCH_PC   = 64'd1 << 0;
    localparam LATCH_IR   = 64'd1 << 1;
    localparam LATCH_MAR  = 64'd1 << 2;
    localparam LATCH_MDR  = 64'd1 << 3;
    localparam LATCH_TOS  = 64'd1 << 4;
    localparam LATCH_NOS  = 64'd1 << 5;
    localparam LATCH_TORS = 64'd1 << 34;

    localparam DS_PUSH = 64'd1 << 6;
    localparam DS_POP  = 64'd1 << 7;

    localparam RS_PUSH = 64'd1 << 8;
    localparam RS_POP  = 64'd1 << 9;

    localparam ALU_ADD    = 64'd0  << 10;
    localparam ALU_SUB    = 64'd1  << 10;
    localparam ALU_AND    = 64'd2  << 10;
    localparam ALU_OR     = 64'd3  << 10;
    localparam ALU_XOR    = 64'd4  << 10;
    localparam ALU_SHL    = 64'd5  << 10;
    localparam ALU_SHR    = 64'd6  << 10;
    localparam ALU_LT     = 64'd7  << 10;
    localparam ALU_GT     = 64'd8  << 10;
    localparam ALU_EQ     = 64'd9  << 10;
    localparam ALU_NE     = 64'd10 << 10;
    localparam ALU_INVERT = 64'd11 << 10;
    localparam ALU_SAR    = 64'd12 << 10;

    localparam MEM_READ  = 64'd1 << 14;
    localparam MEM_WRITE = 64'd1 << 15;

    localparam LATCH_MPC = 64'd1 << 18;

    localparam FETCH    = (64'd0 << 16) | LATCH_MPC;
    localparam NEXT     = (64'd1 << 16) | LATCH_MPC;
    localparam DISPATCH = (64'd2 << 16) | LATCH_MPC;

    localparam WAIT_NONE = 64'd0 << 19;
    localparam WAIT_MEM  = 64'd1 << 19;
    localparam WAIT_ALU  = 64'd2 << 19;

    localparam NOS_TOS   = 64'd0 << 21;
    localparam NOS_MDR   = 64'd1 << 21;
    localparam NOS_DS    = 64'd2 << 21;
    localparam NOS_ZERO  = 64'd3 << 21;

    localparam TOS_ALU   = 64'd0 << 23;
    localparam TOS_MDR   = 64'd1 << 23;
    localparam TOS_NOS   = 64'd2 << 23;
    localparam TOS_TORS  = 64'd3 << 23;

    localparam MAR_TOS = 64'd0 << 25;
    localparam MAR_PC  = 64'd1 << 25;

    localparam MDR_MEM     = 64'd0 << 26;
    localparam MDR_NOS     = 64'd1 << 26;
    localparam MDR_TOS     = 64'd2 << 26;
    localparam MDR_OPERAND = 64'd3 << 26;

    localparam PC_INC     = 64'd0 << 28;
    localparam PC_TOS     = 64'd1 << 28;
    localparam PC_TORS    = 64'd2 << 28;
    localparam PC_OPERAND = 64'd3 << 28;
    localparam PC_JZ      = 64'd4 << 28;
    localparam PC_HOLD    = 64'd5 << 28;
    localparam PC_HOLD_2  = 64'd6 << 28;
    localparam PC_ZERO    = 64'd7 << 28;

    localparam TORS_TOS    = 64'd0 << 31;
    localparam TORS_PC_INC = 64'd1 << 31;
    localparam TORS_RS     = 64'd2 << 31;
    localparam TORS_ZERO   = 64'd3 << 31;

    localparam HALT = 64'd1 << 33;

    lut u_lut(
        .opcode(opcode),
        .MPC_OF_OPCODE(next_to_mpc)
    );

    always @(posedge clk) begin
        if (rst)
            mpc <= 9'd0;
        else if (!stall)
            mpc <= next_to_mpc;
    end

endmodule