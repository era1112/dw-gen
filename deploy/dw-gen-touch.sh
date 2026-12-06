#!/usr/bin/env bash
# dw-gen-touch: tap-driven full-screen front end for dw-gen.sh, made for Termux
# on Android and usable in any xterm-compatible terminal. It sources dw-gen.sh
# from its own directory (library mode) and uses that file's core and its
# embedded, SHA256-checked word list. It has no word list or algorithm of its
# own. See README.md, section "Termux (Android)".

# --- shell guard: these lines must stay parseable by dash/POSIX sh ---------
if [ -z "${BASH_VERSION:-}" ]; then
  echo "dw-gen-touch: this script needs bash 4.4 or newer; run it as: bash $0" >&2
  exit 1
fi
case "$BASH_VERSION" in
  [0-3].*|4.[0-3].*|4.[0-3])
    echo "dw-gen-touch: bash $BASH_VERSION is too old; bash 4.4 or newer is required" >&2
    exit 1
    ;;
esac
# --- end of shell guard -----------------------------------------------------

set -u
set +x

DWT_VERSION=1.0.0
# Pinned independently of dw-gen.sh, so a dw-gen.sh whose list and hash were
# both swapped is still refused.
DWT_PINNED_SHA256=addd35536511597a02fa0a9ff1e5284677b8883b83e986e43f15a3db996b903e
DWT_MIN_COLS=40
DWT_MAX_W=60

dwt_die() { printf 'dw-gen-touch: error: %s\n' "$1" >&2; exit 1; }
dwt_usage_die() {
  printf 'dw-gen-touch: usage error: %s\n' "$1" >&2
  printf "Try 'bash dw-gen-touch.sh --help'.\n" >&2
  exit 2
}

dwt_help() {
  printf '%s\n' \
"dw-gen-touch $DWT_VERSION - tap-driven diceware passphrases (EFF long list)" \
"" \
"Usage: bash dw-gen-touch.sh" \
"" \
"Full-screen UI for touch screens (Termux) and mouse; needs dw-gen.sh in the" \
"same directory. Tap the buttons, or use keys:" \
"  + / -  or arrows   more / fewer words (1..64)" \
"  7 / 0              7 words (90 bits) / 10 words (129 bits)" \
"  p                  prefix 1!A on/off" \
"  s                  separator: none, -, space" \
"  g, Enter, Space    generate" \
"  h                  hide / show" \
"  v                  view the whole passphrase full-screen" \
"  c / x              copy / clear clipboard (Termux:API only)" \
"  q                  quit (clears the screen and scrollback)" \
"" \
"Nothing is ever copied automatically." >&2
}

