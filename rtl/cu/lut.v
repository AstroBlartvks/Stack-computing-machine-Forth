`default_nettype none

module lut (
    input wire [7:0] opcode,
    input wire MODE,
    input wire [23:0] csr_operand,
    output reg [8:0] MPC_OF_OPCODE
);

    // Системные
    localparam U_NOP     = 9'd5;
    localparam U_HALT    = 9'd6;

    // Стек данных
    localparam U_LIT     = 9'd7;
    localparam U_DUP     = 9'd12;
    localparam U_DROP    = 9'd13;
    localparam U_SWAP    = 9'd15;
    localparam U_OVER    = 9'd16;

    // АЛУ: арифметика
    localparam U_ADD     = 9'd18;
    localparam U_SUB     = 9'd20;
    localparam U_MUL     = 9'd60;
    localparam U_DIV     = 9'd63;
    localparam U_MOD     = 9'd66;

    // АЛУ: сравнения
    localparam U_EQ      = 9'd22;
    localparam U_LT      = 9'd24;
    localparam U_GT      = 9'd26;

    // АЛУ: логика
    localparam U_AND     = 9'd28;
    localparam U_OR      = 9'd30;
    localparam U_INVERT  = 9'd32;
    localparam U_SHL     = 9'd34;
    localparam U_SHR     = 9'd36;
    localparam U_SAR     = 9'd38;

    // Память
    localparam U_LOAD    = 9'd40;
    localparam U_STORE   = 9'd76;

    // Переходы
    localparam U_JMP     = 9'd47;
    localparam U_JZ      = 9'd48;
    localparam U_CALL    = 9'd50;
    localparam U_RET     = 9'd51;
    localparam U_EXECUTE = 9'd53;

    // Стек возврата
    localparam U_TO_R    = 9'd55;
    localparam U_R_FROM  = 9'd57;
    localparam U_R_FETCH = 9'd59;

    // Системные вызовы
    localparam U_ECALL_U   = 9'd69;
    localparam U_MRET      = 9'd70;
    localparam U_CSR_READ  = 9'd71;
    localparam U_CSR_WRITE = 9'd72;
    localparam U_ILLEGAL   = 9'd74;
    localparam U_ECALL_M   = 9'd75;



    always @(*) begin
        case (opcode)

            // Системные
            8'h00: MPC_OF_OPCODE = U_NOP;
            8'h01: MPC_OF_OPCODE = MODE ? U_HALT : U_ILLEGAL;

            // Стек данных
            8'h10: MPC_OF_OPCODE = U_LIT;
            8'h11: MPC_OF_OPCODE = U_DUP;
            8'h12: MPC_OF_OPCODE = U_DROP;
            8'h13: MPC_OF_OPCODE = U_SWAP;
            8'h14: MPC_OF_OPCODE = U_OVER;

            // АЛУ: арифметика
            8'h20: MPC_OF_OPCODE = U_ADD;
            8'h21: MPC_OF_OPCODE = U_SUB;
            8'h22: MPC_OF_OPCODE = U_MUL;
            8'h23: MPC_OF_OPCODE = U_DIV;
            8'h24: MPC_OF_OPCODE = U_MOD;

            // АЛУ: сравнения
            8'h25: MPC_OF_OPCODE = U_EQ;
            8'h26: MPC_OF_OPCODE = U_LT;
            8'h2A: MPC_OF_OPCODE = U_GT;

            // АЛУ: логика
            8'h27: MPC_OF_OPCODE = U_AND;
            8'h28: MPC_OF_OPCODE = U_OR;
            8'h29: MPC_OF_OPCODE = U_INVERT;
            8'h2B: MPC_OF_OPCODE = U_SHL;
            8'h2C: MPC_OF_OPCODE = U_SHR;
            8'h2D: MPC_OF_OPCODE = U_SAR;

            // Память
            8'h32, 8'h33: MPC_OF_OPCODE = U_LOAD;
            8'h34, 8'h35: MPC_OF_OPCODE = U_STORE;
            8'h78, 8'h79: MPC_OF_OPCODE = 9'd85;
            8'h7A, 8'h7B: MPC_OF_OPCODE = 9'd86;
            8'h30: MPC_OF_OPCODE = U_LOAD;
            8'h31: MPC_OF_OPCODE = U_STORE;

            // Переходы
            8'h40: MPC_OF_OPCODE = U_JMP;
            8'h41: MPC_OF_OPCODE = U_JZ;
            8'h42: MPC_OF_OPCODE = U_CALL;
            8'h43: MPC_OF_OPCODE = U_RET;
            8'h44: MPC_OF_OPCODE = U_EXECUTE;

            // Стек возврата
            8'h50: MPC_OF_OPCODE = U_TO_R;
            8'h51: MPC_OF_OPCODE = U_R_FROM;
            8'h52: MPC_OF_OPCODE = U_R_FETCH;

            // Системные вызовы
            8'h60: MPC_OF_OPCODE = MODE ? U_ECALL_M : U_ECALL_U;
            8'h61: MPC_OF_OPCODE = MODE ? U_MRET : U_ILLEGAL;
            8'h62: MPC_OF_OPCODE = (MODE && csr_operand <= 24'd6) ? U_CSR_READ : U_ILLEGAL;
            8'h63: MPC_OF_OPCODE = (MODE && (csr_operand <= 24'd3 || csr_operand == 24'd5)) ? U_CSR_WRITE : U_ILLEGAL;
            8'h70, 8'h71, 8'h72, 8'h73, 8'h74, 8'h75, 8'h76, 8'h77: MPC_OF_OPCODE = 9'd85;
            default: MPC_OF_OPCODE = U_ILLEGAL;

        endcase
    end

endmodule

`default_nettype wire