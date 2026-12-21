module mmio (
    input wire [4:0] addr,
    input wire [31:0] data_in,
    input wire mem_write,
    input wire mem_read,
    input wire clk,
    input wire rst,

    output reg [31:0] data_out,

    // ввод
    input wire [31:0] rx_data,
    input wire rx_valid,
    output wire rx_pop,

    // вывод
    output reg [31:0] tx_data,
    output reg tx_valid,
    input wire tx_ready
);

    localparam IN_PORT    = 5'h00;
    localparam IN_STATUS  = 5'h01;
    localparam OUT_PORT   = 5'h02;
    localparam OUT_STATUS = 5'h03;

    wire tx_can_write;
    assign tx_can_write = !tx_valid || tx_ready;

    assign rx_pop = !rst &&
                    mem_read &&
                    !mem_write &&
                    (addr == IN_PORT) &&
                    rx_valid;

    always @(posedge clk) begin
        if (rst) begin
            data_out <= 32'd0;
            tx_data <= 32'd0;
            tx_valid <= 1'b0;
        end else begin

            if (tx_valid && tx_ready) begin
                tx_valid <= 1'b0;
            end

            if (mem_write && !mem_read) begin
                case (addr)
                    OUT_PORT: begin
                        if (tx_can_write) begin
                            tx_data <= data_in;
                            tx_valid <= 1'b1;
                        end
                    end
                    default: begin end
                endcase

            end else if (mem_read && !mem_write) begin
                case (addr)
                    IN_PORT:
                        data_out <= rx_valid ? rx_data : 32'd0;

                    IN_STATUS:
                        data_out <= {31'd0, rx_valid};

                    OUT_STATUS:
                        data_out <= {31'd0, tx_can_write};

                    default:
                        data_out <= 32'd0;
                endcase
            end
        end
    end

endmodule