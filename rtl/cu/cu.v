module cu (
    input wire clk,
    input wire rst,
    input wire stall,
    input wire page_fault,
    input wire [3:0] fault_cause,
    output wire latchPTBR,
    output wire raw_req,
    output wire [1:0] mem_op,
    input wire [7:0] opcode,

    output wire DStackPush,
    output wire DStackPop,
    output wire RStackPush,
    output wire RStackPop,

    output wire [3:0] alu_op,
    output wire [1:0] NosSel,
    output wire [2:0] TosSel,
    output wire [1:0] MarSel,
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
    
    output wire mdu_start,
    output wire [1:0] mem_request_rd_wr,
    output wire [1:0] stall_sel,
    output wire Halt,

    output wire out_MODE,
    output wire [31:0] out_MSTATUS,

    output wire latchMEPC,
    output wire latchMTVEC,
    output wire latchMSCRATCH,
    output wire latchMCAUSE,
    output wire MepcSel,
    output wire [3:0] CauseSel,
    input wire [23:0] csr_operand,

    input wire [31:0] csr_wdata,
    input wire timer_irq, dma_irq
);
    reg [63:0] MPROGRAM [0:511];

    wire csr_write;

    reg MODE;
    reg [31:0] MSTATUS;
    wire [1:0] SetMode;
    wire latchMPP;

    assign out_MODE = MODE;
    assign out_MSTATUS = MSTATUS;

    wire [63:0] microinstruction;
    reg [8:0] mpc;
    wire [8:0] next_to_mpc;
    wire [8:0] next_to_mpcSel;
 
    wire [1:0] mpc_sel;
    wire latchMpc;

    wire micro_commit;
    assign Halt = microinstruction[33];
    assign micro_commit =
        !stall &&
        !Halt &&
        !rst &&
        !page_fault &&
        !take_irq;

    assign raw_req = |microinstruction[15:14] && !rst;
    assign mem_op = microinstruction[15] ? 2'd2 :
                    microinstruction[53] ? 2'd0 : 2'd1;
    assign latchPTBR = csr_write && csr_operand == 24'd5;

    assign microinstruction = MPROGRAM[mpc];

    assign latchPC = microinstruction[0] & micro_commit;
    assign latchIR = microinstruction[1] & micro_commit;
    assign latchMAR = microinstruction[2] & micro_commit;
    assign latchMDR = microinstruction[3] & micro_commit;
    assign latchTOS = microinstruction[4] & micro_commit;
    assign latchNOS = microinstruction[5] & micro_commit;
    assign DStackPush = microinstruction[6] & micro_commit;
    assign DStackPop = microinstruction[7] & micro_commit;
    assign RStackPush = microinstruction[8] & micro_commit;
    assign RStackPop = microinstruction[9] & micro_commit;
    assign alu_op = microinstruction[13:10];
    assign mem_request_rd_wr = microinstruction[15:14] & {2{micro_commit}};
    assign mdu_start = microinstruction[35] & micro_commit;

    assign mpc_sel = microinstruction[17:16];
    assign latchMpc = microinstruction[18] & micro_commit;
    assign stall_sel = microinstruction[20:19];

    assign NosSel = microinstruction[22:21];
    // мне впадлу двигать все
    assign TosSel = {microinstruction[39], microinstruction[24:23]};
    assign MarSel = {microinstruction[52], microinstruction[25]};
    assign MdrSel = microinstruction[27:26];
    assign PcSel = microinstruction[30:28];
    assign TorsSel = microinstruction[32:31];
    assign latchTORS = microinstruction[34] & micro_commit;

    assign SetMode = microinstruction[37:36];
    assign latchMPP = microinstruction[38];
    assign latchMEPC = (microinstruction[40] & micro_commit) | (csr_write && csr_operand == 24'd1);
    assign latchMTVEC = csr_write && csr_operand == 24'd2;
    assign latchMSCRATCH = csr_write && csr_operand == 24'd3;
    assign latchMCAUSE = microinstruction[43] & micro_commit;
    assign MepcSel = microinstruction[47];
    assign CauseSel = microinstruction[51:48];
    assign csr_write = microinstruction[44] & micro_commit;
    localparam EXEC_READ = 64'd1 << 53;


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
    localparam ALU_MUL    = 64'd13 << 10;
    localparam ALU_DIV    = 64'd14 << 10;
    localparam ALU_MOD    = 64'd15 << 10;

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
    localparam TOS_CSR   = 64'd1 << 39;

    localparam MDR_MEM     = 64'd0 << 26;
    localparam MDR_NOS     = 64'd1 << 26;
    localparam MDR_TOS     = 64'd2 << 26;
    localparam MDR_OPERAND = 64'd3 << 26;

    localparam PC_INC     = 64'd0 << 28;
    localparam PC_TOS     = 64'd1 << 28;
    localparam PC_TORS    = 64'd2 << 28;
    localparam PC_OPERAND = 64'd3 << 28;
    localparam PC_JZ      = 64'd4 << 28;
    localparam PC_PLUS_TWO = 64'd5 << 28;
    localparam PC_MEPC  = 64'd6 << 28;
    localparam PC_MTVEC = 64'd7 << 28;

    localparam TORS_TOS    = 64'd0 << 31;
    localparam TORS_PC_INC = 64'd1 << 31;
    localparam TORS_RS     = 64'd2 << 31;
    localparam TORS_ZERO   = 64'd3 << 31;

    localparam HALT      = 64'd1 << 33;
    localparam MDU_START = 64'd1 << 35;

    localparam SETMODE_HOLD     = 64'd0 << 36;
    localparam SETMODE_SET_U    = 64'd1 << 36;
    localparam SETMODE_SET_M    = 64'd2 << 36;
    localparam SETMODE_LOAD_MPP = 64'd3 << 36;

    localparam LATCH_MPP = 64'd1 << 38;

    localparam LATCH_MEPC = 64'd1 << 40;
    localparam LATCH_MCAUSE = 64'd1 << 43;
    localparam CSR_WRITE_EN = 64'd1 << 44;

    localparam MEPC_PC = 64'd0 << 47;
    localparam MEPC_TOS = 64'd1 << 47;

    localparam CAUSE_ILLEGAL = 64'd2  << 48;
    localparam CAUSE_TIMER = 64'd7 << 48;
    localparam CAUSE_UMODE   = 64'd8  << 48;
    localparam CAUSE_MMODE   = 64'd11 << 48;
    localparam CAUSE_INST_PAGE_FAULT  = 64'd12 << 48;
    localparam CAUSE_LOAD_PAGE_FAULT  = 64'd13 << 48;
    localparam CAUSE_STORE_PAGE_FAULT = 64'd15 << 48;

    localparam MAR_TOS    = 64'd0 << 25;
    localparam MAR_PC     = 64'd1 << 25;
    localparam MAR_PC_INC = 64'd1 << 52;

    lut u_lut(
        .opcode(opcode),
        .MODE(MODE),
        .csr_operand(csr_operand),
        .MPC_OF_OPCODE(next_to_mpcSel)
    );

    mux4 #(
        .WIDTH(9)
    ) u_mux_mpcSel (
        .A(9'd0),
        .B(mpc + 9'd1),
        .C(next_to_mpcSel),
        .D(mpc),
        .SEL(mpc_sel),
        .Y(next_to_mpc)
    );

    wire take_irq;

    assign take_irq =
        (timer_irq && MSTATUS[3] || dma_irq && MSTATUS[4]) &&
        MSTATUS[1] && // MIE
        !MODE &&
        !stall &&
        !page_fault &&
        !rst &&
        (mpc == 9'd0);

    integer i;

    initial begin
        for (i = 0; i < 512; i = i + 1)
            MPROGRAM[i] = HALT;
        // FETCH
        MPROGRAM[0] = LATCH_MAR | MAR_PC | NEXT;
        MPROGRAM[1] = EXEC_READ | MEM_READ | WAIT_MEM | NEXT;
        MPROGRAM[2] = LATCH_IR | NEXT;
        MPROGRAM[3] = DISPATCH;

        // NOP
        MPROGRAM[5] =   LATCH_PC | PC_INC | FETCH;

        // HALT
        MPROGRAM[6] =   HALT;

        // LIT
        MPROGRAM[7]  = LATCH_MAR | MAR_PC_INC | NEXT;
        MPROGRAM[8]  = EXEC_READ | MEM_READ | WAIT_MEM | NEXT;
        MPROGRAM[9]  = LATCH_MDR | MDR_MEM | NEXT;
        MPROGRAM[10] = DS_PUSH | LATCH_NOS | NOS_TOS |
                    LATCH_TOS | TOS_MDR |
                    LATCH_PC | PC_PLUS_TWO | FETCH;
        
        // DUP
        MPROGRAM[12] =  DS_PUSH | LATCH_NOS | NOS_TOS | LATCH_PC | PC_INC | FETCH;
        
        // DROP
        MPROGRAM[13] =  DS_POP | LATCH_TOS | TOS_NOS | NEXT;
        MPROGRAM[14] =  LATCH_NOS | NOS_DS |
                        LATCH_PC | PC_INC | FETCH;
        
        //SWAP
        MPROGRAM[15] =  LATCH_NOS | LATCH_TOS | NOS_TOS | TOS_NOS |
                        LATCH_PC | PC_INC | FETCH;
        
        //OVER
        MPROGRAM[16] =  DS_PUSH | LATCH_NOS | NOS_TOS | LATCH_TOS | TOS_NOS |
                        LATCH_PC | PC_INC | FETCH;
        
        //ADD
        MPROGRAM[18] =  DS_POP | LATCH_TOS | TOS_ALU | ALU_ADD | NEXT;
        MPROGRAM[19] =  LATCH_NOS | NOS_DS |
                        LATCH_PC | PC_INC | FETCH;
                
        
        //SUB
        MPROGRAM[20] =  DS_POP | LATCH_TOS | TOS_ALU | ALU_SUB | NEXT;
        MPROGRAM[21] =  LATCH_NOS | NOS_DS |
                        LATCH_PC | PC_INC | FETCH;
        
        //EQ
        MPROGRAM[22] =  DS_POP | LATCH_TOS | TOS_ALU | ALU_EQ | NEXT;
        MPROGRAM[23] =  LATCH_NOS | NOS_DS |
                        LATCH_PC | PC_INC | FETCH;
        
        //LT
        MPROGRAM[24] =  DS_POP | LATCH_TOS | TOS_ALU | ALU_LT | NEXT;
        MPROGRAM[25] =  LATCH_NOS | NOS_DS |
                        LATCH_PC | PC_INC | FETCH;
        
        //GT
        MPROGRAM[26] =  DS_POP | LATCH_TOS | TOS_ALU | ALU_GT | NEXT;
        MPROGRAM[27] =  LATCH_NOS | NOS_DS |
                        LATCH_PC | PC_INC | FETCH;
        
        //AND
        MPROGRAM[28] =  DS_POP | LATCH_TOS | TOS_ALU | ALU_AND | NEXT;
        MPROGRAM[29] =  LATCH_NOS | NOS_DS |
                        LATCH_PC | PC_INC | FETCH;

        //OR
        MPROGRAM[30] =  DS_POP | LATCH_TOS | TOS_ALU | ALU_OR | NEXT;
        MPROGRAM[31] =  LATCH_NOS | NOS_DS |
                        LATCH_PC | PC_INC | FETCH;

        //INVERT
        MPROGRAM[32] =  LATCH_TOS | TOS_ALU | ALU_INVERT |
                        LATCH_PC | PC_INC | FETCH;
            
        //SHL
        MPROGRAM[34] =  DS_POP | LATCH_TOS | TOS_ALU | ALU_SHL | NEXT;
        MPROGRAM[35] =  LATCH_NOS | NOS_DS |
                        LATCH_PC | PC_INC | FETCH;
        
        //SHR
        MPROGRAM[36] =  DS_POP | LATCH_TOS | TOS_ALU | ALU_SHR | NEXT;
        MPROGRAM[37] =  LATCH_NOS | NOS_DS |
                        LATCH_PC | PC_INC | FETCH;
        
        //SAR
        MPROGRAM[38] =  DS_POP | LATCH_TOS | TOS_ALU | ALU_SAR | NEXT;
        MPROGRAM[39] =  LATCH_NOS | NOS_DS |
                        LATCH_PC | PC_INC | FETCH;

        //LOAD
        MPROGRAM[40] = MAR_TOS | LATCH_MAR | NEXT;
        MPROGRAM[41] = MEM_READ | WAIT_MEM | NEXT;
        MPROGRAM[42] = LATCH_MDR | MDR_MEM | NEXT;
        MPROGRAM[43] = LATCH_TOS | TOS_MDR |
                    LATCH_PC | PC_INC | FETCH;

        //STORE 
        MPROGRAM[76] = MAR_TOS | LATCH_MAR | MDR_NOS | LATCH_MDR | NEXT;
        MPROGRAM[77] = MEM_WRITE | WAIT_MEM | DS_POP | NEXT;
        MPROGRAM[78] = LATCH_NOS | NOS_DS | DS_POP | NEXT;
        MPROGRAM[79] = LATCH_NOS | NOS_DS | TOS_NOS | LATCH_TOS |
                    LATCH_PC | PC_INC | FETCH;

        //JMP
        MPROGRAM[47] =  PC_OPERAND | LATCH_PC | FETCH;
        
        //JZ
        MPROGRAM[48] =  PC_JZ | LATCH_PC | DS_POP | LATCH_TOS | TOS_NOS | NEXT;
        MPROGRAM[49] =  LATCH_NOS | NOS_DS | FETCH;

        //CALL
        MPROGRAM[50] =  RS_PUSH | TORS_PC_INC | LATCH_TORS | PC_OPERAND | LATCH_PC | FETCH;

        //RET
        MPROGRAM[51] =  RS_POP | PC_TORS | LATCH_PC | NEXT;
        MPROGRAM[52] =  TORS_RS | LATCH_TORS | FETCH;

        //EXECUTE
        MPROGRAM[53] =  RS_PUSH | TORS_PC_INC | LATCH_TORS | PC_TOS | LATCH_PC | TOS_NOS | LATCH_TOS | DS_POP | NEXT;
        MPROGRAM[54] =  LATCH_NOS | NOS_DS | FETCH;

        //TO_R
        MPROGRAM[55] =  RS_PUSH | TORS_TOS | LATCH_TORS | TOS_NOS | LATCH_TOS | NEXT | DS_POP;
        MPROGRAM[56] =  NOS_DS | LATCH_NOS | 
                        LATCH_PC | PC_INC | FETCH;

        //R_FROM
        MPROGRAM[57] =  DS_PUSH | LATCH_NOS | NOS_TOS | TOS_TORS | LATCH_TOS | RS_POP | NEXT;
        MPROGRAM[58] =  TORS_RS | LATCH_TORS |
                        LATCH_PC | PC_INC | FETCH;
        
        //R_FETCH
        MPROGRAM[59] =  DS_PUSH | LATCH_NOS | NOS_TOS | TOS_TORS | LATCH_TOS |
                        LATCH_PC | PC_INC | FETCH;

        // MUL
        MPROGRAM[60] =  MDU_START | ALU_MUL | NEXT;
        MPROGRAM[61] =  WAIT_ALU | ALU_MUL | DS_POP | LATCH_TOS | TOS_ALU | NEXT;
        MPROGRAM[62] =  LATCH_NOS | NOS_DS | 
                        LATCH_PC | PC_INC | FETCH;

        // DIV
        MPROGRAM[63] =  MDU_START | ALU_DIV | NEXT;
        MPROGRAM[64] =  WAIT_ALU | ALU_DIV | DS_POP | LATCH_TOS | TOS_ALU | NEXT;
        MPROGRAM[65] =  LATCH_NOS | NOS_DS | 
                        LATCH_PC | PC_INC | FETCH;

        // MOD
        MPROGRAM[66] =  MDU_START | ALU_MOD | NEXT;
        MPROGRAM[67] =  WAIT_ALU | ALU_MOD | DS_POP | LATCH_TOS | TOS_ALU | NEXT;
        MPROGRAM[68] =  LATCH_NOS | NOS_DS | 
                        LATCH_PC | PC_INC | FETCH;

        // ECALL UM
        MPROGRAM[69] =  LATCH_MEPC | MEPC_PC | LATCH_MCAUSE | CAUSE_UMODE | LATCH_MPP | SETMODE_SET_M |
                        LATCH_PC | PC_MTVEC | FETCH;
        
        // MRET
        MPROGRAM[70] =  SETMODE_LOAD_MPP |
                        LATCH_PC | PC_MEPC | FETCH;

        // CSR_READ
        MPROGRAM[71] =  DS_PUSH | LATCH_NOS | NOS_TOS | LATCH_TOS | TOS_CSR |
                        LATCH_PC | PC_INC | FETCH;

        // CSR_WRITE
        MPROGRAM[72] =  CSR_WRITE_EN | MEPC_TOS | DS_POP | LATCH_TOS | TOS_NOS | NEXT;
        MPROGRAM[73] =  LATCH_NOS | NOS_DS |
                        LATCH_PC | PC_INC | FETCH;

        //illegal
        MPROGRAM[74] =  LATCH_MEPC | MEPC_PC |
                        LATCH_MCAUSE | CAUSE_ILLEGAL |
                        LATCH_MPP | SETMODE_SET_M |
                        LATCH_PC | PC_MTVEC | FETCH;

        // ECALL MM
        MPROGRAM[75] =  LATCH_MEPC | MEPC_PC |
                        LATCH_MCAUSE | CAUSE_MMODE |
                        LATCH_MPP | SETMODE_SET_M |
                        LATCH_PC | PC_MTVEC | FETCH;
                   
        MPROGRAM[80] = LATCH_MEPC | MEPC_PC | LATCH_MCAUSE | CAUSE_INST_PAGE_FAULT |
                       LATCH_MPP | SETMODE_SET_M | LATCH_PC | PC_MTVEC | FETCH;
        MPROGRAM[81] = LATCH_MEPC | MEPC_PC | LATCH_MCAUSE | CAUSE_LOAD_PAGE_FAULT |
                       LATCH_MPP | SETMODE_SET_M | LATCH_PC | PC_MTVEC | FETCH;
        MPROGRAM[82] = LATCH_MEPC | MEPC_PC | LATCH_MCAUSE | CAUSE_STORE_PAGE_FAULT |
                       LATCH_MPP | SETMODE_SET_M | LATCH_PC | PC_MTVEC | FETCH;

        // DMA interrupts share cause 9. Inspect channel status in the handler.
        MPROGRAM[84] = LATCH_MEPC | MEPC_PC | LATCH_MCAUSE | (64'd9 << 48) |
                       LATCH_MPP | SETMODE_SET_M | LATCH_PC | PC_MTVEC | FETCH;

        // Timer IRQ
        MPROGRAM[83] =  LATCH_MEPC |
                        MEPC_PC |
                        LATCH_MCAUSE |
                        CAUSE_TIMER |
                        LATCH_MPP |
                        SETMODE_SET_M |
                        LATCH_PC |
                        PC_MTVEC |
                        FETCH;
    end

    always @(posedge clk) begin
        if (rst) begin
            mpc <= 9'd0;
            MODE <= 1'b1;
            MSTATUS <= 32'd0;

        end else if (page_fault) begin
            case (fault_cause)
                4'd12: mpc <= 9'd80;
                4'd13: mpc <= 9'd81;
                4'd15: mpc <= 9'd82;
                default: mpc <= 9'd74;
            endcase
        end else if (take_irq) begin
            mpc <= (timer_irq && MSTATUS[3]) ? 9'd83 : 9'd84;
        end else if (micro_commit) begin
            
            if (csr_write && MODE && csr_operand == 24'd0) begin
                MSTATUS[1] <= csr_wdata[1];
                MSTATUS[3] <= csr_wdata[3];
                MSTATUS[4] <= csr_wdata[4];
            end

            if (latchMpc)
                mpc <= next_to_mpc;

            case (SetMode)
                2'b01: MODE <= 1'b0;
                2'b10: MODE <= 1'b1;
                2'b11: MODE <= MSTATUS[0];
                default: ;
            endcase

            if (latchMPP)
                MSTATUS[0] <= MODE;
        end
    end


endmodule