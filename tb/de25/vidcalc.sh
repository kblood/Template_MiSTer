#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# hps_io's video measurements (UIO 0x23, words 6-13) read whole on the DE25 (tb/de25/vidcalc/vidcalc_tb.sv), at five
# clk_sys periods, and two planted faults: no hold (values torn between their halves) and a hold that never ends.
# Then the counters' widths: every word against the same block with 32-bit counters, six kinds of picture, and two widths
# too small, which must be seen (tb/de25/vidcalc/vidwide_tb.sv). In the first part the counters step by 70001, so that both halves of a value move. usage: tb/de25/vidcalc.sh  env: DE25_TB_OUT
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/vidcalc; mkdir -p "$O"; bad=0
# (the read mux goes after the registers it reads: Icarus 13 wants the declaration first)
sed -n '/^module video_calc/,/^endmodule/p' sys/hps_io.sv | awk '/^always @\(posedge clk_sys\)/ {h = 1} h {b = b $0 "\n"; if (/^end/) h = 0; next}
	/^endmodule/ {printf "%s", b} {print}' |
	sed "s/time <= \([vh]\)time + 1'd1;/time <= \1time + 32'd70001;/; s/if(calch & old_de) hcnt <= hcnt + 1;/if(calch \& old_de) hcnt <= hcnt + 70001;/" > "$O/dut.sv"
[ "$(grep -c 70001 "$O/dut.sv")" = 4 ] || { echo "FAIL vidcalc: the block's counters moved"; exit 1; }
run() {   # DUT HALF-PERIOD: the bench's verdict
	iverilog -g2012 -DMISTER_DE25=1 -DMISTER_LW=1 -DTS="$2" -DNREAD=300 -s vidcalc_tb -o "$O/t.vvp" "$1" sys/lw_cdc.sv tb/de25/vidcalc/vidcalc_tb.sv
	vvp -n "$O/t.vvp" | grep '^[PF].*vidcalc:'
}
for t in 3.1 3.7 5 10.3 20; do r=$(run "$O/dut.sv" $t) || r="FAIL vidcalc: no verdict"; echo "$r (clk_sys $t ns half)"; case $r in PASS*);; *) bad=1;; esac; done
sed 's/^wire vid_hold;/wire vid_hold_x; wire vid_hold = 1'"'"'b0;/; s/\.q(vid_hold)/.q(vid_hold_x)/' "$O/dut.sv" > "$O/f1.sv"
sed 's/\.d(rd_hold)/.d(1'"'"'b1)/' "$O/dut.sv" > "$O/f2.sv"
for f in f1 f2; do
	cmp -s "$O/dut.sv" "$O/$f.sv" && { echo "FAIL fault $f changes nothing"; bad=1; continue; }
	r=$(run "$O/$f.sv" 5) || r=none; case $r in FAIL*) echo "ok   fault $f seen: $r";; *) echo "FAIL fault $f: $r"; bad=1;; esac
done
src() { sed -n '/^module video_calc/,/^endmodule/p' sys/hps_io.sv | awk '/^always @\(posedge clk_sys\)/ {h = 1} h {b = b $0 "\n"; if (/^end/) h = 0; next}
	/^endmodule/ {printf "%s", b} {print}'; }
src | sed 's/^module video_calc/module vc_w/; s/^\([[:space:]]*\)reg \[\(12\|15\|16\|25\):0\] \(hcnt, vcnt\|ccnt\|vtime\|htime, hcnt\);/\1reg [31:0] \3;/' > "$O/w.sv"
[ "$(grep -c '^[[:space:]]*reg \[31:0\] \(hcnt, vcnt\|ccnt\|vtime\|htime, hcnt\);' "$O/w.sv")" = 5 ] || { echo "FAIL vidcalc: the counters' declarations moved"; exit 1; }
src | sed 's/^module video_calc/module vc_n/' > "$O/n.sv"
sed 's/reg \[12:0\] hcnt, vcnt;/reg [9:0] hcnt, vcnt;/' "$O/n.sv" > "$O/n1.sv"; sed 's/reg \[16:0\] htime, hcnt;/reg [11:0] htime, hcnt;/' "$O/n.sv" > "$O/n2.sv"
wide() { iverilog -g2012 -DMISTER_DE25=1 -DMISTER_LW=1 -s vidwide_tb -o "$O/$1.vvp" "$O/$1.sv" "$O/w.sv" sys/lw_cdc.sv tb/de25/vidcalc/vidwide_tb.sv
	vvp -n "$O/$1.vvp" "+mode=$2" | grep '^[PF].*vidwide mode' || vvp -n "$O/$1.vvp" "+mode=$2" | tail -n 3; }
for m in 0 1 2 3 4 5; do r=$(wide n $m) || r="FAIL vidwide: no verdict"; echo "$r"; case $r in PASS*);; *) bad=1;; esac; done
for f in "n1 2" "n2 5"; do cmp -s "$O/n.sv" "$O/${f% *}.sv" && { echo "FAIL fault $f changes nothing"; bad=1; }
	r=$(wide $f) || r=none; case $r in FAIL*) echo "ok   fault $f seen: $r";; *) echo "FAIL fault $f: $r"; bad=1;; esac; done
[ $bad = 0 ] && echo "PASS tb/de25/vidcalc.sh" || { echo "FAIL tb/de25/vidcalc.sh"; exit 1; }
