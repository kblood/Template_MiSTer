// SPDX-License-Identifier: GPL-3.0-or-later
// Two versions of the scaler side by side (tb/de25/ascal_eq.sh): sys/ascal.vhd's GHDL netlists as ascal_a and ascal_b,
// the same input, output timing, coefficients and palettes, each on an Avalon memory of its own. ascal_a's outputs, DLY
// output clocks later, must equal ascal_b's on every clock. +seed=S draws the case: sizes,
// window, mode, buffers, interlace, framebuffer format and stride, latency, clocks. Every output pixel is compared, so
// a line that comes too late in one of them shows as well.
// +want=W (0 any, 1 framebuffer, 2 interlace, 3 downscale, 4 low latency, 5 vrr, 6 framebuffer wider than the window,
// 7 interlace through the downscaler, 8 output lines longer than 2048 clocks, 9 bob at twice the field's lines and up, 10 a
// window of one to two times the field's lines, 11 a window as wide as the line buffers, 2048). +truth=1: both pictures against the source: kinds 1 and 6 the memory's
// pixels 1:1 (24 and 32 bits), kind 10 every output frame's lines from one field, nearest neighbour. +skip=N: compare from output frame N on (12;
// the buffers hold start-up pictures for about 10 frames), +frames=N: over N frames (6, kind 10: 40).
// +alat=N: ascal_a's memory answers after N clocks whatever the case says, so that a late line shows in ascal_b only.
// +fbw=W: kinds 1 and 6 with a window of W pixels, see there. +moving=1: the input's picture changes every frame. "flicker": pixels unlike the output frame before.
`timescale 1ns/1ps
`default_nettype none
module ascal_eq_mem(input wire clk, input wire [27:0] a, input wire [7:0] n, input wire rd, wr, output wire hold,
	input wire [127:0] wd, output reg [127:0] q = 0, output reg v = 0, input wire [31:0] lat, input wire stall);
reg [127:0] mem [0:(1 << 21) - 1];
longint unsigned now = 0, qt[$]; reg [27:0] qa[$]; integer qn[$], rb = 0, wl = 0; reg [27:0] wa;
reg [15:0] lf = 16'hACE1;
assign hold = stall && lf[2:0] == 0;
function automatic [127:0] fbw(input [27:0] w);   // the framebuffer: every byte its own
	for (int k = 0; k < 16; k++) begin
		automatic logic [31:0] b = {w, 4'(k)};
		fbw[k*8 +: 8] = 8'((b * 32'd2654435761) >> 23) ^ b[7:0];
	end
endfunction
always @(posedge clk) begin
	automatic logic [27:0] x;
	now <= now + 1; v <= 0; lf <= {lf[14:0], lf[15] ^ lf[13] ^ lf[12] ^ lf[10]};
	if (rd && !hold) begin qt.push_back(now + 64'(lat)); qa.push_back(a); qn.push_back(int'(n)); end
	if (wr && !hold) begin
		if (wl == 0) begin wa = a; wl = int'(n); end
		mem[wa[20:0]] <= wd; wa = wa + 1; wl = wl - 1;
	end
	if (qt.size() > 0 && qt[0] <= now) begin
		x = qa[0] + 28'(rb); v <= 1; q <= x >= 28'h2200000 ? fbw(x) : mem[x[20:0]]; rb = rb + 1;
		if (rb == qn[0]) begin rb = 0; void'(qt.pop_front()); void'(qa.pop_front()); void'(qn.pop_front()); end
	end
end
endmodule

