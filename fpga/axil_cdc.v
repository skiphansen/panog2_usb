//-----------------------------------------------------------------
// axil_cdc - AXI4-Lite clock domain crossing bridge
//
// Connects an AXI4-Lite master in the s_clk_i domain (the CPU) to an
// AXI4-Lite slave in the asynchronous m_clk_i domain (usbh_host running
// on the 60 MHz ULPI clock).
//
// Only one transaction (read OR write) is in flight at a time, which is
// all a single issue CPU doing register accesses needs.
//
// Each request / response is signalled with a toggle that crosses through
// a 2 flop synchronizer. The payload (address, data, strobes, response)
// is held stable in registers of the sending domain from before the
// toggle changes until the other side acknowledges, so it is only ever
// sampled while stable. Constrain the payload paths with a DATAPATHONLY
// max delay of about one destination clock period (see ulpi_g2.ucf).
//
// Resets (each synchronous to its own clock):
//  - The toggles are never reset (they power up equal), so a reset can't
//    create a phantom transaction.
//  - While m_rst_i is asserted new requests wait; they are issued once
//    the m side leaves reset. So the CPU may touch the slave before its
//    clock is running or while it is held in reset; the access simply
//    stalls until it's back.
//  - A transaction already issued to the slave when m_rst_i asserts is
//    lost by the slave, so it is completed towards the s side with SLVERR.
//  - While s_rst_i is asserted any acks that arrive are absorbed.
//-----------------------------------------------------------------
module axil_cdc
(
    // Slave port (connect to the AXI4-Lite master), s_clk_i domain
     input  wire         s_clk_i
    ,input  wire         s_rst_i
    ,input  wire         s_awvalid_i
    ,input  wire [31:0]  s_awaddr_i
    ,input  wire         s_wvalid_i
    ,input  wire [31:0]  s_wdata_i
    ,input  wire [ 3:0]  s_wstrb_i
    ,input  wire         s_bready_i
    ,input  wire         s_arvalid_i
    ,input  wire [31:0]  s_araddr_i
    ,input  wire         s_rready_i
    ,output wire         s_awready_o
    ,output wire         s_wready_o
    ,output wire         s_bvalid_o
    ,output wire [ 1:0]  s_bresp_o
    ,output wire         s_arready_o
    ,output wire         s_rvalid_o
    ,output wire [31:0]  s_rdata_o
    ,output wire [ 1:0]  s_rresp_o
    ,output wire         s_irq_o

    // Master port (connect to the AXI4-Lite slave), m_clk_i domain
    ,input  wire         m_clk_i
    ,input  wire         m_rst_i
    ,output wire         m_awvalid_o
    ,output wire [31:0]  m_awaddr_o
    ,output wire         m_wvalid_o
    ,output wire [31:0]  m_wdata_o
    ,output wire [ 3:0]  m_wstrb_o
    ,output wire         m_bready_o
    ,output wire         m_arvalid_o
    ,output wire [31:0]  m_araddr_o
    ,output wire         m_rready_o
    ,input  wire         m_awready_i
    ,input  wire         m_wready_i
    ,input  wire         m_bvalid_i
    ,input  wire [ 1:0]  m_bresp_i
    ,input  wire         m_arready_i
    ,input  wire         m_rvalid_i
    ,input  wire [31:0]  m_rdata_i
    ,input  wire [ 1:0]  m_rresp_i
    ,input  wire         m_irq_i
);

localparam RESP_SLVERR = 2'b10;

//-----------------------------------------------------------------
// Cross domain toggles (never reset)
//-----------------------------------------------------------------
reg wr_req_tgl_q = 1'b0;    // s -> m
reg rd_req_tgl_q = 1'b0;    // s -> m
reg wr_ack_tgl_q = 1'b0;    // m -> s
reg rd_ack_tgl_q = 1'b0;    // m -> s

//-----------------------------------------------------------------
// s_clk_i domain
//-----------------------------------------------------------------
// Payload towards the m side, stable while a request is outstanding
reg [31:0] s_awaddr_q = 32'b0;
reg [31:0] s_wdata_q  = 32'b0;
reg [ 3:0] s_wstrb_q  = 4'b0;
reg [31:0] s_araddr_q = 32'b0;

reg        s_aw_q      = 1'b0;  // write address captured
reg        s_w_q       = 1'b0;  // write data captured
reg        s_wr_busy_q = 1'b0;  // write request sent, waiting for ack
reg        s_bvalid_q  = 1'b0;
reg [ 1:0] s_bresp_q   = 2'b0;

