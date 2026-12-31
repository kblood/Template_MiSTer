// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/vidcalc.sh: hps_io's video measurements with the DE25's counters (vc_n) and with 32-bit ones (vc_w) on the same
// picture, all 20 words compared after each frame. +mode=N: see the table.
`timescale 1ns/1ps
module vidwide_tb;
integer mode = 0, hact, htot, vact, vtot, div, lace = 0, bad = 0, seen = 0, f, k;
real    half = 5;
reg clk = 0, clk_sys = 0, clk_vid = 0;
always #5 clk = ~clk;
always #7.3 clk_sys = ~clk_sys;
always #half clk_vid = ~clk_vid;
reg ce = 0, de = 0, hs = 0, vs = 0, f1 = 0, vsh = 0;
integer d = 0, x = 0, y = 0;
always @(posedge clk_vid) begin
	ce <= d == 0;
	if (d == 0) begin
		de <= x < hact && y < vact; hs <= x >= hact + 4 && x < hact + 12; vs <= y >= vact + 2 && y < vact + 5;
		x = x + 1;
		if (x == htot) begin x = 0; y = y + 1; if (y == vtot) begin y = 0; f1 <= lace ? ~f1 : 1'b0; end end
	end
	d = d == div - 1 ? 0 : d + 1;
end
always #8333333 begin vsh = 1; #60000 vsh = 0; end
reg   [4:0] par = 0;
wire [15:0] n, w;
vc_n vn(.clk_100(clk), .clk_vid(clk_vid), .clk_sys(clk_sys), .ce_pix(ce), .de(de), .hs(hs), .vs(vs), .vs_hdmi(vsh), .f1(f1),
	.new_vmode(1'b0), .video_rotated(1'b0), .rd_hold(1'b0), .par_num(par), .dout(n));
vc_w vw(.clk_100(clk), .clk_vid(clk_vid), .clk_sys(clk_sys), .ce_pix(ce), .de(de), .hs(hs), .vs(vs), .vs_hdmi(vsh), .f1(f1),
	.new_vmode(1'b0), .video_rotated(1'b0), .rd_hold(1'b0), .par_num(par), .dout(w));
initial begin
	if (!$value$plusargs("mode=%d", mode)) mode = 0;
	case (mode)
		0: begin hact = 256;  htot = 341;  vact = 224;  vtot = 262;  div = 8; half = 11.64; end               // 15 kHz, 60 Hz
		1: begin hact = 720;  htot = 858;  vact = 240;  vtot = 262;  div = 2; half = 18.5;  lace = 1; end     // 480i's fields
		2: begin hact = 1920; htot = 2200; vact = 1080; vtot = 1125; div = 1; half = 3.367; end               // 1080p
		3: begin hact = 4095; htot = 4400; vact = 40;   vtot = 50;   div = 1; half = 2; end                   // a wide line
		4: begin hact = 64;   htot = 80;   vact = 4090; vtot = 4100; div = 1; half = 5; end                   // many lines
		5: begin hact = 160;  htot = 228;  vact = 30;   vtot = 40;   div = 56; half = 50; end                 // lines of 1.28 ms
	endcase
	for (f = 0; f < 4; f = f + 1) begin
		@(posedge vs); @(negedge vs); repeat (40) @(posedge clk_sys);
		for (k = 1; k <= 20; k = k + 1) begin
			@(negedge clk_sys) par = k; @(posedge clk_sys); @(negedge clk_sys);
			if (f > 0 && ^w === 1'bx && k != 12 && k != 13) begin bad = bad + 1; $display("frame %0d word %0d unknown: %h", f, k, w); end
			if (n !== w && ^w !== 1'bx && f > 0) begin bad = bad + 1; if (bad < 4) $display("frame %0d word %0d: %h, 32-bit counters %h", f, k, n, w); end
			if (f > 0 && n != 0 && ^n !== 1'bx) seen = seen + 1;
		end
	end
	$display("%0s vidwide mode %0d: %0d words not 0, %0d differ", bad || seen < 20 ? "FAIL" : "PASS", mode, seen, bad); $finish;
end
endmodule
