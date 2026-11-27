//-----------------------------------------------------------------
// Self checking testbench for fpga/axil_cdc.v
//
// Defines:
//   S_HALF / M_HALF  half periods in ns of the s (CPU) and m (USB) clocks
//   SEED             random seed
//   NTRANS           number of random transactions
//-----------------------------------------------------------------
`timescale 1ns/1ps

`ifndef S_HALF
 `define S_HALF 10.4     // 48.077 MHz
`endif
`ifndef M_HALF
 `define M_HALF 8.333    // 60 MHz
`endif
`ifndef SEED
 `define SEED 1
`endif
`ifndef NTRANS
 `define NTRANS 2000
`endif

module tb_axil_cdc;

integer seed = `SEED;
integer errors = 0;

//-----------------------------------------------------------------
// Clocks / resets
//-----------------------------------------------------------------
reg s_clk = 0;
reg m_clk = 0;
always #(`S_HALF) s_clk = ~s_clk;
initial begin
    // random phase offset between the domains
    #((`SEED % 7) * 1.3);
    forever #(`M_HALF) m_clk = ~m_clk;
end

reg s_rst = 1;
reg m_rst = 1;

//-----------------------------------------------------------------
// DUT
//-----------------------------------------------------------------
reg         s_awvalid = 0;
reg  [31:0] s_awaddr  = 0;
reg         s_wvalid  = 0;
reg  [31:0] s_wdata   = 0;
reg  [ 3:0] s_wstrb   = 0;
reg         s_bready  = 0;
reg         s_arvalid = 0;
reg  [31:0] s_araddr  = 0;
reg         s_rready  = 0;
wire        s_awready, s_wready, s_bvalid, s_arready, s_rvalid, s_irq;
wire [ 1:0] s_bresp, s_rresp;
wire [31:0] s_rdata;

wire        m_awvalid, m_wvalid, m_bready, m_arvalid, m_rready;
wire [31:0] m_awaddr, m_wdata, m_araddr;
wire [ 3:0] m_wstrb;
reg         m_awready = 0, m_wready = 0, m_bvalid = 0, m_arready = 0, m_rvalid = 0;
reg  [ 1:0] m_bresp = 0, m_rresp = 0;
reg  [31:0] m_rdata = 0;
reg         m_irq = 0;

axil_cdc u_dut
(
     .s_clk_i(s_clk), .s_rst_i(s_rst)
    ,.s_awvalid_i(s_awvalid), .s_awaddr_i(s_awaddr)
    ,.s_wvalid_i(s_wvalid), .s_wdata_i(s_wdata), .s_wstrb_i(s_wstrb)
    ,.s_bready_i(s_bready)
    ,.s_arvalid_i(s_arvalid), .s_araddr_i(s_araddr), .s_rready_i(s_rready)
    ,.s_awready_o(s_awready), .s_wready_o(s_wready)
    ,.s_bvalid_o(s_bvalid), .s_bresp_o(s_bresp)
    ,.s_arready_o(s_arready), .s_rvalid_o(s_rvalid)
    ,.s_rdata_o(s_rdata), .s_rresp_o(s_rresp)
    ,.s_irq_o(s_irq)

    ,.m_clk_i(m_clk), .m_rst_i(m_rst)
    ,.m_awvalid_o(m_awvalid), .m_awaddr_o(m_awaddr)
    ,.m_wvalid_o(m_wvalid), .m_wdata_o(m_wdata), .m_wstrb_o(m_wstrb)
    ,.m_bready_o(m_bready)
    ,.m_arvalid_o(m_arvalid), .m_araddr_o(m_araddr), .m_rready_o(m_rready)
    ,.m_awready_i(m_awready), .m_wready_i(m_wready)
    ,.m_bvalid_i(m_bvalid), .m_bresp_i(m_bresp)
    ,.m_arready_i(m_arready), .m_rvalid_i(m_rvalid)
    ,.m_rdata_i(m_rdata), .m_rresp_i(m_rresp)
    ,.m_irq_i(m_irq)
);

//-----------------------------------------------------------------
// m side: AXI4-Lite slave model with random stalls
//   16 registers at addr[5:2]; addr[6] set => SLVERR, no write
//   hang = 1 => never accepts anything
//-----------------------------------------------------------------
reg  [31:0] mem [0:15];
reg         hang = 0;
integer     i;
integer     m_writes = 0;
integer     m_reads  = 0;

