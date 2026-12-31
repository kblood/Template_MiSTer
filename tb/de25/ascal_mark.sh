#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# ascal's change from one line to the next (docs/ASCAL_LINE_CHANGE.md): the line buffer's select travels with its block and
# its pixels, the first-pixel mark (o_first) with the pixels. Upstream takes all three at once, and the last pixels of a
# late line meet the next line's. On the bench of ascal_ddr.sh; "old" is sys/ascal.vhd with upstream's three takes put back.
#   window  in every line the mark is set after the last pixel of the line before and before the line's own first one
#           ("after-old" and "before-new": the least clocks of a run), and every pixel goes to the buffer its block was read
#           for ("SEL"): framebuffers of 8 to 32 bits, bursts of 256 and 2048 bytes, nearest and polyphase, memory quick,
#           slow, uneven and with single late reads, narrow ones, unaligned ones (1900 wide: ascal reads no more blocks for the offset), the core's own picture. Faults, each to be
#           seen: old, each of the three takes alone, the mark one stage earlier and three later
#   same    pictures of old and new pixel by pixel: every mode, low latency, interlaced, up and down, rotated framebuffer.
#           Only the last column of a framebuffer may differ (as wide as its last pixel is drawn), and some must: the repair
# usage: tb/de25/ascal_mark.sh [window|same]   (default both; GHDL and verilator, as ascal_ddr.sh)
# env: ASCAL_DDR_OUT, ASCAL_MARK_JOBS (4), ASCAL_MARK_KEEP=1 (keep the programs and finished runs of a call cut short)
set -eu
cd "$(dirname "$0")/../.."
O=${ASCAL_DDR_OUT:-tb/out/ascal_ddr}/mark; J=${ASCAL_MARK_JOBS:-4}; mkdir -p "$O"; W=$PWD; bad=0
export ASCAL_MARK_KEEP="${ASCAL_MARK_KEEP:-}"
b() {
	[ -n "$ASCAL_MARK_KEEP" ] && [ -e "$O/$1.done" ] && return 0
	ASCAL_DDR_VHD=$2 ASCAL_DDR_OUT=$O/$1 ASCAL_DDR_JOBS=$J ASCAL_DDR_LATS=" " sh tb/de25/ascal_ddr.sh $3 > "$O/$1.log" 2>&1 ||
		{ echo "FAIL ascal_mark: $O/$1.log"; exit 1; }
	: > "$O/$1.done"
}
f() { sed "$2" sys/ascal.vhd > "$O/$1.vhd"; ! cmp -s sys/ascal.vhd "$O/$1.vhd" || { echo "FAIL ascal_mark: $1 changes nothing"; exit 1; }; }
M="s/IF o_firsts_v(2)='1' THEN/IF o_firsts1='1' THEN/" Q="s/o_altx<=o_altv(0);/o_altx<=o_alt;/" S="s/o_wr<=o_altxv(16) AND/o_wr<=o_altxv(2) AND/"
f mark "$M"; f queue "$Q"; f stages "$S"; f old "$M; $Q; $S"
for n in mark queue stages; do [ "$(diff sys/ascal.vhd "$O/$n.vhd" | grep -c '^>')" = 1 ] || { echo "FAIL ascal_mark: $n"; exit 1; }; done
f early "s/IF o_firsts_v(2)='1' THEN/IF o_firsts_v(3)='1' THEN/"
f later "s/o_firsts_v : std_logic_vector(2 TO 5)/o_firsts_v : std_logic_vector(0 TO 7)/; s/o_firsts_v(3 TO 5)/o_firsts_v(1 TO 7)/
	s/IF o_firsts_v(2)='1' THEN/IF o_firsts_v(1)='1' THEN/"
