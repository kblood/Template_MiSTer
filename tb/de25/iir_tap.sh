#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# sys/iir_filter.v's tap keeps its two channels in a row of two registers on the DE25, not behind a multiplexer. yosys
# proves by induction that its output is the DE10 text's on every clock, for every input, coefficient and reset, stereo
# and mono (tb/de25/audio/iir_tap_eq.sv). The planted faults (stages swapped, no reset of the second) must fail.
# usage: tb/de25/iir_tap.sh   (yosys)    env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
command -v yosys >/dev/null || { echo "iir_tap.sh: no yosys" >&2; exit 2; }
O=${DE25_TB_OUT:-tb/out/de25}/iir_tap; mkdir -p "$O"; bad=0
sed -n '/^module iir_filter_tap/,/^endmodule/p' sys/iir_filter.v > "$O/tap.v"
# (each copy shows its two registers at a port, for the invariant)
sed 's/iir_filter_tap/tap_a/; s/output \[39:0\] tap/output [79:0] st, output [39:0] tap/; s/^assign tap = intreg.*/&\nassign st = {intreg[1], intreg[0]};/' "$O/tap.v" > "$O/a.v"
sed 's/iir_filter_tap/tap_b/; s/output \[39:0\] tap/output [79:0] st, output [39:0] tap/; s/^assign tap = stereo.*/&\nassign st = {intreg1, intreg0};/' "$O/tap.v" > "$O/b.v"
sed 's/stereo ? intreg1 : intreg0/stereo ? intreg0 : intreg1/' "$O/b.v" > "$O/swap.v"
sed "s/if(reset) {intreg0,intreg1} <= 80'd0;/if(reset) intreg0 <= 40'd0;/" "$O/b.v" > "$O/noreset.v"
prove() {   # NAME B.v STEREO: the tap of B.v against the DE10's
	yosys -q -l "$O/$1.log" -p "read_verilog -sv $O/a.v; read_verilog -sv -DMISTER_DE25=1 $2; read_verilog -sv -formal tb/de25/audio/iir_tap_eq.sv;
		chparam -set stereo $3 iir_tap_eq; hierarchy -check -top iir_tap_eq; proc; async2sync; memory; flatten; opt -full; chformal -lower;
		sat -verify -tempinduct -prove-asserts -set-assumes -maxsteps 4 iir_tap_eq" > "$O/$1.out" 2>&1
}
for s in 1 0; do
	if prove "ok$s" "$O/b.v" $s; then echo "PASS iir_tap: stereo $s, the same on every clock"; else echo "FAIL iir_tap: stereo $s ($O/ok$s.log)"; bad=1; fi
done
for f in swap noreset; do
	cmp -s "$O/b.v" "$O/$f.v" && { echo "FAIL fault $f changes nothing"; bad=1; continue; }
	if prove "$f" "$O/$f.v" 1; then echo "FAIL fault $f is proved equal"; bad=1
	elif grep -q "proof did fail\|proof failed\|Reached maximum" "$O/$f.log"; then echo "ok   fault $f seen"; else echo "FAIL fault $f: no verdict ($O/$f.log)"; bad=1; fi
done
[ $bad = 0 ] && echo "PASS tb/de25/iir_tap.sh" || { echo "FAIL tb/de25/iir_tap.sh"; exit 1; }
