module top (
    input  wire clk,
    input  wire reset_n,
    input  wire uart_rx,
    output wire uart_tx,
    output wire led_halt,
    input wire [1:0] spi_miso,
    output wire [1:0] spi_mosi, spi_sck, spi_cs_n, spi_dc
);

    reg [1:0] reset_sync;

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            reset_sync <= 2'b11;
        else
            reset_sync <= {reset_sync[0], 1'b0};
    end

    forth_soc soc (
        .clk        (clk),
        .rst        (reset_sync[1]),
        .uart_rx    (uart_rx),
        .uart_tx    (uart_tx),
        .spi_miso(spi_miso), .spi_mosi(spi_mosi), .spi_sck(spi_sck),
        .spi_cs_n(spi_cs_n), .spi_dc(spi_dc),
        .halted     (led_halt)
    );

endmodule
