`default_nettype none

module timer (
    input wire clk,
    input wire rst,

    input wire rd,
    input wire wr,

    input wire [4:0] addr,
    input wire [31:0] wdata,

    output reg [31:0] rdata,
    output wire irq
);

    localparam MTIME_LO    = 5'h04;
    localparam MTIME_HI    = 5'h05;
    localparam MTIMECMP_LO = 5'h06;
    localparam MTIMECMP_HI = 5'h07;

    reg [63:0] mtime;
    reg [63:0] mtimecmp;

    reg [31:0] cmp_hi_buffer;

    assign irq = mtime >= mtimecmp;

    always @(posedge clk) begin
        if (rst) begin

            mtime <= 64'd0;

            mtimecmp <= 64'hFFFFFFFFFFFFFFFF;

            cmp_hi_buffer <= 32'hFFFFFFFF;

            rdata <= 32'd0;

        end else begin
            mtime <= mtime + 64'd1;

            if (wr && !rd) begin
                case (addr)

                    MTIMECMP_HI:
                        cmp_hi_buffer <= wdata;

                    MTIMECMP_LO:
                        mtimecmp <= {
                            cmp_hi_buffer,
                            wdata
                        };

                    default: ;

                endcase
            end

            if (rd && !wr) begin
                case (addr)

                    MTIME_LO:
                        rdata <= mtime[31:0];

                    MTIME_HI:
                        rdata <= mtime[63:32];

                    MTIMECMP_LO:
                        rdata <= mtimecmp[31:0];

                    MTIMECMP_HI:
                        rdata <= mtimecmp[63:32];

                    default:
                        rdata <= 32'd0;

                endcase
            end
        end
    end

endmodule

`default_nettype wire