//-----------------------------------------------------------------
// Smoke test of the whole design (fpga/top.v) with Xilinx primitive
// stubs. Checks:
//  - CPU reset is held until the CPU PLL locks
//  - the 60 MHz domain reset is held until the PHY clock runs and
//    the ULPI PLL locks, and follows the GPIO USB reset
//  - CPU accesses made before then stall in axil_cdc, not fail
//  - the CPU, running smoke/usb_regs.S from TCM, can write and read
//    usbh_host registers through axil_cdc, and that an access to the
//    unused ext1 slot traps (SLVERR -> load access fault) instead of
//    hanging
// The ULPI PHY is idle (dir = nxt = 0), so no USB traffic happens.
//-----------------------------------------------------------------
`timescale 1ns/1ps

module tb_top;

integer errors = 0;

reg sysclk  = 0;
reg clk60   = 0;
reg clk60_en = 0;
always #4.0 sysclk = ~sysclk;                 // 125 MHz
always #8.333 clk60 = clk60_en ? ~clk60 : 1'b0; // PHY 60 MHz output

wire       led_red;
tri1       pano_button, led_green, led_blue;
tri0 [7:0] ulpi_data;
wire       usb_hub_reset_;

top u_dut
(
     .SYSCLK(sysclk)
    ,.pano_button(pano_button)
    ,.GMII_RST_N()
    ,.led_red(led_red)
    ,.led_green(led_green)
    ,.led_blue(led_blue)
    ,.uart_txd_i(1'b1)
    ,.uart_rxd_o()
    ,.flash_sck_o()
    ,.flash_cs_o()
    ,.flash_si_o()
    ,.flash_so_i(1'b0)
    ,.usb_clk()
    ,.ulpi0_data_io(ulpi_data)
    ,.ulpi0_stp_o()
    ,.ulpi0_nxt_i(1'b0)
    ,.ulpi0_dir_i(1'b0)
    ,.ulpi0_clk60_i(clk60)
    ,.usb_hub_reset_(usb_hub_reset_)
    ,.usb_hub_clk()
    ,.usb_dp(1'b0)
    ,.usb_dm(1'b0)
);

// Program image for the TCM
initial $readmemh("smoke.hex", u_dut.u_top.u_cpu.u_tcm.u_ram.ram);

wire cpu_locked  = u_dut.cpu_pll_locked;
wire ulpi_locked = u_dut.ulpi_pll_locked;
wire rst         = u_dut.rst;
wire core_rst    = u_dut.usb_core_rst_w;

// Reset ordering checks, sampled continuously
always @(posedge sysclk)
begin
    if (!cpu_locked && !rst)
        begin $display("ERROR %t: CPU reset released before PLL lock", $time); errors = errors + 1; end
    if (!ulpi_locked && core_rst === 1'b0)
        begin $display("ERROR %t: USB reset released before ULPI PLL lock", $time); errors = errors + 1; end
end

function [31:0] ram(input integer addr);
    ram = u_dut.u_top.u_cpu.u_tcm.u_ram.ram[addr / 4];
endfunction

task check(input [8*24-1:0] name, input [31:0] got, input [31:0] exp);
    if (got !== exp)
        begin $display("ERROR: %0s = %h, expected %h", name, got, exp); errors = errors + 1; end
    else
        $display("  ok  %0s = %h", name, got);
endtask

integer t;

initial
begin
    // PHY clock starts late, as on the board (needs the 24 MHz ref)
    #5000;
    if (core_rst !== 1'b1)
        begin $display("ERROR: USB reset not asserted without PHY clock"); errors = errors + 1; end
    if (rst !== 1'b0)
        begin $display("ERROR: CPU still in reset at 5 us"); errors = errors + 1; end
    clk60_en = 1;

    // CPU runs as soon as it's out of reset; its first USB access
    // stalls in axil_cdc until the 60 MHz side comes up.
    t = 0;
    while (ram(16'h1010) !== 32'h600DF00D && t < 200000)
    begin
        #10;
        t = t + 10;
    end

    if (core_rst !== 1'b0)
        begin $display("ERROR: USB reset still asserted"); errors = errors + 1; end

    if (ram(16'h1010) !== 32'h600DF00D)
        begin $display("ERROR: program did not finish"); errors = errors + 1; end
    else
    begin
        check("USB_IRQ_MASK (0xA5)", ram(16'h1000), 32'h5);
        check("USB_IRQ_MASK (0x0F)", ram(16'h1004), 32'hF);
        check("USB_CTRL (0xFE)",     ram(16'h1008), 32'hFE);
        check("ext1 mcause",         ram(16'h100C), 32'h5);
        check("usbh_host ctrl reg",  u_dut.u_top.u_usbh_host.usb_irq_mask_device_detect_q, 1'b1);
    end

    // GPIO USB reset drives the 60 MHz reset and the hub reset pin
    force u_dut.usb_rst_w = 1'b1;
    #200;
    if (core_rst !== 1'b1) begin $display("ERROR: GPIO USB reset not seen in 60 MHz domain"); errors = errors + 1; end
    if (usb_hub_reset_ !== 1'b0) begin $display("ERROR: hub reset not asserted"); errors = errors + 1; end
    release u_dut.usb_rst_w;
    #500;
    if (core_rst !== 1'b0) begin $display("ERROR: 60 MHz core reset stuck"); errors = errors + 1; end
    if (usb_hub_reset_ !== 1'b1) begin $display("ERROR: hub reset stuck"); errors = errors + 1; end

    if (errors == 0) $display("PASS");
    else             $display("FAIL: %0d errors", errors);
    $finish_and_return(errors != 0);
end

endmodule