# --- locate dw-gen.sh and load it as a library ------------------------------
dwt_self=${BASH_SOURCE[0]-}
case $dwt_self in
  */*) DWT_DIR=${dwt_self%/*} ;;
  *)   DWT_DIR=. ;;
esac
DWT_LIB=$DWT_DIR/dw-gen.sh
[[ -f $DWT_LIB && -r $DWT_LIB ]] || dwt_die "cannot find dw-gen.sh next to this script (looked for $DWT_LIB)"

# Refuse a dw-gen.sh without library mode: sourcing it would run its CLI.
dwt_libmode=0
while IFS= read -r dwt_line; do
  [[ $dwt_line == __WORDLIST__ ]] && break
  if [[ $dwt_line == 'if (return 0 2>/dev/null); then' ]]; then
    dwt_libmode=1
    break
  fi
done < "$DWT_LIB"
((dwt_libmode)) || dwt_die "$DWT_LIB has no library mode (too old or modified); use the dw-gen.sh that came with this script"
unset dwt_line dwt_libmode

# shellcheck source=dw-gen.sh
. "$DWT_LIB" || dwt_die "loading $DWT_LIB failed"
declare -F dw_load_list dw_passphrase dw_rand_reset dwg_bits > /dev/null \
  || dwt_die "$DWT_LIB does not define the dw-gen core"
[[ $DW_LIST_SHA256 == "$DWT_PINNED_SHA256" ]] \
  || dwt_die "$DWT_LIB pins an unexpected word list hash ($DW_LIST_SHA256)"

# --- UI state -----------------------------------------------------------------
DWT_N=7                      # words
DWT_PREFIX_ON=1
DWT_SEPS=('' '-' ' ')
DWT_SEP_NAMES=(none - space)
DWT_SEP_IDX=0
DWT_HIDDEN=0
DWT_HAVE=0                   # a passphrase is in DW_PASSPHRASE
DWT_PN=0                     # word count of that passphrase
DWT_FULL=0                   # full-screen passphrase view
DWT_STATUS=
DWT_SRC=/dev/urandom
DWT_TEST=0
DWT_CLIP=0
DWT_ROWS=24
DWT_COLS=80
DWT_WINCH=0
DWT_TTY_ON=0
DWT_STTY=
DWT_BUF=
DWT_LINES=()
DWT_PREFIX='1!A'

# Layout: parallel arrays, one entry per rectangle (row, col 1-based).
L_NAME=() L_R=() L_C=() L_H=() L_W=()
DWT_FITS=0
DWT_W=40

dwt_rect() { L_NAME+=("$1"); L_R+=("$2"); L_C+=("$3"); L_H+=("$4"); L_W+=("$5"); }

# dwt_layout COLS ROWS : fills L_* and DWT_FITS for this screen size.
# Rows: 1 header | 2-4 words | 5-7 prefix, separator | 8-10 GENERATE |
# passphrase area (the rest) | HIDE, COPY | CLEAR CLIPBOARD, QUIT | warning.
# Without termux-clipboard-set: HIDE, QUIT only and no warning line.
dwt_layout() {
  local cols=$1 rows=$2 W cw half ph r
  L_NAME=() L_R=() L_C=() L_H=() L_W=()
  W=$cols
  ((W > DWT_MAX_W)) && W=$DWT_MAX_W
  DWT_W=$W
  if ((DWT_CLIP)); then
    ph=$((rows - 10 - 6 - 1))
  else
    ph=$((rows - 10 - 3))
  fi
  DWT_FITS=1
  ((cols >= DWT_MIN_COLS && ph >= 2)) || { DWT_FITS=0; return 0; }
  cw=$((W / 5))
  half=$((W / 2))
  dwt_rect header 1 1 1 "$W"
  dwt_rect minus 2 1 3 $((cw - 1))
  dwt_rect count 2 $((cw + 1)) 3 $((cw - 1))
  dwt_rect plus 2 $((2 * cw + 1)) 3 $((cw - 1))
  dwt_rect w7 2 $((3 * cw + 1)) 3 $((cw - 1))
  dwt_rect w10 2 $((4 * cw + 1)) 3 $((W - 4 * cw))
  dwt_rect prefix 5 1 3 $((half - 1))
  dwt_rect sep 5 $((half + 1)) 3 $((W - half))
  dwt_rect gen 8 1 3 "$W"
  dwt_rect phrase 11 1 "$ph" "$W"
  r=$((11 + ph))
  if ((DWT_CLIP)); then
    dwt_rect hide "$r" 1 3 $((half - 1))
    dwt_rect copy "$r" $((half + 1)) 3 $((W - half))
    dwt_rect clear $((r + 3)) 1 3 $((half - 1))
    dwt_rect quit $((r + 3)) $((half + 1)) 3 $((W - half))
    dwt_rect warn $((r + 6)) 1 1 "$W"
  else
    dwt_rect hide "$r" 1 3 $((half - 1))
    dwt_rect quit "$r" $((half + 1)) 3 $((W - half))
  fi
}

dwt_size() {
  local s r= c=
  s=$(stty size 2> /dev/null) || s=
  # stty size prints "rows cols"
  if [[ $s =~ ^([0-9]+)\ ([0-9]+)$ ]]; then
    r=${BASH_REMATCH[1]} c=${BASH_REMATCH[2]}
  elif command -v tput > /dev/null 2>&1; then
    r=$(tput lines 2> /dev/null) || r=
    c=$(tput cols 2> /dev/null) || c=
  fi
  [[ $r =~ ^[0-9]+$ && $r -gt 0 ]] || r=24
  [[ $c =~ ^[0-9]+$ && $c -gt 0 ]] || c=80
  DWT_ROWS=$r DWT_COLS=$c
}

# --- drawing ---------------------------------------------------------------------
# Everything is ASCII and positioned with CUP; no newline is ever printed.
DWT_RESET=$'\e[0m'
DWT_ST_BTN=$'\e[0;7m'
DWT_ST_ON=$'\e[0;30;46m'
DWT_ST_GEN=$'\e[0;1;30;42m'
DWT_ST_QUIT=$'\e[0;1;37;41m'
DWT_ST_DIM=$'\e[0;2m'
DWT_ST_BOLD=$'\e[0;1m'
DWT_ST_WARN=$'\e[0;1;31m'

dwt_at() { DWT_BUF+=$'\e['"$1;$2"'H'; }

# dwt_find NAME : index of NAME in L_NAME into DWT_I (or -1)
dwt_find() {
  local i
  DWT_I=-1
  for ((i = 0; i < ${#L_NAME[@]}; i++)); do
    [[ ${L_NAME[i]} == "$1" ]] && { DWT_I=$i; return 0; }
  done
  return 1
}

# dwt_text ROW COL WIDTH STYLE TEXT : text cut to WIDTH
dwt_text() {
  dwt_at "$1" "$2"
  DWT_BUF+=$4${5:0:$3}$DWT_RESET
}

# dwt_button NAME STYLE LABEL [TOPLABEL] [BOTTOMLABEL]
dwt_button() {
  local name=$1 style=$2 label=$3 top=${4-} bottom=${5-} r c h w i pad blank line
  dwt_find "$name" || return 0
  r=${L_R[DWT_I]} c=${L_C[DWT_I]} h=${L_H[DWT_I]} w=${L_W[DWT_I]}
  printf -v blank '%*s' "$w" ''
  for ((i = 0; i < h; i++)); do
    line=$blank
    if ((i == h / 2)); then
      line=${label:0:w}
    elif ((i == 0)) && [[ -n $top ]]; then
      line=${top:0:w}
    elif ((i == h - 1)) && [[ -n $bottom ]]; then
      line=${bottom:0:w}
    fi
    pad=$(((w - ${#line}) / 2))
    printf -v line '%*s%s%*s' "$pad" '' "$line" $((w - pad - ${#line})) ''
    dwt_at $((r + i)) "$c"
    DWT_BUF+=$style$line$DWT_RESET
  done
}

# dwt_wrap TEXT WIDTH : DWT_LINES = TEXT cut into lines of at most WIDTH,
# breaking after a '-' or ' ' when there is one, otherwise hard.
dwt_wrap() {
  local s=$1 w=$2 cut i ch
  DWT_LINES=()
  while ((${#s} > w)); do
    cut=0
    for ((i = w; i > 0; i--)); do
      ch=${s:i-1:1}
      if [[ $ch == - || $ch == ' ' ]]; then cut=$i; break; fi
    done
    ((cut == 0)) && cut=$w
    DWT_LINES+=("${s:0:cut}")
    s=${s:cut}
  done
  DWT_LINES+=("$s")
  s=
}

dwt_draw_small() {
  dwt_text 1 1 "$DWT_COLS" "$DWT_ST_WARN" "Screen too small: ${DWT_COLS}x${DWT_ROWS}"
  dwt_text 2 1 "$DWT_COLS" "" "Need ${DWT_MIN_COLS} cols x 20 rows."
  dwt_text 3 1 "$DWT_COLS" "" "Rotate or pinch to zoom out."
  dwt_text 4 1 "$DWT_COLS" "" "q or a tap: quit"
}

dwt_draw_full() {
  local i n
  dwt_wrap "$DW_PASSPHRASE" "$DWT_COLS"
  n=$((DWT_ROWS - 1))
  for ((i = 0; i < ${#DWT_LINES[@]} && i < n; i++)); do
    dwt_text $((i + 1)) 1 "$DWT_COLS" "$DWT_ST_BOLD" "${DWT_LINES[i]}"
  done
  DWT_LINES=()
  dwt_text "$DWT_ROWS" 1 "$DWT_COLS" "$DWT_ST_DIM" "Tap anywhere or press a key to go back"
}

dwt_draw_main() {
  local left right lstyle prefix_label sep_label i n r c h w
  # header
  if ((DWT_TEST)); then left='TEST MODE: NOT RANDOM' lstyle=$DWT_ST_WARN; else left=dw-gen lstyle=$DWT_ST_BOLD; fi
  right=
  if [[ -n $DWT_STATUS ]]; then
    right=$DWT_STATUS
    ((DWT_TEST && ${#left} + 1 + ${#right} > DWT_W)) && left=TEST
  elif ((DWT_HAVE)); then
    dwg_bits "$DWT_PN"
    right="$DWG_BITS bits, ${#DW_PASSPHRASE} chars"
    if ((${#left} + 1 + ${#right} > DWT_W)); then
      right="${DWG_BITS}b ${#DW_PASSPHRASE}ch"
    fi
  fi
  dwt_text 1 1 "$DWT_W" "$lstyle" "$left"
  if [[ -n $right ]]; then
    ((${#right} > DWT_W - ${#left} - 1)) && right=${right:0:DWT_W - ${#left} - 1}
    dwt_text 1 $((DWT_W - ${#right} + 1)) "${#right}" "$DWT_ST_BOLD" "$right"
  fi
  # words
  dwg_bits "$DWT_N"
  dwt_button minus "$DWT_ST_BTN" '-'
  dwt_button count "$DWT_ST_BOLD" "$DWT_N" words "${DWG_BITS}b"
  dwt_button plus "$DWT_ST_BTN" '+'
  if ((DWT_N == 7)); then dwt_button w7 "$DWT_ST_ON" 7; else dwt_button w7 "$DWT_ST_BTN" 7; fi
  if ((DWT_N == 10)); then dwt_button w10 "$DWT_ST_ON" 10; else dwt_button w10 "$DWT_ST_BTN" 10; fi
  # options
  if ((DWT_PREFIX_ON)); then
    dwt_button prefix "$DWT_ST_ON" "Prefix 1!A: on"
  else
    dwt_button prefix "$DWT_ST_BTN" "Prefix 1!A: off"
  fi
  dwt_button sep "$DWT_ST_BTN" "Sep: ${DWT_SEP_NAMES[DWT_SEP_IDX]}"
  dwt_button gen "$DWT_ST_GEN" GENERATE
  # passphrase
  dwt_find phrase
  r=${L_R[DWT_I]} c=${L_C[DWT_I]} h=${L_H[DWT_I]} w=${L_W[DWT_I]}
  if ((!DWT_HAVE)); then
    dwt_text "$r" "$c" "$w" "$DWT_ST_DIM" "Tap GENERATE."
  elif ((DWT_HIDDEN)); then
    dwt_text "$r" "$c" "$w" "$DWT_ST_DIM" "Hidden (${#DW_PASSPHRASE} chars). Tap SHOW."
  else
    dwt_wrap "$DW_PASSPHRASE" "$w"
    n=${#DWT_LINES[@]}
    if ((n > h)); then
      for ((i = 0; i < h - 1; i++)); do
        dwt_text $((r + i)) "$c" "$w" "$DWT_ST_BOLD" "${DWT_LINES[i]}"
      done
      dwt_text $((r + h - 1)) "$c" "$w" "$DWT_ST_WARN" "... tap here to see all"
    else
      for ((i = 0; i < n; i++)); do
        dwt_text $((r + i)) "$c" "$w" "$DWT_ST_BOLD" "${DWT_LINES[i]}"
      done
    fi
    DWT_LINES=()
  fi
  # bottom
  if ((DWT_HIDDEN)); then dwt_button hide "$DWT_ST_BTN" SHOW; else dwt_button hide "$DWT_ST_BTN" HIDE; fi
  dwt_button copy "$DWT_ST_BTN" COPY
  dwt_button clear "$DWT_ST_BTN" 'CLEAR CLIPBOARD'
  dwt_button quit "$DWT_ST_QUIT" QUIT
  if dwt_find warn; then
    dwt_text "${L_R[DWT_I]}" 1 "$DWT_W" "$DWT_ST_WARN" 'Clipboard: other apps & keyboards see it'
  fi
}

dwt_redraw() {
  DWT_BUF=$'\e[0m\e[H\e[2J'
  dwt_layout "$DWT_COLS" "$DWT_ROWS"
  if ((!DWT_FITS)); then
    dwt_draw_small
  elif ((DWT_FULL)); then
    dwt_draw_full
  else
    dwt_draw_main
  fi
  printf '%s' "$DWT_BUF"
  DWT_BUF=
}

# --- terminal setup and restore ---------------------------------------------------
dwt_restore() {
  ((DWT_TTY_ON)) || return 0
  DWT_TTY_ON=0
  # mouse and focus reporting off, colours off, clear the alternate screen and
  # scrollback, cursor on, back to the normal screen, clear that too
  printf '\e[?1004l\e[?1006l\e[?1000l\e[0m\e[H\e[2J\e[3J\e[?25h\e[?1049l\e[H\e[2J\e[3J'
  if [[ -n $DWT_STTY ]]; then
    stty "$DWT_STTY" 2> /dev/null || stty sane 2> /dev/null
  else
    stty sane 2> /dev/null
  fi
  return 0
}

dwt_cleanup() {
  DW_PASSPHRASE=
  DWT_BUF=
  DWT_LINES=()
  dw_rand_reset ''
  dwt_restore
}

dwt_setup_tty() {
  DWT_STTY=$(stty -g 2> /dev/null) || dwt_die "stty cannot read the terminal settings"
  trap dwt_cleanup EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  trap 'exit 129' HUP
  trap '' TSTP
  trap 'DWT_WINCH=1' WINCH
  DWT_TTY_ON=1
  stty -echo -icanon -ixon min 1 time 0 2> /dev/null || dwt_die "stty cannot set raw input"
  # alternate screen, cursor off, mouse clicks (SGR encoding), focus events
  printf '\e[?1049h\e[?25l\e[?1000h\e[?1006h\e[?1004h'
}

# --- input ------------------------------------------------------------------------
# dwt_read_event : EV=key (EV_KEY) | press (EV_X, EV_Y) | release | focusout |
# other. Returns 1 on timeout (0.5 s, so a pending SIGWINCH gets handled),
# 2 on end of input.
dwt_ord() { printf -v DWT_ORDV '%d' "'$1"; }
DWT_RE_SGR='^<([0-9]+);([0-9]+);([0-9]+)([Mm])$'   # body of ESC [ < b ; x ; y M/m

dwt_read_event() {
  local c rc seq b
  EV=other EV_KEY= EV_X=0 EV_Y=0
  IFS= read -rN1 -t 0.5 c
  rc=$?
  ((rc > 128)) && return 1
  ((rc != 0)) && return 2
  if [[ $c != $'\e' ]]; then
    EV=key EV_KEY=$c
    return 0
  fi
  IFS= read -rN1 -t 0.1 c || { EV=key EV_KEY=esc; return 0; }
  if [[ $c != '[' && $c != O ]]; then
    EV=key EV_KEY=esc
    return 0
  fi
  seq=
  while IFS= read -rN1 -t 0.1 c; do
    seq+=$c
    dwt_ord "$c"
    ((DWT_ORDV >= 64 && DWT_ORDV <= 126)) && break
    ((${#seq} > 40)) && break
  done
  if [[ $seq =~ $DWT_RE_SGR ]]; then
    b=${BASH_REMATCH[1]}
    EV_X=${BASH_REMATCH[2]} EV_Y=${BASH_REMATCH[3]}
    if [[ ${BASH_REMATCH[4]} == m ]]; then
      EV=release
    elif ((b == 0)); then
      EV=press          # plain left button / finger tap; no wheel, motion, modifiers
    fi
    return 0
  fi
  case $seq in
    A|C) EV=key EV_KEY=+ ;;
    B|D) EV=key EV_KEY=- ;;
    O)   EV=focusout ;;
  esac
  return 0
}

# dwt_hit X Y : name of the button under (X, Y) into DWT_HIT
dwt_hit() {
  local x=$1 y=$2 i
  DWT_HIT=
  for ((i = 0; i < ${#L_NAME[@]}; i++)); do
    case ${L_NAME[i]} in header|count|warn) continue ;; esac
    if ((y >= L_R[i] && y < L_R[i] + L_H[i] && x >= L_C[i] && x < L_C[i] + L_W[i])); then
      DWT_HIT=${L_NAME[i]}
      return 0
    fi
  done
  return 1
}

# --- actions ------------------------------------------------------------------------
dwt_forget() { DW_PASSPHRASE=; DWT_HAVE=0; DWT_PN=0; }

dwt_set_words() {
  local n=$1
  ((n < 1)) && n=1
  ((n > 64)) && n=64
  if ((n != DWT_N)); then
    DWT_N=$n
    dwt_forget
  fi
}

dwt_generate() {
  local prefix=
  ((DWT_PREFIX_ON)) && prefix=$DWT_PREFIX
  dwt_forget
  if dw_passphrase "$DWT_SRC" "$DWT_N" "${DWT_SEPS[DWT_SEP_IDX]}" "$prefix"; then
    DWT_HAVE=1
    DWT_PN=$DWT_N
  else
    DW_PASSPHRASE=
    DWT_STATUS="Error: $DW_ERR"
  fi
}

# The passphrase goes to termux-clipboard-set on stdin, written by the printf
# builtin; it is never an argument of any command.
dwt_clip_set() {
  if command -v timeout > /dev/null 2>&1; then
    # termux-api commands hang when the Termux:API app is not installed
    timeout 10 termux-clipboard-set > /dev/null 2>&1
  else
    termux-clipboard-set > /dev/null 2>&1
  fi
}

dwt_copy() {
  ((DWT_CLIP)) || return 0
  if ((!DWT_HAVE)); then
    DWT_STATUS='Nothing to copy'
  elif printf '%s' "$DW_PASSPHRASE" | dwt_clip_set; then
    DWT_STATUS='Copied. Clear it when done.'
  else
    DWT_STATUS='Copy failed (Termux:API app?)'
  fi
}

dwt_clear_clip() {
  ((DWT_CLIP)) || return 0
  if printf '' | dwt_clip_set; then
    DWT_STATUS='Clipboard cleared'
  else
    DWT_STATUS='Clear failed (Termux:API app?)'
  fi
}

# dwt_action NAME : apply one button/key action. Returns 1 for "nothing done"
# (no redraw needed).
dwt_action() {
  DWT_STATUS=
  case $1 in
    minus)  dwt_set_words $((DWT_N - 1)) ;;
    plus)   dwt_set_words $((DWT_N + 1)) ;;
    w7)     dwt_set_words 7 ;;
    w10)    dwt_set_words 10 ;;
    prefix) DWT_PREFIX_ON=$((1 - DWT_PREFIX_ON)); dwt_forget ;;
    sep)    DWT_SEP_IDX=$(((DWT_SEP_IDX + 1) % 3)); dwt_forget ;;
    gen)    dwt_generate ;;
    hide)   DWT_HIDDEN=$((1 - DWT_HIDDEN)) ;;
    copy)   dwt_copy ;;
    clear)  dwt_clear_clip ;;
    phrase) ((DWT_HAVE && !DWT_HIDDEN)) && DWT_FULL=1 ;;
    quit)   exit 0 ;;
    redraw) ;;
    *)      return 1 ;;
  esac
  return 0
}

dwt_key_action() {
  case $1 in
    +|=)              DWT_ACT=plus ;;
    -|_)              DWT_ACT=minus ;;
    7)                DWT_ACT=w7 ;;
    0)                DWT_ACT=w10 ;;
    p|P)              DWT_ACT=prefix ;;
    s|S)              DWT_ACT=sep ;;
    g|G|' '|$'\n'|$'\r') DWT_ACT=gen ;;
    h|H)              DWT_ACT=hide ;;
    v|V)              DWT_ACT=phrase ;;
    c|C)              DWT_ACT=copy ;;
    x|X)              DWT_ACT=clear ;;
    q|Q)              DWT_ACT=quit ;;
    $'\f')            DWT_ACT=redraw ;;
    *)                DWT_ACT= ;;
  esac
}

dwt_loop() {
  local rc
  dwt_size
  dwt_redraw
  while :; do
    dwt_read_event
    rc=$?
    # bash runs the WINCH trap only once read returns (event or 0.5 s
    # timeout); lay out again before acting on a tap made on the new screen.
    if ((DWT_WINCH)); then
      DWT_WINCH=0
      dwt_size
      dwt_redraw
    fi
    ((rc == 1)) && continue
    ((rc == 2)) && exit 0
    if [[ $EV == focusout ]]; then
      # best effort: mask before the app goes to the background
      if ((DWT_HAVE && !DWT_HIDDEN)); then
        DWT_HIDDEN=1 DWT_FULL=0
        dwt_redraw
      fi
      continue
    fi
    [[ $EV == key || $EV == press ]] || continue
    if ((!DWT_FITS)); then
      [[ $EV == press || $EV_KEY == q || $EV_KEY == Q ]] && exit 0
      continue
    fi
    if ((DWT_FULL)); then
      DWT_FULL=0
      dwt_redraw
      continue
    fi
    if [[ $EV == press ]]; then
      dwt_hit "$EV_X" "$EV_Y" || continue
      DWT_ACT=$DWT_HIT
    else
      dwt_key_action "$EV_KEY"
      [[ -n $DWT_ACT ]] || continue
    fi
    dwt_action "$DWT_ACT" && dwt_redraw
  done
}

dwt_main() {
  local testsrc= dump=
  while (($#)); do
    case $1 in
      -h|--help) dwt_help; exit 0 ;;
      --version) printf 'dw-gen-touch %s\n' "$DWT_VERSION" >&2; exit 0 ;;
      --test-random-source) (($# >= 2)) || dwt_usage_die "$1 needs a value"; testsrc=$2; shift 2 ;;
      --dump-layout) (($# >= 2)) || dwt_usage_die "$1 needs a value"; dump=$2; shift 2 ;;
      *) dwt_usage_die "unknown argument: $1" ;;
    esac
  done

  command -v termux-clipboard-set > /dev/null 2>&1 && DWT_CLIP=1

  if [[ -n $dump ]]; then
    # Hidden, for tests: print the button rectangles for COLSxROWS.
    [[ $dump =~ ^([0-9]{1,4})x([0-9]{1,4})$ ]] || dwt_usage_die "--dump-layout needs COLSxROWS"
    dwt_layout $((10#${BASH_REMATCH[1]})) $((10#${BASH_REMATCH[2]}))
    local i
    printf 'fits %d\n' "$DWT_FITS"
    for ((i = 0; i < ${#L_NAME[@]}; i++)); do
      printf '%s %d %d %d %d\n' "${L_NAME[i]}" "${L_R[i]}" "${L_C[i]}" "${L_H[i]}" "${L_W[i]}"
    done
    exit 0
  fi

  if [[ -n $testsrc ]]; then
    [[ -r $testsrc ]] || dwt_die "cannot read test random source: $testsrc"
    DWT_SRC=$testsrc
    DWT_TEST=1
  elif [[ ! -e /dev/urandom ]]; then
    dwt_die "/dev/urandom is missing; refusing to run without the kernel CSPRNG"
  fi

  dw_load_list "$DWT_LIB" __WORDLIST__ || dwt_die "embedded list in $DWT_LIB: $DW_ERR"

  [[ -t 0 && -t 1 ]] || dwt_die "needs a terminal on stdin and stdout (for scripts use dw-gen.sh)"

  dwt_setup_tty
  dw_rand_reset "$DWT_SRC"
  dwt_loop
}

dwt_main "$@"
exit $?
