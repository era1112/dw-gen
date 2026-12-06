#!/usr/bin/env bash
# Test suite for dw-gen.sh. Usage: bash tests/run-tests.sh
# Exit 0 when all tests passed, 1 on any failure, 3 when none failed but some
# were skipped (for example because `od` is broken on the host).
set -u

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
root=$(cd "$here/.." && pwd)
dw="$root/dw-gen.sh"
stream="$here/stream.bin"
expected="$here/stream.expected"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/dw-gen-tests.XXXXXX") || exit 1
trap 'rm -rf "$tmp"' EXIT

pass=0 fail=0 skip=0
ok()   { pass=$((pass + 1)); printf 'PASS  %s\n' "$1"; }
bad()  { fail=$((fail + 1)); printf 'FAIL  %s\n' "$1"; [[ -n ${2-} ]] && printf '      %s\n' "$2"; }
skp()  { skip=$((skip + 1)); printf 'SKIP  %s (%s)\n' "$1" "$2"; }

# run ARGS... : sets rc, out (stdout file), err (stderr file)
run() {
  bash "$dw" "$@" > "$tmp/out" 2> "$tmp/err"
  rc=$?
}

printf 'dw-gen tests: bash %s on %s\n' "$BASH_VERSION" "$(uname -sr)"

od_ok=1
if ! od -An -tu1 -N1 /dev/urandom > /dev/null 2>&1; then
  od_ok=0
  printf 'WARNING: od does not work here (%s); tests that need random bytes are skipped\n' "$(command -v od)"
fi
need_od() { ((od_ok)) || { skp "$1" "od is broken on this system"; return 1; }; }

# --- usage errors (exit 2) -------------------------------------------------
run --words 7 --min-entropy 90
[[ $rc == 2 && ! -s $tmp/out ]] && ok "--words with --min-entropy -> exit 2" || bad "--words with --min-entropy -> exit 2" "rc=$rc"
run --bogus
[[ $rc == 2 ]] && ok "unknown flag -> exit 2" || bad "unknown flag -> exit 2" "rc=$rc"
run --words 0
[[ $rc == 2 ]] && ok "--words 0 -> exit 2" || bad "--words 0 -> exit 2" "rc=$rc"
run --words 65
[[ $rc == 2 ]] && ok "--words 65 -> exit 2" || bad "--words 65 -> exit 2" "rc=$rc"
run --words
[[ $rc == 2 ]] && ok "--words without value -> exit 2" || bad "--words without value -> exit 2" "rc=$rc"
run --prefix X --no-prefix
[[ $rc == 2 ]] && ok "--prefix with --no-prefix -> exit 2" || bad "--prefix with --no-prefix -> exit 2" "rc=$rc"

# --- help / version ----------------------------------------------------------
run --help
[[ $rc == 0 && ! -s $tmp/out && -s $tmp/err ]] && ok "--help -> exit 0, text on stderr only" || bad "--help" "rc=$rc"
if grep -q -- 'test-random-source' "$tmp/err"; then bad "--help does not mention the hidden test flag"; else ok "--help does not mention the hidden test flag"; fi
run --version
[[ $rc == 0 && ! -s $tmp/out ]] && grep -qx 'dw-gen 1.0.0' "$tmp/err" && ok "--version -> 'dw-gen 1.0.0' on stderr" || bad "--version" "rc=$rc"

# --- shell guard ---------------------------------------------------------------
if command -v dash > /dev/null 2>&1; then
  dash "$dw" > "$tmp/out" 2> "$tmp/err"; rc=$?
  [[ $rc == 1 ]] && grep -q 'needs bash 4.4' "$tmp/err" && ok "dash refuses with a clear message" || bad "dash guard" "rc=$rc $(cat "$tmp/err")"
else
  skp "dash guard" "dash not installed"
fi

