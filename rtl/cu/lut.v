module LUT (
    input wire [7:0] opcode,
    output reg [8:0] MPC_OF_OPCODE_OF_OPCODE
);
    // сис
    localparam U_NOP     = 9'd0;
    localparam U_HALT    = 9'd0;

    // стек данных
    localparam U_LIT     = 9'd0;
    localparam U_DUP     = 9'd0;
    localparam U_DROP    = 9'd0;
    localparam U_SWAP    = 9'd0;
    localparam U_OVER    = 9'd0;

    // алу арифметика
    localparam U_ADD     = 9'd0;
    localparam U_SUB     = 9'd0;

    // алу сравнения
    localparam U_EQ      = 9'd0;
    localparam U_LT      = 9'd0;
    localparam U_GT      = 9'd0;

    // алу логика
    localparam U_AND     = 9'd0;
    localparam U_OR      = 9'd0;
    localparam U_INVERT  = 9'd0;
    localparam U_SHL     = 9'd0;
    localparam U_SHR     = 9'd0;
    localparam U_SAR     = 9'd0;

    // память
    localparam U_LOAD    = 9'd0;
    localparam U_STORE   = 9'd0;

    // бренчи
    localparam U_JMP     = 9'd0;
    localparam U_JZ      = 9'd0;
    localparam U_CALL    = 9'd0;
    localparam U_RET     = 9'd0;
    localparam U_EXECUTE = 9'd0;

    // стек возврата
    localparam U_TO_R    = 9'd0;
    localparam U_R_FROM  = 9'd0;
    localparam U_R_FETCH = 9'd0;

    always @(*) begin
    case (opcode)

        // сис
        8'h00: MPC_OF_OPCODE = U_NOP;
        8'h01: MPC_OF_OPCODE = U_HALT;

        // стек данных
        8'h10: MPC_OF_OPCODE = U_LIT;
        8'h11: MPC_OF_OPCODE = U_DUP;
        8'h12: MPC_OF_OPCODE = U_DROP;
        8'h13: MPC_OF_OPCODE = U_SWAP;
        8'h14: MPC_OF_OPCODE = U_OVER;

        // алу арифметика
        8'h20: MPC_OF_OPCODE = U_ADD;
        8'h21: MPC_OF_OPCODE = U_SUB;

        // алу сравнения
        8'h25: MPC_OF_OPCODE = U_EQ;
        8'h26: MPC_OF_OPCODE = U_LT;
        8'h2A: MPC_OF_OPCODE = U_GT;

        // алу логика
        8'h27: MPC_OF_OPCODE = U_AND;
        8'h28: MPC_OF_OPCODE = U_OR;
        8'h29: MPC_OF_OPCODE = U_INVERT;
        8'h2B: MPC_OF_OPCODE = U_SHL;
        8'h2C: MPC_OF_OPCODE = U_SHR;
        8'h2D: MPC_OF_OPCODE = U_SAR;

        // память
        8'h30: MPC_OF_OPCODE = U_LOAD;
        8'h31: MPC_OF_OPCODE = U_STORE;

        // бренчи
        8'h40: MPC_OF_OPCODE = U_JMP;
        8'h41: MPC_OF_OPCODE = U_JZ;
        8'h42: MPC_OF_OPCODE = U_CALL;
        8'h43: MPC_OF_OPCODE = U_RET;
        8'h44: MPC_OF_OPCODE = U_EXECUTE;

        // стек возврата
        8'h50: MPC_OF_OPCODE = U_TO_R;
        8'h51: MPC_OF_OPCODE = U_R_FROM;
        8'h52: MPC_OF_OPCODE = U_R_FETCH;

        default: MPC_OF_OPCODE = U_NOP;

    endcase
end
endmodule