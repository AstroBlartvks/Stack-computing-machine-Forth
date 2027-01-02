module io_subsystem #(parameter MEMORY_PRESENT = 1)(
    input wire clk, rst,
    input wire mm_wr, mm_rd,
    input wire [5:0] mm_addr,
    input wire [31:0] mm_wdata,
    output wire [31:0] mm_rdata,
    output wire [1:0] irq,
    output wire [1:0] sck, cs_n, dc, mosi,
    input wire [1:0] miso,
    input wire cpu_req, cpu_we,
    input wire [20:0] cpu_addr,
    input wire [31:0] cpu_wdata,
    output wire cpu_done,
    output wire [31:0] cpu_rdata,
    output wire mem_req,mem_we,
    output wire [20:0] mem_addr,
    output wire [31:0] mem_wdata,
    input wire mem_done,
    input wire [31:0] mem_rdata,
    output wire cpu_selected
);
    wire [31:0] dma_data[0:1], spi_data[0:1], value[0:1];
    wire [20:0] address[0:1];
    wire [1:0] req,we;
    wire [2:0] ack;
    assign mm_rdata = mm_addr[5] ? spi_data[mm_addr[4]] : dma_data[mm_addr[4]];
    assign cpu_done = ack[0];
    assign cpu_rdata = mem_rdata;
    io_arbiter arb(clk,rst,{req,cpu_req},{we,cpu_we},
        {address[1],address[0],cpu_addr},{value[1],value[0],cpu_wdata},
        ack,mem_req,mem_we,mem_addr,mem_wdata,mem_done,cpu_selected);
    genvar i;
    generate for (i=0;i<2;i=i+1) begin: channel
        wire selected = mm_addr[4] == (i == 1);
        wire spi_sel = selected && mm_addr[5];
        wire locked, tx_ready,rx_valid,idle,tx_push,rx_pop;
        wire [7:0] tx_byte,rx_byte;
        io_dma #(.MEMORY_PRESENT(MEMORY_PRESENT)) dma(clk,rst,mm_wr && selected && !mm_addr[5],mm_addr[3:0],
            mm_wdata,dma_data[i],irq[i],locked,req[i],we[i],address[i],
            value[i],ack[i+1],mem_rdata,tx_ready,rx_valid,idle,
            tx_push,rx_pop,tx_byte,rx_byte);
        io_spi spi(clk,rst,mm_wr && spi_sel,mm_rd && spi_sel,mm_addr[3:0],
            mm_wdata,spi_data[i],locked,tx_push,rx_pop,tx_byte,rx_byte,
            tx_ready,rx_valid,idle,sck[i],cs_n[i],dc[i],mosi[i],miso[i]);
    end endgenerate
endmodule