reg        s_rd_busy_q = 1'b0;  // read request sent, waiting for ack
reg        s_rvalid_q  = 1'b0;
reg [31:0] s_rdata_q   = 32'b0;
reg [ 1:0] s_rresp_q   = 2'b0;

(* ASYNC_REG = "TRUE" *) reg [1:0] s_wr_ack_sync_q = 2'b0;
(* ASYNC_REG = "TRUE" *) reg [1:0] s_rd_ack_sync_q = 2'b0;
(* ASYNC_REG = "TRUE" *) reg [1:0] s_irq_sync_q    = 2'b0;
reg        s_wr_ack_last_q = 1'b0;
reg        s_rd_ack_last_q = 1'b0;

wire s_wr_ack_w = s_wr_ack_sync_q[1] ^ s_wr_ack_last_q;
wire s_rd_ack_w = s_rd_ack_sync_q[1] ^ s_rd_ack_last_q;

wire s_wr_active_w = s_aw_q | s_w_q | s_wr_busy_q | s_bvalid_q;
wire s_rd_active_w = s_rd_busy_q | s_rvalid_q;

// Reads and writes are serialized; a write wins if both arrive together.
assign s_awready_o = ~s_rst_i & ~s_aw_q & ~s_wr_busy_q & ~s_bvalid_q & ~s_rd_active_w;
assign s_wready_o  = ~s_rst_i & ~s_w_q  & ~s_wr_busy_q & ~s_bvalid_q & ~s_rd_active_w;
assign s_arready_o = ~s_rst_i & ~s_rd_active_w & ~s_wr_active_w &
                     ~s_awvalid_i & ~s_wvalid_i;

always @(posedge s_clk_i)
begin
    s_wr_ack_sync_q <= {s_wr_ack_sync_q[0], wr_ack_tgl_q};
    s_rd_ack_sync_q <= {s_rd_ack_sync_q[0], rd_ack_tgl_q};
    s_irq_sync_q    <= {s_irq_sync_q[0], m_irq_i};
end

always @(posedge s_clk_i)
if (s_rst_i)
begin
    s_aw_q          <= 1'b0;
    s_w_q           <= 1'b0;
    s_wr_busy_q     <= 1'b0;
    s_bvalid_q      <= 1'b0;
    s_rd_busy_q     <= 1'b0;
    s_rvalid_q      <= 1'b0;
    // absorb any acks that arrive while in reset
    s_wr_ack_last_q <= s_wr_ack_sync_q[1];
    s_rd_ack_last_q <= s_rd_ack_sync_q[1];
end
else
begin
    //---------------------------------------------------------
    // Write
    //---------------------------------------------------------
    if (s_awvalid_i && s_awready_o)
    begin
        s_aw_q     <= 1'b1;
        s_awaddr_q <= s_awaddr_i;
    end

    if (s_wvalid_i && s_wready_o)
    begin
        s_w_q     <= 1'b1;
        s_wdata_q <= s_wdata_i;
        s_wstrb_q <= s_wstrb_i;
    end

    // Both halves held: hand the write to the m side
    if (s_aw_q && s_w_q && !s_wr_busy_q && !s_bvalid_q)
    begin
        s_wr_busy_q  <= 1'b1;
        wr_req_tgl_q <= ~wr_req_tgl_q;
    end

    // Always consume an ack; only one expected while busy
    if (s_wr_ack_w)
        s_wr_ack_last_q <= s_wr_ack_sync_q[1];

    if (s_wr_busy_q && s_wr_ack_w)
    begin
        s_wr_busy_q     <= 1'b0;
        s_aw_q          <= 1'b0;
        s_w_q           <= 1'b0;
        s_bvalid_q      <= 1'b1;
        s_bresp_q       <= m_bresp_q;   // stable, held by the m side
    end

    if (s_bvalid_q && s_bready_i)
        s_bvalid_q <= 1'b0;

    //---------------------------------------------------------
    // Read
    //---------------------------------------------------------
    if (s_arvalid_i && s_arready_o)
    begin
        s_araddr_q   <= s_araddr_i;
        s_rd_busy_q  <= 1'b1;
        rd_req_tgl_q <= ~rd_req_tgl_q;
    end

    if (s_rd_ack_w)
        s_rd_ack_last_q <= s_rd_ack_sync_q[1];

    if (s_rd_busy_q && s_rd_ack_w)
    begin
        s_rd_busy_q     <= 1'b0;
        s_rvalid_q      <= 1'b1;
        s_rdata_q       <= m_rdata_q;   // stable, held by the m side
        s_rresp_q       <= m_rresp_q;
    end

    if (s_rvalid_q && s_rready_i)
        s_rvalid_q <= 1'b0;
