module forth_soc (
    input  wire clk,
    input  wire rst,
    input  wire uart_rx,
    output wire uart_tx,
    output wire halted,
    input wire [1:0] spi_miso,
    output wire [1:0] spi_mosi, spi_sck, spi_cs_n, spi_dc
);

    wire        req, ack, we, resp, host_reset;
    wire [31:0] addr, wdata, rdata;
    wire [3:0]  be;

    reg rx_meta, rx_sync;

    always @(posedge clk) begin
        if (rst) begin
            rx_meta <= 1;
            rx_sync <= 1;
        end else begin
            rx_meta <= uart_rx;
            rx_sync <= rx_meta;
        end
    end

    udm #(
        .BUS_TIMEOUT(100000)
    ) host (
        .clk_i          (clk),
        .rst_i          (rst),
        .rx_i           (rx_sync),
        .tx_o           (uart_tx),
        .rst_o          (host_reset),
        .bus_req_o      (req),
        .bus_ack_i      (ack),
        .bus_we_o       (we),
        .bus_addr_bo    (addr),
        .bus_be_bo      (be),
        .bus_wdata_bo   (wdata),
        .bus_resp_i     (resp),
        .bus_rdata_bi   (rdata)
    );

    forth_soc_bus system_bus (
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
        .spi_miso(spi_miso), .spi_mosi(spi_mosi), .spi_sck(spi_sck),
        .spi_cs_n(spi_cs_n), .spi_dc(spi_dc),
        .halted         (halted)
    );

endmodule