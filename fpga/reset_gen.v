//-----------------------------------------------------------------
//                        FPGA Test Soc
//                           V0.1
//                     Ultra-Embedded.com
//                       Copyright 2019
//
//                 Email: admin@ultra-embedded.com
//
//                         License: GPL
// If you would like a version with a more permissive license for
// use in closed source commercial applications please contact me
// for details.
//-----------------------------------------------------------------
//
// This file is open source HDL; you can redistribute it and/or 
// modify it under the terms of the GNU General Public License as 
// published by the Free Software Foundation; either version 2 of 
// the License, or (at your option) any later version.
//
// This file is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
// GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public 
// License along with this file; if not, write to the Free Software
// Foundation, Inc., 59 Temple Place, Suite 330, Boston, MA 02111-1307
// USA
//-----------------------------------------------------------------
// Power on reset, held until the clock source has locked and then for
// 64 cycles (> 1 us at 44.643 MHz).
module reset_gen
(
    input  wire clk_i,
    input  wire locked_i,
    output wire rst_o
);

reg [5:0] count_q = 6'b0;
reg       rst_q   = 1'b1;

always @(posedge clk_i or negedge locked_i)
if (!locked_i) begin
    count_q <= 6'd0;
    rst_q   <= 1'b1;
end
else if (count_q != 6'h3F)
    count_q <= count_q + 6'd1;
else
    rst_q <= 1'b0;

assign rst_o = rst_q;

endmodule

//-----------------------------------------------------------------
// rst_sync: asynchronous assert, synchronous deassert of a reset into
// the clk_i domain.
//-----------------------------------------------------------------
module rst_sync
(
    input  wire clk_i,
    input  wire rst_i,
    output wire rst_o
);

(* ASYNC_REG = "TRUE" *) reg [1:0] sync_q = 2'b11;

always @(posedge clk_i or posedge rst_i)
if (rst_i)
    sync_q <= 2'b11;
else
    sync_q <= {sync_q[0], 1'b0};

assign rst_o = sync_q[1];

endmodule