end

assign s_bvalid_o = s_bvalid_q;
assign s_bresp_o  = s_bresp_q;
assign s_rvalid_o = s_rvalid_q;
assign s_rdata_o  = s_rdata_q;
assign s_rresp_o  = s_rresp_q;
assign s_irq_o    = s_irq_sync_q[1];

//-----------------------------------------------------------------
// m_clk_i domain
//-----------------------------------------------------------------
(* ASYNC_REG = "TRUE" *) reg [1:0] m_wr_req_sync_q = 2'b0;
(* ASYNC_REG = "TRUE" *) reg [1:0] m_rd_req_sync_q = 2'b0;
reg        m_wr_req_last_q = 1'b0;
reg        m_rd_req_last_q = 1'b0;

reg        m_wr_active_q = 1'b0;
reg        m_awvalid_q   = 1'b0;
reg        m_wvalid_q    = 1'b0;
reg [ 1:0] m_bresp_q     = 2'b0;

reg        m_rd_active_q = 1'b0;
reg        m_arvalid_q   = 1'b0;
reg [31:0] m_rdata_q     = 32'b0;
reg [ 1:0] m_rresp_q     = 2'b0;

wire m_wr_req_w = m_wr_req_sync_q[1] ^ m_wr_req_last_q;
wire m_rd_req_w = m_rd_req_sync_q[1] ^ m_rd_req_last_q;

always @(posedge m_clk_i)
begin
    m_wr_req_sync_q <= {m_wr_req_sync_q[0], wr_req_tgl_q};
    m_rd_req_sync_q <= {m_rd_req_sync_q[0], rd_req_tgl_q};
end

always @(posedge m_clk_i)
if (m_rst_i)
begin
    m_awvalid_q     <= 1'b0;
    m_wvalid_q      <= 1'b0;
    m_arvalid_q     <= 1'b0;

    // Requests not yet issued stay pending (m_*_req_last_q untouched).
    // Fail an issued one, the slave has dropped it.
    if (m_wr_active_q)
    begin
        m_wr_active_q <= 1'b0;
        m_bresp_q    <= RESP_SLVERR;
        wr_ack_tgl_q <= ~wr_ack_tgl_q;
    end

    if (m_rd_active_q)
    begin
        m_rd_active_q <= 1'b0;
        m_rdata_q    <= 32'b0;
        m_rresp_q    <= RESP_SLVERR;
        rd_ack_tgl_q <= ~rd_ack_tgl_q;
    end
end
else
begin
    //---------------------------------------------------------
    // Write
    //---------------------------------------------------------
    if (!m_wr_active_q && m_wr_req_w)
    begin
        m_wr_req_last_q <= m_wr_req_sync_q[1];
        m_wr_active_q   <= 1'b1;
        m_awvalid_q     <= 1'b1;
        m_wvalid_q      <= 1'b1;
    end

    if (m_awvalid_q && m_awready_i)
        m_awvalid_q <= 1'b0;

    if (m_wvalid_q && m_wready_i)
        m_wvalid_q <= 1'b0;

    if (m_bready_o && m_bvalid_i)
    begin
        m_wr_active_q <= 1'b0;
        m_bresp_q     <= m_bresp_i;
        wr_ack_tgl_q  <= ~wr_ack_tgl_q;
    end

    //---------------------------------------------------------
    // Read
    //---------------------------------------------------------
    if (!m_rd_active_q && m_rd_req_w)
    begin
        m_rd_req_last_q <= m_rd_req_sync_q[1];
        m_rd_active_q   <= 1'b1;
        m_arvalid_q     <= 1'b1;
    end

    if (m_arvalid_q && m_arready_i)
        m_arvalid_q <= 1'b0;

    if (m_rready_o && m_rvalid_i)
    begin
        m_rd_active_q <= 1'b0;
        m_rdata_q     <= m_rdata_i;
        m_rresp_q     <= m_rresp_i;
        rd_ack_tgl_q  <= ~rd_ack_tgl_q;
    end
end

assign m_awvalid_o = m_awvalid_q;
assign m_awaddr_o  = s_awaddr_q;    // held stable by the s side
assign m_wvalid_o  = m_wvalid_q;
assign m_wdata_o   = s_wdata_q;
assign m_wstrb_o   = s_wstrb_q;
assign m_bready_o  = m_wr_active_q & ~m_awvalid_q & ~m_wvalid_q;
assign m_arvalid_o = m_arvalid_q;
assign m_araddr_o  = s_araddr_q;
assign m_rready_o  = m_rd_active_q & ~m_arvalid_q;

endmodule
