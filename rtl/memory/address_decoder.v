module address_decoder (
    input wire [31:0] address_from_MAR,
    output wire select_mem_type,
    output wire address_valid
);
    assign select_mem_type = address_from_MAR[31:16] == 16'hFFFF;
    assign address_valid = address_from_MAR < 32'h1000 || select_mem_type;
endmodule