module ascal_eq_tb;
localparam DLY = `EQ_DLY;
reg o_clk = 0, d_clk = 0, i_clk = 0, rn = 0;
real o_h = 8.0, i_h = 20.0;
always #(o_h) o_clk = ~o_clk;
always #5 d_clk = ~d_clk;
always #(i_h) i_clk = ~i_clk;

integer seed = 1, want = 0, truth = 0, nfr = 6, skip = 12, mov = 0;
function automatic integer rnd(input integer lo, input integer hi); rnd = lo + int'($unsigned($random(seed)) % (hi - lo + 1)); endfunction

// ---- the case
integer iw, ih, ihb, ivb, ow, oh, hb, vb, h0, h1, v0, v1, md, lat, fw, fh, fmt, bpp, strd, inter, cdiv, moving;
reg fb = 0, bob = 0, vrr = 0, stall = 0, swb = 0, tb = 0, pn = 0;
reg [4:0] mode = 0; reg [1:0] sfmt = 1;
reg [23:0] border = 24'h123456;

// ---- the input: static picture, or +moving with the frame's number in it; interlaced: two fields, half a line apart
reg [7:0] i_r = 0, i_g = 0, i_b = 0;
reg i_hs = 0, i_vs = 0, i_de = 0, i_ce = 0, i_fl = 0;
integer hx = 0, vy = 0, cd = 0, frn = 0, ly;
always @(posedge i_clk) if (rn) begin
	cd = (cd + 1) % cdiv; i_ce <= cd == 0;
	if (cd == 0) begin
		ly = inter ? 2 * (vy - ivb) + int'(i_fl) : vy - ivb;
		i_de <= hx < iw && vy >= ivb; i_hs <= hx >= iw + 4 && hx < iw + 4 + ihb / 3;
		i_vs <= (vy < 3) && !(inter && i_fl && vy == 0 && hx < (iw + ihb) / 2) || (inter && i_fl && vy == 3 && hx < (iw + ihb) / 2);
		i_r <= 8'(hx * 37 + ly * 11 + (moving ? frn * 29 : 0)); i_g <= 8'(hx * hx / 4 + ly * 13); i_b <= 8'(hx * ly + hx * 3);
		hx = hx + 1;
		if (hx == iw + ihb) begin hx = 0; vy = vy + 1; if (vy == ih + ivb) begin vy = 0; frn = frn + 1; if (inter) i_fl <= ~i_fl; end end
	end
end

// ---- coefficients and palettes, random but the same
reg [11:0] pa = 0; reg [9:0] pd = 0; reg pw = 0; reg [6:0] p1a = 0; reg [47:0] p1d = 0; reg [7:0] p2a = 0; reg [23:0] p2d = 0;
integer s2 = 7;
initial begin
	@(posedge d_clk);
	for (int k = 0; k < 4096; k++) begin
		pa <= 12'(k); pd <= k[1:0] == 1 ? 10'(200 + $random(s2) % 40) : k[1:0] == 2 ? 10'(40 + $random(s2) % 40) : 10'($random(s2) % 20);
		p1a <= k[6:0]; p1d <= {16'($random(s2)), $random(s2)}; p2a <= k[7:0]; p2d <= 24'($random(s2)); pw <= 1; @(posedge d_clk);
	end
	pw <= 0;
end

wire [27:0] aa, ba; wire [7:0] an, bn; wire ar, aw, br, bw, ah, bh, av, bv; wire [127:0] awd, bwd, aq, bq;
wire [7:0] ro[2], go[2], bo[2]; wire hs[2], vs[2], de[2], vbl[2], brd[2]; wire [15:0] ll[2];
integer alat = -1;
initial void'($value$plusargs("alat=%d", alat));
ascal_eq_mem ma(.clk(d_clk), .a(aa), .n(an), .rd(ar), .wr(aw), .hold(ah), .wd(awd), .q(aq), .v(av), .lat(alat >= 0 ? alat : lat), .stall(stall));
ascal_eq_mem mb(.clk(d_clk), .a(ba), .n(bn), .rd(br), .wr(bw), .hold(bh), .wd(bwd), .q(bq), .v(bv), .lat(lat), .stall(stall));
`define SC(M, I, U) M U(.i_r(i_r), .i_g(i_g), .i_b(i_b), .i_hs(i_hs), .i_vs(i_vs), .i_fl(i_fl), .i_de(i_de), .i_ce(i_ce), .i_clk(i_clk), \
	.o_ce(1'b1), .o_clk(o_clk), .o_border(border), .o_fb_ena(fb), .o_fb_hsize(12'(fw)), .o_fb_vsize(12'(fh)), .o_fb_format(6'(fmt)), \
	.o_fb_base(32'h2200_0000), .o_fb_stride(14'(strd)), .pal1_clk(d_clk), .pal1_dw(p1d), .pal1_a(p1a), .pal1_wr(pw), .pal_n(pn), \
	.pal2_clk(d_clk), .pal2_dw(p2d), .pal2_a(p2a), .pal2_wr(pw), .iauto(1'b1), .himin(12'd0), .himax(12'd0), .vimin(12'd0), .vimax(12'd0), \
	.run(1'b1), .freeze(1'b0), .mode(mode), .bob_deint(bob), .htotal(12'(ow + hb)), .hsstart(12'(ow + hb / 4)), .hsend(12'(ow + hb / 2)), \
	.hdisp(12'(ow)), .hmin(12'(h0)), .hmax(12'(h1)), .vtotal(12'(oh + vb)), .vsstart(12'(oh + vb / 4)), .vsend(12'(oh + vb / 4 + 2)), \
	.vdisp(12'(oh)), .vmin(12'(v0)), .vmax(12'(v1)), .vrr(vrr), .vrrmax(12'(oh + vb + 40)), .swblack(swb), .format(sfmt), \
	.poly_clk(d_clk), .poly_dw(pd), .poly_a(pa), .poly_wr(pw), .avl_clk(d_clk), .avl_waitrequest(I``h), .avl_readdata(I``q), \
	.avl_readdatavalid(I``v), .reset_na(rn), .pal1_dr(), .pal2_dr(), .i_hdmax(), .i_vdmax(), .avl_burstcount(I``n), .avl_writedata(I``wd), \
	.avl_address(I``a), .avl_write(I``w), .avl_read(I``r), .avl_byteenable(),
`SC(ascal_a, a, ua) .o_r(ro[0]), .o_g(go[0]), .o_b(bo[0]), .o_hs(hs[0]), .o_vs(vs[0]), .o_de(de[0]), .o_vbl(vbl[0]), .o_brd(brd[0]), .o_lltune(ll[0]));
`SC(ascal_b, b, ub) .o_r(ro[1]), .o_g(go[1]), .o_b(bo[1]), .o_hs(hs[1]), .o_vs(vs[1]), .o_de(de[1]), .o_vbl(vbl[1]), .o_brd(brd[1]), .o_lltune(ll[1]));

