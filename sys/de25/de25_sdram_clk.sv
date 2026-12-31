// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  de25_sdram_clk.sv -- the core's SDRAM_CLK on the DE25-Nano (docs/DE25.md, "SDRAM")
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 3 of the License, or (at your option)
//  any later version.
//
//  This program is distributed in the hope that it will be useful, but WITHOUT
//  ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
//  FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for
//  more details.
//
//  You should have received a copy of the GNU General Public License along
//  with this program.  If not, see <https://www.gnu.org/licenses/>.
//============================================================================

`default_nettype none

// CONTRACT. Replaces the Cyclone V `altddio_out` a MiSTer SDRAM controller drives SDRAM_CLK with (no Agilex 5 model).
// `clk` is a PLL output that is already the SDRAM clock, phase included: the core's `pll` makes it as one more
// outclk of de25_pll_core at the core's own phase, CORE_MHZ's `F@Pps` (de25/ip/make-ip.sh). The phase is the core's
// to set and is not here: it is a board measurement, and so is the controller's ACTIVE-to-READ gap (docs/DE25.md,
// "SDRAM"). This is a wire to the pin, the way HDMI_TX_CLK is one, so the pad gets the clock straight from the PLL.
// The controller's own clock (clk85 in NES) is another outclk of the same PLL at phase 0, so the two share the VCO.

module de25_sdram_clk
(
	input  wire clk,
	output wire SDRAM_CLK
);

assign SDRAM_CLK = clk;

endmodule

`ifdef MISTER_DUAL_SDRAM
// SDRAM2_CLK: `clk`, the controller's, inverted by a DDR register in the pin beside the data's, so that
// both leave from one clock tree. `pin_oe` releases the controller's other pins too (docs/DE25.md, "A second SDRAM bus")
module de25_sdram2_clk
(
	input  wire clk,
	input  wire en,          // SDRAM2_EN, synchronised to clk
	output wire pin_oe,
	output wire SDRAM_CLK
);

(* preserve, dont_merge *) reg sdr2_pin_oe = 1'b0;   // de25/de25_sdram2.sdc knows it by this name
always @(posedge clk) sdr2_pin_oe <= en;
assign pin_oe = sdr2_pin_oe;

// Agilex 5's cell sends datainlo while clk is 1, datainhi while it is 0: altddio_out's names the other way round (docs/DE25.md)
wire q;
tennm_ph2_ddio_out #(.mode("MODE_DDR"), .asclr_ena("ASCLR_ENA_NONE"), .sclr_ena("SCLR_ENA_NONE")) ddio(.clk(clk), .ena(1'b1),
	.areset(1'b1), .sreset(1'b0), .datainlo(1'b0), .datainhi(1'b1), .dataout(q));
assign SDRAM_CLK = sdr2_pin_oe ? q : 1'bZ;

endmodule

`ifndef ALTERA_RESERVED_QIS
// the cell for simulation, its halves as Altera's GPIO IP for this family has them
module tennm_ph2_ddio_out #(parameter mode = "", asclr_ena = "", sclr_ena = "")
(
	input  wire clk, ena, areset, sreset, datainlo, datainhi,
	output wire dataout
);
reg lo = 1'b0, hi = 1'b0;
always @(posedge clk) if (ena) begin lo <= datainlo; hi <= datainhi; end
assign dataout = clk ? lo : hi;
endmodule
`endif
`endif

`default_nettype wire
