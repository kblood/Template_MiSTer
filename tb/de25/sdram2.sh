#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The second SDRAM bus (MISTER_DUAL_SDRAM; docs/DE25.md, "A second SDRAM bus"):
#   S  sdram2_tb.sv: every pin of the module's bus Z while SDRAM2_EN is 0, the core's while it is 1; the switch; LED[7]
#   F  the same with planted faults, each of which must be seen
#   G  the shell's guard: the macro without the pin script's DE25_SDRAM2_PINS stops the build by name, and the reverse
#   C  the static rules: lint-a5.sh (G) and port-check.py (g) pass a dual build of the Template and refuse one without its
#      pin script, without its constraints, without the macro, or with a core that never reads SDRAM2_EN
# usage: tb/de25/sdram2.sh   (Icarus Verilog >= 12 and python3)
# env:   DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/sdram2
rm -rf "$O"; mkdir -p "$O"; O=$(cd "$O" && pwd)
fail=0
sim() {   # NAME TOPFILE [MACROS]
	iverilog -g2012 -DMISTER_DE25=1 -DMISTER_LW=1 -DMISTER_LW_PAD=1 ${3--DMISTER_DUAL_SDRAM=1 -DDE25_SDRAM2_PINS=1} -I. -Isys/de25 -Isys -s sdram2_tb \
		-o "$O/$1.vvp" "$2" tb/de25/sdram2_tb.sv tb/de25/de25_stubs.sv sys/de25/de25_rst_sync.sv sys/de25/de25_fb_regs.sv sys/de25/de25_sdram_clk.sv \
		sys/de25/hps_lw_bridge_a5.sv sys/de25/axi4_answer_all.sv sys/de25/lw_gp.sv sys/de25/de25_save_dirty.sv sys/de25/de25_osd_status.sv sys/lw_cdc.sv sys/lw_sys_window.sv \
		sys/lw_pad.sv > "$O/$1.err" 2>&1 || { grep -v sorry "$O/$1.err" | head -20; echo "FAIL $1 does not compile"; return 1; }
	vvp -n "$O/$1.vvp" > "$O/$1.log" 2>&1 || :
}
T=sys/de25/sys_top_de25.sv
sim S "$T" && grep '^PASS' "$O/S.log" || { grep FAIL "$O/S.log"; fail=1; }
fault() {   # NAME SED
	sed "$2" "$T" > "$O/$1.sv"
	if cmp -s "$T" "$O/$1.sv"; then echo "FAIL $1 changed nothing"; fail=1; return; fi
	sim "$1" "$O/$1.sv" || { fail=1; return; }
	if grep -q '^PASS' "$O/$1.log"; then echo "FAIL planted fault $1 not seen"; fail=1
	else echo "PASS planted fault $1 seen: $(grep -m1 FAIL "$O/$1.log")"; fi
}
fault en_always     's/\.SDRAM2_EN(sdr2_en)/.SDRAM2_EN(1'"'"'b1)/'
fault ncs_open      's/\.SDRAM2_nCS(SDRAM2_nCS)/.SDRAM2_nCS()/'
fault wrong_switch  's/wire io_dig = SW\[3\];/wire io_dig = SW[2];/'
fault no_debounce   's/ | &sdr2_deb);/ | sdr2_por == 3'"'"'d7);/'
fault crossed_ras   's/\.SDRAM2_nRAS(SDRAM2_nRAS)/.SDRAM2_nRAS(SDRAM2_nWE)/;s/\.SDRAM2_nWE(SDRAM2_nWE)/.SDRAM2_nWE(SDRAM2_nRAS)/'
fault no_blink      's/assign sdr2_blink = .*/assign sdr2_blink = 1'"'"'b0;/'
fault no_reset      's/^\t\tsdr2_sw <= 3.d0; sdr2_por.*/\t\tsdr2_cnt <= 25'"'"'d0;/'

guard() {   # NAME MACRO MODULE
	if sim "$1" "$T" "$2" > /dev/null; then echo "FAIL guard $1: it compiles"; fail=1
	elif grep -q "Unknown module type: $3" "$O/$1.err"; then echo "PASS guard $1: $3"
	else echo "FAIL guard $1: no $3 in $O/$1.err"; fail=1; fi
}
guard no_script -DMISTER_DUAL_SDRAM=1 de25_DUAL_SDRAM_needs_de25_sdram2_pins_tcl
guard no_macro -DDE25_SDRAM2_PINS=1 de25_sdram2_pins_tcl_needs_MISTER_DUAL_SDRAM

