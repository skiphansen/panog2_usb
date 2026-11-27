//-----------------------------------------------------------------
// axil_err_slave - AXI4-Lite slave for unused address ranges.
// Accepts every access and answers it with SLVERR (reads return 0),
// so a stray access can't hang the CPU.
//-----------------------------------------------------------------
module axil_err_slave
(
     input  wire         clk_i
    ,input  wire         rst_i
    ,input  wire         cfg_awvalid_i
    ,input  wire         cfg_wvalid_i
    ,input  wire         cfg_bready_i
    ,input  wire         cfg_arvalid_i
    ,input  wire         cfg_rready_i
    ,output wire         cfg_awready_o
    ,output wire         cfg_wready_o
    ,output wire         cfg_bvalid_o
    ,output wire [ 1:0]  cfg_bresp_o
    ,output wire         cfg_arready_o
    ,output wire         cfg_rvalid_o
    ,output wire [31:0]  cfg_rdata_o
    ,output wire [ 1:0]  cfg_rresp_o
    ,output wire         irq_o
);

reg aw_q     = 1'b0;
reg w_q      = 1'b0;
reg bvalid_q = 1'b0;
reg rvalid_q = 1'b0;

assign cfg_awready_o = ~aw_q & ~bvalid_q;
assign cfg_wready_o  = ~w_q  & ~bvalid_q;
assign cfg_arready_o = ~rvalid_q;

wire aw_w = aw_q | (cfg_awvalid_i & cfg_awready_o);
wire w_w  = w_q  | (cfg_wvalid_i  & cfg_wready_o);

always @(posedge clk_i or posedge rst_i)
if (rst_i)
begin
    aw_q     <= 1'b0;
    w_q      <= 1'b0;
    bvalid_q <= 1'b0;
    rvalid_q <= 1'b0;
end
else
begin
    if (bvalid_q)
    begin
        if (cfg_bready_i)
            bvalid_q <= 1'b0;
    end
    else if (aw_w && w_w)
    begin
        bvalid_q <= 1'b1;
        aw_q     <= 1'b0;
        w_q      <= 1'b0;
    end
    else
    begin
        aw_q <= aw_w;
        w_q  <= w_w;
    end

    if (rvalid_q)
    begin
        if (cfg_rready_i)
            rvalid_q <= 1'b0;
    end
    else if (cfg_arvalid_i)
        rvalid_q <= 1'b1;
end

assign cfg_bvalid_o = bvalid_q;
assign cfg_bresp_o  = 2'b10;
assign cfg_rvalid_o = rvalid_q;
assign cfg_rdata_o  = 32'b0;
assign cfg_rresp_o  = 2'b10;
assign irq_o        = 1'b0;

endmodule
