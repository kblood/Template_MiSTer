#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# hps_io's video measurements (UIO 0x23, words 6-13) read whole on the DE25 (tb/de25/vidcalc/vidcalc_tb.sv), at five
# clk_sys periods, and two planted faults: no hold (values torn between their halves) and a hold that never ends.
# The counters step by 70001, so that both halves of a value move. usage: tb/de25/vidcalc.sh  env: DE25_TB_OUT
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
[ $bad = 0 ] && echo "PASS tb/de25/vidcalc.sh" || { echo "FAIL tb/de25/vidcalc.sh"; exit 1; }