reg         got_aw = 0, got_w = 0;
reg  [31:0] aw_addr_l, w_data_l;
reg  [ 3:0] w_strb_l;
integer     b_delay = 0, r_delay = 0;
reg         r_pending = 0;
reg  [31:0] ar_addr_l;

initial for (i = 0; i < 16; i = i + 1) mem[i] = 32'hdead0000 + i;

function [31:0] merge(input [31:0] old, input [31:0] d, input [3:0] strb);
    merge = { strb[3] ? d[31:24] : old[31:24],
              strb[2] ? d[23:16] : old[23:16],
              strb[1] ? d[15: 8] : old[15: 8],
              strb[0] ? d[ 7: 0] : old[ 7: 0] };
endfunction

always @(posedge m_clk)
if (m_rst)
begin
    m_awready <= 0; m_wready <= 0; m_bvalid <= 0;
    m_arready <= 0; m_rvalid <= 0;
    got_aw <= 0; got_w <= 0; r_pending <= 0;
end
else
begin
    // random readies (only meaningful while the channel is free)
    m_awready <= !hang && !got_aw && !m_bvalid && ($random(seed) & 1);
    m_wready  <= !hang && !got_w  && !m_bvalid && ($random(seed) & 1);
    m_arready <= !hang && !r_pending && !m_rvalid && ($random(seed) & 1);

    if (m_awvalid && m_awready) begin got_aw <= 1; aw_addr_l <= m_awaddr; m_awready <= 0; end
    if (m_wvalid  && m_wready)  begin got_w  <= 1; w_data_l <= m_wdata; w_strb_l <= m_wstrb; m_wready <= 0; end

    if (got_aw && got_w && !m_bvalid)
    begin
        if (b_delay == 0)
        begin
            m_bvalid <= 1;
            if (aw_addr_l[6])
                m_bresp <= 2'b10;
            else
            begin
                m_bresp <= 2'b00;
                mem[aw_addr_l[5:2]] <= merge(mem[aw_addr_l[5:2]], w_data_l, w_strb_l);
            end
            got_aw <= 0; got_w <= 0;
            m_writes = m_writes + 1;
            b_delay  = $random(seed) & 3;
        end
        else
            b_delay = b_delay - 1;
    end

    if (m_bvalid && m_bready) begin m_bvalid <= 0; m_bresp <= $random(seed); end

    if (m_arvalid && m_arready) begin r_pending <= 1; ar_addr_l <= m_araddr; m_arready <= 0; end

    if (r_pending && !m_rvalid)
    begin
        if (r_delay == 0)
        begin
            m_rvalid  <= 1;
            m_rdata   <= mem[ar_addr_l[5:2]];
            m_rresp   <= ar_addr_l[6] ? 2'b10 : 2'b00;
            r_pending <= 0;
            m_reads   = m_reads + 1;
            r_delay   = $random(seed) & 3;
        end
        else
            r_delay = r_delay - 1;
    end

    // garbage on the payload outside the handshake
    if (m_rvalid && m_rready) begin m_rvalid <= 0; m_rdata <= $random(seed); m_rresp <= $random(seed); end
end

//-----------------------------------------------------------------
// m side protocol checks: valid held until ready, payload stable
//-----------------------------------------------------------------
reg        p_awvalid = 0, p_awready = 0, p_wvalid = 0, p_wready = 0, p_arvalid = 0, p_arready = 0;
reg [31:0] p_awaddr, p_wdata, p_araddr;

always @(posedge m_clk)
begin
    if (!m_rst)
    begin
        if (p_awvalid && !p_awready && (!m_awvalid || m_awaddr !== p_awaddr))
            begin $display("ERROR %t: m_awvalid/addr changed before ready", $time); errors = errors + 1; end
        if (p_wvalid && !p_wready && (!m_wvalid || m_wdata !== p_wdata))
            begin $display("ERROR %t: m_wvalid/data changed before ready", $time); errors = errors + 1; end
        if (p_arvalid && !p_arready && (!m_arvalid || m_araddr !== p_araddr))
            begin $display("ERROR %t: m_arvalid/addr changed before ready", $time); errors = errors + 1; end
    end
    p_awvalid <= m_awvalid & ~m_rst; p_awready <= m_awready; p_awaddr <= m_awaddr;
    p_wvalid  <= m_wvalid  & ~m_rst; p_wready  <= m_wready;  p_wdata  <= m_wdata;
    p_arvalid <= m_arvalid & ~m_rst; p_arready <= m_arready; p_araddr <= m_araddr;
end

