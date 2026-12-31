// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/iir_tap.sh: the audio filter's tap, the DE10's text (tap_a) and the DE25's (tap_b) on the same inputs. ch is
// IIR_filter's: it turns with every ce in stereo and rests at 0 in mono. The invariant ties the two stores together.
module iir_tap_eq #(parameter stereo = 1)
(
	input  wire        clk, ce, rst,
	input  wire  [7:0] cx,
	input  wire [23:0] cy,
	input  wire [39:0] x, y, z
);
reg ch = 0, first = 1;
always @(posedge clk) begin first <= 0; if (ce) ch <= stereo ? ~ch : 1'b0; end
wire reset = rst | first;
wire [39:0] a, b;
wire [79:0] sa, sb;
tap_a a_i(.clk(clk), .reset(reset), .ce(ce), .ch(ch), .cx(cx), .cy(cy), .x(x), .y(y), .z(z), .st(sa), .tap(a));
tap_b #(.stereo(stereo)) b_i(.clk(clk), .reset(reset), .ce(ce), .ch(ch), .cx(cx), .cy(cy), .x(x), .y(y), .z(z), .st(sb), .tap(b));
always @(*) if (!first) begin
	assert (a == b);
	assert (sb[39:0] == (stereo && !ch ? sa[79:40] : sa[39:0]));
	assert (!stereo || sb[79:40] == (ch ? sa[79:40] : sa[39:0]));
end
endmodule
