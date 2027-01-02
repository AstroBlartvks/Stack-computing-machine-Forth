
module io_arbiter(
    input wire clk,rst,
    input wire [2:0] requests, writes,
    input wire [62:0] addresses,
    input wire [95:0] values,
    output wire [2:0] ack,
    output wire req,we,
    output wire [20:0] addr,
    output wire [31:0] wdata,
    input wire done,
    output wire cpu_selected
);
    reg [1:0] owner, turn, choice;
    reg active;
    always @* begin
        case (turn)
            0: choice = requests[0] ? 0 : requests[1] ? 1 : 2;
            1: choice = requests[1] ? 1 : requests[2] ? 2 : 0;
            default: choice = requests[2] ? 2 : requests[0] ? 0 : 1;
        endcase
    end
    assign cpu_selected = active && owner == 0;
    assign req = active;
    assign we = writes[owner];
    assign addr = addresses[owner*21 +: 21];
    assign wdata = values[owner*32 +: 32];
    assign ack = active && done ? 3'b001 << owner : 0;
    always @(posedge clk) begin
        if (rst) begin
            owner <= 0;
            turn <= 0;
            active <= 0;
        end else if (active && done) begin
            active <= 0;
            turn <= owner == 2 ? 0 : owner + 1'b1;
        end else if (!active && !done && |requests) begin
            active <= 1;
            owner <= choice;
        end
    end
endmodule

