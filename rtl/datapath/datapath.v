`default_nettype none

module datapath (
    input wire clk,
    input wire rst,

    input wire [3:0] alu_op,
    input wire mdu_start,
    output wire mdu_busy,

    input wire latchNOS,
    input wire [1:0] NosSel,

    input wire latchTOS,
    input wire [2:0] TosSel,

    input wire latchIR,

    input wire latchMAR,
    input wire [1:0] MarSel,

    input wire latchMDR,
    input wire [1:0] MdrSel,

    input wire latchPC,
    input wire [2:0] PcSel,

    input wire latchTORS,
    input wire [1:0] TorsSel,

    input wire DStackPush,
    input wire DStackPop,
    input wire RStackPush,
    input wire RStackPop,

    input wire [31:0] mem_data_out,
    output wire [31:0] mem_addr,
    output wire [31:0] mem_data_in,

    output wire [7:0] opcode,
    output wire zflag,

    output wire [31:0] dbg_pc, 
    output wire [31:0] dbg_tos, 
    output wire [31:0] dbg_nos, 
    output wire [31:0] dbg_tors,

    input wire MODE,
    input wire [31:0] MSTATUS,

    input wire latchPTBR,
    input wire page_fault,
    output reg [31:0] PTBR,
    input wire latchMEPC,
    input wire latchMTVEC,
    input wire latchMSCRATCH,
    input wire latchMCAUSE,
    input wire MepcSel,
    input wire [3:0] CauseSel,
    output wire [23:0] csr_operand,

    input wire [1:0] active_bank,
    input wire ctx_read,
    input wire ctx_write,
    input wire [4:0] ctx_addr,
    input wire [31:0] ctx_wdata,
    output wire [31:0] ctx_rdata,
    output wire ctx_error

);
    reg [31:0] MTVAL;
    reg [31:0] MEPC;
    wire [31:0] next_to_MEPC;

    reg [31:0] MTVEC;
    wire [31:0] next_to_MTVEC;

    reg [31:0] MSCRATCH;
    wire [31:0] next_to_MSCRATCH;

    reg [31:0] MCAUSE;
    wire [31:0] next_to_MCAUSE;

    wire [31:0] CSR;

    wire [31:0] TOS;
    wire [31:0] NOS;
    wire [31:0] TORS;

    wire [8:0] DSP;
    wire [8:0] RSP;
    reg [31:0] MAR;
    reg [31:0] MDR;
    reg [31:0] PC;
    reg [31:0] IR;
    assign csr_operand = IR[23:0];

    wire [31:0] tos_next;
    wire [31:0] nos_next;
    wire [31:0] tors_next;
    wire [31:0] mar_next;
    wire [31:0] mdr_next;
    wire [31:0] pc_next;

    wire [31:0] dstack_to_nos;
    wire [31:0] rstack_to_tors;

    wire [31:0] alu_to_mux_TosSel;
    wire alu_carry; // пока пофиг, потом EAM сделаю
    wire [31:0] alu_result;
    wire [31:0] mdu_result;
    wire mdu_sel;

    wire [31:0] extended_operand;
    wire [31:0] pc_plus_one;
    wire [31:0] pc_plus_two;
    wire [31:0] jz_target;

    assign opcode = IR[31:24];
    assign zflag = (TOS == 32'd0);
    assign pc_plus_one = PC + 32'd1;
    assign pc_plus_two = PC + 32'd2;

    wire narrow_ram = opcode >= 8'h32 && opcode <= 8'h35;
    wire [31:0] shifted = mem_data_out >> {~TOS[1],~TOS[0] & ~opcode[0],3'b000};
    wire [31:0] narrow_data = opcode[0] ? {16'd0,shifted[15:0]} : {24'd0,shifted[7:0]};
    wire [31:0] repeated = opcode[0] ? {2{NOS[15:0]}} : {4{NOS[7:0]}};
    wire [3:0] bank_op = DStackPop && opcode[7:1] == 7'h3d ? 4'd13 + {3'd0,opcode[0]} :
        latchPC && !latchMCAUSE && opcode >= 8'h70 && opcode <= 8'h7b ? opcode[3:0] + 4'd1 : 4'd0;

    assign mem_addr = MAR;
    assign mem_data_in = MDR;

    assign dbg_pc = PC;
    assign dbg_tos = TOS;
    assign dbg_nos = NOS;
    assign dbg_tors = TORS;

    extTo32 u_extTo32 (
        .data_in(IR[23:0]),
        .data_out(extended_operand)
    );

    // АЛУ
    alu u_alu (
        .a(NOS),
        .b(TOS),
        .alu_op(alu_op),
        .result(alu_result),
        .carry_out(alu_carry)
    );

    // Контроллер для моих многотактовых вычислений, типо div/mod/mul
    mdu u_mdu (
        .clk(clk),
        .rst(rst),

        .start(mdu_start),
        .alu_op(alu_op),

        .a(NOS),
        .b(TOS),

        .busy(mdu_busy),
        .done(),

        .result(mdu_result)
    );

    // муха для тоса
    assign mdu_sel = (alu_op >= 4'hD);
    mux2 #(
        .WIDTH(32)
    ) u_alu_mdu_mux (
        .A(alu_result),
        .B(mdu_result),
        .SEL(mdu_sel),
        .Y(alu_to_mux_TosSel)
    );

    wire ctx_capture;
    assign ctx_capture = latchMCAUSE && !MODE;

    context_unit u_context_unit (
        .clk(clk),
        .rst(rst),

        .machine(MODE),
        .freeze(1'b0),

        .bank(active_bank),

        .stack_op(bank_op),
        .imm(IR[23:0]),
        .dpush(DStackPush),
        .dpop(DStackPop),

        .rpush(RStackPush),
        .rpop(RStackPop),

        .we_tos(latchTOS),
        .we_nos(latchNOS),
        .we_tors(latchTORS),

        .tos_next(tos_next),
        .nos_next(nos_next),
        .tors_next(tors_next),

        .tos(TOS),
        .nos(NOS),
        .tors(TORS),

        .to_nos(dstack_to_nos),
        .to_tors(rstack_to_tors),

        .dsp(DSP),
        .rsp(RSP),

        .capture(ctx_capture),

        .resume_pc(CauseSel == 4'd8 ? pc_plus_one : PC),

        .ptbr(PTBR),

        .status({MSTATUS[31:1], MODE}),

        .cause(next_to_MCAUSE),

        .tval(CauseSel >= 4'd12 ? MTVAL : 32'd0),

        .scratch(MSCRATCH),

        .rd(ctx_read),
        .wr(ctx_write),

        .addr(ctx_addr),
        .wdata(ctx_wdata),

        .rdata(ctx_rdata),
        .error(ctx_error)
    );

    // MAR
    mux4 #(
        .WIDTH(32)
    ) u_mar_mux (
        .A(narrow_ram ? {2'b0,TOS[31:2]} : TOS),
        .B(PC),
        .C(pc_plus_one),
        .D(32'd0),
        .SEL(MarSel),
        .Y(mar_next)
    );

    // JZ
    mux2 #(
        .WIDTH(32)
    ) u_jz_mux (
        .A(pc_plus_one),
        .B(extended_operand),
        .SEL(zflag),
        .Y(jz_target)
    );

    // PC
    mux8 #(
        .WIDTH(32)
    ) u_pc_mux (
        .A(pc_plus_one),
        .B(TOS),
        .C(TORS),
        .D(extended_operand),
        .E(jz_target),
        .F(pc_plus_two),
        .G(MEPC),
        .H(MTVEC),
        .SEL(PcSel),
        .Y(pc_next)
    );

    // MDR
    mux4 #(
        .WIDTH(32)
    ) u_mdr_mux (
        .A(narrow_ram ? narrow_data : mem_data_out),
        .B(narrow_ram ? repeated : NOS),
        .C(TOS),
        .D(extended_operand),
        .SEL(MdrSel),
        .Y(mdr_next)
    );

    // TORS 
    mux4 #(
        .WIDTH(32)
    ) u_tors_mux (
        .A(TOS),
        .B(pc_plus_one),
        .C(rstack_to_tors),
        .D(32'd0),
        .SEL(TorsSel),
        .Y(tors_next)
    );

    // NOS 
    mux4 #(
        .WIDTH(32)
    ) u_nos_mux (
        .A(TOS),
        .B(MDR),
        .C(dstack_to_nos),
        .D(32'd0),
        .SEL(NosSel),
        .Y(nos_next)
    );

    // TOS 
    mux8 #(
        .WIDTH(32)
    ) u_tos_mux (
        .A(alu_to_mux_TosSel),
        .B(MDR),
        .C(NOS),
        .D(TORS),
        .E(CSR),
        .F(32'd0),
        .G(32'd0),
        .H(32'd0),
        .SEL(TosSel),
        .Y(tos_next)
    );

    // все для ecall'ов
    assign next_to_MEPC = MepcSel ? TOS : PC;
    assign next_to_MTVEC = TOS;
    assign next_to_MSCRATCH = TOS;
    assign next_to_MCAUSE = {28'd0, CauseSel};

    wire [2:0] csr_addr;
    assign csr_addr = IR[2:0];

    // CSR Mux
    mux8 #(
        .WIDTH(32)
    ) u_csr_mux (
        .A(MSTATUS),
        .B(MEPC),
        .C(MTVEC),
        .D(MSCRATCH),
        .E(MCAUSE),
        .F(PTBR),
        .G(MTVAL),
        .H(32'd0),
        .SEL(csr_addr),
        .Y(CSR)
    );

    always @(posedge clk) begin
        if (rst) begin
            MAR  <= 32'd0;
            MDR  <= 32'd0;
            PC   <= 32'd0;
            IR   <= 32'd0;
            MEPC     <= 32'd0;
            MTVEC    <= 32'd0;
            MSCRATCH <= 32'd0;
            MCAUSE   <= 32'd0;
            PTBR     <= 32'd0;
            MTVAL    <= 32'd0;
        end else begin
            if (page_fault)
                MTVAL <= MAR;
            else if (latchMCAUSE && CauseSel < 4'd12)
                MTVAL <= 32'd0;
            if (latchPTBR)
                PTBR <= {TOS[31:6], 4'd0, TOS[1:0]};

            if (latchMAR)
                MAR <= mar_next;

            if (latchMDR)
                MDR <= mdr_next;

            if (latchPC)
                PC <= pc_next;

            if (latchIR)
                IR <= mem_data_out;

            if (latchMEPC)
                MEPC <= next_to_MEPC;
            
            if (latchMTVEC)
                MTVEC <= next_to_MTVEC;
            
            if (latchMSCRATCH)
                MSCRATCH <= next_to_MSCRATCH;
            
            if (latchMCAUSE)
                MCAUSE <= next_to_MCAUSE;
        end
    end

endmodule

`default_nettype wire