# --- word list integrity (exit 1) --------------------------------------------
cp "$root/eff_large_wordlist.txt" "$tmp/list.txt"
# Tamper one word: replace "zoom" (last line) by "zoon".
{ head -n 7775 "$root/eff_large_wordlist.txt"; printf '66666\tzoon\n'; } > "$tmp/tampered.txt"
run --wordlist "$tmp/tampered.txt" --test-random-source "$stream"
[[ $rc == 1 && ! -s $tmp/out ]] && grep -q 'SHA256 mismatch' "$tmp/err" && ok "tampered --wordlist -> exit 1" || bad "tampered --wordlist -> exit 1" "rc=$rc"
while IFS= read -r line; do printf '%s\r\n' "$line"; done < "$root/eff_large_wordlist.txt" > "$tmp/crlf.txt"
run --wordlist "$tmp/crlf.txt" --test-random-source "$stream"
[[ $rc == 1 && ! -s $tmp/out ]] && grep -q 'CRLF' "$tmp/err" && ok "CRLF --wordlist -> exit 1" || bad "CRLF --wordlist -> exit 1" "rc=$rc"
head -c 108799 "$root/eff_large_wordlist.txt" > "$tmp/nofinalnl.txt"
run --wordlist "$tmp/nofinalnl.txt" --test-random-source "$stream"
[[ $rc == 1 ]] && ok "--wordlist without final newline -> exit 1" || bad "--wordlist without final newline -> exit 1" "rc=$rc"
run --wordlist "$tmp/missing.txt"
[[ $rc == 1 ]] && ok "missing --wordlist -> exit 1" || bad "missing --wordlist -> exit 1" "rc=$rc"
# Tampered embedded list: change the last word inside a copy of the script.
{ head -n -1 "$dw"; printf '66666\tzoon\n'; } > "$tmp/dw-tampered.sh"
bash "$tmp/dw-tampered.sh" --test-random-source "$stream" > "$tmp/out" 2> "$tmp/err"; rc=$?
[[ $rc == 1 && ! -s $tmp/out ]] && grep -q 'SHA256 mismatch' "$tmp/err" && ok "tampered embedded list -> exit 1" || bad "tampered embedded list -> exit 1" "rc=$rc"

