#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Two versions of sys/ascal.vhd against each other (tb/de25/ascal_eq_tb.sv), for a change that must not change the picture.
#   tb/de25/ascal_eq.sh A.vhd [B.vhd]     B = sys/ascal.vhd by default; both are translated by GHDL with the build's generics
# env: EQ_DLY (3) output clocks that B comes later; EQ_SEEDS (12) cases of each kind; EQ_WANT ("0 1 2 3 4 5 6 7 8 9 10 11") kinds;
#      EQ_CFG ("de25 fb256 small de10") generics, see below; EQ_ARGS more plusargs; EQ_OUT (tb/out/ascal_eq); JOBS (4)
# Prints a line for each case that differs and one count for each kind and set of generics; exit 1 if any differs.
set -eu
cd "$(dirname "$0")/../.."
A=${1:?usage: tb/de25/ascal_eq.sh A.vhd [B.vhd]} B=${2:-sys/ascal.vhd}
O=${EQ_OUT:-tb/out/ascal_eq}; mkdir -p "$O"; O=$(cd "$O" && pwd); D=${EQ_DLY:-3}; J=${JOBS:-4}; rc=0
for c in ${EQ_CFG:-de25 fb256 small de10}; do
	nb=2048
	case $c in
		de25) g="-gOHRES=2048 -gPALETTE2=false";;                       # the framework's default
		fb256) nb=256; g="-gOHRES=2048";;                               # MISTER_FB_PALETTE, the 256-byte burst
		small) g="-gOHRES=2048 -gDOWNSCALE=false -gDOWNSCALE_NN=true";; # N64, PSX
		nn) g="-gOHRES=2048 -gDOWNSCALE_NN=true";;
		de10) g="-gOHRES=2304";;
	esac
	for s in a b; do
		[ $s = a ] && f=$A || f=$B
		"${GHDL:-ghdl}" --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00100000000000000000000000000000 -gN_BURST=$nb \
			-gN_AW=28 -gN_DW=128 -gFRAC=8 $g "$f" -e ascal 2> "$O/$c.$s.log" | sed "s/^module ascal\b/module ascal_$s/" > "$O/$c.$s.v" || true
		[ "$(grep -c '^module ' "$O/$c.$s.v")" = 1 ] || { echo "ascal_eq.sh: GHDL failed, $O/$c.$s.log"; tail -3 "$O/$c.$s.log"; exit 1; }
	done
	verilator --binary --timing -O3 --x-assign 0 --x-initial 0 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-COMBDLY \
		-Wno-TIMESCALEMOD -DEQ_DLY="$D" -DEQ_NB=$nb --top-module ascal_eq_tb -Mdir "$O/obj_$c" -o vsim "$O/$c.a.v" "$O/$c.b.v" \
		tb/de25/ascal_eq_tb.sv -j "$J" > "$O/$c.build.log" 2>&1 || { echo "ascal_eq.sh: verilator failed, $O/$c.build.log"; grep -m3 '%Error' "$O/$c.build.log"; exit 1; }
	for w in ${EQ_WANT:-0 1 2 3 4 5 6 7 8 9 10 11}; do
		seq 1 "${EQ_SEEDS:-12}" | xargs -P "$J" -I{} "$O/obj_$c/vsim" +seed={} +want="$w" ${EQ_ARGS:-} | grep -E '^(same|DIFF|  frame)' > "$O/$c.$w.txt" || true
		grep -vE '^same.* truth 0 of .* a 0 \|' "$O/$c.$w.txt" || true
		n=$(grep -c '^same' "$O/$c.$w.txt" || true)
		echo "$c kind $w: $n of ${EQ_SEEDS:-12} the same"
		[ "$n" = "${EQ_SEEDS:-12}" ] || rc=1
	done
done
exit $rc
