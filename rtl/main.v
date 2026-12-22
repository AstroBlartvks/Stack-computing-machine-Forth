module main #(parameter DEBUG_ENABLE = 0)(
    input wire clk,
    input wire rst,

    input wire [31:0] rx_data,
    input wire rx_valid,
    output wire rx_pop,

    output wire [31:0] tx_data,
    output wire tx_valid,
    input wire tx_ready,

    output wire Halt,
    input wire dbg_ram_en, dbg_ram_we,
    input wire [11:0] dbg_ram_addr,
    input wire [31:0] dbg_ram_wdata,
    output wire [31:0] dbg_ram_rdata,
    output wire [31:0] dbg_pc, dbg_tos, dbg_nos, dbg_tors

);
    wire [23:0] csr_operand;
    wire [3:0] CauseSel;
    wire MepcSel;
    wire latchMEPC;
    wire latchMTVEC;
    wire latchMSCRATCH;
    wire latchMCAUSE;

    wire MODE;
    wire [31:0] MSTATUS;

    wire mdu_start;
    wire DStackPush;
    wire DStackPop;
    wire RStackPush;
    wire RStackPop;

    wire [3:0] alu_op;

    wire [1:0] NosSel;
    wire [2:0] TosSel;
    wire [1:0] MarSel;
    wire [1:0] MdrSel;
    wire [2:0] PcSel;
    wire [1:0] TorsSel;

    wire latchNOS;
    wire latchTOS;
    wire latchIR;
    wire latchMAR;
    wire latchMDR;
    wire latchPC;
    wire latchTORS;

    wire [1:0] mem_request_rd_wr;
    wire [1:0] stall_sel;

    wire [7:0] opcode;
    wire zflag;
    wire stall;
    wire mem_wait;
    wire alu_wait;

    wire [31:0] mem_addr;
    wire [31:0] mem_data_in;
    wire [31:0] mem_data_out;

    wire mem_read;
    wire mem_write;

    wire select_mem_type;
    wire address_valid;

    wire ram_read;
    wire ram_write;
    wire [31:0] ram_data_out;

    wire mmio_read;
    wire mmio_write;
    wire [31:0] mmio_data_out;

    cu u_cu (
        .clk(clk),
        .rst(rst),
        .stall(stall),
        .opcode(opcode),

        .DStackPush(DStackPush),
        .DStackPop(DStackPop),
        .RStackPush(RStackPush),
        .RStackPop(RStackPop),

        .alu_op(alu_op),

        .NosSel(NosSel),
        .TosSel(TosSel),
        .MarSel(MarSel),
        .MdrSel(MdrSel),
        .PcSel(PcSel),
        .TorsSel(TorsSel),

        .latchNOS(latchNOS),
        .latchTOS(latchTOS),
        .latchIR(latchIR),
        .latchMAR(latchMAR),
        .latchMDR(latchMDR),
        .latchPC(latchPC),
        .latchTORS(latchTORS),

        .mdu_start(mdu_start),
        .mem_request_rd_wr(mem_request_rd_wr),
        .stall_sel(stall_sel),
        .Halt(Halt),

        .out_MODE(MODE),
        .out_MSTATUS(MSTATUS),

        .latchMEPC(latchMEPC),
        .latchMTVEC(latchMTVEC),
        .latchMSCRATCH(latchMSCRATCH),
        .latchMCAUSE(latchMCAUSE),
        .MepcSel(MepcSel),
        .CauseSel(CauseSel),
        .csr_operand(csr_operand)
    );

    datapath u_datapath (
        .clk(clk),
        .rst(rst),

        .alu_op(alu_op),
        .mdu_start(mdu_start),
        .mdu_busy(alu_wait),

        .latchNOS(latchNOS),
        .NosSel(NosSel),

        .latchTOS(latchTOS),
        .TosSel(TosSel),

        .latchIR(latchIR),

        .latchMAR(latchMAR),
        .MarSel(MarSel),

        .latchMDR(latchMDR),
        .MdrSel(MdrSel),

        .latchPC(latchPC),
        .PcSel(PcSel),

        .latchTORS(latchTORS),
        .TorsSel(TorsSel),

        .DStackPush(DStackPush),
        .DStackPop(DStackPop),
        .RStackPush(RStackPush),
        .RStackPop(RStackPop),

        .mem_data_out(mem_data_out),
        .mem_addr(mem_addr),
        .mem_data_in(mem_data_in),

        .opcode(opcode),
        .zflag(zflag),

        .dbg_pc(dbg_pc), 
        .dbg_tos(dbg_tos),
        .dbg_nos(dbg_nos), 
        .dbg_tors(dbg_tors),

        .MODE(MODE),
        .MSTATUS(MSTATUS),

        .latchMEPC(latchMEPC),
        .latchMTVEC(latchMTVEC),
        .latchMSCRATCH(latchMSCRATCH),
        .latchMCAUSE(latchMCAUSE),
        .MepcSel(MepcSel),
        .CauseSel(CauseSel),
        .csr_operand(csr_operand)
    );

    address_decoder u_address_decoder (
        .address_from_MAR(mem_addr),
        .select_mem_type(select_mem_type),
        .address_valid(address_valid)
    );

    assign mem_read  = mem_request_rd_wr[0];
    assign mem_write = mem_request_rd_wr[1];

    assign ram_read  = mem_read  & address_valid & !select_mem_type;
    assign ram_write = mem_write & address_valid & !select_mem_type;

    assign mmio_read  = mem_read  & address_valid & select_mem_type;
    assign mmio_write = mem_write & address_valid & select_mem_type;


    wire dbg_sel = (DEBUG_ENABLE != 0) && dbg_ram_en;
    assign dbg_ram_rdata = ram_data_out;
    ram u_ram (
        .clk(clk),
        .addr(dbg_sel ? {20'd0, dbg_ram_addr} : mem_addr),
        .data_in(dbg_sel ? dbg_ram_wdata : mem_data_in),
        .data_out(ram_data_out),
        .mem_write(dbg_sel ? dbg_ram_we : ram_write),
        .mem_read(dbg_sel ? !dbg_ram_we : ram_read)
    );

    mmio u_mmio (
        .clk(clk),
        .rst(rst),

        .addr(mem_addr[4:0]),
        .data_in(mem_data_in),
        .data_out(mmio_data_out),

        .mem_write(mmio_write),
        .mem_read(mmio_read),

        .rx_data(rx_data),
        .rx_valid(rx_valid),
        .rx_pop(rx_pop),

        .tx_data(tx_data),
        .tx_valid(tx_valid),
        .tx_ready(tx_ready)
    );

    wire [31:0] selected_mem_data;

    mux2 #(
        .WIDTH(32)
    ) u_mem_mux (
        .A(ram_data_out),
        .B(mmio_data_out),
        .SEL(select_mem_type),
        .Y(selected_mem_data)
    );

    assign mem_data_out = address_valid ?
                          selected_mem_data : 32'd0;

    assign mem_wait = 1'b0;

    mux4 #(
        .WIDTH(1)
    ) u_stall_mux (
        .A(1'b0),
        .B(mem_wait),
        .C(alu_wait),
        .D(1'b0),
        .SEL(stall_sel),
        .Y(stall)
    );

endmodule
