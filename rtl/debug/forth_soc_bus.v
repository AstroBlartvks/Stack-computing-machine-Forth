module forth_soc_bus (
    input  wire        clk,
    input  wire        rst,
    input  wire        host_reset,
    input  wire        req,
    input  wire        we,
    input  wire [31:0] addr,
    input  wire [31:0] wdata,
    input  wire [3:0]  be,
    output wire        ack,
    output wire        resp,
    output wire [31:0] rdata,
    output wire        halted,
    input wire [1:0] spi_miso,
    output wire [1:0] spi_mosi, spi_sck, spi_cs_n, spi_dc
);

    wire        cpu_rst, cpu_halt;
    wire [31:0] pc, tos, nos, tors;
    wire        ram_en, ram_we;
    wire [11:0] ram_addr;
    wire [31:0] ram_wdata, ram_rdata;
    wire [31:0] rx_data, tx_data;
    wire        rx_valid, rx_pop, tx_valid, tx_ready;

    assign halted = cpu_halt && !cpu_rst;

    main #(
        .DEBUG_ENABLE(1)
    ) cpu (
        .clk            (clk),
        .rst            (cpu_rst),
        .Halt           (cpu_halt),
        .rx_data        (rx_data),
        .rx_valid       (rx_valid),
        .rx_pop         (rx_pop),
        .tx_data        (tx_data),
        .tx_valid       (tx_valid),
        .tx_ready       (tx_ready),
        .dbg_ram_en     (ram_en),
        .dbg_ram_we     (ram_we),
        .dbg_ram_addr   (ram_addr),
        .dbg_ram_wdata  (ram_wdata),
        .dbg_ram_rdata  (ram_rdata),
        .dbg_pc         (pc),
        .dbg_tos        (tos),
        .dbg_nos        (nos),
        .spi_miso(spi_miso), .spi_mosi(spi_mosi), .spi_sck(spi_sck),
        .spi_cs_n(spi_cs_n), .spi_dc(spi_dc),
        .dbg_tors       (tors)
    );

    debug_bridge bridge (
        .clk            (clk),
        .rst            (rst),
        .host_reset     (host_reset),
        .req            (req),
        .we             (we),
        .addr           (addr),
        .wdata          (wdata),
        .be             (be),
        .ack            (ack),
        .resp           (resp),
        .rdata          (rdata),
        .cpu_rst        (cpu_rst),
        .cpu_halt       (cpu_halt),
        .pc             (pc),
        .tos            (tos),
        .nos            (nos),
        .tors           (tors),
        .ram_en         (ram_en),
        .ram_we         (ram_we),
        .ram_addr       (ram_addr),
        .ram_wdata      (ram_wdata),
        .ram_rdata      (ram_rdata),
        .rx_data        (rx_data),
        .rx_valid       (rx_valid),
        .rx_pop         (rx_pop),
        .tx_data        (tx_data),
        .tx_valid       (tx_valid),
        .tx_ready       (tx_ready)
    );

endmodule