// ---- the comparison
reg [28:0] sr [0:15];
wire [28:0] oa = {ro[0], go[0], bo[0], hs[0], vs[0], de[0], vbl[0], brd[0]};
wire [28:0] ob = {ro[1], go[1], bo[1], hs[1], vs[1], de[1], vbl[1], brd[1]};
wire [28:0] od = DLY == 0 ? oa : sr[DLY == 0 ? 0 : DLY - 1];
integer nf = 0, bad = 0, badc = 0, badl = 0, npx = 0, lit = 0, tbad = 0, tn = 0, badll = 0, ux = 0, uy = 0;
reg [23:0] px0 = 0; reg pvs = 0, pde = 0;
reg [23:0] la [0:1048575], lb [0:1048575]; integer fa = 0, fb2 = 0;   // the frame before: a static input's picture must not move
function automatic [23:0] fbp(input integer x, input integer y);   // the framebuffer's pixel, as the scaler decodes it
	automatic integer by = 32'h2200_0000 + y * (strd != 0 ? strd : (fw * bpp + `EQ_NB - 1) / `EQ_NB * `EQ_NB) + x * bpp;
	automatic logic [31:0] w = 0;
	for (int k = 0; k < bpp; k++) begin automatic logic [31:0] b = by + k; w[k*8 +: 8] = 8'((b * 32'd2654435761) >> 23) ^ b[7:0]; end
	fbp = fmt[4] ? {w[23:16], w[15:8], w[7:0]} : {w[7:0], w[15:8], w[23:16]};