# --- fixed byte stream -------------------------------------------------------
if need_od "stream.bin -> stream.expected"; then
  run --test-random-source "$stream" --count 5 --words 7
  rc1=$rc; cp "$tmp/out" "$tmp/case1"; cp "$tmp/err" "$tmp/case1.err"
  run --test-random-source "$stream" --count 5 --words 7 --no-prefix --separator '-'
  rc2=$rc; cp "$tmp/out" "$tmp/case2"
  cat "$tmp/case1" "$tmp/case2" > "$tmp/actual"
  if [[ $rc1 == 0 && $rc2 == 0 ]] && cmp -s "$tmp/actual" "$expected"; then
    ok "stream.bin -> stream.expected (byte-identical)"
  else
    bad "stream.bin -> stream.expected" "rc=$rc1/$rc2; diff: $(diff "$tmp/actual" "$expected" | head -5)"
  fi
  grep -qx 'TEST MODE: NOT RANDOM' "$tmp/case1.err" && ok "test mode warns 'TEST MODE: NOT RANDOM' on stderr" || bad "test mode warning"
  # First pairs: F3 00 (reject), FF FF (reject), 00 00 (abacus), F2 FF (zoom).
  [[ $(head -n 1 "$tmp/case1") == '1!Aabacuszoom'* ]] && ok "stream starts with rejections, then abacus, zoom" || bad "stream start vector" "$(head -n 1 "$tmp/case1")"

  run --wordlist "$tmp/list.txt" --test-random-source "$stream" --count 5 --words 7
  cmp -s "$tmp/out" "$tmp/case1" && [[ $rc == 0 ]] && ok "--wordlist reference copy gives the same output as the embedded list" || bad "--wordlist reference copy" "rc=$rc"

  run --test-random-source "$stream" --min-entropy 128 --separator ' ' --no-prefix
  read -r -a f < "$tmp/out"
  [[ $rc == 0 && ${#f[@]} == 10 ]] && ok "--min-entropy 128 -> 10 words" || bad "--min-entropy 128 -> 10 words" "rc=$rc words=${#f[@]}"
  run --test-random-source "$stream" --min-entropy 91 --separator ' ' --no-prefix
  read -r -a f < "$tmp/out"
  [[ $rc == 0 && ${#f[@]} == 8 ]] && ok "--min-entropy 91 -> 8 words" || bad "--min-entropy 91 -> 8 words" "rc=$rc words=${#f[@]}"

  run --test-random-source "$stream" --count 100 --words 64
  [[ $rc == 1 ]] && grep -q 'exhausted' "$tmp/err" && ok "exhausted test stream -> exit 1" || bad "exhausted test stream -> exit 1" "rc=$rc"
  head -c 3 "$stream" > "$tmp/short.bin"
  run --test-random-source "$tmp/short.bin"
  [[ $rc == 1 && ! -s $tmp/out ]] && ok "3-byte stream -> exit 1, nothing on stdout" || bad "3-byte stream -> exit 1" "rc=$rc"
fi

# --- real randomness -------------------------------------------------------------
if need_od "default run with /dev/urandom"; then
  run --count 3 --entropy
  n=0 good=1
  while IFS= read -r line; do
    n=$((n + 1))
    [[ $line =~ ^1!A[a-z-]+$ ]] || good=0
  done < "$tmp/out"
  [[ $rc == 0 && $n == 3 && $good == 1 ]] && ok "stdout has exactly 3 passphrase lines" || bad "stdout passphrase lines" "rc=$rc n=$n"
  grep -q '^bits: *90.47$' "$tmp/err" && grep -q 'prefix adds no entropy' "$tmp/err" && ok "--entropy report on stderr (90.47 bits)" || bad "--entropy report"
  run --separator ' ' --no-prefix
  read -r -a f < "$tmp/out"
  [[ $rc == 0 && ${#f[@]} == 7 && ! -s $tmp/err ]] && ok "default word count is 7, stderr empty" || bad "default word count" "rc=$rc words=${#f[@]}"
  run --words 10 --separator ' '
  read -r -a f < "$tmp/out"
  [[ $rc == 0 && ${#f[@]} == 10 && ${f[0]} == '1!A'* ]] && ok "--words 10 -> 10 words" || bad "--words 10" "rc=$rc"
  run --self-test
  [[ $rc == 0 && ! -s $tmp/out ]] && grep -q '^self-test: PASS$' "$tmp/err" && ok "--self-test passes" || bad "--self-test" "rc=$rc $(tail -n 3 "$tmp/err")"
  sed 's/^/      | /' "$tmp/err"
fi

# =============================================================================
# dw-gen-touch.sh (tap UI) and dw-gen.sh library mode
# =============================================================================
touch_sh="$root/dw-gen-touch.sh"

# --- library mode ----------------------------------------------------------------
v=$(bash -c '. "$1"; declare -F dw_passphrase dw_load_list dwg_main > /dev/null && printf "still-running"' _ "$dw" 2>&1)
[[ $v == still-running ]] && ok "sourcing dw-gen.sh defines the core, runs and prints nothing" || bad "dw-gen.sh library mode" "got: $v"

# --- touch: non-interactive checks ---------------------------------------------
bash "$touch_sh" --help > "$tmp/out" 2> "$tmp/err"; rc=$?
if [[ $rc == 0 && ! -s $tmp/out ]] && grep -q 'tap-driven' "$tmp/err" && ! grep -q -e test-random-source -e dump-layout "$tmp/err"; then
  ok "touch --help -> exit 0, stderr only, hidden flags not mentioned"
else
  bad "touch --help" "rc=$rc"
fi
bash "$touch_sh" --bogus > "$tmp/out" 2> "$tmp/err"; rc=$?
[[ $rc == 2 && ! -s $tmp/out ]] && ok "touch unknown flag -> exit 2" || bad "touch unknown flag -> exit 2" "rc=$rc"
bash "$touch_sh" --test-random-source "$stream" < /dev/null > "$tmp/out" 2> "$tmp/err"; rc=$?
[[ $rc == 1 && ! -s $tmp/out ]] && grep -q 'needs a terminal' "$tmp/err" && ok "touch without a terminal -> exit 1, nothing on stdout" || bad "touch without a terminal" "rc=$rc $(cat "$tmp/err")"

mkdir -p "$tmp/tdir"
cp "$touch_sh" "$tmp/tdir/dw-gen-touch.sh"
cp "$tmp/dw-tampered.sh" "$tmp/tdir/dw-gen.sh"
bash "$tmp/tdir/dw-gen-touch.sh" --test-random-source "$stream" < /dev/null > "$tmp/out" 2> "$tmp/err"; rc=$?
[[ $rc == 1 && ! -s $tmp/out ]] && grep -q 'SHA256 mismatch' "$tmp/err" && ok "touch with a tampered dw-gen.sh list -> exit 1" || bad "touch with tampered list" "rc=$rc $(cat "$tmp/err")"
# dw-gen.sh as it was before library mode: delete the comment, if, return, fi.
sed '/^# Library mode/,/^fi$/d' "$dw" > "$tmp/tdir/dw-gen.sh"
bash "$tmp/tdir/dw-gen-touch.sh" --test-random-source "$stream" < /dev/null > "$tmp/out" 2> "$tmp/err"; rc=$?
[[ $rc == 1 && ! -s $tmp/out ]] && grep -q 'no library mode' "$tmp/err" && ok "touch refuses a dw-gen.sh without library mode (would run its CLI)" || bad "touch with old dw-gen.sh" "rc=$rc $(cat "$tmp/err")"

# Fake Termux:API clipboard: records argc and stdin of every call.
mkdir -p "$tmp/stub" "$tmp/clipdir"
cat > "$tmp/stub/termux-clipboard-set" <<'EOF'
#!/bin/bash
n=0
while [[ -e $CLIPDIR/clip.$n ]]; do n=$((n + 1)); done
printf '%s\n' "$#" > "$CLIPDIR/argc.$n"
cat > "$CLIPDIR/clip.$n"
EOF
chmod +x "$tmp/stub/termux-clipboard-set"
stubpath="$tmp/stub:$PATH"

# layout_check FILE COLS ROWS : all rectangles on screen, buttons >= 3 rows,
# no two rectangles overlap.
layout_check() {
  local f=$1 cols=$2 rows=$3 name r c h w x y fits=0 good=1
  local -A cell=()
  while read -r name r c h w; do
    if [[ $name == fits ]]; then fits=$r; continue; fi
    ((r >= 1 && c >= 1 && r + h - 1 <= rows && c + w - 1 <= cols)) || good=0
    case $name in header|warn|phrase|count) ;; *) ((h >= 3 && w >= 6)) || good=0 ;; esac
    for ((y = r; y < r + h; y++)); do
      for ((x = c; x < c + w; x++)); do
        [[ -n ${cell[$y,$x]-} ]] && good=0
        cell[$y,$x]=$name
      done
    done
  done < "$f"
  ((fits == 1 && good == 1))
}
bash "$touch_sh" --dump-layout 40x20 > "$tmp/layout.plain" 2> "$tmp/err"
layout_check "$tmp/layout.plain" 40 20 && grep -q '^quit ' "$tmp/layout.plain" && ! grep -q -e '^copy ' -e '^warn ' "$tmp/layout.plain" \
  && ok "layout 40x20 without Termux:API: fits, buttons >= 3 rows, no overlap, no COPY" || bad "layout 40x20 plain" "$(tr '\n' '|' < "$tmp/layout.plain")"
PATH=$stubpath bash "$touch_sh" --dump-layout 40x20 > "$tmp/layout.clip" 2> "$tmp/err"
layout_check "$tmp/layout.clip" 40 20 && grep -q '^copy ' "$tmp/layout.clip" && grep -q '^clear ' "$tmp/layout.clip" && grep -q '^warn 20 ' "$tmp/layout.clip" \
  && ok "layout 40x20 with Termux:API: fits, adds COPY, CLEAR CLIPBOARD and the warning line" || bad "layout 40x20 clip" "$(tr '\n' '|' < "$tmp/layout.clip")"
bash "$touch_sh" --dump-layout 39x20 > "$tmp/out" 2> "$tmp/err"
grep -qx 'fits 0' "$tmp/out" && ok "layout 39x20 -> too small" || bad "layout 39x20 -> too small"

# --- touch: scripted sessions in a pseudo-terminal --------------------------------
# vt_parse FILE COLS ROWS : a minimal screen model of only the sequences the UI
# may emit. Sets VT_FRAMES (screen contents just before each full clear,
# unwritten cells shown as '~'), VT_FINAL, VT_MODES (DEC modes set/reset, in
# order) and VT_BAD (anything else that reached the screen).
vt_parse() {
  local LC_ALL=C data cols=$2 rows=$3 r=1 c=1 alt=0 p f t row blank i
  local re_csi=$'^\e\\[([?0-9;]*)([@-~])' re_txt='^([ -}]+)'
  local -a g=()
  data=$(cat "$1"; printf x); data=${data%x}
  printf -v blank '%*s' "$cols" ''; blank=${blank// /\~}
  VT_FRAMES=() VT_BAD= VT_MODES=
  for ((i = 0; i < rows; i++)); do g[i]=$blank; done
  vt_snap() { local s='' j; for ((j = 0; j < rows; j++)); do s+=${g[j]}$'\n'; done; VT_SNAP=$s; }
  while [[ -n $data ]]; do
    if [[ $data =~ $re_csi ]]; then
      p=${BASH_REMATCH[1]} f=${BASH_REMATCH[2]}
      data=${data:${#BASH_REMATCH[0]}}
      case $f in
        H) if [[ -z $p ]]; then r=1 c=1; elif [[ $p =~ ^([0-9]+)\;([0-9]+)$ ]]; then r=${BASH_REMATCH[1]} c=${BASH_REMATCH[2]}; else VT_BAD+="[CUP $p]"; fi ;;
        J) if [[ $p == 2 ]]; then
             vt_snap
             [[ $VT_SNAP == *[!~$'\n']* ]] && VT_FRAMES+=("$VT_SNAP")
             for ((i = 0; i < rows; i++)); do g[i]=$blank; done
           elif [[ $p != 3 ]]; then VT_BAD+="[ED $p]"; fi ;;
        m) [[ $p =~ ^[0-9\;]*$ ]] || VT_BAD+="[SGR $p]" ;;
        h|l) if [[ $p == \?* ]]; then
               VT_MODES+="$p$f "
               [[ $p == '?1049' ]] && { [[ $f == h ]] && alt=1 || alt=0; }
             else VT_BAD+="[mode $p$f]"; fi ;;
        *) VT_BAD+="[CSI $p$f]" ;;
      esac
    elif [[ $data =~ $re_txt ]]; then
      t=${BASH_REMATCH[1]}
      data=${data:${#t}}
      ((alt)) || VT_BAD+="[text outside the alternate screen: ${t:0:20}]"
      if ((r < 1 || r > rows || c < 1 || c - 1 + ${#t} > cols)); then
        VT_BAD+="[text off screen at $r,$c]"
      else
        row=${g[r - 1]}
        g[r - 1]=${row:0:c - 1}$t${row:c - 1 + ${#t}}
        c=$((c + ${#t}))
      fi
    else
      printf -v t '%q' "${data:0:1}"
      VT_BAD+="[byte $t]"
      data=${data:1}
    fi
  done
  vt_snap
  VT_FINAL=$VT_SNAP
}

# rect_text FRAME FILE NAME : text inside layout rectangle NAME (rows joined,
# '~' = never written, removed)
rect_text() {
  local frame=$1 name r c h w i out=
  local -a rows_a
  read -r name r c h w < <(grep "^$3 " "$2")
  mapfile -t rows_a <<< "$frame"
  for ((i = 0; i < h; i++)); do out+=${rows_a[r - 1 + i]:c - 1:w}; done
  RECT=${out//\~/}
}

# tap NAME FILE : SGR press + release at the centre of layout rectangle NAME
tap() {
  local name r c h w
  read -r name r c h w < <(grep "^$1 " "$2")
  printf '\e[<0;%d;%dM\e[<0;%d;%dm' $((c + w / 2)) $((r + h / 2)) $((c + w / 2)) $((r + h / 2))
}

# pty_session NAME COLS ROWS EVENT... : run the touch UI in a pseudo-terminal
# with the test stream and feed EVENTs 0.3 s apart once the UI is up. An event
# "@resize CxR" resizes the terminal from outside (SIGWINCH). Sets prc;
# writes $tmp/NAME.cap and the stty state before/after.
pty_session() {
  local name=$1 cols=$2 rows=$3 cap="$tmp/$1.cap" k ev
  shift 3
  rm -f "$cap" "$tmp/$name.tty"
  {
    for ((k = 0; k < 150; k++)); do
      [[ -f $cap ]] && grep -qF $'\e[?1006h' "$cap" && break
      sleep 0.1
    done
    for ev in "$@"; do
      if [[ $ev == '@resize '* ]]; then
        ev=${ev#@resize }
        stty -F "$(cat "$tmp/$name.tty")" cols "${ev%x*}" rows "${ev#*x}"
        sleep 1
      else
        printf '%s' "$ev"
      fi
      sleep 0.3
    done
    sleep 1
  } | SHELL=/bin/bash timeout 90 script -qec "stty rows $rows cols $cols; tty > '$tmp/$name.tty'; stty -g > '$tmp/$name.stty0'; bash '$touch_sh' --test-random-source '$stream'; rc=\$?; stty -g > '$tmp/$name.stty1'; exit \$rc" /dev/null > "$cap" 2>&1
  prc=$?
}

# restored NAME : terminal fully restored after the session
restored() {
  [[ $VT_MODES == *'?1049h'*'?1000h'*'?1006h'*'?1006l'*'?1000l'*'?25h'*'?1049l'* && $VT_FINAL != *[!~$'\n']* ]] \
    && cmp -s "$tmp/$1.stty0" "$tmp/$1.stty1"
}

# expect ARGS... : first line dw-gen.sh prints from the test stream with ARGS
expect() { bash "$dw" --test-random-source "$stream" "$@" 2> /dev/null | head -n 1; }

pty_ok=1
command -v script > /dev/null 2>&1 || pty_ok=0
need_pty() {
  need_od "$1" || return 1
  ((pty_ok)) || { skp "$1" "script(1) not installed"; return 1; }
}

L=$tmp/layout.plain
if need_pty "touch: default session (GENERATE x2, HIDE, SHOW, QUIT)"; then
  pty_session default 40 20 "$(tap gen "$L")" "$(tap gen "$L")" "$(tap hide "$L")" "$(tap hide "$L")" "$(tap quit "$L")"
  vt_parse "$tmp/default.cap" 40 20
  line1=$(sed -n 1p "$expected") line2=$(sed -n 2p "$expected")
  rect_text "${VT_FRAMES[1]-}" "$L" phrase; p1=$RECT
  rect_text "${VT_FRAMES[2]-}" "$L" phrase; p2=$RECT
  rect_text "${VT_FRAMES[4]-}" "$L" phrase; p4=$RECT
  [[ $prc == 0 && ${#VT_FRAMES[@]} == 5 && $p1 == "$line1" && $p2 == "$line2" ]] \
    && ok "touch: GENERATE shows dw-gen.sh's 1st line, again its 2nd (same stream)" || bad "touch: GENERATE = dw-gen.sh" "rc=$prc frames=${#VT_FRAMES[@]} p1=$p1 p2=$p2"
  [[ ${VT_FRAMES[0]-} == *'TEST MODE: NOT RANDOM'* && ${VT_FRAMES[0]} == *'Tap GENERATE.'* && ${VT_FRAMES[1]-} == *"90.47b ${#line1}ch"* ]] \
    && ok "touch: test-mode banner, empty start, bits shown" || bad "touch: banner/bits"
  [[ ${VT_FRAMES[3]-} != *"${line2:3:12}"* && ${VT_FRAMES[3]-} == *'Hidden ('*' chars). Tap SHOW.'* && $p4 == "$line2" ]] \
    && ok "touch: HIDE masks the passphrase, SHOW brings it back" || bad "touch: HIDE/SHOW"
  [[ -z $VT_BAD ]] && ok "touch: nothing but UI reached the screen (only known sequences, all in the alternate screen)" || bad "touch: stray output" "${VT_BAD:0:200}"
  restored default && ok "touch: QUIT restores the terminal (mouse off, cursor on, alt screen off, cleared, stty restored)" || bad "touch: QUIT restore" "modes=$VT_MODES"
  printf '      40x20 screen after GENERATE (no Termux:API; ~ = untouched cell):\n'
  printf '%s' "${VT_FRAMES[1]-}" | sed 's/^/      |/; s/~/ /g'
fi

if need_pty "touch: taps + / prefix / separator"; then
  pty_session taps 40 20 "$(tap plus "$L")" "$(tap prefix "$L")" "$(tap sep "$L")" "$(tap gen "$L")" q
  vt_parse "$tmp/taps.cap" 40 20
  rect_text "${VT_FRAMES[1]-}" "$L" count; c1=$RECT
  rect_text "${VT_FRAMES[4]-}" "$L" phrase; p=$RECT
  want=$(expect --words 8 --no-prefix --separator -)
  [[ $prc == 0 && $c1 == *8*103.40b* && ${VT_FRAMES[2]-} == *'Prefix 1!A: off'* && ${VT_FRAMES[3]-} == *'Sep: -'* && $p == "$want" ]] \
    && ok "touch: taps [+] [prefix] [sep] -> same as --words 8 --no-prefix -s -" || bad "touch: taps" "rc=$prc count=$c1 got=$p want=$want"
fi

if need_pty "touch: keys"; then
  pty_session keys 40 20 0 $'\e[B' $'\e[D' - - - s s p g q
  vt_parse "$tmp/keys.cap" 40 20
  rect_text "${VT_FRAMES[10]-}" "$L" phrase; p=$RECT
  want=$(expect --words 5 --no-prefix --separator ' ')
  [[ $prc == 0 && $p == "$want" && -z $VT_BAD ]] && ok "touch: keys 0, arrows, -, s, p, g -> same as --words 5 --no-prefix -s ' '" || bad "touch: keys" "rc=$prc got=[$p] want=[$want]"
fi

if need_pty "touch: quick pick 10"; then
  pty_session pick 40 20 "$(tap w10 "$L")" "$(tap gen "$L")" "$(tap w7 "$L")" "$(tap quit "$L")"
  vt_parse "$tmp/pick.cap" 40 20
  rect_text "${VT_FRAMES[2]-}" "$L" phrase; p=$RECT
  rect_text "${VT_FRAMES[3]-}" "$L" phrase; p3=$RECT
  want=$(expect --words 10)
  [[ $prc == 0 && $p == "$want" && $p3 == 'Tap GENERATE.' ]] && ok "touch: [10] -> --words 10; changing a setting clears the shown passphrase" || bad "touch: quick pick" "got=$p want=$want p3=$p3"
fi

if need_pty "touch: 64 words, full view"; then
  plus57=$(printf '%57s' ''); plus57=${plus57// /+}
  pty_session long 40 20 "$plus57" g "$(tap phrase "$L")" x q
  vt_parse "$tmp/long.cap" 40 20
  n=${#VT_FRAMES[@]}
  want=$(expect --words 64)
  full=${VT_FRAMES[n - 2]-}
  mapfile -t fr <<< "$full"
  p=; for ((i = 0; i < 19; i++)); do p+=${fr[i]}; done; p=${p//\~/}
  [[ $prc == 0 && ${VT_FRAMES[n - 3]-} == *'... tap here to see all'* && ${VT_FRAMES[n - 3]} == *"827.19b ${#want}ch"* && $p == "$want" ]] \
    && ok "touch: 64 words overflow -> tap shows the whole passphrase full-screen" || bad "touch: full view" "rc=$prc n=$n got=${p:0:60} want=${want:0:60}"
fi

if need_pty "touch: COPY via Termux:API stub"; then
  LC=$tmp/layout.clip
  rm -f "$tmp/clipdir"/*
  PATH=$stubpath CLIPDIR=$tmp/clipdir pty_session clip 40 20 "$(tap gen "$LC")" "$(tap copy "$LC")" "$(tap clear "$LC")" "$(tap quit "$LC")"
  vt_parse "$tmp/clip.cap" 40 20
  line1=$(sed -n 1p "$expected")
  printf '%s' "$line1" > "$tmp/want.clip"
  if [[ $prc == 0 ]] && cmp -s "$tmp/clipdir/clip.0" "$tmp/want.clip" && [[ $(cat "$tmp/clipdir/argc.0") == 0 && ! -s $tmp/clipdir/clip.1 && -e $tmp/clipdir/clip.1 && ! -e $tmp/clipdir/clip.2 ]]; then
    ok "touch: COPY pipes exactly the passphrase on stdin (no argv), CLEAR sets it empty, nothing else copied"
  else
    bad "touch: COPY" "rc=$prc files=$(ls "$tmp/clipdir" | tr '\n' ' ')"
  fi
  [[ ${VT_FRAMES[1]-} == *COPY*'CLEAR CLIPBOARD'*'Clipboard: other apps & keyboards see it'* && ${VT_FRAMES[2]-} == *'Copied. Clear it when done.'* && ${VT_FRAMES[3]-} == *'Clipboard cleared'* && -z $VT_BAD ]] \
    && ok "touch: COPY / CLEAR CLIPBOARD buttons, warning line and status shown" || bad "touch: COPY UI" "${VT_BAD:0:200}"
  printf '      40x20 screen after GENERATE (with Termux:API):\n'
  printf '%s' "${VT_FRAMES[1]-}" | sed 's/^/      |/; s/~/ /g'
fi

if need_pty "touch: Ctrl-C"; then
  pty_session ctrlc 40 20 "$(tap gen "$L")" $'\003'
  vt_parse "$tmp/ctrlc.cap" 40 20
  [[ $prc == 130 ]] && restored ctrlc && ok "touch: Ctrl-C exits 130 and restores the terminal" || bad "touch: Ctrl-C" "rc=$prc modes=$VT_MODES"
fi

if need_pty "touch: SIGWINCH"; then
  pty_session winch 40 20 "@resize 50x24" q
  vt_parse "$tmp/winch.cap" 50 24
  n=${#VT_FRAMES[@]}
  mapfile -t fr <<< "${VT_FRAMES[n - 1]-}"
  [[ $prc == 0 && $n == 2 && ${fr[7]:40:10} == '          ' && ${fr[22]-} == *QUIT* ]] \
    && ok "touch: terminal resize (SIGWINCH) redraws at the new size" || bad "touch: SIGWINCH" "rc=$prc frames=$n row8=[${fr[7]-}]"
fi

printf '\n%d passed, %d failed, %d skipped\n' "$pass" "$fail" "$skip"
((fail == 0)) || exit 1
((skip == 0)) || { printf 'INCOMPLETE: some tests were skipped\n'; exit 3; }
exit 0
