module address_decoder (
    input wire [31:0] address_from_MAR,
    output wire select_mem_type,
    output wire select_sdram,
    output wire address_valid
);
    assign select_mem_type = address_from_MAR[31:16] == 16'hFFFF;
`ifdef SDRAM_SIM
    assign select_sdram = address_from_MAR >= 32'h1000 &&
                          address_from_MAR < 32'h201000;
`else
    assign select_sdram = 1'b0;
`endif
    assign address_valid = address_from_MAR < 32'h1000 || select_sdram || select_mem_type;
endmodule
