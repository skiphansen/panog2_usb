//-----------------------------------------------------------------
// Minimal behavioural stand-ins for the Xilinx primitives used by
// fpga/top.v, so that the design can be elaborated and simulated with
// Icarus Verilog without the ISE unisim library.
//
// These are NOT accurate models: clocks are regenerated at the nominal
// frequency with no phase relationship to the input and LOCKED rises
// after LOCK_CYCLES input clocks.
//-----------------------------------------------------------------
`timescale 1ns/1ps

module IBUFG (output O, input I);
    assign O = I;
endmodule

module BUFG (output O, input I);
    assign O = I;
endmodule

module OBUF #(parameter DRIVE = 12, parameter IOSTANDARD = "DEFAULT",
              parameter SLEW = "SLOW")
    (output O, input I);
    assign O = I;
endmodule

module IOBUF #(parameter DRIVE = 12, parameter IOSTANDARD = "DEFAULT",
               parameter SLEW = "SLOW")
    (output O, inout IO, input I, input T);
    assign IO = T ? 1'bz : I;
    assign O  = IO;
endmodule

module ODDR2 #(parameter DDR_ALIGNMENT = "NONE", parameter INIT = 1'b0,
               parameter SRTYPE = "SYNC")
    (output Q, input C0, input C1, input CE, input D0, input D1,
     input R, input S);
    reg q = INIT;
    always @(posedge C0) if (R) q <= 1'b0; else if (S) q <= 1'b1; else if (CE) q <= D0;
    always @(posedge C1) if (R) q <= 1'b0; else if (S) q <= 1'b1; else if (CE) q <= D1;
    assign Q = q;
endmodule

// Output clock: CLKIN * MULT / (DIVCLK * CLKOUTn_DIVIDE) for CLKFBOUT
// feedback, CLKIN * MULT / DIVCLK when fed back from CLKOUT0.
module PLL_BASE
#(
     parameter BANDWIDTH          = "OPTIMIZED"
    ,parameter CLK_FEEDBACK       = "CLKFBOUT"
    ,parameter COMPENSATION       = "SYSTEM_SYNCHRONOUS"
    ,parameter integer DIVCLK_DIVIDE  = 1
    ,parameter integer CLKFBOUT_MULT  = 1
    ,parameter real CLKFBOUT_PHASE    = 0.0
    ,parameter integer CLKOUT0_DIVIDE = 1
    ,parameter real CLKOUT0_PHASE     = 0.0
    ,parameter real CLKOUT0_DUTY_CYCLE = 0.5
    ,parameter integer CLKOUT1_DIVIDE = 1
    ,parameter integer CLKOUT2_DIVIDE = 1
    ,parameter integer CLKOUT3_DIVIDE = 1
    ,parameter integer CLKOUT4_DIVIDE = 1
    ,parameter integer CLKOUT5_DIVIDE = 1
    ,parameter real CLKIN_PERIOD      = 10.0
    ,parameter real REF_JITTER        = 0.1
    ,parameter integer LOCK_CYCLES    = 200
)
(
     output CLKFBOUT
    ,output CLKOUT0
    ,output CLKOUT1
    ,output CLKOUT2
    ,output CLKOUT3
    ,output CLKOUT4
    ,output CLKOUT5
    ,output LOCKED
    ,input  CLKFBIN
    ,input  CLKIN
    ,input  RST
);
    localparam real VCO_PERIOD = (CLK_FEEDBACK == "CLKOUT0") ?
        CLKIN_PERIOD * DIVCLK_DIVIDE / (CLKFBOUT_MULT * CLKOUT0_DIVIDE) :
        CLKIN_PERIOD * DIVCLK_DIVIDE / CLKFBOUT_MULT;
    localparam real HALF0 = VCO_PERIOD * CLKOUT0_DIVIDE / 2.0;

    reg clk0 = 1'b0;
    reg running = 1'b0;
    reg locked = 1'b0;
    integer n = 0;

    always @(posedge CLKIN or posedge RST)
        if (RST) begin n <= 0; locked <= 1'b0; running <= 1'b0; end
        else begin
            running <= 1'b1;
            if (n < LOCK_CYCLES) n <= n + 1; else locked <= 1'b1;
        end

    always begin
        #(HALF0);
        if (running) clk0 = ~clk0;
        else clk0 = 1'b0;
    end

    assign CLKOUT0  = clk0;
    assign CLKFBOUT = clk0;   // feedback value unused by the model
    assign CLKOUT1  = 1'b0;
    assign CLKOUT2  = 1'b0;
    assign CLKOUT3  = 1'b0;
    assign CLKOUT4  = 1'b0;
    assign CLKOUT5  = 1'b0;
    assign LOCKED   = locked;
endmodule

module DCM_SP
#(
     parameter real CLKDV_DIVIDE       = 2.0
    ,parameter integer CLKFX_DIVIDE    = 1
    ,parameter integer CLKFX_MULTIPLY  = 4
    ,parameter CLKIN_DIVIDE_BY_2       = "FALSE"
    ,parameter real CLKIN_PERIOD       = 10.0
    ,parameter CLKOUT_PHASE_SHIFT      = "NONE"
    ,parameter CLK_FEEDBACK            = "1X"
    ,parameter DESKEW_ADJUST           = "SYSTEM_SYNCHRONOUS"
    ,parameter integer PHASE_SHIFT     = 0
    ,parameter STARTUP_WAIT            = "FALSE"
    ,parameter integer LOCK_CYCLES     = 200
)
(
     output CLK0, output CLK90, output CLK180, output CLK270
    ,output CLK2X, output CLK2X180, output CLKFX, output CLKFX180
    ,output CLKDV, output PSDONE, output LOCKED, output [7:0] STATUS
    ,input  CLKIN, input CLKFB, input PSCLK, input PSEN, input PSINCDEC
    ,input  RST, input DSSEN
);
    localparam real HALF = CLKIN_PERIOD * CLKFX_DIVIDE / CLKFX_MULTIPLY / 2.0;
    reg clk = 1'b0;
    reg locked = 1'b0;
    integer n = 0;
    always @(posedge CLKIN) if (n < LOCK_CYCLES) n <= n + 1; else locked <= 1'b1;
    always #(HALF) clk = ~clk;
    assign CLKFX = clk;
    assign CLKFX180 = ~clk;
    assign {CLK0, CLK90, CLK180, CLK270, CLK2X, CLK2X180, CLKDV, PSDONE} = 8'b0;
    assign STATUS = 8'b0;
    assign LOCKED = locked;
endmodule

// Only needed if SUPPORT_REGFILE_XILINX is enabled in the riscv core
module RAM16X1D #(parameter [15:0] INIT = 16'h0000)
    (output DPO, output SPO, input A0, input A1, input A2, input A3,
     input D, input DPRA0, input DPRA1, input DPRA2, input DPRA3,
     input WCLK, input WE);
    reg [15:0] mem = INIT;
    always @(posedge WCLK) if (WE) mem[{A3,A2,A1,A0}] <= D;
    assign SPO = mem[{A3,A2,A1,A0}];
    assign DPO = mem[{DPRA3,DPRA2,DPRA1,DPRA0}];
endmodule