endfunction
// one field's pixel (the input's formula) within one source line and column of the nearest one
function automatic bit fldok(input [23:0] p, input integer x, input integer y, input integer f);
	automatic integer sx = x * iw / (h1 - h0 + 1), sy = y * ih / (v1 - v0 + 1);
	fldok = 0;
	for (int a = sx - 1; a <= sx + 1; a++) for (int l = 2 * sy - 2 + f; l <= 2 * sy + 2 + f; l += 2)
		if (a >= 0 && a < iw && l >= 0 && l < 2 * ih && p == {8'(a * 37 + l * 11), 8'(a * a / 4 + l * 13), 8'(a * l + a * 3)}) fldok = 1;
endfunction
integer tbada = 0, tf [0:3];   // tf: this frame's pixels that are not of field 0 or 1, for a and b
initial for (int k = 0; k < 4; k++) tf[k] = 0;
always @(posedge o_clk) begin
	sr[0] <= oa; for (int k = 1; k < 16; k++) sr[k] <= sr[k - 1];
	if (nf >= skip) begin
		if (ob[4:0] != od[4:0]) badc = badc + 1;
		if (ob[2]) begin npx = npx + 1; if (ob[28:5] != px0) lit = lit + 1; px0 = ob[28:5];
			if (ob[28:5] != od[28:5]) begin bad = bad + 1; if (bad < 4 && $test$plusargs("show")) $display("  frame %0d x %0d y %0d: a %h b %h", nf, ux, uy, od[28:5], ob[28:5]); end
			if (truth && fb && ux >= h0 && ux <= h1 && uy >= v0 && uy <= v1) begin tn = tn + 1; if (ob[28:5] != fbp(ux - h0, uy - v0)) tbad = tbad + 1; if (od[28:5] != fbp(ux - h0, uy - v0)) tbada = tbada + 1; end
			if (truth && inter && ux >= h0 && ux <= h1 && uy >= v0 && uy <= v1) begin tn = tn + 1;
				for (int f = 0; f < 2; f++) begin if (!fldok(od[28:5], ux - h0, uy - v0, f)) tf[f] = tf[f] + 1; if (!fldok(ob[28:5], ux - h0, uy - v0, f)) tf[2 + f] = tf[2 + f] + 1; end end
		end
		if (ob[2] && uy < 512 && ux < 2048) begin
			if (nf > skip) begin if (la[{uy[8:0], ux[10:0]}] != od[28:5]) fa = fa + 1; if (lb[{uy[8:0], ux[10:0]}] != ob[28:5]) fb2 = fb2 + 1; end
			la[{uy[8:0], ux[10:0]}] = od[28:5]; lb[{uy[8:0], ux[10:0]}] = ob[28:5];
		end
		if (ll[0][3:0] != ll[1][3:0]) badll = badll + 1;
		if (ll[0][4] != ll[1][4]) badll = badll + 1;
	end
	if (truth && fb && nf == skip && $test$plusargs("where") && ob[2] && ux <= h1 && uy < 3 && ob[28:5] != fbp(ux - h0, uy - v0))
		$display("  y %0d x %0d: b %h, right %h, next %h", uy, ux, ob[28:5], fbp(ux - h0, uy - v0), fbp(ux - h0 + 1, uy - v0));
	if (ob[2]) ux = ux + 1;
	if (pde && !ob[2]) begin ux = 0; uy = uy + 1; end
	if (ob[3] && !pvs) begin nf = nf + 1; uy = 0;
		tbada = tbada + (tf[0] < tf[1] ? tf[0] : tf[1]); tbad = tbad + (tf[2] < tf[3] ? tf[2] : tf[3]); for (int k = 0; k < 4; k++) tf[k] = 0; end
	pvs = ob[3]; pde = ob[2];
	if (nf == nfr + skip) begin
		$display("%s seed %0d want %0d: in %0dx%0d%s out %0dx%0d+%0d+%0d window %0d-%0d %0d-%0d mode %0d%s%s%s lat %0d%s | pixels %0d changes %0d | differ %0d sync %0d tune %0d | truth %0d of %0d wrong, a %0d | flicker a %0d b %0d",
			bad + badc + badll == 0 ? "same" : "DIFF", seed0, want, iw, ih, inter ? "i" : "", ow, oh, hb, vb, h0, h1, v0, v1, mode, bob ? " bob" : "", vrr ? " vrr" : "",
			fb ? $sformatf(" fb %0dx%0d fmt %0h stride %0d", fw, fh, fmt, strd) : "", lat, stall ? " stalls" : "", npx, lit, bad, badc, badll, tbad, tn, tbada, fa, fb2);
		$finish;
	end
end

integer seed0;
initial begin
	void'($value$plusargs("seed=%d", seed)); void'($value$plusargs("want=%d", want)); void'($value$plusargs("truth=%d", truth));
	void'($value$plusargs("skip=%d", skip)); void'($value$plusargs("moving=%d", mov));
	if (want == 10) nfr = 40;   // the two fields' buffer numbers part only now and then
	void'($value$plusargs("frames=%d", nfr));
	seed0 = seed; seed = seed * 7919 + 13;
	ow = rnd(20, 90) * 8; oh = rnd(100, 260); hb = rnd(90, 200); vb = rnd(20, 45);
	iw = rnd(100, 360); ih = rnd(80, 250); ihb = rnd(60, 120); ivb = rnd(16, 30); cdiv = rnd(1, 3); moving = mov;
	md = rnd(0, 4); tb = 1; lat = rnd(5, 60); stall = rnd(0, 3) == 0; sfmt = 2'(rnd(0, 2)); inter = 0;
	fmt = 6; bpp = 4; fw = 320; fh = 200; strd = 0; pn = 1'(rnd(0, 1)); swb = 1'(rnd(0, 1));
	if (want == 0 && rnd(0, 3) == 0) inter = 1;
	if (want == 2 || want == 7 || want == 9 || want == 10) inter = 1;
	if (want == 3 || want == 7) begin iw = rnd(300, 700); ih = want == 7 ? rnd(200, 300) : rnd(200, 420); ow = rnd(20, 36) * 8; oh = rnd(100, 190); end
	if (want == 4) tb = 0;
	if (want == 5) vrr = 1;
	if (want == 8 || want == 11) begin ow = want == 8 ? 1920 : 2048; hb = 280; oh = 60; vb = 20; end
	if (inter && want != 7) begin ih = rnd(60, 120); oh = rnd(2 * ih, 260); bob = 1'(rnd(0, 1)); end
	if (want == 9) begin ih = rnd(60, 110); oh = rnd(2 * ih + 2, 260); bob = 1; end
	if (want == 10) begin ih = rnd(80, 160); oh = ih + rnd(5, ih - 10); if (truth != 0) begin bob = 0; md = 0; sfmt = 1; end end
	h0 = rnd(0, 3) == 0 ? 0 : rnd(0, ow / 5); h1 = ow - 1 - (h0 == 0 ? 0 : rnd(0, ow / 5));
	v0 = rnd(0, 2) == 0 ? 0 : rnd(0, oh / 5); v1 = oh - 1 - (v0 == 0 ? 0 : rnd(0, oh / 5));
	if (want == 9 || want == 10) begin v0 = 0; v1 = oh - 1; end
	if (want == 8 || want == 11) begin h0 = 0; h1 = ow - 1; iw = rnd(200, 700); end
	if (want == 1 || want == 6) begin
		fb = 1;
		case (rnd(0, 3)) 0: begin fmt = 3; bpp = 1; end 1: begin fmt = 4; bpp = 2; end 2: begin fmt = 5; bpp = 3; end default: begin fmt = 6; bpp = 4; end endcase
		if (rnd(0, 1) == 1) fmt = fmt | 16;
		if (fmt[2:0] == 4 && rnd(0, 1) == 1) fmt = fmt | 8;
		fw = rnd(16, (h1 - h0 + 1) / 8) * 8; fh = rnd(50, v1 - v0 + 1); if (rnd(0, 2) == 0) begin fw = h1 - h0 + 1; fh = v1 - v0 + 1; end
		if (want == 6) begin fw = (h1 - h0 + 1) + rnd(1, 80) * 8; fh = v1 - v0 + 1; end
		if (truth != 0) begin bpp = rnd(3, 4); fmt = (bpp == 3 ? 5 : 6) + 16 * rnd(0, 1); md = 0; if (want == 1) begin fw = h1 - h0 + 1; fh = v1 - v0 + 1; end end
		if (rnd(0, 1) == 1) strd = (fw * bpp + `EQ_NB - 1) / `EQ_NB * `EQ_NB + rnd(0, 2) * `EQ_NB;
	end
	if ($value$plusargs("fbw=%d", h1)) begin   // a window of that many pixels, framebuffer +fbx=N pixels wider, +fbb=N bytes a pixel
		h0 = 0; ow = (h1 + 7) / 8 * 8; h1 = h1 - 1; oh = 40; v0 = 0; v1 = 39; fh = 40; strd = 0; fmt = 6; bpp = 4; fw = 0;
		void'($value$plusargs("fbb=%d", bpp)); void'($value$plusargs("fbx=%d", fw)); fw = fw + h1 + 1; fmt = bpp + 2;
	end
	if (truth != 0 && fb) hb = hb + 200;   // room to copy a line of two 2048-byte bursts, as real modes have
	mode = {1'b0, tb, 3'(md)};
	o_h = rnd(50, 90) / 10.0; if (want == 8 || want == 11) o_h = 3.4;
	// the input's frame about as long as the output's, never the same: 0.93 to 1.07; the low-latency case 1.00
	i_h = o_h * (ow + hb) * (oh + vb) / (1.0 * (iw + ihb) * (ih + ivb) * cdiv) * (want == 4 ? 1.0 : rnd(93, 107) / 100.0);
	#1000 rn = 1;
	#2_000_000_000 $display("DIFF seed %0d want %0d: timeout (%0d frames)", seed0, want, nf); $finish;
end
endmodule
`default_nettype wire
