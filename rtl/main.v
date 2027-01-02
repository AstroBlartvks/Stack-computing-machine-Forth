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
    output wire [31:0] dbg_pc, dbg_tos, dbg_nos, dbg_tors,
    input wire [1:0] spi_miso,
    output wire [1:0] spi_mosi, spi_sck, spi_cs_n, spi_dc
);
    wire [23:0] csr_operand;
    wire page_fault, latchPTBR, raw_req;
    wire [31:0] PTBR, pa, wdata, read_bus;
    wire [3:0] fault_cause;
    wire [1:0] mem_op;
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

    wire [31:0] uart_data_out;
    wire [31:0] timer_data_out;
    wire [31:0] ctx_data_out;

    wire timer_irq;
    wire [1:0] dma_irq;
    wire io_sel = pa[31:6] == 26'h3FFFC0C;
    wire [31:0] io_response;
    reg [31:0] io_response_q;
    reg io_sel_q;
    wire ctx_error;

    wire uart_sel  = pa[15:2] == 14'h0000;
    wire timer_sel = pa[15:2] == 14'h0040;
    wire ctx_sel   = pa[15:2] == 14'h0080 && pa[1:0] != 2'd3;
    wire [4:0] io_addr =
        uart_sel  ? {3'd0, pa[1:0]} :
        timer_sel ? {3'd1, pa[1:0]} :
        pa[15:2] == 14'h0080 ? {3'd2, pa[1:0]} :
        5'h1F;

    reg [1:0] MCTX;

    wire [1:0] active_bank;

    assign active_bank = MODE ? 2'd0 : MCTX;

    always @(posedge clk) begin
        if (rst)
            MCTX <= 2'd1;

        else if (MODE &&
                mmio_write &&
                io_addr == 5'h0B &&
                wdata >= 1 &&
                wdata <= 3)

            MCTX <= wdata[1:0];
    end


    cu u_cu (
        .timer_irq(timer_irq), .dma_irq(|dma_irq),
        .csr_wdata(dbg_tos),
        .clk(clk),
        .rst(rst),
        .stall(stall),
        .raw_req(raw_req), .mem_op(mem_op), .page_fault(page_fault),
        .fault_cause(fault_cause), .latchPTBR(latchPTBR),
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
        .PTBR(PTBR), .latchPTBR(latchPTBR), .page_fault(page_fault),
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
        .csr_operand(csr_operand),

        .active_bank(active_bank),
        .ctx_read(mmio_read && ctx_sel && MODE),
        .ctx_write(mmio_write && ctx_sel && MODE),
        .ctx_addr(io_addr),
        .ctx_wdata(wdata),
        .ctx_rdata(ctx_data_out),
        .ctx_error(ctx_error)
    );

    wire narrow = opcode >= 8'h32 && opcode <= 8'h35 && mem_op != 0;
    wire misaligned = raw_req && narrow && opcode[0] && dbg_tos[0];
    wire [3:0] byte_en = !narrow ? 4'hf : opcode[0] ?
        (dbg_tos[1] ? 4'b0011 : 4'b1100) : (4'b1000 >> dbg_tos[1:0]);
    wire cpu_selected, mmu_fault;
    wire [3:0] mmu_cause;
    wire select_sdram, sdram_done;
    wire [31:0] sdram_data;
    reg read_sdram;
    address_decoder u_address_decoder (
        .address_from_MAR(pa),
        .select_mem_type(select_mem_type),
        .select_sdram(select_sdram),
        .address_valid(address_valid)
    );

    wire dbg_sel = (DEBUG_ENABLE != 0) && dbg_ram_en;
    wire rd, wr;
    wire bus_ready = !dbg_sel && (!select_sdram || sdram_done);
    wire [31:0] offset = pa - 32'h1000;
    wire shared_req, shared_we;
    wire [20:0] shared_addr;
    wire [31:0] shared_wdata, shared_rdata;
    wire device_done;
    reg shared_done;
    always @(posedge clk) begin
        if (rst) shared_done <= 0;
        else shared_done <= device_done;
    end
`ifdef SDRAM_SIM
    localparam MEMORY_PRESENT = 1;
    sdram_model #(.MASKED(1)) u_sdram (
        .byte_en(cpu_selected ? byte_en : 4'hf),
        .clk(clk), .rst(rst),
        .req(shared_req && !shared_done), .we(shared_we),
        .addr(shared_addr), .wdata(shared_wdata),
        .done(device_done), .rdata(shared_rdata)
    );
`else
    localparam MEMORY_PRESENT = 0;
    assign device_done = 0;
    assign shared_rdata = 0;
`endif
    io_subsystem #(.MEMORY_PRESENT(MEMORY_PRESENT)) u_io (
        .clk(clk), .rst(rst),
        .mm_wr(mmio_write && io_sel && MODE),
        .mm_rd(mmio_read && io_sel && MODE),
        .mm_addr(pa[5:0]), .mm_wdata(wdata), .mm_rdata(io_response),
        .irq(dma_irq), .sck(spi_sck), .cs_n(spi_cs_n), .dc(spi_dc),
        .mosi(spi_mosi), .miso(spi_miso),
        .cpu_req((rd || wr) && select_sdram && !dbg_sel),
        .cpu_selected(cpu_selected),
        .cpu_we(wr), .cpu_addr(offset[20:0]), .cpu_wdata(wdata),
        .cpu_done(sdram_done), .cpu_rdata(sdram_data),
        .mem_req(shared_req), .mem_we(shared_we), .mem_addr(shared_addr),
        .mem_wdata(shared_wdata), .mem_done(shared_done), .mem_rdata(shared_rdata)
    );
    mmu u_mmu (
        .clk(clk), .rst(rst), .MAR(mem_addr), .MDR(mem_data_in),
        .req(raw_req && !misaligned), .op(mem_op), .user(!MODE), .PTBR(PTBR[31:6]),
        .page_type(PTBR[1]), .en(PTBR[0]), .inv(latchPTBR),
        .PA(pa), .wdata(wdata), .rd(rd), .wr(wr), .ready(bus_ready),
        .in_rdata(read_bus), .out_rdata(mem_data_out),
        .stall(mem_wait), .fault(mmu_fault), .cause(mmu_cause)
    );
    wire bad_partial = misaligned || (narrow && (rd || wr) && select_mem_type);
    assign page_fault = mmu_fault || bad_partial;
    assign fault_cause = bad_partial ? (mem_op == 2 ? 4'd15 : 4'd13) : mmu_cause;
    assign mem_read = rd && bus_ready;
    assign mem_write = wr && bus_ready;

    assign ram_read  = mem_read  & address_valid & !select_mem_type & !select_sdram;
    assign ram_write = mem_write & address_valid & !select_mem_type & !select_sdram;

    assign mmio_read  = !narrow && mem_read  & address_valid & select_mem_type;
    assign mmio_write = !narrow && mem_write & address_valid & select_mem_type;


    assign dbg_ram_rdata = ram_data_out;
    ram #(.MASKED(1)) u_ram (
        .byte_en(dbg_sel ? 4'hf : byte_en),
        .clk(clk),
        .addr(dbg_sel ? {20'd0, dbg_ram_addr} : pa),
        .data_in(dbg_sel ? dbg_ram_wdata : wdata),
        .data_out(ram_data_out),
        .mem_write(dbg_sel ? dbg_ram_we : ram_write),
        .mem_read(dbg_sel ? !dbg_ram_we : ram_read)
    );

    mmio u_mmio (
        .clk(clk),
        .rst(rst),

        .addr(io_addr),
        .data_in(wdata),
        .data_out(uart_data_out),

        .mem_write(mmio_write && uart_sel),
        .mem_read(mmio_read && uart_sel),

        .rx_data(rx_data),
        .rx_valid(rx_valid),
        .rx_pop(rx_pop),

        .tx_data(tx_data),
        .tx_valid(tx_valid),
        .tx_ready(tx_ready)
    );

    timer u_timer (
        .clk(clk),
        .rst(rst),

        .rd(mmio_read && timer_sel && MODE),
        .wr(mmio_write && timer_sel && MODE),

        .addr(io_addr),
        .wdata(wdata),

        .rdata(timer_data_out),
        .irq(timer_irq)
    );

    // RAM and MMIO return data after the request edge. Keep its select.
    reg read_mmio, read_valid;
    always @(posedge clk) begin
        if (rst) begin
            read_mmio <= 1'b0;
            read_sdram <= 1'b0;
            read_valid <= 1'b0;
        end else if (mem_read) begin
            read_mmio <= select_mem_type;
            read_sdram <= select_sdram;
            read_valid <= address_valid;
        end
    end
    wire [31:0] selected_mem_data;

    mux2 #(
        .WIDTH(32)
    ) u_mem_mux (
        .A(read_sdram ? sdram_data : ram_data_out),
        .B(mmio_data_out),
        .SEL(read_mmio),
        .Y(selected_mem_data)
    );

    assign read_bus = read_valid ?
                          selected_mem_data : 32'd0;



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

    reg [4:0] io_addr_q;
    reg machine_q;

    always @(posedge clk) begin
        if (rst) begin
            io_addr_q <= 5'd0;
            machine_q <= 1'b0;
            io_sel_q <= 0;
            io_response_q <= 0;
        end else if (mmio_read) begin
            io_addr_q <= io_addr;
            machine_q <= MODE;
            io_sel_q <= io_sel && MODE;
            io_response_q <= io_response;
        end
    end

    assign mmio_data_out =
    io_sel_q ? io_response_q :
    (io_addr_q <= 5'h03) ? uart_data_out :
    (io_addr_q <= 5'h07 && machine_q) ? timer_data_out :
    (io_addr_q >= 5'h08 && io_addr_q <= 5'h0A && machine_q) ? ctx_data_out :
    (io_addr_q == 5'h0B && machine_q) ? {30'd0, MCTX} : 32'd0;

endmodule

