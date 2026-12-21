module extTo32 (
    input wire [23:0] data_in,
    output wire [31:0] data_out
);
    assign data_out = {{8{data_in[23]}}, data_in};
endmodule