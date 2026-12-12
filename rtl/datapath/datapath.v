`default_nettype none

module datapath (
    input wire clk,
    input wire rst,

    input wire [3:0] alu_op,

    input wire latchNOS,
    input wire [1:0] NosSel,

    input wire latchTOS,
    input wire [1:0] TosSel,


    input wire DStackPush,
    input wire DStackPop,
    input wire RStackPush,
    input wire RStackPop
);
    reg [31:0] TOS;
    wire [31:0] tos_next;

    reg [31:0] MDR;

    reg [31:0] NOS;
    wire [31:0] nos_next;
    wire [31:0] dstack_to_nos;

    reg [31:0] TORS;
    wire [31:0] rstack_to_tors;

    wire [31:0] alu_to_mux_TosSel;
    wire alu_carry;

    alu u_alu (
        .a(NOS),
        .b(TOS),
        .alu_op(alu_op),
        .result(alu_to_mux_TosSel),
        .carry_out(alu_carry)
    );

    datastack u_datastack (
        .FROM_NOS(NOS),
        .DStackPush(DStackPush),
        .DStackPop(DStackPop),
        .clk(clk),
        .rst(rst),
        .TO_NOS(dstack_to_nos)
    );

    returnstack u_returnstack (
        .FROM_TORS(TORS),
        .RStackPush(RStackPush),
        .RStackPop(RStackPop),
        .clk(clk),
        .rst(rst),
        .TO_TORS(rstack_to_tors)
    );

    mux4 #(
        .WIDTH(32)
    ) u_nos_mux (
        .A(TOS),
        .B(MDR),
        .C(dstack_to_nos),
        .D(32'd0),
        .SEL(NosSel),
        .Y(nos_next)
    );

    mux4 #(
        .WIDTH(32)
    ) u_tos_mux (
        .A(alu_to_mux_TosSel),
        .B(MDR),
        .C(NOS),
        .D(TORS),
        .SEL(TosSel),
        .Y(tos_next)
    );

    always @(posedge clk) begin
        if (rst) begin
            TOS <= 32'd0;
            NOS <= 32'd0;
        end else begin
            if (latchTOS)
                TOS <= tos_next;

            if (latchNOS)
                NOS <= nos_next;
        end
    end

endmodule

`default_nettype wire