b new sys/ascal.vhd "fb-2048 fb-256"; b old "$O/old.vhd" "fb-2048 fb-256"
add() { echo "$*" >> "$jobs"; }   # NAME BUILD N_BURST plusargs
go() {
	xargs -P "$J" -L 1 sh -c 'd='"$W/$O"'/run/$0; mkdir -p "$d"; cd "$d"; n=$1 b=$2; shift 2
		[ -n "$ASCAL_MARK_KEEP" ] && grep -q "^MARK" tb.txt 2> /dev/null && exit 0; rm -f tb.txt frame.bin
		nice '"$W/$O"'/$n/obj_nb$b/vsim +inp=nes "$@" > run.log 2>&1' < "$jobs" || true
}
window() {
	for n in mark queue stages early later; do b $n "$O/$n.vhd" fb-2048; done
	jobs=$O/window.txt; : > "$jobs"
	for nb in 256 2048; do for fmt in 8 16 24 32; do for m in 0 12; do for l in "2 0" "8 16" "32 32"; do
		set -- $l; add "fb$fmt-$nb-m$m-lat$1+$2" new $nb +fb=1 +fmt=$fmt +mode=$m +lat=$1 +jit=$2 +nframes=2; done; done
		add "fb$fmt-$nb-w320" new $nb +fb=1 +fmt=$fmt +mode=0 +fbw=320 +fbh=240 +lat=16 +jit=8 +nframes=2
		add "fb$fmt-$nb-w64" new $nb +fb=1 +fmt=$fmt +mode=0 +fbw=64 +fbh=240 +lat=16 +jit=8 +nframes=2
		[ $fmt = 24 ] || add "fb$fmt-$nb-off" new $nb +fb=1 +fmt=$fmt +mode=0 +fbw=1900 +fboff=4 +lat=2 +nframes=2; done
		for m in 0 12; do add "core-$nb-m$m" new $nb +mode=$m +lat=16 +jit=32 +nframes=3; add "full-$nb-m$m" new $nb +full=1 +mode=$m +lat=16 +jit=32 +nframes=3; done
	done
	for nb in 256 2048; do for l in 200 400 800; do add "late-$nb-w640-$l" new $nb +fb=1 +fbw=640 +fbh=480 +mode=0 +lat=8 +jit=8 +spk=$l +nframes=2
		add "late-$nb-full-$l" new $nb +full=1 +mode=0 +lat=8 +jit=8 +spk=$l +nframes=3; done; done
	add late-2048-w1920-200 new 2048 +fb=1 +mode=0 +lat=8 +jit=8 +spk=200 +nframes=2
	add late-2048-w1920-97th new 2048 +fb=1 +mode=0 +direct=1 +lat=40 +spk=200 +every=97 +nframes=2
	for n in old mark early; do add $n $n 2048 +fb=1 +mode=0 +lat=16 +jit=32 +nframes=2; done
	for n in queue stages later; do add $n $n 2048 +fb=1 +mode=0 +lat=8 +jit=8 +spk=200 +nframes=2; done
	add old-97th old 2048 +fb=1 +mode=0 +direct=1 +lat=40 +spk=200 +every=97 +nframes=2
	go
	while read -r n x; do
		t=$O/run/$n/tb.txt; m=$(grep '^MARK' "$t" 2> /dev/null || echo "no result"); m="$m, $(grep '^SEL' "$t" 2> /dev/null || echo "no result")"; px=$(sed -n 's/.*BAD \([0-9]*\) .*/\1/p' "$t" 2> /dev/null || true)
		case $n in
		old|old-97th|mark|queue|stages|early|later) case $m in *" bad 0 "*" bad 0"|*"no result"*) echo "FAIL ascal_mark: fault $n not seen: $m"; bad=1;; *) echo "ok   fault $n seen: $m";; esac;;
		*) e=; case $m in "MARK lines 0 "*|*"no result"*) e=1;; *" bad 0 "*" bad 0");; *) e=1;; esac
			case $n in fb*-lat2+0|fb*-w*|fb*-off|late-2048-*) [ "$px" = 0 ] || e=1; m="$m, wrong lines $px";; esac
			[ -z "$e" ] && echo "PASS ascal_mark window $n: $m" || { echo "FAIL ascal_mark window $n: $m"; bad=1; };;
		esac
	done < "$jobs"
}
two() { n=$1; shift; echo "$n" >> "$O/pairs.txt"; add "$n-new" new "$@" +dump=1; add "$n-old" old "$@" +dump=1; }
same() {
	jobs=$O/same.txt; : > "$jobs"; : > "$O/pairs.txt"
	for nb in 256 2048; do l="+lat=8 +jit=16"
		for m in 0 1 2 3 4 8 12; do two "$nb-up-m$m" $nb +mode=$m $l +nframes=6; done
		for m in 0 4 12; do two "$nb-lace-m$m" $nb +il=1 +inw=640 +inh=240 +mode=$m $l +nframes=5; two "$nb-bob-m$m" $nb +il=1 +bob=1 +inw=640 +inh=240 +mode=$m $l +nframes=5; done
		for i in 0 2; do two "$nb-bits$i" $nb +ifmt=$i +inw=320 +inh=240 +mode=12 $l +nframes=6; done
		for m in 0 4 12; do two "$nb-down-m$m" $nb +inp=hd +ow=1280 +oh=720 +mode=$m $l +nframes=4; done
		two "$nb-down640" $nb +inp=hd +ow=640 +oh=480 +mode=12 $l +nframes=4
		two "$nb-down-320" $nb +inw=640 +inh=240 +ow=320 +oh=240 +mode=0 $l +nframes=3
		two "$nb-hd" $nb +inp=hd +mode=12 $l +nframes=4
		for m in 0 4 12; do two "$nb-rot224-m$m" $nb +fb=1 +fbw=224 +fbh=256 +stride=1024 +ow=944 +oh=1080 +mode=$m $l +nframes=2; done
		two "$nb-rot240" $nb +fb=1 +fbw=240 +fbh=320 +stride=1024 +ow=810 +oh=1080 +mode=12 $l +nframes=2
		two "$nb-fb16" $nb +fb=1 +fmt=16 +fbw=640 +fbh=480 +ow=1440 +oh=1080 +mode=12 $l +nframes=2
		two "$nb-fb8" $nb +fb=1 +fmt=8 +fbw=320 +fbh=200 +ow=1440 +oh=1080 +mode=12 $l +nframes=2
		two "$nb-fb24" $nb +fb=1 +fmt=24 +fbw=640 +fbh=480 +ow=1440 +oh=1080 +mode=0 $l +nframes=2
		two "$nb-fb540" $nb +fb=1 +fbw=960 +fbh=540 +ow=1920 +oh=1080 +mode=0 $l +nframes=2
		two "$nb-fb1080" $nb +fb=1 +mode=0 $l +nframes=2
	done
	go
	python3 -I - "$O" <<'P' || bad=1
import sys
O=sys.argv[1]; red=fixed=0
for n in open(O+'/pairs.txt').read().split():
    try: a,b=[open('%s/run/%s-%s/frame.bin'%(O,n,k),'rb').read() for k in('new','old')]
    except OSError: print('FAIL ascal_mark same %s: no result'%n); red=1; continue
    lit=sum(1 for i in range(0,len(a),997) if a[i]); W=1920*3
    if len(a)!=W*1080 or len(b)!=len(a) or lit<100: print('FAIL ascal_mark same %s: %d and %d bytes, %d lit'%(n,len(a),len(b),lit)); red=1; continue
    c={}; rows=0
    for y in range(1080):
        p,q=a[y*W:y*W+W],b[y*W:y*W+W]
        if p!=q:
            rows+=1
            for x in range(1920):
                if p[3*x:3*x+3]!=q[3*x:3*x+3]: c[x]=c.get(x,0)+1
    s='every pixel the same' if not c else '%d pixels differ, %d lines, columns %d to %d'%(sum(c.values()),rows,min(c),max(c))
    # the window's last pixel, as wide as it is drawn, plus the two a filter reaches
    ow,w={'rot224':(944,224),'rot240':(810,240),'fb16':(1440,640),'fb8':(1440,320),'fb24':(1440,640),'fb540':(1920,960),'fb1080':(1920,1920)}.get(n.split('-')[1],(0,1))
    end=(1920-ow)//2+ow; ok=not c or (ow and min(c)>=end-(3*ow+w-1)//w and max(c)<end)
    print('%s ascal_mark same %s: %s'%('PASS' if ok else 'FAIL',n,s)); red|=not ok; fixed+=len(c)
if not fixed: print('FAIL ascal_mark same: no pixel differs, not even the repaired ones'); red=1
sys.exit(red)
P
}
case ${1:-both} in window) window;; same) same;; both) window; same;; *) sed -n '3,14p' "$0"; exit 2;; esac
[ $bad = 0 ] && echo "PASS tb/de25/ascal_mark.sh ${1:-both}" || { echo "FAIL tb/de25/ascal_mark.sh ${1:-both}"; exit 1; }