# C: a dual Template in a scratch copy of the tree
rule() {   # NAME WANT(pass|fail) TEXT TOOL...: runs in the copy
	n=$1 w=$2 t=$3; shift 3
	if (cd "$O/tree" && "$@") > "$O/$n.log" 2>&1; then r=pass; else r=fail; fi
	if [ $r = "$w" ] && { [ -z "$t" ] || grep -qF "$t" "$O/$n.log"; }; then echo "PASS rule $n ($w wanted)"
	else echo "FAIL rule $n: wanted $w with '$t'"; tail -5 "$O/$n.log"; fail=1; fi
}
tree() {
	rm -rf "$O/tree"; mkdir -p "$O/tree"
	cp -r Template.sv Template.sdc Template_DE25.qsf Template_DE25.qpf Template.qsf files.qip rtl sys de25 "$O/tree/"
	# as docs/DE25.md says it: the qsf's three lines uncommented
	sed -i -E '/MISTER_DUAL_SDRAM=1|de25_sdram2(_pins\.tcl|\.sdc)$/s/^#set/set/' "$O/tree/Template_DE25.qsf"
	[ "$(grep -cE '^set.*(DUAL_SDRAM|de25_sdram2)' "$O/tree/Template_DE25.qsf")" = 3 ] || { echo "FAIL Template_DE25.qsf's three lines"; fail=1; }
	# the Template drives no SDRAM: a core that releases the bus as it must
	sed -i '0,/^assign USER_OUT/s//assign SDRAM2_DQ = SDRAM2_EN ? 16'"'"'d0 : 16'"'"'hZZZZ;\nassign USER_OUT/' "$O/tree/Template.sv"
}
LINT="de25/tools/lint-a5.sh --allow-missing" PORT="python3 -I de25/tools/port-check.py --pre Template_DE25"
tree
rule lint_dual pass 'lint-a5: (G) the second SDRAM bus' $LINT
rule port_dual pass 'info (g)' $PORT
sed -i '/de25_sdram2_pins/d' "$O/tree/Template_DE25.qsf"; rule lint_no_pins fail 'ERROR (G)' $LINT
tree; sed -i '/de25_sdram2.sdc/d' "$O/tree/Template_DE25.qsf"; rule lint_no_sdc fail 'ERROR (G)' $LINT
tree; sed -i '/MISTER_DUAL_SDRAM=1/d' "$O/tree/Template_DE25.qsf"; rule lint_no_macro fail 'ERROR (G)' $LINT
tree; sed -i '/FAST_INPUT_REGISTER/d' "$O/tree/de25/de25_sdram2_pins.tcl"; rule lint_no_ioreg fail 'ERROR (G)' $LINT
tree; sed -i '/DE25_SDRAM2_PINS/d' "$O/tree/de25/de25_sdram2_pins.tcl"; rule lint_no_marker fail 'does not set DE25_SDRAM2_PINS' $LINT
tree; sed -i 's/PIN_CV11 /PIN_D8 /' "$O/tree/de25/de25_sdram2_pins.tcl"; rule lint_bad_pin fail 'ERROR (B)' $LINT
tree; mv "$O/tree/Template_DE25.qsf" "$O/tree/Template_DS_DE25.qsf"; cp Template_DE25.qpf "$O/tree/Template_DS_DE25.qpf"; cp Template_DE25.qsf "$O/tree/"
rule lint_single fail '' sh -c "$LINT | grep -F '(G) the second'"
export DE25_PROJECT=Template_DS_DE25; rule lint_by_name pass 'lint-a5: (G) the second SDRAM bus' $LINT; unset DE25_PROJECT
tree; sed -i 's/SDRAM2_EN/1'"'"'b1/' "$O/tree/Template.sv"; rule port_no_en fail '(g)' $PORT
rm -rf "$O/tree"
[ $fail = 0 ] && echo "PASS tb/de25/sdram2.sh" || { echo "FAIL tb/de25/sdram2.sh"; exit 1; }
