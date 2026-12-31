// SPDX-License-Identifier: GPL-3.0-or-later
// hps_io's video_calc: the host reads words 6-13 (clk_100's results) through hps_io's own 0x23 while every line, frame
// and output frame has another length. Each 32-bit value read must be one the block measured, whole, and a run without
// reads must show results again. tb/de25/vidcalc.sh
`timescale 1ns/1ps
module vidcalc_tb;
reg clk_100 = 0, clk_sys = 0, rst = 1;
always #5 clk_100 = ~clk_100;
always #(`TS) clk_sys = ~clk_sys;
reg hs = 0, vs = 0, de = 0, vsh = 0;
integer seed = 7;
initial forever begin hs = 1; #30; hs = 0; #(700 + $urandom(seed) % 1500); end
initial forever begin vs = 1; #40; vs = 0; #60 de = 1; #(300 + $urandom(seed) % 2500) de = 0; #(200 + $urandom(seed) % 900); end
initial forever begin vsh = 1; #30; vsh = 0; #(900 + $urandom(seed) % 1700); end

reg en = 0, stb = 0;
reg [15:0] din = 0;
reg [5:0] bc = 0;
reg hold = 0;
always @(posedge clk_sys) begin   // hps_io's own two registers
	if (~en) bc <= 0; else if (stb) bc <= bc + 1'd1;
	if (~en) hold <= 0; else if (stb & ~|bc) hold <= din == 16'h0023;
end
wire [15:0] dout;
video_calc dut(.clk_100(clk_100), .clk_vid(clk_sys), .clk_sys(clk_sys), .ce_pix(1'b1), .de(de), .hs(hs), .vs(vs),
	.vs_hdmi(vsh), .f1(1'b0), .new_vmode(1'b0), .video_rotated(1'b0), .rd_hold(hold), .par_num(bc[4:0]), .dout(dout));

// what the block had as results, by word pair
reg [31:0] seen [0:3][0:65535];
integer ns [0:3];
reg [31:0] last [0:3];
wire [31:0] now [0:3];
assign now[0] = dut.vid_htime, now[1] = dut.vid_vtime, now[2] = dut.vid_pix, now[3] = dut.vid_vtime_hdmi;
integer k, i, j, bad = 0, reads = 0, fresh = 0, moved = 0;
initial for (k = 0; k < 4; k = k + 1) begin ns[k] = 0; last[k] = 32'hFFFFFFFF; end
always @(negedge clk_100) for (k = 0; k < 4; k = k + 1) if (now[k] !== last[k]) begin
	seen[k][ns[k][15:0]] = now[k]; ns[k] = ns[k] + 1; last[k] = now[k]; end

reg [15:0] w [0:15];
reg [31:0] v, pv;
integer ok;
initial begin
	pv = 0;
	#20000;
	for (i = 0; i < `NREAD; i = i + 1) begin
		@(posedge clk_sys); en <= 1;
		repeat ($urandom(seed) % 4) @(posedge clk_sys);
		for (j = 0; j < 15; j = j + 1) begin
			din <= j == 0 ? 16'h0023 : 16'h0; stb <= 1; @(posedge clk_sys); stb <= 0;
			repeat (3) @(posedge clk_sys);
			if (j < 14) w[j + 1] = dout;   // byte_cnt is j + 1: the word it selects
		end
		en <= 0; repeat (2) @(posedge clk_sys);
		for (k = 0; k < 4; k = k + 1) begin
			v = {w[7 + 2 * k], w[6 + 2 * k]}; ok = 0;
			for (j = ns[k] > 64 ? ns[k] - 64 : 0; j < ns[k]; j = j + 1) if (seen[k][j[15:0]] === v) ok = 1;
			reads = reads + 1; if (!ok) bad = bad + 1;
			if (k == 1) begin if (v !== pv) moved = moved + 1; pv = v; end
		end
		#(1500 + $urandom(seed) % 4000);
	end
	$display("%s vidcalc: %0d values read, %0d torn, %0d of %0d reads with a new frame time", bad == 0 && moved > `NREAD / 2 ? "PASS" : "FAIL", reads, bad, moved, `NREAD);
	$finish;
end
endmodule
