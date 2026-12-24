module debug_bridge (
    input  wire        clk,
    input  wire        rst,
    input  wire        host_reset,
    input  wire        req,
    input  wire        we,
    input  wire [31:0] addr,
    input  wire [31:0] wdata,
    input  wire [3:0]  be,
    input  wire        cpu_halt,
    input  wire [31:0] pc,
    input  wire [31:0] tos,
    input  wire [31:0] nos,
    input  wire [31:0] tors,
    input  wire [31:0] ram_rdata,
    input  wire        rx_pop,
    input  wire [31:0] tx_data,
    input  wire        tx_valid,

    output wire        ram_en,
    output wire        ram_we,
    output wire [11:0] ram_addr,
    output wire [31:0] ram_wdata,
    output wire        ack,
    output wire        resp,
    output wire [31:0] rdata,
    output wire        cpu_rst,
    output reg  [31:0] rx_data,
    output reg         rx_valid,
    output wire        tx_ready
);

    localparam CTRL   = 32'h00010000,
               STAT   = 32'h00010004,
               PC_R   = 32'h00010008,
               TOS_R  = 32'h0001000C,
               NOS_R  = 32'h00010010,
               TORS_R = 32'h00010014,
               RX_D   = 32'h00010018,
               RX_S   = 32'h0001001C,
               TX_D   = 32'h00010020,
               TX_S   = 32'h00010024;

    reg        run_req, fault, pending, pending_ram;
    reg [31:0] reg_rdata;
    reg        valid;
    reg [31:0] decoded;

    wire halted      = run_req && !host_reset && !rst && cpu_halt;
    wire ram_allowed = !run_req || host_reset || halted;
    wire is_ram      = addr < 32'h00004000;

    assign cpu_rst   = rst || host_reset || !run_req;
    assign ack       = req && !pending && !rst;
    wire   accept    = ack;
    assign resp      = pending;
    assign rdata     = pending_ram ? ram_rdata : reg_rdata;

    assign ram_en    = accept && valid && is_ram;
    assign ram_we    = we;
    assign ram_addr  = addr[13:2];
    assign ram_wdata = wdata;

    assign tx_ready  = accept && valid && !we && addr == TX_D;

    always @(*) begin
        valid   = 1'b0;
        decoded = 32'hBAD0ADD0;

        if (addr[1:0] == 2'b00 && be == 4'hF) begin
            if (is_ram) begin
                valid = ram_allowed;
            end else begin
                case (addr)
                    CTRL: begin
                        valid   = !we || (wdata == 0) ||
                                  (wdata == 1 && !host_reset);
                        decoded = {31'd0, run_req};
                    end
                    STAT: begin
                        valid   = !we;
                        decoded = {28'd0, ram_allowed, fault,
                                   halted, run_req};
                    end
                    PC_R: begin
                        valid   = !we;
                        decoded = pc;
                    end
                    TOS_R: begin
                        valid   = !we;
                        decoded = tos;
                    end
                    NOS_R: begin
                        valid   = !we;
                        decoded = nos;
                    end
                    TORS_R: begin
                        valid   = !we;
                        decoded = tors;
                    end
                    RX_D: begin
                        valid = we && !rx_valid;
                    end
                    RX_S: begin
                        valid   = !we;
                        decoded = {31'd0, !rx_valid};
                    end
                    TX_D: begin
                        valid   = !we && tx_valid;
                        decoded = tx_data;
                    end
                    TX_S: begin
                        valid   = !we;
                        decoded = {31'd0, tx_valid};
                    end
                    default: begin
                    end
                endcase
            end
        end

        if (!valid) decoded = 32'hBAD0ADD0;
    end

    always @(posedge clk) begin
        if (rst) begin
            run_req     <= 0;
            fault       <= 0;
            pending     <= 0;
            pending_ram <= 0;
            reg_rdata   <= 0;
            rx_data     <= 0;
            rx_valid    <= 0;
        end else begin
            pending     <= accept && !we;
            pending_ram <= accept && !we && valid && is_ram;

            if (rx_pop) rx_valid <= 0;

            if (accept) begin
                if (!valid) fault <= 1;
                if (!we)    reg_rdata <= decoded;

                if (valid && we && addr == CTRL) begin
                    run_req <= wdata[0];
                    if (wdata == 0) begin
                        fault    <= 0;
                        rx_valid <= 0;
                    end
                end

                if (valid && we && addr == RX_D) begin
                    rx_data  <= wdata;
                    rx_valid <= 1;
                end
            end

            if (host_reset) begin
                run_req  <= 0;
                rx_valid <= 0;
            end
        end
    end

endmodule