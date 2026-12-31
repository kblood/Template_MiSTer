#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# MISTER_DE25_PCLK_DIAG adds only the raw words of the clock chip's page: with yosys, de25_pclk with and without it is
# proved equal in every state, register by register: the PLL's port, the I2C pins, lowlat, rewalk, the LED, and each word
# of the page (tb/de25/pclk/diag_wrap.sv: the listed words, and 0 for the others). Then the planted faults, each of which
# must leave something unproved. About 10 minutes.
# usage: tb/de25/pclk_diag.sh   (yosys)    env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
command -v yosys >/dev/null || { echo "pclk_diag.sh: no yosys" >&2; exit 2; }
O=${DE25_TB_OUT:-tb/out/de25}/pclk_diag; mkdir -p "$O"
M="sys/de25/de25_vadj.sv sys/de25/de25_i2c_guard.sv sys/de25/de25_i2c_tguard.sv sys/de25/de25_fcount.sv"
M="$M sys/lw_cdc.sv tb/de25/pclk/diag_wrap.sv"
net() {   # NAME PCLK I2C_HOST PLL_SEQ MACRO: the flat netlist
	yosys -q -l "$O/$1.syn.log" -p "read_verilog -sv -mem2reg -DMISTER_DE25=1 -DMISTER_LW=1 -DSYNTHESIS=1 -D$5=1 -Isys/de25 -Isys $2 $3 $4 $M;
		hierarchy -top diag_wrap; proc; flatten; opt; memory -nomap; memory_map; opt -full; opt_clean -purge; write_rtlil $O/$1.il"
}
same() {   # NAME: full.il against NAME.il; 0 when everything is proved
	yosys -q -l "$O/$1.eq.log" -p "read_rtlil $O/full.il; rename diag_wrap gold; design -stash a; read_rtlil $O/$1.il;
		rename diag_wrap gate; design -stash b; design -copy-from a -as gold gold; design -copy-from b -as gate gate;
		equiv_make -blacklist $O/inner gold gate eq; hierarchy -top eq; opt_clean; equiv_simple -undef; equiv_induct -undef;
		tee -o $O/$1.st equiv_status -assert" > /dev/null 2>&1
}
printf '%s\n' rdata d.rdata d.h_rdata d.g_si.i2c_host.rdata > "$O/inner"   # the page inside, which differs: rd is what counts
P=sys/de25/de25_pclk.sv I=sys/de25/de25_i2c_host.sv S=sys/de25/de25_pll_seq.sv bad=0
net full $P $I $S MISTER_DE25_PCLK_DIAG
net plain $P $I $S PLAIN
if same plain; then echo "PASS pclk_diag: $(grep -o 'Found [0-9]* .equiv cells' "$O/plain.st") proved, the page's words among them"
else echo "FAIL pclk_diag: $(grep -c 'Unproven' "$O/plain.st") unproved ($O/plain.st)"; bad=1; fi
fault() {   # NAME FILE SED: only the build without the macro has it
	sed "$3" "$2" > "$O/$1.sv"
	if cmp -s "$2" "$O/$1.sv"; then echo "FAIL fault $1 changes nothing"; bad=1; return; fi
	p=$P i=$I s=$S
	case $2 in "$P") p=$O/$1.sv;; "$I") i=$O/$1.sv;; *) s=$O/$1.sv;; esac
	net "$1" "$p" "$i" "$s" PLAIN
	if same "$1"; then echo "FAIL fault $1 is proved equal"; bad=1
	elif grep -q Unproven "$O/$1.st" 2> /dev/null; then echo "ok   fault $1 seen"
	else echo "FAIL fault $1: no verdict ($O/$1.eq.log)"; bad=1; fi
}
fault lowlat_late $P 's/lowlat <= SI != 0 \&\& (f_v ? f_adj : adj_req)/lowlat <= SI != 0 \&\& adj_req/'
fault word_lost   $I "s/6'd34: rdata = m_n;/6'd34: rdata = 32'd0;/"
fault guard_open  $I 's/if (!tg_win || !tg_step) begin/if (!tg_win) begin/'
fault off_ignored $I "s/wdata\[0\] \&\& HOST == 0) off <= 1'b1;/wdata[0] \&\& HOST == 0) off <= off;/"
[ $bad = 0 ] && echo "PASS tb/de25/pclk_diag.sh" || { echo "FAIL tb/de25/pclk_diag.sh"; exit 1; }
