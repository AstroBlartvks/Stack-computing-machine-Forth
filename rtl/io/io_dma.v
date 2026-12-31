
module io_dma #(parameter MEMORY_PRESENT = 1)(
    input wire clk, rst, wr,
    input wire [3:0] idx,
    input wire [31:0] wd,
    output reg [31:0] data,
    output wire irq, locked,
    output wire req, we,
    output wire [20:0] addr,
    output wire [31:0] wdata,
    input wire done,
    input wire [31:0] rdata,
    input wire tx_ready, rx_valid, spi_idle,
    output wire tx_push, rx_pop,
    output wire [7:0] tx_byte,
    input wire [7:0] rx_byte
);
    localparam IDLE=3'd0, READ=3'd1, WRITE=3'd2, RX=3'd3, TX=3'd4, DRAIN=3'd5;
    localparam COPY=2'd0, FROM_SPI=2'd1, TO_SPI=2'd2;
    reg [2:0] state;
    reg [31:0] src,dst,len,left,word_buf,limit,waited;
    reg [1:0] mode, lane;
    reg [3:0] error;
    reg pending, irq_en, cancel;
    wire busy = state != IDLE;
    wire aborting = cancel || (wr && idx == 3 && wd[10] && busy);
    wire [1:0] op = wd[7:6];
    assign addr = (we ? dst[22:2] : src[22:2]) - 21'h1000;
    assign req = state == READ || state == WRITE;
    assign we = state == WRITE;
    assign wdata = word_buf;
    assign irq = pending && irq_en;
    assign locked = busy && mode != COPY;
    assign tx_push = state == TX && tx_ready && !aborting;
    assign rx_pop = state == RX && rx_valid && !aborting;
    assign tx_byte = word_buf[31:24];
    wire stalled = (state == RX && !rx_valid) || (state == TX && !tx_ready)
                 || (state == DRAIN && !spi_idle);
    function valid_range;
        input [31:0] base, bytes;
        begin
            valid_range = base[1:0] == 0 && base >= 32'h4000 &&
                          base < 32'h804000 && bytes <= 32'h804000 - base;
        end
    endfunction
    task complete;
        input [3:0] reason;
        begin
            state <= IDLE;
            pending <= 1;
            error <= reason;
            cancel <= 0;
        end
    endtask
    always @* begin
        case (idx)
            0: data = src;
            1: data = dst;
            2: data = len;
            3: data = {24'b0,mode,4'b0,irq_en,1'b0};
            4: data = {29'b0,error != 0,pending,busy};
            5: data = left;
            7: data = {28'b0,error};
            9: data = limit;
            default: data = 0;
        endcase
    end
    always @(posedge clk) begin
        if (rst) begin
            state <= IDLE;
            src <= 0;
            dst <= 0;
            len <= 0;
            left <= 0;
            mode <= 0;
            lane <= 0;
            word_buf <= 0;
            error <= 0;
            pending <= 0;
            irq_en <= 0;
            cancel <= 0;
            limit <= 0;
            waited <= 0;
        end else if (!busy) begin
            if (wr) case (idx)
                0: src <= wd;
                1: dst <= wd;
                2: len <= wd;
                6: if (wd[0]) begin pending <= 0; error <= 0; end
                9: limit <= wd;
                3: if (wd[0] && !pending) begin
                    irq_en <= wd[1];
                    mode <= op;
                    left <= len;
                    lane <= 0;
                    waited <= 0;
                    if (MEMORY_PRESENT == 0) complete(6);
                    else if (op == 3 || len == 0 || (op != TO_SPI && len[1:0] != 0))
                        complete(1);
                    else if ((op != FROM_SPI && !valid_range(src,len)) ||
                             (op != TO_SPI && !valid_range(dst,len)))
                        complete(2);
                    else if (op == COPY && dst > src && dst - src < len)
                        complete(5);
                    else state <= op == FROM_SPI ? RX : READ;
                end
                default: ;
            endcase
        end else if (aborting) begin
            // Never withdraw an outstanding memory request.
            if (!req || done) complete(4);
            else cancel <= 1;
            if (we && done) left <= left - 4;
        end else if (stalled && limit != 0 && waited == limit - 1) begin
            complete(3);
        end else begin
            waited <= stalled ? waited + 1'b1 : 0;
            case (state)
                RX: if (rx_pop) begin
                    word_buf <= {word_buf[23:0],rx_byte};
                    lane <= lane + 1'b1;
                    if (lane == 3) state <= WRITE;
                end
                READ: if (done) begin
                    word_buf <= rdata;
                    src <= src + 4;
                    state <= mode == TO_SPI ? TX : WRITE;
                end
                WRITE: if (done) begin
                    dst <= dst + 4;
                    left <= left - 4;
                    if (left == 4) complete(0);
                    else state <= mode == FROM_SPI ? RX : READ;
                end
                TX: if (tx_push) begin
                    word_buf <= {word_buf[23:0],8'b0};
                    left <= left - 1'b1;
                    lane <= lane + 1'b1;
                    if (left == 1) state <= DRAIN;
                    else if (lane == 3) state <= READ;
                end
                DRAIN: if (spi_idle) complete(0);
                default: complete(1);
            endcase
        end
    end
endmodule
