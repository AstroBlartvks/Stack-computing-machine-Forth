
module io_spi(
    input wire clk, rst, wr, rd,
    input wire [3:0] idx,
    input wire [31:0] wd,
    output reg [31:0] data,
    input wire locked, tx_push, rx_pop,
    input wire [7:0] tx_byte,
    output wire [7:0] rx_byte,
    output wire tx_ready, rx_valid, idle,
    output reg sck, cs_n, dc,
    output wire mosi,
    input wire miso
);
    reg enable, discard, active;
    reg [15:0] divider, phase;
    reg [31:0] dummy;
    reg [7:0] shift, sampled;
    reg [2:0] bitno;
    wire [7:0] tx_count, rx_count, first;
    wire flush = rst || (wr && idx == 0 && wd[4] && !locked);
    wire start = enable && !active && (tx_count != 0 || dummy != 0)
                 && (discard || rx_count < 128);
    wire finish = active && sck && phase == 0 && bitno == 7;
    assign idle = !active && tx_count == 0 && dummy == 0;
    assign tx_ready = tx_count < 128;
    assign rx_valid = rx_count != 0;
    assign mosi = active ? shift[7] : 1'b1;
    io_fifo tx(clk, flush, locked ? tx_push : wr && idx == 2 && enable && dummy == 0,
               start && tx_count != 0, locked ? tx_byte : wd[7:0], first, tx_count);
    io_fifo rx(clk, flush, finish && !discard, locked ? rx_pop : rd && idx == 2,
               sampled, rx_byte, rx_count);
    always @* begin
        case (idx)
            0: data = {28'b0,dc,discard,cs_n,enable};
            1: data = {16'b0,divider};
            2: data = rx_valid && !locked ? {24'b0,rx_byte} : 0;
            3: data = {8'b0,rx_count,tx_count,4'b0,locked,idle,rx_valid,tx_ready};
            4: data = dummy;
            default: data = 0;
        endcase
    end
    always @(posedge clk) begin
        if (flush) begin
            enable <= 0;
            cs_n <= 1;
            dc <= 0;
            discard <= 0;
            active <= 0;
            divider <= 63;
            phase <= 0;
            dummy <= 0;
            shift <= 0;
            sampled <= 0;
            bitno <= 0;
            sck <= 0;
        end else begin
            if (wr && !locked && idle) begin
                case (idx)
                    0: {dc,discard,cs_n,enable} <= wd[3:0];
                    1: divider <= wd[15:0];
                    4: if (enable) dummy <= wd;
                    default: ;
                endcase
            end
            if (start) begin
                active <= 1;
                phase <= divider;
                bitno <= 0;
                shift <= tx_count != 0 ? first : 8'hff;
                if (tx_count == 0) dummy <= dummy - 1'b1;
            end else if (active) begin
                if (phase != 0) phase <= phase - 1'b1;
                else begin
                    phase <= divider;
                    sck <= !sck;
                    if (!sck) sampled <= {sampled[6:0],miso};
                    else begin
                        if (finish) active <= 0;
                        else begin
                            bitno <= bitno + 1'b1;
                            shift <= {shift[6:0],1'b1};
                        end
                    end
                end
            end
        end
    end
endmodule