//-----------------------------------------------------------------
// s side driver
//-----------------------------------------------------------------
reg  [31:0] ref_mem [0:15];
integer     s_writes = 0;
integer     s_reads  = 0;

task s_idle(input integer n);
    integer k;
    for (k = 0; k < n; k = k + 1) @(posedge s_clk);
endtask

task s_write(input [31:0] addr, input [31:0] data, input [3:0] strb, input [1:0] exp_resp);
    integer order, t;
    reg aw_done, w_done;
    begin
        order   = $random(seed) & 3;   // 0: together, 1: AW first, 2: W first, 3: AW, gap, W
        aw_done = 0; w_done = 0;
        @(negedge s_clk);
        if (order != 2) begin s_awvalid = 1; s_awaddr = addr; end
        if (order == 0 || order == 2) begin s_wvalid = 1; s_wdata = data; s_wstrb = strb; end
        t = 0;
        while (!(aw_done && w_done))
        begin
            @(posedge s_clk);
            if (s_awvalid && s_awready) aw_done = 1;
            if (s_wvalid  && s_wready)  w_done  = 1;
            @(negedge s_clk);
            if (aw_done) s_awvalid = 0;
            if (w_done)  s_wvalid  = 0;
            if (!aw_done && !s_awvalid && (w_done || order == 2)) begin s_awvalid = 1; s_awaddr = addr; end
            if (!w_done && !s_wvalid && (aw_done || order == 1 || (order == 3 && t > 2)))
                begin s_wvalid = 1; s_wdata = data; s_wstrb = strb; end
            t = t + 1;
            if (t > 10000) begin $display("ERROR %t: write addr/data timeout", $time); errors = errors + 1; disable s_write; end
        end
        // B channel with random bready stalls
        t = 0;
        begin : wait_0
        forever
        begin
            s_bready = $random(seed) & 1;
            @(posedge s_clk);
            if (s_bvalid && s_bready) disable wait_0;
            @(negedge s_clk);
            t = t + 1;
            if (t > 10000) begin $display("ERROR %t: bvalid timeout", $time); errors = errors + 1; disable s_write; end
        end
        end
        if (s_bresp !== exp_resp)
            begin $display("ERROR %t: write %h bresp %b expected %b", $time, addr, s_bresp, exp_resp); errors = errors + 1; end
        @(negedge s_clk);
        s_bready = 0;
        s_writes = s_writes + 1;
    end
endtask

