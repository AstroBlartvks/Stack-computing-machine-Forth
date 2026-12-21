module address_decoder (
    input wire [31:0] address_from_MAR,
    output wire select_mem_type,
    output wire address_valid
);
    localparam MMIO_START = 32'h00000FE0;
    localparam MMIO_END   = 32'h00000FFF;

    assign address_valid = (address_from_MAR <= MMIO_END);
    assign select_mem_type = address_valid && (address_from_MAR >= MMIO_START);
endmodule