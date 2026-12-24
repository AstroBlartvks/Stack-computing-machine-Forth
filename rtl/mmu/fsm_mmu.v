`default_nettype none


module fsm_mmu (
    input wire clk, rst, req, en, user, page_type, inv, ready,
    input wire [1:0] op,
    input wire physical_ok, va_ok, hit, valid, leaf, allow, table_ok, target_ok,
    output wire start, load, inc, pte_we, fill, flush,
    output wire [1:0] init,
    output reg src, base,
    output reg [1:0] sel,
    output wire rd, wr, stall, fault,
    output wire [3:0] code
);
    localparam IDLE=3'd0, LOOKUP=3'd1, WALK=3'd2, CAPTURE=3'd3,
               CHECK=3'd4, RIGHTS=3'd5, ACCESS=3'd6;
    reg [2:0] state, next_state;
    reg reject, issue;
    wire translate = user && en;
    assign start = !rst && state == IDLE && req && translate && !inv;
    assign load = start;
    assign init = page_type ? 2'd0 : 2'd3;
    assign inc = state == CHECK && valid && !leaf;
    assign pte_we = state == CAPTURE;
    assign flush = rst || inv;
    assign fill = state == RIGHTS && src && allow && target_ok && !flush;
    assign fault = !rst && reject;
    assign code = !fault ? 4'd0 : op == 0 ? 4'd12 : op == 1 ? 4'd13 : 4'd15;
    wire write_op = (op == 2'd2) && state != WALK;
    assign rd = !rst && issue && !write_op;
    assign wr = !rst && issue && write_op;
    assign stall = !rst && (state != IDLE || req) && !fault && !(issue && ready && state != WALK);

    always @* begin
        next_state = state;
        reject = 1'b0;
        issue = 1'b0;
        sel = 2'd0;
        case (state)
            IDLE: if (req) begin
                if (!translate) begin
                    issue = physical_ok;
                    reject = !physical_ok;
                end
            end
            LOOKUP: begin
                if (!va_ok || op == 2'b11)
                    reject = 1'b1;
                else
                    next_state = hit ? RIGHTS : WALK;
            end
            WALK: begin
                sel = 2'd2;
                if (!table_ok)
                    reject = 1'b1;
                else begin
                    issue = 1'b1;
                    if (ready)
                        next_state = CAPTURE;
                end
            end
            CAPTURE: next_state = CHECK;
            CHECK: begin
                if (!valid)
                    reject = 1'b1;
                else
                    next_state = leaf ? RIGHTS : WALK;
            end
            RIGHTS: begin
                if (!allow || !target_ok)
                    reject = 1'b1;
                else
                    next_state = ACCESS;
            end
            ACCESS: begin
                sel = 2'd1;
                issue = 1'b1;
                if (ready)
                    next_state = IDLE;
            end
            default: reject = 1'b1;
        endcase
        if (reject)
            next_state = IDLE;
    end

    always @(posedge clk) begin
        if (rst || start) begin
            state <= rst ? IDLE : LOOKUP;
            base <= 1'b0;
            src <= 1'b0;
        end else begin
            state <= next_state;
            if (inc)
                base <= 1'b1;
            if (state == CHECK && valid && leaf)
                src <= 1'b1;
        end
    end
endmodule
`default_nettype wire