task s_read(input [31:0] addr, input [31:0] exp_data, input [1:0] exp_resp);
    integer t;
    begin
        @(negedge s_clk);
        s_arvalid = 1; s_araddr = addr;
        t = 0;
        begin : wait_1
        forever
        begin
            @(posedge s_clk);
            if (s_arready) disable wait_1;
            t = t + 1;
            if (t > 10000) begin $display("ERROR %t: arready timeout", $time); errors = errors + 1; disable s_read; end
        end
        end
        @(negedge s_clk);
        s_arvalid = 0;
        t = 0;
        begin : wait_2
        forever
        begin
            s_rready = $random(seed) & 1;
            @(posedge s_clk);
            if (s_rvalid && s_rready) disable wait_2;
            @(negedge s_clk);
            t = t + 1;
            if (t > 10000) begin $display("ERROR %t: rvalid timeout", $time); errors = errors + 1; disable s_read; end
        end
        end
        if (s_rresp !== exp_resp || (exp_resp == 2'b00 && s_rdata !== exp_data))
            begin $display("ERROR %t: read %h got %h/%b expected %h/%b", $time, addr, s_rdata, s_rresp, exp_data, exp_resp); errors = errors + 1; end
        @(negedge s_clk);
        s_rready = 0;
        s_reads = s_reads + 1;
    end
endtask

// random transaction against the reference model
task s_random;
    reg [31:0] addr, data;
    reg [3:0]  strb;
    reg [3:0]  idx;
    reg        err;
    begin
        err  = (($random(seed) & 15) == 0);
        idx  = $random(seed);
        addr = {25'b0, err, idx, 2'b00};
        if ($random(seed) & 1)
        begin
            data = $random(seed);
            strb = $random(seed);
            s_write(addr, data, strb, err ? 2'b10 : 2'b00);
            if (!err) ref_mem[addr[5:2]] = merge(ref_mem[addr[5:2]], data, strb);
        end
        else
            s_read(addr, ref_mem[addr[5:2]], err ? 2'b10 : 2'b00);
        s_idle($random(seed) & 3);
    end
endtask

//-----------------------------------------------------------------
// Test sequence
//-----------------------------------------------------------------
integer n;
reg     stall_chk = 0;

// while stall_chk is set the m side is in reset: nothing may complete
always @(posedge s_clk)
    if (stall_chk && (s_bvalid || s_rvalid))
        begin $display("ERROR %t: response while m side held in reset", $time); errors = errors + 1; end

initial
begin
    $display("tb_axil_cdc: S_HALF=%0.3f M_HALF=%0.3f SEED=%0d NTRANS=%0d", `S_HALF, `M_HALF, `SEED, `NTRANS);
    for (n = 0; n < 16; n = n + 1) ref_mem[n] = 32'hdead0000 + n;

    // release resets at unrelated times
    #(53);  m_rst = 0;
    #(141); @(posedge s_clk) s_rst <= 0;
    s_idle(5);

    // 1. random traffic
    for (n = 0; n < `NTRANS / 2; n = n + 1) s_random;

    // 2. m side reset while idle must not cause a phantom transaction
    @(posedge m_clk) m_rst <= 1;
    repeat (7) @(posedge m_clk);
    m_rst <= 0;
    s_idle(10);
    if (m_writes != s_writes || m_reads != s_reads)
        begin $display("ERROR: phantom m side transaction after m reset"); errors = errors + 1; end

    // 2b. requests made while the m side is held in reset must wait,
    //     then complete normally once it's released
    stall_chk = 1;
    @(posedge m_clk) m_rst <= 1;
    fork
        s_write(32'h14, 32'hcafef00d, 4'hf, 2'b00);
        begin repeat (60) @(posedge m_clk); stall_chk = 0; m_rst <= 0; end
    join
    ref_mem[5] = 32'hcafef00d;
    stall_chk = 1;
    @(posedge m_clk) m_rst <= 1;
    fork
        s_read(32'h14, 32'hcafef00d, 2'b00);
        begin repeat (60) @(posedge m_clk); stall_chk = 0; m_rst <= 0; end
    join
    s_idle(10);
    if (m_writes != s_writes || m_reads != s_reads)
        begin $display("ERROR: stalled requests not completed exactly once"); errors = errors + 1; end

    // 3. s side reset while idle
    @(posedge s_clk) s_rst <= 1;
    repeat (5) @(posedge s_clk);
    s_rst <= 0;
    s_idle(20);
    if (m_writes != s_writes || m_reads != s_reads)
        begin $display("ERROR: phantom m side transaction after s reset"); errors = errors + 1; end

    // 4. slave hangs, m side reset must fail the write with SLVERR
    hang = 1;
    fork
        s_write(32'h4, 32'h12345678, 4'hf, 2'b10);
        begin
            s_idle(50);
            @(posedge m_clk) m_rst <= 1;
            repeat (4) @(posedge m_clk);
            m_rst <= 0;
        end
    join
    hang = 0;
    s_writes = s_writes - 1;        // never reached the slave
    // same for a read
    hang = 1;
    fork
        s_read(32'h8, 32'h0, 2'b10);
        begin
            s_idle(50);
            @(posedge m_clk) m_rst <= 1;
            repeat (4) @(posedge m_clk);
            m_rst <= 0;
        end
    join
    hang = 0;
    s_reads = s_reads - 1;
    s_idle(10);

    // 5. more random traffic after the resets, then read everything back
    for (n = 0; n < `NTRANS / 2; n = n + 1) s_random;
    for (n = 0; n < 16; n = n + 1) s_read(n * 4, ref_mem[n], 2'b00);

    if (m_writes != s_writes || m_reads != s_reads)
        begin $display("ERROR: transaction count s %0d/%0d m %0d/%0d", s_writes, s_reads, m_writes, m_reads); errors = errors + 1; end

    // 6. irq crossing
    @(posedge m_clk) m_irq <= 1;
    s_idle(4);
    if (s_irq !== 1) begin $display("ERROR: irq not seen"); errors = errors + 1; end
    @(posedge m_clk) m_irq <= 0;
    s_idle(4);
    if (s_irq !== 0) begin $display("ERROR: irq not cleared"); errors = errors + 1; end

    if (errors == 0)
        $display("PASS: %0d writes, %0d reads", s_writes, s_reads);
    else
        $display("FAIL: %0d errors", errors);
    $finish_and_return(errors != 0);
end

// global watchdog
initial
begin
    #(`NTRANS * 2000 + 100000);
    $display("FAIL: global timeout");
    $finish_and_return(1);
end

endmodule
