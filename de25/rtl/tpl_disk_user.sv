// SPDX-License-Identifier: GPL-3.0-or-later
// The disk lane's example (MISTER_OCRAM_DISK): copies 64 requests of 32 blocks of 512 bytes from slot 0 to slot 1, through a 16 KB buffer.
`ifdef MISTER_OCRAM_DISK
module tpl_disk_user
(
	input  wire        clk,
	input  wire        reset,
	input  wire        start,
	output wire [31:0] lba[2],
	output wire  [5:0] cnt[2],
	output wire  [1:0] rd,
	output wire  [1:0] wr,
	input  wire  [1:0] ack,
	input  wire [13:0] addr,
	input  wire  [7:0] dout,
	output wire  [7:0] din[2],
	input  wire        bwr,
	output reg   [7:0] sum
);

(* ramstyle = "M20K" *) reg [7:0] buf_m[16384];
reg [7:0] q;
always @(posedge clk) begin
	if (bwr && ack[0]) buf_m[addr] <= dout;
	q <= buf_m[addr];
end

localparam [2:0] IDLE = 3'd0, RREQ = 3'd1, RACK = 3'd2, WREQ = 3'd3, WACK = 3'd4;
reg  [2:0] st;
reg  [5:0] n;
reg        start_q;

assign lba[0] = {21'd0, n, 5'd0};
assign lba[1] = {21'd0, n, 5'd0};
assign cnt[0] = 6'd31;
assign cnt[1] = 6'd31;
assign din[0] = 8'd0;
assign din[1] = q;
assign rd     = {1'b0, st == RREQ};
assign wr     = {st == WREQ, 1'b0};

always @(posedge clk) begin
	start_q <= start;
	if (bwr && ack[0]) sum <= {sum[6:0], sum[7]} ^ dout;
	case (st)
		IDLE: if (start && !start_q) begin n <= 6'd0; sum <= 8'd0; st <= RREQ; end
		RREQ: if (ack[0]) st <= RACK;
		RACK: if (!ack[0]) st <= WREQ;
		WREQ: if (ack[1]) st <= WACK;
		WACK: if (!ack[1]) begin n <= n + 6'd1; st <= (&n) ? IDLE : RREQ; end
		default: st <= IDLE;
	endcase
	if (reset) st <= IDLE;
end

endmodule
`endif
