// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/pclk_diag.sh: de25_pclk; with MISTER_DE25_PCLK_DIAG the wrapper blanks the words of the Si5332
// part that docs/DE25-VIDEO-INTERFACE.md does not list; without the macro the page is de25_pclk's own.
module diag_wrap
(
	input  wire        clk, rst, f_v, f_adj, wr, pll_hold, pix_locked, clk_pix, i_clk, scl_pin, sda_pin,
	input  wire [17:0] f_m, f_n, f_c,
	input  wire  [9:0] rword, wword,
	input  wire [31:0] wdata,
	input  wire  [3:0] be,
	input  wire  [7:0] core_avl_readdata,
	input  wire  [2:0] locks,
	input  wire [15:0] lltune,
	output wire [31:0] rd,
	output wire  [8:0] core_avl_address,
	output wire  [7:0] core_avl_writedata,
	output wire        core_avl_read, core_avl_write, pll_own, scl_oe, sda_oe, lowlat, rewalk, led_locked
);
wire [31:0] rdata;
de25_pclk d(.*);
`ifdef MISTER_DE25_PCLK_DIAG
wire [5:0] w = rword[5:0];
wire kept = w <= 6'd1 || w == 6'd11 || (w >= 6'd26 && w <= 6'd28) || w == 6'd30 || (w >= 6'd32 && w <= 6'd34) || (w >= 6'd38 && w <= 6'd40);
assign rd = rword[9:6] != 4'd1 || kept ? rdata : 32'd0;
`else
assign rd = rdata;
`endif
endmodule
