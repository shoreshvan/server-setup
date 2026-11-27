#!/usr/bin/env bash
# ============================================================
#  Server Setup Toolkit
#  Interactive menu for preparing fresh Ubuntu/Debian servers
#  Usage: sudo ./server-setup.sh
# ============================================================

# ---------- Integrity check (runs before the rest of the file is even parsed) ----------
# A space or a Windows CR after a line-ending backslash breaks bash's parser. That happens when
# the file is copy-pasted or re-saved by some editors. If found, run a cleaned temporary copy.
if [[ "${BASH_SOURCE[0]}" == "$0" && -z "${SERVER_SETUP_CLEAN:-}" && -r "$0" ]]; then
  if LC_ALL=C grep -qE $'\\\\[ \t\r]+$|\r' "$0" 2>/dev/null; then
    _clean=$(mktemp /tmp/server-setup.XXXXXX) || { echo "Cannot create a temporary file." >&2; exit 1; }
    sed 's/[[:space:]]*$//' "$0" > "$_clean"
    echo "Note: this file has stray spaces/CR characters (copy/paste damage); running a cleaned temporary copy." >&2
    echo "      Fix the original for good with:  sed -i 's/[[:space:]]*\$//' \"$0\"" >&2
    SERVER_SETUP_CLEAN="$_clean" exec bash "$_clean" "$@"
  fi
fi

set -u

# Box drawing and bars need a UTF-8 locale (also keeps string widths correct)
case "${LC_ALL:-${LC_CTYPE:-${LANG:-}}}" in
  *[Uu][Tt][Ff]-8*|*[Uu][Tt][Ff]8*) ;;
  *) export LC_ALL=C.UTF-8 ;;
esac

VERSION="2.6.0"
LOG="${SERVER_SETUP_LOG:-/var/log/server-setup.log}"

# ---------- Sanity checks ----------
if (( BASH_VERSINFO[0] < 4 || (BASH_VERSINFO[0] == 4 && BASH_VERSINFO[1] < 4) )); then
  echo "Bash 4.4 or newer is required." >&2
  exit 1
fi

if [[ ${EUID} -ne 0 ]]; then
  if command -v sudo >/dev/null 2>&1; then
    exec sudo -E bash "$0" "$@"
  else
    echo "This script must be run as root." >&2
    exit 1
  fi
fi

require_tty() {
  if [[ ! -t 0 || ! -t 1 ]]; then
    echo "Please run this script in an interactive terminal." >&2
    exit 1
  fi
}

mkdir -p "$(dirname "$LOG")" && touch "$LOG"

# ---------- Colors & theme ----------
# NO_COLOR=1 (or TERM=dumb) gives plain output. COLORTERM=truecolor enables smooth gradients.
UI_COLOR=1
if [[ -n ${NO_COLOR:-} || ${TERM:-} == dumb ]]; then UI_COLOR=0; fi
TRUECOLOR=0
[[ ${COLORTERM:-} == *truecolor* || ${COLORTERM:-} == *24bit* ]] && TRUECOLOR=1

if (( UI_COLOR )); then
  RST=$'\e[0m'; BOLD=$'\e[1m'
  RED=$'\e[38;5;203m'; GRN=$'\e[38;5;114m'; YEL=$'\e[38;5;221m'
  BLU=$'\e[38;5;75m';  MAG=$'\e[38;5;176m'; CYN=$'\e[38;5;80m'
  GRY=$'\e[38;5;245m'; WHT=$'\e[38;5;255m'; LGRY=$'\e[38;5;250m'; DGRY=$'\e[38;5;238m'
  SELBG=$'\e[48;5;236m'
else
  RST=""; BOLD=""; RED=""; GRN=""; YEL=""; BLU=""; MAG=""; CYN=""; GRY=""; WHT=""; LGRY=""; DGRY=""; SELBG=""
fi

declare -gA SM_GROUP=() SM_BADGE=()   # optional group titles / badges used by select_menu
SM_REDRAW=0                            # 1 = select_menu returns -1 when the window is resized
BANNER_H=14

# ---------- Themes (accent colours) ----------
UI_THEME=ocean
UI_CONF="${SERVER_SETUP_CONF:-${XDG_CONFIG_HOME:-${HOME:-/root}/.config}/server-setup/ui.conf}"
GR_FROM=(0 220 255); GR_TO=(180 100 235); UI_GRAD256=(51 45 39 33 69 105 141 177)

# ui_theme_apply NAME  -> ocean | emerald | sunset | mono
ui_theme_apply() {
  case ${1:-ocean} in
    emerald) UI_THEME=emerald; GR_FROM=(80 235 150);  GR_TO=(0 170 255);   UI_GRAD256=(84 83 48 49 43 37 38 33)
             UI_RAMP=(36 42 48 49 50 44 38 32); ACC=48;  ACC2=43 ;;
    sunset)  UI_THEME=sunset;  GR_FROM=(255 190 70);  GR_TO=(255 90 150);  UI_GRAD256=(220 214 208 203 204 198 199 163)
             UI_RAMP=(214 208 209 203 204 198 199 200); ACC=215; ACC2=204 ;;
    mono)    UI_THEME=mono;    GR_FROM=(240 240 240); GR_TO=(150 150 150); UI_GRAD256=(255 253 251 249 247 245 243 241)
             UI_RAMP=(250 249 248 247 246 245 244 243); ACC=252; ACC2=246 ;;
    *)       UI_THEME=ocean;   GR_FROM=(0 220 255);   GR_TO=(180 100 235); UI_GRAD256=(51 45 39 33 69 105 141 177)
             UI_RAMP=(39 38 44 43 79 78 114 120);      ACC=80;  ACC2=176 ;;
  esac
  if (( ${UI_LIGHT:-0} )); then
    case $UI_THEME in emerald) ACC=29; ACC2=31 ;; sunset) ACC=166; ACC2=161 ;; mono) ACC=238; ACC2=244 ;; *) ACC=31; ACC2=91 ;; esac
  fi
  if (( UI_COLOR )); then CYN=$'\e[38;5;'"${ACC}m"; MAG=$'\e[38;5;'"${ACC2}m"; fi
  if declare -F ui_ramp_init >/dev/null; then ui_ramp_init; fi
}
ui_theme_load() {
  local t=${SERVER_SETUP_THEME:-}
  if [[ -z $t && -r $UI_CONF ]]; then t=$(sed -n 's/^theme=\([a-z]*\)$/\1/p' "$UI_CONF" | head -n 1); fi
  ui_theme_apply "$t"
}
ui_theme_save() {
  ui_conf_set theme "$UI_THEME" 2>/dev/null
}
ui_theme_load

term_cols() { local c; c=$(tput cols 2>/dev/null) || c=80; [[ $c =~ ^[0-9]+$ ]] || c=80; (( c < 40 )) && c=40; echo "$c"; }
term_rows() { local r; r=$(tput lines 2>/dev/null) || r=40; [[ $r =~ ^[0-9]+$ ]] || r=40; echo "$r"; }
ui_width()  { local c; c=$(term_cols); (( c - 4 > 78 )) && echo 78 || echo $(( c - 4 )); }

# rep CHAR COUNT
rep() { local s="" i; for (( i = 0; i < $2; i++ )); do s+=$1; done; printf '%s' "$s"; }
# visible length (ANSI colour codes removed)
vlen() { local s=$1 re=$'\e''\[[0-9;]*m'; while [[ $s =~ $re ]]; do s=${s/"${BASH_REMATCH[0]}"/}; done; printf '%d' "${#s}"; }

# 256-colour foreground
c256() { (( UI_COLOR )) && printf '\e[38;5;%dm' "$1"; return 0; }

# grad_text "text": gradient in the colours of the current theme
grad_text() {
  local s=$1 n=${#1} i d r g b
  if (( ! UI_COLOR )); then printf '%s' "$s"; return; fi
  d=$(( n > 1 ? n - 1 : 1 ))
  for (( i = 0; i < n; i++ )); do
    if (( TRUECOLOR )); then
      r=$(( GR_FROM[0] + (GR_TO[0] - GR_FROM[0]) * i / d ))
      g=$(( GR_FROM[1] + (GR_TO[1] - GR_FROM[1]) * i / d ))
      b=$(( GR_FROM[2] + (GR_TO[2] - GR_FROM[2]) * i / d ))
      printf '\e[38;2;%d;%d;%dm%s' "$r" "$g" "$b" "${s:i:1}"
    else
      printf '\e[38;5;%dm%s' "${UI_GRAD256[i * ${#UI_GRAD256[@]} / n]}" "${s:i:1}"
    fi
  done
  printf '%s' "$RST"
}

cleanup() {
  if declare -F ui_teardown >/dev/null; then ui_teardown; fi
  if [[ -t 1 ]]; then tput cnorm 2>/dev/null; printf '%s' "$RST"; fi
  if [[ -t 0 ]]; then stty echo 2>/dev/null; fi
  [[ -n ${PROG_FEED:-} ]] && rm -f -- "$PROG_FEED"   # progress feed of a step that was interrupted
  # remove the cleaned temporary copy created by the integrity check (never anything else)
  if [[ -n "${SERVER_SETUP_CLEAN:-}" && "${SERVER_SETUP_CLEAN}" == "$0" ]]; then rm -f "$0"; fi
}
trap cleanup EXIT
on_int() { if declare -F ui_teardown >/dev/null; then ui_teardown; fi; echo; echo "  ${YEL}Interrupted.${RST}"; exit 130; }
trap on_int INT

# ---------- Output helpers ----------
ok()   { printf '  %s✔%s %s\n' "$GRN" "$RST" "$*"; }
err()  { printf '  %s✘%s %s\n' "$RED" "$RST" "$*"; }
warn() { printf '  %s!%s %s\n' "$YEL" "$RST" "$*"; }
info() { printf '  %s›%s %s\n' "$BLU" "$RST" "$*"; }

# Title with a gradient accent and a thin rule underneath
menu_title() {
  printf '  %s━━%s %s%s%s %s━━%s\n  %s%s%s\n\n' "$MAG" "$RST" "$BOLD" "$WHT" "$*" "$MAG" "$RST" "$DGRY" "$(rep '─' "$(ui_width)")" "$RST"
}
# kept for older call sites: same look, with the classic "━━ Title ━━" text
section() { printf '\n'; menu_title "$*"; if (( ${SS_DRY:-0} )); then printf '  %s[dry-run]%s nothing is installed or changed; steps are only listed.\n' "${MAG:-}" "${RST:-}"; fi; }

fmt_time() { printf '%02d:%02d' $(( $1 / 60 )) $(( $1 % 60 )); }

pause() {
  printf '\n  %s⏎  Press Enter to return to the menu...%s' "$GRY" "$RST"
  read -r _
}

# ---------- Boxes ----------
bx_top() { printf '  %s╭%s╮%s\n' "$DGRY" "$(rep '─' $(( $(ui_width) - 2 )))" "$RST"; }
bx_sep() { printf '  %s├%s┤%s\n' "$DGRY" "$(rep '─' $(( $(ui_width) - 2 )))" "$RST"; }
bx_bot() { printf '  %s╰%s╯%s\n' "$DGRY" "$(rep '─' $(( $(ui_width) - 2 )))" "$RST"; }
bx_line() { # content
  local pad=$(( $(ui_width) - 4 - $(vlen "$1") )); (( pad < 0 )) && pad=0
  printf '  %s│%s %s%*s %s│%s\n' "$DGRY" "$RST" "$1" "$pad" "" "$DGRY" "$RST"
}
bx_lr() { # left right  (right-aligned)
  local pad=$(( $(ui_width) - 4 - $(vlen "$1") - $(vlen "$2") )); (( pad < 1 )) && pad=1
  printf '  %s│%s %s%*s%s %s│%s\n' "$DGRY" "$RST" "$1" "$pad" "" "$2" "$DGRY" "$RST"
}
bx_kv() { # label1 value1 label2 value2  (two columns)
  local half=$(( ($(ui_width) - 4) / 2 )) a b pad
  a="${GRY}$(printf '%-7s' "$1")${RST}${WHT}${2}${RST}"
  pad=$(( half - $(vlen "$a") )); (( pad < 1 )) && pad=1
  b=""; [[ -n ${3:-} ]] && b="${GRY}$(printf '%-7s' "$3")${RST}${WHT}${4:-}${RST}"
  bx_line "$a$(printf '%*s' "$pad" '')$b"
}

# ============================================================
#  ARROW-KEY SELECT MENU
#  select_menu ITEMS_ARRAY_NAME DESCS_ARRAY_NAME [START_INDEX] [HINT]
#  Result index is stored in MENU_SEL.
#  Keys: ↑/↓ (or k/j) move, Enter select, 1-9 quick select, q/Esc = last item
#  Optional globals: SM_GROUP[index]="Title" (group header above that item),
#                    SM_BADGE[index]="<colour>text" (status badge after the label)
# ============================================================
select_menu() {
  local -n _items=$1 _descs=$2
  local sel=${3:-0}
  local hint=${4:-"↑/↓ move  ·  Enter select  ·  1-9 quick select"}
  local n=${#_items[@]} W rows ngroups=0 lines i key rest SM_TOP=0
  W=$(ui_width); rows=$(term_rows)
  if (( ${#SM_GROUP[@]} && rows >= BANNER_H + n + ${#SM_GROUP[@]} + 5 )); then ngroups=${#SM_GROUP[@]}; fi
  lines=$(( n + ngroups + 3 ))
  local lw=$(( W - 30 )); (( lw > 34 )) && lw=34; (( lw < 18 )) && lw=18
  local num label badge bl pad row title off j
  local -a irow=()

  UI_LAST_SIZE="$(term_cols)x$(term_rows)"
  tput civis 2>/dev/null
  for (( i = 0; i < lines; i++ )); do printf '\n'; done
  printf '\033[%dA' "$lines"; ui_cursor_row; SM_TOP=$UI_CROW; printf '\033[%dB' "$lines"
  ui_mouse_on

  while true; do
    ui_sync_on
    printf '\033[%dA' "$lines"
    off=0
    for i in "${!_items[@]}"; do
      if (( ngroups )) && [[ -n ${SM_GROUP[$i]+x} ]]; then
        off=$(( off + 1 ))
        title=${SM_GROUP[$i]^^}
        printf '\r\033[K  %s── %s%s%s %s%s\n' "$DGRY" "$GRY" "$title" "$DGRY" "$(rep '─' $(( W - 4 - ${#title} )))" "$RST"
      fi
      num="  "; (( i < 9 )) && num=" $(( i + 1 ))"; (( i == n - 1 && n > 2 )) && num=" q"
      label=$(printf '%-*s' "$lw" "${_items[i]:0:lw}")
      badge=${SM_BADGE[$i]:-}
      if (( i == sel )); then
        bl=$(vlen "$badge"); pad=$(( W - lw - 7 - bl )); (( pad < 0 )) && pad=0
        row="  ${CYN}${BOLD}▌${RST}${SELBG} ${CYN}${num}${RST}${SELBG}  ${WHT}${BOLD}${label}${RST}${SELBG} ${badge}${RST}${SELBG}$(printf '%*s' "$pad" '')${RST}"
      else
        row="   ${GRY} ${num}${RST}  ${LGRY}${label}${RST} ${badge}${RST}"
      fi
      printf '\r\033[K%s\n' "$row"
      irow[i]=$off; off=$(( off + 1 ))
    done
    printf '\r\033[K  %s%s%s\n' "$DGRY" "$(rep '─' "$W")" "$RST"
    if [[ -n "${_descs[sel]:-}" ]]; then
      printf '\r\033[K  %s↳%s %s%s%s\n' "$BLU" "$RST" "$LGRY" "${_descs[sel]}" "$RST"
    else
      printf '\r\033[K\n'
    fi
    printf '\r\033[K  %s%s%s\n' "$GRY" "$hint" "$RST"

    ui_sync_off
    local rc eof=0 resized=0
    while :; do
      ui_readkey 0.4; rc=$?
      if (( rc == 0 )); then break; fi
      if (( rc == 1 )); then
        if ui_size_changed && (( SM_REDRAW )); then resized=1; break; fi
        continue
      fi
      eof=1; break
    done
    if (( eof )); then sel=$(( n - 1 )); break; fi
    if (( resized )); then sel=-1; break; fi
    case "$UI_KEY" in
      UP|k|K)       sel=$(( (sel - 1 + n) % n )) ;;
      DOWN|j|J)     sel=$(( (sel + 1) % n )) ;;
      ENTER)        break ;;
      q|Q|ESC)      sel=$(( n - 1 )); break ;;
      [1-9])        if (( UI_KEY <= n )); then sel=$(( UI_KEY - 1 )); break; fi ;;
      MOUSE)
        if (( UI_MPRESS )); then
          case $UI_MB in
            64) sel=$(( (sel - 1 + n) % n )) ;;
            65) sel=$(( (sel + 1) % n )) ;;
            0)  if (( SM_TOP > 0 )); then
                  for (( j = 0; j < n; j++ )); do
                    if (( SM_TOP + irow[j] == UI_MY )); then
                      if (( j == sel )); then break 2; fi
                      sel=$j; break
                    fi
                  done
                fi ;;
          esac
        fi ;;
    esac
  done

  # erase the menu from the screen
  ui_mouse_off
  printf '\033[%dA\033[J' "$lines"
  tput cnorm 2>/dev/null
  MENU_SEL=$sel
}

# Yes/No prompt: one line with two buttons.
# confirm "Question?" [default]   default: 1 = No (the default), 0 = Yes
# Keys: ←/→ or ↑/↓ or Tab switch, y / n answer at once, Enter confirm, q/Esc = No
confirm() {
  local sel=${2:-1} key rest yb nb
  printf '  %s?%s %s\n' "$YEL" "$RST" "$1"
  tput civis 2>/dev/null
  printf '\n'
  while true; do
    if (( sel == 0 )); then yb="${SELBG}${GRN}${BOLD}  Yes  ${RST}"; nb="${GRY}   No   ${RST}"
    else                    yb="${GRY}  Yes   ${RST}";            nb="${SELBG}${RED}${BOLD}  No  ${RST}"; fi
    printf '\033[1A\r\033[K     %s %s     %s←/→ switch  ·  Enter confirm  ·  y / n%s\n' "$yb" "$nb" "$DGRY" "$RST"
    IFS= read -rsn1 key || { sel=1; break; }
    if [[ $key == $'\e' ]]; then
      rest=""; IFS= read -rsn2 -t 0.05 rest || true
      key+="$rest"
    fi
    case "$key" in
      $'\e[A'|$'\eOA'|$'\e[B'|$'\eOB'|k|K|j|J|$'\t') sel=$(( 1 - sel )) ;;
      $'\e[D'|$'\eOD'|h|H) sel=0 ;;
      $'\e[C'|$'\eOC'|l|L) sel=1 ;;
      y|Y)                 sel=0; break ;;
      n|N)                 sel=1; break ;;
      ""|$'\n'|$'\r')      break ;;
      q|Q|$'\e')           sel=1; break ;;
    esac
  done
  tput cnorm 2>/dev/null
  if (( sel == 0 )); then key="Yes"; yb=$GRN; else key="No"; yb=$RED; fi
  printf '\033[2A\r\033[K  %s?%s %s  %s%s%s\n\033[K\r' "$YEL" "$RST" "$1" "$yb" "$key" "$RST"
  (( sel == 0 ))
}

DOMAIN_RE='^([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+[a-z]{2,}$'

# Ask for a domain name. Result in REPLY_DOMAIN. Empty input cancels (returns 1).
ask_domain() {
  local v re=$DOMAIN_RE
  while true; do
    printf '  %s?%s %s %s(leave empty to cancel)%s\n  %s❯%s ' "$YEL" "$RST" "$1" "$GRY" "$RST" "$CYN" "$RST"
    IFS= read -r v || return 1
    v=${v//[[:space:]]/}; v=${v,,}
    v=${v#http://}; v=${v#https://}; v=${v%%/*}
    [[ -z "$v" ]] && return 1
    if [[ $v =~ $re ]]; then REPLY_DOMAIN=$v; return 0; fi
    err "Invalid domain. Example: panel.example.com"
  done
}

# Ask for an email address. Result in REPLY_EMAIL. Empty input cancels (returns 1).
ask_email() {
  local v re='^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$'
  while true; do
    printf '  %s?%s %s %s(leave empty to cancel)%s\n  %s❯%s ' "$YEL" "$RST" "$1" "$GRY" "$RST" "$CYN" "$RST"
    IFS= read -r v || return 1
    v=${v//[[:space:]]/}
    [[ -z "$v" ]] && return 1
    if [[ $v =~ $re ]]; then REPLY_EMAIL=$v; return 0; fi
    err "Invalid email address."
  done
}

# ---------- SSL for a domain OR for this server's IP address ----------
# Let's Encrypt issues IP address certificates since 2026-01: only the "shortlived" profile (about 6 days), validated over
# http-01 (port 80) or tls-alpn-01 (port 443); private / reserved addresses and wildcards are refused.
is_ip_ident() { [[ $1 =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; }
ip4_public_ok() {   # canonical dotted quad in a public range
  local ip=$1 a b c d
  [[ $ip =~ ^(0|[1-9][0-9]{0,2})\.(0|[1-9][0-9]{0,2})\.(0|[1-9][0-9]{0,2})\.(0|[1-9][0-9]{0,2})$ ]] || return 1
  a=${BASH_REMATCH[1]}; b=${BASH_REMATCH[2]}; c=${BASH_REMATCH[3]}; d=${BASH_REMATCH[4]}
  (( a <= 255 && b <= 255 && c <= 255 && d <= 255 )) || return 1
  (( a == 0 || a == 10 || a == 127 || a >= 224 )) && return 1
  (( a == 100 && b >= 64 && b <= 127 )) && return 1
  (( a == 169 && b == 254 )) && return 1
  (( a == 172 && b >= 16 && b <= 31 )) && return 1
  (( a == 192 && b == 168 )) && return 1
  (( a == 192 && b == 0 && (c == 0 || c == 2) )) && return 1
  (( a == 198 && (b == 18 || b == 19) )) && return 1
  (( a == 198 && b == 51 && c == 100 )) && return 1
  (( a == 203 && b == 0 && c == 113 )) && return 1
  return 0
}
ssl_ident_ok() { [[ $1 =~ $DOMAIN_RE ]] || ip4_public_ok "$1"; }
ssl_public_ip() { curl -4 -fsS -m 8 https://api.ipify.org 2>/dev/null || curl -4 -fsS -m 8 https://ifconfig.me 2>/dev/null; }

# ask_ssl_target "domain question" [allow_ip 1|0]   -> REPLY_DOMAIN = a domain name or this server's public IPv4
ask_ssl_target() {
  local prompt=$1 allow_ip=${2:-1} ip def v
  if (( allow_ip )); then
    local -a items=("A domain name (recommended)" "This server's IP address")
    local -a descs=("Certificate for a name like panel.example.com; its DNS A record must point to this server" "Let's Encrypt short-lived certificate (about 6 days, renewed every 3-4 days); port 80 must stay free and open")
    choose "What should the SSL certificate be issued for?" items descs 0
    if [[ $MENU_SEL == 1 ]]; then
      def=$(ssl_public_ip)
      while true; do
        ask_line "Public IPv4 address of this server${def:+ [$def]}"
        ip=${REPLY_LINE// /}; ip=${ip:-$def}
        [[ -n $ip ]] || return 1
        if ip4_public_ok "$ip"; then break; fi
        err "That is not a public IPv4 address (Let's Encrypt refuses private and reserved ranges)."
        confirm "Try again?" 1 || return 1
      done
      if ! ip -4 -o addr show 2>/dev/null | grep -qE "inet ${ip//./\\.}/"; then
        warn "${ip} is not configured on any interface of this machine (a NAT / floating IP). That works only if ports 80 and 443 reach this server."
      fi
      REPLY_DOMAIN=$ip
      return 0
    fi
  fi
  ask_domain "$prompt"
}

# True if something is listening on TCP port $1
port_in_use() { ss -ltn 2>/dev/null | awk 'NR>1 {print $4}' | grep -Eq "[:.]$1\$"; }

# ---------- Free-form input & validation helpers ----------
# Ask for a free-form line (commas become spaces). Result in REPLY_LINE, may be empty.
ask_line() {
  printf '  %s?%s %s\n  %s❯%s ' "$YEL" "$RST" "$1" "$CYN" "$RST"
  IFS= read -r REPLY_LINE || REPLY_LINE=""
  REPLY_LINE=${REPLY_LINE//,/ }
}

# in_list ITEM LIST...   -> 0 if ITEM is in LIST
in_list() { local x=$1 y; shift; for y in "$@"; do [[ $y == "$x" ]] && return 0; done; return 1; }

# IPv4, IPv4/CIDR or (loosely checked) IPv6 address
valid_ip() {
  local ip=$1 i
  if [[ $ip =~ ^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})(/([0-9]{1,2}))?$ ]]; then
    for i in 1 2 3 4; do (( 10#${BASH_REMATCH[i]} <= 255 )) || return 1; done
    [[ -z ${BASH_REMATCH[6]} ]] || (( 10#${BASH_REMATCH[6]} <= 32 ))
    return
  fi
  [[ $ip == *:* && $ip == *[0-9a-fA-F]* && $ip =~ ^[0-9a-fA-F:]+(/[0-9]{1,3})?$ ]]
}

# parse_ports "443 8443/tcp 51820/udp" -> PARSED_PORTS=(443/tcp 8443/tcp 51820/udp)
# Returns 1 (after printing the bad token) on invalid input.
parse_ports() {
  PARSED_PORTS=()
  local t; local -a toks
  read -ra toks <<< "${1//,/ }"
  for t in "${toks[@]}"; do
    if [[ $t =~ ^([0-9]{1,5})(/(tcp|udp))?$ ]] && (( 10#${BASH_REMATCH[1]} >= 1 && 10#${BASH_REMATCH[1]} <= 65535 )); then
      PARSED_PORTS+=("$(( 10#${BASH_REMATCH[1]} ))/${BASH_REMATCH[3]:-tcp}")
    else
      err "Invalid port: $t  (examples: 443  2053/tcp  51820/udp)"
      return 1
    fi
  done
  return 0
}

# choose "Question" ITEMS_ARRAY DESCS_ARRAY [default_index]  -> MENU_SEL
choose() {
  printf '  %s?%s %s\n' "$YEL" "$RST" "$1"
  select_menu "$2" "$3" "${4:-0}"
  local -n _ci=$2
  printf '\033[1A\r\033[K  %s?%s %s  %s%s%s\n' "$YEL" "$RST" "$1" "$CYN" "${_ci[MENU_SEL]}" "$RST"
}

# ============================================================
#  CHECKBOX MENU
#  multi_select ITEMS DESCS CHECKED [HINT]
#  CHECKED is an array of 0/1 that is updated in place.
#  Keys: ↑/↓ move, Space toggle, a = all/none, Enter confirm
# ============================================================
multi_select() {
  local -n _mi=$1 _md=$2 _mc=$3
  local hint=${4:-"↑/↓ move  ·  Space toggle  ·  a all/none  ·  Enter confirm"}
  local sel=0 n=${#_mi[@]} lines=$(( ${#_mi[@]} + 3 )) key rest i box row label W any
  W=$(ui_width)
  local lw=$(( W - 12 )); (( lw > 52 )) && lw=52; (( lw < 20 )) && lw=20
  tput civis 2>/dev/null
  for (( i = 0; i < lines; i++ )); do printf '\n'; done

  while true; do
    printf '\033[%dA' "$lines"
    for i in "${!_mi[@]}"; do
      label=$(printf '%-*s' "$lw" "${_mi[i]:0:lw}")
      if (( _mc[i] )); then box="${GRN}${BOLD}◉${RST}"; else box="${GRY}○${RST}"; fi
      if (( i == sel )); then
        row="  ${CYN}${BOLD}▌${RST}${SELBG} ${box}${SELBG}  ${WHT}${BOLD}${label}${RST}${SELBG}$(printf '%*s' $(( W - lw - 5 > 0 ? W - lw - 5 : 0 )) '')${RST}"
      else
        row="    ${box}  ${LGRY}${label}${RST}"
      fi
      printf '\r\033[K%s\n' "$row"
    done
    printf '\r\033[K  %s%s%s\n' "$DGRY" "$(rep '─' "$W")" "$RST"
    if [[ -n "${_md[sel]:-}" ]]; then
      printf '\r\033[K  %s↳%s %s%s%s\n' "$BLU" "$RST" "$LGRY" "${_md[sel]}" "$RST"
    else
      printf '\r\033[K\n'
    fi
    printf '\r\033[K  %s%s%s\n' "$GRY" "$hint" "$RST"

    IFS= read -rsn1 key || break
    if [[ $key == $'\e' ]]; then
      rest=""
      IFS= read -rsn2 -t 0.05 rest || true
      key+="$rest"
    fi
    case "$key" in
      $'\e[A'|$'\eOA'|k|K) sel=$(( (sel - 1 + n) % n )) ;;
      $'\e[B'|$'\eOB'|j|J) sel=$(( (sel + 1) % n )) ;;
      " ")                 _mc[sel]=$(( 1 - _mc[sel] )) ;;
      a|A)                 any=0; for i in "${!_mc[@]}"; do (( _mc[i] )) || any=1; done
                           for i in "${!_mc[@]}"; do _mc[i]=$any; done ;;
      ""|$'\n'|$'\r')      break ;;
    esac
  done

  printf '\033[%dA\033[J' "$lines"
  tput cnorm 2>/dev/null
}

# multi_choose "Question" ITEMS DESCS CHECKED
multi_choose() {
  printf '  %s?%s %s\n' "$YEL" "$RST" "$1"
  multi_select "$2" "$3" "$4"
  local -n _cc=$4
  local c=0 v
  for v in "${_cc[@]}"; do (( c += v )); done
  printf '\033[1A\r\033[K  %s?%s %s  %s%d selected%s\n' "$YEL" "$RST" "$1" "$CYN" "$c" "$RST"
}

# Ask for a secret without echoing it. Result in REPLY_SECRET (whitespace removed, may be empty).
ask_secret() {
  printf '  %s?%s %s %s(input is hidden; empty = cancel)%s\n  %s❯%s ' "$YEL" "$RST" "$1" "$GRY" "$RST" "$CYN" "$RST"
  IFS= read -rs REPLY_SECRET || REPLY_SECRET=""
  printf '\n'
  REPLY_SECRET=${REPLY_SECRET//[[:space:]]/}
}

# Ask for pasted multi-line text. Ends at Ctrl+D or a line that only says END. Result in REPLY_TEXT.
ask_paste() {
  printf '  %s?%s %s\n  %s(paste it, then press Ctrl+D on an empty line, or type END on its own line)%s\n' \
    "$YEL" "$RST" "$1" "$GRY" "$RST"
  local line; REPLY_TEXT=""
  while IFS= read -r line; do
    line=${line%$'\r'}
    [[ $line == END ]] && break
    REPLY_TEXT+="$line"$'\n'
  done
  return 0
}

# ZeroSSL (acme.sh's default CA) refuses some zones; ask before going on. 0 = continue.
zone_check() {
  case "$1" in
    *.ru|*.su|*.xn--p1ai)
      warn "ZeroSSL does not support .ru / .su / .рф domains (see the Remnawave docs)."
      confirm "Continue anyway?" ;;
    *) return 0 ;;
  esac
}

# Random hex string made of N random bytes (same output as: openssl rand -hex N)
rand_hex() { od -An -N"$1" -tx1 /dev/urandom | tr -d ' \n'; }

# ============================================================
#  PROGRESS ENGINE
#  steps_begin N      -> start a task with N steps
#  run "message" cmd  -> run one step with spinner + progress bar
#  finish RC          -> print summary
# ============================================================
STEP_TOTAL=1; STEP_CUR=0; STEP_FAIL=0; T_START=0

# ============================================================
#  PROGRESS ENGINE
#  steps_begin N   then   run "Title" command args...   for every step,   then   finish RC
#  A running command can report real progress by appending lines "P <percent> <text>" to $PROG_FEED
#  (helpers: prog, apt_run, pull_progress, acme_progress). Without a feed the bar shows a moving shimmer.
# ============================================================
PROG_FEED=""
UI_RAMP_ESC=()
ui_ramp_init() { local c; UI_RAMP_ESC=(); for c in "${UI_RAMP[@]}"; do UI_RAMP_ESC+=("$(c256 "$c")"); done; }
ui_ramp_init

prog() { [[ -n ${PROG_FEED:-} ]] && printf 'P %s %s\n' "$1" "${2:-}" >> "$PROG_FEED"; return 0; }

# apt_run MODE apt-args...   MODE 1 = only downloads (update), 2 = download then install (50/50)
# Fresh servers often run automatic updates right after boot and hold the apt lock. Wait for them (max 5 minutes).
APT_LOCK_FILES=(/var/lib/dpkg/lock-frontend /var/lib/dpkg/lock /var/lib/apt/lists/lock)
# Is a package manager REALLY running? Only the lock files tell the truth. (Matching process names is wrong:
# on Ubuntu/Debian "unattended-upgrade-shutdown" runs all the time as a service and would look like a running upgrade.)
apt_locked() {
  local f l g
  if [[ -z ${SS_NO_FUSER:-} ]] && command -v fuser >/dev/null 2>&1; then
    fuser "${APT_LOCK_FILES[@]}" >/dev/null 2>&1 && return 0
  else
    for f in /proc/[0-9]*/fd/*; do
      l=$(readlink "$f" 2>/dev/null) || continue
      for g in "${APT_LOCK_FILES[@]}"; do [[ $l == "$g" ]] && return 0; done
    done
  fi
  pgrep -x 'apt|apt-get|dpkg|aptitude' >/dev/null 2>&1
}
# Fresh servers often run automatic updates right after boot and hold the apt lock. Wait for them (max 5 minutes).
apt_wait_lock() {
  [[ -n ${SERVER_SETUP_NO_APTWAIT:-} ]] && return 0
  local n=0
  while apt_locked; do
    (( n == 0 )) && echo "Another package manager is running (often automatic updates after boot). Waiting for it to finish..."
    sleep 5; n=$(( n + 5 ))
    (( n >= 300 )) && { echo "Still locked after 5 minutes. Check:  fuser -v /var/lib/dpkg/lock-frontend"; return 1; }
  done
  (( n > 0 )) && echo "The other package manager has finished after ${n}s."
  return 0
}
apt_run() {
  local mode=$1; shift
  apt_wait_lock || return 1
  if [[ -z ${PROG_FEED:-} ]]; then "${APT[@]}" "$@"; return; fi
  "${APT[@]}" -o APT::Status-Fd=3 "$@" 3> >(awk -F: -v mode="$mode" '
    $1 == "dlstatus" || $1 == "pmstatus" {
      p = $3 + 0
      if (mode == 2) p = ($1 == "dlstatus") ? p / 2 : 50 + p / 2
      t = $0; sub(/^[^:]*:[^:]*:[^:]*:/, "", t)
      printf "P %d %s\n", p, t; fflush()
    }' >> "$PROG_FEED")
}

# docker pull / docker compose pull output on stdin  ->  layer based progress
pull_progress() {
  awk -v feed="${PROG_FEED:-/dev/null}" '
    { print; fflush() }
    match($0, /[0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]/) {
      id = substr($0, RSTART, 12)
      if ($0 ~ /Pulling fs layer|Already exists|Waiting|Downloading|Download complete|Extracting|Pull complete/) seen[id] = 1
      if ($0 ~ /Pull complete|Already exists/) done[id] = 1
      n = 0; d = 0
      for (k in seen) { n++; if (k in done) d++ }
      if (n > 0) { printf "P %d layers %d/%d\n", d * 100 / n, d, n >> feed; fflush(feed) }
    }'
}

# docker compose up -d with a layer-by-layer pull first (so the bar moves with the real download)
compose_up() {
  docker compose --progress plain pull 2>&1 | pull_progress
  docker compose up -d
}

# acme.sh output on stdin -> progress by stage (monotonic)
acme_progress() {
  awk -v feed="${PROG_FEED:-/dev/null}" '
    function bump(p, t) { if (p > cur) { cur = p; printf "P %d %s\n", p, t >> feed; fflush(feed) } }
    { print; fflush() }
    /Registering account|Create account|account key/    { bump(10, "Registering the ACME account") }
    /domain key/                                       { bump(25, "Creating the domain key") }
    /Single domain=/                                   { bump(35, "Preparing the challenge") }
    /Standalone mode|Getting domain auth token|Verifying:/ { bump(50, "Verifying domain ownership") }
    /Pending|Verification finished/                    { bump(70, "Waiting for the CA") }
    /beginning to sign|Signing from|Downloading cert/  { bump(85, "Signing the certificate") }
    /Cert success|Your cert is in/                     { bump(97, "Certificate issued") }'
}

steps_begin() {
  STEP_TOTAL=$(( $1 > 0 ? $1 : 1 ))
  STEP_CUR=0; STEP_FAIL=0; T_START=$SECONDS
}

# make_bar PERMILLE [WIDTH] [FRAME] [SEGCELLS]  ->  BAR_OUT
# Smooth fill (partial blocks). FRAME makes SEGCELLS cells after the fill shimmer (progress unknown).
make_bar() {
  local pm=$1 w=${2:-24} frame=${3:-} seg=${4:-0} i filled part ci out="" nr=${#UI_RAMP_ESC[@]}
  local -a partial=('' '▏' '▎' '▍' '▌' '▋' '▊' '▉')
  (( pm < 0 )) && pm=0; (( pm > 1000 )) && pm=1000
  (( w < 4 )) && w=4
  filled=$(( pm * w / 1000 )); part=$(( (pm * w % 1000) * 8 / 1000 ))
  for (( i = 0; i < w; i++ )); do
    ci=$(( nr ? i * nr / w : 0 ))
    if (( i < filled )); then
      out+="${UI_RAMP_ESC[ci]:-}█"
    elif (( i == filled && part > 0 )); then
      out+="${UI_RAMP_ESC[ci]:-}${partial[part]}"
    elif [[ -n $frame ]] && (( seg > 0 && i < filled + seg && pm < 1000 )); then
      if (( (i + frame) % 4 == 0 )); then out+="${CYN}▓"; else out+="${GRY}▒"; fi
    else
      out+="${DGRY}░"
    fi
  done
  BAR_OUT="${out}${RST}"
}

run() {
  if (( ${SS_DRY:-0} )); then dry_step "$@"; return 0; fi
  if (( UI_HEADLESS )); then run_plain "$@"; return; fi
  local msg="$1"; shift
  STEP_CUR=$(( STEP_CUR + 1 ))

  printf '\n>>> [%s] (%d/%d) %s\n' "$(date '+%F %T')" "$STEP_CUR" "$STEP_TOTAL" "$msg" >>"$LOG"
  PROG_FEED=$(mktemp /tmp/server-setup-prog.XXXXXX 2>/dev/null) || PROG_FEED=""
  export PROG_FEED
  "$@" >>"$LOG" 2>&1 </dev/null &     # stdin closed: a stray question can never freeze the step
  local pid=$! i=0 t0=$SECONDS el tel last="" sub=-1 subtxt="" pm frame cols bw mm m tag eta line sbar re='^P ([0-9]+) ?(.*)$'
  local frames=('⠋' '⠙' '⠹' '⠸' '⠼' '⠴' '⠦' '⠧' '⠇' '⠏')
  cols=$(term_cols)

  tput civis 2>/dev/null
  printf '\n\n'
  while kill -0 "$pid" 2>/dev/null; do
    el=$(( SECONDS - t0 )); tel=$(( SECONDS - T_START ))
    if (( i % 2 == 0 )); then
      cols=$(term_cols)
      if [[ -n $PROG_FEED ]]; then
        line=$(tail -n 1 "$PROG_FEED" 2>/dev/null)
        if [[ $line =~ $re ]]; then sub=${BASH_REMATCH[1]}; subtxt=${BASH_REMATCH[2]}; (( sub > 100 )) && sub=100; fi
      fi
    fi
    if (( i % 10 == 0 )); then last=$(tail -n 1 "$LOG" 2>/dev/null | tr -cd '[:print:]'); fi

    bw=$(( cols - 52 )); (( bw > 36 )) && bw=36; (( bw < 8 )) && bw=8
    if (( sub >= 0 )); then
      pm=$(( ((STEP_CUR - 1) * 1000 + sub * 10) / STEP_TOTAL )); frame=""
    else
      pm=$(( (STEP_CUR - 1) * 1000 / STEP_TOTAL )); frame=$i
    fi
    make_bar "$pm" "$bw" "$frame" $(( bw / STEP_TOTAL ))
    eta=""
    if (( pm >= 50 && tel >= 4 )); then eta=" · ETA $(fmt_time $(( tel * (1000 - pm) / pm )))"; fi
    tag="[$STEP_CUR/$STEP_TOTAL]"
    mm=$(( cols - bw - ${#tag} - ${#eta} - 18 )); (( mm < 8 )) && mm=8
    m=$msg; (( ${#m} > mm )) && m="${m:0:mm-1}…"
    printf '\033[2A\r\033[K  %s%s%s %s%s%s %s %s%3d%%%s  %s%s%s  %s%s%s%s\n' \
      "$CYN" "${frames[i % ${#frames[@]}]}" "$RST" "$GRY" "$tag" "$RST" "$BAR_OUT" \
      "$BOLD" $(( pm / 10 )) "$RST" "$WHT" "$m" "$RST" "$GRY" "$(fmt_time "$el")" "$eta" "$RST"
    if (( sub >= 0 )); then
      make_bar $(( sub * 10 )) 14; sbar=$BAR_OUT
      mm=$(( cols - 34 )); (( mm < 6 )) && mm=6
      m=$subtxt; (( ${#m} > mm )) && m="${m:0:mm-1}…"
      printf '\r\033[K      %s↳%s %s%-*s%s %s %s%3d%%%s\n' "$GRY" "$RST" "$LGRY" "$mm" "$m" "$RST" "$sbar" "$GRY" "$sub" "$RST"
    else
      mm=$(( cols - 12 )); (( mm < 10 )) && mm=10
      printf '\r\033[K      %s↳ %s%s\n' "$GRY" "${last:0:mm}" "$RST"
    fi
    i=$(( i + 1 ))
    sleep 0.1
  done
  wait "$pid"; local rc=$?
  tput cnorm 2>/dev/null
  [[ -n $PROG_FEED ]] && rm -f "$PROG_FEED"
  PROG_FEED=""
  el=$(( SECONDS - t0 ))

  printf '\033[2A\r\033[K'
  if (( rc == 0 )); then
    printf '  %s✔%s %s[%d/%d]%s %s  %s(%s)%s\n\033[K' \
      "$GRN" "$RST" "$GRY" "$STEP_CUR" "$STEP_TOTAL" "$RST" "$msg" "$GRY" "$(fmt_time "$el")" "$RST"
  else
    STEP_FAIL=$(( STEP_FAIL + 1 ))
    printf '  %s✘%s %s[%d/%d]%s %s  %s(exit code %d)%s\n\033[K' \
      "$RED" "$RST" "$GRY" "$STEP_CUR" "$STEP_TOTAL" "$RST" "$msg" "$RED" "$rc" "$RST"
    printf '  %s---- last lines of %s ----%s\n' "$GRY" "$LOG" "$RST"
    tail -n 12 "$LOG" | sed 's/^/    /'
  fi
  return $rc
}

finish() {
  if (( ${SS_DRY:-0} )); then printf '\n  %s[dry-run]%s %d step(s) would run. Nothing was changed.\n' "${MAG:-}" "${RST:-}" "$STEP_CUR"; return; fi
  if (( UI_HEADLESS )); then finish_plain "$1"; return; fi
  local rc=$1 el=$(( SECONDS - T_START ))
  printf '\n  %s%s%s\n' "$DGRY" "$(rep '─' "$(ui_width)")" "$RST"
  if (( rc == 0 )); then
    make_bar 1000 26
    printf '  %s%s✔ Completed%s  %s %s100%%%s  %s%d/%d steps in %s%s\n' \
      "$GRN" "$BOLD" "$RST" "$BAR_OUT" "$BOLD" "$RST" "$GRY" "$STEP_CUR" "$STEP_TOTAL" "$(fmt_time "$el")" "$RST"
  else
    make_bar $(( (STEP_CUR - 1) * 1000 / STEP_TOTAL )) 26
    printf '  %s%s✘ Stopped%s  %s  %sat step %d/%d after %s  (log: %s)%s\n' \
      "$RED" "$BOLD" "$RST" "$BAR_OUT" "$GRY" "$STEP_CUR" "$STEP_TOTAL" "$(fmt_time "$el")" "$LOG" "$RST"
  fi
}

#<<MODULE:core>>
# ============================================================
#  CORE  ·  config store, package-manager layer, notifications,
#           task registry, sub-menus, command-line dispatcher
#
#  HOW TO ADD A NEW FEATURE (three small steps)
#   1. Write the task:        task_myfeature() { section "Title"; steps_begin 2; run "..." cmd; finish $?; }
#   2. Put it in a menu:      register_task "Tab name" myid "Label" "bullet;bullet;bullet" task_myfeature [badge_fn] [pause 1|0]
#      (a new tab appears automatically the first time its name is used; a function that opens its own
#       sub-menu should be registered with pause 0, or return 99 to skip the "press Enter" pause)
#   3. Optional, no terminal needed (timers, cron, scripts):
#                             register_cli --my-cmd cli_myfeature "one line of help"
#  Sub-menus: sub_menu "Tab › Title" "Label|Description|function[|badge_function]" ...
#  Settings:  cfg_get FILE key [default]   cfg_set FILE key value   (key=value files, never sourced)
# ============================================================
UI_HEADLESS=0                                   # 1 = no terminal: plain lines, no colours, no prompts
SS_ETC="${SERVER_SETUP_ETC:-/etc/server-setup}"
SS_STATE="${SERVER_SETUP_STATE:-/var/lib/server-setup}"
SS_LIB="${SERVER_SETUP_LIB:-/usr/local/lib/server-setup}"
SS_BIN="${SERVER_SETUP_BIN:-/usr/local/sbin/server-setup}"
SS_UNITS="${SERVER_SETUP_UNITS:-/etc/systemd/system}"
SS_SELF="${SERVER_SETUP_ORIG:-$(readlink -f "${BASH_SOURCE[0]}" 2>/dev/null || echo "${BASH_SOURCE[0]}")}"
NOTIFY_CONF="$SS_ETC/notify.conf"
MAIN_CONF="$SS_ETC/main.conf"

ss_dirs() { mkdir -p "$SS_ETC" "$SS_STATE" && chmod 700 "$SS_ETC" "$SS_STATE"; }

# ---------- DRY RUN (--dry-run) ----------
#  Preview: every step that goes through run() is only listed, settings are not saved, and the commands that change a
#  system (apt, systemctl, ufw, docker, sysctl, crontab, git, users, reboot) only print what they would do when a task
#  calls them outside a step. In the menu only the install-type tasks are open (see DRY_MENU_OK); every other item
#  changes settings directly and has no preview. Not covered: plain file writes made outside a step (cp, mv, sed -i, >).
SS_DRY="${SS_DRY:-0}"
DRY_MENU_OK=" update docker panel nginx sub node domains full check log help display exit dr_doctor chk "
DRY_CLI_OK=" --status --check-update --check-updates --security-score --exposure --stats --checklist --doctor --list-backups --verify --motd --latency --panel-nodes --fleet-status --traffic --acme-mode --speedtest --reality-check --bedolaga --cabinet "
dry_say() { printf '  %s[dry-run]%s %s\n' "${MAG:-}" "${RST:-}" "$*" >&2; }
dry_step() {   # message function [args]   (called by run() instead of running the step)
  local msg=$1
  STEP_CUR=$(( STEP_CUR + 1 ))
  printf '  %s[dry-run]%s [%d/%d] %s  %s(not executed)%s\n' "${MAG:-}" "${RST:-}" "$STEP_CUR" "$STEP_TOTAL" "$msg" "${GRY:-}" "${RST:-}"
  printf '>>> [dry-run] (%d/%d) %s: %s\n' "$STEP_CUR" "$STEP_TOTAL" "$msg" "${2:-}" >>"$LOG" 2>/dev/null
  return 0
}
dry_verb() { local a; for a in "$@"; do [[ $a == -* ]] || { printf '%s' "$a"; return 0; }; done; }
dry_has()  { local x=$1 a; shift; for a in "$@"; do [[ $a == "$x" ]] && return 0; done; return 1; }
dry_read_only() {   # command args -> 0 when the call only reads
  local c=$1 v a; shift
  v=$(dry_verb "$@")
  case $c in
    systemctl) case $v in start|stop|restart|reload|try-restart|reload-or-restart|enable|disable|mask|unmask|daemon-reload|reset-failed|kill|set-property|edit|link|isolate|preset|revert) return 1 ;; esac; return 0 ;;
    ufw)       case $v in status|version|show|help|app) return 0 ;; esac; dry_has --version "$@" && return 0; return 1 ;;
    docker)
      case $v in
        ps|inspect|info|version|images|logs|stats|top|events|port|history|diff) return 0 ;;
        network|volume|container|image|system|node|context) a=$(dry_verb "${@:2}"); case $a in ls|list|inspect|df|ps|show) return 0 ;; esac; return 1 ;;
        compose) for a in up down start stop restart rm build pull create run exec kill pause unpause push cp scale watch; do dry_has "$a" "$@" && return 1; done; return 0 ;;
      esac; return 1 ;;
    apt-get|apt)
      for a in -s --simulate --just-print --dry-run --recon --no-act -V --version; do dry_has "$a" "$@" && return 0; done
      case $v in list|show|policy|search|depends|rdepends|showpkg|changelog|madison) return 0 ;; esac; return 1 ;;
    dpkg) for a in -l -s -S -L -V --list --status --search --listfiles --verify --audit --get-selections --print-architecture --compare-versions; do dry_has "$a" "$@" && return 0; done; return 1 ;;
    sysctl) for a in "$@"; do case $a in -w|-p|--system|--load|*=*) return 1 ;; esac; done; return 0 ;;
    crontab) dry_has -l "$@" && return 0; return 1 ;;
    git) case $v in status|log|rev-parse|describe|ls-remote|diff|show|rev-list|remote) return 0 ;; config) for a in --get --get-all -l --list; do dry_has "$a" "$@" && return 0; done ;; esac; return 1 ;;
    iptables|ip6tables) for a in -S -L -C -nL -n --list --check; do dry_has "$a" "$@" && return 0; done; return 1 ;;
  esac
  return 1
}
dry_cmd() {   # command args : print instead of running when the call would change the system
  local c=$1; shift
  if dry_read_only "$c" "$@"; then command "$c" "$@"; return; fi
  dry_say "$c $*"
  return 0
}
dry_on() {
  SS_DRY=1
  local c
  for c in apt-get apt dpkg systemctl ufw docker sysctl crontab git iptables ip6tables useradd usermod userdel groupadd passwd chpasswd reboot shutdown poweroff update-grub; do
    eval "$c() { dry_cmd $c \"\$@\"; }"
  done
  # the "it is running, open https://..." summaries and the log followers describe a finished install: not in a preview
  for c in full_summary rw_summary rw_follow_logs ng_summary sp_summary rn_summary bb_summary; do
    declare -F "$c" >/dev/null && eval "$c() { dry_say 'skipped: $c (it describes a finished install)'; return 0; }"
  done
}

# ---------- key=value settings (read with sed, never sourced) ----------
cfg_get() {   # file key [default]
  local v=""
  if [[ -r $1 ]]; then v=$(sed -n "s/^$2=//p" "$1" | tail -n 1); fi
  printf '%s' "${v:-${3:-}}"
}
cfg_set() {   # file key value
  local f=$1 k=$2 v=$3 tmp
  (( ${SS_DRY:-0} )) && return 0          # dry run: settings are not saved
  [[ $k =~ ^[a-z0-9_]+$ ]] || return 1
  [[ $v != *$'\n'* ]] || return 1
  mkdir -p "$(dirname "$f")" || return 1
  tmp=$(mktemp "${f}.XXXXXX") || return 1
  chmod 600 "$tmp"
  if [[ -f $f ]]; then grep -v "^${k}=" "$f" > "$tmp" || true; fi
  printf '%s=%s\n' "$k" "$v" >> "$tmp"
  mv -f "$tmp" "$f"
}
cfg_del() { local f=$1 k=$2; (( ${SS_DRY:-0} )) && return 0; [[ -f $f ]] || return 0; sed -i "/^${k}=/d" "$f"; }

# ---------- plain (terminal-less) variants of the progress engine ----------
ui_colors_off() {
  UI_COLOR=0
  RST=""; BOLD=""; RED=""; GRN=""; YEL=""; BLU=""; MAG=""; CYN=""; GRY=""; WHT=""; LGRY=""; DGRY=""; SELBG=""
}
run_plain() {
  local msg=$1; shift
  STEP_CUR=$(( STEP_CUR + 1 ))
  printf '\n>>> [%s] (%d/%d) %s\n' "$(date '+%F %T')" "$STEP_CUR" "$STEP_TOTAL" "$msg" >>"$LOG"
  printf '[%d/%d] %s ... ' "$STEP_CUR" "$STEP_TOTAL" "$msg"
  local t0=$SECONDS rc
  PROG_FEED=""
  "$@" >>"$LOG" 2>&1 </dev/null; rc=$?
  if (( rc == 0 )); then
    printf 'ok (%ds)\n' $(( SECONDS - t0 ))
  else
    STEP_FAIL=$(( STEP_FAIL + 1 ))
    printf 'FAILED (exit %d)\n' "$rc"
    tail -n 12 "$LOG" | sed 's/^/    /'
  fi
  return $rc
}
finish_plain() {
  local rc=$1 el=$(( SECONDS - T_START ))
  if (( rc == 0 )); then printf 'Completed: %d/%d steps in %ds\n' "$STEP_CUR" "$STEP_TOTAL" "$el"
  else printf 'Stopped at step %d/%d after %ds (log: %s)\n' "$STEP_CUR" "$STEP_TOTAL" "$el" "$LOG"; fi
}

# ---------- package-manager layer (apt on Debian/Ubuntu, dnf on the RHEL family) ----------
PM=""
detect_pm() {
  if   command -v apt-get >/dev/null 2>&1; then PM=apt
  elif command -v dnf     >/dev/null 2>&1; then PM=dnf
  elif command -v yum     >/dev/null 2>&1; then PM=yum
  else PM=""; fi
}
detect_pm
pm_update()  { case $PM in apt) apt_run 1 update ;; dnf|yum) "$PM" -y makecache ;; *) echo "no supported package manager"; return 1 ;; esac; }
pm_upgrade() { case $PM in apt) apt_run 2 upgrade ;; dnf|yum) "$PM" -y upgrade ;; *) echo "no supported package manager"; return 1 ;; esac; }
# generic names -> distro package names
pm_map() {
  case "$PM:$1" in
    dnf:cron|yum:cron)               echo cronie ;;
    dnf:auditd|yum:auditd)           echo audit ;;
    dnf:unattended-upgrades|yum:unattended-upgrades) echo dnf-automatic ;;
    dnf:python3-systemd|yum:python3-systemd)         echo python3-systemd ;;
    *)                               echo "$1" ;;
  esac
}
pm_install() {
  local -a pk=() p
  for p in "$@"; do pm_has "$p" || pk+=("$(pm_map "$p")"); done
  if (( ${#pk[@]} == 0 )); then echo "Already installed: $*"; return 0; fi
  case $PM in
    apt) apt_run 2 install "${pk[@]}" ;;
    dnf|yum) "$PM" -y install "${pk[@]}" ;;
    *) echo "no supported package manager"; return 1 ;;
  esac
}
pm_has() {   # installed?
  case $PM in
    apt) dpkg-query -W -f='${Status}' "$(pm_map "$1")" 2>/dev/null | grep -q 'install ok installed' ;;
    dnf|yum) rpm -q "$(pm_map "$1")" >/dev/null 2>&1 ;;
    *) return 1 ;;
  esac
}
# Features that rely on UFW / apt specifics are Debian-family only
need_debian_family() {   # feature name
  if [[ $PM != apt ]]; then
    err "$1 is available on Debian/Ubuntu only (this system uses ${PM:-an unknown package manager})."
    return 1
  fi
}

# ---------- Telegram notifications (shared by monitoring and backups) ----------
tg_load() { TG_TOKEN=$(cfg_get "$NOTIFY_CONF" tg_token); TG_CHAT=$(cfg_get "$NOTIFY_CONF" tg_chat); [[ -n $TG_TOKEN && -n $TG_CHAT ]]; }
# tg_call METHOD curl-args...  (the token is passed through stdin, so it never shows up in `ps`)
tg_call() {
  local method=$1; shift
  printf 'url = "https://api.telegram.org/bot%s/%s"\n' "$TG_TOKEN" "$method" | curl -sS -m "${TG_TIMEOUT:-60}" -K - "$@"
}
tg_ok() { grep -q '"ok":[ ]*true'; }
tg_host() { hostname -s 2>/dev/null || hostname; }
TG_LAST=""   # raw answer of the last Telegram call (for error explanations)
tg_message() {   # text
  tg_load || return 1
  TG_LAST=$(tg_call sendMessage --form-string "chat_id=$TG_CHAT" --form-string "text=[$(tg_host)] $1" \
    --form-string "disable_web_page_preview=true" 2>&1) || true
  tg_ok <<<"$TG_LAST"
}
# Turn Telegram's answer into a plain-language reason and a fix
tg_explain() {   # uses $TG_LAST
  local d; d=$(sed -n 's/.*"description"[ ]*:[ ]*"\([^"]*\)".*/\1/p' <<<"$TG_LAST" | head -n 1)
  if [[ -z $d ]]; then
    err "No answer from Telegram. The server may have no internet, or api.telegram.org is blocked from this server."
    [[ -n $TG_LAST ]] && info "curl said: ${TG_LAST:0:200}"
    info "Test it:  curl -sS https://api.telegram.org   (a JSON answer means it is reachable)"
    return 0
  fi
  err "Telegram says: $d"
  case ${d,,} in
    *"chat not found"*)
      info "Wrong chat id, or you never started the bot. Open the bot in Telegram, press Start (or send /start), then use 'detect automatically'."
      info "Common mistake: using the bot's own id (the number before the colon in the token). You need YOUR chat id." ;;
    *"bot can't initiate"*|*"cannot initiate"*)
      info "Open the bot in Telegram and press Start first; a bot cannot write to someone who has not started it." ;;
    *"blocked by the user"*)
      info "You blocked the bot. Unblock it in Telegram and press Start." ;;
    *"not enough rights"*|*"have no rights"*|*"need administrator"*|*"forbidden"*)
      info "For a group or channel: add the bot as a member (channels: as administrator with permission to post)." ;;
    *"upgraded to a supergroup"*)
      info "The group became a supergroup, so its id changed. Use 'detect automatically' for the new id." ;;
    *"unauthorized"*)
      info "The token is wrong or was revoked. Create/copy it again in @BotFather." ;;
    *"too many requests"*)
      info "Telegram asks you to slow down. Wait a minute and try again." ;;
  esac
}
tg_detect_chats() {   # fills TG_CHATS with "id|type|title" (newest first); returns 1 when none
  TG_CHATS=()
  [[ -n ${TG_TOKEN:-} ]] || TG_TOKEN=$(cfg_get "$NOTIFY_CONF" tg_token)
  [[ -n $TG_TOKEN ]] || return 1
  local r o id ty ti seen=" "
  r=$(TG_CHAT=x tg_call getUpdates --form-string "limit=100" --form-string "timeout=0" 2>&1) || true
  TG_LAST=$r
  while IFS= read -r o; do
    id=$(sed -n 's/.*"id":\(-\?[0-9]\+\).*/\1/p' <<<"$o")
    ty=$(sed -n 's/.*"type":"\([a-z]*\)".*/\1/p' <<<"$o")
    ti=$(sed -n 's/.*"title":"\([^"]*\)".*/\1/p' <<<"$o")
    [[ -n $ti ]] || ti=$(sed -n 's/.*"username":"\([^"]*\)".*/@\1/p' <<<"$o")
    [[ -n $ti ]] || ti=$(sed -n 's/.*"first_name":"\([^"]*\)".*/\1/p' <<<"$o")
    [[ -n $id && $seen != *" $id "* ]] || continue
    seen+="$id "; TG_CHATS+=("$id|${ty:-?}|${ti:-?}")
  done < <(grep -o '"chat":{[^}]*}' <<<"$r" | tac)
  (( ${#TG_CHATS[@]} > 0 ))
}
# Find the chat id of the newest message sent to the bot (the person must have written to it first)
tg_detect_chat() {   # prints the id; returns 1 when nothing was found
  tg_detect_chats || return 1
  printf '%s\n' "${TG_CHATS[0]%%|*}"
}
# Why does Telegram have nothing for this bot?
tg_diagnose() {
  local w; w=$(TG_CHAT=x tg_call getWebhookInfo 2>&1) || true
  if [[ $TG_LAST == *Conflict* || $w =~ \"url\":\"https? ]]; then
    err "This bot is already used by another program (a webhook is set, or something else reads its messages)."
    info "That is typical when the SAME bot token is also set in another tool, for example the Remnawave panel's Telegram bot."
    info "Fix: create a second bot in @BotFather just for this server tool, and use that token here."
    info "Or type the chat id yourself (a channel id looks like -1001234567890, or write @channelname)."
  elif [[ $TG_LAST == *'"result":[]'* ]]; then
    info "Telegram returned no messages for THIS bot token. Check:"
    info "  - You wrote to the bot whose token you pasted (open it by the @username BotFather gave you)."
    info "  - For a channel: the bot must be an administrator, then post a NEW message in the channel."
    info "  - Another program using the same token may have taken the messages: use a separate bot for this tool."
    info "  - Telegram drops unread messages after 24 hours: write again, then continue."
  else
    tg_explain
  fi
}
tg_document() {   # file caption
  tg_load || return 1
  tg_call sendDocument --form-string "chat_id=$TG_CHAT" --form-string "caption=[$(tg_host)] ${2:-}" -F "document=@$1" | tg_ok
}
tg_check_bot() { tg_load || return 1; tg_call getMe | tg_ok; }

# ---------- task registry ----------
declare -ga REG_TABS=() REG_IDS=()
declare -gA REG_TAB=() REG_LABEL=() REG_INFO=() REG_FN=() REG_BADGE=() REG_PAUSE=()
REG_DONE=0
register_tab()  { in_list "$1" "${REG_TABS[@]:-}" || REG_TABS+=("$1"); }
register_task() {   # tab id label info function [badge_function] [pause 1|0]
  register_tab "$1"
  in_list "$2" "${REG_IDS[@]:-}" || REG_IDS+=("$2")
  REG_TAB[$2]=$1; REG_LABEL[$2]=$3; REG_INFO[$2]=$4; REG_FN[$2]=$5; REG_BADGE[$2]=${6:-}; REG_PAUSE[$2]=${7:-1}
}
# reg_build TABS_ARRAY ITEMS_ARRAY  -> arrays in the format tab_menu expects
reg_build() {
  local -n _rt=$1 _rm=$2
  local t i id
  _rt=("${REG_TABS[@]}"); _rm=()
  for (( t = 0; t < ${#REG_TABS[@]}; t++ )); do
    for id in "${REG_IDS[@]}"; do
      [[ ${REG_TAB[$id]} == "${REG_TABS[t]}" ]] && _rm+=("${t}|${id}|${REG_LABEL[$id]}|${REG_INFO[$id]}")
    done
  done
}
reg_run() {   # id  -> runs the task, then the "press Enter" pause (unless the task returned 99 or asked for none)
  local id=$1 fn=${REG_FN[$1]:-} rc=0
  [[ -n $fn ]] || return 0
  if (( ${SS_DRY:-0} )) && [[ $DRY_MENU_OK != *" $id "* ]]; then
    ui_toast warn "Dry run: '${REG_LABEL[$id]:-$id}' changes settings directly and has no preview. Open the install tasks instead."
    return 0
  fi
  local t0=$SECONDS
  ui_alt_off                      # tasks print in the normal screen, so their output stays in your scrollback
  "$fn" || rc=$?
  if (( ${REG_PAUSE[$id]:-1} )) && (( rc != 99 )); then pause; fi
  ui_alt_on
  if (( rc == 0 && ${REG_PAUSE[$id]:-1} )); then ui_toast ok "${REG_LABEL[$id]:-$id} finished ($(( SECONDS - t0 ))s)"
  elif (( rc != 0 && rc != 99 )); then ui_toast warn "${REG_LABEL[$id]:-$id} stopped without finishing (code $rc)"; fi
  return 0
}
reg_badges() {   # fills MI_BADGE for every registered task that has a badge function
  local id b
  for id in "${REG_IDS[@]:-}"; do
    [[ -n $id && -n ${REG_BADGE[$id]:-} ]] || continue
    b=$("${REG_BADGE[$id]}" 2>/dev/null) || b=""
    [[ -n $b ]] && MI_BADGE[$id]=$b
  done
}

# sub_menu "Breadcrumb title" "Label|Description|function[|badge_function]" ...    ("Back" is added automatically)
# A function that returns 99 skips the "press Enter" pause (use it for functions that open another menu).
sub_menu() {
  local title=$1; shift
  local -a items=() descs=() fns=() badges=()
  local spec l d f b i rc cur=0 n
  for spec in "$@"; do
    IFS='|' read -r l d f b <<< "$spec"
    items+=("$l"); descs+=("$d"); fns+=("$f"); badges+=("${b:-}")
  done
  n=${#fns[@]}
  items+=("Back"); descs+=("Return to the previous screen")
  while true; do
    banner compact
    menu_title "$title"
    SM_BADGE=()
    for i in "${!badges[@]}"; do
      if [[ -n ${badges[i]} ]]; then SM_BADGE[i]=$("${badges[i]}" 2>/dev/null) || true; fi
    done
    SM_REDRAW=1
    select_menu items descs "$cur" "↑/↓ move  ·  Enter select  ·  q back"
    SM_REDRAW=0; SM_BADGE=()
    cur=$MENU_SEL
    if (( cur == -1 )); then cur=0; continue; fi
    if (( cur >= n )); then UI_COLLECT_AT=-999; return 99; fi
    rc=0; "${fns[cur]}" || rc=$?
    if (( rc != 99 )); then pause; fi
    UI_COLLECT_AT=-999
  done
}

# ---------- command-line dispatcher (no terminal needed) ----------
declare -ga CLI_ORDER=()
declare -gA CLI_FN=() CLI_DESC=()
register_cli() { CLI_ORDER+=("$1"); CLI_FN[$1]=$2; CLI_DESC[$1]=$3; }
cli_help() {
  printf 'Server Setup Toolkit %s\n\nUsage: server-setup [command]\n\n  (no command)      open the interactive menu\n' "$VERSION"
  local c
  for c in "${CLI_ORDER[@]}"; do printf '  %-17s %s\n' "$c" "${CLI_DESC[$c]}"; done
  printf '  %-17s %s\n  %-17s %s\n  %-17s %s\n' "--dry-run" "preview: nothing is executed (with no command: the menu; or a read-only command)" "--version" "print the version" "--help" "this text"
}
cli_main() {
  local cmd=$1; shift
  UI_HEADLESS=1; ui_colors_off
  case $cmd in
    -h|--help|help)     cli_help; return 0 ;;
    -V|--version)       echo "server-setup $VERSION"; return 0 ;;
  esac
  if [[ -z ${CLI_FN[$cmd]:-} ]]; then echo "Unknown command: $cmd" >&2; cli_help >&2; return 2; fi
  if (( ${SS_DRY:-0} )) && [[ $DRY_CLI_OK != *" $cmd "* ]]; then
    echo "Dry run: '$cmd' has no preview, so nothing was done. Run it without --dry-run, or open the menu with --dry-run to preview an install task."
    return 0
  fi
  ss_dirs
  "${CLI_FN[$cmd]}" "$@"
}
#<<END:core>>

#<<MODULE:backup>>
# ============================================================
#  BACKUP & RESTORE
#
#  What a backup contains (each part is optional, see Backup › Settings):
#    db      PostgreSQL dump of the panel database (pg_dump -Fc, taken while the panel keeps running)
#    panel   /opt/remnawave (.env with all secrets, docker-compose.yml)   without nginx/ and subscription/
#    nginx   /opt/remnawave/nginx (nginx.conf, compose, certificates)
#    sub     /opt/remnawave/subscription
#    node    /opt/remnanode (compose with SECRET_KEY, tls/)
#    acme    acme.sh home (account + certificates + renewal config)
#    system  SSH/Fail2ban/UFW drop-ins, this tool's settings, root crontab (kept for reference, NOT restored by default)
#
#  One archive:  srvbk-<host>-<YYYYmmdd-HHMMSS>.tar.gz[.enc]   plus   .sha256 and .info (plain-text summary, no secrets)
#  Inside:       manifest.txt, SHA256SUMS, db/*.dump, files/*.tar
#  Encryption:   openssl AES-256-CBC, PBKDF2 (600k rounds), random key in /etc/server-setup/backup.key
#  Integrity:    sha256 sidecar, gzip CRC, per-file SHA256SUMS, pg_restore --list of the dump
#  Restore:      pre-restore safety snapshot, all-or-nothing database restore (single transaction)
# ============================================================
BK_CONF="$SS_ETC/backup.conf"
BK_KEY="$SS_ETC/backup.key"
BK_SSH_KEY="$SS_ETC/backup_ed25519"
BK_LASTFILE="$SS_STATE/backup.last"
BK_LOCK="${SERVER_SETUP_RUN:-/run}/server-setup-backup.lock"
BK_EXTRACT_ROOT="${BK_EXTRACT_ROOT:-/}"
BK_ITER=600000
BK_TG_LIMIT=$(( 49 * 1024 * 1024 ))
RW_DB_CONT="remnawave-db"
BK_ALL_COMPS=(db panel nginx sub node acme system)
BK_ST=""; BK_TAG=""; BK_NOUPLOAD=0; BK_PASSFILE=""

bk_cfg()  { cfg_get "$BK_CONF" "$1" "${2:-}"; }
bk_dir()  { bk_cfg dir /var/backups/server-setup; }
bk_acme_home() { echo "${BK_ACME_HOME:-$(dirname "$ACME_BIN")}"; }
bk_host() { local h; h=$(tg_host); echo "${h//[^A-Za-z0-9._-]/_}"; }
st_get()  { cfg_get "$BK_ST/state" "$1" "${2:-}"; }
st_set()  { cfg_set "$BK_ST/state" "$1" "$2"; }
rw_env_get() { grep -m1 "^$1=" "$RW_DIR/.env" 2>/dev/null | cut -d= -f2- | tr -d "\r\"'"; }
bk_human() {   # bytes -> 12.3 MB
  awk -v b="${1:-0}" 'BEGIN { split("B KB MB GB TB", u, " "); i = 1; while (b >= 1024 && i < 5) { b /= 1024; i++ } printf (i == 1 ? "%d %s" : "%.1f %s"), b, u[i] }'
}
bk_comp_label() {
  case $1 in
    db) echo "Database (PostgreSQL dump)" ;; panel) echo "Panel files (.env, compose)" ;;
    nginx) echo "Nginx config + certificates" ;; sub) echo "Subscription page" ;;
    node) echo "Node (compose, tls)" ;; acme) echo "acme.sh (account, certificates)" ;;
    system) echo "System settings (reference only)" ;; *) echo "$1" ;;
  esac
}
bk_comp_available() {
  case $1 in
    db)     [[ -f "$RW_DIR/.env" ]] && [[ "$(docker inspect -f '{{.State.Running}}' "$RW_DB_CONT" 2>/dev/null)" == true ]] ;;
    panel)  [[ -f "$RW_DIR/.env" ]] ;;
    nginx)  [[ -f "$NG_DIR/nginx.conf" ]] ;;
    sub)    [[ -f "$SP_DIR/docker-compose.yml" ]] ;;
    node)   [[ -f "$RN_DIR/docker-compose.yml" ]] ;;
    acme)   [[ -d "$(bk_acme_home)" && -n "$(ls -A "$(bk_acme_home)" 2>/dev/null)" ]] ;;
    system) return 0 ;;
    *)      return 1 ;;
  esac
}
# components that are both wanted (Settings) and present on this server
bk_selected_comps() {
  local want c; want=$(bk_cfg components "")
  for c in "${BK_ALL_COMPS[@]}"; do
    if [[ -n $want && " $want " != *" $c "* ]]; then continue; fi
    if bk_comp_available "$c"; then printf '%s\n' "$c"; fi
  done
}

# ---------- file names, listing, retention ----------
BK_NAME_RE='^srvbk-[A-Za-z0-9._-]+-([0-9]{8}-[0-9]{6})(-pre-(restore|update|uninstall))?\.tar\.gz(\.enc)?$'
bk_name_stamp() { [[ $1 =~ $BK_NAME_RE ]] && printf '%s' "${BASH_REMATCH[1]}"; }
bk_stamp_epoch() { date -d "${1:0:4}-${1:4:2}-${1:6:2} ${1:9:2}:${1:11:2}:${1:13:2}" +%s 2>/dev/null; }
# bk_list_dir DIR -> backup file names, newest first (the pre-restore snapshots are included)
bk_list_dir() {
  local f s
  for f in "$1"/srvbk-*.tar.gz "$1"/srvbk-*.tar.gz.enc; do
    [[ -f $f ]] || continue
    f=${f##*/}; s=$(bk_name_stamp "$f") || continue
    printf '%s %s\n' "$s" "$f"
  done | sort -r | cut -d' ' -f2-
}
# bk_retention_plan DAILY WEEKLY MONTHLY < names (newest first)  ->  names to delete
#   keeps: the newest DAILY backups, then the newest one of each of the next WEEKLY weeks,
#   and the newest one of each of the next MONTHLY months. Safety snapshots (pre-restore / pre-update / pre-uninstall): newest 3 only.
bk_retention_plan() {
  local kd=$1 kw=$2 km=$3 name st ep wk mo n=0 w=0 m=0 keep p=0
  local -A sw=() sm=()
  (( kd < 1 )) && kd=1
  while IFS= read -r name; do
    [[ -n $name ]] || continue
    [[ $name =~ $BK_NAME_RE ]] || continue
    if [[ -n ${BASH_REMATCH[2]} ]]; then
      p=$(( p + 1 )); (( p > 3 )) && printf '%s\n' "$name"
      continue
    fi
    st=${BASH_REMATCH[1]}
    n=$(( n + 1 ))
    wk=$(date -d "${st:0:4}-${st:4:2}-${st:6:2}" +%G-%V 2>/dev/null) || wk=""
    wk=${wk:-unknown}; mo=${st:0:6}
    if (( n <= kd )); then sw[$wk]=1; sm[$mo]=1; continue; fi
    keep=0
    if [[ -z ${sw[$wk]:-} ]] && (( w < kw )); then keep=1; w=$(( w + 1 )); sw[$wk]=1; fi
    if [[ -z ${sm[$mo]:-} ]] && (( m < km )); then keep=1; m=$(( m + 1 )); sm[$mo]=1; fi
    (( keep )) || printf '%s\n' "$name"
  done
}
bk_rm_set() {   # remove a backup together with its sidecars
  rm -f -- "$1" "$1.sha256" "$1.info"
}

# ---------- encryption ----------
bk_encrypting() { [[ $(bk_cfg encrypt 0) == 1 ]]; }
bk_key_new() {   # creates the key file (never overwrites an existing one)
  [[ -s $BK_KEY ]] && return 0
  ss_dirs || return 1
  ( umask 077; openssl rand -base64 33 | tr -d '\n=' > "$BK_KEY" ) || return 1
  chmod 600 "$BK_KEY"
}
bk_open() {   # FILE -> the plain .tar.gz stream
  local f=$1
  if [[ $f == *.enc ]]; then
    openssl enc -d -aes-256-cbc -pbkdf2 -iter "$BK_ITER" -pass "file:${BK_PASSFILE:-$BK_KEY}" < "$f"
  else
    cat -- "$f"
  fi
}

# ---------- SSH / SFTP destination ----------
bk_ssh_on()   { [[ $(bk_cfg dest_ssh 0) == 1 && -n $(bk_cfg ssh_host) && -n $(bk_cfg ssh_user) ]]; }
bk_ssh_args() {   # sets BK_SSHO (ssh) and BK_SCPO (scp)
  local k=$BK_SSH_KEY port; port=$(bk_cfg ssh_port 22)
  BK_SSHO=(-p "$port" -o BatchMode=yes -o StrictHostKeyChecking=accept-new -o ConnectTimeout=15)
  BK_SCPO=(-P "$port" -o BatchMode=yes -o StrictHostKeyChecking=accept-new -o ConnectTimeout=15)
  if [[ -f $k ]]; then BK_SSHO+=(-i "$k"); BK_SCPO+=(-i "$k"); fi
}
bk_ssh_target() { printf '%s@%s' "$(bk_cfg ssh_user)" "$(bk_cfg ssh_host)"; }
bk_ssh_dir()    { bk_cfg ssh_dir "/var/backups/server-setup-$(bk_host)"; }
bk_ssh_cmd()    { bk_ssh_args; ssh "${BK_SSHO[@]}" "$(bk_ssh_target)" "$@"; }
bk_ssh_test()   {
  local d; d=$(printf '%q' "$(bk_ssh_dir)")
  bk_ssh_cmd "mkdir -p $d && test -w $d && echo ssh-ok" 2>&1 | grep -q ssh-ok
}
bk_ssh_upload() {   # local file -> remote dir (to a .partial name first, then renamed)
  local f=$1 b d t; b=${f##*/}; d=$(bk_ssh_dir); t=$(bk_ssh_target)
  bk_ssh_cmd "mkdir -p $(printf '%q' "$d")" || return 1
  bk_ssh_args
  scp "${BK_SCPO[@]}" "$f" "$f.sha256" "$f.info" "$t:$d/" || return 1
  return 0
}
bk_ssh_list() { bk_ssh_cmd "ls -1 $(printf '%q' "$(bk_ssh_dir)")" 2>/dev/null | grep -E "$BK_NAME_RE" | sort -r; }
bk_ssh_fetch() {   # name destdir
  bk_ssh_args
  scp "${BK_SCPO[@]}" "$(bk_ssh_target):$(bk_ssh_dir)/$1" "$(bk_ssh_target):$(bk_ssh_dir)/$1.sha256" "$(bk_ssh_target):$(bk_ssh_dir)/$1.info" "$2/" 2>/dev/null || \
  scp "${BK_SCPO[@]}" "$(bk_ssh_target):$(bk_ssh_dir)/$1" "$2/"
}
bk_ssh_prune() {   # applies the retention plan on the remote directory
  local d name; d=$(bk_ssh_dir)
  bk_ssh_list | bk_retention_plan "$(bk_cfg keep_daily 7)" "$(bk_cfg keep_weekly 4)" "$(bk_cfg keep_monthly 3)" | while IFS= read -r name; do
    bk_ssh_cmd "cd $(printf '%q' "$d") && rm -f -- $(printf '%q' "$name") $(printf '%q' "$name.sha256") $(printf '%q' "$name.info")"
  done
}

# ---------- creating a backup (every step is a function that talks to the next one through $BK_ST/state) ----------
bk_tar_comp() {   # component outfile
  local c=$1 out=$2 rc=0 home
  case $c in
    panel) tar --numeric-owner -C / -cpf "$out" --exclude="${NG_DIR#/}" --exclude="${SP_DIR#/}" --exclude='*.bak-*' --exclude='.compose.*' "${RW_DIR#/}" || rc=$? ;;
    nginx) tar --numeric-owner -C / -cpf "$out" --exclude='*.bak-*' "${NG_DIR#/}" || rc=$? ;;
    sub)   tar --numeric-owner -C / -cpf "$out" --exclude='*.bak-*' "${SP_DIR#/}" || rc=$? ;;
    node)  tar --numeric-owner -C / -cpf "$out" --exclude='*.bak-*' --exclude='.compose.*' "${RN_DIR#/}" || rc=$? ;;
    acme)  home=$(bk_acme_home); tar --numeric-owner -C / -cpf "$out" --exclude='*.log' "${home#/}" || rc=$? ;;
    system) bk_tar_system "$out" || rc=$? ;;
  esac
  (( rc == 1 )) && { echo "note: some files changed while they were read ($c); continuing"; rc=0; }
  return $rc
}
bk_tar_system() {
  local out=$1 root="$BK_ST/sysroot" f
  rm -rf "$root"; mkdir -p "$root/var/lib/server-setup"
  crontab -l > "$root/var/lib/server-setup/crontab.root.txt" 2>/dev/null || rm -f "$root/var/lib/server-setup/crontab.root.txt"
  local -a list=(/etc/ssh/sshd_config.d/00-server-setup.conf /etc/fail2ban/jail.d/server-setup.local /etc/ufw/ufw.conf /etc/ufw/user.rules /etc/ufw/user6.rules
                 /etc/ufw/after.rules /etc/sysctl.d/99-server-setup.conf /etc/sysctl.d/98-server-setup-swap.conf /etc/docker/daemon.json /etc/systemd/journald.conf.d/server-setup.conf
                 /etc/apt/apt.conf.d/52-server-setup-unattended /etc/apt/apt.conf.d/20auto-upgrades /etc/audit/rules.d/server-setup.rules "$SS_UNITS"/server-setup-*.service "$SS_UNITS"/server-setup-*.timer "$SS_ETC"/*.conf)
  for f in "${list[@]}"; do [[ -f $f ]] && cp -a --parents "$f" "$root/"; done
  tar --numeric-owner -C "$root" -cpf "$out" .
}
bk_est_bytes() {   # rough size of everything that will be archived
  local c total=0 p kb
  for c in "$@"; do
    case $c in
      db) p="" ;; panel) p=$RW_DIR ;; nginx) p=$NG_DIR ;; sub) p=$SP_DIR ;; node) p=$RN_DIR ;; acme) p=$(bk_acme_home) ;; *) p="" ;;
    esac
    [[ -n $p && -e $p ]] || continue
    kb=$(du -sk "$p" 2>/dev/null | cut -f1); total=$(( total + ${kb:-0} * 1024 ))
  done
  if printf '%s\n' "$@" | grep -qx db; then
    kb=$(docker exec "$RW_DB_CONT" psql -U "$(rw_env_get POSTGRES_USER)" -d "$(rw_env_get POSTGRES_DB)" -tAc 'select pg_database_size(current_database())' 2>/dev/null | tr -dc '0-9')
    total=$(( total + ${kb:-0} ))
  fi
  echo "$total"
}

bk_step_pre() {
  local dir comps c need avail enc; dir=$(bk_dir)
  mapfile -t comps < <(st_get comps | tr ' ' '\n')
  for c in tar gzip sha256sum; do command -v "$c" >/dev/null 2>&1 || { echo "missing tool: $c"; return 1; }; done
  if bk_encrypting; then
    command -v openssl >/dev/null 2>&1 || { echo "openssl is needed for encryption"; return 1; }
    [[ -s $BK_KEY ]] || { echo "Encryption is on but $BK_KEY is missing. Re-create it in Backup › Settings › Encryption, or switch encryption off."; return 1; }
  fi
  if printf '%s\n' "${comps[@]}" | grep -qx db; then
    docker exec "$RW_DB_CONT" true 2>/dev/null || { echo "the database container ($RW_DB_CONT) is not running"; return 1; }
  fi
  if (( ! BK_NOUPLOAD )); then
    if bk_ssh_on; then command -v scp >/dev/null 2>&1 && command -v ssh >/dev/null 2>&1 || { echo "ssh/scp not installed (needed for the SSH destination)"; return 1; }; fi
    if [[ $(bk_cfg dest_tg 0) == 1 ]]; then command -v curl >/dev/null 2>&1 || { echo "curl is needed for Telegram"; return 1; }; tg_load || { echo "Telegram is switched on but the bot token / chat id are not set"; return 1; }; fi
  fi
  need=$(bk_est_bytes "${comps[@]}")
  st_set est "$need"
  avail=$(df -Pk "$dir" | awk 'NR==2 {print $4 * 1024}')
  # staging + the packed archive need roughly 2.2x the data
  if (( avail < need * 22 / 10 + 50 * 1024 * 1024 )); then
    echo "not enough free space in $dir: $(bk_human "$avail") free, about $(bk_human $(( need * 22 / 10 + 50 * 1024 * 1024 ))) needed"
    return 1
  fi
  echo "ok: components=${comps[*]} estimate=$(bk_human "$need") free=$(bk_human "$avail")"
}

bk_step_db() {
  local out="$BK_ST/bundle/db/remnawave.dump" pu pdb est size pid
  pu=$(rw_env_get POSTGRES_USER); pu=${pu:-postgres}; pdb=$(rw_env_get POSTGRES_DB); pdb=${pdb:-postgres}
  mkdir -p "$BK_ST/bundle/db"
  st_set db_user "$pu"; st_set db_name "$pdb"
  docker exec "$RW_DB_CONT" pg_dump -U "$pu" -d "$pdb" -Fc --no-owner > "$out" &
  pid=$!
  est=$(( $(st_get est 0) / 4 + 1 ))
  while kill -0 "$pid" 2>/dev/null; do
    size=$(stat -c %s "$out" 2>/dev/null || echo 0)
    prog $(( size * 95 / est > 95 ? 95 : size * 95 / est )) "dump $(bk_human "$size")"
    sleep 0.5
  done
  wait "$pid" || { echo "pg_dump failed"; return 1; }
  [[ -s $out ]] || { echo "the database dump is empty"; return 1; }
  # the dump must be readable by pg_restore
  docker exec -i "$RW_DB_CONT" pg_restore --list < "$out" > "$BK_ST/db.list" || { echo "pg_restore cannot read the new dump"; return 1; }
  [[ -s "$BK_ST/db.list" ]] || { echo "the dump has no table of contents"; return 1; }
  st_set pg_version "$(docker exec "$RW_DB_CONT" postgres --version 2>/dev/null | head -n 1)"
  echo "database dump: $(bk_human "$(stat -c %s "$out")")"
}

bk_step_files() {
  local c i=0 comps n out
  mapfile -t comps < <(st_get comps | tr ' ' '\n' | grep -vx db)
  n=${#comps[@]}
  mkdir -p "$BK_ST/bundle/files"
  for c in "${comps[@]}"; do
    [[ -n $c ]] || continue
    prog $(( i * 100 / (n > 0 ? n : 1) )) "$(bk_comp_label "$c")"
    out="$BK_ST/bundle/files/$c.tar"
    bk_tar_comp "$c" "$out" || { echo "archiving $c failed"; return 1; }
    [[ -s $out ]] || { echo "the archive for $c is empty"; return 1; }
    echo "$c: $(bk_human "$(stat -c %s "$out")")"
    i=$(( i + 1 ))
  done
}

bk_step_manifest() {
  local b="$BK_ST/bundle" mf c; mf="$b/manifest.txt"
  {
    echo "format=1"
    echo "created=$(date -Iseconds)"
    echo "epoch=$(date +%s)"
    echo "host=$(tg_host)"
    echo "script_version=$VERSION"
    echo "os=$(. /etc/os-release 2>/dev/null; echo "${PRETTY_NAME:-unknown}")"
    echo "kernel=$(uname -r)"
    echo "components=$(st_get comps)"
    echo "encrypted=$(bk_encrypting && echo 1 || echo 0)"
    echo "rw_dir=$RW_DIR"; echo "ng_dir=$NG_DIR"; echo "sp_dir=$SP_DIR"; echo "rn_dir=$RN_DIR"; echo "acme_home=$(bk_acme_home)"
    echo "db_user=$(st_get db_user)"; echo "db_name=$(st_get db_name)"; echo "pg_version=$(st_get pg_version)"
    for c in "${BK_ALL_COMPS[@]}"; do
      if [[ -f $b/files/$c.tar ]]; then echo "size_$c=$(stat -c %s "$b/files/$c.tar")"; fi
    done
    [[ -f $b/db/remnawave.dump ]] && echo "size_db=$(stat -c %s "$b/db/remnawave.dump")"
    echo "images=$(docker ps --format '{{.Names}}={{.Image}}' 2>/dev/null | tr '\n' ' ')"
  } > "$mf"
  ( cd "$b" && find . -type f ! -name SHA256SUMS -print0 | sort -z | xargs -0 sha256sum > SHA256SUMS ) || return 1
  [[ -s "$b/SHA256SUMS" ]] || { echo "no checksums written"; return 1; }
  echo "manifest and $(wc -l < "$b/SHA256SUMS") checksums written"
}

bk_step_pack() {
  local dir stamp name final part bundle_name pid est size
  dir=$(bk_dir); stamp=$(date +%Y%m%d-%H%M%S)
  name="srvbk-$(bk_host)-${stamp}${BK_TAG:+-$BK_TAG}.tar.gz"
  bk_encrypting && name+=".enc"
  final="$dir/$name"; part="$dir/.$name.partial"
  bundle_name=bundle
  # the folder inside the archive carries the stamp, so unpacking never mixes two backups
  ( cd "$BK_ST" && rm -rf "srvbk-$stamp" && mv bundle "srvbk-$stamp" ) || return 1
  st_set bundle_dir "srvbk-$stamp"
  (
    set -o pipefail
    umask 077
    if bk_encrypting; then
      tar -C "$BK_ST" -cf - "srvbk-$stamp" | gzip -6 | openssl enc -aes-256-cbc -pbkdf2 -iter "$BK_ITER" -salt -pass "file:$BK_KEY" > "$part"
    else
      tar -C "$BK_ST" -cf - "srvbk-$stamp" | gzip -6 > "$part"
    fi
  ) &
  pid=$!
  est=$(( $(st_get est 0) * 7 / 10 + 1024 ))
  while kill -0 "$pid" 2>/dev/null; do
    size=$(stat -c %s "$part" 2>/dev/null || echo 0)
    prog $(( size * 98 / est > 98 ? 98 : size * 98 / est )) "$(bk_human "$size") written"
    sleep 0.5
  done
  wait "$pid" || { rm -f "$part"; echo "packing failed"; return 1; }
  [[ -s $part ]] || { rm -f "$part"; echo "the archive is empty"; return 1; }
  chmod 600 "$part"
  mv -f "$part" "$final" || return 1
  ( cd "$dir" && sha256sum "$name" > "$name.sha256" ) || return 1
  size=$(stat -c %s "$final")
  {
    echo "file=$name"; echo "created=$(date -Iseconds)"; echo "epoch=$(date +%s)"; echo "host=$(tg_host)"
    echo "version=$VERSION"; echo "encrypted=$(bk_encrypting && echo 1 || echo 0)"; echo "size=$size"
    echo "components=$(st_get comps)"; echo "sha256=$(cut -d' ' -f1 "$dir/$name.sha256")"
    echo "tag=${BK_TAG:-}"
  } > "$final.info"
  chmod 600 "$final.sha256" "$final.info"
  st_set final "$final"; st_set size "$size"
  echo "$name ($(bk_human "$size"))"
}

# Reads the whole archive back: decrypts, checks the gzip CRC and the tar structure.
bk_step_verify() {
  local f; f=$(st_get final)
  [[ -s $f ]] || { echo "archive missing"; return 1; }
  ( cd "$(dirname "$f")" && sha256sum -c --quiet "$(basename "$f").sha256" ) || { echo "checksum mismatch"; return 1; }
  ( set -o pipefail; bk_open "$f" | tar -tzf - > "$BK_ST/archive.list" ) || { echo "the archive cannot be read back (wrong key or damaged file)"; return 1; }
  grep -q '/manifest.txt$' "$BK_ST/archive.list" || { echo "manifest.txt not found in the archive"; return 1; }
  grep -q '/SHA256SUMS$' "$BK_ST/archive.list"   || { echo "SHA256SUMS not found in the archive"; return 1; }
  echo "archive verified: $(wc -l < "$BK_ST/archive.list") entries"
}

bk_step_ssh() {
  local f; f=$(st_get final)
  bk_ssh_upload "$f" || { echo "upload to the SSH server failed"; return 1; }
  echo "uploaded to $(bk_ssh_target):$(bk_ssh_dir)"
}
bk_step_tg() {
  local f size; f=$(st_get final); size=$(st_get size 0)
  if (( size > BK_TG_LIMIT )); then
    tg_message "Backup created ($(bk_human "$size")) but it is too big for Telegram (limit 50 MB): $(basename "$f")" || true
    echo "too big for Telegram, only a notice was sent"
    return 0
  fi
  tg_document "$f" "Backup $(basename "$f") · $(bk_human "$size") · $(st_get comps)" || { echo "Telegram upload failed"; return 1; }
  echo "sent to Telegram"
}
bk_step_retention() {
  local dir del=0 name; dir=$(bk_dir)
  while IFS= read -r name; do
    [[ -n $name ]] || continue
    bk_rm_set "$dir/$name"; del=$(( del + 1 ))
  done < <(bk_list_dir "$dir" | bk_retention_plan "$(bk_cfg keep_daily 7)" "$(bk_cfg keep_weekly 4)" "$(bk_cfg keep_monthly 3)")
  if bk_ssh_on && (( ! BK_NOUPLOAD )); then bk_ssh_prune || echo "remote retention failed (ignored)"; fi
  echo "retention: $del old backup(s) removed"
}

# bk_execute [TAG]  -> creates one backup, with the progress display (or plain lines without a terminal)
bk_execute() {
  BK_TAG=${1:-}
  local dir comps rc=0 n lockdir t0=$SECONDS
  dir=$(bk_dir); lockdir=$(dirname "$BK_LOCK"); mkdir -p "$lockdir" "$dir" && chmod 700 "$dir"
  exec 9>"$BK_LOCK"
  if ! flock -n 9; then err "Another backup or restore is running right now."; exec 9>&-; return 1; fi
  BK_ST=$(mktemp -d "$dir/.work.XXXXXX") || { exec 9>&-; return 1; }
  chmod 700 "$BK_ST"; export BK_ST BK_TAG BK_NOUPLOAD
  mapfile -t comps < <(bk_selected_comps)
  if (( ${#comps[@]} == 0 )); then err "Nothing to back up on this server."; bk_end 1 "nothing to back up"; return 1; fi
  st_set comps "${comps[*]}"
  n=5   # pre, manifest, pack, verify, retention
  printf '%s\n' "${comps[@]}" | grep -qx db && n=$(( n + 1 ))
  printf '%s\n' "${comps[@]}" | grep -vqx db && n=$(( n + 1 ))
  if (( ! BK_NOUPLOAD )); then
    bk_ssh_on && n=$(( n + 1 ))
    [[ $(bk_cfg dest_tg 0) == 1 ]] && n=$(( n + 1 ))
  fi
  steps_begin "$n"
  run "Checking tools, key and free space"   bk_step_pre       || rc=1
  if (( rc == 0 )) && printf '%s\n' "${comps[@]}" | grep -qx db; then
    run "Dumping the database"                bk_step_db        || rc=1
  fi
  if (( rc == 0 )) && printf '%s\n' "${comps[@]}" | grep -vqx db; then
    run "Archiving configuration and certificates" bk_step_files || rc=1
  fi
  (( rc == 0 )) && { run "Writing manifest and checksums" bk_step_manifest || rc=1; }
  (( rc == 0 )) && { run "Packing$(bk_encrypting && echo ' and encrypting')" bk_step_pack || rc=1; }
  (( rc == 0 )) && { run "Verifying the archive" bk_step_verify || rc=1; }
  if (( rc == 0 && ! BK_NOUPLOAD )); then
    if bk_ssh_on; then run "Uploading to the SSH server" bk_step_ssh || rc=1; fi
    if (( rc == 0 )) && [[ $(bk_cfg dest_tg 0) == 1 ]]; then run "Sending to Telegram" bk_step_tg || rc=1; fi
  fi
  (( rc == 0 )) && { run "Applying retention" bk_step_retention || rc=1; }
  finish $rc
  bk_end "$rc" "$(( SECONDS - t0 ))"
  return $rc
}
BK_LAST_FILE=""
bk_end() {   # rc detail
  local rc=$1 detail=${2:-} final size comps
  final=$(st_get final); size=$(st_get size 0); comps=$(st_get comps)
  BK_LAST_FILE=$final
  if [[ -n $BK_ST && -d $BK_ST ]]; then rm -rf "$BK_ST"; fi
  exec 9>&-
  [[ -z $BK_TAG ]] || return 0
  ss_dirs
  if (( rc == 0 )); then
    { echo "time=$(date +%s)"; echo "status=ok"; echo "file=$final"; echo "size=$size"; echo "components=$comps"; } > "$BK_LASTFILE"
    if [[ $(bk_cfg notify_ok 1) == 1 && $(bk_cfg dest_tg 0) != 1 ]] && notify_any; then
      notify_all "Backup OK: $(basename "$final") · $(bk_human "$size") · $comps" || true
    fi
  else
    { echo "time=$(date +%s)"; echo "status=failed"; echo "detail=$detail"; } > "$BK_LASTFILE"
    if notify_any; then notify_all "Backup FAILED: $detail (see $LOG)" || true; fi
  fi
}

# ---------- reading and verifying an existing archive ----------
bk_info_get() { cfg_get "$1.info" "$2" "${3:-}"; }
# bk_verify FILE [deep]   prints one line per check; returns 1 when something is wrong
bk_verify() {
  local f=$1 deep=${2:-0} bad=0 tmp d sums
  [[ -f $f ]] || { echo "FAIL  file not found: $f"; return 1; }
  if [[ -f $f.sha256 ]]; then
    if ( cd "$(dirname "$f")" && sha256sum -c --quiet "$(basename "$f").sha256" >/dev/null 2>&1 ); then echo "ok    sha256 matches the sidecar"; else echo "FAIL  sha256 does not match the sidecar (file changed or damaged)"; return 1; fi
  else echo "warn  no .sha256 sidecar, checksum of the file itself not checked"; fi
  if [[ $f == *.enc && ! -s ${BK_PASSFILE:-$BK_KEY} ]]; then echo "FAIL  encrypted, but no key is available (${BK_PASSFILE:-$BK_KEY})"; return 1; fi
  tmp=$(mktemp -d "$(bk_dir)/.verify.XXXXXX" 2>/dev/null || mktemp -d) || return 1
  if ! ( set -o pipefail; bk_open "$f" | tar -tzf - > "$tmp/list" ) 2>"$tmp/err"; then
    echo "FAIL  cannot decrypt/read the archive ($(head -c 200 "$tmp/err" | tr '\n' ' '))"; rm -rf "$tmp"; return 1
  fi
  echo "ok    archive readable: $(wc -l < "$tmp/list") entries"
  if (( deep )); then
    mkdir -p "$tmp/x"
    if ! ( set -o pipefail; bk_open "$f" | tar -xzf - -C "$tmp/x" ) 2>"$tmp/err"; then echo "FAIL  unpacking failed"; rm -rf "$tmp"; return 1; fi
    d=$(find "$tmp/x" -mindepth 1 -maxdepth 1 -type d | head -n 1)
    if [[ -f $d/SHA256SUMS ]] && ( cd "$d" && sha256sum -c --quiet SHA256SUMS >/dev/null 2>&1 ); then echo "ok    every file matches SHA256SUMS ($(wc -l < "$d/SHA256SUMS") files)"; else echo "FAIL  SHA256SUMS mismatch"; bad=1; fi
    for sums in "$d"/files/*.tar; do
      [[ -f $sums ]] || continue
      if tar -tf "$sums" >/dev/null 2>&1; then echo "ok    $(basename "$sums") is a valid tar"; else echo "FAIL  $(basename "$sums") is damaged"; bad=1; fi
    done
    if [[ -f $d/db/remnawave.dump ]]; then
      if docker inspect -f '{{.State.Running}}' "$RW_DB_CONT" 2>/dev/null | grep -q true; then
        if docker exec -i "$RW_DB_CONT" pg_restore --list < "$d/db/remnawave.dump" >/dev/null 2>&1; then echo "ok    database dump is readable by pg_restore"; else echo "FAIL  pg_restore cannot read the dump"; bad=1; fi
      else echo "warn  database container is not running here, dump readability not tested"; fi
    fi
    [[ -f $d/manifest.txt ]] && echo "info  created $(cfg_get "$d/manifest.txt" created) on $(cfg_get "$d/manifest.txt" host), components: $(cfg_get "$d/manifest.txt" components)"
  fi
  rm -rf "$tmp"
  (( bad == 0 ))
}

# ---------- restore (engine) ----------
# Steps share data through $BK_ST/state:  src (archive), bundle (unpacked folder), comps (to restore)
bk_step_unpack() {
  local f; f=$(st_get src)
  mkdir -p "$BK_ST/x"
  if [[ -f $f.sha256 ]]; then ( cd "$(dirname "$f")" && sha256sum -c --quiet "$(basename "$f").sha256" ) || { echo "checksum mismatch: the file is damaged"; return 1; }; fi
  ( set -o pipefail; bk_open "$f" | tar -xzf - -C "$BK_ST/x" ) || { echo "cannot unpack (wrong key or damaged archive)"; return 1; }
  local d; d=$(find "$BK_ST/x" -mindepth 1 -maxdepth 1 -type d | head -n 1)
  [[ -n $d && -f $d/manifest.txt && -f $d/SHA256SUMS ]] || { echo "this is not a Server Setup backup"; return 1; }
  [[ $(cfg_get "$d/manifest.txt" format) == 1 ]] || { echo "unknown backup format $(cfg_get "$d/manifest.txt" format)"; return 1; }
  ( cd "$d" && sha256sum -c --quiet SHA256SUMS ) || { echo "a file inside the archive does not match its checksum"; return 1; }
  st_set bundle "$d"
  echo "unpacked and verified: $(cfg_get "$d/manifest.txt" components)"
}
bk_compose_dir() {   # component -> its compose directory
  case $1 in panel|db) echo "$RW_DIR" ;; nginx) echo "$NG_DIR" ;; sub) echo "$SP_DIR" ;; node) echo "$RN_DIR" ;; esac
}
bk_step_stop() {   # stops the stacks that are about to be overwritten
  local c d seen=" " i
  local -a order=($(st_get comps))
  for (( i = ${#order[@]} - 1; i >= 0; i-- )); do       # reverse order: node, subscription, nginx, then the panel
    c=${order[i]}
    d=$(bk_compose_dir "$c"); [[ -n $d && -f $d/docker-compose.yml ]] || continue
    [[ $seen == *" $d "* ]] && continue
    seen+="$d "
    ( cd "$d" && docker compose down ) || { echo "could not stop the stack in $d"; return 1; }
  done
}
bk_step_restore_files() {   # component
  local c=$1 b; b=$(st_get bundle)
  [[ -s $b/files/$c.tar ]] || { echo "the backup has no $c archive"; return 1; }
  mkdir -p "$BK_EXTRACT_ROOT"
  tar --numeric-owner -C "$BK_EXTRACT_ROOT" -xpf "$b/files/$c.tar" || { echo "extracting $c failed"; return 1; }
  if [[ $c == system && -f "$BK_EXTRACT_ROOT/var/lib/server-setup/crontab.root.txt" ]]; then
    crontab "$BK_EXTRACT_ROOT/var/lib/server-setup/crontab.root.txt" 2>/dev/null || echo "note: could not restore the root crontab"
    systemctl daemon-reload 2>/dev/null || true
  fi
  if [[ $c == acme && -x $ACME_BIN ]]; then "$ACME_BIN" --install-cronjob >/dev/null 2>&1 || true; fi
  echo "$c restored"
}
bk_db_wait() {
  local i pu pdb; pu=$(rw_env_get POSTGRES_USER); pu=${pu:-postgres}; pdb=$(rw_env_get POSTGRES_DB); pdb=${pdb:-postgres}
  for (( i = 0; i < 90; i++ )); do
    docker exec "$RW_DB_CONT" pg_isready -U "$pu" -d "$pdb" >/dev/null 2>&1 && return 0
    sleep 1
  done
  echo "the database did not become ready in 90 seconds"; return 1
}
bk_step_db_up() {
  ( cd "$RW_DIR" && docker compose up -d "$RW_DB_CONT" ) || { echo "could not start the database container"; return 1; }
  bk_db_wait
}
bk_step_restore_db() {
  local b pu pdb; b=$(st_get bundle)
  pu=$(cfg_get "$b/manifest.txt" db_user postgres); pdb=$(cfg_get "$b/manifest.txt" db_name postgres)
  [[ -s $b/db/remnawave.dump ]] || { echo "the backup has no database dump"; return 1; }
  # one transaction: if anything fails the current database stays exactly as it was
  docker exec -i "$RW_DB_CONT" pg_restore -U "$pu" -d "$pdb" --single-transaction --clean --if-exists --no-owner --no-privileges < "$b/db/remnawave.dump" \
    || { echo "pg_restore failed; the database was NOT changed"; return 1; }
  echo "database restored"
}
bk_step_start() {   # brings the restored stacks up (pull + up with the layer progress)
  local c d seen=" "
  for c in $(st_get comps); do
    d=$(bk_compose_dir "$c"); [[ -n $d && -f $d/docker-compose.yml ]] || continue
    [[ $seen == *" $d "* ]] && continue
    seen+="$d "
    ( cd "$d" && compose_up ) || { echo "could not start the stack in $d"; return 1; }
  done
}
bk_step_health() {
  local c d bad=0 name seen=" " n
  sleep 4
  for c in $(st_get comps); do
    d=$(bk_compose_dir "$c"); [[ -n $d && -f $d/docker-compose.yml ]] || continue
    [[ $seen == *" $d "* ]] && continue
    seen+="$d "
    while IFS= read -r name; do
      [[ -n $name ]] || continue
      echo "stopped: $name"; bad=1
    done < <( cd "$d" && docker compose ps --status exited --status restarting --format '{{.Name}}' 2>/dev/null )
  done
  (( bad == 0 )) && echo "all restored containers are running"
  return $bad
}

# bk_restore_execute FILE "comps..."  (the archive is already verified/decrypted-capable; makes a safety snapshot first)
bk_restore_execute() {
  local f=$1 comps=$2 rc=0 n=0 c has_db=0 has_stack=0 snap=0 dir t0=$SECONDS
  dir=$(bk_dir); mkdir -p "$dir" && chmod 700 "$dir"
  exec 9>"$BK_LOCK"
  if ! flock -n 9; then err "Another backup or restore is running right now."; exec 9>&-; return 1; fi
  for c in $comps; do
    [[ $c == db ]] && has_db=1
    case $c in db|panel|nginx|sub|node) has_stack=1 ;; esac
  done
  if (( has_stack )) && ! docker info >/dev/null 2>&1; then
    err "Docker is not running. Install Docker first (System › Install Docker)."; exec 9>&-; return 1
  fi
  # safety snapshot of what is there now (skipped on an empty server)
  if [[ -d $RW_DIR || -d $RN_DIR || -d $NG_DIR ]]; then snap=1; fi
  exec 9>&-
  if (( snap )); then
    info "Saving a safety snapshot of the current state first (local only)..."
    BK_NOUPLOAD=1 bk_execute pre-restore || { err "The safety snapshot failed, nothing was changed."; BK_NOUPLOAD=0; BK_TAG=""; return 1; }
    BK_NOUPLOAD=0; BK_TAG=""
    info "Snapshot: ${BOLD}$BK_LAST_FILE${RST}"
    echo
  fi
  exec 9>"$BK_LOCK"; flock -n 9 || { err "Another backup or restore started in between."; exec 9>&-; return 1; }
  BK_ST=$(mktemp -d "$dir/.work.XXXXXX") || { exec 9>&-; return 1; }
  chmod 700 "$BK_ST"; export BK_ST
  st_set src "$f"; st_set comps "$comps"
  # unpack, [stop], one step per file component, [db up + db restore], [start], [health]
  n=1; (( has_stack )) && n=$(( n + 3 ))
  for c in $comps; do [[ $c == db ]] || n=$(( n + 1 )); done
  (( has_db )) && n=$(( n + 2 ))
  steps_begin "$n"
  run "Unpacking and verifying the backup" bk_step_unpack || rc=1
  (( rc == 0 && has_stack )) && { run "Stopping the services that will be replaced" bk_step_stop || rc=1; }
  for c in $comps; do
    [[ $c == db ]] && continue
    (( rc == 0 )) && { run "Restoring $(bk_comp_label "$c")" bk_step_restore_files "$c" || rc=1; }
  done
  if (( rc == 0 && has_db )); then
    run "Starting the database container" bk_step_db_up       || rc=1
    (( rc == 0 )) && { run "Restoring the database (single transaction)" bk_step_restore_db || rc=1; }
  fi
  (( rc == 0 && has_stack )) && { run "Starting the services" bk_step_start || rc=1; }
  (( rc == 0 && has_stack )) && { run "Checking that everything runs" bk_step_health || rc=1; }
  finish $rc
  rm -rf "$BK_ST"; BK_ST=""
  exec 9>&-
  if (( rc != 0 )); then
    err "The restore stopped. Nothing was lost: the state before it is in the safety snapshot${BK_LAST_FILE:+ ($BK_LAST_FILE)}."
    info "Fix the cause (see $LOG) and run the restore again, or restore that snapshot the same way."
  else
    ok "Restore finished in $(fmt_time $(( SECONDS - t0 )))."
  fi
  return $rc
}
#<<END:backup>>

#<<MODULE:backup_ui>>
# ============================================================
#  BACKUP · screens, schedule, settings and command-line commands
# ============================================================
BK_TIMER="server-setup-backup"

register_module_backup() {
  register_task "Backup" bk_now      "Backup now"          "Database dump, panel, Nginx, certificates, node, acme.sh;Encrypted, verified and checksummed;Sent to your SSH server / Telegram when enabled" task_backup_now bk_badge_last
  register_task "Backup" bk_restore  "Restore"             "From this server, an SSH server or any file;Safety snapshot of the current state first;Database restore is all-or-nothing" task_restore
  register_task "Backup" bk_list     "Backups"             "Every backup with date, size and encryption;Verify (quick or deep), details, delete" bk_list_menu "" 0
  register_task "Backup" bk_sched    "Schedule"            "Daily, twice a day or weekly via a systemd timer;Runs this tool without a terminal;Failures are reported to Telegram" bk_sched_menu bk_badge_sched 0
  register_task "Backup" bk_settings "Settings"            "Folder, what to include, how many to keep;Encryption key;Telegram and SSH server destinations" bk_settings_menu "" 0
}

# ---------- badges ----------
bk_badge_last() {
  local t st age
  st=$(cfg_get "$BK_LASTFILE" status); t=$(cfg_get "$BK_LASTFILE" time)
  if [[ -z $t ]]; then printf '%s○ never run' "$YEL"; return; fi
  age=$(( ($(date +%s) - t) / 60 ))
  local txt
  if   (( age < 60 ));   then txt="${age}m ago"
  elif (( age < 2880 )); then txt="$(( age / 60 ))h ago"
  else txt="$(( age / 1440 ))d ago"; fi
  if [[ $st != ok ]]; then printf '%s● last run FAILED (%s)' "$RED" "$txt"
  elif (( age > 2880 )); then printf '%s● last %s' "$YEL" "$txt"
  else printf '%s● last %s' "$GRN" "$txt"; fi
}
bk_badge_sched() {
  local s; s=$(bk_sched_text)
  if [[ $s == off ]]; then printf '%s○ off' "$GRY"; else printf '%s● %s' "$GRN" "$s"; fi
}

# ---------- schedule ----------
bk_sched_text() {
  local m t; m=$(bk_cfg sched_mode off); t=$(bk_cfg sched_time 03:30)
  case $m in daily) echo "daily $t" ;; twice) echo "twice a day from $t" ;; weekly) echo "Sundays $t" ;; *) echo off ;; esac
}
bk_oncal() {   # mode time -> OnCalendar string
  local m=$1 t=$2 h mm h2
  h=${t%%:*}; mm=${t##*:}; h=$(( 10#$h )); h2=$(( (h + 12) % 24 ))
  case $m in
    daily)  printf '*-*-* %02d:%s:00' "$h" "$mm" ;;
    twice)  if (( h < h2 )); then printf '*-*-* %02d,%02d:%s:00' "$h" "$h2" "$mm"; else printf '*-*-* %02d,%02d:%s:00' "$h2" "$h" "$mm"; fi ;;
    weekly) printf 'Sun *-*-* %02d:%s:00' "$h" "$mm" ;;
  esac
}
bk_timer_install() {   # mode time
  local m=$1 t=$2 cal
  cal=$(bk_oncal "$m" "$t") || return 1
  ss_install_self || return 1
  mkdir -p "$SS_UNITS"
  cat > "$SS_UNITS/$BK_TIMER.service" <<EOF
[Unit]
Description=Server Setup Toolkit backup
After=docker.service network-online.target

[Service]
Type=oneshot
ExecStart=$SS_BIN --backup --quiet
Nice=10
IOSchedulingClass=idle
EOF
  cat > "$SS_UNITS/$BK_TIMER.timer" <<EOF
[Unit]
Description=Server Setup Toolkit backup schedule

[Timer]
OnCalendar=$cal
RandomizedDelaySec=10min
Persistent=true

[Install]
WantedBy=timers.target
EOF
  if [[ -d /run/systemd/system ]] || command -v systemctl >/dev/null 2>&1; then
    systemctl daemon-reload && systemctl enable --now "$BK_TIMER.timer" || return 1
  else
    return 1
  fi
  cfg_set "$BK_CONF" sched_mode "$m"; cfg_set "$BK_CONF" sched_time "$t"
}
bk_timer_remove() {
  systemctl disable --now "$BK_TIMER.timer" >/dev/null 2>&1 || true
  rm -f "$SS_UNITS/$BK_TIMER.timer" "$SS_UNITS/$BK_TIMER.service"
  systemctl daemon-reload >/dev/null 2>&1 || true
  cfg_set "$BK_CONF" sched_mode off
}
bk_sched_set() {   # mode
  local m=$1 t
  t=$(bk_cfg sched_time 03:30)
  if [[ $m != off ]]; then
    ask_line "Time of day for the backup (24h, HH:MM, server time) [${t}]"
    [[ -n $REPLY_LINE ]] && t=${REPLY_LINE// /}
    if [[ ! $t =~ ^([01]?[0-9]|2[0-3]):[0-5][0-9]$ ]]; then err "Invalid time: $t (example: 03:30)"; return 1; fi
    [[ ${t%%:*} =~ ^[0-9]$ ]] && t="0$t"
    if bk_timer_install "$m" "$t"; then ok "Scheduled: $(bk_sched_text)"; else err "Could not install the systemd timer (see $LOG)."; return 1; fi
    info "Next run: $(systemctl list-timers "$BK_TIMER.timer" --no-legend 2>/dev/null | awk '{print $1, $2}' | head -n 1)"
  else
    bk_timer_remove; ok "Scheduled backups are off."
  fi
}
bk_sched_menu() {
  sub_menu "Backup › Schedule" \
    "Every day|Once a day at the time you choose|bk_sched_daily" \
    "Twice a day|Every 12 hours, starting at the time you choose|bk_sched_twice" \
    "Every week|Sundays at the time you choose|bk_sched_weekly" \
    "Turn off|Remove the timer, nothing runs automatically|bk_sched_off" \
    "Run the scheduled job now|Same command the timer runs (good for a test)|bk_sched_now"
}
bk_sched_daily()  { bk_sched_set daily; }
bk_sched_twice()  { bk_sched_set twice; }
bk_sched_weekly() { bk_sched_set weekly; }
bk_sched_off()    { bk_sched_set off; }
bk_sched_now()    { section "Scheduled backup (test run)"; ss_install_self >/dev/null 2>&1; bk_ui_prepare && bk_execute; }

# ---------- backup now ----------
bk_ui_prepare() {   # prints the plan; 0 = go
  local c have comps=() want any_enc dest="" free
  info "Backup folder   : ${BOLD}$(bk_dir)${RST}"
  mapfile -t comps < <(bk_selected_comps)
  for c in "${BK_ALL_COMPS[@]}"; do
    if in_list "$c" "${comps[@]:-}"; then printf '    %s✔%s %s\n' "$GRN" "$RST" "$(bk_comp_label "$c")"
    else printf '    %s–%s %s%s%s\n' "$GRY" "$RST" "$GRY" "$(bk_comp_label "$c")" "$RST"; fi
  done
  if (( ${#comps[@]} == 0 )); then err "Nothing to back up on this server."; return 1; fi
  if bk_encrypting; then info "Encryption      : ${GRN}on${RST} (key: $BK_KEY)"
  else warn "Encryption is OFF: the archive contains your panel secrets in clear text. Turn it on in Settings › Encryption."; fi
  bk_ssh_on && dest+="SSH server ($(bk_cfg ssh_host)) "
  [[ $(bk_cfg dest_tg 0) == 1 ]] && dest+="Telegram "
  info "Also sent to    : ${dest:-nowhere (local only)}"
  info "Keeps           : $(bk_cfg keep_daily 7) daily, $(bk_cfg keep_weekly 4) weekly, $(bk_cfg keep_monthly 3) monthly"
  echo
  return 0
}
task_backup_now() {
  section "Backup now"
  bk_ui_prepare || return 1
  confirm "Start the backup?" 0 || { info "Cancelled."; return 1; }
  echo
  bk_execute || return 1
  echo
  ok "Archive: ${BOLD}${BK_LAST_FILE}${RST}"
  if bk_encrypting; then warn "Keep a copy of the key somewhere safe and OFF this server: ${BOLD}$BK_KEY${RST}. Without it the backups cannot be opened."; fi
  info "Restore it any time: Backup › Restore."
}

# ---------- picking an archive ----------
bk_label() {   # file -> one-line description
  local f=$1 ep size enc host tag
  ep=$(bk_info_get "$f" epoch); size=$(bk_info_get "$f" size); enc=$(bk_info_get "$f" encrypted 0); host=$(bk_info_get "$f" host); tag=$(bk_info_get "$f" tag)
  [[ -n $ep ]] || ep=$(stat -c %Y "$f" 2>/dev/null)
  [[ -n $size ]] || size=$(stat -c %s "$f" 2>/dev/null)
  printf '%s · %s · %s%s%s' "$(date -d "@${ep:-0}" '+%Y-%m-%d %H:%M' 2>/dev/null)" "$(bk_human "${size:-0}")" "$([[ $enc == 1 ]] && echo encrypted || echo plain)" "${host:+ · $host}" "${tag:+ · $tag}"
}
# bk_pick "Question" -> PICKED (path) ; 1 = back.  Local files first, then "enter a path", then the SSH server.
bk_pick() {
  local dir name n=0; dir=$(bk_dir); PICKED=""
  local -a items=() descs=() files=()
  while IFS= read -r name; do
    [[ -n $name ]] || continue
    (( n >= 12 )) && break
    items+=("$(bk_label "$dir/$name")"); descs+=("$dir/$name"); files+=("$dir/$name"); n=$(( n + 1 ))
  done < <(bk_list_dir "$dir")
  local base=${#files[@]}
  items+=("Enter a file path…");   descs+=("A backup file somewhere else on this server")
  local ssh_idx=-1
  if bk_ssh_on; then ssh_idx=${#items[@]}; items+=("Fetch from the SSH server…"); descs+=("$(bk_ssh_target):$(bk_ssh_dir)"); fi
  items+=("Back"); descs+=("Return")
  printf '  %s?%s %s\n' "$YEL" "$RST" "$1"
  SM_REDRAW=0
  select_menu items descs 0 "↑/↓ move  ·  Enter select  ·  q back"
  local sel=$MENU_SEL
  if (( sel < base )); then PICKED=${files[sel]}; return 0; fi
  if (( sel == base )); then
    ask_line "Full path of the backup file (srvbk-….tar.gz or .tar.gz.enc)"
    REPLY_LINE=${REPLY_LINE# }; REPLY_LINE=${REPLY_LINE%% }
    [[ -f $REPLY_LINE ]] || { err "File not found: $REPLY_LINE"; return 1; }
    PICKED=$REPLY_LINE; return 0
  fi
  if (( sel == ssh_idx )); then bk_pick_remote; return; fi
  return 1
}
bk_pick_remote() {
  local -a names=() items=() descs=(); local name tmp
  while IFS= read -r name; do [[ -n $name ]] && names+=("$name"); done < <(bk_ssh_list | head -n 15)
  if (( ${#names[@]} == 0 )); then err "No backups found on the SSH server (or it cannot be reached)."; return 1; fi
  for name in "${names[@]}"; do items+=("$name"); descs+=("on $(bk_ssh_target)"); done
  items+=("Back"); descs+=("Return")
  printf '  %s?%s Which one?\n' "$YEL" "$RST"
  select_menu items descs 0 "↑/↓ move  ·  Enter select  ·  q back"
  (( MENU_SEL >= ${#names[@]} )) && return 1
  tmp="$(bk_dir)/.fetch"; mkdir -p "$tmp" && chmod 700 "$tmp"
  info "Downloading ${names[MENU_SEL]} ..."
  bk_ssh_fetch "${names[MENU_SEL]}" "$tmp" || { err "Download failed."; return 1; }
  PICKED="$tmp/${names[MENU_SEL]}"; BK_FETCHED=$tmp
}

# a key for an encrypted archive: the local key, or one typed in (written to a private temp file)
bk_need_key() {   # file
  BK_PASSFILE=""
  [[ $1 == *.enc ]] || return 0
  if [[ -s $BK_KEY ]]; then return 0; fi
  warn "This backup is encrypted and this server has no key file."
  ask_secret "Paste the backup key (the content of backup.key from the source server)"
  [[ -n $REPLY_SECRET ]] || return 1
  BK_PASSFILE=$(mktemp "$(bk_dir)/.key.XXXXXX") || return 1
  chmod 600 "$BK_PASSFILE"; printf '%s' "$REPLY_SECRET" > "$BK_PASSFILE"
}
bk_cleanup_ui() {
  [[ -n $BK_PASSFILE && -f $BK_PASSFILE ]] && rm -f "$BK_PASSFILE"
  BK_PASSFILE=""
  [[ -n ${BK_FETCHED:-} && -d $BK_FETCHED ]] && rm -rf "$BK_FETCHED"
  BK_FETCHED=""
}

# ---------- restore ----------
bk_manifest_of() {   # file -> prints manifest.txt
  ( set -o pipefail; bk_open "$1" | tar -xzf - -O --wildcards '*/manifest.txt' 2>/dev/null )
}
task_restore() {
  section "Restore"
  local f mf host_src comps_avail=() c choice=() items=() descs=() want="" sel_comps=() ans n
  PICKED=""; BK_FETCHED=""
  bk_pick "Which backup do you want to restore?" || { bk_cleanup_ui; info "Cancelled."; return 1; }
  f=$PICKED
  echo; info "Backup: ${BOLD}$(basename "$f")${RST}  ($(bk_label "$f"))"
  bk_need_key "$f" || { err "No key, cannot continue."; bk_cleanup_ui; return 1; }
  echo
  steps_begin 1
  run "Verifying the archive (checksum, decryption, structure)" bk_verify_quiet "$f" || { finish 1; bk_cleanup_ui; return 1; }
  finish 0
  mf=$(mktemp); bk_manifest_of "$f" > "$mf"
  echo
  host_src=$(cfg_get "$mf" host)
  info "Created   : ${BOLD}$(cfg_get "$mf" created)${RST} on ${BOLD}${host_src}${RST} (tool v$(cfg_get "$mf" script_version))"
  info "System    : $(cfg_get "$mf" os)"
  [[ -n $(cfg_get "$mf" pg_version) ]] && info "Database  : $(cfg_get "$mf" pg_version)"
  if [[ $host_src != "$(tg_host)" ]]; then
    warn "This backup comes from ANOTHER server (${host_src}). That is fine for a migration, but point the DNS of your domains here before the certificates need renewing."
  fi
  for c in "${BK_ALL_COMPS[@]}"; do
    in_list "$c" $(cfg_get "$mf" components) || continue
    comps_avail+=("$c")
    items+=("$(bk_comp_label "$c")  ($(bk_human "$(cfg_get "$mf" "size_$c" 0)"))")
    case $c in
      system) descs+=("SSH / UFW / Fail2ban settings of the source server. Off by default: review before applying") choice+=(0) ;;
      db)     descs+=("Replaces the whole panel database with the one in the backup") choice+=(1) ;;
      *)      descs+=("Overwrites the files in the matching folder") choice+=(1) ;;
    esac
  done
  rm -f "$mf"
  echo
  multi_choose "What should be restored?" items descs choice
  for n in "${!comps_avail[@]}"; do (( choice[n] )) && sel_comps+=("${comps_avail[n]}"); done
  if (( ${#sel_comps[@]} == 0 )); then info "Nothing selected."; bk_cleanup_ui; return 1; fi
  if in_list db "${sel_comps[@]}" && ! in_list panel "${sel_comps[@]}" && [[ ! -f $RW_DIR/docker-compose.yml ]]; then
    err "The database can only be restored next to the panel files. Select \"Panel files\" too."; bk_cleanup_ui; return 1
  fi
  echo
  warn "This overwrites: ${BOLD}${sel_comps[*]}${RST}"
  warn "The affected containers stop and start again (a few minutes of downtime)."
  info "A safety snapshot of the current state is taken first, so you can go back."
  echo
  ask_line "Type ${BOLD}RESTORE${RST} to continue (anything else cancels)"
  ans=${REPLY_LINE// /}
  if [[ $ans != RESTORE ]]; then info "Cancelled."; bk_cleanup_ui; return 1; fi
  echo
  bk_restore_execute "$f" "${sel_comps[*]}"; local rc=$?
  if (( rc == 0 )); then
    in_list nginx "${sel_comps[@]}" && info "Certificates came with the backup. Make sure the domains' DNS points to THIS server."
    in_list system "${sel_comps[@]}" && warn "System files were restored. Review SSH (sshd -t), UFW and Fail2ban before relying on them: ${BOLD}Security › ...${RST}"
  fi
  bk_cleanup_ui
  return $rc
}
bk_verify_quiet() { bk_verify "$1" 0; }

# ---------- list / verify / delete ----------
bk_list_menu() {
  local f
  while true; do
    banner compact
    menu_title "Backup › Backups"
    PICKED=""; BK_FETCHED=""
    if ! bk_pick "Pick a backup"; then return 99; fi
    f=$PICKED
    bk_actions "$f"
    bk_cleanup_ui
  done
}
bk_actions() {
  local f=$1
  local -a items=("Quick verify" "Deep verify" "Details" "Delete" "Back")
  local -a descs=("Checksum, decrypt, read every entry" "Also unpacks, checks every file hash and the database dump" "Date, host, components, versions" "Remove this archive and its sidecars" "Back to the list")
  echo
  printf '  %s?%s %s\n' "$YEL" "$RST" "$(basename "$f")"
  select_menu items descs 0 "↑/↓ move  ·  Enter select  ·  q back"
  case $MENU_SEL in
    0|1) bk_need_key "$f" || { err "No key."; pause; return; }
         section "Verify"; bk_verify "$f" "$MENU_SEL" | sed -e "s/^ok /  ${GRN}✔${RST} /" -e "s/^FAIL /  ${RED}✘${RST} /" -e "s/^warn /  ${YEL}!${RST} /" -e "s/^info /  ${BLU}›${RST} /"
         pause ;;
    2) section "Details"; local k
       for k in file created host version encrypted size components sha256; do printf '  %s%-11s%s %s\n' "$GRY" "$k" "$RST" "$(bk_info_get "$f" "$k")"; done
       pause ;;
    3) if confirm "Delete $(basename "$f") for good?"; then bk_rm_set "$f"; ok "Deleted."; fi; pause ;;
  esac
}

# ---------- settings ----------
bk_settings_menu() {
  sub_menu "Backup › Settings" \
    "Backup folder|Where archives are stored on this server|bk_set_dir|bk_badge_dir" \
    "What to back up|Choose the parts that go into every backup|bk_set_comps" \
    "How many to keep|Daily, weekly and monthly retention|bk_set_keep|bk_badge_keep" \
    "Encryption|AES-256 with a random key. Strongly recommended|bk_enc_menu|bk_badge_enc" \
    "Telegram|Bot for backups and alerts (shared with Monitor)|notify_setup|bk_badge_tg" \
    "SSH server|Copy every backup to another server|bk_ssh_setup|bk_badge_ssh"
}
bk_badge_dir()  { printf '%s%s' "$GRY" "$(bk_dir)"; }
bk_badge_keep() { printf '%s%s/%s/%s' "$GRY" "$(bk_cfg keep_daily 7)" "$(bk_cfg keep_weekly 4)" "$(bk_cfg keep_monthly 3)"; }
bk_badge_enc()  { if bk_encrypting; then printf '%s● on' "$GRN"; else printf '%s○ off' "$YEL"; fi; }
bk_badge_tg()   { if tg_load; then if [[ $(bk_cfg dest_tg 0) == 1 ]]; then printf '%s● sending backups' "$GRN"; else printf '%s● bot set' "$GRY"; fi; else printf '%s○ not set' "$GRY"; fi; }
bk_badge_ssh()  { if bk_ssh_on; then printf '%s● %s' "$GRN" "$(bk_cfg ssh_host)"; else printf '%s○ off' "$GRY"; fi; }

bk_set_dir() {
  section "Backup folder"
  local cur; cur=$(bk_dir)
  info "Now: ${BOLD}$cur${RST}"
  ask_line "New folder (absolute path, empty = keep)"
  [[ -n $REPLY_LINE ]] || { info "Unchanged."; return 0; }
  local d=${REPLY_LINE// /}
  if [[ $d != /* ]]; then err "Use an absolute path (starting with /)."; return 1; fi
  case $d in /|/etc|/usr|/bin|/sbin|/lib|/boot|/proc|/sys|/dev) err "Not a sensible place for backups."; return 1 ;; esac
  mkdir -p "$d" && chmod 700 "$d" || { err "Cannot create $d"; return 1; }
  cfg_set "$BK_CONF" dir "$d" && ok "Backups now go to $d"
  [[ $d != "$cur" ]] && info "Existing backups stay in $cur (move them by hand if you want them listed here)."
}
bk_set_comps() {
  section "What to back up"
  local -a items=() descs=() ch=() sel=(); local c n want
  want=$(bk_cfg components "")
  for c in "${BK_ALL_COMPS[@]}"; do
    items+=("$(bk_comp_label "$c")$(bk_comp_available "$c" || echo '  (not on this server)')")
    descs+=("id: $c"); if [[ -z $want || " $want " == *" $c "* ]]; then ch+=(1); else ch+=(0); fi
  done
  multi_choose "Include in every backup" items descs ch
  for n in "${!BK_ALL_COMPS[@]}"; do (( ch[n] )) && sel+=("${BK_ALL_COMPS[n]}"); done
  if (( ${#sel[@]} == 0 )); then err "Select at least one part."; return 1; fi
  cfg_set "$BK_CONF" components "${sel[*]}" && ok "Saved: ${sel[*]}"
  if [[ " ${sel[*]} " == *" db "* && " ${sel[*]} " != *" panel "* ]]; then warn "Without the panel files a database backup cannot be restored on a fresh server."; fi
}
bk_set_keep() {
  section "How many backups to keep"
  info "Daily = the newest N backups. Weekly = then the newest backup of each of the next N weeks. Monthly = the same for months."
  local k v
  for k in daily:7 weekly:4 monthly:3; do
    ask_line "Keep ${k%%:*} [$(bk_cfg "keep_${k%%:*}" "${k##*:}")]"
    v=${REPLY_LINE// /}
    [[ -z $v ]] && continue
    if [[ ! $v =~ ^[0-9]{1,3}$ ]] || { [[ ${k%%:*} == daily ]] && (( 10#$v < 1 )); }; then err "Use a number (daily at least 1)."; return 1; fi
    cfg_set "$BK_CONF" "keep_${k%%:*}" "$(( 10#$v ))"
  done
  ok "Saved: $(bk_badge_keep | sed 's/\x1b\[[0-9;]*m//g') (daily/weekly/monthly)"
}
bk_enc_menu() {
  sub_menu "Backup › Settings › Encryption" \
    "Turn encryption on|Creates a random key and encrypts every new backup|bk_enc_on|bk_badge_enc" \
    "Turn encryption off|New backups are stored as plain archives|bk_enc_off" \
    "Show the key|Display it so you can store a copy off this server|bk_enc_show" \
    "Create a new key|Old backups still need the OLD key|bk_enc_rotate"
}
bk_enc_on() {
  section "Encryption"
  command -v openssl >/dev/null 2>&1 || { err "openssl is not installed."; return 1; }
  bk_key_new || { err "Could not create the key."; return 1; }
  cfg_set "$BK_CONF" encrypt 1
  ok "Encryption is on."
  bk_enc_show
}
bk_enc_off() { section "Encryption"; cfg_set "$BK_CONF" encrypt 0; warn "Encryption is off. New backups are readable by anyone who gets the file."; info "The key file stays at $BK_KEY so old encrypted backups can still be opened."; }
bk_enc_show() {
  [[ -s $BK_KEY ]] || { err "There is no key yet. Turn encryption on first."; return 1; }
  echo
  warn "Save this key in a password manager NOW. If this server dies, the encrypted backups are useless without it."
  printf '\n    %s%s%s\n\n' "$BOLD" "$(cat "$BK_KEY")" "$RST"
  info "It is also stored in $BK_KEY (root only)."
}
bk_enc_rotate() {
  section "New key"
  warn "Backups made so far need the old key. It is kept as ${BK_KEY}.old-<time> so they remain readable."
  confirm "Create a new key?" || { info "Cancelled."; return 1; }
  [[ -s $BK_KEY ]] && mv -f "$BK_KEY" "$BK_KEY.old-$(date +%Y%m%d-%H%M%S)"
  bk_key_new && ok "New key created." && bk_enc_show
}
bk_ssh_setup() {
  section "SSH server for backups"
  local h u p d
  info "Backups are copied with scp to another server you control (a storage box, a second VPS)."
  ask_line "Host or IP [$(bk_cfg ssh_host)]"; h=${REPLY_LINE// /}; [[ -n $h ]] || h=$(bk_cfg ssh_host)
  [[ -n $h ]] || { info "Cancelled."; return 1; }
  ask_line "User [$(bk_cfg ssh_user root)]"; u=${REPLY_LINE// /}; [[ -n $u ]] || u=$(bk_cfg ssh_user root)
  ask_line "Port [$(bk_cfg ssh_port 22)]"; p=${REPLY_LINE// /}; [[ -n $p ]] || p=$(bk_cfg ssh_port 22)
  [[ $p =~ ^[0-9]{1,5}$ ]] || { err "Invalid port."; return 1; }
  ask_line "Remote folder [$(bk_ssh_dir)]"; d=${REPLY_LINE// /}; [[ -n $d ]] || d=$(bk_ssh_dir)
  [[ $d == /* ]] || { err "Use an absolute remote path."; return 1; }
  cfg_set "$BK_CONF" ssh_host "$h"; cfg_set "$BK_CONF" ssh_user "$u"; cfg_set "$BK_CONF" ssh_port "$p"; cfg_set "$BK_CONF" ssh_dir "$d"
  if [[ ! -f $BK_SSH_KEY ]]; then
    command -v ssh-keygen >/dev/null 2>&1 || { err "ssh-keygen is missing (install openssh-client)."; return 1; }
    ssh-keygen -q -t ed25519 -N '' -C "server-setup-backup@$(tg_host)" -f "$BK_SSH_KEY" && ok "Created a dedicated key for backups."
  fi
  echo
  info "Add this public key to ${BOLD}$u@$h${RST} (file ~/.ssh/authorized_keys):"
  printf '\n    %s%s%s\n\n' "$BOLD" "$(cat "$BK_SSH_KEY.pub" 2>/dev/null)" "$RST"
  if confirm "Test the connection now?" 0; then
    if bk_ssh_test; then ok "Connected, the remote folder is writable."; cfg_set "$BK_CONF" dest_ssh 1; ok "SSH server is ON for every backup."
    else err "Could not connect or write. Check the key, the user and the folder, then test again."; cfg_set "$BK_CONF" dest_ssh 0; return 1; fi
  else
    info "Not tested. Turn it on after the test: run this item again."
  fi
}

# Telegram bot for backups and alerts
notify_setup() {
  section "Telegram"
  info "1) In Telegram open @BotFather, send /newbot and copy the token."
  info "2) Open YOUR new bot, press Start (or send any message). A bot cannot write to you before that."
  info "3) Leave the chat id empty here: the tool finds it by itself. (Group/channel: add the bot - a channel needs it as administrator - and post a message there.)"
  echo
  ask_secret "Bot token (like 123456:ABC...)"
  local tok=$REPLY_SECRET
  [[ -z $tok ]] && tok=$(cfg_get "$NOTIFY_CONF" tg_token)
  [[ -n $tok ]] || { info "Cancelled."; return 1; }
  [[ $tok =~ ^[0-9]+:[A-Za-z0-9_-]+$ ]] || { err "That does not look like a bot token."; return 1; }
  TG_TOKEN=$tok; TG_CHAT=x
  local me un
  me=$(tg_call getMe 2>&1) || true
  if tg_ok <<<"$me"; then
    un=$(sed -n 's/.*"username"[ ]*:[ ]*"\([^"]*\)".*/\1/p' <<<"$me" | head -n 1)
    ok "The bot token works${un:+ - this is the bot @$un}."
    [[ -n $un ]] && info "Write to exactly this bot: https://t.me/$un  (press Start). A different bot will not work."
  else err "Telegram rejected the token (or there is no internet)."; return 1; fi
  local cur chat; cur=$(cfg_get "$NOTIFY_CONF" tg_chat)
  ask_line "Chat id (empty = find it automatically)${cur:+ [$cur]}"
  chat=${REPLY_LINE// /}
  if [[ -z $chat && -n $cur ]]; then chat=$cur; fi
  if [[ -z $chat ]]; then
    chat=$(notify_detect_chat) || { info "Nothing saved."; return 1; }
  fi
  [[ $chat =~ ^(-?[0-9]+|@[A-Za-z0-9_]{5,})$ ]] || { err "The chat id is a number (groups and channels start with -) or @channelname."; return 1; }
  if [[ $chat == "${tok%%:*}" ]]; then
    err "That number is the BOT's own id (the part of the token before the colon), not your chat id."
    chat=$(notify_detect_chat) || return 1
  fi
  cfg_set "$NOTIFY_CONF" tg_token "$tok"; cfg_set "$NOTIFY_CONF" tg_chat "$chat"
  if tg_message "Test message from Server Setup Toolkit ✔"; then ok "A test message was sent. Check Telegram."
  else
    tg_explain
    if confirm "Try to find the right chat id automatically?" 0; then
      local nc; nc=$(notify_detect_chat) || return 1
      cfg_set "$NOTIFY_CONF" tg_chat "$nc"
      if tg_message "Test message from Server Setup Toolkit ✔"; then ok "A test message was sent. Check Telegram."; else tg_explain; return 1; fi
    else
      return 1
    fi
  fi
  if confirm "Also send every backup file to this chat? (files up to 50 MB)" 0; then cfg_set "$BK_CONF" dest_tg 1; ok "Backups will be sent to Telegram."; else cfg_set "$BK_CONF" dest_tg 0; fi
}
# Ask the person to write to the bot, then read the chat id from Telegram
notify_detect_chat() {   # prints the id on stdout (all messages go to stderr)
  local n pick i c
  for n in 1 2 3; do
    {
      info "Now open your bot in Telegram and press Start (or send it any message)."
      info "For a channel: the bot must be an administrator there; post a new message in the channel."
      ask_line "Press Enter when you have done it (q = cancel)"
    } >&2
    [[ ${REPLY_LINE,,} == q ]] && return 1
    if tg_detect_chats; then
      if (( ${#TG_CHATS[@]} == 1 )); then
        c=${TG_CHATS[0]}; ok "Found chat id: ${c%%|*}  (${c#*|})" >&2; printf '%s\n' "${c%%|*}"; return 0
      fi
      {
        info "Several chats wrote to the bot. Which one should get the messages?"
        for i in "${!TG_CHATS[@]}"; do c=${TG_CHATS[i]}; printf '    %s) %s   %s%s%s\n' "$((i+1))" "${c%%|*}" "$GRY" "${c#*|}" "$RST"; done
        ask_line "Number [1]"
      } >&2
      pick=${REPLY_LINE// /}; [[ $pick =~ ^[0-9]+$ ]] && (( pick >= 1 && pick <= ${#TG_CHATS[@]} )) || pick=1
      c=${TG_CHATS[pick-1]}; ok "Using chat id: ${c%%|*}  (${c#*|})" >&2; printf '%s\n' "${c%%|*}"; return 0
    fi
    { tg_diagnose; info "No message found yet. (Attempt $n of 3)"; } >&2
  done
  return 1
}

# ---------- command line ----------
register_cli --backup         cli_backup        "create a backup now (--quiet prints only on failure, --no-upload keeps it local)"
register_cli --list-backups   cli_list_backups  "list the backups in the backup folder"
register_cli --verify         cli_verify        "verify a backup: --verify [FILE|latest] [--deep]"
register_cli --restore        cli_restore       "restore: --restore FILE [--components db,panel,...] [--key-file F] --yes"
register_cli --prune-backups  cli_prune         "apply the retention rules now"

cli_backup() {
  local quiet=0 a out rc
  BK_NOUPLOAD=0
  for a in "$@"; do case $a in --quiet) quiet=1 ;; --no-upload) BK_NOUPLOAD=1 ;; *) echo "unknown option: $a" >&2; return 2 ;; esac; done
  if (( quiet )); then
    out=$(mktemp); bk_execute > "$out" 2>&1; rc=$?
    (( rc == 0 )) || cat "$out"
    rm -f "$out"
  else
    bk_execute; rc=$?
  fi
  return $rc
}
cli_list_backups() {
  local dir name; dir=$(bk_dir)
  printf '%-48s %-17s %-10s %s\n' FILE DATE SIZE ENC
  while IFS= read -r name; do
    [[ -n $name ]] || continue
    printf '%-48s %-17s %-10s %s\n' "$name" "$(bk_label "$dir/$name" | cut -d' ' -f1-2)" "$(bk_human "$(stat -c %s "$dir/$name")")" "$([[ $name == *.enc ]] && echo yes || echo no)"
  done < <(bk_list_dir "$dir")
}
bk_resolve() {   # FILE|latest|name -> path
  local a=${1:-latest} dir; dir=$(bk_dir)
  if [[ $a == latest ]]; then a=$(bk_list_dir "$dir" | grep -v -- '-pre-' | head -n 1); [[ -n $a ]] && a="$dir/$a"; fi
  [[ -f $a ]] || { [[ -f $dir/$a ]] && a="$dir/$a"; }
  [[ -f $a ]] && printf '%s' "$a"
}
cli_verify() {
  local f deep=0 a target=latest
  for a in "$@"; do case $a in --deep) deep=1 ;; *) target=$a ;; esac; done
  f=$(bk_resolve "$target") || true
  [[ -n $f ]] || { echo "no such backup: $target" >&2; return 1; }
  echo "Verifying $f"
  bk_verify "$f" "$deep"
}
cli_restore() {
  local f="" comps="" yes=0 a kf="" want
  while (( $# )); do
    case $1 in
      --yes) yes=1 ;;
      --components) shift; comps=${1//,/ } ;;
      --key-file) shift; kf=$1 ;;
      *) f=$1 ;;
    esac; shift
  done
  (( yes )) || { echo "A restore overwrites data. Add --yes to confirm." >&2; return 2; }
  f=$(bk_resolve "${f:-latest}") || true
  [[ -n $f ]] || { echo "backup not found" >&2; return 1; }
  [[ -n $kf ]] && BK_PASSFILE=$kf
  if [[ -z $comps ]]; then
    local mf; mf=$(mktemp); bk_manifest_of "$f" > "$mf"; comps=$(cfg_get "$mf" components); rm -f "$mf"
    comps=${comps//system/}
  fi
  for a in $comps; do in_list "$a" "${BK_ALL_COMPS[@]}" || { echo "unknown component: $a" >&2; return 2; }; done
  local ordered="" c
  for c in "${BK_ALL_COMPS[@]}"; do in_list "$c" $comps && ordered+="$c "; done
  bk_restore_execute "$f" "${ordered% }"
}
cli_prune() {
  steps_begin 1; run "Applying retention" bk_step_retention; local rc=$?; finish $rc; return $rc
}
#<<END:backup_ui>>

#<<MODULE:dist>>
# ============================================================
#  DISTRIBUTION  ·  install to the system, self-update on command,
#                   update check on command (nothing runs by itself)
#
#  Update source: a plain HTTPS URL that serves server-setup.sh, with a file
#  "<same URL>.sha256" next to it (output of `sha256sum server-setup.sh`).
#  The checksum protects against damaged/partial downloads. It does NOT protect
#  against a compromised web server (both files would come from it): host the
#  files somewhere you control, and treat the URL like you treat the script.
# ============================================================
SU_TMP=""
SU_KEEP=5                                        # script backups kept for rollback
su_url()     { cfg_get "$MAIN_CONF" update_url "${SERVER_SETUP_UPDATE_URL:-}"; }
su_bk_dir()  { echo "$SS_STATE/script-backups"; }
su_version_of() { sed -n 's/^VERSION="\([^"]*\)".*/\1/p' "$1" 2>/dev/null | head -n 1; }
# su_newer A B  -> 0 when A is a higher version than B
su_newer() { [[ $1 != "$2" && $(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -n 1) == "$1" ]]; }

# ---------- install to the system ----------
ss_install_self() {
  if [[ ! -f $SS_SELF || ! -r $SS_SELF ]]; then
    err "This script is not a regular file (it was probably started from a pipe). Save it to a file first, then run: bash server-setup.sh --install"
    return 1
  fi
  local dst="$SS_LIB/server-setup.sh"
  mkdir -p "$SS_LIB" "$(dirname "$SS_BIN")" || return 1
  if [[ $SS_SELF != "$dst" ]]; then
    install -m 0755 "$SS_SELF" "$dst.new" && mv -f "$dst.new" "$dst" || return 1
  fi
  chmod 0755 "$dst"
  ln -sfn "$dst" "$SS_BIN" || return 1
  return 0
}
cli_install() {
  ss_install_self || return 1
  ok "Installed: $SS_BIN  →  $SS_LIB/server-setup.sh  (version $VERSION)"
  ok "From now on just run:  server-setup"
  [[ -n $(su_url) ]] || info "Optional: set an update URL (More › Toolkit) to enable 'server-setup --self-update'."
}

cli_set_update_url() {
  local u=${1:-}
  if [[ ! $u =~ ^https://[A-Za-z0-9._~:/?#@!\&\'\(\)*+\;=%-]+$ ]]; then err "Usage: --set-update-url https://host/path/server-setup.sh"; return 1; fi
  mkdir -p "$SS_ETC" && cfg_set "$MAIN_CONF" update_url "$u" && ok "Update URL saved: $u"
}

# ---------- access token for a PRIVATE update source (e.g. a private GitHub repo) ----------
# Stored in a root-only file and handed to curl through stdin, so it never shows up in `ps` or in the log.
su_token_file() { echo "$SS_ETC/update.token"; }
su_curl() {   # same arguments as curl
  local tf tok; tf=$(su_token_file)
  if [[ -s $tf ]]; then
    tok=$(tr -d '[:space:]"\\' < "$tf")
    printf 'header = "Authorization: token %s"\n' "$tok" | curl -K - "$@"
  else
    curl "$@"
  fi
}
su_set_token() {   # [token]  (empty = ask; "none" = remove)
  local t=${1:-} tf; tf=$(su_token_file)
  if [[ -z $t ]]; then
    if [[ -t 0 ]]; then
      info "For a private repository use a read-only token (GitHub: fine-grained token, only this repo, Contents = Read-only)."
      ask_secret "Access token (type none to remove the saved one)"; t=$REPLY_SECRET
    else
      IFS= read -r t || true; t=${t//[[:space:]]/}
    fi
  fi
  [[ -n $t ]] || { info "Nothing changed."; return 0; }
  if [[ $t == none ]]; then rm -f -- "$tf"; ok "Token removed."; return 0; fi
  [[ $t =~ ^[A-Za-z0-9_.-]{20,255}$ ]] || { err "That does not look like an access token."; return 1; }
  mkdir -p "$SS_ETC" || return 1
  ( umask 077; printf '%s\n' "$t" > "$tf" ) || return 1
  chmod 600 "$tf"; ok "Token saved in $tf (readable by root only)."
}
cli_set_update_token() { su_set_token "${1:-}"; }

# ---------- update source (settings) ----------
su_set_url() {
  section "Update source"
  info "Current: ${BOLD}$(su_url || true)${RST}"
  [[ -n $(su_url) ]] || info "(none)"
  info "The URL must be https:// and serve server-setup.sh; a file <URL>.sha256 must sit next to it."
  ask_line "New update URL (empty = keep)"
  local u=${REPLY_LINE// /}
  [[ -n $u ]] || return 0
  if [[ ! $u =~ ^https://[A-Za-z0-9._~:/?#@!\&\'\(\)*+\;=%-]+$ ]]; then err "Not a valid https:// URL."; return 1; fi
  cfg_set "$MAIN_CONF" update_url "$u" && ok "Saved."
}
su_set_source() {   # menu entry: URL, then (optionally) a token for a private source
  su_set_url || return 1
  if [[ -s $(su_token_file) ]]; then info "An access token is saved ($(su_token_file))."; else info "No access token saved (fine for a public source)."; fi
  if confirm "Set or change the access token for a private source?"; then su_set_token; fi
}

# ---------- fetch + verify (steps run inside run(), so state goes through files in $SU_TMP) ----------
su_s_download() {
  local url; url=$(su_url)
  [[ -n $url ]] || { echo "no update URL configured"; return 1; }
  su_curl -fsSL --proto '=https,file' --proto-redir '=https' --max-time 180 -o "$SU_TMP/new.sh" "$url" || { echo "download failed: $url"; return 1; }
  su_curl -fsSL --proto '=https,file' --proto-redir '=https' --max-time 60  -o "$SU_TMP/new.sh.sha256" "$url.sha256" || { echo "checksum file not found: $url.sha256"; return 1; }
  [[ -s $SU_TMP/new.sh ]] || { echo "downloaded file is empty"; return 1; }
}
su_s_verify() {
  local want have
  want=$(awk '{print tolower($1); exit}' "$SU_TMP/new.sh.sha256")
  [[ $want =~ ^[0-9a-f]{64}$ ]] || { echo "checksum file is not a sha256 sum"; return 1; }
  have=$(sha256sum "$SU_TMP/new.sh" | awk '{print $1}')
  [[ $want == "$have" ]] || { echo "CHECKSUM MISMATCH (expected $want, got $have)"; return 1; }
}
su_s_syntax() {
  head -n 1 "$SU_TMP/new.sh" | grep -q '^#!.*bash' || { echo "not a bash script"; return 1; }
  bash -n "$SU_TMP/new.sh" || { echo "syntax check failed"; return 1; }
  [[ -n $(su_version_of "$SU_TMP/new.sh") ]] || { echo "no VERSION line found"; return 1; }
  grep -q 'register_builtin_tasks' "$SU_TMP/new.sh" || { echo "does not look like this tool"; return 1; }
}
su_s_backup() {
  local d; d=$(su_bk_dir); mkdir -p "$d" || return 1
  cp -p "$SS_SELF" "$d/server-setup-$VERSION-$(date +%Y%m%d-%H%M%S).sh" || return 1
  # keep only the newest $SU_KEEP
  ls -1t "$d"/server-setup-*.sh 2>/dev/null | tail -n +$(( SU_KEEP + 1 )) | while read -r f; do rm -f -- "$f"; done
  return 0
}
su_s_replace() {   # atomic: write next to the target, then rename over it
  local tgt=$SS_SELF
  install -m 0755 "$SU_TMP/new.sh" "$tgt.new.$$" || return 1
  mv -f "$tgt.new.$$" "$tgt" || { rm -f "$tgt.new.$$"; return 1; }
}
su_cleanup() { [[ -n $SU_TMP && -d $SU_TMP ]] && rm -rf "$SU_TMP"; SU_TMP=""; }

su_record() {   # latest-version cache (only written by an explicit check/update)
  ss_dirs 2>/dev/null || true
  cfg_set "$SS_STATE/update.state" latest "$1"
  cfg_set "$SS_STATE/update.state" checked "$(date +%s)"
}

# su_fetch_verify  -> downloads + verifies, leaves SU_TMP with new.sh; prints nothing on success
su_fetch_verify() {
  SU_TMP=$(mktemp -d /tmp/ss-update.XXXXXX) || return 1
  steps_begin 3
  run "Downloading the new version" su_s_download || { finish 1; return 1; }
  run "Verifying the checksum"      su_s_verify   || { finish 1; return 1; }
  run "Checking the script"         su_s_syntax   || { finish 1; return 1; }
  finish 0
}

# Update check ON COMMAND: tells you whether a newer version exists. Installs nothing.
task_check_update() {
  section "Check for a new version"
  if [[ -z $(su_url) ]]; then
    warn "No update URL is set. Use  More › Toolkit › Set update source  first."
    return 1
  fi
  su_fetch_verify || { su_cleanup; return 1; }
  local nv; nv=$(su_version_of "$SU_TMP/new.sh")
  su_cleanup
  su_record "$nv"
  echo
  if su_newer "$nv" "$VERSION"; then
    ok "New version available: ${BOLD}$nv${RST}  (installed: $VERSION)"
    info "Install it on command:  More › Toolkit › Install the new version   (or: server-setup --self-update)"
  else
    ok "You are up to date (installed $VERSION, published $nv)."
  fi
}
cli_check_update() { task_check_update; }

# Install the new version ON COMMAND (--force: also reinstall the same/older version)
su_update() {   # [force 0|1] [yes 0|1]
  local force=${1:-0} yes=${2:-0} nv
  section "Update the toolkit"
  if [[ -z $(su_url) ]]; then warn "No update URL is set. Use  More › Toolkit › Set update source  first."; return 1; fi
  if [[ ! -w $SS_SELF ]]; then err "Cannot write to $SS_SELF"; return 1; fi
  su_fetch_verify || { su_cleanup; return 1; }
  nv=$(su_version_of "$SU_TMP/new.sh")
  su_record "$nv"
  echo
  if ! su_newer "$nv" "$VERSION" && (( ! force )); then
    ok "Already up to date (installed $VERSION, published $nv)."
    su_cleanup; return 0
  fi
  info "Installed: ${BOLD}$VERSION${RST}   →   available: ${BOLD}$nv${RST}"
  if (( ! yes )); then
    if (( UI_HEADLESS )); then info "Nothing changed. Run again with --yes to install it."; su_cleanup; return 0; fi
    confirm "Install version $nv now?" || { su_cleanup; return 0; }
  fi
  echo
  steps_begin 2
  run "Saving the current version (rollback copy)" su_s_backup  || { finish 1; su_cleanup; return 1; }
  run "Replacing the script atomically"            su_s_replace || { finish 1; su_cleanup; return 1; }
  finish 0
  su_cleanup
  cfg_set "$SS_STATE/update.state" updated "$(date +%s)"
  ok "Updated to $nv. Rollback copy: $(su_bk_dir)"
  if (( ! UI_HEADLESS )); then
    info "Restarting the tool with the new version..."
    sleep 1
    declare -F ui_teardown >/dev/null && ui_teardown
    exec bash "$SS_SELF"
  fi
  return 0
}
task_self_update() { su_update 0 0; }
cli_self_update() {   # [--force] [--yes]
  local f=0 y=0 a
  for a in "$@"; do case $a in --force) f=1 ;; --yes|-y) y=1 ;; *) echo "Unknown option: $a" >&2; return 2 ;; esac; done
  su_update "$f" "$y"
}

# Roll back to one of the saved script versions
task_rollback_self() {
  section "Roll back the toolkit"
  local d; d=$(su_bk_dir)
  local -a files=() items=() descs=()
  mapfile -t files < <(ls -1t "$d"/server-setup-*.sh 2>/dev/null)
  if (( ${#files[@]} == 0 )); then warn "No saved versions yet (a copy is saved before every update)."; return 0; fi
  local f
  for f in "${files[@]}"; do items+=("$(basename "$f" .sh | sed 's/^server-setup-//')"); descs+=("$f"); done
  items+=("Cancel"); descs+=("Keep the current version")
  choose "Which version should come back?" items descs 0
  (( MENU_SEL >= ${#files[@]} )) && return 0
  local pick=${files[MENU_SEL]}
  bash -n "$pick" || { err "That copy fails the syntax check."; return 1; }
  confirm "Replace the current script ($VERSION) with ${items[MENU_SEL]}?" || return 0
  SU_TMP=$(mktemp -d /tmp/ss-update.XXXXXX) || return 1
  cp "$pick" "$SU_TMP/new.sh"
  steps_begin 2
  run "Saving the current version" su_s_backup  || { finish 1; su_cleanup; return 1; }
  run "Restoring the old version"  su_s_replace || { finish 1; su_cleanup; return 1; }
  finish 0; su_cleanup
  ok "Done. Start the tool again to use it."
}

task_install_self() {
  section "Install to the system"
  if ss_install_self; then
    ok "Command installed: ${BOLD}server-setup${RST}  ($SS_BIN)"
    info "Scheduled jobs (backup, monitoring) call this path, so it has to stay in place."
  else return 1; fi
}

su_badge() {
  local l; l=$(cfg_get "$SS_STATE/update.state" latest)
  if [[ -n $l ]] && su_newer "$l" "$VERSION"; then printf '%s● v%s available' "$YEL" "$l"
  else printf '%sv%s' "$GRY" "$VERSION"; fi
}
su_info() {
  section "Toolkit information"
  local c l
  c=$(cfg_get "$SS_STATE/update.state" checked); l=$(cfg_get "$SS_STATE/update.state" latest)
  printf '  %-18s %s\n' "Version"      "$VERSION"
  printf '  %-18s %s\n' "This file"    "$SS_SELF"
  printf '  %-18s %s\n' "System command" "$( [[ -L $SS_BIN ]] && echo "$SS_BIN → $(readlink -f "$SS_BIN")" || echo "not installed (More › Toolkit › Install to the system)")"
  printf '  %-18s %s\n' "Update source" "$(su_url | grep . || echo '(not set)')"
  printf '  %-18s %s\n' "Last check"   "$( [[ -n $c ]] && date -d "@$c" '+%F %H:%M' || echo never) ${l:+(published: $l)}"
  printf '  %-18s %s\n' "Settings"     "$SS_ETC"
  printf '  %-18s %s\n' "State / backups" "$SS_STATE"
  printf '  %-18s %s\n' "Log"          "$LOG"
  printf '  %-18s %s\n' "Rollback copies" "$(ls -1 "$(su_bk_dir)"/server-setup-*.sh 2>/dev/null | wc -l) in $(su_bk_dir)"
  return 0
}
toolkit_menu() {
  sub_menu "More › Toolkit" \
    "Check for a new version|Looks at the update source; installs nothing|task_check_update|su_badge" \
    "Install the new version|Downloads, verifies sha256 + syntax, keeps a rollback copy, restarts|task_self_update" \
    "Roll back to an earlier version|Brings back one of the saved script copies|task_rollback_self" \
    "Set update source|The https URL (+ token when the repository is private)|su_set_source" \
    "Install to the system|Puts the command 'server-setup' in your PATH (needed by timers)|task_install_self" \
    "Toolkit information|Version, paths, settings, last check|su_info"
}

register_cli --install      cli_install      "install the command 'server-setup' into the system"
register_cli --acme-mode cli_acme_mode "how domain certificates are validated: [auto|http|alpn]"
register_cli --check-update cli_check_update "look for a newer version (installs nothing)"
register_cli --self-update  cli_self_update  "install the newer version: [--force] [--yes]"
register_cli --set-update-url cli_set_update_url "save the update URL: --set-update-url https://host/server-setup.sh"
register_cli --set-update-token cli_set_update_token "save the access token for a private source (read from stdin, never as an argument)"
#<<END:dist>>

#<<MODULE:lifecycle>>
# ============================================================
#  MANAGE · lifecycle of the installed Remnawave stacks
#  Nothing here runs by itself: checking, updating, rolling back, stopping and
#  removing only happen when you choose them (menu) or type the command.
#  An update check only LOOKS (compares digests); it never pulls anything.
# ============================================================
LC_IDS=(panel nginx sub node)                  # start order (stop order is the reverse)
LC_STATE_FILE="$SS_STATE/lifecycle.state"
LC_HEALTH_TIMEOUT=${LC_HEALTH_TIMEOUT:-120}
LC_BACKUP=1; LC_AUTOROLLBACK=1

register_module_lifecycle() {
  register_task "Manage" lc_status  "Status overview"       "State, health and images of every component;Docker and disk summary;Same output from the command line: --status" task_lc_status lc_badge_status
  register_task "Manage" lc_update  "Updates"               "Look for new images without pulling anything;Update chosen components, with a backup first;Roll back to the previous images" lc_update_menu lc_badge_updates 0
  register_task "Manage" lc_ctl     "Start · stop · restart" "Panel, Nginx, subscription page, node;Safe order: panel first on start, last on stop" task_lc_control
  register_task "Manage" lc_logs    "Logs"                  "Scroll the last lines or follow live;Any container of the stack" task_lc_logs
  register_task "Manage" lc_res     "Resources & disk"      "CPU, memory and network per container;Docker disk usage and what can be cleaned" task_lc_resources
  register_task "Manage" lc_remove  "Uninstall a component" "Backup first, then stop and remove;Data volumes are kept unless you ask;Files go to a trash folder, not into the void" task_lc_uninstall
}

# ---------- the stacks ----------
lc_dir()   { case $1 in panel) echo "$RW_DIR" ;; nginx) echo "$NG_DIR" ;; sub) echo "$SP_DIR" ;; node) echo "$RN_DIR" ;; esac; }
lc_label() { case $1 in panel) echo "Panel" ;; nginx) echo "Nginx proxy" ;; sub) echo "Subscription page" ;; node) echo "Node" ;; esac; }
lc_main_cont() { case $1 in panel) echo remnawave ;; nginx) echo remnawave-nginx ;; sub) echo remnawave-subscription-page ;; node) echo remnanode ;; esac; }
lc_installed() { [[ -f $(lc_dir "$1")/docker-compose.yml ]]; }
lc_installed_ids() { local id; for id in "${LC_IDS[@]}"; do lc_installed "$id" && echo "$id"; done; return 0; }
lc_valid_id() { in_list "$1" "${LC_IDS[@]}"; }
lc_need_docker() {
  command -v docker >/dev/null 2>&1 && docker compose version >/dev/null 2>&1 || { err "Docker with the compose plugin is not installed."; return 1; }
  docker info >/dev/null 2>&1 || { err "The Docker service is not running."; return 1; }
}
lc_ps() {   # id -> "name|state|health|image" per container
  ( cd "$(lc_dir "$1")" 2>/dev/null && docker compose ps -a --format '{{.Name}}|{{.State}}|{{.Health}}|{{.Image}}' 2>/dev/null ) | grep '|' || true
}
lc_state() {   # id -> missing | stopped | degraded | running
  local id=$1 line n=0 up=0 bad=0 st h
  lc_installed "$id" || { echo missing; return; }
  while IFS='|' read -r _ st h _; do
    [[ -n $st ]] || continue
    n=$(( n + 1 ))
    if [[ $st == running ]]; then up=$(( up + 1 )); [[ -n $h && $h != healthy ]] && bad=$(( bad + 1 )); fi
  done < <(lc_ps "$id")
  if   (( n == 0 || up == 0 )); then echo stopped
  elif (( up < n || bad > 0 )); then echo degraded
  else echo running; fi
}
lc_chip() {   # state -> coloured word
  case $1 in
    running)  printf '%s● running%s'  "$GRN" "$RST" ;;
    degraded) printf '%s● degraded%s' "$YEL" "$RST" ;;
    stopped)  printf '%s○ stopped%s'  "$RED" "$RST" ;;
    *)        printf '%s○ not installed%s' "$GRY" "$RST" ;;
  esac
}

# ---------- status ----------
lc_badge_status() {   # cheap: uses the container list the banner already collected
  local id inst=0 run=0
  for id in "${LC_IDS[@]}"; do
    lc_installed "$id" || continue
    inst=$(( inst + 1 )); ui_has_cont "$(lc_main_cont "$id")" && run=$(( run + 1 ))
  done
  if   (( inst == 0 )); then printf '%s○ nothing installed' "$GRY"
  elif (( run == inst )); then printf '%s● %d/%d running' "$GRN" "$run" "$inst"
  else printf '%s● %d/%d running' "$YEL" "$run" "$inst"; fi
}
task_lc_status() {
  section "Status overview"
  lc_need_docker || return 1
  local id st line name cs h img n=0
  for id in "${LC_IDS[@]}"; do
    lc_installed "$id" || continue
    n=$(( n + 1 ))
    st=$(lc_state "$id")
    printf '\n  %s%s%s   %s\n' "$BOLD" "$(lc_label "$id")" "$RST" "$(lc_chip "$st")"
    printf '  %s%s%s\n' "$GRY" "$(lc_dir "$id")" "$RST"
    while IFS='|' read -r name cs h img; do
      [[ -n $name ]] || continue
      printf '    %-30s %-10s %-9s %s%s%s\n' "$name" "$cs" "${h:--}" "$GRY" "$img" "$RST"
    done < <(lc_ps "$id")
  done
  (( n > 0 )) || { warn "No Remnawave component is installed on this server."; return 0; }
  echo
  info "Docker: $(docker --version 2>/dev/null | sed 's/Docker version //; s/,.*//')   ·   compose: $(docker compose version --short 2>/dev/null)"
  [[ -f /var/run/reboot-required ]] && warn "A reboot is pending."
  local u; u=$(cfg_get "$LC_STATE_FILE" updates)
  [[ -n $u ]] && info "Last update check found newer images for: ${BOLD}${u//,/ }${RST}"
  return 0
}
cli_status() { task_lc_status; }

# ---------- looking for updates (never pulls) ----------
lc_images() { ( cd "$(lc_dir "$1")" && docker compose config --images 2>/dev/null ) | sort -u | grep . || true; }
lc_remote_digest() {   # image -> sha256:... of the manifest on the registry
  docker buildx imagetools inspect "$1" 2>/dev/null | sed -n 's/^Digest:[[:space:]]*\(sha256:[0-9a-f]*\).*/\1/p' | head -n 1
}
lc_local_digests() { docker image inspect --format '{{join .RepoDigests " "}}' "$1" 2>/dev/null; }
# lc_image_status IMAGE -> current | update | notpulled | unknown
lc_image_status() {
  local img=$1 rd ld
  if ! docker image inspect "$img" >/dev/null 2>&1; then echo notpulled; return; fi
  rd=$(lc_remote_digest "$img"); [[ -n $rd ]] || { echo unknown; return; }
  ld=$(lc_local_digests "$img"); [[ -n $ld ]] || { echo unknown; return; }
  if [[ $ld == *"$rd"* ]]; then echo current; else echo update; fi
}
lc_check_updates() {   # prints a table, sets LC_UPDATABLE (space separated ids)
  LC_UPDATABLE=""
  local id img s found any=0 unknown=0
  for id in $(lc_installed_ids); do
    found=0
    printf '\n  %s%s%s\n' "$BOLD" "$(lc_label "$id")" "$RST"
    while IFS= read -r img; do
      [[ -n $img ]] || continue
      any=1
      s=$(lc_image_status "$img")
      case $s in
        current)   printf '    %s✔%s %-52s %sup to date%s\n'        "$GRN" "$RST" "$img" "$GRY" "$RST" ;;
        update)    printf '    %s●%s %-52s %snew image available%s\n' "$YEL" "$RST" "$img" "$YEL" "$RST"; found=1 ;;
        notpulled) printf '    %s○%s %-52s %snot pulled yet%s\n'     "$YEL" "$RST" "$img" "$YEL" "$RST"; found=1 ;;
        *)         printf '    %s?%s %-52s %scannot compare (registry unreachable?)%s\n' "$GRY" "$RST" "$img" "$GRY" "$RST"; unknown=1 ;;
      esac
    done < <(lc_images "$id")
    (( found )) && LC_UPDATABLE+="$id "
  done
  LC_UPDATABLE=${LC_UPDATABLE% }
  ss_dirs 2>/dev/null || true
  cfg_set "$LC_STATE_FILE" updates "${LC_UPDATABLE// /,}"
  cfg_set "$LC_STATE_FILE" checked "$(date +%s)"
  (( any )) || { echo; warn "No component with images found."; return 1; }
  echo
  if [[ -n $LC_UPDATABLE ]]; then ok "Newer images exist for: ${BOLD}${LC_UPDATABLE}${RST}"; info "Nothing was changed. Install them with  Manage › Updates › Update components."
  else ok "Everything is up to date."; fi
  (( unknown )) && warn "Some images could not be compared (needs docker buildx and registry access)."
  return 0
}
task_lc_check() { section "Check for image updates (no changes are made)"; lc_need_docker || return 1; lc_check_updates; }
cli_check_updates() { lc_need_docker || return 1; lc_check_updates; }
lc_badge_updates() {
  local u c; u=$(cfg_get "$LC_STATE_FILE" updates); c=$(cfg_get "$LC_STATE_FILE" checked)
  if [[ -z $c ]]; then printf '%s○ not checked' "$GRY"
  elif [[ -n $u ]]; then printf '%s● new: %s' "$YEL" "${u//,/ }"
  else printf '%s● up to date' "$GRN"; fi
}

# ---------- updating ----------
lc_rb_dir() { echo "$SS_STATE/rollback"; }
lc_step_record() {   # id: keep the current images under a private tag so they survive a pull and a prune
  local id=$1 d rb img iid tag tmp; d=$(lc_dir "$id"); rb=$(lc_rb_dir); mkdir -p "$rb" || return 1
  tmp=$(mktemp "$rb/.rec.XXXXXX") || return 1
  while IFS= read -r img; do
    [[ -n $img ]] || continue
    iid=$(docker image inspect --format '{{.Id}}' "$img" 2>/dev/null) || continue
    tag="ss-rollback/${id}-$(printf '%s' "$img" | cksum | cut -d' ' -f1):previous"
    docker tag "$iid" "$tag" || { rm -f "$tmp"; return 1; }
    printf '%s\t%s\t%s\n' "$img" "$tag" "$iid" >> "$tmp"
  done < <(lc_images "$id")
  mv -f "$tmp" "$rb/$id.tsv"; date +%s > "$rb/$id.time"
}
lc_step_pull() {   # id
  ( set -o pipefail; cd "$(lc_dir "$1")" && docker compose --progress plain pull 2>&1 | pull_progress )
}
lc_step_up() { ( cd "$(lc_dir "$1")" && docker compose up -d --remove-orphans ); }
lc_step_health() {   # id: wait until every container runs (and is healthy where a health check exists)
  local id=$1 t0=$SECONDS st h n ok
  while (( SECONDS - t0 < LC_HEALTH_TIMEOUT )); do
    n=0; ok=1
    while IFS='|' read -r _ st h _; do
      [[ -n $st ]] || continue
      n=$(( n + 1 ))
      [[ $st == running && ( -z $h || $h == healthy ) ]] || ok=0
    done < <(lc_ps "$id")
    (( n > 0 && ok )) && return 0
    sleep "${LC_POLL:-2}"
  done
  echo "containers of '$id' are not healthy after ${LC_HEALTH_TIMEOUT}s:"; lc_ps "$id"
  return 1
}
lc_has_rollback() { [[ -s $(lc_rb_dir)/$1.tsv ]]; }
lc_step_rollback() {   # id: put the recorded images back under their original names and restart
  local id=$1 img tag iid f; f=$(lc_rb_dir)/$id.tsv
  [[ -s $f ]] || { echo "no rollback record for $id"; return 1; }
  while IFS=$'\t' read -r img tag iid; do
    [[ -n $img ]] || continue
    docker tag "$iid" "$img" 2>/dev/null || docker tag "$tag" "$img" || { echo "image $tag is gone (pruned?)"; return 1; }
  done < "$f"
  ( cd "$(lc_dir "$id")" && docker compose up -d --remove-orphans )
}

# lc_update_stacks ID...  -> 0 when all succeeded. Uses LC_BACKUP / LC_AUTOROLLBACK.
lc_update_stacks() {
  local id rc=0 failed="" bad untouched=0
  lc_need_docker || return 1
  if (( LC_BACKUP )); then
    if [[ -n $(bk_selected_comps 2>/dev/null) ]]; then
      info "Safety backup first (kept as a pre-update snapshot)..."
      BK_NOUPLOAD=1 bk_execute pre-update || { BK_NOUPLOAD=0; BK_TAG=""; err "The backup failed, nothing was updated. Fix that first, or update without a backup."; return 1; }
      BK_NOUPLOAD=0; BK_TAG=""
      echo
    else
      warn "Nothing to back up on this server, continuing without a backup."
    fi
  fi
  steps_begin $(( $# * 4 ))
  for id in "$@"; do
    bad=0
    run "$(lc_label "$id"): remembering the current images" lc_step_record "$id" || { failed+="$id "; rc=1; untouched=1; break; }
    run "$(lc_label "$id"): downloading new images"         lc_step_pull   "$id" || { failed+="$id "; rc=1; untouched=1; break; }
    run "$(lc_label "$id"): restarting"                     lc_step_up     "$id" || bad=1
    (( bad )) || { run "$(lc_label "$id"): waiting until it is healthy" lc_step_health "$id" || bad=1; }
    (( bad )) && { failed+="$id "; rc=1; break; }
  done
  finish $rc
  if (( rc )); then
    local f=${failed%% *}
    err "Update of '${f}' did not succeed."
    if (( untouched )); then
      info "It stopped before any container was touched: everything still runs the old version."
      return 1
    fi
    if lc_has_rollback "$f"; then
      if (( LC_AUTOROLLBACK )); then
        info "Going back to the previous images..."
        steps_begin 2
        run "$(lc_label "$f"): restoring the previous images" lc_step_rollback "$f" || true
        run "$(lc_label "$f"): waiting until it is healthy"   lc_step_health  "$f" || true
        finish $?
      else
        info "Roll back with:  server-setup --rollback $f --yes"
      fi
    fi
    return 1
  fi
  cfg_set "$LC_STATE_FILE" updates ""
  cfg_set "$LC_STATE_FILE" last_update "$(date +%s)"
  ok "Updated: $*"
  info "The previous images are kept for a rollback (Manage › Updates › Roll back). Old data is untouched."
  return 0
}

lc_pick_many() {   # prompt preselected-ids -> LC_PICKED (array of ids); 1 = nothing
  local prompt=$1 pre=${2:-} id n ch=()
  local -a ids=() items=() descs=()
  for id in $(lc_installed_ids); do
    ids+=("$id"); items+=("$(lc_label "$id")"); descs+=("$(lc_dir "$id")")
    if [[ -z $pre || " $pre " == *" $id "* ]]; then ch+=(1); else ch+=(0); fi
  done
  (( ${#ids[@]} )) || { warn "Nothing is installed yet."; return 1; }
  multi_choose "$prompt" items descs ch
  LC_PICKED=()
  for n in "${!ids[@]}"; do (( ch[n] )) && LC_PICKED+=("${ids[n]}"); done
  (( ${#LC_PICKED[@]} ))
}
lc_pick_one() {   # prompt [only-with-rollback] -> LC_PICK ; 1 = cancelled
  local prompt=$1 need_rb=${2:-0} id
  local -a ids=() items=() descs=()
  for id in $(lc_installed_ids); do
    (( need_rb )) && ! lc_has_rollback "$id" && continue
    ids+=("$id"); items+=("$(lc_label "$id")"); descs+=("$(lc_dir "$id")")
  done
  if (( ${#ids[@]} == 0 )); then warn "Nothing to choose from."; return 1; fi
  items+=("Back"); descs+=("Return")
  choose "$prompt" items descs 0
  (( MENU_SEL >= ${#ids[@]} )) && return 1
  LC_PICK=${ids[MENU_SEL]}
}

task_lc_update() {
  section "Update components"
  lc_need_docker || return 1
  info "Checking what is new (nothing is pulled yet)..."
  lc_check_updates >/dev/null 2>&1 || true
  local pre; pre=$(cfg_get "$LC_STATE_FILE" updates); pre=${pre//,/ }
  echo
  lc_pick_many "Which components should be updated?" "$pre" || { info "Nothing selected."; return 1; }
  local sel=("${LC_PICKED[@]}")
  if in_list panel "${sel[@]}"; then warn "The panel update may migrate the database. That is exactly why a backup comes first."; fi
  LC_BACKUP=0; [[ -n $(bk_selected_comps 2>/dev/null) ]] && confirm "Take a safety backup first? (recommended)" 0 && LC_BACKUP=1
  LC_AUTOROLLBACK=1
  confirm "Update: ${sel[*]}  — containers restart (short downtime). Continue?" || { info "Cancelled."; return 1; }
  echo
  lc_update_stacks "${sel[@]}"
}
task_lc_rollback() {
  section "Roll back to the previous images"
  lc_need_docker || return 1
  lc_pick_one "Which component should go back?" 1 || { info "No component with a saved previous version."; return 1; }
  local id=$LC_PICK t; t=$(cat "$(lc_rb_dir)/$id.time" 2>/dev/null)
  info "Images from before the last update ($(date -d "@${t:-0}" '+%F %H:%M' 2>/dev/null)):"
  cut -f1 "$(lc_rb_dir)/$id.tsv" | sed 's/^/    /'
  warn "This restores the old IMAGES only. If the update changed the database, restore a backup too (Backup › Restore)."
  confirm "Roll back $(lc_label "$id") now?" || { info "Cancelled."; return 1; }
  steps_begin 2
  run "$(lc_label "$id"): restoring the previous images" lc_step_rollback "$id" || { finish 1; return 1; }
  run "$(lc_label "$id"): waiting until it is healthy"   lc_step_health  "$id" || { finish 1; return 1; }
  finish 0
}
lc_update_menu() {
  sub_menu "Manage › Updates" \
    "Check for updates|Compares image digests with the registry. Pulls nothing|task_lc_check|lc_badge_updates" \
    "Update components|Pick what to update; backup first; automatic rollback if it fails|task_lc_update" \
    "Roll back|Go back to the images from before the last update|task_lc_rollback"
}
# command line:  --update [panel nginx sub node] [--no-backup] [--no-rollback] --yes
cli_update() {
  local yes=0; local -a want=()
  LC_BACKUP=1; LC_AUTOROLLBACK=1
  while (( $# )); do
    case $1 in
      --yes) yes=1 ;; --no-backup) LC_BACKUP=0 ;; --no-rollback) LC_AUTOROLLBACK=0 ;;
      -*) echo "unknown option: $1" >&2; return 2 ;;
      *) lc_valid_id "$1" || { echo "unknown component: $1 (use: ${LC_IDS[*]})" >&2; return 2; }; want+=("$1") ;;
    esac; shift
  done
  (( yes )) || { echo "An update restarts containers. Add --yes to run it." >&2; return 2; }
  if (( ${#want[@]} == 0 )); then mapfile -t want < <(lc_installed_ids); fi
  (( ${#want[@]} )) || { echo "nothing is installed"; return 1; }
  local id ord=()
  for id in "${LC_IDS[@]}"; do in_list "$id" "${want[@]}" && lc_installed "$id" && ord+=("$id"); done
  lc_update_stacks "${ord[@]}"
}
cli_rollback() {
  local id="" yes=0 a
  for a in "$@"; do case $a in --yes) yes=1 ;; -*) echo "unknown option: $a" >&2; return 2 ;; *) id=$a ;; esac; done
  lc_valid_id "$id" || { echo "usage: --rollback <${LC_IDS[*]// /|}> --yes" >&2; return 2; }
  (( yes )) || { echo "Add --yes to confirm." >&2; return 2; }
  lc_need_docker || return 1
  steps_begin 2
  run "$(lc_label "$id"): restoring the previous images" lc_step_rollback "$id" || { finish 1; return 1; }
  run "$(lc_label "$id"): waiting until it is healthy"   lc_step_health  "$id" || { finish 1; return 1; }
  finish 0
}

# ---------- start / stop / restart ----------
lc_step_ctl() {   # action id
  local act=$1 id=$2
  ( cd "$(lc_dir "$id")" && case $act in
      start)   docker compose up -d ;;
      stop)    docker compose stop ;;
      restart) docker compose restart ;;
    esac )
}
lc_ctl_run() {   # action id...   (start: panel first; stop: panel last)
  local act=$1; shift
  local -a ord=() ids=("$@"); local id i
  for id in "${LC_IDS[@]}"; do in_list "$id" "${ids[@]}" && ord+=("$id"); done
  if [[ $act == stop ]]; then
    local -a rev=(); for (( i = ${#ord[@]} - 1; i >= 0; i-- )); do rev+=("${ord[i]}"); done; ord=("${rev[@]}")
  fi
  steps_begin "${#ord[@]}"
  local rc=0
  for id in "${ord[@]}"; do run "$(lc_label "$id"): $act" lc_step_ctl "$act" "$id" || { rc=1; break; }; done
  finish $rc
  return $rc
}
task_lc_control() {
  section "Start · stop · restart"
  lc_need_docker || return 1
  local -a items=("Restart" "Stop" "Start" "Back") descs=("Restart the chosen components" "Stop them (data stays)" "Start them again" "Return")
  choose "What do you want to do?" items descs 0
  (( MENU_SEL == 3 )) && return 0
  local act; case $MENU_SEL in 0) act=restart ;; 1) act=stop ;; 2) act=start ;; esac
  echo
  lc_pick_many "Which components?" "" || { info "Nothing selected."; return 1; }
  [[ $act == stop ]] && in_list panel "${LC_PICKED[@]}" && warn "Stopping the panel also takes the web interface and the API offline."
  confirm "${act^} ${LC_PICKED[*]}?" || { info "Cancelled."; return 1; }
  echo
  lc_ctl_run "$act" "${LC_PICKED[@]}"
}
cli_ctl() {   # used by --start / --stop / --restart
  local act=$1; shift
  local -a want=(); local a
  for a in "$@"; do lc_valid_id "$a" || { echo "unknown component: $a (use: ${LC_IDS[*]})" >&2; return 2; }; want+=("$a"); done
  if (( ${#want[@]} == 0 )); then mapfile -t want < <(lc_installed_ids); fi
  local -a ok_=(); for a in "${want[@]}"; do lc_installed "$a" && ok_+=("$a"); done
  (( ${#ok_[@]} )) || { echo "nothing is installed"; return 1; }
  lc_need_docker || return 1
  lc_ctl_run "$act" "${ok_[@]}"
}
cli_start()   { cli_ctl start "$@"; }
cli_stop()    { cli_ctl stop "$@"; }
cli_restart() { cli_ctl restart "$@"; }

# ---------- logs ----------
task_lc_logs() {
  section "Logs"
  lc_need_docker || return 1
  local id name cs h img
  local -a names=() items=() descs=()
  for id in $(lc_installed_ids); do
    while IFS='|' read -r name cs h img; do
      [[ -n $name ]] || continue
      names+=("$name"); items+=("$name"); descs+=("$(lc_label "$id") · $cs")
    done < <(lc_ps "$id")
  done
  (( ${#names[@]} )) || { warn "No containers found."; return 1; }
  items+=("Back"); descs+=("Return")
  choose "Which container?" items descs 0
  (( MENU_SEL >= ${#names[@]} )) && return 0
  local c=${names[MENU_SEL]}
  local -a a=("Last 300 lines (scrollable)" "Follow live (Ctrl+C to stop)" "Back") b=("Open the recent output in a viewer" "New lines appear as they are written" "Return")
  choose "How?" a b 0
  case $MENU_SEL in
    0) local tmp; tmp=$(mktemp); docker logs --tail 300 "$c" > "$tmp" 2>&1; ui_view_file "Logs · $c" "$tmp"; rm -f "$tmp"; return 99 ;;
    1) ui_follow "Logs · $c" docker logs --tail 50 -f "$c"; return 99 ;;
  esac
  return 99
}

# ---------- resources ----------
task_lc_resources() {
  section "Resources & disk"
  lc_need_docker || return 1
  printf '  %s%-30s %8s %20s %20s%s\n' "$GRY" "CONTAINER" "CPU" "MEMORY" "NETWORK I/O" "$RST"
  docker stats --no-stream --format '{{.Name}}|{{.CPUPerc}}|{{.MemUsage}}|{{.NetIO}}' 2>/dev/null | while IFS='|' read -r n c m io; do
    printf '  %-30s %8s %20s %20s\n' "$n" "$c" "$m" "$io"
  done
  echo
  info "Docker disk usage:"
  docker system df 2>/dev/null | sed 's/^/    /'
  echo
  info "Free on /: $(df -h / | awk 'NR==2 {print $4 " of " $2 " (" $5 " used)"}')"
  info "Clean unused data (stopped containers, dangling images) from  System › System tools › Docker housekeeping."
}

# ---------- uninstall ----------
lc_trash() { echo "$SS_STATE/removed"; }
lc_step_down() {   # id volumes(0|1)
  ( cd "$(lc_dir "$1")" && if [[ $2 == 1 ]]; then docker compose down -v --remove-orphans; else docker compose down --remove-orphans; fi )
}
lc_step_trash() {   # id: move the folder to the trash area (never rm -rf)
  local d t; d=$(lc_dir "$1"); t="$(lc_trash)/$1-$(date +%Y%m%d-%H%M%S)"
  mkdir -p "$(lc_trash)" && chmod 700 "$(lc_trash)" && mv -- "$d" "$t" && echo "$t" > "$SS_STATE/.last_trash"
}
task_lc_uninstall() {
  section "Uninstall a component"
  lc_need_docker || return 1
  lc_pick_one "Which component do you want to remove?" || return 1
  local id=$LC_PICK vols=0 bk=0 ans
  if [[ $id == panel ]]; then
    if lc_installed nginx || lc_installed sub; then
      case "$(lc_dir nginx)$(lc_dir sub)" in *"$RW_DIR"/*) err "Nginx and/or the subscription page live inside the panel folder. Remove them first, then the panel."; return 1 ;; esac
    fi
  fi
  echo
  info "This will stop and remove the containers of ${BOLD}$(lc_label "$id")${RST} and move ${BOLD}$(lc_dir "$id")${RST} to $(lc_trash)."
  info "Nothing is deleted for good: you can move the folder back, or delete it yourself later."
  if [[ $id == panel ]]; then
    echo
    warn "The panel stack holds your ${BOLD}database${RST} in Docker volumes."
    if confirm "Also DELETE the data volumes (database)? Cannot be undone." 1; then vols=1; fi
  fi
  if [[ -n $(bk_selected_comps 2>/dev/null) ]]; then
    confirm "Take a backup first? (recommended)" 0 && bk=1
  fi
  echo
  ask_line "Type ${BOLD}${id}${RST} to confirm (anything else cancels)"
  ans=${REPLY_LINE// /}
  [[ $ans == "$id" ]] || { info "Cancelled."; return 1; }
  if (( vols )); then
    ask_line "Last warning: type ${BOLD}DELETE DATA${RST} to delete the database volumes"
    [[ ${REPLY_LINE//[[:space:]]/} == DELETEDATA ]] || { info "Cancelled."; return 1; }
  fi
  lc_remove_stack "$id" "$vols" "$bk"
}
lc_remove_stack() {   # id volumes backup
  local id=$1 vols=$2 bk=$3
  if (( bk )); then
    BK_NOUPLOAD=1 bk_execute pre-uninstall || { BK_NOUPLOAD=0; BK_TAG=""; err "The backup failed, nothing was removed."; return 1; }
    BK_NOUPLOAD=0; BK_TAG=""; echo
  fi
  steps_begin 2
  run "$(lc_label "$id"): stopping and removing containers" lc_step_down "$id" "$vols" || { finish 1; return 1; }
  run "$(lc_label "$id"): moving the folder to the trash"   lc_step_trash "$id"        || { finish 1; return 1; }
  finish 0
  ok "Removed. Folder moved to: $(cat "$SS_STATE/.last_trash" 2>/dev/null)"
  (( vols )) || info "Data volumes were kept. Installing the component again reuses them."
  [[ $id == node ]] && info "The UFW rule for the node port (if any) is still there: Security › Firewall."
  return 0
}
cli_uninstall() {   # --uninstall <id> [--volumes] [--no-backup] --yes
  local id="" vols=0 bk=1 yes=0
  while (( $# )); do case $1 in --yes) yes=1 ;; --volumes) vols=1 ;; --no-backup) bk=0 ;; -*) echo "unknown option: $1" >&2; return 2 ;; *) id=$1 ;; esac; shift; done
  lc_valid_id "$id" || { echo "usage: --uninstall <${LC_IDS[*]// /|}> [--volumes] [--no-backup] --yes" >&2; return 2; }
  (( yes )) || { echo "This removes containers and moves the folder to the trash. Add --yes to confirm." >&2; return 2; }
  lc_installed "$id" || { echo "$id is not installed"; return 1; }
  lc_need_docker || return 1
  [[ -n $(bk_selected_comps 2>/dev/null) ]] || bk=0
  lc_remove_stack "$id" "$vols" "$bk"
}

register_cli --status        cli_status        "state and health of every installed component"
register_cli --check-updates cli_check_updates "look for newer images (pulls nothing)"
register_cli --update        cli_update        "update components: [panel nginx sub node] [--no-backup] [--no-rollback] --yes"
register_cli --rollback      cli_rollback      "previous images again: <component> --yes"
register_cli --start         cli_start         "start components (default: all installed)"
register_cli --stop          cli_stop          "stop components (default: all installed)"
register_cli --restart       cli_restart       "restart components (default: all installed)"
register_cli --uninstall     cli_uninstall     "remove a component: <component> [--volumes] [--no-backup] --yes"
#<<END:lifecycle>>

#<<MODULE:systools>>
# ============================================================
#  SYSTEM TOOLS · sudo user, timezone & NTP, swap, network tuning (BBR),
#                 OS security updates, Docker log limits + prune timer, journald limits
#  Every item is idempotent, asks before changing anything, shows its state as a badge
#  and can be undone. Files live under $SS_ROOT (empty on a real server; tests use a sandbox).
# ============================================================
SS_ROOT="${SERVER_SETUP_ROOT:-}"
SX_SYSCTL="$SS_ROOT/etc/sysctl.d/99-server-setup.conf"
SX_SWAPPINESS="$SS_ROOT/etc/sysctl.d/98-server-setup-swap.conf"
SX_JOURNALD="$SS_ROOT/etc/systemd/journald.conf.d/server-setup.conf"
SX_DAEMON="$SS_ROOT/etc/docker/daemon.json"
SX_AUTOUP="$SS_ROOT/etc/apt/apt.conf.d/20auto-upgrades"
SX_AUTOUP2="$SS_ROOT/etc/apt/apt.conf.d/52-server-setup-unattended"
SX_FSTAB="$SS_ROOT/etc/fstab"
SX_SWAPFILE="$SS_ROOT/swapfile"
SX_SUDOERS="$SS_ROOT/etc/sudoers.d"
SX_PRUNE_UNIT="server-setup-docker-prune"
SX_PW=""; SX_KEYS=""; SX_USER=""; SX_NOPASS=0

register_module_systools() {
  register_task "System" sx_menu "System tools" "Sudo user, timezone and NTP, swap;BBR and network tuning, OS security updates;Docker log limits, scheduled prune, journald limits" sx_menu sx_badge 0
}
sx_menu() {
  sub_menu "System › System tools" \
    "Administrator (sudo) user|Create a non-root user with sudo and your SSH key|task_sudo_user" \
    "Timezone & time sync (NTP)|Correct clock: logs, certificates and 2FA depend on it|task_timezone|sx_badge_tz" \
    "Swap file|Create, resize or remove a swap file; sets swappiness|task_swap|sx_badge_swap" \
    "Network tuning (BBR)|BBR congestion control, fq, larger queues, safe sysctl set|task_bbr|sx_badge_bbr" \
    "OS security updates|Unattended security patches for Ubuntu/Debian. Off unless you turn it on|task_autoupdates|sx_badge_autoup" \
    "Docker log limits|Rotate container logs so they never fill the disk|task_docker_logs|sx_badge_dlogs" \
    "Docker housekeeping|Weekly cleanup of dangling images and old build cache|task_docker_prune|sx_badge_prune" \
    "Journal size limit|Cap the systemd journal (default 500M, 1 month)|task_journald|sx_badge_journal" \
    "Show all settings|One screen with the state of everything above|task_sx_status"
}

# ---------- small helpers ----------
sx_size_mb() {   # 512M | 2G | 2048 -> MB (digits only on failure = empty)
  local v=${1^^}
  [[ $v =~ ^([0-9]+)([MG]?)$ ]] || return 1
  case ${BASH_REMATCH[2]} in G) echo $(( 10#${BASH_REMATCH[1]} * 1024 )) ;; *) echo $(( 10#${BASH_REMATCH[1]} )) ;; esac
}
sx_mem_mb()  { awk '/^MemTotal/ {print int($2/1024)}' "${SERVER_SETUP_MEMINFO:-/proc/meminfo}" 2>/dev/null; }
sx_swap_mb() { awk '/^SwapTotal/ {print int($2/1024)}' "${SERVER_SETUP_MEMINFO:-/proc/meminfo}" 2>/dev/null; }
sx_free_mb() { df -Pm "$(dirname "$1")" 2>/dev/null | awk 'NR==2 {print $4}'; }
sx_timer_on() { systemctl is-enabled "$1.timer" >/dev/null 2>&1; }

# =============== sudo user ===============
sx_user_ok() { [[ $1 =~ ^[a-z_][a-z0-9_-]{0,30}$ ]]; }
sx_key_ok()  { [[ $1 =~ ^(ssh-(rsa|ed25519)|ecdsa-sha2-nistp[0-9]+|sk-ssh-ed25519@openssh\.com)[[:space:]]+[A-Za-z0-9+/=]+([[:space:]].*)?$ ]]; }
sx_sudo_group() { if getent group sudo >/dev/null 2>&1; then echo sudo; else echo wheel; fi; }
sx_step_useradd() {
  if id "$SX_USER" >/dev/null 2>&1; then usermod -aG "$(sx_sudo_group)" "$SX_USER"
  else useradd -m -s /bin/bash -G "$(sx_sudo_group)" "$SX_USER"; fi
}
sx_step_password() {
  if [[ -n $SX_PW ]]; then printf '%s:%s\n' "$SX_USER" "$SX_PW" | chpasswd
  else passwd -l "$SX_USER" >/dev/null 2>&1 || true; fi
}
sx_step_keys() {
  local home; home=$(getent passwd "$SX_USER" | cut -d: -f6); [[ -n $home && -d $home ]] || { echo "no home directory"; return 1; }
  install -d -m 700 "$home/.ssh" && chown "$SX_USER:$SX_USER" "$home/.ssh" || return 1
  local f="$home/.ssh/authorized_keys"
  touch "$f" && chmod 600 "$f" && chown "$SX_USER:$SX_USER" "$f" || return 1
  local k
  while IFS= read -r k; do [[ -n $k ]] || continue; grep -qxF -- "$k" "$f" || printf '%s\n' "$k" >> "$f"; done <<< "$SX_KEYS"
}
sx_step_sudoers() {
  local f="$SX_SUDOERS/90-server-setup-$SX_USER" tmp
  mkdir -p "$SX_SUDOERS" || return 1
  if (( SX_NOPASS )); then
    tmp=$(mktemp) || return 1
    printf '%s ALL=(ALL) NOPASSWD:ALL\n' "$SX_USER" > "$tmp"
    if command -v visudo >/dev/null 2>&1 && ! visudo -cf "$tmp" >/dev/null 2>&1; then rm -f "$tmp"; echo "sudoers syntax check failed"; return 1; fi
    install -m 0440 "$tmp" "$f"; rm -f "$tmp"
  else
    rm -f "$f"
  fi
}
task_sudo_user() {
  section "Administrator (sudo) user"
  info "Working as root all the time is risky. This creates a normal user that can use sudo."
  SX_PW=""; SX_KEYS=""; SX_NOPASS=0
  ask_line "User name (empty = cancel)"
  SX_USER=${REPLY_LINE// /}
  [[ -n $SX_USER ]] || { info "Cancelled."; return 1; }
  sx_user_ok "$SX_USER" || { err "Use lowercase letters, digits, - and _ (start with a letter)."; return 1; }
  [[ $SX_USER == root ]] && { err "That is root."; return 1; }
  id "$SX_USER" >/dev/null 2>&1 && warn "User '$SX_USER' already exists: it will be added to the sudo group and its keys updated."
  local -a items=("Copy root's authorized_keys" "Paste a public key" "No SSH key (password only)") descs=("The keys you already use to log in as root" "One line: ssh-ed25519 AAAA... comment" "Not recommended")
  local rk="$SS_ROOT/root/.ssh/authorized_keys"
  [[ -s $rk ]] || descs[0]="root has no authorized_keys on this server"
  choose "SSH access for $SX_USER" items descs 0
  case $MENU_SEL in
    0) [[ -s $rk ]] || { err "root has no authorized_keys to copy."; return 1; }
       SX_KEYS=$(grep -E '^(ssh-|ecdsa-|sk-)' "$rk") ;;
    1) ask_line "Paste the public key"
       local k=${REPLY_LINE//,/ }; k=${k# }; k=${k%% }
       sx_key_ok "$k" || { err "That does not look like a public key."; return 1; }
       SX_KEYS=$k ;;
  esac
  ask_secret "Password for $SX_USER (empty = no password: login by key only, sudo without a password)"
  SX_PW=$REPLY_SECRET
  if [[ -z $SX_PW ]]; then
    [[ -n $SX_KEYS ]] || { err "No key and no password would lock the user out. Cancelled."; return 1; }
    SX_NOPASS=1
  fi
  echo
  steps_begin $(( 3 + (SX_NOPASS ? 1 : 0) + (${#SX_KEYS} > 0 ? 1 : 0) ))
  run "Creating the user / adding to $(sx_sudo_group)" sx_step_useradd || { finish 1; return 1; }
  run "Setting the password"                            sx_step_password || { finish 1; return 1; }
  [[ -n $SX_KEYS ]] && { run "Installing the SSH key(s)" sx_step_keys || { finish 1; return 1; }; }
  run "Writing the sudo rule" sx_step_sudoers || { finish 1; return 1; }
  finish 0
  SX_PW=""
  echo
  ok "User ${BOLD}$SX_USER${RST} is ready."
  warn "Open a SECOND terminal and test:  ssh $SX_USER@<server>  then  sudo -v  — before you disable root login (Security › SSH)."
}

# =============== timezone & NTP ===============
sx_tz_now() { timedatectl show -p Timezone --value 2>/dev/null || cat "$SS_ROOT/etc/timezone" 2>/dev/null || echo unknown; }
sx_ntp_on() { [[ $(timedatectl show -p NTP --value 2>/dev/null) == yes ]]; }
sx_badge_tz() { if sx_ntp_on; then printf '%s● %s · NTP on' "$GRN" "$(sx_tz_now)"; else printf '%s● %s · NTP off' "$YEL" "$(sx_tz_now)"; fi; }
sx_step_tz()  { timedatectl set-timezone "$SX_TZ"; }
sx_step_ntp() {
  if ! timedatectl show-timesync >/dev/null 2>&1 && ! systemctl is-active chronyd chrony >/dev/null 2>&1; then
    case $PM in apt) pm_install systemd-timesyncd || pm_install chrony ;; dnf|yum) pm_install chrony && systemctl enable --now chronyd ;; esac
  fi
  timedatectl set-ntp true
}
task_timezone() {
  section "Timezone & time sync"
  command -v timedatectl >/dev/null 2>&1 || { err "timedatectl (systemd) is not available."; return 1; }
  info "Now: ${BOLD}$(sx_tz_now)${RST}   ·   $(date '+%F %T %Z')   ·   NTP: $(sx_ntp_on && echo on || echo off)"
  ask_line "New timezone, e.g. Europe/Berlin or UTC (empty = keep)"
  SX_TZ=${REPLY_LINE// /}
  if [[ -n $SX_TZ ]]; then
    [[ $SX_TZ =~ ^[A-Za-z0-9_+/-]+$ && -f $SS_ROOT/usr/share/zoneinfo/$SX_TZ ]] || { err "Unknown timezone: $SX_TZ (list: timedatectl list-timezones)"; return 1; }
  fi
  local ntp=0; sx_ntp_on || { confirm "Turn on automatic time synchronisation (NTP)?" 0 && ntp=1; }
  [[ -n $SX_TZ || $ntp == 1 ]] || { info "Nothing to change."; return 0; }
  steps_begin $(( (${#SX_TZ} > 0) + ntp ))
  [[ -n $SX_TZ ]] && { run "Setting the timezone to $SX_TZ" sx_step_tz || { finish 1; return 1; }; }
  (( ntp )) && { run "Turning on NTP" sx_step_ntp || { finish 1; return 1; }; }
  finish 0
  info "Now: $(date '+%F %T %Z')"
}

# =============== swap ===============
sx_badge_swap() { local s; s=$(sx_swap_mb); if (( ${s:-0} > 0 )); then printf '%s● %s MB' "$GRN" "$s"; else printf '%s○ none' "$GRY"; fi; }
sx_step_swapfile() {   # SX_SWAP_MB
  local f=$SX_SWAPFILE
  if [[ -f $f ]]; then swapoff "$f" 2>/dev/null || true; rm -f "$f"; fi
  fallocate -l "${SX_SWAP_MB}M" "$f" 2>/dev/null || dd if=/dev/zero of="$f" bs=1M count="$SX_SWAP_MB" status=none || return 1
  chmod 600 "$f" && mkswap "$f" >/dev/null && swapon "$f"
}
sx_step_fstab() {
  local f=$SX_FSTAB tmp; mkdir -p "$(dirname "$f")"; touch "$f"
  tmp=$(mktemp) || return 1
  grep -v -F -- "$SX_SWAPFILE none swap" "$f" > "$tmp" || true
  printf '%s none swap sw 0 0\n' "$SX_SWAPFILE" >> "$tmp"
  cat "$tmp" > "$f"; rm -f "$tmp"
}
sx_step_swappiness() {
  mkdir -p "$(dirname "$SX_SWAPPINESS")"
  printf '# written by Server Setup Toolkit\nvm.swappiness=10\n' > "$SX_SWAPPINESS"
  sysctl -q -w vm.swappiness=10 2>/dev/null || true
}
sx_step_swap_remove() {
  swapoff "$SX_SWAPFILE" 2>/dev/null || true
  [[ -f $SX_FSTAB ]] && { local tmp; tmp=$(mktemp); grep -v -F -- "$SX_SWAPFILE none swap" "$SX_FSTAB" > "$tmp" || true; cat "$tmp" > "$SX_FSTAB"; rm -f "$tmp"; }
  rm -f "$SX_SWAPFILE" "$SX_SWAPPINESS"
}
task_swap() {
  section "Swap file"
  local ram swp; ram=$(sx_mem_mb); swp=$(sx_swap_mb)
  info "RAM: ${BOLD}${ram:-?} MB${RST}   ·   swap: ${BOLD}${swp:-0} MB${RST}$([[ -f $SX_SWAPFILE ]] && echo "   ·   file: $SX_SWAPFILE")"
  local -a items=("Create / resize swap file" "Remove the swap file" "Back") descs=("Recommended: 1–2 GB on small servers, never more than RAM x2" "Turn swap off and delete $SX_SWAPFILE" "Return")
  choose "What do you want to do?" items descs 0
  case $MENU_SEL in
    2) return 0 ;;
    1) [[ -f $SX_SWAPFILE ]] || { info "There is no $SX_SWAPFILE."; return 0; }
       confirm "Remove the swap file? (memory pressure then goes straight to the OOM killer)" || return 0
       steps_begin 1; run "Removing the swap file" sx_step_swap_remove; finish $?; return ;;
  esac
  local def=2048; (( ${ram:-0} > 4096 )) && def=1024; (( ${ram:-0} <= 1024 )) && def=1024
  ask_line "Size (e.g. 1G, 2048M, 2G) [${def}M]"
  local v=${REPLY_LINE// /}; [[ -n $v ]] || v="${def}M"
  SX_SWAP_MB=$(sx_size_mb "$v") || { err "Invalid size: $v"; return 1; }
  (( SX_SWAP_MB >= 128 && SX_SWAP_MB <= 65536 )) || { err "Choose between 128M and 64G."; return 1; }
  case $(stat -f -c %T "$(dirname "$SX_SWAPFILE")" 2>/dev/null) in btrfs|zfs) err "Swap files are not safe on this filesystem."; return 1 ;; esac
  local free; free=$(sx_free_mb "$SX_SWAPFILE"); [[ -f $SX_SWAPFILE ]] && free=$(( ${free:-0} + $(stat -c %s "$SX_SWAPFILE") / 1048576 ))
  (( ${free:-0} >= SX_SWAP_MB + 512 )) || { err "Not enough free disk: need $(( SX_SWAP_MB + 512 )) MB, have ${free:-0} MB."; return 1; }
  confirm "Create ${SX_SWAP_MB} MB at $SX_SWAPFILE and set swappiness to 10?" 0 || return 1
  steps_begin 3
  run "Creating the swap file" sx_step_swapfile  || { finish 1; return 1; }
  run "Adding it to fstab"     sx_step_fstab     || { finish 1; return 1; }
  run "Setting swappiness"     sx_step_swappiness || { finish 1; return 1; }
  finish 0
}

# =============== network tuning (BBR) ===============
sx_bbr_active() { [[ $(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null) == bbr ]]; }
sx_badge_bbr()  { if sx_bbr_active; then printf '%s● BBR active' "$GRN"; elif [[ -f $SX_SYSCTL ]]; then printf '%s● file written' "$YEL"; else printf '%s○ off' "$GRY"; fi; }
sx_bbr_conf() {
  cat <<'EOF'
# Written by Server Setup Toolkit  (remove this file and run `sysctl --system` to undo)
net.core.default_qdisc = fq
net.ipv4.tcp_congestion_control = bbr
net.ipv4.tcp_fastopen = 3
net.ipv4.tcp_slow_start_after_idle = 0
net.ipv4.tcp_mtu_probing = 1
net.core.somaxconn = 4096
net.ipv4.tcp_max_syn_backlog = 4096
net.core.netdev_max_backlog = 16384
net.ipv4.ip_local_port_range = 10240 65535
net.ipv4.tcp_syncookies = 1
net.ipv4.conf.all.rp_filter = 2
net.ipv4.conf.default.rp_filter = 2
fs.file-max = 1048576
EOF
}
sx_step_bbr_write() {
  modprobe tcp_bbr 2>/dev/null || true
  grep -qw bbr "${SERVER_SETUP_CCAVAIL:-/proc/sys/net/ipv4/tcp_available_congestion_control}" 2>/dev/null || { echo "this kernel has no BBR (container/OpenVZ/old kernel)"; return 1; }
  mkdir -p "$(dirname "$SX_SYSCTL")"; sx_bbr_conf > "$SX_SYSCTL"
}
sx_step_bbr_apply() { sysctl -e -p "$SX_SYSCTL" >/dev/null 2>&1; sx_bbr_active || { echo "BBR did not become active"; return 1; }; }
sx_step_bbr_remove() { rm -f "$SX_SYSCTL"; sysctl --system >/dev/null 2>&1 || true; }
task_bbr() {
  section "Network tuning (BBR)"
  info "Current congestion control: ${BOLD}$(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null || echo unknown)${RST}"
  echo; sx_bbr_conf | grep -v '^#' | sed 's/^/    /'; echo
  info "BBR helps long-distance and lossy links (typical for proxy servers). The rest are safe, widely used limits."
  local -a items=("Apply" "Undo (remove the file)" "Back") descs=("Write $SX_SYSCTL and load it" "Delete the file; defaults return after the next boot" "Return")
  choose "What do you want to do?" items descs 0
  case $MENU_SEL in
    0) steps_begin 2; run "Checking the kernel and writing the settings" sx_step_bbr_write || { finish 1; return 1; }
       run "Applying the settings" sx_step_bbr_apply || { finish 1; return 1; }; finish 0 ;;
    1) [[ -f $SX_SYSCTL ]] || { info "Nothing to undo."; return 0; }
       steps_begin 1; run "Removing the settings" sx_step_bbr_remove; finish $?
       info "Values already in memory stay until the next reboot." ;;
  esac
}

# =============== OS security updates ===============
sx_autoup_on() { [[ -f $SX_AUTOUP ]] && grep -q 'Unattended-Upgrade "1"' "$SX_AUTOUP"; }
sx_badge_autoup() { if [[ $PM != apt ]]; then printf '%s○ Debian/Ubuntu only' "$GRY"; elif sx_autoup_on; then printf '%s● on' "$GRN"; else printf '%s○ off' "$GRY"; fi; }
sx_step_autoup_write() {   # SX_REBOOT 0|1 ; SX_ONOFF 1|0
  mkdir -p "$(dirname "$SX_AUTOUP")"
  printf 'APT::Periodic::Update-Package-Lists "1";\nAPT::Periodic::Unattended-Upgrade "%s";\n' "$SX_ONOFF" > "$SX_AUTOUP"
  { echo '// Written by Server Setup Toolkit'
    echo 'Unattended-Upgrade::Remove-Unused-Dependencies "true";'
    if (( SX_REBOOT )); then echo 'Unattended-Upgrade::Automatic-Reboot "true";'; echo 'Unattended-Upgrade::Automatic-Reboot-Time "04:00";'
    else echo 'Unattended-Upgrade::Automatic-Reboot "false";'; fi
  } > "$SX_AUTOUP2"
}
task_autoupdates() {
  section "OS security updates"
  need_debian_family "Unattended security updates" || return 1
  info "Installs ${BOLD}security patches of the operating system${RST} by itself. Docker, Remnawave and this tool are NOT touched."
  info "Currently: $(sx_autoup_on && echo "${GRN}on${RST}" || echo off)"
  local -a items=("Turn on" "Turn off" "Back") descs=("Install unattended-upgrades, security origin only" "Keep the package, stop the automatic installs" "Return")
  choose "What do you want to do?" items descs 0
  case $MENU_SEL in
    0) SX_REBOOT=0; SX_ONOFF=1
       confirm "Reboot automatically at 04:00 when a patch needs it? (a reboot = a short outage)" 1 && SX_REBOOT=1
       steps_begin 2
       run "Installing unattended-upgrades" pm_install unattended-upgrades || { finish 1; return 1; }
       run "Writing the configuration" sx_step_autoup_write || { finish 1; return 1; }
       finish 0 ;;
    1) SX_REBOOT=0; SX_ONOFF=0; steps_begin 1; run "Turning it off" sx_step_autoup_write; finish $? ;;
  esac
}

# =============== Docker log limits ===============
sx_dlog_size() { [[ -f $SX_DAEMON ]] && sed -n 's/.*"max-size"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$SX_DAEMON" | head -n 1; }
sx_badge_dlogs() { local s; s=$(sx_dlog_size); if [[ -n $s ]]; then printf '%s● max %s' "$GRN" "$s"; else printf '%s○ unlimited' "$YEL"; fi; }
sx_step_daemon() {   # SX_LOG_SIZE SX_LOG_FILES : merge into daemon.json, keep a backup
  command -v python3 >/dev/null 2>&1 || { echo "python3 is needed to edit daemon.json safely"; return 1; }
  mkdir -p "$(dirname "$SX_DAEMON")"
  [[ -f $SX_DAEMON ]] && cp -p "$SX_DAEMON" "$SX_DAEMON.bak-$(date +%Y%m%d-%H%M%S)"
  python3 - "$SX_DAEMON" "$SX_LOG_SIZE" "$SX_LOG_FILES" <<'PY'
import json, os, sys
p, size, files = sys.argv[1], sys.argv[2], sys.argv[3]
d = {}
if os.path.exists(p) and os.path.getsize(p) > 0:
    d = json.load(open(p))
d["log-driver"] = "json-file"
o = d.get("log-opts", {})
o["max-size"] = size; o["max-file"] = files
d["log-opts"] = o
tmp = p + ".new"
json.dump(d, open(tmp, "w"), indent=2); open(tmp, "a").write("\n")
os.replace(tmp, p)
PY
}
sx_step_docker_restart() { systemctl restart docker; }
task_docker_logs() {
  section "Docker log limits"
  info "Without a limit, a busy container can write gigabytes of logs and fill the disk. Now: ${BOLD}$(sx_dlog_size || true)${RST}$([[ -z $(sx_dlog_size) ]] && echo unlimited)"
  ask_line "Max size per log file [10m]"; SX_LOG_SIZE=${REPLY_LINE// /}; SX_LOG_SIZE=${SX_LOG_SIZE:-10m}
  [[ $SX_LOG_SIZE =~ ^[0-9]+[kmg]$ ]] || { err "Use a number with k, m or g (example: 10m)."; return 1; }
  ask_line "Number of files to keep [3]"; SX_LOG_FILES=${REPLY_LINE// /}; SX_LOG_FILES=${SX_LOG_FILES:-3}
  [[ $SX_LOG_FILES =~ ^[0-9]{1,3}$ ]] && (( SX_LOG_FILES >= 1 )) || { err "Use a number between 1 and 999."; return 1; }
  warn "Docker has to restart to read this. Containers with a restart policy come back by themselves (about a minute offline)."
  info "Existing containers keep the old limit until they are re-created (Manage › Updates, or 'docker compose up -d --force-recreate')."
  confirm "Write the limit now?" 0 || return 1
  local rs=0; confirm "Restart Docker right now?" 1 && rs=1
  steps_begin $(( 1 + rs ))
  run "Writing daemon.json (a backup is kept)" sx_step_daemon || { finish 1; return 1; }
  (( rs )) && { run "Restarting Docker" sx_step_docker_restart || { finish 1; return 1; }; }
  finish 0
  (( rs )) || info "Restart later with:  systemctl restart docker"
}

# =============== Docker housekeeping (weekly prune timer) ===============
sx_badge_prune() { if sx_timer_on "$SX_PRUNE_UNIT"; then printf '%s● weekly' "$GRN"; else printf '%s○ off' "$GRY"; fi; }
cli_docker_prune() {
  command -v docker >/dev/null 2>&1 || { echo "docker not installed"; return 1; }
  echo "Removing dangling images and build cache older than 7 days (volumes, running containers and tagged images are never touched)"
  docker image prune -f && docker builder prune -f --filter until=168h
}
sx_step_prune_units() {
  ss_install_self || return 1
  mkdir -p "$SS_UNITS"
  cat > "$SS_UNITS/$SX_PRUNE_UNIT.service" <<EOF
[Unit]
Description=Server Setup Toolkit Docker housekeeping
After=docker.service

[Service]
Type=oneshot
ExecStart=$SS_BIN --docker-prune
Nice=10
IOSchedulingClass=idle
EOF
  cat > "$SS_UNITS/$SX_PRUNE_UNIT.timer" <<EOF
[Unit]
Description=Server Setup Toolkit Docker housekeeping schedule

[Timer]
OnCalendar=Sun *-*-* 04:30:00
RandomizedDelaySec=30min
Persistent=true

[Install]
WantedBy=timers.target
EOF
  systemctl daemon-reload && systemctl enable --now "$SX_PRUNE_UNIT.timer"
}
sx_step_prune_remove() {
  systemctl disable --now "$SX_PRUNE_UNIT.timer" >/dev/null 2>&1 || true
  rm -f "$SS_UNITS/$SX_PRUNE_UNIT.timer" "$SS_UNITS/$SX_PRUNE_UNIT.service"
  systemctl daemon-reload >/dev/null 2>&1 || true
}
task_docker_prune() {
  section "Docker housekeeping"
  info "Weekly (Sundays ~04:30): removes ${BOLD}dangling${RST} images and build cache older than 7 days."
  info "It never touches volumes, running containers, tagged images or the rollback images kept for updates."
  local -a items=("Run it now" "Schedule weekly" "Turn the schedule off" "Back") descs=("Same command the timer runs" "Install a systemd timer" "Remove the timer" "Return")
  choose "What do you want to do?" items descs 0
  case $MENU_SEL in
    0) steps_begin 1; run "Pruning dangling images and old build cache" cli_docker_prune; finish $? ;;
    1) steps_begin 1; run "Installing the weekly timer" sx_step_prune_units; finish $? ;;
    2) steps_begin 1; run "Removing the timer" sx_step_prune_remove; finish $? ;;
  esac
}

# =============== journald limit ===============
sx_journal_max() { [[ -f $SX_JOURNALD ]] && sed -n 's/^SystemMaxUse=//p' "$SX_JOURNALD" | head -n 1; }
sx_badge_journal() { local m; m=$(sx_journal_max); if [[ -n $m ]]; then printf '%s● max %s' "$GRN" "$m"; else printf '%s○ default' "$GRY"; fi; }
sx_step_journal_write() {
  mkdir -p "$(dirname "$SX_JOURNALD")"
  printf '# Written by Server Setup Toolkit\n[Journal]\nSystemMaxUse=%s\nMaxRetentionSec=1month\nCompress=yes\n' "$SX_JOURNAL_MAX" > "$SX_JOURNALD"
}
sx_step_journal_apply() { systemctl restart systemd-journald && journalctl --vacuum-size="$SX_JOURNAL_MAX" >/dev/null 2>&1; return 0; }
task_journald() {
  section "Journal size limit"
  info "The systemd journal can grow to gigabytes. Now: ${BOLD}$(sx_journal_max || true)${RST}$([[ -z $(sx_journal_max) ]] && echo default)   ·   in use: $(journalctl --disk-usage 2>/dev/null | grep -o '[0-9.]*[KMGT]' | head -n 1)"
  ask_line "Maximum size [500M]"; SX_JOURNAL_MAX=${REPLY_LINE// /}; SX_JOURNAL_MAX=${SX_JOURNAL_MAX:-500M}
  [[ $SX_JOURNAL_MAX =~ ^[0-9]+[KMG]$ ]] || { err "Use a number with K, M or G (example: 500M)."; return 1; }
  steps_begin 2
  run "Writing the journald drop-in" sx_step_journal_write || { finish 1; return 1; }
  run "Applying it and trimming the old journal" sx_step_journal_apply || { finish 1; return 1; }
  finish 0
}

# =============== overview ===============
sx_badge() {
  local n=0
  [[ $(sx_swap_mb) -gt 0 ]] 2>/dev/null && n=$(( n + 1 ))
  sx_bbr_active && n=$(( n + 1 ))
  [[ -n $(sx_dlog_size) ]] && n=$(( n + 1 ))
  [[ -n $(sx_journal_max) ]] && n=$(( n + 1 ))
  sx_ntp_on && n=$(( n + 1 ))
  if (( n >= 5 )); then printf '%s● %d/5 tuned' "$GRN" "$n"; elif (( n > 0 )); then printf '%s● %d/5 tuned' "$YEL" "$n"; else printf '%s○ not tuned' "$GRY"; fi
}
task_sx_status() {
  section "System tools · current state"
  row() { printf '  %-26s %s\n' "$1" "$2"; }
  row "Timezone / NTP"        "$(sx_badge_tz | sed 's/\x1b\[[0-9;]*m//g')"
  row "Swap"                  "$(sx_badge_swap | sed 's/\x1b\[[0-9;]*m//g')"
  row "BBR / network tuning"  "$(sx_badge_bbr | sed 's/\x1b\[[0-9;]*m//g')"
  row "OS security updates"   "$(sx_badge_autoup | sed 's/\x1b\[[0-9;]*m//g')"
  row "Docker log limit"      "$(sx_badge_dlogs | sed 's/\x1b\[[0-9;]*m//g')"
  row "Docker weekly prune"   "$(sx_badge_prune | sed 's/\x1b\[[0-9;]*m//g')"
  row "Journal limit"         "$(sx_badge_journal | sed 's/\x1b\[[0-9;]*m//g')"
  row "Sudo users"            "$(getent group "$(sx_sudo_group)" 2>/dev/null | cut -d: -f4 | sed 's/^$/none/')"
}

register_cli --docker-prune cli_docker_prune "remove dangling images and old build cache (used by the weekly timer)"
#<<END:systools>>

#<<MODULE:monitor>>
# ============================================================
#  MONITOR · health checks + Telegram alerts
#
#  `server-setup --monitor-check` runs every enabled check once and exits. A systemd timer (only if
#  you turn it on) calls it. A problem is announced ONCE, a "recovered" message follows when it is
#  gone, and optionally a reminder after N hours. Checks only look; they never change the server.
#
#  ADD A CHECK:  write  mon_chk_NAME() { mon_report KEY STATUS "problem text" "ok text" [needed_runs]; }
#                (STATUS 0 = fine, 1 = problem) and append NAME to MON_ALL_CHECKS.
# ============================================================
MON_CONF="$SS_ETC/monitor.conf"
MON_STATE="$SS_STATE/monitor.state"
MON_LOG="$SS_STATE/monitor.log"
MON_TIMER="server-setup-monitor"
MON_ALL_CHECKS=(containers docker disk memory load certs ssh bans reboot backup)
MON_MODE=live          # live = alert; dry = just print
MON_PROBLEMS=0

register_module_monitor() {
  register_task "Monitor" mon_now   "Check now"            "Runs every enabled check once, changes nothing;Shows what is fine and what is not" task_mon_now mon_badge_now
  register_task "Monitor" mon_sched "Schedule"             "Turn the systemd timer on or off (every 1–30 minutes);Alerts once, then a recovery message" mon_sched_menu mon_badge_sched 0
  register_task "Monitor" mon_tg    "Telegram"             "Bot token and chat id (shared with backups);Send a test message" mon_tg_menu mon_badge_tg 0
  register_task "Monitor" mon_set   "Checks & thresholds"  "Choose the checks;Disk, memory, load, certificate days, backup age, reminders" mon_settings_menu "" 0
  register_task "Monitor" mon_hist  "Recent alerts"        "The last alerts and recoveries this server produced" task_mon_history
}

mon_cfg() { cfg_get "$MON_CONF" "$1" "${2:-}"; }
mon_enabled() { local c; c=$(mon_cfg checks "${MON_ALL_CHECKS[*]}"); [[ " $c " == *" $1 "* ]]; }

# ---------- alert engine ----------
mon_log() { ss_dirs 2>/dev/null || true; printf '%s %s\n' "$(date '+%F %T')" "$1" >> "$MON_LOG"; if [[ $(wc -l < "$MON_LOG") -gt 500 ]]; then tail -n 300 "$MON_LOG" > "$MON_LOG.t" && mv -f "$MON_LOG.t" "$MON_LOG"; fi; }
# mon_send TEXT -> 0 when delivered (or when no Telegram is configured: nothing to retry)
mon_send() {
  mon_log "$1"
  local x=0 sent=0
  if declare -F nt_fanout >/dev/null; then nt_fanout "$1" || x=1; sent=$NT_SENT; fi   # ntfy / Discord / webhook / e-mail
  tg_load || return $x
  tg_message "$1" || (( sent > 0 ))
}
mon_st_get() { cfg_get "$MON_STATE" "$1" "${2:-}"; }
mon_st_set() { cfg_set "$MON_STATE" "$1" "$2"; }
# mon_report KEY STATUS PROBLEM_TEXT OK_TEXT [NEED]
mon_report() {
  local key=$1 bad=$2 ptxt=$3 otxt=$4 need=${5:-1}
  if [[ $MON_MODE == dry ]]; then
    if (( bad )); then printf '  %s✘%s %s\n' "$RED" "$RST" "$ptxt"; MON_PROBLEMS=$(( MON_PROBLEMS + 1 )); else printf '  %s✔%s %s\n' "$GRN" "$RST" "$otxt"; fi
    return 0
  fi
  local prev cnt now since remind; prev=$(mon_st_get "st_$key" ok); now=$(date +%s)
  if (( bad )); then
    MON_PROBLEMS=$(( MON_PROBLEMS + 1 ))
    cnt=$(( $(mon_st_get "cnt_$key" 0) + 1 )); mon_st_set "cnt_$key" "$cnt"
    if [[ $prev != fail ]]; then
      if (( cnt >= need )); then
        if mon_send "🔴 $ptxt"; then mon_st_set "st_$key" fail; mon_st_set "since_$key" "$now"; fi
      fi
    else
      remind=$(mon_cfg remind_hours 24); since=$(mon_st_get "since_$key" "$now")
      if (( remind > 0 && now - since >= remind * 3600 )); then
        mon_send "🔴 still: $ptxt" && mon_st_set "since_$key" "$now"
      fi
    fi
  else
    mon_st_set "cnt_$key" 0
    if [[ $prev == fail ]]; then
      if mon_send "🟢 recovered: $otxt"; then mon_st_set "st_$key" ok; fi
    fi
  fi
}
# a one-off event (login, ban): never repeated, no recovery
mon_event() {
  if [[ $MON_MODE == dry ]]; then printf '  %s›%s %s\n' "$BLU" "$RST" "$1"; return 0; fi
  mon_send "🔔 $1" || return 1
}

# ---------- the checks ----------
mon_chk_containers() {
  local id st
  lc_need_docker >/dev/null 2>&1 || return 0
  for id in $(lc_installed_ids); do
    st=$(lc_state "$id")
    if [[ $st == running ]]; then mon_report "cont_$id" 0 "" "$(lc_label "$id") is running"
    else mon_report "cont_$id" 1 "$(lc_label "$id") is $st" "$(lc_label "$id") is running again" 2; fi
  done
}
mon_chk_docker() {
  [[ -n $(lc_installed_ids) ]] || return 0
  command -v docker >/dev/null 2>&1 || return 0
  if docker info >/dev/null 2>&1; then mon_report docker 0 "" "Docker is running"
  else mon_report docker 1 "Docker is not running" "Docker is running again" 2; fi
}
mon_chk_disk() {
  local lim p; lim=$(mon_cfg disk_pct 85)
  p=$(df -P / | awk 'NR==2 {gsub("%","",$5); print $5}')
  if (( ${p:-0} >= lim )); then mon_report disk 1 "Disk / is ${p}% full (limit ${lim}%)" "Disk / is ${p}% full"
  else mon_report disk 0 "" "Disk / is ${p}% full (limit ${lim}%)"; fi
}
mon_chk_memory() {
  local lim t a pc mi="${SERVER_SETUP_MEMINFO:-/proc/meminfo}"; lim=$(mon_cfg mem_free_pct 10)
  t=$(awk '/^MemTotal/ {print $2}' "$mi"); a=$(awk '/^MemAvailable/ {print $2}' "$mi")
  [[ -n $t && -n $a && $t -gt 0 ]] || return 0
  pc=$(( a * 100 / t ))
  if (( pc < lim )); then mon_report memory 1 "Only ${pc}% of the memory is available (limit ${lim}%)" "Memory: ${pc}% available" 2
  else mon_report memory 0 "" "Memory: ${pc}% available (limit ${lim}%)"; fi
}
mon_chk_load() {
  local lim cores l1 ratio; lim=$(mon_cfg load_per_core 2)
  cores=$(nproc 2>/dev/null || echo 1); l1=$(cut -d' ' -f1 "${SERVER_SETUP_LOADAVG:-/proc/loadavg}")
  ratio=$(awk -v l="$l1" -v c="$cores" 'BEGIN {printf "%.2f", l / c}')
  if awk -v r="$ratio" -v m="$lim" 'BEGIN {exit !(r > m)}'; then mon_report load 1 "High load: $l1 on $cores core(s) (limit ${lim} per core)" "Load: $l1 on $cores core(s)" 3
  else mon_report load 0 "" "Load: $l1 on $cores core(s) (limit ${lim} per core)"; fi
}
mon_cert_days() {   # file -> days left (empty when unreadable)
  local end e; [[ -s $1 ]] || return 0
  end=$(openssl x509 -in "$1" -noout -enddate 2>/dev/null | cut -d= -f2) || return 0
  [[ -n $end ]] || return 0
  e=$(date -d "$end" +%s 2>/dev/null) || return 0
  echo $(( (e - $(date +%s)) / 86400 ))
}
mon_chk_certs() {
  local lim d f key label spec; lim=$(mon_cfg cert_days 14)
  for spec in "panel|Panel certificate|$NG_DIR/fullchain.pem" "sub|Subscription certificate|$NG_DIR/subdomain_fullchain.pem" "node|Node certificate|$RN_DIR/tls/fullchain.pem"; do
    IFS='|' read -r key label f <<< "$spec"
    d=$(mon_cert_days "$f"); [[ -n $d ]] || continue
    if (( d < lim )); then mon_report "cert_$key" 1 "$label expires in $d day(s) (${f##*/})" "$label renewed: $d day(s) left"
    else mon_report "cert_$key" 0 "" "$label: $d day(s) left"; fi
  done
}
mon_chk_reboot() {
  if [[ -f /var/run/reboot-required ]]; then mon_report reboot 1 "A reboot is required to finish updates" "No reboot pending"
  else mon_report reboot 0 "" "No reboot pending"; fi
}
mon_chk_backup() {
  local st t age lim; st=$(cfg_get "$BK_LASTFILE" status); t=$(cfg_get "$BK_LASTFILE" time); lim=$(mon_cfg backup_max_age_h 48)
  [[ -n $t ]] || { [[ $(bk_cfg sched_mode off) == off ]] && return 0; mon_report backup 1 "A backup schedule is on but no backup has ever succeeded" "Backups work"; return 0; }
  age=$(( ($(date +%s) - t) / 3600 ))
  if [[ $st != ok ]]; then mon_report backup 1 "The last backup FAILED ($(cfg_get "$BK_LASTFILE" detail))" "Last backup succeeded"
  elif [[ $(bk_cfg sched_mode off) != off ]] && (( age > lim )); then mon_report backup 1 "The last backup is ${age}h old (limit ${lim}h)" "Backup is fresh again"
  else mon_report backup 0 "" "Last backup ${age}h ago"; fi
}
# --- events: SSH logins and Fail2ban bans ---
mon_ssh_lines() {   # since-epoch -> "Accepted ..." lines
  if command -v journalctl >/dev/null 2>&1 && journalctl -n 1 -q >/dev/null 2>&1; then
    journalctl -u ssh -u sshd --since "$(date -d "@$1" '+%F %T')" --no-pager -q -o cat 2>/dev/null | grep -E 'Accepted (publickey|password|keyboard-interactive)'
  elif [[ -r ${SERVER_SETUP_AUTHLOG:-/var/log/auth.log} ]]; then
    grep -E 'Accepted (publickey|password|keyboard-interactive)' "${SERVER_SETUP_AUTHLOG:-/var/log/auth.log}" | tail -n 50
  fi
}
mon_chk_ssh() {
  local last now lines n msg; now=$(date +%s); last=$(mon_st_get ssh_last "")
  if [[ -z $last ]]; then [[ $MON_MODE == live ]] && mon_st_set ssh_last "$now"; last=$(( now - 3600 )); fi   # first run: only look at the last hour, start tracking now
  lines=$(mon_ssh_lines "$last" 2>/dev/null | sed -E 's/^.*Accepted ([a-z-]+) for ([^ ]+) from ([^ ]+) port.*/\2 from \3 (\1)/' | sort -u | head -n 5)
  if [[ -n $lines ]]; then
    n=$(wc -l <<< "$lines")
    if [[ $MON_MODE == live && -r ${SERVER_SETUP_AUTHLOG:-/nonexistent} ]]; then   # log-file fallback has no time filter: remember what was reported
      local h; h=$(printf '%s' "$lines" | cksum | cut -d' ' -f1); [[ $(mon_st_get ssh_hash "") == "$h" ]] && lines=""; mon_st_set ssh_hash "$h"
    fi
    [[ -n $lines ]] && mon_event "SSH login: $(tr '\n' ';' <<< "$lines" | sed 's/;$//; s/;/; /g')"
  elif [[ $MON_MODE == dry ]]; then printf '  %s✔%s No SSH logins in the last hour\n' "$GRN" "$RST"; fi
  [[ $MON_MODE == live ]] && mon_st_set ssh_last "$now"
  return 0
}
mon_chk_bans() {
  command -v fail2ban-client >/dev/null 2>&1 || return 0
  local out tot cur prev; out=$(fail2ban-client status sshd 2>/dev/null) || return 0
  tot=$(sed -n 's/.*Total banned:[[:space:]]*\([0-9]*\).*/\1/p' <<< "$out" | head -n 1)
  cur=$(sed -n 's/.*Currently banned:[[:space:]]*\([0-9]*\).*/\1/p' <<< "$out" | head -n 1)
  [[ -n $tot ]] || return 0
  prev=$(mon_st_get f2b_total "")
  if [[ $MON_MODE == dry ]]; then printf '  %s✔%s Fail2ban: %s banned now, %s in total\n' "$GRN" "$RST" "${cur:-0}" "$tot"; return 0; fi
  if [[ -n $prev ]] && (( tot > prev )); then mon_event "Fail2ban banned $(( tot - prev )) new address(es) (now banned: ${cur:-0})" && mon_st_set f2b_total "$tot"
  else mon_st_set f2b_total "$tot"; fi
}

# ---------- running ----------
mon_run_all() {   # mode
  MON_MODE=$1; MON_PROBLEMS=0
  local c
  for c in "${MON_ALL_CHECKS[@]}"; do
    mon_enabled "$c" || continue
    declare -F "mon_chk_$c" >/dev/null || continue
    "mon_chk_$c" || true
  done
  if [[ $MON_MODE == live ]]; then mon_st_set last_run "$(date +%s)"; declare -F nt_heartbeat >/dev/null && nt_heartbeat; fi
  return 0
}
task_mon_now() {
  section "Health check (nothing is changed or sent)"
  echo
  mon_run_all dry
  echo
  if (( MON_PROBLEMS == 0 )); then ok "Everything is fine."; else warn "$MON_PROBLEMS problem(s) found."; fi
  tg_load && info "Alerts go to Telegram when the timer runs." || info "Telegram is not set up: alerts are only written to the history."
}
cli_monitor_check() { mon_run_all live; return 0; }   # an open alert is reported by Telegram, not by a failing unit
mon_badge_now() { local t; t=$(mon_st_get last_run ""); if [[ -z $t ]]; then printf '%s○ never ran' "$GRY"; else local bad; bad=$(grep -c '^st_.*=fail' "$MON_STATE" 2>/dev/null); if (( ${bad:-0} > 0 )); then printf '%s● %s open alert(s)' "$RED" "$bad"; else printf '%s● all fine' "$GRN"; fi; fi; }

# ---------- schedule ----------
mon_badge_sched() { if systemctl is-enabled "$MON_TIMER.timer" >/dev/null 2>&1; then printf '%s● every %s min' "$GRN" "$(mon_cfg interval_min 5)"; else printf '%s○ off' "$GRY"; fi; }
mon_timer_install() {   # minutes
  ss_install_self || return 1
  mkdir -p "$SS_UNITS"
  cat > "$SS_UNITS/$MON_TIMER.service" <<EOF
[Unit]
Description=Server Setup Toolkit health check

[Service]
Type=oneshot
ExecStart=$SS_BIN --monitor-check
Nice=10
EOF
  cat > "$SS_UNITS/$MON_TIMER.timer" <<EOF
[Unit]
Description=Server Setup Toolkit health check schedule

[Timer]
OnBootSec=2min
OnUnitActiveSec=${1}min
AccuracySec=20s

[Install]
WantedBy=timers.target
EOF
  systemctl daemon-reload && systemctl enable --now "$MON_TIMER.timer" || return 1
  cfg_set "$MON_CONF" interval_min "$1"
}
mon_timer_remove() {
  systemctl disable --now "$MON_TIMER.timer" >/dev/null 2>&1 || true
  rm -f "$SS_UNITS/$MON_TIMER.timer" "$SS_UNITS/$MON_TIMER.service"
  systemctl daemon-reload >/dev/null 2>&1 || true
}
mon_sched_set() {   # minutes|off
  section "Monitoring schedule"
  if [[ $1 == off ]]; then steps_begin 1; run "Removing the timer" mon_timer_remove; finish $?; return; fi
  steps_begin 1; run "Installing the timer (every $1 min)" mon_timer_install "$1"; finish $?
  tg_load || warn "Telegram is not set up yet: alerts would only be written to the history. Set it up in Monitor › Telegram."
}
mon_sched_1()   { mon_sched_set 1; }
mon_sched_5()   { mon_sched_set 5; }
mon_sched_15()  { mon_sched_set 15; }
mon_sched_30()  { mon_sched_set 30; }
mon_sched_off() { mon_sched_set off; }
mon_sched_menu() {
  sub_menu "Monitor › Schedule" \
    "Every minute|Fastest reaction, still very light|mon_sched_1" \
    "Every 5 minutes|Recommended|mon_sched_5" \
    "Every 15 minutes|Gentle|mon_sched_15" \
    "Every 30 minutes|Slowest|mon_sched_30" \
    "Turn off|Remove the timer. Nothing runs by itself|mon_sched_off"
}

# ---------- Telegram ----------
mon_badge_tg() { if tg_load; then printf '%s● connected' "$GRN"; else printf '%s○ not set' "$GRY"; fi; }
mon_test() {
  section "Test message"
  tg_load || { err "Telegram is not set up yet."; return 1; }
  if tg_message "Test alert from Server Setup Toolkit ✔ (monitoring)"; then ok "Sent. Check Telegram."; else err "Telegram did not accept the message."; return 1; fi
}
cli_monitor_test() { mon_test; }
mon_tg_menu() {
  sub_menu "Monitor › Telegram" \
    "Bot token & chat id|Create a bot with @BotFather and connect it|notify_setup|mon_badge_tg" \
    "Send a test message|Check that alerts arrive|mon_test"
}

# ---------- settings ----------
mon_num() {   # key label default min max
  local cur v; cur=$(mon_cfg "$1" "$3")
  ask_line "$2 [$cur]"; v=${REPLY_LINE// /}
  [[ -n $v ]] || return 0
  if [[ ! $v =~ ^[0-9]+$ ]] || (( 10#$v < $4 || 10#$v > $5 )); then err "Use a number between $4 and $5."; return 1; fi
  cfg_set "$MON_CONF" "$1" "$(( 10#$v ))"
}
mon_set_checks() {
  section "Which checks run"
  local -a items=() descs=() ch=(); local c n sel=()
  for c in "${MON_ALL_CHECKS[@]}"; do
    items+=("$c"); ch+=("$(mon_enabled "$c" && echo 1 || echo 0)")
    case $c in
      containers) descs+=("Every installed component must be running and healthy") ;;
      docker)     descs+=("The Docker service itself") ;;
      disk)       descs+=("Root filesystem usage") ;;
      memory)     descs+=("Available memory") ;;
      load)       descs+=("CPU load per core (3 runs in a row)") ;;
      certs)      descs+=("Certificate days left (panel, subscription, node)") ;;
      ssh)        descs+=("Tells you about successful SSH logins") ;;
      bans)       descs+=("Tells you when Fail2ban bans new addresses") ;;
      reboot)     descs+=("A reboot is pending after updates") ;;
      backup)     descs+=("Last backup failed or too old") ;;
      *)          descs+=("$(declare -F nt_check_desc >/dev/null && nt_check_desc "$c")") ;;
    esac
  done
  multi_choose "Active checks" items descs ch
  for n in "${!MON_ALL_CHECKS[@]}"; do (( ch[n] )) && sel+=("${MON_ALL_CHECKS[n]}"); done
  cfg_set "$MON_CONF" checks "${sel[*]:-none}" && ok "Saved: ${sel[*]:-none}"
}
mon_set_thresholds() {
  section "Thresholds"
  mon_num disk_pct "Disk usage alert at (%)" 85 50 99 || return 1
  mon_num mem_free_pct "Alert when available memory is below (%)" 10 1 50 || return 1
  mon_num load_per_core "Alert when load per core is above" 2 1 20 || return 1
  mon_num cert_days "Alert when a certificate has fewer days left than" 14 1 60 || return 1
  mon_num backup_max_age_h "Alert when the last backup is older than (hours)" 48 1 720 || return 1
  mon_num remind_hours "Repeat an open alert every (hours, 0 = never)" 24 0 720 || return 1
  if declare -F nt_thresholds >/dev/null; then nt_thresholds || return 1; fi
  ok "Saved."
}
mon_settings_menu() {
  sub_menu "Monitor › Checks & thresholds" \
    "Choose the checks|Switch checks on and off|mon_set_checks" \
    "Thresholds|Disk, memory, load, certificates, backup age, reminders|mon_set_thresholds"
}

task_mon_history() {
  section "Recent alerts"
  if [[ ! -s $MON_LOG ]]; then info "Nothing yet."; return 0; fi
  tail -n 40 "$MON_LOG" | sed 's/^/  /'
}

register_cli --monitor-check cli_monitor_check "run all enabled health checks once (what the timer calls)"
register_cli --monitor-test  cli_monitor_test  "send a Telegram test message"
#<<END:monitor>>

#<<MODULE:secx>>
# ============================================================
#  SECURITY EXTRAS · security score, exposure report, auditd, rkhunter
#  Everything here LOOKS first. Installing auditd / rkhunter and the scans only happen when you choose them.
#
#  ADD A SCORE CHECK:  write  sec_chk_NAME() { sec_add WEIGHT ok|warn|bad|skip "what we found" "how to fix it"; }
#                      and append NAME to SEC_CHECKS.
# ============================================================
SEC_CHECKS=(ssh_root ssh_pass ufw f2b sudo_user autoup docker_exposure backups ntp auditd rkhunter reboot)
SEC_AUDIT_RULES="$SS_ROOT/etc/audit/rules.d/server-setup.rules"
SEC_ROWS=()      # "weight|status|text|hint"

register_module_secx() {
  register_task "Security" secx_menu "Audit & extra tools" "Security score with a fix for every finding;Which ports are really reachable (UFW + Docker);auditd file-change log, rkhunter rootkit scan" secx_menu secx_badge 0
}
secx_menu() {
  sub_menu "Security › Audit & extra tools" \
    "Security score|Checks the important settings and tells you how to fix each one|task_sec_score|secx_badge" \
    "Exposure report|Every listening port: local only, open, or blocked by UFW|task_sec_exposure" \
    "auditd (file-change log)|Records changes to users, sudo, SSH, Docker and panel settings|secx_auditd_menu|secx_badge_audit" \
    "rkhunter (rootkit scan)|On-demand scan. No cron job is created|secx_rkh_menu|secx_badge_rkh"
}

# ---------- score ----------
sec_add() { SEC_ROWS+=("$1|$2|$3|${4:-}"); }
sec_sshd_val() { sshd -T 2>/dev/null | awk -v k="$1" '$1==k {print $2; exit}'; }
sec_chk_ssh_root() {
  command -v sshd >/dev/null 2>&1 || { sec_add 15 skip "sshd not installed" ""; return; }
  local v; v=$(sec_sshd_val permitrootlogin)
  case $v in
    no|prohibit-password|without-password) sec_add 15 ok "Root cannot log in with a password ($v)" "" ;;
    yes) sec_add 15 bad "Root may log in with a password" "Security › SSH & Fail2ban › root keys-only" ;;
    *)   sec_add 15 skip "Could not read the SSH settings" "" ;;
  esac
}
sec_chk_ssh_pass() {
  command -v sshd >/dev/null 2>&1 || { sec_add 15 skip "sshd not installed" ""; return; }
  local v; v=$(sec_sshd_val passwordauthentication)
  case $v in
    no)  sec_add 15 ok "SSH password login is off (keys only)" "" ;;
    yes) sec_add 15 bad "SSH accepts passwords (brute-force target)" "Add your key first, then Security › SSH & Fail2ban › key-only login" ;;
    *)   sec_add 15 skip "Could not read the SSH settings" "" ;;
  esac
}
sec_chk_ufw() {
  if [[ $PM != apt ]]; then sec_add 15 skip "UFW is managed on Debian/Ubuntu only" ""; return; fi
  if ufw_is_active; then sec_add 15 ok "Firewall (UFW) is active" ""
  else sec_add 15 bad "No active firewall" "Security › Firewall (UFW)"; fi
}
sec_chk_f2b() {
  if command -v fail2ban-client >/dev/null 2>&1 && fail2ban-client ping >/dev/null 2>&1; then sec_add 10 ok "Fail2ban is running" ""
  else sec_add 10 bad "Fail2ban is not running (nobody bans brute-force attempts)" "Security › SSH & Fail2ban"; fi
}
sec_chk_sudo_user() {
  local g m; g=$(sx_sudo_group 2>/dev/null || echo sudo)
  m=$(getent group "$g" 2>/dev/null | cut -d: -f4 | tr ',' '\n' | grep -vx root | grep . | head -n 1)
  if [[ -n $m ]]; then sec_add 5 ok "A non-root administrator exists ($m)" ""
  else sec_add 5 warn "Only root is used for administration" "System › System tools › Administrator (sudo) user"; fi
}
sec_chk_autoup() {
  if [[ $PM != apt ]]; then sec_add 10 skip "Unattended security updates: Debian/Ubuntu only" ""; return; fi
  if sx_autoup_on; then sec_add 10 ok "OS security updates install automatically" ""
  else sec_add 10 warn "OS security patches are not installed automatically" "System › System tools › OS security updates"; fi
}
# docker-published ports on all interfaces: "name|0.0.0.0:8443->443/tcp"
sec_docker_public() {
  command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1 || return 0
  docker ps --format '{{.Names}}|{{.Ports}}' 2>/dev/null | while IFS='|' read -r n p; do
    tr ',' '\n' <<< "$p" | sed 's/^ *//' | grep -E '^(0\.0\.0\.0|\[::\]|:::)' | sed "s/^/$n|/"
  done
}
sec_docker_closed() { grep -q 'ufw-docker-logging-deny' "${FW_AFTER_RULES:-/etc/ufw/after.rules}" 2>/dev/null; }
sec_chk_docker_exposure() {
  local n; n=$(sec_docker_public | wc -l)
  if (( n == 0 )); then sec_add 10 ok "No Docker container publishes a port to the whole internet" ""
  elif ufw_is_active && sec_docker_closed; then sec_add 10 ok "$n Docker port(s) published, UFW controls them (DOCKER-USER rules active)" ""
  else sec_add 10 bad "$n Docker port(s) are published and Docker bypasses UFW for them" "Security › Firewall › close the Docker bypass (or bind them to 127.0.0.1)"; fi
}
sec_chk_backups() {
  local m; m=$(bk_cfg sched_mode off)
  if [[ $m != off ]] && bk_encrypting; then sec_add 10 ok "Scheduled, encrypted backups ($(bk_sched_text))" ""
  elif [[ $m != off ]]; then sec_add 10 warn "Backups are scheduled but NOT encrypted" "Backup › Settings › Encryption"
  else sec_add 10 bad "No scheduled backups" "Backup › Schedule"; fi
}
sec_chk_ntp() {
  if sx_ntp_on; then sec_add 5 ok "Clock is synchronised (NTP)" ""
  else sec_add 5 warn "The clock is not synchronised" "System › System tools › Timezone & time sync"; fi
}
sec_chk_auditd() {
  if systemctl is-active auditd >/dev/null 2>&1 && [[ -f $SEC_AUDIT_RULES ]]; then sec_add 5 ok "auditd records sensitive file changes" ""
  else sec_add 5 warn "auditd is not set up (optional)" "Security › Audit & extra tools › auditd"; fi
}
sec_chk_rkhunter() {
  if command -v rkhunter >/dev/null 2>&1; then sec_add 5 ok "rkhunter is installed" ""
  else sec_add 5 warn "No rootkit scanner installed (optional)" "Security › Audit & extra tools › rkhunter"; fi
}
sec_chk_reboot() {
  if [[ -f /var/run/reboot-required ]]; then sec_add 5 warn "A reboot is pending (kernel/library updates not active yet)" "Reboot when you can"
  else sec_add 5 ok "No reboot pending" ""; fi
}
sec_compute() {   # fills SEC_ROWS, SEC_SCORE, SEC_GRADE
  SEC_ROWS=(); local c w s t h total=0 got=0 row
  for c in "${SEC_CHECKS[@]}"; do declare -F "sec_chk_$c" >/dev/null && "sec_chk_$c"; done
  for row in "${SEC_ROWS[@]}"; do
    IFS='|' read -r w s t h <<< "$row"
    [[ $s == skip ]] && continue
    total=$(( total + w ))
    case $s in ok) got=$(( got + w )) ;; warn) got=$(( got + w / 2 )) ;; esac
  done
  if (( total == 0 )); then SEC_SCORE=0; else SEC_SCORE=$(( got * 100 / total )); fi
  if   (( SEC_SCORE >= 90 )); then SEC_GRADE=A
  elif (( SEC_SCORE >= 75 )); then SEC_GRADE=B
  elif (( SEC_SCORE >= 55 )); then SEC_GRADE=C
  elif (( SEC_SCORE >= 35 )); then SEC_GRADE=D
  else SEC_GRADE=E; fi
}
secx_badge() {   # shows the result of the last score run (computing it here would slow every redraw)
  local sc gr t; sc=$(cfg_get "$SS_STATE/security.state" score); gr=$(cfg_get "$SS_STATE/security.state" grade); t=$(cfg_get "$SS_STATE/security.state" time)
  [[ -n $sc ]] || { printf '%s○ not scored yet' "$GRY"; return; }
  local c=$GRN; (( sc < 75 )) && c=$YEL; (( sc < 55 )) && c=$RED
  printf '%s● %s/100 (%s)' "$c" "$sc" "$gr"
}
task_sec_score() {
  section "Security score"
  sec_compute
  local row w s t h n_bad=0
  for row in "${SEC_ROWS[@]}"; do
    IFS='|' read -r w s t h <<< "$row"
    case $s in
      ok)   printf '  %s✔%s %s\n' "$GRN" "$RST" "$t" ;;
      warn) printf '  %s!%s %s\n' "$YEL" "$RST" "$t"; [[ -n $h ]] && printf '      %s→ %s%s\n' "$GRY" "$h" "$RST" ;;
      bad)  printf '  %s✘%s %s\n' "$RED" "$RST" "$t"; [[ -n $h ]] && printf '      %s→ %s%s\n' "$GRY" "$h" "$RST"; n_bad=$(( n_bad + 1 )) ;;
      skip) printf '  %s–%s %s%s%s\n' "$GRY" "$RST" "$GRY" "$t" "$RST" ;;
    esac
  done
  echo
  printf '  %sScore: %s%d / 100%s  (grade %s)\n' "$BOLD" "$([[ $SEC_SCORE -ge 75 ]] && echo "$GRN" || echo "$YEL")" "$SEC_SCORE" "$RST" "$SEC_GRADE"
  info "A guide, not a certificate: it checks the common mistakes on a Remnawave server."
  ss_dirs 2>/dev/null || true
  cfg_set "$SS_STATE/security.state" score "$SEC_SCORE"; cfg_set "$SS_STATE/security.state" grade "$SEC_GRADE"; cfg_set "$SS_STATE/security.state" time "$(date +%s)"
}
cli_security_score() { task_sec_score; }

# ---------- exposure report ----------
# prints "proto|addr|port|process" for every listening socket
sec_listeners() {
  ss -H -tulnp 2>/dev/null | awk '{
    proto=$1; local=$5; proc=""
    for (i=6;i<=NF;i++) if ($i ~ /^users:/) proc=$i
    n=split(local, a, ":"); port=a[n]; addr=substr(local, 1, length(local)-length(port)-1)
    gsub(/^\[|\]$/, "", addr)
    p=""; if (match(proc, /\(\("[^"]+"/)) p=substr(proc, RSTART+3, RLENGTH-4)
    print proto "|" addr "|" port "|" p
  }'
}
sec_ufw_allowed() {   # prints "port/proto" lines UFW allows (any source)
  ufw_is_active || return 0
  ufw status 2>/dev/null | awk '$2=="ALLOW" || $2=="LIMIT" || ($2=="ALLOW" && $3=="IN") {print $1}' | grep -E '^[0-9]+(/(tcp|udp))?$' | sort -u
}
task_sec_exposure() {
  section "Exposure report"
  command -v ss >/dev/null 2>&1 || { err "The 'ss' tool is missing (package iproute2)."; return 1; }
  local allowed=" " a ufw=0 closed=0 pub=0 open=0 proto addr port proc verdict color
  ufw_is_active && ufw=1
  sec_docker_closed && closed=1
  while IFS= read -r a; do [[ -n $a ]] && allowed+="$a "; done < <(sec_ufw_allowed)
  (( ufw )) && info "UFW is active." || warn "UFW is NOT active: every public port below is reachable."
  printf '\n  %s%-6s %-22s %-7s %-16s %s%s\n' "$GRY" PROTO ADDRESS PORT PROCESS VERDICT "$RST"
  while IFS='|' read -r proto addr port proc; do
    [[ -n $port ]] || continue
    proto=${proto%%6}
    case $addr in
      127.*|::1) verdict="local only"; color=$GRN ;;
      *)
        pub=$(( pub + 1 ))
        if [[ $proc == docker-proxy ]]; then
          if (( ufw && closed )); then verdict="Docker port, controlled by UFW route rules"; color=$YEL
          else verdict="OPEN: Docker bypasses UFW"; color=$RED; open=$(( open + 1 )); fi
        elif (( ! ufw )); then verdict="OPEN (no firewall)"; color=$RED; open=$(( open + 1 ))
        elif [[ $allowed == *" $port/$proto "* || $allowed == *" $port "* ]]; then verdict="open (allowed by UFW)"; color=$YEL
        else verdict="blocked by UFW"; color=$GRN; fi ;;
    esac
    printf '  %-6s %-22s %-7s %-16s %s%s%s\n' "$proto" "${addr:0:22}" "$port" "${proc:--}" "$color" "$verdict" "$RST"
  done < <(sec_listeners | sort -t'|' -k3,3n -u)
  echo
  if (( open > 0 )); then warn "$open public port(s) are reachable from the internet without a firewall rule."; info "Fix: Security › Firewall (UFW), and close the Docker bypass there."
  else ok "No port is exposed by accident."; fi
  info "\"open (allowed by UFW)\" ports are the ones you opened on purpose (SSH, 443, node port...). Check that each one is expected."
}
cli_exposure() { task_sec_exposure; }

# ---------- auditd ----------
secx_badge_audit() { if systemctl is-active auditd >/dev/null 2>&1 && [[ -f $SEC_AUDIT_RULES ]]; then printf '%s● recording' "$GRN"; elif [[ -f $SEC_AUDIT_RULES ]]; then printf '%s● rules written' "$YEL"; else printf '%s○ off' "$GRY"; fi; }
sec_audit_rules() {
  cat <<EOF
# Written by Server Setup Toolkit: watch sensitive files (w = write, a = attribute change)
-w /etc/passwd -p wa -k identity
-w /etc/shadow -p wa -k identity
-w /etc/group -p wa -k identity
-w /etc/sudoers -p wa -k sudoers
-w /etc/sudoers.d/ -p wa -k sudoers
-w /etc/ssh/sshd_config -p wa -k sshd
-w /etc/ssh/sshd_config.d/ -p wa -k sshd
-w /root/.ssh/ -p wa -k rootssh
-w /etc/docker/daemon.json -p wa -k docker
-w ${RW_DIR:-/opt/remnawave}/.env -p wa -k remnawave
-w /etc/ufw/ -p wa -k firewall
-w /etc/crontab -p wa -k cron
-w /etc/cron.d/ -p wa -k cron
-w /var/spool/cron/ -p wa -k cron
EOF
}
sec_step_audit_rules() {
  mkdir -p "$(dirname "$SEC_AUDIT_RULES")"; sec_audit_rules > "$SEC_AUDIT_RULES"
  if command -v augenrules >/dev/null 2>&1; then augenrules --load >/dev/null 2>&1 || true; fi
}
sec_step_audit_enable() { systemctl enable --now auditd; }
task_auditd_on() {
  section "auditd"
  info "Records WHO changed users, sudo, SSH, firewall, Docker and panel settings. Read it with: ausearch -k identity"
  [[ $PM == apt || $PM == dnf || $PM == yum ]] || { err "No supported package manager."; return 1; }
  confirm "Install auditd and write the rules?" 0 || return 1
  steps_begin 3
  run "Installing auditd"           pm_install auditd         || { finish 1; return 1; }
  run "Writing the watch rules"     sec_step_audit_rules      || { finish 1; return 1; }
  run "Enabling the audit service"  sec_step_audit_enable     || { finish 1; return 1; }
  finish 0
}
task_auditd_report() {
  section "auditd · today"
  command -v aureport >/dev/null 2>&1 || { err "auditd is not installed."; return 1; }
  aureport -k --summary -ts today 2>/dev/null | sed 's/^/  /'
  info "Details of one key:  ausearch -k identity -ts today -i"
}
task_auditd_off() {
  section "auditd"
  confirm "Stop auditd and remove the rules written by this tool?" || return 1
  systemctl disable --now auditd >/dev/null 2>&1 || true
  rm -f "$SEC_AUDIT_RULES"; command -v augenrules >/dev/null 2>&1 && augenrules --load >/dev/null 2>&1
  ok "Removed (the package stays installed)."
}
secx_auditd_menu() {
  sub_menu "Security › auditd" \
    "Turn on|Install auditd, write rules, start recording|task_auditd_on|secx_badge_audit" \
    "Summary of today|How many events per rule key|task_auditd_report" \
    "Turn off|Stop recording and remove our rules|task_auditd_off"
}

# ---------- rkhunter ----------
secx_badge_rkh() { if command -v rkhunter >/dev/null 2>&1; then printf '%s● installed' "$GRN"; else printf '%s○ not installed' "$GRY"; fi; }
sec_step_rkh_conf() {   # no automatic runs: this tool scans only when asked
  local f="$SS_ROOT/etc/default/rkhunter"
  [[ -f $f ]] || return 0
  sed -i 's/^CRON_DAILY_RUN=.*/CRON_DAILY_RUN="false"/; s/^CRON_DB_UPDATE=.*/CRON_DB_UPDATE="false"/' "$f"
}
sec_step_rkh_base() { rkhunter --propupd >/dev/null 2>&1; }
task_rkh_install() {
  section "rkhunter"
  need_debian_family "rkhunter" || return 1
  info "Scans for known rootkits, suspicious files and changed system binaries. It runs only when YOU start it."
  confirm "Install rkhunter and record the current system as the baseline?" 0 || return 1
  steps_begin 3
  run "Installing rkhunter"                    pm_install rkhunter    || { finish 1; return 1; }
  run "Turning off its automatic cron runs"    sec_step_rkh_conf      || { finish 1; return 1; }
  run "Recording the baseline (file hashes)"   sec_step_rkh_base      || { finish 1; return 1; }
  finish 0
}
task_rkh_scan() {
  section "rkhunter scan"
  command -v rkhunter >/dev/null 2>&1 || { err "rkhunter is not installed."; return 1; }
  info "This takes a minute or two..."
  local tmp rc=0; tmp=$(mktemp)
  rkhunter --check --sk --nocolors --rwo > "$tmp" 2>&1 || rc=$?
  if [[ -s $tmp ]]; then
    warn "rkhunter reported the following (some are normal on a fresh server, e.g. a SSH root setting):"
    sed 's/^/    /' "$tmp"
  else ok "No warnings."; fi
  rm -f "$tmp"
  info "Full details: /var/log/rkhunter.log"
  return 0
}
task_rkh_baseline() {
  section "rkhunter baseline"
  command -v rkhunter >/dev/null 2>&1 || { err "rkhunter is not installed."; return 1; }
  warn "Only do this after YOU changed the system on purpose (updates, new packages). Otherwise a real change would be accepted as normal."
  confirm "Record the current state as the new baseline?" || return 1
  steps_begin 1; run "Recording the baseline" sec_step_rkh_base; finish $?
}
secx_rkh_menu() {
  sub_menu "Security › rkhunter" \
    "Install & set baseline|Installs it without any automatic scans|task_rkh_install|secx_badge_rkh" \
    "Run a scan now|Shows only the warnings|task_rkh_scan" \
    "Update the baseline|After deliberate system changes|task_rkh_baseline"
}

register_cli --security-score cli_security_score "security score with a fix for every finding"
register_cli --exposure       cli_exposure       "which ports are really reachable from the internet"
#<<END:secx>>

#<<MODULE:gfx>>
# ============================================================
#  GRAPHICS · key reader with mouse, alternate screen, flicker-free frames, light/dark,
#             ASCII fallback, scrollable pager, live log view, toasts, narrow tab bar
#  Settings live in the per-user ui.conf ($UI_CONF): theme, bg, ascii, mouse, altscreen.
#  Nothing here needs a mouse or a modern terminal: every feature degrades to the plain keyboard UI.
# ============================================================
UI_LIGHT=0; UI_ALT=0; UI_ALT_WANT=0; UI_MOUSE_WANT=0; UI_MOUSE_ON=0; UI_SYNC=0
UI_KEY=""; UI_MB=0; UI_MX=0; UI_MY=0; UI_MPRESS=0; UI_CROW=0
UI_TOAST_MSG=""; UI_TOAST_KIND=ok

# ---------- ui.conf (tiny key=value file, edited atomically) ----------
ui_conf_get() { local v=""; [[ -r $UI_CONF ]] && v=$(sed -n "s/^$1=\(.*\)\$/\1/p" "$UI_CONF" | tail -n 1); printf '%s' "${v:-${2:-}}"; }
ui_conf_set() {   # key value
  local tmp; mkdir -p "$(dirname "$UI_CONF")" 2>/dev/null || return 1
  tmp=$(mktemp "$UI_CONF.XXXXXX" 2>/dev/null) || return 1
  { [[ -r $UI_CONF ]] && grep -v "^$1=" "$UI_CONF"; printf '%s=%s\n' "$1" "$2"; } > "$tmp" 2>/dev/null
  mv -f "$tmp" "$UI_CONF"
}
ui_is_tty() { [[ -t 0 && -t 1 ]]; }
ui_fancy_term() { [[ ${TERM:-} != linux && ${TERM:-} != dumb && -n ${TERM:-} ]]; }

# ---------- key reader ----------
# ui_readkey [timeout]  ->  rc 0 key in $UI_KEY · rc 1 timeout · rc 2 end of input
# UI_KEY is one of UP DOWN LEFT RIGHT HOME END PGUP PGDN TAB BTAB ENTER ESC MOUSE, or the typed character.
ui_readkey() {
  local k c rest rc
  IFS= read -rsn1 ${1:+-t "$1"} k; rc=$?
  if (( rc != 0 )); then (( rc > 128 )) && return 1; return 2; fi
  if [[ $k == $'\e' ]]; then
    if ! IFS= read -rsn1 -t 0.05 c; then UI_KEY=ESC; return 0; fi
    rest=$c
    if [[ $c == '[' || $c == 'O' ]]; then
      while IFS= read -rsn1 -t 0.05 c; do rest+=$c; [[ $c == [A-Za-z~] ]] && break; done
    fi
    case $rest in
      '[A'|OA) UI_KEY=UP ;;   '[B'|OB) UI_KEY=DOWN ;;  '[C'|OC) UI_KEY=RIGHT ;; '[D'|OD) UI_KEY=LEFT ;;
      '[H'|OH|'[1~') UI_KEY=HOME ;; '[F'|OF|'[4~') UI_KEY=END ;;
      '[5~') UI_KEY=PGUP ;;   '[6~') UI_KEY=PGDN ;;    '[Z') UI_KEY=BTAB ;;
      '[<'*[Mm])
        local body=${rest#'[<'}; UI_MPRESS=0; [[ $body == *M ]] && UI_MPRESS=1
        body=${body%[Mm]}; IFS=';' read -r UI_MB UI_MX UI_MY <<< "$body"
        [[ $UI_MB =~ ^[0-9]+$ && $UI_MX =~ ^[0-9]+$ && $UI_MY =~ ^[0-9]+$ ]] || { UI_KEY=IGNORE; return 0; }
        UI_KEY=MOUSE ;;
      *) UI_KEY=IGNORE ;;
    esac
    return 0
  fi
  case $k in
    ''|$'\n'|$'\r') UI_KEY=ENTER ;;
    $'\t') UI_KEY=TAB ;;
    *) UI_KEY=$k ;;
  esac
  return 0
}

# ---------- mouse (only while a menu is on screen, so clicks never leak into prompts) ----------
ui_mouse_on()  { (( UI_MOUSE_WANT )) && ui_is_tty && { printf '\e[?1000h\e[?1006h'; UI_MOUSE_ON=1; }; return 0; }
ui_mouse_off() {
  if (( UI_MOUSE_ON )); then
    printf '\e[?1000l\e[?1006l'; UI_MOUSE_ON=0
    if [[ -t 0 ]]; then local _x; while IFS= read -rsn1 -t 0.02 _x; do :; done; fi   # drop clicks that are still queued
  fi
  return 0
}
# ui_cursor_row -> UI_CROW (row of the cursor, 1-based; 0 when the terminal does not answer)
ui_cursor_row() {
  UI_CROW=0; ui_is_tty || return 0
  local buf=""
  printf '\e[6n'
  IFS= read -rsd R -t 0.3 buf || return 0
  [[ $buf =~ \[([0-9]+)\;([0-9]+)$ ]] && UI_CROW=${BASH_REMATCH[1]}
  return 0
}

# ---------- frames, alternate screen ----------
ui_sync_on()  { (( UI_SYNC )) && printf '\e[?2026h'; return 0; }
ui_sync_off() { (( UI_SYNC )) && printf '\e[?2026l'; return 0; }
ui_alt_on()   { (( UI_ALT_WANT && ! UI_ALT )) && ui_is_tty && { printf '\e[?1049h\e[H\e[2J'; UI_ALT=1; }; return 0; }
ui_alt_off()  { (( UI_ALT )) && { printf '\e[?1049l'; UI_ALT=0; }; return 0; }
ui_teardown() {
  ui_mouse_off
  if ui_is_tty; then printf '\e[?2026l'; fi
  ui_alt_off
  if [[ -t 1 ]]; then printf '\e[?25h'; fi
  return 0
}

# ---------- light / dark ----------
ui_bg_apply() {   # light | dark
  (( UI_COLOR )) || return 0
  if [[ $1 == light ]]; then
    UI_LIGHT=1
    RED=$'\e[38;5;160m'; GRN=$'\e[38;5;28m'; YEL=$'\e[38;5;130m'; BLU=$'\e[38;5;25m'
    GRY=$'\e[38;5;242m'; WHT=$'\e[38;5;233m'; LGRY=$'\e[38;5;238m'; DGRY=$'\e[38;5;250m'
    SELBG=$'\e[48;5;254m'
  else
    UI_LIGHT=0
    RED=$'\e[38;5;203m'; GRN=$'\e[38;5;114m'; YEL=$'\e[38;5;221m'; BLU=$'\e[38;5;75m'
    GRY=$'\e[38;5;245m'; WHT=$'\e[38;5;255m'; LGRY=$'\e[38;5;250m'; DGRY=$'\e[38;5;238m'
    SELBG=$'\e[48;5;236m'
  fi
  ui_theme_apply "$UI_THEME"
}
# asks the terminal for its background colour (OSC 11). prints light | dark | "" (no answer)
ui_bg_query() {
  [[ -t 0 ]] && ui_fancy_term || return 0   # runs inside $(...): stdout is a pipe, so test stdin only
  local resp="" c
  printf '\e]11;?\a' > /dev/tty 2>/dev/null || printf '\e]11;?\a' >&2
  while IFS= read -rsn1 -t 0.25 c; do resp+=$c; [[ $c == $'\a' || $resp == *$'\e\\' ]] && break; done
  [[ $resp =~ rgb:([0-9a-fA-F]+)/([0-9a-fA-F]+)/([0-9a-fA-F]+) ]] || return 0
  local r=${BASH_REMATCH[1]} g=${BASH_REMATCH[2]} b=${BASH_REMATCH[3]}
  r=$(( 16#${r:0:2} )); g=$(( 16#${g:0:2} )); b=$(( 16#${b:0:2} ))
  if (( (299 * r + 587 * g + 114 * b) / 1000 > 140 )); then echo light; else echo dark; fi
}
ui_bg_setting() { local v=${SERVER_SETUP_BG:-}; [[ -n $v ]] || v=$(ui_conf_get bg auto); case $v in light|dark|auto) echo "$v" ;; *) echo auto ;; esac; }

# ---------- one-time setup for the interactive screen ----------
ui_gfx_init() {
  ui_is_tty || return 0
  local v
  UI_SYNC=0;       ui_fancy_term && UI_SYNC=1
  UI_ALT_WANT=0;   ui_fancy_term && [[ $(ui_conf_get altscreen on) == on ]] && UI_ALT_WANT=1
  UI_MOUSE_WANT=0; ui_fancy_term && [[ $(ui_conf_get mouse on) == on ]] && UI_MOUSE_WANT=1
  v=$(ui_bg_setting)
  [[ $v == auto ]] && v=$(ui_bg_query)
  [[ $v == light ]] && ui_bg_apply light
  return 0
}

# ---------- ASCII fallback: run a transliterated copy of this script ----------
ui_ascii_wanted() {
  [[ -n ${SERVER_SETUP_ASCII_DONE:-} ]] && return 1
  case ${SERVER_SETUP_ASCII:-} in 1) return 0 ;; 0) return 1 ;; esac
  [[ ${TERM:-} == linux ]] && return 0
  [[ $(ui_conf_get ascii off) == on ]]
}
ui_ascii_filter() {   # stdin -> stdout, every symbol replaced by one ASCII character
  sed -e 's/·/./g; s/›/>/g; s/●/*/g; s/→/>/g; s/○/o/g; s/─/-/g; s/✔/+/g; s/↑/^/g; s/↓/v/g; s/━/=/g; s/✘/x/g' \
      -e 's/←/</g; s/…/./g; s/↳/>/g; s/│/|/g; s/▌/|/g; s/❯/>/g; s/–/-/g; s/◆/*/g; s/⏎/</g; s/[╭╮╰╯├┤]/+/g' \
      -e 's/◉/*/g; s/—/-/g; s/⚠/!/g; s/⏳/~/g; s/⛔/x/g; s/◂/</g; s/▸/>/g; s/•/*/g; s/□/?/g' \
      -e 's/[▏▎▍▋▊▉█▓]/#/g; s/▒/=/g; s/░/-/g; s/🔴/!/g; s/🟢/+/g; s/🔔/*/g' \
      -e 's/╸/-/g' \
      -e 's/[▁▂]/_/g; s/[▃▄]/-/g; s/[▅▆]/=/g; s/▇/#/g' \
      -e 's/⠋/|/g; s/⠙/\//g; s/⠹/-/g; s/⠸/\\/g; s/⠼/|/g; s/⠴/\//g; s/⠦/-/g; s/⠧/\\/g; s/⠇/|/g; s/⠏/\//g'
}
ui_ascii_reexec() {   # call before the menu starts; never returns when it re-executes
  ui_ascii_wanted || return 0
  local tmp; tmp=$(mktemp /tmp/server-setup-ascii.XXXXXX) || return 0
  if ui_ascii_filter < "$SS_SELF" > "$tmp" && bash -n "$tmp" 2>/dev/null; then
    SERVER_SETUP_ORIG="$SS_SELF" SERVER_SETUP_ASCII_DONE=1 SERVER_SETUP_CLEAN="$tmp" exec bash "$tmp" "$@"
  fi
  rm -f "$tmp"; return 0
}

# ---------- toast (one line above the menu after a task) ----------
ui_toast() { UI_TOAST_KIND=$1; UI_TOAST_MSG=$2; }
ui_toast_show() {
  [[ -n $UI_TOAST_MSG ]] || return 0
  case $UI_TOAST_KIND in
    ok)   printf '  %s✔ %s%s\n' "$GRN" "$UI_TOAST_MSG" "$RST" ;;
    warn) printf '  %s! %s%s\n' "$YEL" "$UI_TOAST_MSG" "$RST" ;;
    *)    printf '  %s› %s%s\n' "$GRY" "$UI_TOAST_MSG" "$RST" ;;
  esac
  UI_TOAST_MSG=""
}

# ---------- pager ----------
# ui_view_file TITLE FILE [top|bottom]   scrollable viewer (keys, PgUp/PgDn, wheel); plain cat without a terminal
ui_view_file() {
  local title=$1 file=$2 start=${3:-bottom}
  if ! ui_is_tty; then cat "$file"; return 0; fi
  local -a L=(); mapfile -t L < <(sed -e 's/\x1b\[[0-9;?]*[A-Za-z]//g' -e 's/\r//g' "$file")
  local n=${#L[@]} rows cols top=0 body i end resized rc txt tt
  UI_LAST_SIZE="$(term_cols)x$(term_rows)"
  printf '\e[?1049h\e[?25l'; ui_mouse_on
  rows=$(term_rows); cols=$(term_cols); body=$(( rows - 2 )); (( body < 3 )) && body=3
  [[ $start == bottom ]] && top=$(( n - body )); (( top < 0 )) && top=0
  while :; do
    rows=$(term_rows); cols=$(term_cols); body=$(( rows - 2 )); (( body < 3 )) && body=3
    (( top > n - body )) && top=$(( n - body )); (( top < 0 )) && top=0
    end=$(( top + body )); (( end > n )) && end=$n
    ui_sync_on
    tt=${title:0:cols-2}; printf '\e[H\e[7m %s%*s\e[0m\n' "$tt" $(( cols - 1 - ${#tt} )) ''
    for (( i = top; i < top + body; i++ )); do
      if (( i < n )); then printf '\e[K%s\n' "${L[i]:0:cols-1}"; else printf '\e[K\n'; fi
    done
    txt="lines $(( n ? top + 1 : 0 ))-$end of $n   ↑↓ PgUp PgDn g G · wheel · q close"
    txt=${txt:0:cols-2}; printf '\e[7m %s%*s\e[0m\e[K' "$txt" $(( cols - 1 - ${#txt} )) ''
    ui_sync_off
    resized=0
    while :; do
      ui_readkey 0.4; rc=$?
      (( rc == 0 )) && break
      (( rc == 2 )) && { UI_KEY=q; break; }
      if ui_size_changed; then resized=1; break; fi
    done
    (( resized )) && { printf '\e[2J'; continue; }
    case $UI_KEY in
      UP|k) (( top > 0 )) && top=$(( top - 1 )) ;;
      DOWN|j|ENTER) top=$(( top + 1 )) ;;
      PGUP|b) top=$(( top - body + 1 )) ;;
      PGDN|' '|f) top=$(( top + body - 1 )) ;;
      HOME|g) top=0 ;;
      END|G) top=$(( n - body )) ;;
      MOUSE) if (( UI_MPRESS )); then case $UI_MB in 64) top=$(( top - 3 )) ;; 65) top=$(( top + 3 )) ;; esac; fi ;;
      q|Q|ESC) break ;;
    esac
  done
  ui_mouse_off; printf '\e[?25h\e[?1049l'
  return 0
}
# ui_follow TITLE CMD...   live output (like tail -f); q or Esc stops it
ui_follow() {
  local title=$1; shift
  if ! ui_is_tty; then "$@"; return; fi
  local tmp pid rows cols body i n frozen=0 last=-1 size rc tt; local -a lines=()
  tmp=$(mktemp) || return 1
  "$@" > "$tmp" 2>&1 &
  pid=$!
  UI_LAST_SIZE="$(term_cols)x$(term_rows)"
  printf '\e[?1049h\e[?25l'
  while :; do
    rows=$(term_rows); cols=$(term_cols); body=$(( rows - 2 )); (( body < 3 )) && body=3
    size=$(stat -c %s "$tmp" 2>/dev/null || echo 0)
    if (( ! frozen )) && [[ $size != "$last" ]]; then
      last=$size
      mapfile -t lines < <(tail -n "$body" "$tmp" | sed -e 's/\x1b\[[0-9;?]*[A-Za-z]//g' -e 's/\r//g')
      ui_sync_on
      tt=${title:0:cols-2}; printf '\e[H\e[7m %s%*s\e[0m\n' "$tt" $(( cols - 1 - ${#tt} )) ''
      n=${#lines[@]}
      for (( i = 0; i < body; i++ )); do tt=${lines[i]-}; printf '\e[K%s\n' "${tt:0:cols-1}"; done
      printf '\e[7m live%s · Space freeze · q close\e[0m\e[K' "$(kill -0 "$pid" 2>/dev/null || echo ' (ended)')"
      ui_sync_off
    fi
    ui_readkey 0.4; rc=$?
    case $rc in 2) break ;; 1) ui_size_changed && { printf '\e[2J'; last=-1; } ;; 0)
      case $UI_KEY in q|Q|ESC) break ;; ' ') frozen=$(( 1 - frozen )); last=-1 ;; esac ;;
    esac
  done
  kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null; rm -f "$tmp"
  printf '\e[?25h\e[?1049l'
  return 0
}

# ---------- tab bar that fits any width ----------
declare -ga TM_X0=() TM_X1=()
TM_BAR=""; TM_ACT_START=0; TM_ACT_WID=0; TM_LEVEL=0
tm_lab() {   # index level  (levels: 0 full · 1 no dots · 2 four letters · 3 three letters · 4 active tab only)
  local j=$1 lvl=$2 name=${_TMT[j]}
  if (( j == TM_TAB )); then
    if (( lvl <= 2 )); then printf ' %s%s ' "$name" "${TM_TABEXTRA[j]:+ ${TM_TABEXTRA[j]}}"; else printf ' %s ' "$name"; fi; return
  fi
  case $lvl in
    0) printf ' %s%s ' "$name" "${TM_TABEXTRA[j]:+ ${TM_TABEXTRA[j]}}" ;;
    1) printf ' %s ' "$name" ;;
    2) printf ' %s ' "${name:0:4}" ;;
    3) printf ' %s ' "${name:0:3}" ;;
    *) printf '' ;;
  esac
}
tm_bar() {   # tabs-array-name -> TM_BAR, TM_X0/TM_X1 (screen columns), TM_ACT_START/WID
  local -n _TMT=$1
  local nt=${#_TMT[@]} avail=$(( $(term_cols) - 1 )) lvl j lab total
  for (( lvl = 0; lvl <= 4; lvl++ )); do
    total=2
    for (( j = 0; j < nt; j++ )); do lab=$(tm_lab "$j" "$lvl"); [[ -n $lab ]] && total=$(( total + $(vlen "$lab") + 1 )); done
    (( total <= avail )) && break
  done
  TM_BAR="  "; TM_X0=(); TM_X1=(); local col=3 wv
  for (( j = 0; j < nt; j++ )); do
    lab=$(tm_lab "$j" "$lvl")
    if [[ -z $lab ]]; then TM_X0[j]=0; TM_X1[j]=0; continue; fi
    wv=$(vlen "$lab")
    TM_X0[j]=$col; TM_X1[j]=$(( col + wv - 1 ))
    if (( j == TM_TAB )); then
      TM_ACT_START=$(( col - 3 )); TM_ACT_WID=$wv
      if (( lvl <= 2 )); then TM_BAR+="${SELBG}${BOLD}${WHT} ${_TMT[j]}${RST}${SELBG}${TM_TABEXTRA[j]:+ ${TM_TABEXTRA[j]//${RST}/${RST}${SELBG}}} ${RST}"
      else TM_BAR+="${SELBG}${BOLD}${WHT}${lab}${RST}"; fi
    else
      TM_BAR+="${GRY}${lab}${RST}"
    fi
    TM_BAR+=" "; col=$(( col + wv + 1 ))
  done
  TM_LEVEL=$lvl
}

# ---------- final summary page ----------
full_summary() {   # rc
  local rc=$1 W; W=$(ui_width)
  echo
  printf '  %s╭%s╮%s\n' "$DGRY" "$(rep '─' $(( W - 2 )))" "$RST"
  local line
  box() { printf '  %s│%s %-*s %s│%s\n' "$DGRY" "$RST" $(( W - 4 )) "$1" "$DGRY" "$RST"; }
  if (( rc == 0 )); then box "${GRN}${BOLD}✔ Setup finished${RST}"; else box "${RED}${BOLD}✘ Setup stopped${RST}"; fi
  box ""
  local os="${OS_PRETTY:-$(. /etc/os-release 2>/dev/null; echo "${PRETTY_NAME:-unknown}")}"
  box "System   $os"
  command -v docker >/dev/null 2>&1 && box "Docker   $(docker --version 2>/dev/null | sed 's/Docker version //; s/,.*//')   ·   compose $(docker compose version --short 2>/dev/null)"
  box "Log      $LOG"
  [[ -f /var/run/reboot-required ]] && box "${YEL}A reboot is needed to finish the updates.${RST}"
  box ""
  if (( rc == 0 )); then
    box "${BOLD}Next${RST}"
    box "  1  Remnawave › Panel          install the panel"
    box "  2  Security › Firewall (UFW)  then SSH & Fail2ban"
    box "  3  Backup › Schedule          protect what you build"
  else
    box "Open More › View log to see what failed, then run it again."
  fi
  printf '  %s╰%s╯%s\n' "$DGRY" "$(rep '─' $(( W - 2 )))" "$RST"
}

# ---------- display settings ----------
task_display() {
  while true; do
    banner compact
    menu_title "More › Display settings"
    local bg asc mouse alt
    bg=$(ui_bg_setting); asc=$(ui_conf_get ascii off); mouse=$(ui_conf_get mouse on); alt=$(ui_conf_get altscreen on)
    local -a items=("Theme: Ocean" "Theme: Emerald" "Theme: Sunset" "Theme: Mono (greyscale)" "Background: ${bg}" "Symbols: $([[ $asc == on ]] && echo ASCII || echo Unicode)" "Mouse: ${mouse}" "Alternate screen: ${alt}" "Glyph test & font tips" "Back")
    local -a descs=("Cyan to violet (default)" "Green to blue" "Amber to pink" "No colour accents, easiest on the eyes"
                    "Cycle auto / light / dark. Auto asks your terminal for its background colour"
                    "ASCII for the Linux console and old fonts (applies at the next start; automatic on TERM=linux)"
                    "Click tabs and items, scroll with the wheel (menus only)"
                    "Keep the menu on a separate screen so your shell history is restored on exit"
                    "Check that your font draws every symbol, and where to change the font" "Return to the main screen")
    SM_BADGE=()
    case $UI_THEME in ocean) SM_BADGE[0]="${GRN}● active" ;; emerald) SM_BADGE[1]="${GRN}● active" ;; sunset) SM_BADGE[2]="${GRN}● active" ;; mono) SM_BADGE[3]="${GRN}● active" ;; esac
    SM_REDRAW=1
    select_menu items descs 0 "↑/↓ move  ·  Enter select  ·  q back"
    SM_REDRAW=0; SM_BADGE=()
    case $MENU_SEL in
      -1) continue ;;
      0) ui_theme_apply ocean;   ui_theme_save ;;
      1) ui_theme_apply emerald; ui_theme_save ;;
      2) ui_theme_apply sunset;  ui_theme_save ;;
      3) ui_theme_apply mono;    ui_theme_save ;;
      4) case $bg in auto) ui_conf_set bg light; ui_bg_apply light ;; light) ui_conf_set bg dark; ui_bg_apply dark ;; *) ui_conf_set bg auto; ui_bg_apply dark ;; esac ;;
      5) if [[ $asc == on ]]; then ui_conf_set ascii off; else ui_conf_set ascii on; fi ;;
      6) if [[ $mouse == on ]]; then ui_conf_set mouse off; UI_MOUSE_WANT=0; else ui_conf_set mouse on; ui_fancy_term && UI_MOUSE_WANT=1; fi ;;
      7) if [[ $alt == on ]]; then ui_conf_set altscreen off; UI_ALT_WANT=0; else ui_conf_set altscreen on; ui_fancy_term && ui_is_tty && UI_ALT_WANT=1; fi ;;
      8) task_glyphs; pause ;;
      *) return 0 ;;
    esac
  done
}
#<<END:gfx>>

#<<MODULE:dash>>
# ============================================================
#  DASH · resource meters (CPU, RAM, disks, network) and the live dashboard
#
#  Pieces you can reuse from other modules:
#    dash_bar PCT WIDTH         -> $DASH_BAR   threshold-coloured bar with smooth 1/8-block ends
#    dash_spark "v1 v2 ..."     -> $DASH_SPARK sparkline (values 0-100)
#    dash_cpu_sample            -> $DASH_CPU (total %) and DASH_CORE[] (per core %)
#    dash_mem_read              -> DASH_MEM_TOTAL/USED/CACHE/FREE (MB), DASH_SWAP_TOTAL/USED
#    dash_snapshot              plain-text status (used by --stats and the daily report)
#  Tests can point SERVER_SETUP_PROCSTAT / SERVER_SETUP_MEMINFO / SERVER_SETUP_SYSNET at fixture files.
# ============================================================
DASH_PREV_STAT=""; DASH_CPU=0; DASH_CORE=(); DASH_BAR=""; DASH_SPARK=""
DASH_HIST_CPU=(); DASH_HIST_MEM=(); DASH_HIST_RX=(); DASH_HIST_TX=()
DASH_PREV_NET=""; DASH_PREV_NET_T=0; DASH_RX=0; DASH_TX=0

register_module_dash() {
  register_task "Monitor" dash "Live dashboard" "CPU per core, RAM, disks and network with live graphs;Top processes and containers;Keys: Tab switch view, p pause, q quit" task_dashboard "" 0
  register_cli --stats dash_cli_stats "print the current CPU, RAM, disk and network numbers once"
}

# ---------- small helpers ----------
dash_hr() {   # bytes -> 1.2 GB (to $DASH_HR)
  local b=${1:-0}
  if   (( b >= 1073741824 )); then DASH_HR=$(awk -v b="$b" 'BEGIN {printf "%.1f GB", b/1073741824}')
  elif (( b >= 1048576 ));    then DASH_HR=$(awk -v b="$b" 'BEGIN {printf "%.1f MB", b/1048576}')
  elif (( b >= 1024 ));       then DASH_HR=$(awk -v b="$b" 'BEGIN {printf "%.0f KB", b/1024}')
  else DASH_HR="${b} B"; fi
}
dash_hr_rate() { dash_hr "$1"; DASH_HR="${DASH_HR}/s"; }
dash_color() {   # pct -> $DASH_C  (green / yellow / red)
  local p=${1:-0}
  if (( p >= 85 )); then DASH_C=$RED; elif (( p >= 60 )); then DASH_C=$YEL; else DASH_C=$GRN; fi
}
dash_bar() {   # pct width -> $DASH_BAR   thin line style: ━━━━╸────  (half-cell precision, rows never merge into a slab)
  local pct=${1:-0} w=${2:-20} half full hh rest
  [[ $pct =~ ^[0-9]+$ ]] || pct=0
  (( pct > 100 )) && pct=100; (( w < 4 )) && w=4
  half=$(( pct * w * 2 / 100 )); (( pct > 0 && half == 0 )) && half=1      # a tiny load is still visible
  full=$(( half / 2 )); hh=$(( half % 2 )); rest=$(( w - full - hh ))
  dash_color "$pct"
  DASH_BAR="${DASH_C}$(rep '━' "$full")$( (( hh )) && printf '╸')${DGRY}$(rep '─' "$rest")${RST}"
}
dash_spark() {   # "v v v" (0-100)
  local v idx out=""
  local -a lv=("▁" "▂" "▃" "▄" "▅" "▆" "▇" "█")
  for v in $1; do
    [[ $v =~ ^[0-9]+$ ]] || v=0; (( v > 100 )) && v=100
    idx=$(( v * 8 / 101 )); out+="${lv[idx]}"
  done
  DASH_SPARK=$out
}
dash_push() {   # array-name value [max]   (keeps the newest max values)
  local -n _a=$1; _a+=("$2"); local m=${3:-60}
  (( ${#_a[@]} > m )) && _a=("${_a[@]: -$m}")
  return 0
}

# ---------- CPU ----------
dash_stat_file() { echo "${SERVER_SETUP_PROCSTAT:-/proc/stat}"; }
dash_cpu_sample() {
  local cur out line name pct
  cur=$(grep '^cpu' "$(dash_stat_file)" 2>/dev/null)
  if [[ -z $DASH_PREV_STAT ]]; then DASH_PREV_STAT=$cur; sleep 0.2; cur=$(grep '^cpu' "$(dash_stat_file)" 2>/dev/null); fi
  out=$(awk '/^--$/ {s=1; next}
             { tot=0; for (i=2; i<=NF; i++) tot+=$i; idle=$5+$6
               if (!s) { T[$1]=tot; I[$1]=idle }
               else { dt=tot-T[$1]; di=idle-I[$1]; printf "%s %d\n", $1, (dt>0) ? 100*(dt-di)/dt : 0 } }' <(printf '%s\n--\n%s\n' "$DASH_PREV_STAT" "$cur"))
  DASH_PREV_STAT=$cur; DASH_CORE=(); DASH_CPU=0
  while read -r name pct; do
    if [[ $name == cpu ]]; then DASH_CPU=$pct; else DASH_CORE+=("$pct"); fi
  done <<<"$out"
  return 0
}

# ---------- memory ----------
dash_mem_read() {
  local mi=${SERVER_SETUP_MEMINFO:-/proc/meminfo} t a f b c r st su
  read -r t a f b c r st su < <(awk '/^MemTotal/ {t=$2} /^MemAvailable/ {a=$2} /^MemFree/ {f=$2} /^Buffers/ {b=$2} /^Cached/ {c=$2} /^SReclaimable/ {r=$2} /^SwapTotal/ {st=$2} /^SwapFree/ {sf=$2} END {printf "%d %d %d %d %d %d %d %d", t/1024, a/1024, f/1024, b/1024, c/1024, r/1024, st/1024, (st-sf)/1024}' "$mi" 2>/dev/null)
  DASH_MEM_TOTAL=${t:-0}; DASH_MEM_FREE=${f:-0}
  DASH_MEM_USED=$(( ${t:-0} - ${a:-0} ))
  DASH_MEM_CACHE=$(( ${b:-0} + ${c:-0} + ${r:-0} )); (( DASH_MEM_CACHE > DASH_MEM_TOTAL - DASH_MEM_USED )) && DASH_MEM_CACHE=$(( DASH_MEM_TOTAL - DASH_MEM_USED ))
  (( DASH_MEM_CACHE < 0 )) && DASH_MEM_CACHE=0
  DASH_SWAP_TOTAL=${st:-0}; DASH_SWAP_USED=${su:-0}
  DASH_MEM_PCT=$(( DASH_MEM_TOTAL > 0 ? DASH_MEM_USED * 100 / DASH_MEM_TOTAL : 0 ))
}
dash_mem_bar() {   # width -> $DASH_BAR : used (coloured) + cache (cyan) + free (dim)
  local w=${1:-20} fu fc fr
  (( DASH_MEM_TOTAL > 0 )) || { dash_bar 0 "$w"; return; }
  fu=$(( DASH_MEM_USED * w / DASH_MEM_TOTAL )); fc=$(( DASH_MEM_CACHE * w / DASH_MEM_TOTAL ))
  (( DASH_MEM_USED > 0 && fu == 0 )) && fu=1
  (( fu + fc > w )) && fc=$(( w - fu )); fr=$(( w - fu - fc ))
  dash_color "$DASH_MEM_PCT"
  DASH_BAR="${DASH_C}$(rep '━' "$fu")${CYN}$(rep '━' "$fc")${DGRY}$(rep '─' "$fr")${RST}"
}

# ---------- disks ----------
dash_disks() {   # prints: mount|used_mb|total_mb|pct  (real filesystems only)
  df -PmT -x tmpfs -x devtmpfs -x squashfs -x overlay -x efivarfs -x fuse.lxcfs -x iso9660 2>/dev/null \
    | awk 'NR>1 && $3>=200 {gsub("%","",$6); printf "%s|%d|%d|%d\n", $7, $4, $3, $6}' | awk -F'|' '!seen[$1]++'
}

# ---------- network ----------
dash_iface() {
  local i; i=$(ip route show default 2>/dev/null | awk '{for (k=1; k<=NF; k++) if ($k=="dev") {print $(k+1); exit}}')
  [[ -n $i ]] || i=$(ls "${SERVER_SETUP_SYSNET:-/sys/class/net}" 2>/dev/null | grep -vx lo | head -n 1)
  printf '%s' "$i"
}
dash_net_sample() {   # sets DASH_RX / DASH_TX (bytes per second) and DASH_NET_IF
  local d=${SERVER_SETUP_SYSNET:-/sys/class/net} rx tx now dt
  DASH_NET_IF=$(dash_iface); [[ -n $DASH_NET_IF ]] || { DASH_RX=0; DASH_TX=0; return 0; }
  rx=$(cat "$d/$DASH_NET_IF/statistics/rx_bytes" 2>/dev/null || echo 0); tx=$(cat "$d/$DASH_NET_IF/statistics/tx_bytes" 2>/dev/null || echo 0)
  now=$(date +%s%N 2>/dev/null || echo 0); (( ${#now} > 10 )) || now=$(( $(date +%s) * 1000000000 ))
  if [[ -n $DASH_PREV_NET ]] && (( now > DASH_PREV_NET_T )); then
    dt=$(( (now - DASH_PREV_NET_T) / 1000000 )); (( dt < 1 )) && dt=1       # milliseconds
    DASH_RX=$(( (rx - ${DASH_PREV_NET%% *}) * 1000 / dt )); DASH_TX=$(( (tx - ${DASH_PREV_NET##* }) * 1000 / dt ))
    (( DASH_RX < 0 )) && DASH_RX=0; (( DASH_TX < 0 )) && DASH_TX=0
  fi
  DASH_PREV_NET="$rx $tx"; DASH_PREV_NET_T=$now
}

# ---------- one meter row (used by the banner and the dashboard) ----------
dash_row() {   # label pct text [spark-values] [mem]   -> a line that fits ui_width
  local label=$1 pct=$2 text=$3 hist=${4:-} kind=${5:-} room bw sp="" tl
  room=$(( $(ui_width) - 4 - 8 - 6 ))          # box padding, label, "100%"
  bw=24; (( room < 50 )) && bw=16; (( room < 36 )) && bw=10
  (( bw > room - 2 )) && bw=$(( room - 2 )); (( bw < 4 )) && bw=4
  if [[ $kind == mem ]]; then dash_mem_bar "$bw"; else dash_bar "$pct" "$bw"; fi
  room=$(( room - bw ))
  tl=${#text}
  if [[ -n $hist ]] && (( room > tl + 12 )); then
    local n=$(( room - tl - 4 )); (( n > 16 )) && n=16
    local -a h=($hist); (( ${#h[@]} > n )) && h=("${h[@]: -$n}")
    if (( ${#h[@]} >= 4 )); then dash_spark "${h[*]}"; sp="  ${CYN}${DASH_SPARK}${RST}"; fi
  fi
  (( tl > room - 1 )) && text="${text:0:room-2}…"
  dash_color "$pct"
  printf '%s%-6s%s %s %s%3d%%%s  %s%s%s%s' "$GRY" "$label" "$RST" "$DASH_BAR" "$DASH_C" "$pct" "$RST" "$GRY" "$text" "$RST" "$sp"
}

# ---------- trend kept between menu redraws (so the header can show a short history) ----------
DASH_TREND_FILE=""
dash_trend_file() { [[ -n $DASH_TREND_FILE ]] || DASH_TREND_FILE="${SERVER_SETUP_RUN:-/tmp}/server-setup-trend.$(id -u)"; printf '%s' "$DASH_TREND_FILE"; }
dash_trend_add() {   # cpu mem   (at most one sample per 8 seconds, 30 kept)
  local f now last; f=$(dash_trend_file); now=$(date +%s)
  last=$(tail -n 1 "$f" 2>/dev/null | cut -d' ' -f1); [[ $last =~ ^[0-9]+$ ]] || last=0
  (( now - last >= 8 )) || return 0
  { tail -n 29 "$f" 2>/dev/null; echo "$now $1 $2"; } > "$f.tmp" 2>/dev/null && mv -f "$f.tmp" "$f" 2>/dev/null
  return 0
}
dash_trend_get() {   # col(2=cpu,3=mem) -> values
  tail -n 24 "$(dash_trend_file)" 2>/dev/null | cut -d' ' -f"$1" | tr '\n' ' '
}

# ---------- header block of the main menu ----------
dash_banner_meters() {   # prints three bx_line rows: CPU, RAM, Disk
  local cores load dm used total dp du dt
  cores=$(nproc 2>/dev/null || echo 1); load=$(cut -d' ' -f1 /proc/loadavg 2>/dev/null)
  dash_cpu_sample; dash_mem_read
  dash_trend_add "$DASH_CPU" "$DASH_MEM_PCT"
  bx_line "$(dash_row CPU "$DASH_CPU" "${cores} cores · load ${load:--}" "$(dash_trend_get 2)")"
  bx_line "$(dash_row RAM "$DASH_MEM_PCT" "$(awk -v u="$DASH_MEM_USED" -v t="$DASH_MEM_TOTAL" 'BEGIN {printf "%.1f / %.1f GB", u/1024, t/1024}')" "$(dash_trend_get 3)" mem)"
  IFS='|' read -r dm du dt dp < <(dash_disks | awk -F'|' '$1=="/"' | head -n 1)
  [[ -n ${dt:-} ]] || IFS='|' read -r dm du dt dp < <(dash_disks | head -n 1)
  bx_line "$(dash_row Disk "${dp:-0}" "$(awk -v u="${du:-0}" -v t="${dt:-0}" 'BEGIN {printf "%.0f / %.0f GB", u/1024, t/1024}')")"
}

# ---------- plain snapshot (also used by the daily report) ----------
dash_snapshot() {
  local cores load up line m u t p
  cores=$(nproc 2>/dev/null || echo 1); load=$(cut -d' ' -f1-3 /proc/loadavg 2>/dev/null)
  up=$(uptime -p 2>/dev/null | sed 's/^up //')
  dash_cpu_sample; dash_mem_read; dash_net_sample
  printf 'Host:    %s  (up %s)\n' "$(hostname)" "${up:--}"
  printf 'CPU:     %s%%  (%s cores, load %s)\n' "$DASH_CPU" "$cores" "${load:--}"
  printf 'RAM:     %s%%  (%s / %s MB, cache %s MB)\n' "$DASH_MEM_PCT" "$DASH_MEM_USED" "$DASH_MEM_TOTAL" "$DASH_MEM_CACHE"
  (( DASH_SWAP_TOTAL > 0 )) && printf 'Swap:    %s / %s MB\n' "$DASH_SWAP_USED" "$DASH_SWAP_TOTAL"
  while IFS='|' read -r m u t p; do [[ -n $m ]] && printf 'Disk:    %-14s %s%%  (%s / %s MB)\n' "$m" "$p" "$u" "$t"; done < <(dash_disks)
  dash_hr_rate "$DASH_RX"; line="down $DASH_HR"; dash_hr_rate "$DASH_TX"; printf 'Network: %s  %s, up %s\n' "${DASH_NET_IF:--}" "$line" "$DASH_HR"
}
dash_cli_stats() { local c=0; dash_snapshot; return 0; }

# ---------- the live dashboard ----------
DASH_VIEW=0; DASH_VIEWS=(Overview Processes "Disks & network" Containers)
dash_frame() {   # builds DASH_LINES for the current view
  local W=$(( $(ui_width) )) rows i m u t p n up load cores
  DASH_LINES=()
  cores=$(nproc 2>/dev/null || echo 1); load=$(cut -d' ' -f1-3 /proc/loadavg 2>/dev/null)
  up=$(uptime -p 2>/dev/null | sed -e 's/^up //' -e 's/ weeks\?/w/' -e 's/ days\?/d/' -e 's/ hours\?/h/' -e 's/ minutes\?/m/' -e 's/,//g')
  # tab strip
  local strip="" v
  for v in "${!DASH_VIEWS[@]}"; do
    if (( v == DASH_VIEW )); then strip+="${SELBG}${BOLD}${WHT} ${DASH_VIEWS[v]} ${RST}  "; else strip+="${GRY} ${DASH_VIEWS[v]} ${RST}  "; fi
  done
  DASH_LINES+=("  ${BOLD}$(grad_text '◆ LIVE DASHBOARD')${RST}   ${GRY}$(hostname) · up ${up:--} · load ${load:--}${RST}")
  DASH_LINES+=("  $strip")
  DASH_LINES+=("  ${DGRY}$(rep '─' "$W")${RST}")
  case $DASH_VIEW in
    0)
      DASH_LINES+=("  $(dash_row CPU "$DASH_CPU" "${cores} cores" "${DASH_HIST_CPU[*]}")")
      local per="" k=0 c perrow=3
      (( W < 80 )) && perrow=2
      for c in "${DASH_CORE[@]}"; do
        dash_bar "$c" 12; per+="${GRY}$(printf '%-3s' "c$k")${RST}${DASH_BAR} $(printf '%3d' "$c")%   "
        k=$(( k + 1 )); if (( k % perrow == 0 )); then DASH_LINES+=("       $per"); per=""; fi
      done
      [[ -n $per ]] && DASH_LINES+=("       $per")
      DASH_LINES+=("")
      DASH_LINES+=("  $(dash_row RAM "$DASH_MEM_PCT" "$(awk -v u="$DASH_MEM_USED" -v t="$DASH_MEM_TOTAL" 'BEGIN {printf "%.1f / %.1f GB", u/1024, t/1024}')" "${DASH_HIST_MEM[*]}" mem)")
      DASH_LINES+=("         ${GRN}━${RST}${GRY} used ${DASH_MEM_USED} MB   ${RST}${CYN}━${RST}${GRY} cache ${DASH_MEM_CACHE} MB   ${RST}${DGRY}─${RST}${GRY} free ${DASH_MEM_FREE} MB${RST}")
      if (( DASH_SWAP_TOTAL > 0 )); then
        p=$(( DASH_SWAP_USED * 100 / DASH_SWAP_TOTAL ))
        DASH_LINES+=("  $(dash_row Swap "$p" "${DASH_SWAP_USED} / ${DASH_SWAP_TOTAL} MB")")
      fi
      DASH_LINES+=("")
      local first=1
      while IFS='|' read -r m u t p; do
        [[ -n $m ]] || continue
        DASH_LINES+=("  $(dash_row "$( (( first )) && echo Disk)" "$p" "$(printf '%s  %.0f / %.0f GB' "${m:0:12}" "$(awk -v x="$u" 'BEGIN{print x/1024}')" "$(awk -v x="$t" 'BEGIN{print x/1024}')")")")
      done < <(dash_disks | head -n 3)
      dash_hr_rate "$DASH_RX"; local rx=$DASH_HR; dash_hr_rate "$DASH_TX"
      DASH_LINES+=("")
      DASH_LINES+=("  ${GRY}Network ${DASH_NET_IF:--}${RST}   ${GRN}↓ ${rx}${RST}   ${CYN}↑ ${DASH_HR}${RST}")
      ;;
    1)
      DASH_LINES+=("  ${GRY}$(printf '%-7s %-12s %6s %6s  %s' PID USER CPU% MEM% COMMAND)${RST}")
      n=$(( $(term_rows) - 9 )); (( n > 14 )) && n=14; (( n < 3 )) && n=3
      while read -r pid user pc pm cmd; do
        [[ $pid =~ ^[0-9]+$ ]] || continue
        dash_color "${pc%.*}"; DASH_LINES+=("  $(printf '%-7s %-12s ' "$pid" "${user:0:12}")${DASH_C}$(printf '%6s' "$pc")${RST} $(printf '%6s' "$pm")  ${cmd:0:$(( W - 38 ))}")
      done < <(ps -eo pid=,user=,pcpu=,pmem=,comm= --sort=-pcpu 2>/dev/null | head -n "$n")
      DASH_LINES+=("")
      DASH_LINES+=("  ${GRY}Top by memory${RST}")
      while read -r pid user pc pm cmd; do
        [[ $pid =~ ^[0-9]+$ ]] || continue
        DASH_LINES+=("  $(printf '%-7s %-12s %6s %6s  %s' "$pid" "${user:0:12}" "$pc" "$pm" "${cmd:0:$(( W - 38 ))}")")
      done < <(ps -eo pid=,user=,pcpu=,pmem=,comm= --sort=-pmem 2>/dev/null | head -n 4)
      ;;
    2)
      DASH_LINES+=("  ${GRY}Disks${RST}")
      while IFS='|' read -r m u t p; do
        [[ -n $m ]] && DASH_LINES+=("  $(dash_row "" "$p" "$(printf '%s  %.1f / %.1f GB' "${m:0:16}" "$(awk -v x="$u" 'BEGIN{print x/1024}')" "$(awk -v x="$t" 'BEGIN{print x/1024}')")")")
      done < <(dash_disks)
      DASH_LINES+=("")
      dash_hr_rate "$DASH_RX"; local rx2=$DASH_HR; dash_hr_rate "$DASH_TX"; local tx2=$DASH_HR
      DASH_LINES+=("  ${GRY}Network ${DASH_NET_IF:--}${RST}")
      dash_spark "$(dash_scale "${DASH_HIST_RX[@]}")"; DASH_LINES+=("  ${GRN}↓ $(printf '%-12s' "$rx2")${RST} ${GRN}${DASH_SPARK}${RST}")
      dash_spark "$(dash_scale "${DASH_HIST_TX[@]}")"; DASH_LINES+=("  ${CYN}↑ $(printf '%-12s' "$tx2")${RST} ${CYN}${DASH_SPARK}${RST}")
      local conns; conns=$(ss -Htn state established 2>/dev/null | wc -l)
      DASH_LINES+=("  ${GRY}Established TCP connections: ${conns:-?}${RST}")
      ;;
    3)
      if command -v docker >/dev/null 2>&1 && [[ -n ${DASH_DOCKER:-} ]]; then
        DASH_LINES+=("  ${GRY}$(printf '%-28s %8s  %s' CONTAINER CPU MEMORY)${RST}")
        local nm cp mu
        while IFS='|' read -r nm cp mu; do DASH_LINES+=("  $(printf '%-28s %8s  %s' "${nm:0:28}" "$cp" "$mu")"); done <<<"$DASH_DOCKER"
      else DASH_LINES+=("  ${GRY}Docker is not running or has no containers.${RST}"); fi
      ;;
  esac
  DASH_LINES+=("")
  DASH_LINES+=("  ${GRY}Tab/←→ view · p pause · +/- speed (${DASH_INTERVAL}s) · q quit${RST}")
}
dash_scale() {   # values -> 0..100 relative to their own maximum
  local max=1 v out=""
  for v in "$@"; do (( v > max )) && max=$v; done
  for v in "$@"; do out+="$(( v * 100 / max )) "; done
  printf '%s' "$out"
}
task_dashboard() {
  ui_is_tty || { dash_snapshot; return 0; }
  local key rest paused=0 tick=0 rows cols
  DASH_INTERVAL=1; DASH_VIEW=0; DASH_PREV_STAT=""; DASH_PREV_NET=""; DASH_DOCKER=""
  DASH_HIST_CPU=(); DASH_HIST_MEM=(); DASH_HIST_RX=(); DASH_HIST_TX=()
  ui_mouse_off 2>/dev/null; printf '\e[?1049h\e[?25l'
  trap 'printf "\e[?25h\e[?1049l"; return 0' INT
  while :; do
    if (( ! paused )); then
      dash_cpu_sample; dash_mem_read; dash_net_sample
      dash_push DASH_HIST_CPU "$DASH_CPU" 40; dash_push DASH_HIST_MEM "$DASH_MEM_PCT" 40
      dash_push DASH_HIST_RX "$DASH_RX" 40; dash_push DASH_HIST_TX "$DASH_TX" 40
      if (( DASH_VIEW == 3 && tick % 5 == 0 )); then
        DASH_DOCKER=$(timeout 6 docker stats --no-stream --format '{{.Name}}|{{.CPUPerc}}|{{.MemUsage}}' 2>/dev/null)
      fi
    fi
    dash_frame
    rows=$(term_rows)
    ui_sync_on
    printf '\e[H'; local l n=0
    for l in "${DASH_LINES[@]}"; do (( n++ >= rows - 1 )) && break; printf '%s\e[K\n' "$l"; done
    printf '\e[J'; ui_sync_off
    key=""; IFS= read -rsn1 -t "$DASH_INTERVAL" key && {
      if [[ $key == $'\e' ]]; then read -rsn2 -t 0.02 rest; key="ESC$rest"; fi
      case $key in
        q|Q|ESC) break ;;
        $'\t'|ESC\[C|l) DASH_VIEW=$(( (DASH_VIEW + 1) % ${#DASH_VIEWS[@]} )); tick=0 ;;
        ESC\[D|h)       DASH_VIEW=$(( (DASH_VIEW + ${#DASH_VIEWS[@]} - 1) % ${#DASH_VIEWS[@]} )); tick=0 ;;
        1|2|3|4)        DASH_VIEW=$(( key - 1 )); tick=0 ;;
        p|P|' ')        paused=$(( ! paused )) ;;
        +|=)            (( DASH_INTERVAL > 1 )) && DASH_INTERVAL=$(( DASH_INTERVAL - 1 )) ;;
        -|_)            (( DASH_INTERVAL < 10 )) && DASH_INTERVAL=$(( DASH_INTERVAL + 1 )) ;;
      esac
    }
    tick=$(( tick + 1 ))
  done
  trap on_int INT
  printf '\e[?25h\e[?1049l'
  return 99
}
#<<END:dash>>

#<<MODULE:hard2>>
# ============================================================
#  HARD2 · hardening & intrusion protection
#    SSH allow-list (UFW) · SSH two-factor (TOTP) · panel login jail (Fail2ban) · torrent blocking
#    kernel hardening · CrowdSec · Lynis / ClamAV on demand
#  Risky changes (allow-list, 2FA) go through the "change guard": files are backed up, a rollback timer is armed
#  and everything returns by itself unless you confirm from a NEW login.
#
#  ADD ANOTHER GUARDED CHANGE:  h2_guard_begin /etc/file1 /etc/file2 ; <change> ; h2_guard_confirm "what to test"
# ============================================================
H2_DIR="$SS_STATE/h2"; H2_UNIT="ss-h2-rollback"; H2_PID="/run/ss-h2-rollback.pid"
H2_SECS="${H2_SECS:-120}"; H2_ARMED_AT=0; H2_RB=()
H2_SYSCTL="${H2_SYSCTL:-$SS_ROOT/etc/sysctl.d/98-server-setup-hardening.conf}"
H2_F2B_FILTER="${H2_F2B_FILTER:-$SS_ROOT/etc/fail2ban/filter.d/server-setup-panel.conf}"
H2_F2B_JAIL="${H2_F2B_JAIL:-$SS_ROOT/etc/fail2ban/jail.d/server-setup-panel.local}"
H2_TB_SCRIPT="${H2_TB_SCRIPT:-$SS_ROOT/usr/local/lib/server-setup/torrent-block.sh}"
H2_TB_UNIT="${H2_TB_UNIT:-$SS_ROOT/etc/systemd/system/server-setup-torrent.service}"

register_module_hard2() {
  register_task "Security" hard2 "Hardening & intrusion protection" "SSH only from your IPs, SSH two-factor;Panel login jail, torrent blocking, kernel hardening;CrowdSec, Lynis and ClamAV on demand" hard2_menu hard2_badge 0
  register_cli --torrent-block h2_cli_torrent "torrent blocking: on | off | status"
  register_cli --harden-kernel h2_cli_kernel  "kernel hardening: on | off | status"
}
hard2_menu() {
  sub_menu "Security › Hardening & intrusion protection" \
    "SSH only from my IPs|Allow SSH from a list of addresses (UFW). Rolls back by itself if you lock yourself out|h2_allow_menu|h2_badge_allow" \
    "SSH two-factor (TOTP)|Key + one-time code from an authenticator app. Guarded, rolls back by itself|h2_2fa_menu|h2_badge_2fa" \
    "Panel login protection|Fail2ban jail: bans IPs that keep failing the panel login|h2_panel_menu|h2_badge_panel" \
    "Block torrents|Drops BitTorrent traffic leaving this server (hosting providers close servers for abuse)|h2_torrent_menu|h2_badge_torrent" \
    "Kernel hardening|Safe sysctl set: SYN cookies, no redirects, restricted dmesg and BPF|h2_kernel_menu|h2_badge_kernel" \
    "CrowdSec|Shared, community-fed ban list on top of Fail2ban|h2_crowdsec_menu|h2_badge_crowdsec" \
    "Scanners (Lynis, ClamAV)|Audit score and malware scan, only when you run them|h2_scan_menu"
}
hard2_badge() {
  local n=0; h2_allow_on && n=$((n+1)); h2_2fa_on && n=$((n+1)); h2_panel_on && n=$((n+1)); h2_tb_on && n=$((n+1)); h2_kernel_on && n=$((n+1)); h2_cs_on && n=$((n+1))
  if (( n >= 4 )); then printf '%s● %d/6 on' "$GRN" "$n"; elif (( n > 0 )); then printf '%s● %d/6 on' "$YEL" "$n"; else printf '%s○ 0/6 on' "$GRY"; fi
}
h2_b() { if "$1"; then printf '%s● %s' "$GRN" "${2:-on}"; else printf '%s○ off' "$GRY"; fi; }
h2_badge_allow()    { h2_b h2_allow_on; }
h2_badge_2fa()      { h2_b h2_2fa_on; }
h2_badge_panel()    { h2_b h2_panel_on; }
h2_badge_torrent()  { h2_b h2_tb_on; }
h2_badge_kernel()   { h2_b h2_kernel_on; }
h2_badge_crowdsec() { h2_b h2_cs_on running; }

# ---------- the change guard ----------
h2_guard_begin() {   # files... (absolute paths). Extra rollback commands: set H2_RB=("cmd" ...) before calling
  local f; local -a have=() miss=()
  rm -rf "$H2_DIR/guard"; mkdir -p "$H2_DIR/guard" && chmod 700 "$H2_DIR" "$H2_DIR/guard" || return 1
  for f in "$@"; do if [[ -e $f ]]; then have+=("${f#/}"); else miss+=("$f"); fi; done
  (( ${#have[@]} )) && { tar -czf "$H2_DIR/guard/files.tgz" -C / "${have[@]}" 2>/dev/null || return 1; }
  {
    echo '#!/bin/bash'; echo '# Written by server-setup.sh: puts the files back as they were.'
    for f in "${miss[@]}"; do echo "rm -f '$f'"; done
    (( ${#have[@]} )) && echo "tar -xzf '$H2_DIR/guard/files.tgz' -C / 2>/dev/null"
    for f in "${H2_RB[@]}"; do echo "$f"; done
    echo 'exit 0'
  } > "$H2_DIR/guard/rollback.sh"
  chmod 700 "$H2_DIR/guard/rollback.sh"
  H2_ARMED_AT=$SECONDS
  safety_arm "$H2_UNIT" "$H2_PID" $(( H2_SECS + 20 )) "$H2_DIR/guard/rollback.sh"
}
h2_guard_rollback() {
  safety_disarm "$H2_UNIT" "$H2_PID"
  [[ -f $H2_DIR/guard/rollback.sh ]] && bash "$H2_DIR/guard/rollback.sh" >>"$LOG" 2>&1
  return 0
}
h2_guard_confirm() {   # "what to test"  -> 0 confirmed, 1 rolled back
  local left key confirmed=0
  printf '\n  %s%s⚠  Test before you leave!%s\n' "$YEL" "$BOLD" "$RST"
  printf '  Open a %sNEW%s terminal and %s. This session stays open either way.\n' "$BOLD" "$RST" "$1"
  printf '  Press %sEnter%s here once it works. Otherwise everything is rolled back automatically.\n\n' "$BOLD" "$RST"
  while read -rsn1 -t 0.05 _; do :; done
  tput civis 2>/dev/null
  while :; do
    left=$(( H2_SECS - (SECONDS - H2_ARMED_AT) )); (( left > 0 )) || break
    printf '\r\033[K  %s⏳%s Auto-rollback in %s%3ds%s  ·  press Enter when the new login works' "$YEL" "$RST" "$BOLD" "$left" "$RST"
    if IFS= read -rsn1 -t 1 key; then [[ -z $key ]] && { confirmed=1; break; }; fi
  done
  tput cnorm 2>/dev/null; printf '\r\033[K'
  if (( confirmed )); then safety_disarm "$H2_UNIT" "$H2_PID"; ok "Confirmed."; return 0; fi
  h2_guard_rollback; err "No confirmation: the previous settings were restored."; return 1
}

# ---------- 1. SSH allow-list ----------
H2_ALLOW_LIST="$H2_DIR/ssh-allow.list"
h2_allow_on() { [[ -s $H2_ALLOW_LIST ]]; }
h2_ip_ok() { [[ $1 =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}(/[0-9]{1,2})?$ || $1 =~ ^[0-9a-fA-F:]+(/[0-9]{1,3})?$ && $1 == *:* ]]; }
h2_my_ip() { local ip=${SSH_CLIENT%% *}; [[ -n $ip ]] || ip=$(who -m 2>/dev/null | sed -n 's/.*(\(.*\))/\1/p'); printf '%s' "$ip"; }
h2_ssh_ports() { detect_ssh_ports 2>/dev/null | xargs; }
h2_allow_menu() {
  need_debian_family "The SSH allow-list uses UFW" || return 1
  section "SSH only from my IPs"
  ufw_is_active || { err "UFW is not active. Turn the firewall on first: Security › Firewall (UFW)."; return 1; }
  if h2_allow_on; then info "Allowed now: ${BOLD}$(tr '\n' ' ' < "$H2_ALLOW_LIST")${RST}"; else info "SSH is currently open to everyone (limited by Fail2ban/UFW rate limit)."; fi
  local -a items=("Set the allow-list" "Remove the allow-list (open SSH again)" "Back") descs=("Only these addresses may connect to SSH" "Back to the normal rate-limited rule" "Return")
  choose "What do you want to do?" items descs 0
  case $MENU_SEL in
    0) h2_allow_set ;;
    1) h2_allow_off ;;
  esac
}
h2_allow_set() {
  local mine ip ok=1 p; local -a ips=() ports=()
  mine=$(h2_my_ip)
  warn "A wrong list locks you out. Your own address is added automatically, and a 2-minute auto-rollback protects you."
  ask_line "Allowed IPs or ranges, separated by spaces (example: 203.0.113.7 198.51.100.0/24)${mine:+ — yours is $mine}"
  read -ra ips <<<"$REPLY_LINE"
  [[ -n $mine ]] && ! in_list "$mine" "${ips[@]}" && ips+=("$mine")
  (( ${#ips[@]} )) || { info "Nothing entered."; return 1; }
  for ip in "${ips[@]}"; do h2_ip_ok "$ip" || { err "Not an IP address or range: $ip"; ok=0; }; done
  (( ok )) || return 1
  read -ra ports <<<"$(h2_ssh_ports)"; (( ${#ports[@]} )) || ports=(22)
  info "SSH port(s): ${ports[*]}   allowed: ${ips[*]}"
  confirm "Apply now?" 1 || { info "Cancelled."; return 1; }
  H2_IPS=("${ips[@]}"); H2_PORTS=("${ports[@]}")
  H2_RB=("cp -f '$H2_DIR/ufw-user.rules' $SS_ROOT/etc/ufw/user.rules 2>/dev/null; cp -f '$H2_DIR/ufw-user6.rules' $SS_ROOT/etc/ufw/user6.rules 2>/dev/null; ufw reload >/dev/null 2>&1")
  mkdir -p "$H2_DIR"; cp -f "$SS_ROOT/etc/ufw/user.rules" "$H2_DIR/ufw-user.rules" 2>/dev/null; cp -f "$SS_ROOT/etc/ufw/user6.rules" "$H2_DIR/ufw-user6.rules" 2>/dev/null
  h2_guard_begin "$H2_ALLOW_LIST" || { err "Could not prepare the rollback."; return 1; }
  steps_begin 2
  run "Writing the firewall rules" h2_allow_apply || { h2_guard_rollback; finish 1; return 1; }
  run "Reloading the firewall" ufw reload || { h2_guard_rollback; finish 1; return 1; }
  finish 0
  if h2_guard_confirm "log in with ssh from one of the allowed addresses (a different address must now be refused)"; then
    ok "SSH is now reachable only from: ${H2_IPS[*]}"; else return 1; fi
}
h2_allow_apply() {
  local ip p
  mkdir -p "$H2_DIR"
  for p in "${H2_PORTS[@]}"; do
    for ip in "${H2_IPS[@]}"; do ufw allow from "$ip" to any port "$p" proto tcp comment 'SSH allow-list' || return 1; done
    ufw --force delete allow "$p/tcp" >/dev/null 2>&1; ufw --force delete limit "$p/tcp" >/dev/null 2>&1
  done
  ufw --force delete allow OpenSSH >/dev/null 2>&1; ufw --force delete limit OpenSSH >/dev/null 2>&1
  printf '%s\n' "${H2_IPS[@]}" > "$H2_ALLOW_LIST"
}
h2_allow_off() {
  h2_allow_on || { info "Nothing to remove."; return 0; }
  local ip p; local -a ports=()
  read -ra ports <<<"$(h2_ssh_ports)"; (( ${#ports[@]} )) || ports=(22)
  steps_begin 1
  run "Restoring the normal SSH rule" bash -c '
    for p in '"${ports[*]}"'; do
      while read -r ip; do [ -n "$ip" ] && ufw --force delete allow from "$ip" to any port "$p" proto tcp >/dev/null 2>&1; done < "'"$H2_ALLOW_LIST"'"
      ufw limit "$p/tcp" comment "SSH rate-limited" >/dev/null 2>&1 || ufw allow "$p/tcp" >/dev/null 2>&1
    done; rm -f "'"$H2_ALLOW_LIST"'"; ufw reload >/dev/null 2>&1'
  finish $?
}

# ---------- 2. SSH two-factor ----------
H2_PAM="${H2_PAM:-$SS_ROOT/etc/pam.d/sshd}"
H2_2FA_CONF="${SSHD_DIR:-/etc/ssh}/sshd_config.d/01-server-setup-2fa.conf"
h2_2fa_on() { [[ -f $H2_2FA_CONF ]]; }
h2_2fa_menu() {
  need_debian_family "SSH two-factor uses Debian/Ubuntu packages" || return 1
  section "SSH two-factor (TOTP)"
  info "After this, SSH needs your ${BOLD}key AND a 6-digit code${RST} from an authenticator app (Google Authenticator, Aegis, 2FAS...)."
  info "Users without a secret can still log in with their key only (nullok), so you cannot lock everyone out."
  h2_2fa_on && ok "Two-factor is switched on." || info "Two-factor is off."
  local -a items=("Turn on / set up a user" "Turn off" "Back") descs=("Install, create the secret for a user, switch SSH over" "Back to key-only login" "Return")
  choose "What do you want to do?" items descs 0
  case $MENU_SEL in 0) h2_2fa_on_do ;; 1) h2_2fa_off ;; esac
}
h2_2fa_on_do() {
  local u ok=0
  warn "From now on EVERY user needs an SSH key (plus the code if a secret exists). Password logins stop working."
  ask_line "User to set up (it needs its own login, a sudo user is best)"; u=${REPLY_LINE// /}
  sx_user_ok "$u" && id "$u" >/dev/null 2>&1 || { err "No such user: $u"; return 1; }
  local uh; uh=$(getent passwd "$u" | cut -d: -f6)
  [[ -s $uh/.ssh/authorized_keys ]] || { err "$u has no SSH key (${uh}/.ssh/authorized_keys). Add one first: Security › SSH & Fail2ban."; return 1; }
  steps_begin 2
  run "Installing the authenticator module" pm_install libpam-google-authenticator || { finish 1; return 1; }
  run "Creating the secret for $u" h2_2fa_secret "$u" || { finish 1; return 1; }
  finish 0
  local home; home=$(getent passwd "$u" | cut -d: -f6)
  echo; info "Scan this in your authenticator app (or type the secret). ${BOLD}Save the emergency codes now.${RST}"
  [[ -r $home/.google_authenticator ]] && { printf '    secret: %s%s%s\n' "$BOLD" "$(head -n 1 "$home/.google_authenticator")" "$RST"
    printf '    emergency codes:\n'; sed -n '/^"/!{/^[0-9]\{8\}$/p}' "$home/.google_authenticator" | sed 's/^/      /'; }
  command -v qrencode >/dev/null 2>&1 && qrencode -t ANSIUTF8 "otpauth://totp/$u@$(hostname)?secret=$(head -n 1 "$home/.google_authenticator")&issuer=$(hostname)" 2>/dev/null
  confirm "Have you added it to your app and saved the codes? Switch SSH to two-factor now?" 1 || { info "Left as it was (the secret exists, SSH not changed)."; return 1; }
  H2_RB=("systemctl reload $(ssh_svc) >/dev/null 2>&1 || systemctl restart $(ssh_svc) >/dev/null 2>&1")
  h2_guard_begin "$H2_PAM" "$H2_2FA_CONF" || { err "Could not prepare the rollback."; return 1; }
  steps_begin 3
  run "Switching PAM and SSH to key + code" h2_2fa_write || { h2_guard_rollback; finish 1; return 1; }
  run "Checking the SSH configuration" ssh_validate || { h2_guard_rollback; finish 1; return 1; }
  run "Reloading SSH" ssh_reload || { h2_guard_rollback; finish 1; return 1; }
  finish 0
  h2_guard_confirm "log in as $u: ssh asks for the key and then 'Verification code'" || return 1
}
h2_2fa_secret() {   # user
  local home; home=$(getent passwd "$1" | cut -d: -f6)
  [[ -s $home/.google_authenticator ]] && return 0
  su -s /bin/bash - "$1" -c 'google-authenticator -t -d -f -r 3 -R 30 -w 3 -Q NONE -s "$HOME/.google_authenticator" </dev/null' >/dev/null 2>&1 \
    || runuser -u "$1" -- google-authenticator -t -d -f -r 3 -R 30 -w 3 -Q NONE -s "$home/.google_authenticator" </dev/null >/dev/null 2>&1
  [[ -s $home/.google_authenticator ]] && chmod 400 "$home/.google_authenticator" && chown "$1": "$home/.google_authenticator" 2>/dev/null
  [[ -s $home/.google_authenticator ]]
}
h2_2fa_write() {
  [[ -f $H2_PAM ]] || return 1
  sed -i -e 's|^@include common-auth|# server-setup 2FA: &|' -e '/pam_google_authenticator/d' "$H2_PAM"
  printf 'auth required pam_google_authenticator.so nullok\n' >> "$H2_PAM"
  {
    echo "# Managed by server-setup.sh: SSH key + one-time code"
    echo "KbdInteractiveAuthentication yes"
    echo "UsePAM yes"
    echo "AuthenticationMethods publickey,keyboard-interactive"
  } > "$H2_2FA_CONF"
  chmod 644 "$H2_2FA_CONF"
}
h2_2fa_off() {
  h2_2fa_on || { info "Two-factor is already off."; return 0; }
  steps_begin 2
  run "Restoring PAM and SSH" bash -c "sed -i -e 's|^# server-setup 2FA: @include common-auth|@include common-auth|' -e '/pam_google_authenticator/d' '$H2_PAM'; rm -f '$H2_2FA_CONF'"
  run "Reloading SSH" ssh_reload
  finish $?
  info "The secrets stay in each user's ~/.google_authenticator (delete them if you do not want them)."
}

# ---------- 3. panel login jail ----------
h2_panel_on() { [[ -f $H2_F2B_JAIL ]]; }
h2_panel_menu() {
  need_debian_family "Fail2ban is managed on Debian/Ubuntu" || return 1
  section "Panel login protection"
  info "Bans an IP that keeps getting 401/403 on the panel login (read from the Nginx container's log)."
  h2_panel_on && ok "The jail is on." || info "The jail is off."
  command -v fail2ban-client >/dev/null 2>&1 || warn "Fail2ban is not installed: set it up first under Security › SSH & Fail2ban."
  local -a items=("Turn on" "Turn off" "Show banned IPs" "Back") descs=("Install the filter and the jail" "Remove the jail" "Who is banned right now" "Return")
  choose "What do you want to do?" items descs 0
  case $MENU_SEL in
    0) h2_panel_enable ;;
    1) steps_begin 1; run "Removing the jail" bash -c "rm -f '$H2_F2B_JAIL' '$H2_F2B_FILTER'; fail2ban-client reload >/dev/null 2>&1; true"; finish $? ;;
    2) fail2ban-client status server-setup-panel 2>&1 | sed 's/^/    /' ;;
  esac
}
h2_panel_filter() {
  cat <<'F'
# Managed by server-setup.sh. Matches a failed login in the Nginx access log lines Docker stores as JSON.
[Definition]
failregex = ^.*"log":"<HOST> - [^"]* \[[^]]*\] \\"POST /api/auth/(login|register)[^"]*\\" (401|403|429) .*$
            ^.*"log":"<HOST> - [^"]* \[[^]]*\] \\"POST /api/[^ ]*login[^"]*\\" (401|403) .*$
ignoreregex =
F
}
h2_panel_enable() {
  steps_begin 3
  run "Writing the filter" bash -c "mkdir -p '$(dirname "$H2_F2B_FILTER")' && $(declare -f h2_panel_filter) && h2_panel_filter > '$H2_F2B_FILTER'" || { finish 1; return 1; }
  run "Writing the jail" h2_panel_jail || { finish 1; return 1; }
  run "Reloading Fail2ban" bash -c "fail2ban-client reload >/dev/null 2>&1 || systemctl restart fail2ban"
  finish $?
  command -v fail2ban-regex >/dev/null 2>&1 && {
    local t='{"log":"198.51.100.9 - - [01/Jan/2026:00:00:00 +0000] \"POST /api/auth/login HTTP/1.1\" 401 52 \"-\" \"curl\"\n","stream":"stdout"}'
    fail2ban-regex "$t" "$H2_F2B_FILTER" 2>&1 | grep -E 'Lines:' | sed 's/^/    self-test: /'; }
}
h2_panel_jail() {
  mkdir -p "$(dirname "$H2_F2B_JAIL")" || return 1
  {
    echo "# Managed by server-setup.sh on $(date '+%F %T')"
    echo "[server-setup-panel]"
    echo "enabled   = true"
    echo "backend   = auto"
    echo "filter    = server-setup-panel"
    echo "logpath   = /var/lib/docker/containers/*/*-json.log"
    echo "maxretry  = 6"
    echo "findtime  = 10m"
    echo "bantime   = 1h"
    echo "# banned IPs are dropped before Docker's published ports and on the host itself"
    echo "action    = iptables-multiport[name=panel, port=\"http,https\", protocol=tcp, chain=DOCKER-USER]"
    echo "            iptables-multiport[name=panel-host, port=\"http,https\", protocol=tcp, chain=INPUT]"
  } > "$H2_F2B_JAIL"
}

# ---------- 4. torrent blocking ----------
H2_TB_STRINGS=("BitTorrent protocol" "peer_id=" "info_hash" "get_peers" "announce_peer" "find_node" ".torrent" "announce.php?passkey=")
h2_tb_on() { [[ -f $H2_TB_UNIT ]] && systemctl is-enabled server-setup-torrent.service >/dev/null 2>&1; }
h2_tb_script() {
  local s
  echo '#!/bin/bash'
  echo '# Managed by server-setup.sh. start = drop BitTorrent traffic leaving this server, stop = remove the rules.'
  echo 'IPT=$(command -v iptables) || exit 0'
  echo 'del() { while $IPT -D "$1" -j SS_TORRENT 2>/dev/null; do :; done; }'
  echo 'del FORWARD; del OUTPUT; $IPT -F SS_TORRENT 2>/dev/null; $IPT -X SS_TORRENT 2>/dev/null'
  echo '[ "$1" = stop ] && exit 0'
  echo '$IPT -N SS_TORRENT || exit 1'
  for s in "${H2_TB_STRINGS[@]}"; do echo "\$IPT -A SS_TORRENT -m string --string '$s' --algo bm -j DROP"; done
  echo '$IPT -A SS_TORRENT -j RETURN'
  echo '$IPT -I FORWARD 1 -j SS_TORRENT; $IPT -I OUTPUT 1 -j SS_TORRENT'
}
h2_tb_enable() {
  command -v iptables >/dev/null 2>&1 || pm_install iptables || return 1
  mkdir -p "$(dirname "$H2_TB_SCRIPT")" "$(dirname "$H2_TB_UNIT")" || return 1
  h2_tb_script > "$H2_TB_SCRIPT"; chmod 755 "$H2_TB_SCRIPT"
  cat > "$H2_TB_UNIT" <<U
[Unit]
Description=Drop BitTorrent traffic (server-setup)
After=network-online.target docker.service ufw.service
Wants=network-online.target

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=$H2_TB_SCRIPT start
ExecStop=$H2_TB_SCRIPT stop

[Install]
WantedBy=multi-user.target
U
  systemctl daemon-reload && systemctl enable --now server-setup-torrent.service
}
h2_tb_disable() { systemctl disable --now server-setup-torrent.service >/dev/null 2>&1; bash "$H2_TB_SCRIPT" stop 2>/dev/null; rm -f "$H2_TB_UNIT" "$H2_TB_SCRIPT"; systemctl daemon-reload >/dev/null 2>&1; return 0; }
h2_torrent_menu() {
  section "Block torrents"
  info "Drops packets that contain BitTorrent signatures (handshake, DHT, tracker announce) on the way out."
  info "Why: many hosting providers suspend servers after an abuse report about torrent traffic through a VPN."
  info "Limits: it cannot see encrypted torrent traffic. Also add the Xray rule below for protocol detection."
  h2_tb_on && ok "Blocking is on." || info "Blocking is off."
  local -a items=("Turn on" "Turn off" "Show how many packets were dropped" "Show the Xray rule for the panel" "Back")
  local -a descs=("Install the rules and start them at every boot" "Remove the rules" "Packet counters per signature" "Paste it into your Config Profile in the panel" "Return")
  choose "What do you want to do?" items descs 0
  case $MENU_SEL in
    0) steps_begin 2; run "Checking that the kernel supports string matching" h2_tb_check || { finish 1; return 1; }
       run "Installing and starting the rules" h2_tb_enable; finish $? ;;
    1) steps_begin 1; run "Removing the rules" h2_tb_disable; finish $? ;;
    2) iptables -L SS_TORRENT -v -n 2>/dev/null | sed 's/^/    /' || info "No rules loaded." ;;
    3) h2_tb_xray ;;
  esac
}
h2_tb_check() {
  command -v iptables >/dev/null 2>&1 || pm_install iptables || return 1
  modprobe xt_string 2>/dev/null
  iptables -N SS_TB_PROBE 2>/dev/null && iptables -A SS_TB_PROBE -m string --string x --algo bm -j DROP 2>/dev/null; local rc=$?
  iptables -F SS_TB_PROBE 2>/dev/null; iptables -X SS_TB_PROBE 2>/dev/null
  (( rc == 0 )) || { echo "This kernel has no iptables string match (xt_string). Use the Xray rule instead."; return 1; }
}
h2_tb_xray() {
  info "In the panel: Config Profiles › your profile. Add an outbound and a routing rule:"
  cat <<'X' | sed 's/^/    /'
"outbounds": [ { "tag": "BLOCK", "protocol": "blackhole" } ],
"routing": { "rules": [ { "type": "field", "protocol": ["bittorrent"], "outboundTag": "BLOCK" } ] }
X
  info "Keep the rest of your profile as it is; merge these two lines into the existing sections."
}
h2_cli_torrent() {
  case ${1:-status} in
    on)  h2_tb_check && h2_tb_enable && echo "torrent blocking: on" ;;
    off) h2_tb_disable; echo "torrent blocking: off" ;;
    status|"") if h2_tb_on; then echo "torrent blocking: on"; else echo "torrent blocking: off"; fi ;;
    *) echo "usage: --torrent-block on|off|status"; return 2 ;;
  esac
}

# ---------- 5. kernel hardening ----------
h2_kernel_on() { [[ -f $H2_SYSCTL ]]; }
h2_kernel_conf() {
  cat <<'K'
# Managed by server-setup.sh: safe kernel hardening for a VPN / proxy server.
# Not touched on purpose: net.ipv4.ip_forward (a VPN needs it), strict rp_filter (breaks asymmetric routing).
net.ipv4.tcp_syncookies = 1
net.ipv4.conf.all.rp_filter = 2
net.ipv4.conf.default.rp_filter = 2
net.ipv4.conf.all.accept_redirects = 0
net.ipv4.conf.default.accept_redirects = 0
net.ipv6.conf.all.accept_redirects = 0
net.ipv6.conf.default.accept_redirects = 0
net.ipv4.conf.all.send_redirects = 0
net.ipv4.conf.default.send_redirects = 0
net.ipv4.conf.all.accept_source_route = 0
net.ipv4.conf.default.accept_source_route = 0
net.ipv4.icmp_echo_ignore_broadcasts = 1
net.ipv4.icmp_ignore_bogus_error_responses = 1
net.ipv4.tcp_rfc1337 = 1
kernel.kptr_restrict = 2
kernel.dmesg_restrict = 1
kernel.unprivileged_bpf_disabled = 1
fs.protected_hardlinks = 1
fs.protected_symlinks = 1
fs.suid_dumpable = 0
K
}
h2_kernel_menu() {
  section "Kernel hardening"
  h2_kernel_conf | grep -v '^#' | sed 's/^/    /'; echo
  h2_kernel_on && ok "Applied ($H2_SYSCTL)." || info "Not applied."
  local -a items=("Apply" "Undo" "Back") descs=("Write the file and load it now" "Delete the file (values return after a reboot)" "Return")
  choose "What do you want to do?" items descs 0
  case $MENU_SEL in
    0) steps_begin 1; run "Writing and loading the settings" h2_kernel_apply; finish $? ;;
    1) steps_begin 1; run "Removing the settings" h2_kernel_remove; finish $? ;;
  esac
}
h2_kernel_apply() { mkdir -p "$(dirname "$H2_SYSCTL")" && h2_kernel_conf > "$H2_SYSCTL" && { sysctl -e -p "$H2_SYSCTL" >/dev/null 2>&1 || true; }; }
h2_kernel_remove() { rm -f "$H2_SYSCTL"; sysctl --system >/dev/null 2>&1 || true; }
h2_cli_kernel() {
  case ${1:-status} in
    on) h2_kernel_apply && echo "kernel hardening: on" ;; off) h2_kernel_remove; echo "kernel hardening: off" ;;
    status|"") if h2_kernel_on; then echo "kernel hardening: on"; else echo "kernel hardening: off"; fi ;;
    *) echo "usage: --harden-kernel on|off|status"; return 2 ;;
  esac
}

# ---------- 6. CrowdSec ----------
h2_cs_on() { systemctl is-active --quiet crowdsec 2>/dev/null; }
h2_crowdsec_menu() {
  declare -F csx_menu >/dev/null && { csx_menu; return; }
  need_debian_family "CrowdSec setup here uses apt" || return 1
  section "CrowdSec"
  info "CrowdSec reads your logs, bans attackers and shares/receives a community blocklist. It runs next to Fail2ban."
  warn "Untested on real servers by this tool. It adds CrowdSec's official apt repository (packagecloud) to this server."
  h2_cs_on && ok "CrowdSec is running." || info "CrowdSec is not running."
  local -a items=("Install" "Show decisions (current bans)" "Remove" "Back") descs=("Official repository + engine + firewall bouncer" "cscli decisions list" "Stop and uninstall" "Return")
  choose "What do you want to do?" items descs 0
  case $MENU_SEL in
    0) confirm "Add the CrowdSec repository and install it?" 1 || return 0
       steps_begin 3
       run "Adding the CrowdSec repository" h2_cs_repo || { finish 1; return 1; }
       run "Installing CrowdSec and the firewall bouncer" pm_install crowdsec crowdsec-firewall-bouncer-iptables || { finish 1; return 1; }
       run "Starting the services" bash -c "systemctl enable --now crowdsec crowdsec-firewall-bouncer"
       finish $? ;;
    1) cscli decisions list 2>&1 | sed 's/^/    /' ;;
    2) steps_begin 1; run "Removing CrowdSec" bash -c "apt-get -y purge crowdsec crowdsec-firewall-bouncer-iptables; rm -f /etc/apt/sources.list.d/crowdsec_crowdsec.list"; finish $? ;;
  esac
}
h2_cs_repo() {
  local t; t=$(mktemp /tmp/crowdsec-repo.XXXXXX) || return 1
  curl -fsSL --proto '=https' --max-time 60 -o "$t" https://install.crowdsec.net || { rm -f "$t"; return 1; }
  bash -n "$t" || { rm -f "$t"; echo "downloaded file is not a valid script"; return 1; }
  echo "installer sha256: $(sha256sum "$t" | cut -d' ' -f1)"
  bash "$t" </dev/null; local rc=$?; rm -f "$t"; return $rc
}

# ---------- 7. Lynis & ClamAV ----------
h2_scan_menu() {
  sub_menu "Security › Scanners" \
    "Lynis audit|Hardening index and the top suggestions (read-only scan)|h2_lynis" \
    "ClamAV malware scan|Scans the typical places an attacker would use. Run on demand|h2_clamav"
}
h2_lynis() {
  need_debian_family "Lynis from apt" || return 1
  section "Lynis audit"
  steps_begin 2
  command -v lynis >/dev/null 2>&1 || run "Installing Lynis" pm_install lynis || { finish 1; return 1; }
  run "Auditing the system (1-3 minutes)" bash -c "lynis audit system --quick --no-colors > '$SS_STATE/lynis-last.log' 2>&1; true" ; finish 0
  local rep=${LYNIS_REPORT:-/var/log/lynis-report.dat} hi
  hi=$(sed -n 's/^hardening_index=//p' "$rep" 2>/dev/null | head -n 1)
  [[ -n $hi ]] && { h2_score_line "$hi"; }
  echo; info "Warnings:";    sed -n 's/^warning\[\]=//p' "$rep" 2>/dev/null | cut -d'|' -f1,2 | head -n 8 | sed 's/^/    /'
  info "Suggestions:"; sed -n 's/^suggestion\[\]=//p' "$rep" 2>/dev/null | cut -d'|' -f1,2 | head -n 10 | sed 's/^/    /'
  info "Full log: $SS_STATE/lynis-last.log   report: $rep"
}
h2_score_line() {   # 0-100
  dash_bar "$1" 30; printf '  Hardening index  %s  %s%s/100%s\n' "$DASH_BAR" "$BOLD" "$1" "$RST"
}
h2_clamav() {
  need_debian_family "ClamAV from apt" || return 1
  section "ClamAV malware scan"
  warn "ClamAV needs about 1 GB of RAM while it loads its signatures. Not for tiny servers."
  confirm "Install ClamAV (if needed), update the signatures and scan now?" 1 || return 0
  local dirs=(/root /home /opt /srv /var/www /tmp /var/tmp /usr/local) d; local -a sd=()
  for d in "${dirs[@]}"; do [[ -d $d ]] && sd+=("$d"); done
  steps_begin 3
  command -v clamscan >/dev/null 2>&1 || run "Installing ClamAV" pm_install clamav || { finish 1; return 1; }
  run "Updating the signatures" bash -c "systemctl stop clamav-freshclam >/dev/null 2>&1; freshclam >/dev/null 2>&1; systemctl start clamav-freshclam >/dev/null 2>&1; true"
  run "Scanning ${sd[*]}" bash -c "clamscan -ri --exclude-dir='^/proc' --exclude-dir='^/sys' ${sd[*]} > '$SS_STATE/clamav-last.log' 2>&1; true"
  finish 0
  local inf; inf=$(sed -n 's/^Infected files: //p' "$SS_STATE/clamav-last.log" 2>/dev/null)
  if [[ ${inf:-0} == 0 ]]; then ok "No infected files found."; else err "Infected files: $inf"; grep 'FOUND' "$SS_STATE/clamav-last.log" | head -n 15 | sed 's/^/    /'; fi
  info "Log: $SS_STATE/clamav-last.log"
}
#<<END:hard2>>

#<<MODULE:perf>>
# ============================================================
#  PERF · speed and network
#    connection capacity (conntrack, file limits) · zram · traffic statistics (vnstat) · speed / latency / MTU test
#    DNS resolvers (systemd-resolved) · IPv6 switch · weekly TRIM · disk clean-up
#  Everything is opt-in and reversible: each item writes one file of its own and "Undo" removes it.
# ============================================================
PF_CAP="${PF_CAP:-$SS_ROOT/etc/sysctl.d/99-server-setup-capacity.conf}"
PF_LIM_SYSD="${PF_LIM_SYSD:-$SS_ROOT/etc/systemd/system.conf.d/90-server-setup-limits.conf}"
PF_LIM_SEC="${PF_LIM_SEC:-$SS_ROOT/etc/security/limits.d/90-server-setup.conf}"
PF_IPV6="${PF_IPV6:-$SS_ROOT/etc/sysctl.d/96-server-setup-ipv6.conf}"
PF_DNS="${PF_DNS:-$SS_ROOT/etc/systemd/resolved.conf.d/90-server-setup.conf}"
PF_ZRAM="${PF_ZRAM:-$SS_ROOT/etc/default/zramswap}"
PF_PROC="${PF_PROC:-/proc}"

register_module_perf() {
  register_task "System" perf "Speed & network" "Connection capacity for many VPN users, zram, weekly TRIM;Traffic statistics, speed / latency / MTU test;DNS resolvers, IPv6 switch, disk clean-up" perf_menu perf_badge 0
  register_cli --speedtest pf_cli_speedtest "download speed, latency and path MTU"
  register_cli --traffic   pf_cli_traffic   "traffic of this month (needs vnstat)"
}
perf_menu() {
  sub_menu "System › Speed & network" \
    "Connection capacity|Conntrack table and file limits sized for your RAM (many simultaneous VPN users)|pf_cap_menu|pf_badge_cap" \
    "zram (compressed RAM swap)|More usable memory on small servers, no disk wear|pf_zram_menu|pf_badge_zram" \
    "Traffic statistics (vnstat)|Daily and monthly traffic of this server, monthly quota|pf_vnstat_menu|pf_badge_vnstat" \
    "Speed, latency and MTU test|Download speed, ping to public resolvers, path MTU|pf_test_run" \
    "DNS resolvers|Fast cached resolvers through systemd-resolved|pf_dns_menu|pf_badge_dns" \
    "IPv6 switch|Turn IPv6 on or off for the whole server|pf_ipv6_menu|pf_badge_ipv6" \
    "Weekly TRIM|Keeps SSD / virtual disks fast|pf_trim_menu|pf_badge_trim" \
    "Disk clean-up|Package cache, old logs, unused packages. Shows how much was freed|pf_clean_menu"
}
perf_badge() {
  local n=0
  pf_cap_on && n=$((n+1)); pf_zram_on && n=$((n+1)); pf_vn_on && n=$((n+1)); pf_dns_on && n=$((n+1)); pf_trim_on && n=$((n+1))
  if (( n >= 3 )); then printf '%s● %d/5 on' "$GRN" "$n"; elif (( n > 0 )); then printf '%s● %d/5 on' "$YEL" "$n"; else printf '%s○ 0/5 on' "$GRY"; fi
}
pf_b() { if "$1"; then printf '%s● %s' "$GRN" "${2:-on}"; else printf '%s○ off' "$GRY"; fi; }
pf_badge_cap()    { pf_b pf_cap_on; }
pf_badge_zram()   { pf_b pf_zram_on; }
pf_badge_vnstat() { pf_b pf_vn_on running; }
pf_badge_dns()    { pf_b pf_dns_on; }
pf_badge_trim()   { pf_b pf_trim_on; }
pf_badge_ipv6()   { if pf_ipv6_enabled; then printf '%s● on' "$GRN"; else printf '%s○ off' "$YEL"; fi; }
pf_in_container() { [[ -n ${SS_FAKE_CONTAINER:-} ]] && return 0; systemd-detect-virt -cq 2>/dev/null; }
pf_ram_mb() { awk '/^MemTotal/ {print int($2/1024)}' "${SERVER_SETUP_MEMINFO:-/proc/meminfo}" 2>/dev/null; }
# a small on / undo menu used by most items here:  pf_toggle_menu "Title" on_fn apply_fn remove_fn "apply text" "undo text"
pf_toggle_menu() {
  local title=$1 on=$2 apply=$3 remove=$4 t1=$5 t2=$6
  local -a items=("Apply" "Undo" "Back") descs=("$t1" "$t2" "Return")
  "$on" && ok "$title is on." || info "$title is off."
  choose "What do you want to do?" items descs 0
  case $MENU_SEL in
    0) steps_begin 1; run "$t1" "$apply"; finish $? ;;
    1) steps_begin 1; run "$t2" "$remove"; finish $? ;;
  esac
}

# ---------- connection capacity ----------
pf_cap_on() { [[ -f $PF_CAP ]]; }
pf_cap_values() {   # MB of RAM -> prints: conntrack_max hashsize nofile syn_backlog
  local mb=${1:-1024} ct
  ct=$(( mb * 64 ))                            # about 64 tracked connections per MB, the usual rule of thumb
  (( ct < 65536 )) && ct=65536
  (( ct > 2097152 )) && ct=2097152
  printf '%s %s %s %s' "$ct" "$(( ct / 4 ))" 1048576 $(( mb >= 4096 ? 16384 : mb >= 1024 ? 8192 : 4096 ))
}
pf_cap_conf() {   # MB
  local ct hs nf sb; read -r ct hs nf sb < <(pf_cap_values "$1")
  cat <<CONF
# Managed by server-setup.sh: connection capacity sized for $1 MB of RAM. Undo = delete this file.
net.netfilter.nf_conntrack_max = $ct
net.nf_conntrack_max = $ct
net.netfilter.nf_conntrack_tcp_timeout_established = 3600
net.netfilter.nf_conntrack_tcp_timeout_time_wait = 30
net.core.somaxconn = 8192
net.ipv4.tcp_max_syn_backlog = $sb
net.ipv4.tcp_fin_timeout = 15
net.ipv4.tcp_tw_reuse = 1
net.ipv4.tcp_keepalive_time = 600
net.ipv4.tcp_keepalive_intvl = 30
net.ipv4.tcp_keepalive_probes = 5
net.ipv4.ip_local_port_range = 10240 65535
fs.nr_open = $nf
fs.file-max = $nf
CONF
}
pf_cap_apply() {
  local mb ct hs nf sb; mb=$(pf_ram_mb); [[ $mb =~ ^[0-9]+$ ]] || mb=1024
  read -r ct hs nf sb < <(pf_cap_values "$mb")
  mkdir -p "$(dirname "$PF_CAP")" "$(dirname "$PF_LIM_SYSD")" "$(dirname "$PF_LIM_SEC")" || return 1
  pf_cap_conf "$mb" > "$PF_CAP" || return 1
  printf '# Managed by server-setup.sh\n[Manager]\nDefaultLimitNOFILE=%s\n' "$nf" > "$PF_LIM_SYSD"
  printf '# Managed by server-setup.sh\n*    soft nofile %s\n*    hard nofile %s\nroot soft nofile %s\nroot hard nofile %s\n' "$nf" "$nf" "$nf" "$nf" > "$PF_LIM_SEC"
  modprobe nf_conntrack >/dev/null 2>&1 || true
  [[ -w /sys/module/nf_conntrack/parameters/hashsize ]] && echo "$hs" > /sys/module/nf_conntrack/parameters/hashsize 2>/dev/null
  sysctl -e -p "$PF_CAP" >/dev/null 2>&1 || true
  return 0
}
pf_cap_remove() { rm -f "$PF_CAP" "$PF_LIM_SYSD" "$PF_LIM_SEC"; sysctl --system >/dev/null 2>&1 || true; return 0; }
pf_cap_menu() {
  section "Connection capacity"
  local mb ct hs nf sb; mb=$(pf_ram_mb); [[ $mb =~ ^[0-9]+$ ]] || mb=1024
  read -r ct hs nf sb < <(pf_cap_values "$mb")
  printf '    RAM %s MB  ->  tracked connections %s · open files %s · SYN backlog %s\n\n' "$mb" "$ct" "$nf" "$sb"
  info "Default Linux limits drop connections (\"nf_conntrack: table full\") on a busy VPN server. Services pick up the file limits after a restart or reboot."
  pf_toggle_menu "Connection capacity" pf_cap_on pf_cap_apply pf_cap_remove "Writing limits and loading them" "Removing the limits"
}

# ---------- zram ----------
pf_zram_on() { [[ -f $PF_ZRAM ]] && grep -q 'server-setup' "$PF_ZRAM" 2>/dev/null; }
pf_zram_apply() {
  pm_install zram-tools || return 1
  mkdir -p "$(dirname "$PF_ZRAM")" || return 1
  printf '# Managed by server-setup.sh\nALGO=zstd\nPERCENT=50\nPRIORITY=100\n' > "$PF_ZRAM"
  systemctl enable zramswap >/dev/null 2>&1 || true
  systemctl restart zramswap >/dev/null 2>&1 || true
  return 0
}
pf_zram_remove() { systemctl disable --now zramswap >/dev/null 2>&1 || true; rm -f "$PF_ZRAM"; return 0; }
pf_zram_menu() {
  section "zram (compressed RAM swap)"
  need_debian_family "zram" || return 1
  pf_in_container && { err "This is a container: swap devices cannot be created here."; return 1; }
  info "Compressed swap in RAM (50% of RAM, zstd). Roughly doubles the usable memory of small VPS plans without wearing the disk."
  swapon --show 2>/dev/null | sed 's/^/    /'
  pf_toggle_menu "zram" pf_zram_on pf_zram_apply pf_zram_remove "Installing and starting zram" "Stopping zram"
}

# ---------- traffic statistics ----------
PF_QUOTA_KEY="traffic_quota_gb"
pf_vn_on() { systemctl is-active vnstat >/dev/null 2>&1; }
pf_month_bytes() {   # [interface] -> total (rx+tx) bytes of the current month, empty when unknown
  command -v vnstat >/dev/null 2>&1 || return 1
  local line; line=$(vnstat --oneline b ${1:+-i "$1"} 2>/dev/null | head -n 1)
  [[ -n $line ]] || return 1
  awk -F';' '{ if ($11 ~ /^[0-9]+$/) print $11; else exit 1 }' <<<"$line"
}
pf_vnstat_install() { pm_install vnstat || return 1; systemctl enable --now vnstat >/dev/null 2>&1; return 0; }
pf_vnstat_menu() {
  section "Traffic statistics (vnstat)"
  need_debian_family "vnstat" || return 1
  local q; q=$(cfg_get "$MON_CONF" "$PF_QUOTA_KEY" 0)
  local -a items=("Install and start vnstat" "Show the last days and months" "Set the monthly quota alert" "Back") descs=("Counts traffic from now on (history starts empty)" "Daily and monthly numbers" "Current: ${q:-0} GB (0 = off). The monitor warns at 80% and 100%" "Return")
  pf_vn_on && ok "vnstat is running." || info "vnstat is not running."
  choose "What do you want to do?" items descs 0
  case $MENU_SEL in
    0) steps_begin 1; run "Installing vnstat" pf_vnstat_install; finish $? ;;
    1) if command -v vnstat >/dev/null 2>&1; then vnstat -d 7 2>/dev/null; vnstat -m 6 2>/dev/null; else err "vnstat is not installed."; fi ;;
    2) ask_line "Monthly traffic limit in GB (0 turns the alert off)"
       if [[ $REPLY_LINE =~ ^[0-9]+$ ]]; then ss_dirs; cfg_set "$MON_CONF" "$PF_QUOTA_KEY" "$REPLY_LINE"; ok "Saved: $REPLY_LINE GB."; else err "Please enter a number."; fi ;;
  esac
}
pf_cli_traffic() {
  local b; b=$(pf_month_bytes "${1:-}") || { echo "vnstat has no data (install it: Speed & network › Traffic statistics)"; return 1; }
  dash_hr "$b"; echo "this month: $DASH_HR ($b bytes)"
}

# ---------- speed, latency, MTU ----------
PF_SPEED_URLS=("https://speed.cloudflare.com/__down?bytes=50000000" "https://proof.ovh.net/files/10Mb.dat" "https://speed.hetzner.de/10MB.bin")
PF_PING_HOSTS=("1.1.1.1" "8.8.8.8" "9.9.9.9")
pf_speed() {   # url -> bytes per second (integer), empty on failure
  local v; v=$(curl -fsSL -o /dev/null --max-time "${PF_SPEED_SECS:-12}" -w '%{speed_download}' "$1" 2>/dev/null) || true
  [[ $v =~ ^[0-9]+ ]] && (( ${v%%.*} > 0 )) && printf '%s' "${v%%.*}"
  return 0
}
pf_ping_avg() {   # host -> average ms (one decimal), empty on failure
  ping -c 4 -W 2 -q "$1" 2>/dev/null | awk -F'[/ =]+' '/^(rtt|round-trip)/ {print $7}' | head -n 1
}
pf_mtu() {   # host -> path MTU (empty if the probe is blocked)
  local lo=1200 hi=1472 mid best=0
  ping -c1 -W2 -M do -s "$lo" "$1" >/dev/null 2>&1 || return 1
  while (( lo <= hi )); do
    mid=$(( (lo + hi) / 2 ))
    if ping -c1 -W2 -M do -s "$mid" "$1" >/dev/null 2>&1; then best=$mid; lo=$(( mid + 1 )); else hi=$(( mid - 1 )); fi
  done
  (( best )) && printf '%s' $(( best + 28 ))
}
pf_test_run() {
  section "Speed, latency and MTU test"
  local u bps mbit h ms mtu pct n=0
  printf '  %sDownload%s\n' "$BOLD" "$RST"
  for u in "${PF_SPEED_URLS[@]}"; do
    bps=$(pf_speed "$u"); h=${u#*://}; h=${h%%/*}
    if [[ -n $bps ]] && (( bps > 0 )); then
      mbit=$(( bps * 8 / 1000000 )); pct=$(( mbit > 1000 ? 100 : mbit / 10 )); (( pct > 100 )) && pct=100
      dash_bar "$pct" 24; dash_hr_rate "$bps"
      printf '    %-26s %s %s%s%s  (%s Mbit/s)\n' "$h" "$DASH_BAR" "$BOLD" "$DASH_HR" "$RST" "$mbit"; n=$((n+1))
    else printf '    %-26s %sno answer%s\n' "$h" "$GRY" "$RST"; fi
  done
  printf '\n  %sLatency%s (average of 4 pings)\n' "$BOLD" "$RST"
  for h in "${PF_PING_HOSTS[@]}"; do
    ms=$(pf_ping_avg "$h")
    if [[ -n $ms ]]; then printf '    %-26s %s%s ms%s\n' "$h" "$BOLD" "$ms" "$RST"; n=$((n+1)); else printf '    %-26s %sno answer%s\n' "$h" "$GRY" "$RST"; fi
  done
  printf '\n  %sPath MTU%s\n' "$BOLD" "$RST"
  mtu=$(pf_mtu 1.1.1.1)
  if [[ -n $mtu ]]; then
    if (( mtu >= 1500 )); then ok "MTU $mtu: normal."; else warn "MTU $mtu is below 1500: set the same MTU on your tunnels (a wrong value makes sites hang)."; fi
  else info "The MTU probe is blocked on this network."; fi
  (( n )) || { err "No test target answered: this server may block outgoing traffic."; return 1; }
  return 0
}
pf_cli_speedtest() {
  local u bps ms mtu
  for u in "${PF_SPEED_URLS[@]}"; do bps=$(pf_speed "$u"); [[ -n $bps ]] && { echo "download: $(( bps * 8 / 1000000 )) Mbit/s (${u#*://})"; break; }; done
  [[ -n ${bps:-} ]] || echo "download: no answer"
  ms=$(pf_ping_avg 1.1.1.1); echo "latency 1.1.1.1: ${ms:--} ms"
  mtu=$(pf_mtu 1.1.1.1); echo "mtu: ${mtu:--}"
}

# ---------- DNS ----------
pf_dns_on() { [[ -f $PF_DNS ]]; }
pf_dns_resolved() { systemctl is-active systemd-resolved >/dev/null 2>&1; }
pf_dns_write() {   # "dns servers" "fallback"
  mkdir -p "$(dirname "$PF_DNS")" || return 1
  printf '# Managed by server-setup.sh\n[Resolve]\nDNS=%s\nFallbackDNS=%s\nCache=yes\nDNSStubListener=yes\n' "$1" "$2" > "$PF_DNS"
  systemctl restart systemd-resolved >/dev/null 2>&1 || true
}
pf_dns_remove() { rm -f "$PF_DNS"; systemctl restart systemd-resolved >/dev/null 2>&1 || true; return 0; }
pf_dns_menu() {
  section "DNS resolvers"
  pf_dns_resolved || { err "systemd-resolved is not active on this system, so the change would have no effect."; return 1; }
  pf_dns_on && ok "Custom resolvers are set." || info "The provider's default resolvers are used."
  local -a items=("Cloudflare (1.1.1.1)" "Google (8.8.8.8)" "Quad9 (9.9.9.9)" "Undo" "Back") descs=("Fast, no logging promises" "Widely reachable" "Blocks known malware domains" "Provider default again" "Return")
  choose "Which resolvers?" items descs 0
  case $MENU_SEL in
    0) steps_begin 1; run "Setting Cloudflare" pf_dns_write "1.1.1.1 1.0.0.1" "8.8.8.8 9.9.9.9"; finish $? ;;
    1) steps_begin 1; run "Setting Google" pf_dns_write "8.8.8.8 8.8.4.4" "1.1.1.1 9.9.9.9"; finish $? ;;
    2) steps_begin 1; run "Setting Quad9" pf_dns_write "9.9.9.9 149.112.112.112" "1.1.1.1 8.8.8.8"; finish $? ;;
    3) steps_begin 1; run "Removing the setting" pf_dns_remove; finish $? ;;
  esac
}

# ---------- IPv6 ----------
pf_ipv6_enabled() { [[ $(cat "$PF_PROC/sys/net/ipv6/conf/all/disable_ipv6" 2>/dev/null) != 1 ]]; }
pf_ipv6_off() { mkdir -p "$(dirname "$PF_IPV6")" && printf '# Managed by server-setup.sh\nnet.ipv6.conf.all.disable_ipv6 = 1\nnet.ipv6.conf.default.disable_ipv6 = 1\n' > "$PF_IPV6" && { sysctl -e -p "$PF_IPV6" >/dev/null 2>&1 || true; }; }
pf_ipv6_on()  { rm -f "$PF_IPV6"; sysctl -e -w net.ipv6.conf.all.disable_ipv6=0 net.ipv6.conf.default.disable_ipv6=0 >/dev/null 2>&1 || true; return 0; }
pf_ipv6_menu() {
  section "IPv6 switch"
  pf_ipv6_enabled && ok "IPv6 is on." || info "IPv6 is off."
  info "Turn it off if your provider's IPv6 is slow or leaks. Panel, nodes and certificates keep working over IPv4."
  local -a items=("Turn IPv6 off" "Turn IPv6 on" "Back") descs=("Writes a sysctl file and applies it" "Removes the file" "Return")
  choose "What do you want to do?" items descs 2
  case $MENU_SEL in
    0) if [[ ${SSH_CLIENT:-} == *:* ]]; then err "You are connected over IPv6: turning it off would cut this session."; return 1; fi
       steps_begin 1; run "Turning IPv6 off" pf_ipv6_off; finish $? ;;
    1) steps_begin 1; run "Turning IPv6 on" pf_ipv6_on; finish $? ;;
  esac
}

# ---------- weekly TRIM ----------
pf_trim_on() { systemctl is-enabled fstrim.timer >/dev/null 2>&1; }
pf_trim_apply() { systemctl enable --now fstrim.timer >/dev/null 2>&1; }
pf_trim_remove() { systemctl disable --now fstrim.timer >/dev/null 2>&1; return 0; }
pf_trim_menu() {
  section "Weekly TRIM"
  pf_in_container && { err "This is a container: the host trims the disk."; return 1; }
  info "Tells the disk which blocks are free. Keeps SSD and thin-provisioned virtual disks fast."
  pf_toggle_menu "Weekly TRIM" pf_trim_on pf_trim_apply pf_trim_remove "Enabling the weekly TRIM timer" "Disabling the timer"
}

# ---------- disk clean-up ----------
pf_free_bytes() { df --output=avail -B1 "${1:-/}" 2>/dev/null | tail -n 1 | tr -d ' '; }
pf_clean_run() {
  apt-get clean >/dev/null 2>&1 || true
  "${APT[@]}" autoremove --purge >/dev/null 2>&1 || true
  journalctl --vacuum-time=14d >/dev/null 2>&1 || true
  return 0
}
pf_clean_menu() {
  section "Disk clean-up"
  need_debian_family "Clean-up" || return 1
  local before after d; before=$(pf_free_bytes /)
  info "Removes the package cache and unused packages, and trims the system journal to 14 days. Docker images and your data are not touched."
  confirm "Clean now?" 1 || { info "Cancelled."; return 0; }
  steps_begin 1; run "Cleaning packages and logs" pf_clean_run; finish $?
  after=$(pf_free_bytes /)
  if [[ $before =~ ^[0-9]+$ && $after =~ ^[0-9]+$ ]]; then d=$(( after - before )); (( d < 0 )) && d=0; dash_hr "$d"; ok "Freed: $DASH_HR"; fi
}
#<<END:perf>>

#<<MODULE:notif>>
# ============================================================
#  NOTIF · more ways to be told, and more things to be told about
#    channels: ntfy · Discord · generic webhook · e-mail (SMTP)  (next to Telegram, every alert goes to all of them)
#    daily / weekly report · external heartbeat (dead-man switch)
#    extra checks: monthly traffic quota · CPU temperature · inodes · sudden drop of connections
#
#  ADD ANOTHER CHANNEL:  write  nt_send_<name> TEXT  (return 0 on delivery, set NT_ERR on failure),
#                        add <name> to NT_CHANNELS and a case in nt_conf_ok.
#  Secrets live in notify.conf (mode 600) and reach curl through its config on stdin, never through the command line.
# ============================================================
NT_CHANNELS=(ntfy discord webhook email)
NT_ERR=""; NT_SENT=0; NT_CONF=0
NT_REPORT_TIMER="server-setup-report"
NT_SYSFS="${NT_SYSFS:-/sys}"
MON_ALL_CHECKS+=(traffic temp inodes conns)

register_module_notif() {
  register_task "Monitor" nt_chan   "Notification channels" "ntfy, Discord, webhook, e-mail next to Telegram;External heartbeat (alerts you when this server goes silent);Test every channel" nt_menu nt_badge 0
  register_task "Monitor" nt_report "Daily / weekly report" "A short status summary at a time you choose;CPU, RAM, disks, traffic, bans, updates, backup" nt_report_menu nt_report_badge 0
  register_cli --report      nt_cli_report "send the status report now: --report [daily|weekly] [--print]"
  register_cli --notify-test nt_cli_test   "send a test message to every configured channel"
}
nt_check_desc() {
  case $1 in
    traffic) printf 'Monthly traffic quota (80%% and 100%%), needs vnstat' ;;
    temp)    printf 'CPU temperature (only where the server exposes a sensor)' ;;
    inodes)  printf 'Inode usage of the root filesystem' ;;
    nodes)   declare -F vp_check_desc >/dev/null && vp_check_desc nodes ;;
    conns)   printf 'Sudden drop of established connections (users cannot connect)' ;;
  esac
}
nt_thresholds() {
  mon_num cpu_temp_c "Alert when the CPU is hotter than (°C)" 85 50 110 || return 1
  mon_num inode_pct "Alert when inode usage is above (%)" 90 50 99 || return 1
  mon_num conn_drop_pct "Alert when connections fall below this % of the usual number" 40 5 90 || return 1
}
nt_cfg() { cfg_get "$NOTIFY_CONF" "$1" "${2:-}"; }

# ---------- helpers ----------
nt_url_ok() { [[ $1 =~ ^https?://[^[:space:]\"\\\']+$ ]]; }
nt_json() {   # escape a string for JSON
  local s; s=$(printf '%s' "$1" | tr -d '\000-\010\013\014\016-\037')
  s=${s//\\/\\\\}; s=${s//\"/\\\"}; s=${s//$'\n'/\\n}; s=${s//$'\t'/\\t}
  printf '%s' "$s"
}
nt_title() { tg_host; }
# nt_http URL [extra config lines...] -- reads the request body from stdin when NT_BODY_FILE is set; prints the HTTP code
nt_http() {
  local url=$1; shift
  local -a args=(-sS -m "${NT_TIMEOUT:-20}" -o /dev/null -w '%{http_code}' -K -)
  [[ -n ${NT_BODY_FILE:-} ]] && args+=(--data-binary "@$NT_BODY_FILE")
  { printf 'url = "%s"\n' "$url"; local l; for l in "$@"; do printf '%s\n' "$l"; done; } | curl "${args[@]}" 2>&1
}
nt_http_ok() { local code=${1##*[!0-9]}; [[ ${1: -3} =~ ^2[0-9][0-9]$ ]] && return 0; NT_ERR="HTTP ${code:-no answer} (${1:0:120})"; return 1; }
nt_with_body() {   # text -> file in $NT_BODY_FILE (removed by the caller)
  NT_BODY_FILE=$(mktemp "${TMPDIR:-/tmp}/ss-nt.XXXXXX") || return 1
  printf '%s' "$1" > "$NT_BODY_FILE"
}

# ---------- channels ----------
nt_conf_ok() {
  case $1 in
    ntfy)    [[ -n $(nt_cfg ntfy_url) ]] ;;
    discord) [[ -n $(nt_cfg discord_url) ]] ;;
    webhook) [[ -n $(nt_cfg webhook_url) ]] ;;
    email)   [[ -n $(nt_cfg smtp_url) && -n $(nt_cfg mail_to) ]] ;;
    *) return 1 ;;
  esac
}
nt_send_ntfy() {
  local url tok pri=default out; url=$(nt_cfg ntfy_url); tok=$(nt_cfg ntfy_token)
  [[ $1 == 🔴* ]] && pri=high
  nt_with_body "$1" || { NT_ERR="no temp file"; return 1; }
  local -a hdr=("header = \"Title: $(nt_title)\"" "header = \"Priority: $pri\"")
  [[ -n $tok ]] && hdr+=("header = \"Authorization: Bearer $tok\"")
  out=$(nt_http "$url" "${hdr[@]}"); rm -f "$NT_BODY_FILE"; NT_BODY_FILE=""
  nt_http_ok "$out"
}
nt_send_discord() {
  local url txt out; url=$(nt_cfg discord_url); txt="[$(nt_title)] $1"; txt=${txt:0:1900}
  nt_with_body "{\"content\":\"$(nt_json "$txt")\"}" || { NT_ERR="no temp file"; return 1; }
  out=$(nt_http "$url" 'header = "Content-Type: application/json"'); rm -f "$NT_BODY_FILE"; NT_BODY_FILE=""
  nt_http_ok "$out"
}
nt_send_webhook() {
  local url out; url=$(nt_cfg webhook_url)
  nt_with_body "{\"host\":\"$(nt_json "$(nt_title)")\",\"text\":\"$(nt_json "$1")\",\"time\":$(date +%s)}" || { NT_ERR="no temp file"; return 1; }
  out=$(nt_http "$url" 'header = "Content-Type: application/json"'); rm -f "$NT_BODY_FILE"; NT_BODY_FILE=""
  nt_http_ok "$out"
}
nt_send_email() {
  local smtp user pass from to msg subj out rc
  smtp=$(nt_cfg smtp_url); user=$(nt_cfg smtp_user); pass=$(nt_cfg smtp_pass); to=$(nt_cfg mail_to); from=$(nt_cfg mail_from "$user")
  [[ -n $from ]] || from=$to
  subj=$(printf '[%s] alert' "$(nt_title)" | base64 -w0 2>/dev/null)
  msg=$(mktemp "${TMPDIR:-/tmp}/ss-mail.XXXXXX") || { NT_ERR="no temp file"; return 1; }
  { printf 'From: %s\nTo: %s\nSubject: =?UTF-8?B?%s?=\nMIME-Version: 1.0\nContent-Type: text/plain; charset=UTF-8\nDate: %s\n\n%s\n' \
      "$from" "$to" "$subj" "$(date -R)" "$1"; } > "$msg"
  local -a cfg=("url = \"$smtp\"" "mail-from = \"$from\"" "mail-rcpt = \"$to\"")
  [[ -n $user ]] && cfg+=("user = \"$user:$pass\"")
  [[ $smtp == smtp://* ]] && cfg+=("ssl-reqd")
  out=$({ local l; for l in "${cfg[@]}"; do printf '%s\n' "$l"; done; } | curl -sS -m "${NT_TIMEOUT:-30}" -K - --upload-file "$msg" 2>&1); rc=$?
  rm -f "$msg"
  (( rc == 0 )) || { NT_ERR="${out:0:160}"; return 1; }
  return 0
}
nt_send_ch() { NT_ERR=""; "nt_send_$1" "$2"; }
# nt_fanout TEXT -> 0 when nothing is configured or at least one channel took it
nt_fanout() {
  local ch; NT_SENT=0; NT_CONF=0
  for ch in "${NT_CHANNELS[@]}"; do
    nt_conf_ok "$ch" || continue
    NT_CONF=$(( NT_CONF + 1 ))
    if nt_send_ch "$ch" "$1"; then NT_SENT=$(( NT_SENT + 1 )); else mon_log "notification channel $ch failed: $NT_ERR"; fi
  done
  (( NT_CONF == 0 || NT_SENT > 0 ))
}
notify_any() { tg_load && return 0; local ch; for ch in "${NT_CHANNELS[@]}"; do nt_conf_ok "$ch" && return 0; done; return 1; }
notify_all() {   # TEXT -> 0 when delivered somewhere
  local x=1
  nt_fanout "$1" && (( NT_CONF > 0 )) && x=0
  if tg_load; then tg_message "$1" && return 0; fi
  (( x == 0 ))
}
nt_badge() {
  local ch n=0; for ch in "${NT_CHANNELS[@]}"; do nt_conf_ok "$ch" && n=$((n+1)); done
  local hb; hb=$(nt_cfg heartbeat_url)
  if (( n > 0 )); then printf '%s● %d channel(s)%s' "$GRN" "$n" "${hb:+ + heartbeat}"; elif [[ -n $hb ]]; then printf '%s● heartbeat only' "$YEL"; else printf '%s○ Telegram only' "$GRY"; fi
}
nt_b() { if nt_conf_ok "$1"; then printf '%s● on' "$GRN"; else printf '%s○ off' "$GRY"; fi; }
nt_badge_ntfy()    { nt_b ntfy; }
nt_badge_discord() { nt_b discord; }
nt_badge_webhook() { nt_b webhook; }
nt_badge_email()   { nt_b email; }
nt_badge_hb()      { if [[ -n $(nt_cfg heartbeat_url) ]]; then printf '%s● on' "$GRN"; else printf '%s○ off' "$GRY"; fi; }

nt_menu() {
  sub_menu "Monitor › Notification channels" \
    "ntfy|Free push notifications to your phone (ntfy.sh or your own server)|nt_ntfy_menu|nt_badge_ntfy" \
    "Discord|A channel webhook|nt_discord_menu|nt_badge_discord" \
    "Webhook|Any URL that accepts a JSON POST (Slack-style bots, Uptime Kuma, n8n, Home Assistant)|nt_webhook_menu|nt_badge_webhook" \
    "E-mail (SMTP)|Any mail account that allows SMTP (Gmail needs an app password)|nt_email_menu|nt_badge_email" \
    "Heartbeat (dead-man switch)|Pings a URL on every check. The service alerts you when the pings STOP (server down, timer broken)|nt_hb_menu|nt_badge_hb" \
    "Send a test to every channel|Telegram and all channels above|nt_test_all"
}
# generic shell of one channel: show state, then Set / Test / Remove
nt_channel_menu() {   # id title setfn "key key ..."
  local id=$1 title=$2 setfn=$3 keys=$4 k
  section "$title"
  nt_conf_ok "$id" && ok "$title is set." || info "$title is not set."
  local -a items=("Set up or change" "Send a test" "Remove" "Back") descs=("Asks for the details and tests them" "Sends one test message" "Forgets the settings" "Return")
  choose "What do you want to do?" items descs 0
  case $MENU_SEL in
    0) "$setfn" ;;
    1) nt_conf_ok "$id" || { err "Not set up yet."; return 1; }
       if nt_send_ch "$id" "Test message from Server Setup Toolkit ✔"; then ok "Delivered."; else err "Failed: $NT_ERR"; return 1; fi ;;
    2) for k in $keys; do cfg_del "$NOTIFY_CONF" "$k"; done; ok "Removed." ;;
  esac
}
nt_try() {   # id -> prints the result of a first test after saving
  if nt_send_ch "$1" "Test message from Server Setup Toolkit ✔"; then ok "Saved and delivered: check the receiver."; else err "Saved, but the test failed: $NT_ERR"; fi
}
nt_ntfy_menu()    { nt_channel_menu ntfy "ntfy" nt_ntfy_set "ntfy_url ntfy_token"; }
nt_discord_menu() { nt_channel_menu discord "Discord" nt_discord_set "discord_url"; }
nt_webhook_menu() { nt_channel_menu webhook "Webhook" nt_webhook_set "webhook_url"; }
nt_email_menu()   { nt_channel_menu email "E-mail" nt_email_set "smtp_url smtp_user smtp_pass mail_from mail_to"; }
nt_ntfy_set() {
  info "Install the ntfy app on your phone, subscribe to a hard-to-guess topic name and enter the same name here."
  ask_line "Topic name or full URL (example: vpn-alerts-7f3k9 or https://ntfy.example.com/alerts)"
  local v=${REPLY_LINE// /}; [[ -n $v ]] || { info "Cancelled."; return 1; }
  [[ $v == http* ]] || v="https://ntfy.sh/$v"
  nt_url_ok "$v" || { err "That is not a valid address."; return 1; }
  ask_secret "Access token (only for protected topics; leave empty if public)"
  ss_dirs; cfg_set "$NOTIFY_CONF" ntfy_url "$v"
  if [[ -n $REPLY_SECRET ]]; then [[ $REPLY_SECRET =~ ^[A-Za-z0-9_.-]+$ ]] && cfg_set "$NOTIFY_CONF" ntfy_token "$REPLY_SECRET" || { err "The token has unexpected characters."; return 1; }; else cfg_del "$NOTIFY_CONF" ntfy_token; fi
  nt_try ntfy
}
nt_discord_set() {
  info "Discord: channel settings › Integrations › Webhooks › New webhook › Copy URL."
  ask_secret "Webhook URL"
  local v=$REPLY_SECRET; [[ -n $v ]] || { info "Cancelled."; return 1; }
  [[ $v == https://*discord*.com/api/webhooks/* ]] && nt_url_ok "$v" || { err "That does not look like a Discord webhook URL."; return 1; }
  ss_dirs; cfg_set "$NOTIFY_CONF" discord_url "$v"; nt_try discord
}
nt_webhook_set() {
  info "The server POSTs JSON like {\"host\":\"...\",\"text\":\"...\",\"time\":1700000000} to this URL."
  ask_secret "Webhook URL (https://...)"
  local v=$REPLY_SECRET; [[ -n $v ]] || { info "Cancelled."; return 1; }
  nt_url_ok "$v" || { err "That is not a valid http(s) address."; return 1; }
  ss_dirs; cfg_set "$NOTIFY_CONF" webhook_url "$v"; nt_try webhook
}
nt_email_set() {
  local smtp user to from
  info "Gmail: smtps://smtp.gmail.com:465 with an app password. Port 587 uses smtp:// (STARTTLS)."
  ask_line "SMTP server URL (example: smtps://smtp.gmail.com:465)"; smtp=${REPLY_LINE// /}
  [[ $smtp =~ ^smtps?://[A-Za-z0-9.-]+(:[0-9]+)?$ ]] || { err "Use the form smtps://host:465 or smtp://host:587."; return 1; }
  ask_line "Login user (usually your e-mail address; empty = no login)"; user=${REPLY_LINE// /}
  [[ -z $user || $user =~ ^[^\"\\:\ ]+$ ]] || { err "The user name has unexpected characters."; return 1; }
  local pass=""
  if [[ -n $user ]]; then ask_secret "Password or app password"; pass=$REPLY_SECRET; [[ $pass != *\"* && $pass != *\\* ]] || { err "Quotes and backslashes are not supported in the password."; return 1; }; fi
  ask_line "Send alerts to (e-mail address)"; to=${REPLY_LINE// /}
  [[ $to =~ ^[^@\ \"]+@[^@\ \"]+$ ]] || { err "That is not an e-mail address."; return 1; }
  ask_line "Sender address [${user:-$to}]"; from=${REPLY_LINE// /}; [[ -n $from ]] || from=${user:-$to}
  [[ $from =~ ^[^@\ \"]+@[^@\ \"]+$ ]] || { err "The sender is not an e-mail address."; return 1; }
  ss_dirs; cfg_set "$NOTIFY_CONF" smtp_url "$smtp"; cfg_set "$NOTIFY_CONF" smtp_user "$user"; cfg_set "$NOTIFY_CONF" smtp_pass "$pass"
  cfg_set "$NOTIFY_CONF" mail_to "$to"; cfg_set "$NOTIFY_CONF" mail_from "$from"
  nt_try email
}
nt_test_all() {
  section "Test every channel"
  local ch any=0
  if tg_load; then any=1; if tg_message "Test message from Server Setup Toolkit ✔"; then ok "Telegram: delivered"; else err "Telegram: failed"; fi; fi
  for ch in "${NT_CHANNELS[@]}"; do
    nt_conf_ok "$ch" || continue; any=1
    if nt_send_ch "$ch" "Test message from Server Setup Toolkit ✔"; then ok "$ch: delivered"; else err "$ch: failed ($NT_ERR)"; fi
  done
  (( any )) || info "No channel is set up yet."
  return 0
}
nt_cli_test() {
  local ch any=0 bad=0
  if tg_load; then any=1; if tg_message "Test message from Server Setup Toolkit ✔"; then echo "telegram: ok"; else echo "telegram: failed"; bad=1; fi; fi
  for ch in "${NT_CHANNELS[@]}"; do nt_conf_ok "$ch" || continue; any=1; if nt_send_ch "$ch" "Test message from Server Setup Toolkit ✔"; then echo "$ch: ok"; else echo "$ch: failed ($NT_ERR)"; bad=1; fi; done
  (( any )) || { echo "no channel configured"; return 1; }
  return $bad
}

# ---------- heartbeat ----------
nt_heartbeat() {   # called by the monitor after every run; failures are never fatal
  local url; url=$(nt_cfg heartbeat_url); [[ -n $url ]] || return 0
  printf 'url = "%s"\n' "$url" | curl -fsS -m 10 -o /dev/null -K - >/dev/null 2>&1 || mon_log "heartbeat ping failed"
  return 0
}
nt_hb_menu() {
  section "Heartbeat (dead-man switch)"
  info "Create a free check at healthchecks.io or a Push monitor in Uptime Kuma and paste its ping URL. The monitor pings it on every run: if the pings stop, THEY alert you. That is the only way to learn that the whole server (or its timer) died."
  [[ -n $(nt_cfg heartbeat_url) ]] && ok "A heartbeat URL is set." || info "No heartbeat URL."
  local -a items=("Set the ping URL" "Send a ping now" "Remove" "Back") descs=("Paste the URL" "Check that the URL answers" "Stop pinging" "Return")
  choose "What do you want to do?" items descs 0
  case $MENU_SEL in
    0) ask_secret "Ping URL"; local v=$REPLY_SECRET; [[ -n $v ]] || { info "Cancelled."; return 1; }
       nt_url_ok "$v" || { err "That is not a valid http(s) address."; return 1; }
       ss_dirs; cfg_set "$NOTIFY_CONF" heartbeat_url "$v"
       if printf 'url = "%s"\n' "$v" | curl -fsS -m 10 -o /dev/null -K - >/dev/null 2>&1; then ok "Saved. The URL answered."; else warn "Saved, but the URL did not answer right now."; fi
       mon_timer_active_hint ;;
    1) [[ -n $(nt_cfg heartbeat_url) ]] || { err "Not set."; return 1; }
       local u; u=$(nt_cfg heartbeat_url)
       if printf 'url = "%s"\n' "$u" | curl -fsS -m 10 -o /dev/null -K - >/dev/null 2>&1; then ok "Pinged."; else err "No answer."; fi ;;
    2) cfg_del "$NOTIFY_CONF" heartbeat_url; ok "Removed." ;;
  esac
}
mon_timer_active_hint() { systemctl is-enabled "$MON_TIMER.timer" >/dev/null 2>&1 || warn "The heartbeat is sent by the monitor timer, which is off. Turn it on: Monitor › Schedule."; }

# ---------- extra checks ----------
mon_chk_traffic() {
  local q b gb pct; q=$(mon_cfg traffic_quota_gb 0)
  [[ $q =~ ^[0-9]+$ ]] && (( q > 0 )) || return 0
  b=$(pf_month_bytes 2>/dev/null) || return 0
  [[ $b =~ ^[0-9]+$ ]] || return 0
  pct=$(( b * 100 / (q * 1073741824) )); gb=$(( b / 1073741824 ))
  if (( pct >= 100 )); then mon_report traffic_full 1 "Monthly traffic quota used up: ${gb} GB of ${q} GB" "Traffic: ${gb} GB of ${q} GB"
  else mon_report traffic_full 0 "" "Traffic: ${gb} GB of ${q} GB (under the quota)"; fi
  if (( pct >= 80 && pct < 100 )); then mon_report traffic_warn 1 "Traffic at ${pct}% of the monthly quota (${gb} GB of ${q} GB)" "Traffic: ${pct}%"
  else mon_report traffic_warn 0 "" "Traffic: ${pct}% of the monthly quota (${gb} GB of ${q} GB)"; fi
}
nt_cpu_temp() {   # prints the hottest zone in whole °C, nothing when there is no sensor
  local f v max=""
  for f in "$NT_SYSFS"/class/thermal/thermal_zone*/temp; do
    [[ -r $f ]] || continue; v=$(cat "$f" 2>/dev/null); [[ $v =~ ^[0-9]+$ ]] || continue
    (( v > 1000 )) && v=$(( v / 1000 ))
    [[ -z $max ]] || (( v > max )) || continue; max=$v
  done
  [[ -n $max ]] && printf '%s' "$max"
}
mon_chk_temp() {
  local t lim; t=$(nt_cpu_temp); [[ -n $t ]] || return 0; lim=$(mon_cfg cpu_temp_c 85)
  if (( t >= lim )); then mon_report temp 1 "CPU temperature ${t}°C (limit ${lim}°C)" "CPU temperature ${t}°C" 2
  else mon_report temp 0 "" "CPU temperature ${t}°C (limit ${lim}°C)"; fi
}
mon_chk_inodes() {
  local p lim; p=$(df -P -i / 2>/dev/null | awk 'NR==2 {gsub("%","",$5); print $5}'); [[ $p =~ ^[0-9]+$ ]] || return 0
  lim=$(mon_cfg inode_pct 90)
  if (( p >= lim )); then mon_report inodes 1 "Inodes ${p}% used on / (limit ${lim}%): too many small files" "Inodes ${p}% used"
  else mon_report inodes 0 "" "Inodes ${p}% used (limit ${lim}%)"; fi
}
nt_conn_count() { ss -Htn state established 2>/dev/null | wc -l; }
mon_chk_conns() {
  local n avg lim minn; n=$(nt_conn_count); [[ $n =~ ^[0-9]+$ ]] || return 0
  lim=$(mon_cfg conn_drop_pct 40); minn=$(mon_cfg conn_min 30); avg=$(mon_st_get conn_avg 0); [[ $avg =~ ^[0-9]+$ ]] || avg=0
  if [[ $MON_MODE == dry ]]; then
    printf '  %s›%s Established connections: %s (usual %s)\n' "$BLU" "$RST" "$n" "$avg"; return 0
  fi
  if (( avg >= minn && n * 100 < avg * lim )); then
    mon_report conns 1 "Connections dropped to ${n} (usually about ${avg}): users may not be able to connect" "Connections: ${n}" 2
    return 0                                                          # the average is frozen while the drop lasts
  fi
  mon_report conns 0 "" "Connections are back to normal (${n}, usually ${avg})"
  if (( avg == 0 )); then avg=$n; else avg=$(( (avg * 9 + n + 5) / 10 )); fi
  mon_st_set conn_avg "$avg"
}

# ---------- the report ----------
nt_strip() { sed 's/\x1b\[[0-9;?]*[a-zA-Z]//g'; }
nt_report_text() {   # daily|weekly
  local kind=${1:-daily} line n m b day up upd ban fl
  printf '📊 %s report · %s · %s\n\n' "${kind^}" "$(tg_host)" "$(date '+%F %H:%M')"
  dash_snapshot 2>/dev/null | nt_strip | grep -v '^Host:'
  if command -v docker >/dev/null 2>&1; then
    n=$(docker ps -q 2>/dev/null | wc -l); m=$(docker ps -aq 2>/dev/null | wc -l)
    printf 'Docker:  %s of %s containers running\n' "$n" "$m"
  fi
  if command -v vnstat >/dev/null 2>&1; then
    line=$(vnstat --oneline b 2>/dev/null | head -n 1)
    if [[ -n $line ]]; then
      day=$(awk -F';' '$6 ~ /^[0-9]+$/ {print $6}' <<<"$line"); b=$(awk -F';' '$11 ~ /^[0-9]+$/ {print $11}' <<<"$line")
      [[ -n $day ]] && { dash_hr "$day"; printf 'Traffic: today %s' "$DASH_HR"; }
      [[ -n $b ]] && { dash_hr "$b"; printf ' · this month %s' "$DASH_HR"; local q; q=$(mon_cfg traffic_quota_gb 0); [[ $q =~ ^[0-9]+$ ]] && (( q > 0 )) && printf ' of %s GB' "$q"; }
      printf '\n'
    fi
  fi
  fl=$(journalctl --since '24 hours ago' -q --no-pager 2>/dev/null | grep -c 'Failed password\|Invalid user')
  printf 'SSH:     %s failed login attempts in 24 h\n' "${fl:-0}"
  if command -v fail2ban-client >/dev/null 2>&1; then
    ban=$(fail2ban-client status sshd 2>/dev/null | awk -F: '/Currently banned/ {gsub(/[ \t]/,"",$2); c=$2} /Total banned/ {gsub(/[ \t]/,"",$2); t=$2} END {if (c!="") printf "%s banned now, %s in total", c, t}')
    [[ -n $ban ]] && printf 'Fail2ban: %s\n' "$ban"
  fi
  upd=$(apt-get -s upgrade 2>/dev/null | grep -c '^Inst')
  printf 'Updates: %s package(s) can be upgraded%s\n' "${upd:-0}" "$([[ -f /var/run/reboot-required ]] && echo ' · REBOOT REQUIRED')"
  if [[ -f $BK_LASTFILE ]]; then
    local st tm; st=$(cfg_get "$BK_LASTFILE" status ""); tm=$(cfg_get "$BK_LASTFILE" time 0)
    [[ $tm =~ ^[0-9]+$ ]] && printf 'Backup:  %s, %s\n' "${st:-?}" "$(date -d "@$tm" '+%F %H:%M' 2>/dev/null)"
  else printf 'Backup:  none yet\n'; fi
}
nt_cli_report() {
  local kind=daily print=0 a
  for a in "$@"; do case $a in daily|weekly) kind=$a ;; --print) print=1 ;; esac; done
  local txt; txt=$(nt_report_text "$kind")
  if (( print )); then printf '%s\n' "$txt"; return 0; fi
  if notify_any; then notify_all "$txt" && echo "report sent" || { echo "report could not be delivered"; return 1; }
  else echo "no notification channel is configured"; return 1; fi
}
nt_report_mode() { mon_cfg report_mode off; }
nt_report_badge() {
  case $(nt_report_mode) in daily) printf '%s● daily %02d:00' "$GRN" "$(mon_cfg report_hour 8)" ;; weekly) printf '%s● Mondays %02d:00' "$GRN" "$(mon_cfg report_hour 8)" ;; *) printf '%s○ off' "$GRY" ;; esac
}
nt_report_timer_install() {   # daily|weekly hour
  ss_install_self || return 1
  mkdir -p "$SS_UNITS"
  local cal="*-*-* $(printf '%02d' "$2"):00:00"; [[ $1 == weekly ]] && cal="Mon *-*-* $(printf '%02d' "$2"):00:00"
  cat > "$SS_UNITS/$NT_REPORT_TIMER.service" <<UNIT
[Unit]
Description=Server Setup Toolkit status report

[Service]
Type=oneshot
ExecStart=$SS_BIN --report $1
Nice=10
UNIT
  cat > "$SS_UNITS/$NT_REPORT_TIMER.timer" <<UNIT
[Unit]
Description=Server Setup Toolkit status report schedule

[Timer]
OnCalendar=$cal
Persistent=true
RandomizedDelaySec=120

[Install]
WantedBy=timers.target
UNIT
  systemctl daemon-reload && systemctl enable --now "$NT_REPORT_TIMER.timer" || return 1
  cfg_set "$MON_CONF" report_mode "$1"; cfg_set "$MON_CONF" report_hour "$2"
}
nt_report_timer_remove() {
  systemctl disable --now "$NT_REPORT_TIMER.timer" >/dev/null 2>&1 || true
  rm -f "$SS_UNITS/$NT_REPORT_TIMER.timer" "$SS_UNITS/$NT_REPORT_TIMER.service"
  systemctl daemon-reload >/dev/null 2>&1 || true
  cfg_set "$MON_CONF" report_mode off
}
nt_report_menu() {
  section "Daily / weekly report"
  notify_any || warn "No channel is set up yet (Telegram or Monitor › Notification channels): the report has nowhere to go."
  local cur; cur=$(nt_report_mode); info "Now: $cur"
  local -a items=("Daily" "Weekly (Mondays)" "Turn off" "Preview" "Send now" "Back") descs=("Every day at the hour you choose" "Every Monday at the hour you choose" "No report" "Shows the text, sends nothing" "Sends it to every channel" "Return")
  choose "What do you want to do?" items descs 0
  local h
  case $MENU_SEL in
    0|1) ask_line "Hour of the day, 0-23 (server time) [$(mon_cfg report_hour 8)]"; h=${REPLY_LINE// /}; [[ -n $h ]] || h=$(mon_cfg report_hour 8)
         [[ $h =~ ^[0-9]+$ ]] && (( 10#$h <= 23 )) || { err "Use a number from 0 to 23."; return 1; }
         steps_begin 1; run "Installing the report timer" nt_report_timer_install "$([[ $MENU_SEL == 0 ]] && echo daily || echo weekly)" "$(( 10#$h ))"; finish $? ;;
    2) steps_begin 1; run "Removing the report timer" nt_report_timer_remove; finish $? ;;
    3) echo; nt_report_text daily | sed 's/^/  /' ;;
    4) if notify_any && notify_all "$(nt_report_text daily)"; then ok "Sent."; else err "Could not deliver (no channel, or all of them failed)."; fi ;;
  esac
}
#<<END:notif>>

#<<MODULE:vpn>>
# ============================================================
#  VPN · tools that only make sense for a Remnawave / Xray fleet
#    Reality dest / SNI checker and candidate scan · selfsteal decoy site (nginx in Docker, 3 templates)
#    Servers (fleet): add by SSH key, status table, open the toolkit on a node, prepare a new node, update all
#    Panel API (read-only): node list with online state, users online · monitor check "a node lost its panel connection"
#    Port reachability from the internet · panel IP change on a node · migration guide
#
#  Honest note: the remote and API parts talk to other machines and to a panel whose API can change between
#  versions. Read-only calls only; nothing here changes the panel.
# ============================================================
VP_CONF="$SS_ETC/vpn.conf"
VP_FLEET="$SS_ETC/fleet.list"
VP_KEY="$SS_ETC/fleet_ed25519"
VP_TOKEN="$SS_ETC/panel-api.token"
VP_SELF_DIR="${VP_SELF_DIR:-/opt/selfsteal}"
VP_CANDIDATES=(www.microsoft.com www.apple.com www.samsung.com www.amd.com www.nvidia.com addons.mozilla.org www.oracle.com www.asus.com www.intel.com www.logitech.com www.cisco.com www.lovelive-anime.jp)
MON_ALL_CHECKS+=(nodes)

register_module_vpn() {
  register_task "Remnawave" vp_hub     "Reality & selfsteal"   "Check a Reality dest / SNI (TLS 1.3, h2, no CDN), rank a list from this server;Decoy website for your node (3 templates, nginx in Docker)" vp_hub_menu vp_self_badge 0
  register_task "Remnawave" vp_fleet   "Servers (fleet)"       "Add node servers by SSH key;Status table of all servers;Open this toolkit on a node, prepare a new node, update all" vp_fleet_menu vp_fleet_badge 0
  register_task "Remnawave" vp_api     "Panel API (read-only)" "Nodes with connection state and users online;Alert when a node loses its panel connection" vp_api_menu vp_api_badge 0
  register_task "Remnawave" vp_move    "Reachability & migration" "Is a port open from the internet?;Move the panel to a new server, step by step;Change the panel IP in a node's firewall" vp_move_menu "" 0
  register_cli --reality-check vp_cli_reality "Reality dest check: --reality-check HOST[:PORT]"
  register_cli --fleet-status  vp_cli_fleet   "status table of every server in the fleet"
  register_cli --panel-nodes   vp_cli_nodes   "nodes known to the panel (needs the API token)"
}
vp_check_desc() { case $1 in nodes) printf 'A node lost its connection to the panel (needs the panel API token)' ;; esac; }
vp_cfg() { cfg_get "$VP_CONF" "$1" "${2:-}"; }
vp_host_ok() { [[ $1 =~ ^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?$ || $1 =~ ^[0-9a-fA-F:]+$ && $1 == *:* ]]; }
vp_port_ok() { [[ $1 =~ ^[0-9]+$ ]] && (( 10#$1 >= 1 && 10#$1 <= 65535 )); }

# ============================================================
#  1. Reality / SNI checker
# ============================================================
VP_T=()   # result of vp_tls_probe: proto alpn days handshake_ms cdn ok
vp_tls_probe() {   # host [port]  -> fills VP_T and VP_ISSUER
  local h=$1 p=${2:-443} out cert end ts now t0 t1 hdr
  VP_T=("" "" "" "" "" 0); VP_ISSUER=""
  out=$(printf '' | timeout "${VP_TIMEOUT:-10}" openssl s_client -connect "$h:$p" -servername "$h" -tls1_3 -alpn h2 2>&1) || true
  if grep -q 'TLSv1.3' <<<"$out"; then VP_T[0]=TLSv1.3; else VP_T[0]=$(grep -o 'TLSv1\.[0-2]' <<<"$out" | head -n 1); fi
  VP_T[1]=$(sed -n 's/^ALPN protocol: *//p' <<<"$out" | head -n 1)
  cert=$(sed -n '/BEGIN CERTIFICATE/,/END CERTIFICATE/p' <<<"$out" | sed '/END CERTIFICATE/q')
  if [[ -n $cert ]]; then
    end=$(openssl x509 -noout -enddate <<<"$cert" 2>/dev/null | sed 's/notAfter=//')
    VP_ISSUER=$(openssl x509 -noout -issuer <<<"$cert" 2>/dev/null | sed 's/^issuer= *//')
    ts=$(date -d "$end" +%s 2>/dev/null); now=$(date +%s)
    [[ $ts =~ ^[0-9]+$ ]] && VP_T[2]=$(( (ts - now) / 86400 ))
  fi
  t=$(curl -sS -o /dev/null -m "${VP_TIMEOUT:-10}" -w '%{time_connect} %{time_appconnect}' "https://$h:$p/" 2>/dev/null) || true
  read -r t0 t1 <<<"$t"
  if [[ $t0 =~ ^[0-9.]+$ && $t1 =~ ^[0-9.]+$ ]]; then VP_T[3]=$(awk -v a="$t0" -v b="$t1" 'BEGIN {v=(b-a)*1000; if (v<0) v=0; printf "%d", v}'); fi
  hdr=$(curl -sSI -m "${VP_TIMEOUT:-10}" "https://$h:$p/" 2>/dev/null | tr 'A-Z' 'a-z')
  if grep -Eq '^(server: (cloudflare|cloudfront|akamai|fastly|bunny)|cf-ray:|x-amz-cf-id:|x-served-by:.*cache|x-fastly)' <<<"$hdr"; then VP_T[4]=yes; else VP_T[4]=no; fi
  [[ ${VP_T[0]} == TLSv1.3 && ${VP_T[1]} == h2 ]] && VP_T[5]=1
  return 0
}
vp_reality_report() {   # host [port]
  local h=$1 p=${2:-443}
  vp_tls_probe "$h" "$p"
  printf '\n  %s%s:%s%s\n' "$BOLD" "$h" "$p" "$RST"
  if [[ -z ${VP_T[0]} ]]; then err "No TLS answer (wrong name, port closed, or blocked from this server)."; return 1; fi
  [[ ${VP_T[0]} == TLSv1.3 ]] && ok "TLS 1.3" || err "Only ${VP_T[0]}: Reality needs TLS 1.3"
  [[ ${VP_T[1]} == h2 ]] && ok "HTTP/2 (h2) offered" || err "No h2 (ALPN: ${VP_T[1]:-none}): the traffic would look different from a normal browser"
  if [[ -n ${VP_T[3]} ]]; then ok "Handshake ${VP_T[3]} ms from this server"; else warn "Handshake time could not be measured."; fi
  if [[ ${VP_T[4]} == yes ]]; then warn "The site sits behind a CDN: its address changes by region, a weaker choice for Reality."; else ok "No CDN signature found"; fi
  if [[ -n ${VP_T[2]} ]]; then (( VP_T[2] > 7 )) && ok "Certificate valid for ${VP_T[2]} more days" || warn "Certificate ends in ${VP_T[2]} days"; fi
  [[ -n $VP_ISSUER ]] && info "Issuer: $VP_ISSUER"
  if (( VP_T[5] )); then
    printf '\n  %sPaste into your Config Profile (inbound › streamSettings › realitySettings):%s\n' "$BOLD" "$RST"
    printf '    "dest": "%s:%s",\n    "serverNames": ["%s"],\n' "$h" "$p" "$h"
    ok "Good Reality target."
    return 0
  fi
  err "Not suitable as a Reality target."; return 1
}
vp_reality_scan() {
  section "Scan: best Reality targets from this server"
  local h ms rows=() line n=0 total=${#VP_CANDIDATES[@]}
  for h in "${VP_CANDIDATES[@]}"; do
    n=$((n+1)); printf '\r\033[K  %s›%s %d/%d  %s' "$BLU" "$RST" "$n" "$total" "$h"
    VP_TIMEOUT=6 vp_tls_probe "$h" 443
    if (( VP_T[5] )) && [[ ${VP_T[4]} == no && -n ${VP_T[3]} ]]; then rows+=("${VP_T[3]}|$h"); fi
  done
  printf '\r\033[K'
  if (( ${#rows[@]} == 0 )); then err "None of the sites qualified (TLS 1.3 + h2, no CDN). Is outbound HTTPS blocked here?"; return 1; fi
  printf '  %sRanked by handshake time (lower is better):%s\n' "$BOLD" "$RST"
  printf '%s\n' "${rows[@]}" | sort -n | head -n 8 | while IFS='|' read -r ms h; do printf '    %s%5s ms%s  %s\n' "$GRN" "$ms" "$RST" "$h"; done
  info "Pick one that is also commonly used where your users live, then check it: Reality & SNI check › Check one site."
}
vp_reality_menu() {
  section "Reality & SNI check"
  info "A good dest is a big site with TLS 1.3 and h2 that is not behind a CDN. Checks run FROM THIS server."
  local -a items=("Check one site" "Scan the built-in list" "Back") descs=("Example: www.microsoft.com or example.com:443" "Ranks about a dozen well-known sites by speed (about a minute)" "Return")
  choose "What do you want to do?" items descs 0
  case $MENU_SEL in
    0) ask_line "Domain (optionally :port)"; local v=${REPLY_LINE// /} h p=443
       [[ -n $v ]] || { info "Cancelled."; return 1; }
       h=${v%%:*}; [[ $v == *:* ]] && p=${v##*:}
       vp_host_ok "$h" && vp_port_ok "$p" || { err "That is not a valid domain or port."; return 1; }
       vp_reality_report "$h" "$p" ;;
    1) vp_reality_scan ;;
  esac
}
vp_cli_reality() {
  local v=${1:-} h p=443; [[ -n $v ]] || { echo "usage: --reality-check HOST[:PORT]"; return 2; }
  h=${v%%:*}; [[ $v == *:* ]] && p=${v##*:}
  vp_host_ok "$h" && vp_port_ok "$p" || { echo "invalid host or port"; return 2; }
  vp_reality_report "$h" "$p"
}

# ============================================================
#  2. Selfsteal decoy site
# ============================================================
vp_self_on() { [[ -f $VP_SELF_DIR/docker-compose.yml ]]; }
vp_self_badge() {
  if docker inspect -f '{{.State.Running}}' ss-selfsteal 2>/dev/null | grep -q true; then printf '%s● running' "$GRN"; elif vp_self_on; then printf '%s● installed, stopped' "$YEL"; else printf '%s○ off' "$GRY"; fi
}
vp_self_html() {   # template domain -> index.html on stdout
  local d=$2 name=${2%%.*}; name=${name^}
  case $1 in
    corp)  local title="$name Systems" h1="Reliable infrastructure for growing teams" p="We build and operate cloud services for companies that value uptime, security and clear support." nav="Services Pricing About Contact" ;;
    blog)  local title="$name Notes" h1="Notes on engineering, networks and everyday tools" p="Short articles, written slowly. New posts appear when there is something worth saying." nav="Posts Archive About RSS" ;;
    *)     local title="$name Docs" h1="Documentation" p="Guides, reference and release notes. Choose a section to start." nav="Guides Reference Releases Support" ;;
  esac
  local item li=""; for item in $nav; do li+="<a href=\"#\">$item</a>"; done
  cat <<HTML
<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>$title</title>
<style>
body{margin:0;font:16px/1.6 system-ui,-apple-system,"Segoe UI",Roboto,sans-serif;color:#1f2933;background:#f7f8fa}
header{background:#fff;border-bottom:1px solid #e4e7eb;padding:18px 8vw;display:flex;gap:28px;align-items:center;flex-wrap:wrap}
header b{font-size:20px;margin-right:auto}header a{color:#52606d;text-decoration:none}
main{padding:12vh 8vw 8vh;max-width:760px}h1{font-size:clamp(28px,5vw,44px);line-height:1.15;margin:0 0 18px}
p{color:#52606d;font-size:18px}.btn{display:inline-block;margin-top:18px;background:#2563eb;color:#fff;padding:11px 22px;border-radius:8px;text-decoration:none}
footer{padding:24px 8vw;color:#9aa5b1;font-size:14px;border-top:1px solid #e4e7eb}
</style></head><body>
<header><b>$title</b>$li</header>
<main><h1>$h1</h1><p>$p</p><a class="btn" href="#">Learn more</a></main>
<footer>&copy; $(date +%Y) $title &middot; $d</footer>
</body></html>
HTML
}
vp_self_404() {
  printf '<!doctype html><html><head><meta charset="utf-8"><title>404 Not Found</title></head><body style="font-family:system-ui;text-align:center;padding-top:15vh"><h1>404</h1><p>The page you are looking for does not exist.</p></body></html>\n'
}
vp_self_nginx_conf() {   # domain port
  cat <<CONF
server {
    listen 127.0.0.1:$2 ssl;
    http2 on;
    server_name $1;
    ssl_certificate     /tls/fullchain.pem;
    ssl_certificate_key /tls/privkey.key;
    ssl_protocols TLSv1.2 TLSv1.3;
    server_tokens off;
    root /usr/share/nginx/html;
    index index.html;
    location / { try_files \$uri \$uri/ =404; }
    error_page 404 /404.html;
    access_log off;
}
CONF
}
vp_self_compose() {
  cat <<CONF
services:
  selfsteal:
    image: nginx:1.27-alpine
    container_name: ss-selfsteal
    restart: unless-stopped
    network_mode: host
    volumes:
      - ./html:/usr/share/nginx/html:ro
      - ./nginx.conf:/etc/nginx/conf.d/default.conf:ro
      - ${RN_DIR:-/opt/remnanode}/tls:/tls:ro
CONF
}
VP_SELF_DOMAIN=""; VP_SELF_PORT=9443; VP_SELF_TPL=corp
vp_self_write() {
  mkdir -p "$VP_SELF_DIR/html" || return 1
  vp_self_html "$VP_SELF_TPL" "$VP_SELF_DOMAIN" > "$VP_SELF_DIR/html/index.html" || return 1
  vp_self_404 > "$VP_SELF_DIR/html/404.html"
  printf 'User-agent: *\nAllow: /\n' > "$VP_SELF_DIR/html/robots.txt"
  vp_self_nginx_conf "$VP_SELF_DOMAIN" "$VP_SELF_PORT" > "$VP_SELF_DIR/nginx.conf"
  vp_self_compose > "$VP_SELF_DIR/docker-compose.yml"
  cfg_set "$VP_CONF" self_domain "$VP_SELF_DOMAIN"; cfg_set "$VP_CONF" self_port "$VP_SELF_PORT"
}
vp_self_up() { ( cd "$VP_SELF_DIR" && compose_up ); }
vp_self_menu() {
  section "Selfsteal site"
  command -v docker >/dev/null 2>&1 || { err "Docker is not installed."; return 1; }
  info "Your node answers a visitor's browser with this ordinary-looking site. Reality forwards unknown visitors to it."
  vp_self_on && ok "Installed in $VP_SELF_DIR." || info "Not installed."
  local -a items=("Install or change" "Show the Xray settings" "Remove" "Back") descs=("Domain, template, local port" "What to paste into the Config Profile" "Stops the container and deletes the folder" "Return")
  choose "What do you want to do?" items descs 0
  case $MENU_SEL in
    0) vp_self_install ;;
    1) vp_self_show ;;
    2) confirm "Remove the selfsteal site?" 0 || return 0; steps_begin 1; run "Removing the selfsteal site" vp_self_remove; finish $? ;;
  esac
}
vp_self_install() {
  local d p tpl; local -a items=("Company landing page" "Personal blog" "Documentation portal") descs=("Services, pricing, contact" "Posts and archive" "Guides and releases")
  ask_line "Domain of THIS node (its DNS must point here; the node certificate must cover it)"; d=${REPLY_LINE// /}
  [[ -n $d ]] || { info "Cancelled."; return 1; }
  vp_host_ok "$d" || { err "That is not a valid domain."; return 1; }
  if [[ ! -s ${RN_DIR:-/opt/remnanode}/tls/fullchain.pem || ! -s ${RN_DIR:-/opt/remnanode}/tls/privkey.key ]]; then
    err "No node certificate in ${RN_DIR:-/opt/remnanode}/tls. Issue one first: Remnawave › Domains & SSL › Node SSL."; return 1
  fi
  choose "Template" items descs 0
  case $MENU_SEL in 0) tpl=corp ;; 1) tpl=blog ;; *) tpl=docs ;; esac
  ask_line "Local port for the decoy [9443]"; p=${REPLY_LINE// /}; [[ -n $p ]] || p=9443
  vp_port_ok "$p" || { err "Not a valid port."; return 1; }
  VP_SELF_DOMAIN=$d; VP_SELF_PORT=$p; VP_SELF_TPL=$tpl
  steps_begin 2
  run "Writing the site and the nginx config" vp_self_write || { finish 1; return 1; }
  run "Starting the container" vp_self_up || { finish 1; return 1; }
  finish 0
  vp_self_show
}
vp_self_remove() { [[ -d $VP_SELF_DIR ]] && { ( cd "$VP_SELF_DIR" && docker compose down ) >/dev/null 2>&1; rm -rf "$VP_SELF_DIR"; }; cfg_del "$VP_CONF" self_domain; cfg_del "$VP_CONF" self_port; return 0; }
vp_self_show() {
  local d p; d=$(vp_cfg self_domain); p=$(vp_cfg self_port 9443)
  [[ -n $d ]] || { err "Not installed."; return 1; }
  printf '\n  %sIn the Config Profile, inbound with Reality (streamSettings › realitySettings):%s\n' "$BOLD" "$RST"
  printf '    "dest": "127.0.0.1:%s",\n    "serverNames": ["%s"],\n    "xver": 0,\n' "$p" "$d"
  info "Test from outside: curl -vk --resolve $d:$p:127.0.0.1 https://$d:$p/  (on this server)"
}

# ============================================================
#  3. Fleet (other servers over SSH)
# ============================================================
FL_HOST=""; FL_PORT=22; FL_USER=root
fl_names() { [[ -s $VP_FLEET ]] && cut -d'|' -f1 "$VP_FLEET"; }
fl_count() { [[ -s $VP_FLEET ]] && wc -l < "$VP_FLEET" || echo 0; }
vp_fleet_badge() { local n; n=$(fl_count); (( n > 0 )) && printf '%s● %s server(s)' "$GRN" "$n" || printf '%s○ none' "$GRY"; }
fl_get() {   # name -> FL_HOST FL_PORT FL_USER
  local line; line=$(grep -m1 "^$1|" "$VP_FLEET" 2>/dev/null) || return 1
  IFS='|' read -r _ FL_HOST FL_PORT FL_USER <<<"$line"; [[ -n $FL_HOST ]]
}
fl_sshopts() { FL_OPTS=(-i "$VP_KEY" -o BatchMode=yes -o ConnectTimeout=8 -o StrictHostKeyChecking=accept-new -o ServerAliveInterval=15 -o LogLevel=ERROR); }
fl_ssh() {   # name command...
  local n=$1; shift; fl_get "$n" || return 1; fl_sshopts
  ssh "${FL_OPTS[@]}" -p "$FL_PORT" "$FL_USER@$FL_HOST" "$@"
}
fl_sudo() { [[ $FL_USER == root ]] || printf 'sudo -n '; }
fl_push() {   # name -> copies this script to the server's home directory
  local n=$1; fl_get "$n" || return 1; fl_sshopts
  scp "${FL_OPTS[@]}" -P "$FL_PORT" "$SS_SELF" "$FL_USER@$FL_HOST:server-setup.sh" >/dev/null
}
fl_probe_script() {
  cat <<'PROBE'
echo "load=$(cut -d' ' -f1 /proc/loadavg)"
echo "cores=$(nproc 2>/dev/null || echo 1)"
awk '/^MemTotal/ {t=$2} /^MemAvailable/ {a=$2} END {if (t>0) printf "mem=%d\n", (t-a)*100/t}' /proc/meminfo
echo "disk=$(df -P / | awk 'NR==2 {gsub("%","",$5); print $5}')"
echo "up=$(cut -d. -f1 /proc/uptime)"
if command -v docker >/dev/null 2>&1; then
  echo "docker=$(docker ps -q 2>/dev/null | wc -l)"
  echo "node=$(docker inspect -f '{{.State.Status}}' remnanode 2>/dev/null)"
fi
echo "ver=$(/usr/local/sbin/server-setup --version 2>/dev/null | head -n 1)"
echo "reboot=$([ -f /var/run/reboot-required ] && echo 1 || echo 0)"
PROBE
}
fl_kv() { sed -n "s/^$2=//p" "$1" | head -n 1; }   # file key
fl_uptime_h() { local s=${1:-0}; if (( s >= 86400 )); then printf '%dd' $(( s / 86400 )); elif (( s >= 3600 )); then printf '%dh' $(( s / 3600 )); else printf '%dm' $(( s / 60 )); fi; }
fl_status() {
  local n tmp; tmp=$(mktemp -d "${TMPDIR:-/tmp}/ss-fleet.XXXXXX") || return 1
  [[ -s $VP_FLEET ]] || { rmdir "$tmp"; info "No servers yet."; return 0; }
  for n in $(fl_names); do ( fl_probe_script | timeout "${FL_TIMEOUT:-25}" bash -c "$(declare -f fl_get fl_sshopts fl_ssh); VP_FLEET='$VP_FLEET'; VP_KEY='$VP_KEY'; fl_ssh '$n' bash -s" > "$tmp/$n.out" 2>"$tmp/$n.err"; echo $? > "$tmp/$n.rc" ) & done
  wait
  printf '\n  %s%-14s %-9s %-6s %-5s %-5s %-5s %-8s %-9s%s\n' "$BOLD" "SERVER" "STATE" "LOAD" "RAM" "DISK" "UP" "DOCKER" "NODE" "$RST"
  local rc load cores mem disk up dk nd ver rb st col
  for n in $(fl_names); do
    rc=$(cat "$tmp/$n.rc" 2>/dev/null || echo 1)
    if [[ $rc != 0 ]]; then printf '  %-14s %s● down%s   %s%s%s\n' "$n" "$RED" "$RST" "$GRY" "$(head -c 70 "$tmp/$n.err" | tr '\n' ' ')" "$RST"; continue; fi
    load=$(fl_kv "$tmp/$n.out" load); cores=$(fl_kv "$tmp/$n.out" cores); mem=$(fl_kv "$tmp/$n.out" mem); disk=$(fl_kv "$tmp/$n.out" disk)
    up=$(fl_kv "$tmp/$n.out" up); dk=$(fl_kv "$tmp/$n.out" docker); nd=$(fl_kv "$tmp/$n.out" node); ver=$(fl_kv "$tmp/$n.out" ver); rb=$(fl_kv "$tmp/$n.out" reboot)
    st="online"; col=$GRN; [[ $rb == 1 ]] && { st="reboot"; col=$YEL; }
    local ncol=$GRY; [[ $nd == running ]] && ncol=$GRN; [[ -n $nd && $nd != running ]] && ncol=$RED
    dash_color "${mem:-0}"; local mc=$DASH_C; dash_color "${disk:-0}"; local dc=$DASH_C
    printf '  %-14s %s● %-7s%s %-6s %s%-5s%s %s%-5s%s %-5s %-8s %s%-9s%s %s%s\n' "$n" "$col" "$st" "$RST" "${load:--}" "$mc" "${mem:--}%" "$RST" "$dc" "${disk:--}%" "$RST" "$(fl_uptime_h "$up")" "${dk:--}" "$ncol" "${nd:--}" "$RST" "$GRY" "${ver:-no toolkit}$RST"
  done
  rm -rf "$tmp"; echo
}
vp_cli_fleet() { fl_status; }
fl_valid_name() { [[ $1 =~ ^[a-z0-9_-]{1,24}$ ]]; }
fl_add() {
  local name host port user
  ask_line "Short name for this server (letters, digits, - _ ; example: node-de)"; name=${REPLY_LINE// /}
  fl_valid_name "$name" || { err "Use 1-24 lowercase letters, digits, - or _."; return 1; }
  grep -q "^$name|" "$VP_FLEET" 2>/dev/null && { err "That name already exists."; return 1; }
  ask_line "Address (IP or domain)"; host=${REPLY_LINE// /}; vp_host_ok "$host" || { err "Not a valid address."; return 1; }
  ask_line "SSH port [22]"; port=${REPLY_LINE// /}; [[ -n $port ]] || port=22; vp_port_ok "$port" || { err "Not a valid port."; return 1; }
  ask_line "SSH user [root]"; user=${REPLY_LINE// /}; [[ -n $user ]] || user=root
  [[ $user =~ ^[a-z_][a-z0-9_-]*$ ]] || { err "Not a valid user name."; return 1; }
  ss_dirs
  if [[ ! -f $VP_KEY ]]; then
    ssh-keygen -q -t ed25519 -N '' -C "server-setup-fleet@$(tg_host)" -f "$VP_KEY" || { err "Could not create the SSH key."; return 1; }
    ok "A dedicated key was created for the fleet: $VP_KEY (only this tool uses it)."
  fi
  printf '%s|%s|%s|%s\n' "$name" "$host" "$port" "$user" >> "$VP_FLEET"; chmod 600 "$VP_FLEET"
  fl_sshopts
  if ssh "${FL_OPTS[@]}" -p "$port" "$user@$host" true 2>/dev/null; then ok "Key login already works."
  else
    info "The key is not installed on $host yet. You are asked for that server's password ONCE; the key is copied and passwords are never stored."
    ssh-copy-id -i "$VP_KEY.pub" -o StrictHostKeyChecking=accept-new -p "$port" "$user@$host" || { sed -i "/^$name|/d" "$VP_FLEET"; err "Could not install the key. The server was not added."; return 1; }
    ssh "${FL_OPTS[@]}" -p "$port" "$user@$host" true 2>/dev/null || { sed -i "/^$name|/d" "$VP_FLEET"; err "Key login still fails. The server was not added."; return 1; }
  fi
  ok "Added: $name ($user@$host:$port)."
}
fl_pick() {   # -> FL_PICK (name), returns 1 when empty / cancelled
  local -a items=() descs=(); local n
  for n in $(fl_names); do fl_get "$n" && { items+=("$n"); descs+=("$FL_USER@$FL_HOST:$FL_PORT"); }; done
  (( ${#items[@]} )) || { info "No servers yet. Add one first."; return 1; }
  items+=("Back"); descs+=("Return")
  choose "Which server?" items descs 0
  (( MENU_SEL < ${#items[@]} - 1 )) || return 1
  FL_PICK=${items[MENU_SEL]}
}
fl_open() {   # open this toolkit on the server (interactive)
  fl_pick || return 1
  local n=$FL_PICK; fl_get "$n"
  info "Copying the toolkit to $n and starting it there. Leave it with Exit; you come back here."
  fl_push "$n" || { err "Could not copy the script."; return 1; }
  ui_mouse_off 2>/dev/null; ui_alt_off 2>/dev/null
  fl_sshopts
  ssh -t "${FL_OPTS[@]/BatchMode=yes/BatchMode=no}" -p "$FL_PORT" "$FL_USER@$FL_HOST" "$(fl_sudo)bash server-setup.sh --install >/dev/null 2>&1; $(fl_sudo)/usr/local/sbin/server-setup"
  ui_alt_on 2>/dev/null; ui_mouse_on 2>/dev/null
  return 0
}
fl_apt_cmd() {
  printf 'export DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a NEEDRESTART_SUSPEND=1 UCF_FORCE_CONFFOLD=1 APT_LISTCHANGES_FRONTEND=none; %sapt-get -o DPkg::Lock::Timeout=180 update && %sapt-get -o DPkg::Lock::Timeout=180 -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold -y upgrade' "$(fl_sudo)" "$(fl_sudo)"
}
fl_update_all() {
  local n rc any=0
  confirm "Install the toolkit update and run apt upgrade on EVERY server of the fleet?" 0 || return 0
  for n in $(fl_names); do
    any=1; fl_get "$n"; printf '  %s›%s %s ... ' "$BLU" "$RST" "$n"
    if fl_push "$n" && fl_ssh "$n" "$(fl_sudo)bash server-setup.sh --install >/dev/null 2>&1; $(fl_apt_cmd)" >>"$LOG" 2>&1; then printf '%sdone%s\n' "$GRN" "$RST"; else printf '%sfailed%s (see %s)\n' "$RED" "$RST" "$LOG"; fi
  done
  (( any )) || info "No servers yet."
}
fl_prep_script() {   # panel_ip node_port -> script run on the new node (as root)
  cat <<PREP
set -e
export DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a NEEDRESTART_SUSPEND=1 UCF_FORCE_CONFFOLD=1 APT_LISTCHANGES_FRONTEND=none
SSHP=\$(sshd -T 2>/dev/null | awk '\$1=="port" {print \$2}' | sort -u)
[ -n "\$SSHP" ] || SSHP=22
apt-get -o DPkg::Lock::Timeout=180 update
apt-get -o DPkg::Lock::Timeout=180 -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold -y upgrade
command -v docker >/dev/null 2>&1 || { apt-get -y install curl ca-certificates; curl -fsSL https://get.docker.com | sh; }
systemctl enable --now docker
apt-get -y install ufw fail2ban
for p in \$SSHP; do ufw limit "\$p/tcp" comment 'SSH'; done
ufw allow 443/tcp comment 'Xray / Reality'
ufw allow from $1 to any port $2 proto tcp comment 'Remnawave node API (panel only)'
ufw default deny incoming
ufw default allow outgoing
ufw --force enable
systemctl enable --now fail2ban
echo PREP_DONE
PREP
}
fl_prepare() {
  fl_pick || return 1
  local n=$FL_PICK ip port; fl_get "$n"
  [[ $FL_USER == root ]] || { err "Preparing a node needs the root user on that server."; return 1; }
  info "Does, on $n: system upgrade · Docker · UFW (SSH ports kept, 443 open, node port only for the panel IP) · Fail2ban."
  warn "It does NOT touch SSH settings. Harden SSH afterwards from the toolkit on that server (Open the toolkit)."
  ask_line "Panel server IP (the only address allowed to reach the node port)"; ip=${REPLY_LINE// /}
  vp_host_ok "$ip" && [[ $ip =~ ^[0-9.]+$ || $ip == *:* ]] || { err "That is not an IP address."; return 1; }
  ask_line "Node API port [2222]"; port=${REPLY_LINE// /}; [[ -n $port ]] || port=2222; vp_port_ok "$port" || { err "Not a valid port."; return 1; }
  confirm "Run this on $n now?" 0 || { info "Cancelled."; return 0; }
  steps_begin 2
  run "Copying the toolkit to $n" fl_push "$n" || { finish 1; return 1; }
  run "Preparing $n (this takes a few minutes)" bash -c "$(declare -f fl_get fl_sshopts fl_ssh fl_prep_script); VP_FLEET='$VP_FLEET'; VP_KEY='$VP_KEY'; fl_prep_script '$ip' '$port' | fl_ssh '$n' bash -s | grep -q PREP_DONE" || { finish 1; return 1; }
  finish 0
  info "Next: Open the toolkit on $n, then Remnawave › Remnawave Node (paste the compose from the panel) and Node SSL."
}
fl_remove() {
  fl_pick || return 1
  confirm "Forget $FL_PICK? (nothing is changed on that server; its key stays authorized there)" 0 || return 0
  sed -i "/^$FL_PICK|/d" "$VP_FLEET"; ok "Removed from the list."
}
vp_fleet_menu() {
  sub_menu "Remnawave › Servers (fleet)" \
    "Status of all servers|Online state, load, RAM, disk, Docker, node container, toolkit version|fl_status" \
    "Add a server|SSH address and a dedicated key (password asked once)|fl_add" \
    "Open the toolkit on a server|Copies this script there and starts it. Do SSL, firewall and SSH hardening on the node|fl_open" \
    "Prepare a new node server|Upgrade, Docker, firewall (node port only for the panel IP), Fail2ban in one go|fl_prepare" \
    "Update all servers|Toolkit and apt upgrade everywhere|fl_update_all" \
    "Forget a server|Remove it from the list|fl_remove"
}

# ============================================================
#  4. Panel API (read-only)
# ============================================================
vp_api_url() { local u; u=$(vp_cfg api_url); if [[ -z $u && -f ${RW_DIR:-/opt/remnawave}/.env ]]; then u="http://127.0.0.1:3000"; fi; printf '%s' "$u"; }
vp_api_token() {
  local t=""
  [[ -r $VP_TOKEN ]] && t=$(tr -d ' \r\n' < "$VP_TOKEN")
  [[ -n $t ]] || t=$(sed -n 's/^REMNAWAVE_API_TOKEN=//p' "${SP_DIR:-/opt/remnawave/subscription}/.env" 2>/dev/null | head -n 1 | tr -d ' \r\n"')
  printf '%s' "$t"
}
vp_api_on() { [[ -n $(vp_api_url) && -n $(vp_api_token) ]]; }
vp_api_badge() { if vp_api_on; then printf '%s● configured' "$GRN"; else printf '%s○ no token' "$GRY"; fi; }
vp_api_get() {   # path -> JSON on stdout (the token travels through curl's stdin config, never the command line)
  local u t; u=$(vp_api_url); t=$(vp_api_token)
  [[ -n $u && -n $t ]] || return 1
  printf 'url = "%s%s"\nheader = "Authorization: Bearer %s"\nheader = "Accept: application/json"\n' "${u%/}" "$1" "$t" | curl -fsS -m "${VP_API_TIMEOUT:-15}" -K - 2>/dev/null
}
vp_need_jq() { command -v jq >/dev/null 2>&1 && return 0; need_debian_family "jq" || return 1; pm_install jq; }
vp_nodes_tsv() {   # JSON on stdin -> name<TAB>address<TAB>connected<TAB>disabled<TAB>xray<TAB>online
  jq -r '(.response | if type=="array" then . else (.nodes // []) end)[] | [.name, .address, (.isConnected|tostring), (.isDisabled|tostring), (.isXrayRunning|tostring), ((.usersOnline // 0)|tostring)] | @tsv' 2>/dev/null
}
vp_nodes_show() {
  vp_need_jq || return 1
  vp_api_on || { err "No API token. Create one in the panel (Settings › API tokens) and set it here."; return 1; }
  local json; json=$(vp_api_get /api/nodes) || { err "The panel did not answer (URL $(vp_api_url), or the token is wrong)."; return 1; }
  local name addr conn dis xray users total=0 bad=0 mark col
  printf '\n  %s%-18s %-24s %-13s %-6s %s%s\n' "$BOLD" "NODE" "ADDRESS" "STATE" "XRAY" "USERS" "$RST"
  while IFS=$'\t' read -r name addr conn dis xray users; do
    [[ -n $name ]] || continue; total=$((total+1))
    if [[ $dis == true ]]; then col=$GRY; mark="disabled"; elif [[ $conn == true ]]; then col=$GRN; mark="connected"; else col=$RED; mark="DISCONNECTED"; bad=$((bad+1)); fi
    printf '  %-18s %-24s %s● %-11s%s %-6s %s\n' "${name:0:18}" "${addr:0:24}" "$col" "$mark" "$RST" "$([[ $xray == true ]] && echo up || echo down)" "$users"
  done < <(vp_nodes_tsv <<<"$json")
  (( total )) || { info "The panel returned no nodes (or the API format differs in your panel version)."; return 0; }
  echo; (( bad )) && warn "$bad node(s) lost the connection to the panel." || ok "All enabled nodes are connected."
}
vp_cli_nodes() { vp_nodes_show; }
vp_api_stats() {
  vp_need_jq || return 1
  local json; json=$(vp_api_get /api/system/stats) || { err "The panel did not answer."; return 1; }
  printf '  Users: %s · online now: %s\n' "$(jq -r '.response.users.totalUsers // "?"' <<<"$json")" "$(jq -r '.response.onlineStats.onlineNow // "?"' <<<"$json")"
}
vp_api_menu() {
  section "Panel API (read-only)"
  info "Only reads: node states and counters. Nothing in the panel is changed. Create the token in the panel: Settings › API tokens."
  vp_api_on && ok "Using $(vp_api_url)" || info "Not configured."
  local -a items=("Show the nodes" "Show user counters" "Set token and URL" "Remove the token" "Back") descs=("State of every node" "Total users and users online" "Stored in $VP_TOKEN (mode 600)" "Forget the token" "Return")
  choose "What do you want to do?" items descs 0
  case $MENU_SEL in
    0) vp_nodes_show ;;
    1) vp_api_stats ;;
    2) ask_secret "API token"; local tok=$REPLY_SECRET; [[ $tok =~ ^[A-Za-z0-9._~+/=-]{16,}$ ]] || { err "That does not look like an API token."; return 1; }
       ask_line "Panel URL [$(vp_api_url)] (https://panel.example.com; empty = keep, the local panel needs nothing)"; local u=${REPLY_LINE// /}
       if [[ -n $u ]]; then nt_url_ok "$u" || { err "Not a valid http(s) URL."; return 1; }; ss_dirs; cfg_set "$VP_CONF" api_url "${u%/}"; fi
       ss_dirs; ( umask 077; printf '%s\n' "$tok" > "$VP_TOKEN" ); chmod 600 "$VP_TOKEN"; ok "Saved." ;;
    3) rm -f "$VP_TOKEN"; cfg_del "$VP_CONF" api_url; ok "Removed." ;;
  esac
}
mon_chk_nodes() {
  vp_api_on || return 0
  command -v jq >/dev/null 2>&1 || return 0
  local json name addr conn dis xray users key
  json=$(vp_api_get /api/nodes) || { return 0; }     # an unreachable panel is the job of the container check
  while IFS=$'\t' read -r name addr conn dis xray users; do
    [[ -n $name && $dis != true ]] || continue
    key=$(tr 'A-Z' 'a-z' <<<"node_$name" | sed 's/[^a-z0-9]/_/g')
    if [[ $conn == true ]]; then mon_report "$key" 0 "" "Node $name is connected again"
    else mon_report "$key" 1 "Node $name ($addr) lost its connection to the panel" "Node $name is connected" 2; fi
  done < <(vp_nodes_tsv <<<"$json")
}

# ============================================================
#  5. Port reachability
# ============================================================
vp_public_ip() { curl -fsS -m 8 https://api.ipify.org 2>/dev/null || curl -fsS -m 8 https://ifconfig.me 2>/dev/null; }
vp_reach_menu() {
  section "Port reachability"
  ask_line "TCP port to check (example: 443)"; local p=${REPLY_LINE// /}
  vp_port_ok "$p" || { err "Not a valid port."; return 1; }
  p=$((10#$p))
  if ss -Hltn "( sport = :$p )" 2>/dev/null | grep -q .; then ok "Something listens on port $p: $(ss -Hltnp "( sport = :$p )" 2>/dev/null | sed -n 's/.*users:(("\([^"]*\)".*/\1/p' | head -n 1)"; else err "Nothing listens on port $p on this server."; fi
  if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -q 'Status: active'; then
    if ufw status 2>/dev/null | grep -Eq "^$p(/tcp)? +(ALLOW|LIMIT)"; then ok "UFW allows $p from anywhere."; elif ufw status 2>/dev/null | grep -Eq "^$p(/tcp)? .*(ALLOW|LIMIT)"; then info "UFW allows $p only from certain addresses."; else warn "UFW has no allow rule for $p."; fi
  else info "UFW is not active."; fi
  local ip; ip=$(vp_public_ip)
  [[ $ip =~ ^[0-9.]+$ ]] || { warn "Could not find this server's public IP."; return 0; }
  info "Public IP: $ip. Asking check-host.net to try from several countries ..."
  vp_need_jq || return 0
  local id res i ok_n=0 all_n=0
  id=$(curl -fsS -m 15 -H 'Accept: application/json' "https://check-host.net/check-tcp?host=$ip:$p&max_nodes=6" 2>/dev/null | jq -r '.request_id // empty')
  [[ -n $id ]] || { warn "check-host.net did not answer. Open https://check-host.net/check-tcp?host=$ip:$p yourself."; return 0; }
  for i in 1 2 3; do sleep 4; res=$(curl -fsS -m 15 -H 'Accept: application/json' "https://check-host.net/check-result/$id" 2>/dev/null); jq -e 'to_entries | all(.value != null)' <<<"$res" >/dev/null 2>&1 && break; done
  ok_n=$(jq -r '[to_entries[] | select(.value != null) | select((.value[0] | type == "object") and (.value[0].time != null))] | length' <<<"$res" 2>/dev/null)
  all_n=$(jq -r '[to_entries[] | select(.value != null)] | length' <<<"$res" 2>/dev/null)
  if [[ $all_n =~ ^[0-9]+$ ]] && (( all_n > 0 )); then
    if (( ok_n == all_n )); then ok "Reachable from all $all_n locations."; elif (( ok_n == 0 )); then err "Not reachable from any of $all_n locations (firewall, provider filter, or nothing listening)."; else warn "Reachable from $ok_n of $all_n locations: a regional block is possible."; fi
  else info "No usable answer yet. Details: https://check-host.net/check-report/$id"; fi
}

# ============================================================
#  6. Move to another server / change the panel IP
# ============================================================
vp_hub_menu() {
  sub_menu "Remnawave › Reality & selfsteal" \
    "Reality & SNI check|Is a site good as Reality dest? Scan a list from this server|vp_reality_menu" \
    "Selfsteal site|A believable decoy website for your node|vp_self_menu|vp_self_badge"
}
vp_move_menu() {
  sub_menu "Remnawave › Reachability & migration" \
    "Port reachability|Listening, allowed by UFW and open from the internet?|vp_reach_menu" \
    "Migration guide|Moving the panel and database to a new server, in order|vp_move_guide" \
    "Change the panel IP on this node|Run on a NODE: replaces the firewall rule that lets the panel reach the node|vp_panel_ip_change"
}
vp_move_guide() {
  section "Moving the panel to a new server"
  cat <<GUIDE
  ${BOLD}Before:${RST} lower the TTL of the panel and subscription DNS records to 300 s a day earlier.

  ${BOLD}1. OLD server${RST}  Backup › Backup now (turn encryption on and keep the password). Download the file.
  ${BOLD}2. NEW server${RST}  Run this toolkit: System update, Install Docker, Firewall, SSH & Fail2ban.
  ${BOLD}3. NEW server${RST}  Copy the backup file here, then Backup › Restore (it restores database, panel files, Nginx and certificates).
  ${BOLD}4. DNS${RST}         Point the panel and subscription domains to the NEW server's IP.
  ${BOLD}5. NEW server${RST}  Remnawave › Domains & SSL: check that the certificate matches. Start the stack (Manage › Start).
  ${BOLD}6. EVERY node${RST}  The firewall only lets the OLD panel IP reach the node. On each node: Remnawave › Reachability & migration › Change the panel IP.
                 (or Servers (fleet) › Open the toolkit on a server)
  ${BOLD}7. Check${RST}       Monitor › Panel API › Show the nodes: every node must be connected.
  ${BOLD}8. After a few days${RST} switch the old server off. Keep the backup until then.

  The node keeps its certificate and its Secret Key: nothing is reinstalled on nodes.
GUIDE
}
vp_ufw_panel_rules() { ufw status numbered 2>/dev/null | grep 'Remnawave node API (panel only)'; }
vp_panel_ip_apply() {   # new_ip
  local line num port ports=() nums=()
  while IFS= read -r line; do
    num=$(sed -n 's/^\[ *\([0-9]*\)\].*/\1/p' <<<"$line"); port=$(sed -E 's/^\[ *[0-9]+\] *([0-9]+).*/\1/' <<<"$line")
    [[ $num =~ ^[0-9]+$ ]] && nums+=("$num"); [[ $port =~ ^[0-9]+$ ]] && ports+=("$port")
  done < <(vp_ufw_panel_rules)
  (( ${#ports[@]} )) || return 2
  local p; for p in $(printf '%s\n' "${ports[@]}" | sort -u); do ufw allow from "$1" to any port "$p" proto tcp comment 'Remnawave node API (panel only)' || return 1; done
  local i; for i in $(printf '%s\n' "${nums[@]}" | sort -rn); do ufw --force delete "$i" >/dev/null 2>&1; done
  ufw reload >/dev/null 2>&1 || true
}
vp_panel_ip_change() {
  section "Change the panel IP on this node"
  command -v ufw >/dev/null 2>&1 || { err "UFW is not installed."; return 1; }
  local cur; cur=$(vp_ufw_panel_rules)
  [[ -n $cur ]] || { err "No rule 'Remnawave node API (panel only)' found. The node was not opened by this toolkit."; return 1; }
  printf '%s\n' "$cur" | sed 's/^/    /'
  ask_line "New panel IP"; local ip=${REPLY_LINE// /}
  [[ $ip =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ || $ip =~ ^[0-9a-fA-F:]+$ && $ip == *:* ]] || { err "That is not an IP address."; return 1; }
  confirm "Allow $ip and remove the old rule(s)?" 1 || { info "Cancelled."; return 0; }
  steps_begin 1; run "Updating the firewall" vp_panel_ip_apply "$ip"; finish $?
}
#<<END:vpn>>

#<<MODULE:extras>>
# ============================================================
#  EXTRAS · small tools a VPN admin reaches for
#    login banner (MOTD) with live status · SSH key manager · connections per client IP · scheduled reboot
# ============================================================
EX_AUTH="${EX_AUTH:-$SS_ROOT/root/.ssh/authorized_keys}"
EX_MOTD_D="${EX_MOTD_D:-$SS_ROOT/etc/update-motd.d}"
EX_MOTD_FILE="${EX_MOTD_FILE:-}"
EX_PROFILE_D="${EX_PROFILE_D:-$SS_ROOT/etc/profile.d}"
EX_REBOOT_TIMER="server-setup-reboot"

register_module_extras() {
  register_task "Security" ex_keys   "SSH keys"             "List, add and remove the keys that may log in as root;Fingerprints shown, the last key cannot be removed" ex_keys_menu ex_keys_badge 0
  register_task "System"   ex_motd   "Login banner (MOTD)" "Load, RAM, disk, Docker and pending reboot when you log in over SSH" ex_motd_menu ex_motd_badge 0
  register_task "Monitor"  ex_conns  "Connections per client" "Who is connected to a port, grouped by address;Finds a single client hogging the server" ex_conns_menu "" 0
  register_task "System"   ex_reboot "Scheduled reboot"     "Reboots only when a reboot is pending (kernel updates), at the hour you choose" ex_reboot_menu ex_reboot_badge 0
  register_cli --motd ex_cli_motd "short status for the login banner"
}

# ---------- SSH key manager ----------
ex_key_ok() { [[ $1 =~ ^(ssh-ed25519|ssh-rsa|ecdsa-sha2-nistp(256|384|521)|sk-ssh-ed25519@openssh\.com)\ [A-Za-z0-9+/=]{20,}(\ [^[:cntrl:]]*)?$ ]]; }
ex_key_lines() { [[ -f $EX_AUTH ]] && grep -vE '^[[:space:]]*(#|$)' "$EX_AUTH"; }
ex_key_fp() { ssh-keygen -lf /dev/stdin <<<"$1" 2>/dev/null | awk '{print $2}'; }
ex_keys_badge() { local n; n=$(ex_key_lines | wc -l); (( n > 0 )) && printf '%s● %s key(s)' "$GRN" "$n" || printf '%s○ none' "$YEL"; }
ex_keys_list() {
  local i=0 line fp cm
  section "Authorized keys (root)"
  [[ -f $EX_AUTH ]] || { info "No authorized_keys file yet."; return 0; }
  while IFS= read -r line; do
    i=$((i+1)); fp=$(ex_key_fp "$line"); cm=$(awk '{print $3}' <<<"$line")
    printf '  %s%2d%s  %s  %s%s%s  %s\n' "$BOLD" "$i" "$RST" "$(awk '{print $1}' <<<"$line")" "$GRY" "${fp:-?}" "$RST" "${cm:--}"
  done < <(ex_key_lines)
  (( i )) || info "The file has no keys."
}
ex_key_backup() { cp -a "$EX_AUTH" "$EX_AUTH.bak-$(date +%Y%m%d-%H%M%S)" 2>/dev/null; return 0; }
ex_key_add() {   # one public key line
  ex_key_ok "$1" || return 2
  local body; body=$(awk '{print $2}' <<<"$1")
  if ex_key_lines | awk '{print $2}' | grep -qxF "$body"; then return 3; fi
  mkdir -p "$(dirname "$EX_AUTH")" && chmod 700 "$(dirname "$EX_AUTH")"
  [[ -f $EX_AUTH ]] && ex_key_backup
  { [[ -s $EX_AUTH && $(tail -c1 "$EX_AUTH" | wc -l) -eq 0 ]] && echo; printf '%s\n' "$1"; } >> "$EX_AUTH"
  chmod 600 "$EX_AUTH"
}
ex_key_remove() {   # number (1-based among real keys)
  local n=$1 total line body tmp; total=$(ex_key_lines | wc -l)
  [[ $n =~ ^[0-9]+$ ]] && (( n >= 1 && n <= total )) || return 2
  (( total > 1 )) || return 3                                        # never remove the last key
  line=$(ex_key_lines | sed -n "${n}p"); body=$(awk '{print $2}' <<<"$line")
  ex_key_backup; tmp=$(mktemp "$EX_AUTH.XXXXXX") || return 1
  awk -v b="$body" '$0 ~ /^[[:space:]]*(#|$)/ {print; next} $2 == b && !done {done=1; next} {print}' "$EX_AUTH" > "$tmp" && chmod 600 "$tmp" && mv -f "$tmp" "$EX_AUTH"
}
ex_keys_menu() {
  ex_keys_list
  local -a items=("Add a key" "Remove a key" "Back") descs=("Paste a public key (ssh-ed25519 AAAA...)" "Pick a number from the list" "Return")
  choose "What do you want to do?" items descs 2
  case $MENU_SEL in
    0) ask_line "Public key (one line)"; local k=$REPLY_LINE; [[ -n $k ]] || { info "Cancelled."; return 1; }
       ex_key_add "$k"; case $? in 0) ok "Added." ;; 2) err "That is not a public key line (it must start with ssh-ed25519, ssh-rsa, ecdsa-... )." ;; 3) info "That key is already there." ;; *) err "Could not write the file." ;; esac ;;
    1) ask_line "Number of the key to remove"; ex_key_remove "${REPLY_LINE// /}"
       case $? in 0) ok "Removed (a backup of the file was kept next to it)." ;; 2) err "No such number." ;; 3) err "That is the last key: removing it could lock you out. Add the new key first." ;; *) err "Could not write the file." ;; esac ;;
  esac
}

# ---------- login banner ----------
ex_motd_path() {
  if [[ -n $EX_MOTD_FILE ]]; then printf '%s' "$EX_MOTD_FILE"
  elif [[ -d $EX_MOTD_D ]]; then printf '%s/99-server-setup' "$EX_MOTD_D"
  else printf '%s/99-server-setup-motd.sh' "$EX_PROFILE_D"; fi
}
ex_motd_on() { [[ -f $(ex_motd_path) ]] && grep -q 'server-setup --motd' "$(ex_motd_path)"; }
ex_motd_badge() { ex_motd_on && printf '%s● on' "$GRN" || printf '%s○ off' "$GRY"; }
ex_motd_body() {
  if [[ $1 == profile ]]; then
    printf '#!/bin/sh\n# Managed by server-setup.sh\ncase "$-" in *i*) [ -n "$SSH_CONNECTION" ] && [ -z "$SS_MOTD_SHOWN" ] && [ -x %s ] && { SS_MOTD_SHOWN=1; export SS_MOTD_SHOWN; %s --motd; } ;; esac\n' "$SS_BIN" "$SS_BIN"
  else
    printf '#!/bin/sh\n# Managed by server-setup.sh\n[ -x %s ] && %s --motd\n' "$SS_BIN" "$SS_BIN"
  fi
}
ex_motd_apply() {
  local f kind=motd; f=$(ex_motd_path); [[ $f == *.sh ]] && kind=profile
  mkdir -p "$(dirname "$f")" || return 1
  ex_motd_body "$kind" > "$f" && chmod 755 "$f"
}
ex_motd_remove() { rm -f "$(ex_motd_path)"; return 0; }
ex_cli_motd() {
  local load up mem disk dk rb c
  load=$(cut -d' ' -f1-3 "${PF_PROC:-/proc}/loadavg" 2>/dev/null)
  mem=$(awk '/^MemTotal/ {t=$2} /^MemAvailable/ {a=$2} END {if (t>0) printf "%d", (t-a)*100/t}' "${SERVER_SETUP_MEMINFO:-/proc/meminfo}" 2>/dev/null)
  disk=$(df -P / 2>/dev/null | awk 'NR==2 {gsub("%","",$5); print $5}')
  up=$(uptime -p 2>/dev/null | sed 's/^up //')
  [[ -t 1 ]] && c=1 || c=0
  local g="" y="" r="" z="" b=""; if (( c )); then g=$'\e[32m'; y=$'\e[33m'; r=$'\e[31m'; z=$'\e[0m'; b=$'\e[1m'; fi
  local mc=$g dc=$g; (( ${mem:-0} >= 85 )) && mc=$r || { (( ${mem:-0} >= 60 )) && mc=$y; }; (( ${disk:-0} >= 85 )) && dc=$r || { (( ${disk:-0} >= 60 )) && dc=$y; }
  printf '\n  %s%s%s · up %s\n' "$b" "$(hostname)" "$z" "${up:--}"
  printf '  load %s · RAM %s%s%%%s · disk %s%s%%%s' "${load:--}" "$mc" "${mem:--}" "$z" "$dc" "${disk:--}" "$z"
  if command -v docker >/dev/null 2>&1; then dk=$(docker ps -q 2>/dev/null | wc -l); printf ' · docker %s running' "$dk"; fi
  printf '\n'
  [[ -f /var/run/reboot-required ]] && printf '  %s! reboot required%s\n' "$y" "$z"
  printf '  %sserver-setup%s opens the toolkit\n\n' "$g" "$z"
}
ex_motd_menu() {
  section "Login banner (MOTD)"
  info "Shows load, RAM, disk, Docker and a pending reboot right after you log in over SSH. File: $(ex_motd_path)"
  pf_toggle_menu "The login banner" ex_motd_on ex_motd_apply ex_motd_remove "Installing the banner" "Removing the banner"
}

# ---------- connections per client ----------
ex_conn_table() {   # port|all -> "count ip" lines, busiest first
  local filter=""; [[ $1 != all ]] && filter="( sport = :$1 )"
  # shellcheck disable=SC2086
  ss -Htn state established $filter 2>/dev/null | awk '{p=$NF; sub(/:[0-9]+$/, "", p); gsub(/[\[\]]/, "", p); if (p != "") c[p]++} END {for (i in c) print c[i], i}' | sort -rn
}
ex_conns_menu() {
  section "Connections per client"
  ask_line "Local port (example: 443; empty = all ports)"; local p=${REPLY_LINE// /}
  [[ -z $p ]] && p=all
  [[ $p == all ]] || vp_port_ok "$p" || { err "Not a valid port."; return 1; }
  local rows total n=0 c ip mx=0
  rows=$(ex_conn_table "$p" | head -n 15); total=$(ex_conn_table "$p" | awk '{s+=$1} END {print s+0}')
  [[ -n $rows ]] || { info "No established connections."; return 0; }
  mx=$(head -n 1 <<<"$rows" | awk '{print $1}')
  printf '\n  %sTop clients (%s connections in total)%s\n' "$BOLD" "$total" "$RST"
  while read -r c ip; do
    n=$(( c * 100 / (mx > 0 ? mx : 1) )); dash_bar "$n" 20
    printf '   %5s  %s  %s\n' "$c" "$DASH_BAR" "$ip"
  done <<<"$rows"
  (( mx * 100 > total * 40 && total >= 50 )) && warn "One address holds more than 40% of all connections."
  return 0
}

# ---------- scheduled reboot ----------
ex_reboot_on() { systemctl is-enabled "$EX_REBOOT_TIMER.timer" >/dev/null 2>&1; }
ex_reboot_badge() { ex_reboot_on && printf '%s● %s' "$GRN" "$(mon_cfg reboot_when 'on')" || printf '%s○ off' "$GRY"; }
ex_reboot_install() {   # weekday(Mon..Sun|*) hour
  local cal; cal="*-*-* $(printf '%02d' "$2"):30:00"; [[ $1 != '*' ]] && cal="$1 *-*-* $(printf '%02d' "$2"):30:00"
  mkdir -p "$SS_UNITS" || return 1
  cat > "$SS_UNITS/$EX_REBOOT_TIMER.service" <<UNIT
[Unit]
Description=Reboot when a reboot is pending (Server Setup Toolkit)

[Service]
Type=oneshot
ExecStart=/bin/sh -c 'test -f /var/run/reboot-required && /bin/systemctl reboot || true'
UNIT
  cat > "$SS_UNITS/$EX_REBOOT_TIMER.timer" <<UNIT
[Unit]
Description=Scheduled reboot window (Server Setup Toolkit)

[Timer]
OnCalendar=$cal
Persistent=false

[Install]
WantedBy=timers.target
UNIT
  systemctl daemon-reload && systemctl enable --now "$EX_REBOOT_TIMER.timer" || return 1
  cfg_set "$MON_CONF" reboot_when "$([[ $1 == '*' ]] && echo daily || echo "$1") $(printf '%02d' "$2"):30"
}
ex_reboot_remove() {
  systemctl disable --now "$EX_REBOOT_TIMER.timer" >/dev/null 2>&1 || true
  rm -f "$SS_UNITS/$EX_REBOOT_TIMER.timer" "$SS_UNITS/$EX_REBOOT_TIMER.service"
  systemctl daemon-reload >/dev/null 2>&1 || true
  cfg_del "$MON_CONF" reboot_when
}
ex_reboot_menu() {
  section "Scheduled reboot"
  info "Kernel updates only take effect after a reboot. This reboots at a quiet hour, and ONLY when the system says one is needed."
  warn "Users are disconnected for about a minute. Pick a quiet hour (server time)."
  local -a items=("Every night" "Once a week" "Turn off" "Back") descs=("Only on nights when a reboot is pending" "Choose the weekday" "No automatic reboots" "Return")
  choose "When?" items descs 1
  local day='*' h
  case $MENU_SEL in
    0|1) if [[ $MENU_SEL == 1 ]]; then ask_line "Weekday (Mon Tue Wed Thu Fri Sat Sun) [Sun]"; day=${REPLY_LINE// /}; [[ -n $day ]] || day=Sun; [[ $day =~ ^(Mon|Tue|Wed|Thu|Fri|Sat|Sun)$ ]] || { err "Use Mon, Tue, Wed, Thu, Fri, Sat or Sun."; return 1; }; fi
         ask_line "Hour 0-23 [4]"; h=${REPLY_LINE// /}; [[ -n $h ]] || h=4; [[ $h =~ ^[0-9]+$ ]] && (( 10#$h <= 23 )) || { err "Use a number from 0 to 23."; return 1; }
         steps_begin 1; run "Installing the reboot timer" ex_reboot_install "$day" "$(( 10#$h ))"; finish $? ;;
    2) steps_begin 1; run "Removing the reboot timer" ex_reboot_remove; finish $? ;;
  esac
}
#<<END:extras>>

#<<MODULE:f2bx>>
# ============================================================
#  F2BX · Fail2ban with every option
#    Presets (Security › SSH & Fail2ban: Balanced / Strict / Paranoid) AND manual values side by side.
#    Manual values live in /etc/server-setup/fail2ban.conf and are written to ONE override file
#    (jail.d/zz-server-setup-custom.local) that wins over the preset file. "Reset" removes that file: back to the preset.
#    Every write is tested with `fail2ban-client -t` and rolled back on failure.
# ============================================================
F2X_CONF="${F2X_CONF:-$SS_ETC/fail2ban.conf}"
f2x_file() { printf '%s/jail.d/zz-server-setup-custom.local' "${F2B_DIR:-/etc/fail2ban}"; }
f2x_preset_file() { printf '%s/jail.d/server-setup.local' "${F2B_DIR:-/etc/fail2ban}"; }
f2x_cfg() { cfg_get "$F2X_CONF" "$1" "${2:-}"; }

register_module_f2bx() {
  register_task "Security" f2x "Fail2ban (all options)" "Presets and every value by hand: ban time, window, tries, ban increase;Ban or unban an IP, whitelist, jails;Status with counters" f2x_menu f2x_badge 0
}
f2x_up() { command -v fail2ban-client >/dev/null 2>&1 && systemctl is-active --quiet fail2ban 2>/dev/null; }
f2x_badge() {
  if ! command -v fail2ban-client >/dev/null 2>&1; then printf '%s○ not installed' "$GRY"; return; fi
  f2x_up || { printf '%s● installed, stopped' "$YEL"; return; }
  [[ -f $(f2x_file) ]] && printf '%s● running · custom' "$GRN" || printf '%s● running' "$GRN"
}
f2x_menu() {
  sub_menu "Security › Fail2ban (all options)" \
    "Status & jails|Every jail with failed / banned counters and the banned addresses|f2x_status" \
    "Quick setup (presets)|Balanced, Strict or Paranoid; installs Fail2ban when needed|task_fail2ban" \
    "Manual values|Ban time, window, tries, ban increase, ban method, sshd filter mode|f2x_values_menu|f2x_badge_values" \
    "Whitelist|Addresses that are never banned|f2x_white_menu|f2x_badge_white" \
    "Ban or unban an address|Ban one now, unban one, unban everyone|f2x_ban_menu" \
    "Jails|Repeat-offender jail, the panel login jail, per-jail values|f2x_jails_menu" \
    "Show the configuration|The files in use and the effective values|f2x_show" \
    "Reset to the preset|Delete the manual overrides|f2x_reset" \
    "Restart / remove|Restart the service, or uninstall Fail2ban|f2x_service_menu"
}
f2x_badge_values() { [[ -f $(f2x_file) ]] && printf '%s● custom' "$GRN" || printf '%s○ preset' "$GRY"; }
f2x_badge_white() { local n; n=$(f2x_cfg ignoreip | wc -w); (( n > 0 )) && printf '%s● %s address(es)' "$GRN" "$n" || printf '%s○ none' "$GRY"; }

# ---------- validation ----------
f2x_time_ok() { [[ $1 =~ ^(-1|[0-9]+[smhdw]?)$ ]] && { [[ $1 == -1 ]] || (( 10#${1%%[smhdw]} >= 1 )); }; }
f2x_int_ok() { [[ $1 =~ ^[0-9]+$ ]] && (( 10#$1 >= $2 && 10#$1 <= $3 )); }
f2x_num_ok() { [[ $1 =~ ^[0-9]+(\.[0-9]+)?$ ]]; }
F2X_ACTIONS=(ufw iptables-multiport iptables-allports nftables-multiport nftables-allports)
f2x_action_ok() { in_list "$1" "${F2X_ACTIONS[@]}"; }

# ---------- render, test, apply ----------
f2x_render() {
  local v k
  printf '# Managed by server-setup.sh (Fail2ban › Manual values). Delete this file to go back to the preset.\n[DEFAULT]\n'
  for k in bantime findtime maxretry; do v=$(f2x_cfg "$k"); [[ -n $v ]] && printf '%s = %s\n' "$k" "$v"; done
  v=$(f2x_cfg increment); [[ -n $v ]] && printf 'bantime.increment = %s\n' "$v"
  v=$(f2x_cfg incfactor); [[ -n $v ]] && printf 'bantime.factor = %s\n' "$v"
  v=$(f2x_cfg maxtime);   [[ -n $v ]] && printf 'bantime.maxtime = %s\n' "$v"
  v=$(f2x_cfg banaction); [[ -n $v ]] && printf 'banaction = %s\nbanaction_allports = %s\n' "$v" "${v/multiport/allports}"
  v=$(f2x_cfg ignoreip);  [[ -n $v ]] && printf 'ignoreip = 127.0.0.1/8 ::1 %s\n' "$v"
  v=$(f2x_cfg sshd_mode); [[ -n $v ]] && printf '\n[sshd]\nenabled = true\nmode = %s\n' "$v"
  for k in recidive; do
    if [[ -n $(f2x_cfg ${k}_on) ]]; then
      printf '\n[recidive]\nenabled  = %s\nbackend  = auto\nlogpath  = /var/log/fail2ban.log\n' "$(f2x_cfg ${k}_on)"
      v=$(f2x_cfg recidive_bantime);  printf 'bantime  = %s\n' "${v:-1w}"
      v=$(f2x_cfg recidive_findtime); printf 'findtime = %s\n' "${v:-1d}"
      v=$(f2x_cfg recidive_maxretry); printf 'maxretry = %s\n' "${v:-3}"
    fi
  done
}
f2x_has_overrides() { [[ -n $(cat "$F2X_CONF" 2>/dev/null | grep -v '^[[:space:]]*#' | grep -v '^[[:space:]]*$') ]]; }
f2x_apply() {   # writes the override file from the stored values, tests, reloads; rolls back on any failure
  local f bak=""; f=$(f2x_file)
  mkdir -p "$(dirname "$f")" || return 1
  [[ -f $f ]] && { bak=$(mktemp "${TMPDIR:-/tmp}/f2x.XXXXXX"); cp -a "$f" "$bak"; }
  if f2x_has_overrides; then f2x_render > "$f"; else rm -f "$f"; fi
  [[ -f /var/log/fail2ban.log ]] || { [[ $(f2x_cfg recidive_on) == true ]] && touch /var/log/fail2ban.log; }
  if command -v fail2ban-client >/dev/null 2>&1; then
    if ! fail2ban-client -t >>"$LOG" 2>&1; then
      if [[ -n $bak ]]; then cp -a "$bak" "$f"; else rm -f "$f"; fi
      [[ -n $bak ]] && rm -f "$bak"
      err "Fail2ban rejected this configuration. Nothing was changed."; return 1
    fi
    systemctl is-active --quiet fail2ban 2>/dev/null && { fail2ban-client reload >>"$LOG" 2>&1 || systemctl restart fail2ban >>"$LOG" 2>&1; }
  fi
  [[ -n $bak ]] && rm -f "$bak"
  return 0
}
f2x_set() {   # key value  (empty value = remove the key) -> apply
  local old; old=$(f2x_cfg "$1")
  ss_dirs
  if [[ -n $2 ]]; then cfg_set "$F2X_CONF" "$1" "$2"; else cfg_del "$F2X_CONF" "$1"; fi
  if f2x_apply; then [[ -n ${F2X_QUIET:-} ]] || ok "Saved: $1 ${2:+= $2}"; return 0; fi
  if [[ -n $old ]]; then cfg_set "$F2X_CONF" "$1" "$old"; else cfg_del "$F2X_CONF" "$1"; fi
  return 1
}
f2x_need() {
  command -v fail2ban-client >/dev/null 2>&1 && return 0
  warn "Fail2ban is not installed. Use \"Quick setup (presets)\" first."; return 1
}
f2x_effective() {   # key -> effective value of the sshd jail ("-" when unknown)
  local v; v=$(fail2ban-client get sshd "$1" 2>/dev/null | head -n 1); printf '%s' "${v:--}"
}

# ---------- status ----------
f2x_status() {
  section "Fail2ban status"
  f2x_need || return 1
  f2x_up || { err "Fail2ban is installed but not running. Restart it under \"Restart / remove\"."; return 1; }
  f2b_audit
  printf '\n  %sEffective values (sshd jail)%s\n' "$BOLD" "$RST"
  printf '    ban time %s · window %s · tries %s\n' "$(f2x_effective bantime)" "$(f2x_effective findtime)" "$(f2x_effective maxretry)"
}

# ---------- manual values ----------
f2x_ask_value() {   # key "label" validator default-hint
  local cur; cur=$(f2x_cfg "$1"); [[ -n $cur ]] || cur=$4
  ask_line "$2 [${cur:-unset}] (empty = keep, - = remove my value)"
  local v=${REPLY_LINE// /}
  [[ -n $v ]] || { info "Kept."; return 0; }
  if [[ $v == - ]]; then f2x_set "$1" ""; return; fi
  "$3" "$v" || { err "That value is not valid for $2."; return 1; }
  f2x_set "$1" "$v"
}
f2x_v_time()  { f2x_time_ok "$1"; }
f2x_v_tries() { f2x_int_ok "$1" 1 100; }
f2x_v_fact()  { f2x_num_ok "$1"; }
f2x_values_menu() {
  sub_menu "Fail2ban › Manual values" \
    "Ban time|How long an address stays banned: 10m, 1h, 24h, 7d, 4w, or -1 = forever|f2x_val_bantime|f2x_b_bantime" \
    "Window|Failures are counted inside this time (default 10m)|f2x_val_findtime|f2x_b_findtime" \
    "Tries|Failures inside the window before a ban (1-100)|f2x_val_maxretry|f2x_b_maxretry" \
    "Longer bans for repeat offenders|Every new ban lasts longer (bantime.increment)|f2x_val_increment|f2x_b_increment" \
    "Ban method|ufw, iptables, nftables (must match your firewall)|f2x_val_banaction|f2x_b_banaction" \
    "SSH filter mode|normal, ddos or aggressive (aggressive also catches failed key tries)|f2x_val_mode|f2x_b_mode"
}
f2x_b_show() { local v; v=$(f2x_cfg "$1"); [[ -n $v ]] && printf '%s● %s' "$GRN" "$v" || printf '%s○ preset' "$GRY"; }
f2x_b_bantime() { f2x_b_show bantime; }; f2x_b_findtime() { f2x_b_show findtime; }; f2x_b_maxretry() { f2x_b_show maxretry; }
f2x_b_increment() { f2x_b_show increment; }; f2x_b_banaction() { f2x_b_show banaction; }; f2x_b_mode() { f2x_b_show sshd_mode; }
f2x_val_bantime()  { f2x_need && f2x_ask_value bantime  "Ban time" f2x_v_time 24h; }
f2x_val_findtime() { f2x_need && f2x_ask_value findtime "Window"   f2x_v_time 10m; }
f2x_val_maxretry() { f2x_need && f2x_ask_value maxretry "Tries"    f2x_v_tries 3; }
f2x_val_increment() {
  f2x_need || return 1
  local -a items=("Turn on" "Turn off" "Back") descs=("Each repeat ban is longer (factor and maximum below)" "Every ban lasts the same time" "Return")
  choose "Longer bans for repeat offenders" items descs 0
  case $MENU_SEL in
    0) f2x_set increment true || return 1
       f2x_ask_value incfactor "Growth factor (2 = doubles each time)" f2x_v_fact 2 || return 1
       f2x_ask_value maxtime "Longest ban" f2x_v_time 4w ;;
    1) f2x_set increment false ;;
  esac
}
f2x_val_banaction() {
  f2x_need || return 1
  local -a descs=("Through UFW (recommended when UFW is your firewall)" "iptables, only the SSH ports" "iptables, all ports" "nftables, only the SSH ports" "nftables, all ports")
  local -a items=("${F2X_ACTIONS[@]}"); items+=("Back"); descs+=("Return")
  choose "Ban method" items descs 0
  (( MENU_SEL < ${#F2X_ACTIONS[@]} )) && f2x_set banaction "${F2X_ACTIONS[MENU_SEL]}"
}
f2x_val_mode() {
  f2x_need || return 1
  local -a items=("normal" "ddos" "aggressive" "Back") descs=("Failed passwords and invalid users" "Adds connections that open and close without logging in" "Everything above, plus failed key attempts and pre-auth errors" "Return")
  choose "SSH filter mode" items descs 0
  (( MENU_SEL < 3 )) && f2x_set sshd_mode "${items[MENU_SEL]}"
}

# ---------- whitelist ----------
f2x_white_list() { local ip; for ip in $(f2x_cfg ignoreip); do printf '    %s\n' "$ip"; done; }
f2x_seed_white() {   # first manual whitelist: keep what the preset already protects
  [[ -n $(f2x_cfg ignoreip) || ! -f $(f2x_preset_file) ]] && return 0
  local line seed; line=$(sed -n 's/^ignoreip[[:space:]]*=[[:space:]]*//p' "$(f2x_preset_file)" | head -n 1)
  seed=$(printf '%s\n' $line | grep -vxE '127\.0\.0\.1/8|::1' | xargs)
  [[ -n $seed ]] && { ss_dirs; cfg_set "$F2X_CONF" ignoreip "$seed"; }
  return 0
}
f2x_white_add() {   # ip -> rc 0 added, 2 invalid, 3 exists
  valid_ip "$1" || return 2
  f2x_seed_white
  in_list "$1" $(f2x_cfg ignoreip) && return 3
  F2X_QUIET=1 f2x_set ignoreip "$(printf '%s %s' "$(f2x_cfg ignoreip)" "$1" | xargs)"
}
f2x_white_remove() {   # ip
  f2x_seed_white
  in_list "$1" $(f2x_cfg ignoreip) || return 3
  local out="" ip; for ip in $(f2x_cfg ignoreip); do [[ $ip == "$1" ]] || out+="$ip "; done
  F2X_QUIET=1 f2x_set ignoreip "$(xargs <<<"$out")"
}
f2x_white_menu() {
  section "Whitelist"
  f2x_need || return 1
  info "These addresses are never banned. Add your own IP and your office or home range."
  local list; list=$(f2x_white_list); [[ -n $list ]] && printf '%s\n' "$list" || info "The list is empty."
  local cip; cip=$(detect_client_ip)
  local -a items=("Add an address" "Remove an address" "Add my current IP${cip:+ ($cip)}" "Back") descs=("IP or range such as 203.0.113.0/24" "Pick one to remove" "The address you are connected from" "Return")
  choose "What do you want to do?" items descs 0
  case $MENU_SEL in
    0) ask_line "Address or range"; f2x_white_add "${REPLY_LINE// /}"; case $? in 0) ok "Added." ;; 2) err "Not a valid IP or range." ;; 3) info "Already listed." ;; *) return 1 ;; esac ;;
    1) ask_line "Address to remove"; f2x_white_remove "${REPLY_LINE// /}"; case $? in 0) ok "Removed." ;; 3) err "That address is not in the list." ;; *) return 1 ;; esac ;;
    2) [[ -n $cip ]] || { err "Could not detect your address."; return 1; }; f2x_white_add "$cip"; case $? in 0) ok "Added $cip." ;; 3) info "Already listed." ;; *) return 1 ;; esac ;;
  esac
}

# ---------- ban / unban ----------
f2x_jail_names() { fail2ban-client status 2>/dev/null | sed -n 's/.*Jail list:[[:space:]]*//p' | tr -d ','; }
f2x_ban_ip() {   # jail ip
  valid_ip "$2" || return 2
  fail2ban-client set "$1" banip "$2" >>"$LOG" 2>&1
}
f2x_unban_ip() { valid_ip "$1" || return 2; fail2ban-client unban "$1" >>"$LOG" 2>&1; }
f2x_ban_menu() {
  section "Ban or unban an address"
  f2x_need || return 1; f2x_up || { err "Fail2ban is not running."; return 1; }
  local -a items=("Ban an address now" "Unban an address" "Unban everyone" "Show who is banned" "Back") descs=("Immediately, in a jail you choose" "Remove one ban" "Clear every ban in every jail" "Per jail" "Return")
  choose "What do you want to do?" items descs 0
  local ip jails j
  case $MENU_SEL in
    0) ask_line "Address to ban"; ip=${REPLY_LINE// /}; valid_ip "$ip" || { err "Not a valid IP address."; return 1; }
       if [[ -n $(detect_client_ip) && $ip == "$(detect_client_ip)" ]]; then err "That is the address you are connected from: banning it would cut you off."; return 1; fi
       jails=$(f2x_jail_names); j=sshd; in_list sshd $jails || j=$(awk '{print $1}' <<<"$jails")
       [[ -n $j ]] || { err "No jail is active."; return 1; }
       if f2x_ban_ip "$j" "$ip"; then ok "$ip is banned in the $j jail."; else err "Could not ban $ip (see $LOG)."; return 1; fi ;;
    1) task_f2b_unban ;;
    2) confirm "Remove EVERY ban?" 0 || return 0; fail2ban-client unban --all >>"$LOG" 2>&1 && ok "All bans removed." || { err "Could not unban."; return 1; } ;;
    3) f2b_audit ;;
  esac
}

# ---------- jails ----------
f2x_jails_menu() {
  sub_menu "Fail2ban › Jails" \
    "Repeat offenders (recidive)|Longer ban for addresses that keep getting banned|f2x_recidive_menu|f2x_b_recidive" \
    "Panel login jail|Bans failed Remnawave panel logins (Security › Hardening)|h2_panel_menu|h2_badge_panel_safe"
}
h2_badge_panel_safe() { if declare -F h2_panel_on >/dev/null && h2_panel_on; then printf '%s● on' "$GRN"; else printf '%s○ off' "$GRY"; fi; }
f2x_b_recidive() { [[ $(f2x_cfg recidive_on) == true ]] && printf '%s● on' "$GRN" || printf '%s○ off' "$GRY"; }
f2x_recidive_menu() {
  section "Repeat offenders (recidive)"
  f2x_need || return 1
  info "Watches Fail2ban's own log: an address banned several times in a day gets a much longer ban."
  local -a items=("Turn on" "Turn off" "Change the values" "Back") descs=("Defaults: 3 bans in 1 day -> 1 week" "Remove the jail" "Ban time, window, number of bans" "Return")
  choose "What do you want to do?" items descs 0
  case $MENU_SEL in
    0) f2x_set recidive_on true ;;
    1) f2x_set recidive_on "" && { cfg_del "$F2X_CONF" recidive_bantime; cfg_del "$F2X_CONF" recidive_findtime; cfg_del "$F2X_CONF" recidive_maxretry; f2x_apply; } ;;
    2) [[ $(f2x_cfg recidive_on) == true ]] || { err "Turn the jail on first."; return 1; }
       f2x_ask_value recidive_bantime "Ban time" f2x_v_time 1w || return 1
       f2x_ask_value recidive_findtime "Window" f2x_v_time 1d || return 1
       f2x_ask_value recidive_maxretry "Number of bans" f2x_v_tries 3 ;;
  esac
}

# ---------- show, reset, service ----------
f2x_show() {
  section "Fail2ban configuration"
  f2x_need || return 1
  local f
  for f in "$(f2x_preset_file)" "$(f2x_file)"; do
    if [[ -f $f ]]; then printf '  %s%s%s\n' "$BOLD" "$f" "$RST"; sed 's/^/    /' "$f"; echo; fi
  done
  f2x_up && printf '  %sEffective (sshd jail)%s\n    ban time %s · window %s · tries %s · ignore: %s\n' "$BOLD" "$RST" "$(f2x_effective bantime)" "$(f2x_effective findtime)" "$(f2x_effective maxretry)" "$(f2x_effective ignoreip | tr '\n' ' ')"
}
f2x_reset() {
  section "Reset to the preset"
  f2x_has_overrides || { info "There are no manual values."; return 0; }
  confirm "Delete all manual Fail2ban values and go back to the preset?" 0 || { info "Cancelled."; return 0; }
  : > "$F2X_CONF"; f2x_apply && ok "Back to the preset."
}
f2x_service_menu() {
  section "Restart / remove"
  local -a items=("Restart Fail2ban" "Uninstall Fail2ban" "Back") descs=("Restart and wait until it answers" "Stops it and removes the package (bans are lost)" "Return")
  choose "What do you want to do?" items descs 0
  case $MENU_SEL in
    0) steps_begin 1; run "Restarting Fail2ban" f2b_start; finish $? ;;
    1) confirm "Uninstall Fail2ban? SSH will no longer be protected against guessing." 0 || return 0
       steps_begin 1; run "Removing Fail2ban" bash -c "systemctl disable --now fail2ban; apt-get -y purge fail2ban"; finish $? ;;
  esac
}
#<<END:f2bx>>

#<<MODULE:csx>>
# ============================================================
#  CSX · CrowdSec with every option
#    Install (bouncer type of your choice), ban / unban, whitelist, collections, log sources,
#    default ban time, alerts & metrics, remove. Nothing here is hidden behind a preset.
#    Files we own:  parsers/s02-enrich/server-setup-whitelist.yaml
#                   acquis.d/server-setup-*.yaml
#    Every config change is tested with `crowdsec -t` and rolled back when CrowdSec rejects it.
# ============================================================
CS_DIR="${CS_DIR:-/etc/crowdsec}"
CSX_CONF="${CSX_CONF:-$SS_ETC/crowdsec.conf}"
CSX_COLLECTIONS=(crowdsecurity/linux crowdsecurity/sshd crowdsecurity/nginx crowdsecurity/base-http-scenarios crowdsecurity/http-cve crowdsecurity/whitelist-good-actors crowdsecurity/iptables crowdsecurity/nginx-proxy-manager crowdsecurity/postfix)
CSX_COLL_DESC=("Base parsers for syslog/auth.log" "SSH brute-force scenarios" "Nginx access/error log parsing" "Generic web attacks (scanners, probes)" "Known web CVE exploitation attempts" "Never ban CDNs and search engines" "Port scans seen by the firewall" "Nginx Proxy Manager logs" "Postfix mail server")
csx_cfg() { cfg_get "$CSX_CONF" "$1" "${2:-}"; }
csx_wl_file()  { printf '%s/parsers/s02-enrich/server-setup-whitelist.yaml' "$CS_DIR"; }
csx_acq_dir()  { printf '%s/acquis.d' "$CS_DIR"; }
csx_profiles() { printf '%s/profiles.yaml' "$CS_DIR"; }

register_module_csx() {
  register_task "Security" csx "CrowdSec (all options)" "Install with the bouncer you want, ban or unban an IP, whitelist;Collections, log sources, default ban time;Alerts, metrics, console" csx_menu csx_badge 0
}
csx_installed() { command -v cscli >/dev/null 2>&1; }
csx_up() { csx_installed && systemctl is-active --quiet crowdsec 2>/dev/null; }
csx_bouncer_pkg() { local p; for p in crowdsec-firewall-bouncer-nftables crowdsec-firewall-bouncer-iptables; do pm_has "$p" && { printf '%s' "$p"; return 0; }; done; return 1; }
csx_bouncer_up() { systemctl is-active --quiet crowdsec-firewall-bouncer 2>/dev/null; }
csx_badge() {
  csx_installed || { printf '%s○ not installed' "$GRY"; return; }
  csx_up || { printf '%s● installed, stopped' "$YEL"; return; }
  csx_bouncer_up && printf '%s● running · bouncer on' "$GRN" || printf '%s● running · no bouncer' "$YEL"
}
csx_need() {
  csx_installed && return 0
  warn "CrowdSec is not installed. Use \"Install / change bouncer\" first."; return 1
}
csx_menu() {
  sub_menu "Security › CrowdSec (all options)" \
    "Status|Service, bouncer, bans, collections, metrics|csx_status" \
    "Install / change bouncer|Official repository, engine, iptables or nftables bouncer|csx_install_menu" \
    "Bans (decisions)|List, ban an address, unban one or all|csx_ban_menu" \
    "Whitelist|Addresses CrowdSec must never ban|csx_white_menu|csx_badge_white" \
    "Collections|Rule packs for nginx, ssh, web attacks, CVEs and more|csx_coll_menu" \
    "Log sources|Which logs CrowdSec reads (nginx, ssh, custom paths)|csx_acq_menu|csx_badge_acq" \
    "Default ban time|How long CrowdSec bans (profiles.yaml)|csx_duration_menu|csx_badge_duration" \
    "Alerts & metrics|Recent alerts, what the engine parsed|csx_alerts_menu" \
    "Console & hub|Link to the web console, update the rule hub|csx_console_menu" \
    "Restart / remove|Restart the services, or uninstall CrowdSec|csx_service_menu"
}

# ---------- validation ----------
csx_dur_ok()  { [[ $1 =~ ^[0-9]+[smhd]$ ]] && (( 10#${1%[smhd]} >= 1 )); }
csx_coll_ok() { [[ $1 =~ ^[a-z0-9_-]+/[a-z0-9._-]+$ ]]; }
csx_path_ok() { [[ $1 =~ ^/[A-Za-z0-9_./*?@+-]+$ && $1 != *..* ]]; }
csx_type_ok() { [[ $1 =~ ^[a-z0-9_-]{1,30}$ ]]; }
csx_reason_ok() { [[ $1 =~ ^[A-Za-z0-9\ ._:,@/-]{1,80}$ ]]; }

# ---------- applying config ----------
csx_test()   { command -v crowdsec >/dev/null 2>&1 || return 0; crowdsec -t >>"$LOG" 2>&1; }
csx_reload() { systemctl reload crowdsec >>"$LOG" 2>&1 || systemctl restart crowdsec >>"$LOG" 2>&1; }
csx_commit() {   # after a file was changed: test, reload. $1 = backup file to restore on failure ("" = remove nothing)
  if csx_test; then csx_reload || { warn "CrowdSec did not reload; see $LOG"; return 1; }; return 0; fi
  err "CrowdSec rejected this configuration (details in $LOG). Rolling back."
  return 1
}

# ---------- status ----------
csx_status() {
  section "CrowdSec status"
  csx_need || return 1
  csx_up && ok "Engine: running" || err "Engine: not running (see Restart / remove)"
  if csx_bouncer_up; then ok "Firewall bouncer: running ($(csx_bouncer_pkg || echo unknown package))"
  else warn "Firewall bouncer: not running. Without it CrowdSec only decides, nothing is blocked."; fi
  csx_up || return 1
  local n; n=$(cscli decisions list -o raw 2>/dev/null | tail -n +2 | grep -c .)
  printf '  Active bans: %s%s%s\n' "$BOLD" "${n:-0}" "$RST"
  printf '\n  %sCollections%s\n' "$BOLD" "$RST"; cscli collections list 2>&1 | head -n 20 | sed 's/^/    /'
  printf '\n  %sBouncers%s\n' "$BOLD" "$RST"; cscli bouncers list 2>&1 | head -n 10 | sed 's/^/    /'
}

# ---------- install ----------
csx_install_menu() {
  need_debian_family "CrowdSec setup here uses apt" || return 1
  section "CrowdSec install"
  info "CrowdSec reads logs, decides who to ban and shares/receives a community blocklist. It runs next to Fail2ban."
  warn "Untested on real servers by this tool. It adds CrowdSec's official apt repository to this server."
  csx_installed && ok "The engine is already installed." || info "CrowdSec is not installed."
  local cur; cur=$(csx_bouncer_pkg || true); [[ -n $cur ]] && info "Current bouncer: $cur"
  local -a items=("Install with the iptables bouncer" "Install with the nftables bouncer" "Engine only (no blocking!)" "Back") descs=("Works with UFW and iptables-based setups (recommended)" "For servers that use nftables directly" "Decisions only. You must connect a bouncer yourself" "Return")
  choose "What do you want to do?" items descs 0
  local b
  case $MENU_SEL in 0) b=iptables ;; 1) b=nftables ;; 2) b=none ;; *) return 0 ;; esac
  confirm "Continue?" 1 || return 0
  csx_install "$b"
}
csx_install() {   # iptables|nftables|none
  local b=$1 other
  steps_begin 4
  if ! csx_installed; then run "Adding the CrowdSec repository" h2_cs_repo || { finish 1; return 1; }
  else run "Repository" true; fi
  run "Installing the CrowdSec engine" pm_install crowdsec || { finish 1; return 1; }
  if [[ $b == none ]]; then run "Bouncer" true
  else
    [[ $b == iptables ]] && other=nftables || other=iptables
    pm_has "crowdsec-firewall-bouncer-$other" && run "Removing the $other bouncer (they conflict)" bash -c "apt-get -y purge crowdsec-firewall-bouncer-$other"
    run "Installing the $b bouncer" pm_install "crowdsec-firewall-bouncer-$b" || { finish 1; return 1; }
  fi
  run "Starting the services" bash -c "systemctl enable --now crowdsec; [ '$b' = none ] || systemctl enable --now crowdsec-firewall-bouncer"
  finish $?
}

# ---------- bans ----------
csx_ban_ip() {   # ip|cidr duration reason -> 0 ok, 2 invalid
  local ip=$1 dur=$2 why=$3
  valid_ip "$ip" || return 2; csx_dur_ok "$dur" || return 2
  if [[ $ip == */* ]]; then cscli decisions add --range "$ip" --duration "$dur" --reason "$why" >>"$LOG" 2>&1
  else cscli decisions add --ip "$ip" --duration "$dur" --reason "$why" >>"$LOG" 2>&1; fi
}
csx_unban_ip() {
  valid_ip "$1" || return 2
  if [[ $1 == */* ]]; then cscli decisions delete --range "$1" >>"$LOG" 2>&1; else cscli decisions delete --ip "$1" >>"$LOG" 2>&1; fi
}
csx_ban_menu() {
  section "CrowdSec bans"
  csx_need || return 1; csx_up || { err "CrowdSec is not running."; return 1; }
  local -a items=("Show current bans" "Ban an address" "Unban an address" "Unban everyone" "Back") descs=("cscli decisions list" "IP or range, for a time you choose" "Remove the decisions for one address" "Clear every decision" "Return")
  choose "What do you want to do?" items descs 0
  local ip dur why cip
  case $MENU_SEL in
    0) cscli decisions list 2>&1 | head -n 60 | sed 's/^/    /' ;;
    1) ask_line "Address or range to ban"; ip=${REPLY_LINE// /}; valid_ip "$ip" || { err "Not a valid IP address or range."; return 1; }
       cip=$(detect_client_ip)
       if [[ -n $cip && $ip == "$cip" ]]; then err "That is the address you are connected from: banning it would cut you off."; return 1; fi
       ask_line "Ban time [4h] (examples: 30m, 4h, 168h, 7d)"; dur=${REPLY_LINE// /}; [[ -n $dur ]] || dur=4h
       csx_dur_ok "$dur" || { err "Not a valid time. Use a number and s, m, h or d."; return 1; }
       ask_line "Reason [manual ban from server-setup]"; why=$REPLY_LINE; [[ -n $why ]] || why="manual ban from server-setup"
       csx_reason_ok "$why" || { err "Reason: letters, digits and . _ : , @ / - only (max 80)."; return 1; }
       if csx_ban_ip "$ip" "$dur" "$why"; then ok "$ip is banned for $dur."; else err "Could not ban $ip (see $LOG)."; return 1; fi ;;
    2) ask_line "Address or range to unban"; ip=${REPLY_LINE// /}
       csx_unban_ip "$ip"; case $? in 0) ok "Decisions for $ip removed." ;; 2) err "Not a valid IP address or range." ;; *) err "Could not unban (see $LOG)."; return 1 ;; esac ;;
    3) confirm "Remove EVERY CrowdSec decision?" 0 || return 0; cscli decisions delete --all >>"$LOG" 2>&1 && ok "All decisions removed." || { err "Could not remove them."; return 1; } ;;
  esac
}

# ---------- whitelist (parser whitelist file) ----------
csx_wl_list() { csx_cfg whitelist; }
csx_badge_white() { local n; n=$(csx_wl_list | wc -w); (( n > 0 )) && printf '%s● %s address(es)' "$GRN" "$n" || printf '%s○ none' "$GRY"; }
csx_wl_render() {   # list on stdin args -> YAML on stdout
  local ips="" cidrs="" x
  for x in "$@"; do if [[ $x == */* ]]; then cidrs+="\"$x\", "; else ips+="\"$x\", "; fi; done
  printf 'name: server-setup/whitelists\ndescription: "Addresses managed by server-setup"\nwhitelist:\n  reason: "server-setup whitelist"\n'
  [[ -n $ips ]] && printf '  ip: [%s]\n' "${ips%, }"
  [[ -n $cidrs ]] && printf '  cidr: [%s]\n' "${cidrs%, }"
  return 0
}
csx_wl_apply() {   # new list as args (may be empty)
  local f bak="" had=0; f=$(csx_wl_file)
  if [[ -f $f ]]; then had=1; bak=$(mktemp) && cp -p "$f" "$bak"; fi
  if (( $# == 0 )); then rm -f "$f"; else mkdir -p "$(dirname "$f")"; csx_wl_render "$@" > "$f"; chmod 644 "$f"; fi
  if csx_commit; then ss_dirs; if (( $# )); then cfg_set "$CSX_CONF" whitelist "$*"; else cfg_del "$CSX_CONF" whitelist; fi; [[ -n $bak ]] && rm -f "$bak"; return 0; fi
  if (( had )); then cp -p "$bak" "$f"; else rm -f "$f"; fi
  [[ -n $bak ]] && rm -f "$bak"; csx_reload >/dev/null 2>&1; return 1
}
csx_wl_add() {   # rc 0 added, 2 invalid, 3 exists
  valid_ip "$1" || return 2
  local cur; cur=$(csx_wl_list); in_list "$1" $cur && return 3
  csx_wl_apply $cur "$1"
}
csx_wl_remove() {   # rc 0 removed, 3 missing
  local cur out="" x; cur=$(csx_wl_list); in_list "$1" $cur || return 3
  for x in $cur; do [[ $x == "$1" ]] || out+="$x "; done
  csx_wl_apply $out
}
csx_white_menu() {
  section "CrowdSec whitelist"
  csx_need || return 1
  info "These addresses are never banned by CrowdSec. Add your own IP and your office or home range."
  local list; list=$(csx_wl_list); [[ -n $list ]] && printf '    %s\n' $list || info "The list is empty."
  local cip; cip=$(detect_client_ip)
  local -a items=("Add an address" "Remove an address" "Add my current IP${cip:+ ($cip)}" "Back") descs=("IP or range such as 203.0.113.0/24" "Type the address to remove" "The address you are connected from" "Return")
  choose "What do you want to do?" items descs 0
  case $MENU_SEL in
    0) ask_line "Address or range"; csx_wl_add "${REPLY_LINE// /}"; case $? in 0) ok "Added." ;; 2) err "Not a valid IP or range." ;; 3) info "Already listed." ;; *) return 1 ;; esac ;;
    1) ask_line "Address to remove"; csx_wl_remove "${REPLY_LINE// /}"; case $? in 0) ok "Removed." ;; 3) err "That address is not in the list." ;; *) return 1 ;; esac ;;
    2) [[ -n $cip ]] || { err "Could not detect your address."; return 1; }; csx_wl_add "$cip"; case $? in 0) ok "Added $cip." ;; 3) info "Already listed." ;; *) return 1 ;; esac ;;
  esac
}

# ---------- collections ----------
csx_coll_install() {   # name
  csx_coll_ok "$1" || return 2
  cscli collections install "$1" >>"$LOG" 2>&1 || return 1
  csx_reload
}
csx_coll_remove() {
  csx_coll_ok "$1" || return 2
  cscli collections remove "$1" >>"$LOG" 2>&1 || return 1
  csx_reload
}
csx_coll_menu() {
  section "CrowdSec collections"
  csx_need || return 1
  info "A collection is a pack of parsers and scenarios for one service."
  cscli collections list 2>&1 | head -n 20 | sed 's/^/    /'
  local -a items=("Install a collection" "Remove a collection" "Install by name" "Update all rules" "Back") descs=("Pick from the common ones" "Type the name" "Any name from hub.crowdsec.net" "cscli hub update + upgrade" "Return")
  choose "What do you want to do?" items descs 0
  local name i
  case $MENU_SEL in
    0) local -a cl=("${CSX_COLLECTIONS[@]}" "Back") cd=("${CSX_COLL_DESC[@]}" "Return")
       choose "Which collection?" cl cd 0
       (( MENU_SEL < ${#CSX_COLLECTIONS[@]} )) || return 0
       name=${CSX_COLLECTIONS[$MENU_SEL]}
       csx_coll_install "$name" && ok "Installed $name." || { err "Could not install $name (see $LOG)."; return 1; } ;;
    1) ask_line "Collection to remove (for example crowdsecurity/nginx)"; name=${REPLY_LINE// /}
       csx_coll_remove "$name"; case $? in 0) ok "Removed $name." ;; 2) err "Not a valid collection name." ;; *) err "Could not remove $name (see $LOG)."; return 1 ;; esac ;;
    2) ask_line "Collection name (author/name)"; name=${REPLY_LINE// /}
       csx_coll_install "$name"; case $? in 0) ok "Installed $name." ;; 2) err "Not a valid collection name. Format: author/name" ;; *) err "Could not install $name (see $LOG)."; return 1 ;; esac ;;
    3) csx_hub_update ;;
  esac
}
csx_hub_update() {
  steps_begin 2
  run "Updating the hub index" cscli hub update || { finish 1; return 1; }
  run "Upgrading installed rules" bash -c "cscli hub upgrade && systemctl reload crowdsec || systemctl restart crowdsec"
  finish $?
}

# ---------- log sources (acquisition) ----------
csx_acq_files() { ls "$(csx_acq_dir)"/server-setup-*.yaml 2>/dev/null; }
csx_badge_acq() { local n; n=$(csx_acq_files | wc -l); (( n > 0 )) && printf '%s● %s added by you' "$GRN" "$n" || printf '%s○ defaults' "$GRY"; }
csx_acq_name() { printf '%s/server-setup-%s-%s.yaml' "$(csx_acq_dir)" "$1" "$(printf '%s' "$2" | cksum | cut -d' ' -f1)"; }
csx_acq_add() {   # type path -> 0 ok, 2 invalid, 1 rejected
  csx_type_ok "$1" || return 2; csx_path_ok "$2" || return 2
  local f; f=$(csx_acq_name "$1" "$2"); mkdir -p "$(csx_acq_dir)"
  printf 'filenames:\n  - %s\nlabels:\n  type: %s\n' "$2" "$1" > "$f"; chmod 644 "$f"
  csx_commit && return 0
  rm -f "$f"; csx_reload >/dev/null 2>&1; return 1
}
csx_acq_add_journal() {   # systemd unit -> journald source
  [[ $1 =~ ^[A-Za-z0-9_.@-]+\.service$ ]] || return 2
  local f; f=$(csx_acq_name journald-"${1%.service}" "$1"); mkdir -p "$(csx_acq_dir)"
  printf 'source: journalctl\njournalctl_filter:\n  - "_SYSTEMD_UNIT=%s"\nlabels:\n  type: syslog\n' "$1" > "$f"; chmod 644 "$f"
  csx_commit && return 0
  rm -f "$f"; csx_reload >/dev/null 2>&1; return 1
}
csx_acq_remove() {   # file
  local bak; bak=$(mktemp) && cp -p "$1" "$bak" || return 1
  rm -f "$1"
  if csx_commit; then rm -f "$bak"; return 0; fi
  cp -p "$bak" "$1"; rm -f "$bak"; csx_reload >/dev/null 2>&1; return 1
}
csx_acq_menu() {
  section "CrowdSec log sources"
  csx_need || return 1
  info "CrowdSec only sees the logs it is told to read. The package detects common ones on install; add more here."
  local f; for f in $(csx_acq_files); do printf '    %s\n' "$(basename "$f")"; done
  local -a items=("Add nginx logs" "Add SSH from the journal" "Add a log file" "Remove one I added" "Show every source" "Back") descs=("/var/log/nginx/*.log as type nginx" "journald, unit ssh.service" "Your own path and type" "Pick one of mine to delete" "All files in acquis.d plus acquis.yaml" "Return")
  choose "What do you want to do?" items descs 0
  local t p; local -a mine
  case $MENU_SEL in
    0) csx_acq_add nginx '/var/log/nginx/*.log' && ok "Nginx logs added." || { err "Could not add it (see $LOG)."; return 1; } ;;
    1) csx_acq_add_journal ssh.service && ok "SSH journal added." || { err "Could not add it (see $LOG)."; return 1; } ;;
    2) ask_line "Path (absolute, wildcards allowed, e.g. /var/log/myapp/*.log)"; p=${REPLY_LINE// /}
       ask_line "Log type label (e.g. nginx, syslog, apache2, mysql)"; t=${REPLY_LINE// /}
       csx_acq_add "$t" "$p"; case $? in 0) ok "Added." ;; 2) err "Invalid path or type." ;; *) err "CrowdSec rejected it; rolled back."; return 1 ;; esac ;;
    3) mapfile -t mine < <(csx_acq_files); (( ${#mine[@]} )) || { info "You have not added any."; return 0; }
       local -a names=() nd=(); for f in "${mine[@]}"; do names+=("$(basename "$f")"); nd+=("Delete this source"); done; names+=("Back"); nd+=("Return")
       choose "Which one?" names nd 0
       (( MENU_SEL < ${#mine[@]} )) || return 0
       csx_acq_remove "${mine[$MENU_SEL]}" && ok "Removed." || { err "Could not remove it."; return 1; } ;;
    4) [[ -f $CS_DIR/acquis.yaml ]] && { printf '  %s\n' "$CS_DIR/acquis.yaml"; sed 's/^/    /' "$CS_DIR/acquis.yaml"; }
       for f in "$(csx_acq_dir)"/*.yaml; do [[ -f $f ]] && { printf '  %s\n' "$f"; sed 's/^/    /' "$f"; }; done ;;
  esac
}

# ---------- default ban time (profiles.yaml) ----------
csx_duration_now() { sed -n 's/^[[:space:]]*duration:[[:space:]]*\([^[:space:]#]*\).*/\1/p' "$(csx_profiles)" 2>/dev/null | head -n 1; }
csx_badge_duration() { local d; d=$(csx_duration_now); [[ -n $d ]] && printf '%s● %s' "$GRN" "$d" || printf '%s○ unknown' "$GRY"; }
csx_duration_set() {   # new duration -> 0 ok, 2 invalid, 3 no duration line, 1 rejected
  csx_dur_ok "$1" || return 2
  local f; f=$(csx_profiles); [[ -f $f ]] && grep -qE '^[[:space:]]*duration:' "$f" || return 3
  local bak; bak=$(mktemp) && cp -p "$f" "$bak" || return 1
  cp -p "$f" "$f.server-setup.bak" 2>/dev/null
  sed -i "0,/^\([[:space:]]*\)duration:.*/s//\1duration: $1/" "$f"
  if csx_commit; then rm -f "$bak"; return 0; fi
  cp -p "$bak" "$f"; rm -f "$bak"; csx_reload >/dev/null 2>&1; return 1
}
csx_duration_menu() {
  section "CrowdSec default ban time"
  csx_need || return 1
  info "Current: $(csx_duration_now || true)   (first duration in $(csx_profiles); a backup is kept next to it)"
  local -a items=("1 hour" "4 hours (CrowdSec default)" "24 hours" "7 days" "Type my own" "Back") descs=("1h" "4h" "24h" "7d" "A number and s, m, h or d" "Return")
  choose "Default ban time?" items descs 1
  local v
  case $MENU_SEL in 0) v=1h ;; 1) v=4h ;; 2) v=24h ;; 3) v=7d ;; 4) ask_line "Ban time"; v=${REPLY_LINE// /} ;; *) return 0 ;; esac
  csx_duration_set "$v"; case $? in 0) ok "Default ban time is now $v." ;; 2) err "Not a valid time. Use a number and s, m, h or d." ;; 3) err "No duration line found in $(csx_profiles); edit it by hand." ;; *) err "CrowdSec rejected it; rolled back."; return 1 ;; esac
}

# ---------- alerts & metrics ----------
csx_alerts_menu() {
  section "CrowdSec alerts & metrics"
  csx_need || return 1; csx_up || { err "CrowdSec is not running."; return 1; }
  local -a items=("Recent alerts" "Metrics" "Bouncers" "Back") descs=("The last 20 alerts" "What was read, parsed and matched" "Who is connected to the engine" "Return")
  choose "What do you want to see?" items descs 0
  case $MENU_SEL in
    0) cscli alerts list -l 20 2>&1 | sed 's/^/    /' ;;
    1) cscli metrics 2>&1 | head -n 80 | sed 's/^/    /' ;;
    2) cscli bouncers list 2>&1 | sed 's/^/    /' ;;
  esac
}

# ---------- console & hub ----------
csx_console_menu() {
  section "CrowdSec console & hub"
  csx_need || return 1
  local -a items=("Console status" "How to link to the console" "Update the rule hub" "Back") descs=("Are you enrolled?" "Steps; the key is typed by you, not stored here" "cscli hub update + upgrade" "Return")
  choose "What do you want to do?" items descs 0
  case $MENU_SEL in
    0) cscli console status 2>&1 | sed 's/^/    /' ;;
    1) info "1. Sign in at https://app.crowdsec.net and copy the enrollment key of your instance."
       info "2. Run it yourself:  cscli console enroll <KEY>   (the key goes on the command line, so it is not typed through this tool)"
       info "3. Accept the new instance in the web console, then run:  systemctl restart crowdsec" ;;
    2) csx_hub_update ;;
  esac
}

# ---------- service ----------
csx_service_menu() {
  section "CrowdSec restart / remove"
  local -a items=("Restart CrowdSec and the bouncer" "Uninstall CrowdSec" "Back") descs=("Restart both services" "Stops and removes the engine and bouncers" "Return")
  choose "What do you want to do?" items descs 0
  case $MENU_SEL in
    0) csx_need || return 1; steps_begin 1; run "Restarting CrowdSec" bash -c "systemctl restart crowdsec; systemctl restart crowdsec-firewall-bouncer 2>/dev/null; true"; finish $? ;;
    1) csx_need || return 1
       confirm "Uninstall CrowdSec and its firewall bouncer?" 0 || return 0
       steps_begin 1
       run "Removing CrowdSec" bash -c "systemctl disable --now crowdsec-firewall-bouncer crowdsec 2>/dev/null; apt-get -y purge crowdsec crowdsec-firewall-bouncer-iptables crowdsec-firewall-bouncer-nftables; rm -f /etc/apt/sources.list.d/crowdsec_crowdsec.list"
       finish $? ;;
  esac
}
#<<END:csx>>

#<<MODULE:sshfw>>
# ============================================================
#  SSHFW · SSH (port + every setting by hand) and UFW (rules by hand)
#
#  SSH
#   - "Change SSH port" is a stand-alone safe switch-over (new port opened, old one kept until you
#     confirm a login on the new one, automatic rollback otherwise). Same engine as "Harden SSH".
#   - Manual settings live in /etc/server-setup/ssh.conf and are written to ONE drop-in file
#     sshd_config.d/00-manual-server-setup.conf. It sorts BEFORE 00-server-setup.conf, and sshd keeps the
#     first value it sees, so a manual value beats the preset. "Reset" removes that file.
#   - Risky options (password/key/root login, who may log in, crypto) use backup + `sshd -t` + a rollback
#     timer + "log in from a second terminal". The others use backup + `sshd -t` + automatic restore.
#  UFW
#   - add / delete rules (action, port or range, protocol, source, comment), default policies, logging,
#     ping on/off, enable with an SSH-rule check, reset.
# ============================================================
SSHX_CONF="${SSHX_CONF:-$SS_ETC/ssh.conf}"
UFW_DIR="${UFW_DIR:-/etc/ufw}"
SSHX_FILE_NAME="00-manual-server-setup.conf"
sshx_file() { printf '%s/sshd_config.d/%s' "$SSHD_DIR" "$SSHX_FILE_NAME"; }
sshx_get() { cfg_get "$SSHX_CONF" "${1,,}" ""; }   # cfg keys are lower-case
SSHX_OPTS=(
  "PasswordAuthentication|yn|Allow password login (no = SSH keys only)"
  "PermitRootLogin|enum:yes,no,prohibit-password,forced-commands-only|Root login: no, keys only, or yes"
  "PubkeyAuthentication|yn|Allow SSH key login"
  "MaxAuthTries|int:1:20|Wrong passwords/keys allowed per connection"
  "LoginGraceTime|int:5:600|Seconds a client has to log in"
  "MaxStartups|maxstartups|Unauthenticated connections: start:rate:full, e.g. 10:30:60"
  "MaxSessions|int:1:200|Sessions per connection"
  "ClientAliveInterval|int:0:3600|Ping idle clients every N seconds (0 = off)"
  "ClientAliveCountMax|int:0:20|Missed pings before a client is dropped"
  "X11Forwarding|yn|Graphical forwarding"
  "AllowAgentForwarding|yn|SSH agent forwarding"
  "AllowTcpForwarding|enum:yes,no,local,remote|Port forwarding. no breaks SSH tunnels"
  "UseDNS|yn|Reverse-DNS the client (no = faster logins)"
  "LogLevel|enum:QUIET,FATAL,ERROR,INFO,VERBOSE,DEBUG|How much sshd logs (VERBOSE helps Fail2ban/CrowdSec)"
  "Compression|yn|Compress traffic (usually no)"
  "AllowUsers|users|Only these users may log in (space separated)"
  "DenyUsers|users|These users may never log in"
  "AllowGroups|users|Only members of these groups may log in"
  "Banner|path|Text file shown before login, e.g. /etc/issue.net"
)
SSHX_RISKY=(PasswordAuthentication PermitRootLogin PubkeyAuthentication AllowUsers DenyUsers AllowGroups)
SSHX_CRYPTO_LINES=("Ciphers chacha20-poly1305@openssh.com,aes256-gcm@openssh.com,aes128-gcm@openssh.com" "MACs hmac-sha2-512-etm@openssh.com,hmac-sha2-256-etm@openssh.com" "KexAlgorithms curve25519-sha256,curve25519-sha256@libssh.org")
SSH_SKIP_LINES=${SSH_SKIP_LINES:-0}

register_module_sshfw() {
  register_task "Security" sshx "SSH port & settings" "Change the SSH port with a safe switch-over;Every sshd option by hand with auto-rollback;Who may log in, root login, crypto, banner" sshx_menu sshx_badge 0
  register_task "Security" fwx "Firewall rules (manual)" "Add or delete UFW rules: port, range, protocol, source;Default policies, logging, ping on/off;Enable with an SSH-rule check, reset" fwx_menu fwx_badge 0
}

# ---------- SSH: helpers ----------
sshx_kind() { local o k r; for o in "${SSHX_OPTS[@]}"; do IFS='|' read -r k r _ <<<"$o"; [[ $k == "$1" ]] && { printf '%s' "$r"; return 0; }; done; return 1; }
sshx_is_risky() { in_list "$1" "${SSHX_RISKY[@]}"; }
sshx_value_ok() {   # key value
  local kind lo hi t; kind=$(sshx_kind "$1") || return 1
  case $kind in
    yn) [[ $2 =~ ^(yes|no)$ ]] ;;
    enum:*) in_list "$2" ${kind#enum:} 2>/dev/null || in_list "$2" $(tr ',' ' ' <<<"${kind#enum:}") ;;
    int:*) IFS=: read -r _ lo hi <<<"$kind"; [[ $2 =~ ^[0-9]+$ ]] && (( 10#$2 >= lo && 10#$2 <= hi )) ;;
    maxstartups) [[ $2 =~ ^[0-9]{1,3}(:[0-9]{1,3}:[0-9]{1,3})?$ ]] ;;
    users) [[ -n $2 ]] || return 1; for t in $2; do [[ $t =~ ^[a-z_][a-z0-9_.-]*\$?$ ]] || return 1; done ;;
    path) [[ $2 =~ ^/[A-Za-z0-9_./-]+$ && $2 != *..* && -f $2 ]] ;;
    *) return 1 ;;
  esac
}
sshx_lines() {   # rendered "Key value" lines (all manual values + crypto preset)
  local o k v
  for o in "${SSHX_OPTS[@]}"; do k=${o%%|*}; v=$(sshx_get "$k"); [[ -n $v ]] && printf '%s %s\n' "$k" "$v"; done
  [[ $(cfg_get "$SSHX_CONF" crypto_modern "") == on ]] && printf '%s\n' "${SSHX_CRYPTO_LINES[@]}"
  return 0
}
sshx_has_values() { [[ -n $(sshx_lines) ]]; }
sshx_badge() {
  local n; n=$(sshx_lines | wc -l); local p; p=$(detect_ssh_ports | xargs | tr ' ' ',')
  if (( n > 0 )); then printf '%s● port %s · %s manual' "$GRN" "${p:-?}" "$n"; else printf '%s● port %s' "$GRN" "${p:-?}"; fi
}
sshx_ready() {
  command -v sshd >/dev/null 2>&1 && [[ -f $SSHD_DIR/sshd_config ]] && return 0
  err "OpenSSH server (sshd) is not installed on this machine."; return 1
}

# ---------- SSH: writing + applying ----------
sshx_write_file() {
  local f lines; f=$(sshx_file); lines=$(sshx_lines)
  if [[ -z $lines ]]; then rm -f "$f"; return 0; fi
  mkdir -p "$SSHD_DIR/sshd_config.d" || return 1
  { echo "# Managed by server-setup.sh (SSH port & settings, manual values) on $(date '+%F %T')"
    echo "# Named 00-manual-...: sorts before 00-server-setup.conf, and sshd keeps the FIRST value it finds."
    printf '%s\n' "$lines"; } > "$f" || return 1
  chmod 644 "$f"; ssh_ensure_include
}
sshx_backup() {
  ssh_backup || return 1
  # the rollback must also remove our file when it did not exist before (tar only restores what existed)
  sed -i "/^rm -f /a rm -f '$(sshx_file)'" "$SSH_BACKUP_DIR/rollback.sh"
}
sshx_apply() {   # risky(0|1) -> rc ; config must already hold the new values
  local risky=${1:-0} l
  SSH_NEWPORT=""; SSH_OLD_PORTS=(); SSH_UFW=0; SSH_CLOSE_OLD=0
  SSH_BACKUP_DIR="/root/ssh-backup-$(date +%Y%m%d-%H%M%S)"
  SSH_LINES=()
  while IFS= read -r l; do
    case ${l%% *} in AllowUsers|DenyUsers|AllowGroups|Ciphers|MACs|KexAlgorithms|Banner) ;; *) SSH_LINES+=("$l") ;; esac
  done < <(sshx_lines)
  steps_begin $(( 5 + risky ))
  run "Backing up the SSH configuration"       sshx_backup     || { finish 1; return 1; }
  run "Writing the manual settings"            sshx_write_file || { ssh_rollback; finish 1; return 1; }
  run "Checking the configuration (sshd -t)"   ssh_validate    || { ssh_rollback; finish 1; err "sshd rejected the settings, nothing was changed."; return 1; }
  if (( risky )); then
    run "Arming the ${SSH_ROLLBACK_SECS}s safety rollback" ssh_arm_timer || { ssh_rollback; finish 1; return 1; }
  fi
  run "Reloading SSH (your session stays connected)" ssh_reload || { ssh_rollback; finish 1; err "Reload failed, previous settings restored."; return 1; }
  SSH_SKIP_LINES=0
  run "Verifying the live settings"            ssh_verify      || { ssh_rollback; finish 1; err "Verification failed, previous settings restored."; return 1; }
  SSH_ARMED_AT=$SECONDS
  finish 0
  if (( risky )); then ssh_confirm_or_rollback || return 1; else safety_disarm "$SSH_UNIT" "$SSH_PIDFILE"; fi
  return 0
}
sshx_set() {   # key value ("" = remove) -> rc
  local key=$1 val=$2 old risky=0; old=$(sshx_get "$key")
  sshx_is_risky "$key" && risky=1
  ss_dirs
  if [[ -n $val ]]; then cfg_set "$SSHX_CONF" "${key,,}" "$val"; else cfg_del "$SSHX_CONF" "${key,,}"; fi
  if sshx_apply "$risky"; then ok "Saved: $key ${val:-(removed)}"; return 0; fi
  if [[ -n $old ]]; then cfg_set "$SSHX_CONF" "${key,,}" "$old"; else cfg_del "$SSHX_CONF" "${key,,}"; fi
  return 1
}
sshx_crypto_set() {   # on|off
  local old; old=$(cfg_get "$SSHX_CONF" crypto_modern ""); ss_dirs
  if [[ $1 == on ]]; then cfg_set "$SSHX_CONF" crypto_modern on; else cfg_del "$SSHX_CONF" crypto_modern; fi
  if sshx_apply 1; then ok "Modern crypto: $1"; return 0; fi
  if [[ -n $old ]]; then cfg_set "$SSHX_CONF" crypto_modern "$old"; else cfg_del "$SSHX_CONF" crypto_modern; fi
  return 1
}

# ---------- SSH: lock-out guards ----------
sshx_guard() {   # key value -> 0 ok to go on
  local owners others u me=${SUDO_USER:-${USER:-root}}
  owners=$(ssh_key_owners | tr '\n' ' ')
  case $1=$2 in
    PasswordAuthentication=no)
      [[ -n $owners ]] || { err "No SSH key is installed for any user. Turning passwords off would lock you out."; return 1; }
      warn "Passwords stop working. You need the matching PRIVATE key (keys found for: $owners)."
      confirm "Do you have that key and can you log in with it?" 0 ;;
    PubkeyAuthentication=no)
      [[ $(sshx_get PasswordAuthentication) == no ]] && { err "Password login is off. Turning keys off too would lock everyone out."; return 1; }
      confirm "Really turn key login off?" 0 ;;
    PermitRootLogin=no)
      others=""; for u in $owners; do [[ $u == root ]] || others+="$u "; done
      [[ -n $others ]] || { err "No other user has an SSH key. root would be your only way in."; return 1; }
      return 0 ;;
    AllowUsers=*)
      in_list "$me" $2 || { warn "Your login user ($me) is not in the list."; confirm "Apply anyway? You could be locked out." 0 || return 1; } ;;
    AllowGroups=*|DenyUsers=*)
      if [[ $1 == DenyUsers ]] && in_list "$me" $2; then err "$me is in the deny list: that would lock you out."; return 1; fi
      confirm "This changes who can log in. Continue?" 0 ;;
    *) return 0 ;;
  esac
}

# ---------- SSH: menus ----------
sshx_menu() {
  sub_menu "Security › SSH port & settings" \
    "Change the SSH port|New port opened, old one kept until you confirm a login|sshx_port_change|sshx_badge_port" \
    "Settings by hand|Every sshd option with validation and automatic rollback|sshx_values_menu|sshx_badge_values" \
    "Modern crypto only|Strong ciphers, MACs and key exchange (old clients may fail)|sshx_crypto_menu|sshx_badge_crypto" \
    "Show current settings|The effective values sshd uses right now|sshx_show" \
    "Reset my manual settings|Delete the manual drop-in file|sshx_reset"
}
sshx_badge_port()   { local p; p=$(detect_ssh_ports | xargs | tr ' ' ','); printf '%s● %s' "$GRN" "${p:-?}"; }
sshx_badge_values() { local n; n=$(sshx_lines | grep -vcE '^(Ciphers|MACs|KexAlgorithms) '); (( n > 0 )) && printf '%s● %s set' "$GRN" "$n" || printf '%s○ defaults' "$GRY"; }
sshx_badge_crypto() { [[ $(cfg_get "$SSHX_CONF" crypto_modern "") == on ]] && printf '%s● on' "$GRN" || printf '%s○ off' "$GRY"; }

sshx_values_menu() {
  section "SSH settings by hand"
  sshx_ready || return 1
  info "Pick an option to change it. Values shown are YOUR manual values; ○ means the preset or sshd default applies."
  local -a items=() descs=(); local o k r d v
  for o in "${SSHX_OPTS[@]}"; do
    IFS='|' read -r k r d <<<"$o"; v=$(sshx_get "$k")
    items+=("$k  $( [[ -n $v ]] && printf '[%s]' "$v" || printf '○' )"); descs+=("$d")
  done
  items+=("Back"); descs+=("Return")
  choose "Which option?" items descs 0
  (( MENU_SEL < ${#SSHX_OPTS[@]} )) || return 0
  sshx_edit "${SSHX_OPTS[$MENU_SEL]%%|*}"
}
sshx_edit() {   # key
  local key=$1 kind cur v; kind=$(sshx_kind "$key") || return 1; cur=$(sshx_get "$key")
  info "$key — current manual value: ${cur:-none}   ·   effective now: $(sshd -T -f "$SSHD_DIR/sshd_config" 2>/dev/null | awk -v k="${key,,}" '$1==k {sub(/^[^ ]+ /,""); print; exit}')"
  case $kind in
    yn|enum:*)
      local -a vals=(); if [[ $kind == yn ]]; then vals=(yes no); else IFS=, read -ra vals <<<"${kind#enum:}"; fi
      local -a items=("${vals[@]}" "Remove my value" "Back") descs=(); local x
      for x in "${vals[@]}"; do descs+=("$key $x"); done; descs+=("Use the preset / sshd default" "Return")
      choose "$key ?" items descs 0
      if (( MENU_SEL == ${#vals[@]} )); then v=""; elif (( MENU_SEL > ${#vals[@]} )); then return 0; else v=${vals[$MENU_SEL]}; fi ;;
    *) ask_line "$key (empty = keep, - = remove my value)"; v=${REPLY_LINE//,/ }; v=$(xargs <<<"$v")
       [[ -n $v ]] || { info "Kept."; return 0; }
       [[ $v == - ]] && v="" ;;
  esac
  if [[ -n $v ]]; then
    sshx_value_ok "$key" "$v" || { err "That value is not valid for $key."; return 1; }
    [[ $v == "$cur" ]] && { info "Already set."; return 0; }
    sshx_guard "$key" "$v" || { info "Cancelled."; return 1; }
  else
    [[ -n $cur ]] || { info "Nothing to remove."; return 0; }
  fi
  sshx_set "$key" "$v"
}
sshx_crypto_menu() {
  section "Modern crypto only"
  sshx_ready || return 1
  info "Allows only chacha20/AES-GCM ciphers, SHA-2 ETM MACs and curve25519 key exchange."
  warn "Very old SSH clients (before about 2016) and some old network gear will no longer connect."
  local -a items=("Turn on" "Turn off" "Back") descs=("Applies with backup and auto-rollback" "Back to sshd defaults" "Return")
  choose "What do you want to do?" items descs 0
  case $MENU_SEL in
    0) confirm "Turn modern crypto on? Test from a second terminal afterwards." 0 && sshx_crypto_set on ;;
    1) sshx_crypto_set off ;;
  esac
}
sshx_show() {
  section "SSH settings"
  sshx_ready || return 1
  local f; for f in "$(ssh_conf_path)" "$(sshx_file)"; do
    [[ -f $f ]] && { printf '  %s%s%s\n' "$BOLD" "$f" "$RST"; sed 's/^/    /' "$f"; echo; }
  done
  printf '  %sEffective (sshd -T)%s\n' "$BOLD" "$RST"
  sshd -T -f "$SSHD_DIR/sshd_config" 2>/dev/null | grep -E '^(port|passwordauthentication|permitrootlogin|pubkeyauthentication|maxauthtries|logingracetime|maxstartups|allowusers|denyusers|allowgroups|x11forwarding|allowtcpforwarding|clientaliveinterval|clientalivecountmax|usedns|loglevel) ' | sed 's/^/    /'
}
sshx_reset() {
  section "Reset manual SSH settings"
  sshx_has_values || [[ -f $(sshx_file) ]] || { info "There are no manual SSH settings."; return 0; }
  confirm "Delete all manual SSH settings? The preset from 'Harden SSH' stays." 0 || { info "Cancelled."; return 0; }
  ss_dirs; : > "$SSHX_CONF"
  sshx_apply 0 && ok "Manual SSH settings removed."
}

# ---------- SSH: stand-alone port change ----------
sshx_port_ok() { [[ $1 =~ ^[0-9]{1,5}$ ]] && (( 10#$1 >= 1 && 10#$1 <= 65535 )); }
sshx_port_change() {
  section "Change the SSH port"
  sshx_ready || return 1
  SSH_NEWPORT=""; SSH_OLD_PORTS=(); SSH_CLOSE_OLD=0; SSH_UFW=0; SSH_LINES=()
  SSH_BACKUP_DIR="/root/ssh-backup-$(date +%Y%m%d-%H%M%S)"
  local conf l p; conf=$(ssh_conf_path)
  # keep the hardening lines of the preset file: the port switch rewrites that file
  [[ -f $conf ]] && while IFS= read -r l; do SSH_LINES+=("$l"); done < <(grep -vE '^[[:space:]]*(#|Port[[:space:]]|$)' "$conf")
  read -ra SSH_OLD_PORTS <<< "$(detect_ssh_ports)"; (( ${#SSH_OLD_PORTS[@]} )) || SSH_OLD_PORTS=(22)
  info "SSH listens on: ${SSH_OLD_PORTS[*]}"
  info "Flow: the new port is opened next to the old one, you test a login from a second terminal, then (if you want) the old port is closed."
  while :; do
    ask_line "New SSH port (1-65535, 1024+ recommended, empty = cancel)"; p=${REPLY_LINE// /}
    [[ -n $p ]] || { info "Cancelled."; return 0; }
    sshx_port_ok "$p" || { err "Enter a number between 1 and 65535."; continue; }
    p=$(( 10#$p ))
    in_list "$p" "${SSH_OLD_PORTS[@]}" && { err "$p is already an SSH port."; continue; }
    port_in_use "$p" && { err "Port $p is used by another service."; continue; }
    (( p < 1024 )) && ! confirm "Port $p is a well-known port that another service may want later. Use it anyway?" 0 && continue
    SSH_NEWPORT=$p; break
  done
  ufw_is_active && SSH_UFW=1
  confirm "After the new port works, close the old port(s) ${SSH_OLD_PORTS[*]}?" 0 && SSH_CLOSE_OLD=1
  if (( SSH_UFW )); then info "UFW is active: the new port gets a rate-limited rule automatically."
  else warn "If your provider has a cloud firewall, open port $SSH_NEWPORT there too."; fi
  confirm "Switch SSH to port $SSH_NEWPORT? (backup + automatic rollback are set up)" 0 || { info "Cancelled."; return 0; }
  SSH_SKIP_LINES=1
  echo; steps_begin "$(ssh_count)"
  ssh_exec; local rc=$?
  SSH_SKIP_LINES=0
  finish $rc
  (( rc == 0 )) && ssh_confirm_or_rollback
}

# ============================================================
#  UFW rules by hand
# ============================================================
fwx_ufw_ok() {
  need_debian_family "The UFW rules menu" || return 1
  command -v ufw >/dev/null 2>&1 && return 0
  warn "UFW is not installed. Use Firewall (UFW) › Secure setup first."; return 1
}
fwx_port_ok() {   # 80 | 8000:8100
  local a b; [[ $1 =~ ^[0-9]{1,5}(:[0-9]{1,5})?$ ]] || return 1
  a=${1%%:*}; b=${1##*:}
  (( 10#$a >= 1 && 10#$a <= 65535 && 10#$b >= 1 && 10#$b <= 65535 && 10#$a <= 10#$b ))
}
fwx_proto_ok()  { [[ $1 =~ ^(tcp|udp|any)$ ]]; }
fwx_action_ok() { [[ $1 =~ ^(allow|deny|reject|limit)$ ]]; }
fwx_comment_ok() { [[ -z $1 || $1 =~ ^[A-Za-z0-9\ ._:,@/-]{1,60}$ ]]; }
fwx_hits_ssh() {   # port-or-range -> 0 when it covers a port sshd listens on
  local a b p; a=${1%%:*}; b=${1##*:}
  for p in $(detect_ssh_ports); do (( p >= 10#$a && p <= 10#$b )) && return 0; done; return 1
}
fwx_count() { ufw status numbered 2>/dev/null | grep -c '^\['; }
fwx_badge() {
  command -v ufw >/dev/null 2>&1 || { printf '%s○ not installed' "$GRY"; return; }
  ufw_is_active && printf '%s● active · %s rules' "$GRN" "$(fwx_count)" || printf '%s○ inactive' "$YEL"
}
fwx_menu() {
  sub_menu "Security › Firewall rules (manual)" \
    "Show rules|Numbered list of the UFW rules and the default policies|fwx_status" \
    "Add a rule|Allow, limit, deny or reject: port or range, protocol, source|fwx_add_menu" \
    "Quick add|Web, WireGuard, OpenVPN and other common ports|fwx_quick_menu" \
    "Delete a rule|Pick a numbered rule to remove|fwx_delete_menu" \
    "Default policies|Incoming, outgoing and routed traffic|fwx_policy_menu|fwx_badge_policy" \
    "Logging|off, low, medium, high, full|fwx_log_menu|fwx_badge_log" \
    "Ping (ICMP echo)|Answer or drop ping requests from the internet|fwx_icmp_menu|fwx_badge_icmp" \
    "Turn UFW on|Checks that your SSH port is allowed first|fwx_enable" \
    "Reset UFW|Delete every rule and turn UFW off|fwx_reset"
}

fwx_status() {
  section "UFW rules"
  fwx_ufw_ok || return 1
  ufw status numbered verbose 2>&1 | sed 's/^/    /'
}
fwx_rules() { ufw status numbered 2>/dev/null | sed -n 's/^\[ *\([0-9][0-9]*\)\] *\(.*\)$/\1|\2/p' | sed 's/  */ /g'; }

fwx_add_rule() {   # action proto port src comment -> 0 ok, 2 invalid, 3 would block SSH, 1 ufw failed
  local action=$1 proto=$2 port=$3 src=${4:-any} cm=${5:-}
  fwx_action_ok "$action" && fwx_proto_ok "$proto" && fwx_port_ok "$port" && fwx_comment_ok "$cm" || return 2
  [[ $src == any ]] || valid_ip "$src" || return 2
  [[ $proto == any && $port == *:* ]] && return 2     # a range needs a protocol
  if [[ $action == deny || $action == reject ]] && [[ $src == any ]] && fwx_hits_ssh "$port"; then return 3; fi
  local -a a=("$action")
  [[ $proto != any ]] && a+=(proto "$proto")
  a+=(from "$src" to any port "$port")
  [[ -n $cm ]] && a+=(comment "$cm")
  ufw "${a[@]}" >>"$LOG" 2>&1
}
fwx_add_menu() {
  section "Add a UFW rule"
  fwx_ufw_ok || return 1
  local -a ai=("Allow" "Limit (allow, but rate-limit repeated connections)" "Deny (drop silently)" "Reject (refuse with an answer)") ad=("Let it in" "Good for SSH: 6 tries per 30 s then blocked" "No answer, the sender waits" "The sender sees it is closed")
  choose "What should the rule do?" ai ad 0
  local action; case $MENU_SEL in 0) action=allow ;; 1) action=limit ;; 2) action=deny ;; *) action=reject ;; esac
  ask_line "Port or range (examples: 443  or  8000:8100)"; local port=${REPLY_LINE// /}
  fwx_port_ok "$port" || { err "Not a valid port or range (1-65535, range as 8000:8100)."; return 1; }
  local -a pi=("tcp" "udp" "both (single port only)") pd=("Most services" "VPN, DNS, games" "Both protocols")
  choose "Protocol?" pi pd 0
  local proto; case $MENU_SEL in 0) proto=tcp ;; 1) proto=udp ;; *) proto=any ;; esac
  [[ $proto == any && $port == *:* ]] && { err "A port range needs tcp or udp."; return 1; }
  ask_line "Only from this address or range (empty = from anywhere)"; local src=${REPLY_LINE// /}; [[ -n $src ]] || src=any
  [[ $src == any ]] || valid_ip "$src" || { err "Not a valid IP address or range."; return 1; }
  ask_line "Comment (optional, letters and digits)"; local cm=$REPLY_LINE
  fwx_comment_ok "$cm" || { err "Comment: letters, digits and . _ : , @ / - only (max 60)."; return 1; }
  printf '  %sRule:%s ufw %s %s %s from %s%s\n' "$BOLD" "$RST" "$action" "$port" "$proto" "$src" "${cm:+  # $cm}"
  confirm "Add this rule?" 1 || { info "Cancelled."; return 0; }
  fwx_add_rule "$action" "$proto" "$port" "$src" "$cm"
  case $? in 0) ok "Rule added." ;; 3) err "That rule would block SSH for everyone. Refused." ; return 1 ;; 2) err "Invalid rule." ; return 1 ;; *) err "UFW refused the rule (see $LOG)."; return 1 ;; esac
}
FWX_QUICK=("Web (80 and 443/tcp)|allow|tcp|80,443" "WireGuard (51820/udp)|allow|udp|51820" "OpenVPN (1194/udp)|allow|udp|1194" "Mosh (60000:61000/udp)|allow|udp|60000:61000" "DNS (53/tcp+udp)|allow|any|53" "Mail submission (587/tcp)|allow|tcp|587")
fwx_quick_apply() {   # "label|action|proto|ports"
  local label action proto ports p rc=0; IFS='|' read -r label action proto ports <<<"$1"
  label=${label%% (*}      # "Web (80 and 443/tcp)" -> comment "Web"
  for p in ${ports//,/ }; do fwx_add_rule "$action" "$proto" "$p" any "$label" || rc=1; done
  return $rc
}
fwx_quick_menu() {
  section "Quick add"
  fwx_ufw_ok || return 1
  local -a items=() descs=(); local q
  for q in "${FWX_QUICK[@]}"; do items+=("${q%%|*}"); descs+=("ufw ${q#*|}"); done
  items+=("Back"); descs+=("Return")
  choose "Which one?" items descs 0
  (( MENU_SEL < ${#FWX_QUICK[@]} )) || return 0
  fwx_quick_apply "${FWX_QUICK[$MENU_SEL]}" && ok "Added: ${items[$MENU_SEL]}" || { err "UFW refused (see $LOG)."; return 1; }
}
fwx_delete_menu() {
  section "Delete a UFW rule"
  fwx_ufw_ok || return 1
  local -a nums=() items=() descs=(); local l n t
  while IFS='|' read -r n t; do nums+=("$n"); items+=("[$n] $t"); descs+=("Delete this rule"); done < <(fwx_rules)
  (( ${#nums[@]} )) || { info "There are no rules."; return 0; }
  items+=("Back"); descs+=("Return")
  choose "Which rule?" items descs 0
  (( MENU_SEL < ${#nums[@]} )) || return 0
  n=${nums[$MENU_SEL]}; t=${items[$MENU_SEL]}
  local p; for p in $(detect_ssh_ports); do
    if grep -Eq "(^|[^0-9])${p}(/|[[:space:]]|$)" <<<"$t"; then warn "This rule covers your SSH port $p. Deleting it can lock you out."; confirm "Delete it anyway?" 0 || return 0; break; fi
  done
  confirm "Delete $t ?" 0 || { info "Cancelled."; return 0; }
  ufw --force delete "$n" >>"$LOG" 2>&1 && ok "Deleted." || { err "UFW could not delete it (see $LOG)."; return 1; }
}

# ---- default policies ----
fwx_default() { ufw status verbose 2>/dev/null | sed -n 's/^Default: *//p' | head -n 1; }
fwx_badge_policy() { local d i o; d=$(fwx_default); i=$(grep -oE '[a-z]+ \(incoming\)' <<<"$d" | cut -d' ' -f1); o=$(grep -oE '[a-z]+ \(outgoing\)' <<<"$d" | cut -d' ' -f1); [[ -n $i ]] && printf '%s● in:%s out:%s' "$GRN" "$i" "${o:-?}" || printf '%s○ unknown' "$GRY"; }
fwx_policy_set() {   # direction policy -> 0 ok, 2 invalid
  [[ $1 =~ ^(incoming|outgoing|routed)$ && $2 =~ ^(allow|deny|reject)$ ]] || return 2
  ufw default "$2" "$1" >>"$LOG" 2>&1
}
fwx_policy_menu() {
  section "UFW default policies"
  fwx_ufw_ok || return 1
  info "Now: $(fwx_default)"
  local -a di=("Incoming" "Outgoing" "Routed (forwarded, Docker)" "Back") dd=("Traffic to this server (deny is the safe default)" "Traffic from this server (allow is normal)" "Traffic passing through" "Return")
  choose "Which direction?" di dd 0
  local dir; case $MENU_SEL in 0) dir=incoming ;; 1) dir=outgoing ;; 2) dir=routed ;; *) return 0 ;; esac
  local -a pi=("deny" "allow" "reject") pd=("Drop silently" "Let everything through" "Refuse with an answer")
  choose "Default for $dir traffic?" pi pd 0
  local pol=${pi[$MENU_SEL]}
  if [[ $dir == incoming && $pol == allow ]]; then warn "Everything on this server becomes reachable from the internet."; confirm "Really allow all incoming traffic?" 0 || return 0; fi
  if [[ $dir == outgoing && $pol != allow ]]; then warn "This blocks apt, DNS and updates unless you allow them by rule."; confirm "Really block outgoing traffic by default?" 0 || return 0; fi
  fwx_policy_set "$dir" "$pol" && ok "Default for $dir: $pol" || { err "UFW refused (see $LOG)."; return 1; }
}

# ---- logging ----
fwx_log_now() { ufw status verbose 2>/dev/null | sed -n 's/^Logging: *//p' | head -n 1; }
fwx_badge_log() { local l; l=$(fwx_log_now); [[ -n $l ]] && printf '%s● %s' "$GRN" "$l" || printf '%s○ unknown' "$GRY"; }
fwx_log_set() { [[ $1 =~ ^(off|low|medium|high|full)$ ]] || return 2; ufw logging "$1" >>"$LOG" 2>&1; }
fwx_log_menu() {
  section "UFW logging"
  fwx_ufw_ok || return 1
  info "Now: $(fwx_log_now)"
  local -a items=("off" "low" "medium" "high" "full" "Back") descs=("No log" "Blocked packets (default)" "Plus allowed and invalid packets" "Plus rate-limited, more detail" "Everything, can fill the disk" "Return")
  choose "Log level?" items descs 1
  (( MENU_SEL < 5 )) || return 0
  fwx_log_set "${items[$MENU_SEL]}" && ok "Logging: ${items[$MENU_SEL]}" || { err "UFW refused (see $LOG)."; return 1; }
}

# ---- ping (ICMP echo-request in before.rules) ----
fwx_rules_file() { printf '%s/before.rules' "$UFW_DIR"; }
fwx_icmp_state() {
  local f l; f=$(fwx_rules_file); [[ -f $f ]] || { echo unknown; return; }
  l=$(grep -E '^-A ufw-before-input -p icmp --icmp-type echo-request -j (ACCEPT|DROP)' "$f" | head -n 1)
  case $l in *ACCEPT) echo allowed ;; *DROP) echo blocked ;; *) echo unknown ;; esac
}
fwx_badge_icmp() { case $(fwx_icmp_state) in allowed) printf '%s○ answers ping' "$GRY" ;; blocked) printf '%s● ping dropped' "$GRN" ;; *) printf '%s○ unknown' "$GRY" ;; esac; }
fwx_icmp_set() {   # allow|block -> 0 ok, 1 failed, 3 unknown layout
  local f from to; f=$(fwx_rules_file)
  [[ $(fwx_icmp_state) != unknown ]] || return 3
  if [[ $1 == block ]]; then from=ACCEPT; to=DROP; else from=DROP; to=ACCEPT; fi
  cp -p "$f" "$f.server-setup.bak" || return 1
  sed -i -E "s/^(-A ufw-before-input -p icmp --icmp-type echo-request -j )$from/\1$to/" "$f"
  if ufw_is_active && ! ufw reload >>"$LOG" 2>&1; then cp -p "$f.server-setup.bak" "$f"; ufw reload >>"$LOG" 2>&1; return 1; fi
  return 0
}
fwx_icmp_menu() {
  section "Ping (ICMP echo)"
  fwx_ufw_ok || return 1
  info "Now: $(fwx_icmp_state). Dropping ping hides the server from simple scans but also breaks ping-based monitoring and your own latency checks."
  local -a items=("Drop ping requests" "Answer ping requests" "Back") descs=("Edits $(fwx_rules_file), reloads UFW" "Back to the default" "Return")
  choose "What do you want to do?" items descs 1
  local m; case $MENU_SEL in 0) m=block ;; 1) m=allow ;; *) return 0 ;; esac
  fwx_icmp_set "$m"; case $? in 0) ok "Ping is now: $(fwx_icmp_state)." ;; 3) err "Could not find the ICMP echo rule in $(fwx_rules_file); edit it by hand." ; return 1 ;; *) err "UFW could not reload; the file was restored."; return 1 ;; esac
}

# ---- enable / reset ----
fwx_ssh_missing() {   # ports sshd listens on that have no allow/limit rule
  local p added; added=$(ufw show added 2>/dev/null)
  for p in $(detect_ssh_ports); do
    grep -Eq "^ufw (allow|limit)[^#]*(^|[^0-9])${p}(/tcp)?([[:space:]]|$)" <<<"$added" || printf '%s\n' "$p"
  done
}
fwx_enable() {
  section "Turn UFW on"
  fwx_ufw_ok || return 1
  ufw_is_active && { info "UFW is already active."; return 0; }
  local p miss; miss=$(fwx_ssh_missing)
  if [[ -n $miss ]]; then
    warn "No rule allows your SSH port(s): $(xargs <<<"$miss"). Turning UFW on now would lock you out."
    confirm "Add a rate-limited rule for $(xargs <<<"$miss") first?" 1 || { info "Cancelled."; return 1; }
    for p in $miss; do ufw limit "${p}/tcp" comment 'SSH rate-limited' >>"$LOG" 2>&1 || { err "Could not add the SSH rule."; return 1; }; done
    ok "SSH rule added."
  fi
  confirm "Turn UFW on?" 1 || { info "Cancelled."; return 0; }
  ufw --force enable >>"$LOG" 2>&1 && ok "UFW is active." || { err "UFW could not start (see $LOG)."; return 1; }
}
fwx_reset() {
  section "Reset UFW"
  fwx_ufw_ok || return 1
  warn "This deletes EVERY rule and turns UFW off. A backup of the rule files is kept by UFW in $UFW_DIR."
  confirm "Reset UFW?" 0 || { info "Cancelled."; return 0; }
  ufw --force reset >>"$LOG" 2>&1 && ok "UFW was reset and is off. Use Firewall (UFW) › Secure setup or Turn UFW on to start again." || { err "Reset failed (see $LOG)."; return 1; }
}
#<<END:sshfw>>

#<<MODULE:tune>>
# ============================================================
#  TUNE · network profiles (low ping / balanced / throughput / by hand), latency monitor,
#         and the live "security & speed checklist"
#
#  Profiles + manual keys write ONE sysctl file:  99-zz-server-setup-tune.conf
#  ("zz" sorts after the older BBR file 99-server-setup.conf, so these values win).
#  Selecting a profile sets the base values; any key you change by hand is stored as an override on top.
#  "Undo" deletes the file. Nothing here touches the kernel without a validated value.
# ============================================================
TN_CONF="${TN_CONF:-$SS_ETC/tune.conf}"
TN_SYSCTL="${TN_SYSCTL:-$SS_ROOT/etc/sysctl.d/99-zz-server-setup-tune.conf}"
TN_CCAVAIL="${SERVER_SETUP_CCAVAIL:-/proc/sys/net/ipv4/tcp_available_congestion_control}"
TN_KEYS=(
  "cc|enum:bbr,cubic,reno|Congestion control (bbr is best on long or lossy paths)"
  "qdisc|enum:fq,fq_codel,cake|Queue discipline (fq is required for BBR pacing)"
  "tfo|enum:0,1,2,3|TCP Fast Open: 0 off, 1 client, 2 server, 3 both"
  "idle|enum:0,1|Slow start after idle: 0 keeps the speed of idle connections"
  "lowat|int:4096:1048576|Unsent data per socket in bytes (smaller = lower latency, empty = kernel default)"
  "bufmax|int:262144:268435456|Largest socket buffer in bytes (rmem/wmem max)"
  "mtuprobe|enum:0,1,2|MTU probing: 1 only after a black hole, 2 always"
  "ecn|enum:0,1,2|ECN: 2 answers it only when the peer asks (safe)"
  "backlog|int:1000:1000000|Packets queued per CPU before the driver (netdev_max_backlog)"
)
TN_PROFILES=(balanced lowlat throughput)
TN_PROFILE_NAMES=("Balanced" "Low latency" "High throughput")
TN_PROFILE_DESC=("BBR + fq, 16 MB buffers, Fast Open: good for most VPN servers" "Smaller buffers and queued data: lowest delay for interactive traffic" "64 MB buffers (capped by RAM): fast long-distance links, many streams")
tn_cfg() { cfg_get "$TN_CONF" "$1" "${2:-}"; }
tn_profile_values() {   # profile -> "key=value" lines
  case $1 in
    balanced)   printf '%s\n' cc=bbr qdisc=fq tfo=3 idle=0 mtuprobe=1 bufmax=16777216 backlog=16384 ;;
    lowlat)     printf '%s\n' cc=bbr qdisc=fq tfo=3 idle=0 mtuprobe=1 bufmax=8388608 lowat=131072 backlog=16384 ;;
    throughput) printf '%s\n' cc=bbr qdisc=fq tfo=3 idle=0 mtuprobe=1 bufmax=67108864 backlog=65536 ;;
  esac
}
tn_ram_cap() {   # profile value for bufmax -> value limited by RAM
  local v=$1 mb; mb=$(pf_ram_mb 2>/dev/null); [[ $mb =~ ^[0-9]+$ ]] || { printf '%s' "$v"; return; }
  local cap=268435456
  (( mb < 1024 )) && cap=8388608 || { (( mb < 2048 )) && cap=16777216 || { (( mb < 4096 )) && cap=33554432; }; }
  (( v > cap )) && v=$cap
  printf '%s' "$v"
}
tn_profile_get() { local l; l=$(tn_profile_values "$(tn_cfg profile)" | sed -n "s/^$1=//p"); [[ $1 == bufmax && -n $l ]] && l=$(tn_ram_cap "$l"); printf '%s' "$l"; }
tn_eff() {   # key -> effective value (override beats the profile)
  local o; o=$(tn_cfg "o_$1"); [[ -n $o ]] && { printf '%s' "$o"; return; }
  tn_profile_get "$1"
}
tn_src() { [[ -n $(tn_cfg "o_$1") ]] && echo manual || { [[ -n $(tn_cfg profile) && -n $(tn_profile_get "$1") ]] && echo profile || echo none; }; }

register_module_tune() {
  register_task "System" tune "Speed profiles & latency" "Low-latency, balanced or high-throughput network profile;Every kernel network value by hand with validation;Latency monitor: ping, jitter and loss with a graph" tn_menu tn_badge 0
  register_task "System" chk "Security & speed checklist" "The tools and settings that matter for security, speed and ping;Live status of each one and where to switch it on;A score for this server" chk_menu chk_badge 0
  register_cli --latency   tn_cli_latency   "ping, jitter and loss to the gateway and public resolvers"
  register_cli --checklist chk_cli          "security and speed checklist with live status"
}
tn_menu() {
  sub_menu "System › Speed profiles & latency" \
    "Network profile|Low latency, balanced or high throughput in one step|tn_profile_menu|tn_badge_profile" \
    "Values by hand|Congestion control, queue, buffers, Fast Open, MTU probing and more|tn_values_menu|tn_badge_values" \
    "Latency monitor|Ping, jitter and loss to the gateway and any host you add|tn_latency_menu" \
    "Show what is active|Kernel values now versus what this tool wrote|tn_show" \
    "Undo|Delete the tuning file and go back to the system defaults|tn_undo"
}
tn_badge() { [[ -f $TN_SYSCTL ]] && printf '%s● %s' "$GRN" "$(tn_badge_profile | sed 's/^[^●○]*[●○] //')" || printf '%s○ off' "$GRY"; }
tn_badge_profile() {
  local p i; p=$(tn_cfg profile)
  if [[ ! -f $TN_SYSCTL ]]; then printf '%s○ off' "$GRY"; return; fi
  for i in "${!TN_PROFILES[@]}"; do [[ ${TN_PROFILES[$i]} == "$p" ]] && { printf '%s● %s' "$GRN" "${TN_PROFILE_NAMES[$i]}"; return; }; done
  printf '%s● custom' "$GRN"
}
tn_badge_values() { local n; n=$(grep -c '^o_' "$TN_CONF" 2>/dev/null); (( n > 0 )) && printf '%s● %s by hand' "$GRN" "$n" || printf '%s○ from profile' "$GRY"; }

# ---------- validation ----------
tn_kind() { local o k r; for o in "${TN_KEYS[@]}"; do IFS='|' read -r k r _ <<<"$o"; [[ $k == "$1" ]] && { printf '%s' "$r"; return 0; }; done; return 1; }
tn_value_ok() {   # key value
  local kind lo hi; kind=$(tn_kind "$1") || return 1
  case $kind in
    enum:*) in_list "$2" $(tr ',' ' ' <<<"${kind#enum:}") ;;
    int:*) IFS=: read -r _ lo hi <<<"$kind"; [[ $2 =~ ^[0-9]+$ ]] && (( 10#$2 >= lo && 10#$2 <= hi )) ;;
    *) return 1 ;;
  esac
}
tn_cc_available() { modprobe "tcp_$1" >/dev/null 2>&1 || true; grep -qw "$1" "$TN_CCAVAIL" 2>/dev/null; }

# ---------- render + apply ----------
tn_render() {
  local k v b
  printf '# Managed by server-setup.sh (Speed profiles). Undo = delete this file and run: sysctl --system\n'
  printf '# profile: %s\n' "${1:-$(tn_cfg profile)}"
  v=$(tn_eff cc);       [[ -n $v ]] && printf 'net.ipv4.tcp_congestion_control = %s\n' "$v"
  v=$(tn_eff qdisc);    [[ -n $v ]] && printf 'net.core.default_qdisc = %s\n' "$v"
  v=$(tn_eff tfo);      [[ -n $v ]] && printf 'net.ipv4.tcp_fastopen = %s\n' "$v"
  v=$(tn_eff idle);     [[ -n $v ]] && printf 'net.ipv4.tcp_slow_start_after_idle = %s\n' "$v"
  v=$(tn_eff lowat);    [[ -n $v ]] && printf 'net.ipv4.tcp_notsent_lowat = %s\n' "$v"
  b=$(tn_eff bufmax);   [[ -n $b ]] && printf 'net.core.rmem_max = %s\nnet.core.wmem_max = %s\nnet.ipv4.tcp_rmem = 4096 131072 %s\nnet.ipv4.tcp_wmem = 4096 16384 %s\n' "$b" "$b" "$b" "$b"
  v=$(tn_eff mtuprobe); [[ -n $v ]] && printf 'net.ipv4.tcp_mtu_probing = %s\n' "$v"
  v=$(tn_eff ecn);      [[ -n $v ]] && printf 'net.ipv4.tcp_ecn = %s\n' "$v"
  v=$(tn_eff backlog);  [[ -n $v ]] && printf 'net.core.netdev_max_backlog = %s\n' "$v"
  return 0
}
tn_default_iface() { ip route show default 2>/dev/null | awk '{for(i=1;i<NF;i++) if($i=="dev"){print $(i+1); exit}}'; }
tn_apply() {   # writes the file from the config, loads it, verifies congestion control; restores on failure
  local cc f bak="" had=0; f=$TN_SYSCTL; cc=$(tn_eff cc)
  if [[ -n $cc ]] && ! tn_cc_available "$cc"; then echo "this kernel has no '$cc' congestion control (container, OpenVZ or old kernel)"; return 1; fi
  if [[ -f $f ]]; then had=1; bak=$(mktemp) && cp -p "$f" "$bak"; fi
  mkdir -p "$(dirname "$f")" || return 1
  tn_render > "$f" || return 1; chmod 644 "$f"
  if ! sysctl -e -p "$f" >>"$LOG" 2>&1; then
    echo "sysctl rejected the values (see $LOG); restoring the previous file"
    if (( had )); then cp -p "$bak" "$f"; else rm -f "$f"; fi
    [[ -n $bak ]] && rm -f "$bak"; sysctl --system >/dev/null 2>&1; return 1
  fi
  [[ -n $bak ]] && rm -f "$bak"
  if [[ -n $cc && $(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null) != "$cc" ]]; then echo "congestion control is not $cc after loading"; return 1; fi
  tn_apply_qdisc
  return 0
}
tn_apply_qdisc() {   # default_qdisc only affects new interfaces: switch the live root qdisc too (best effort)
  local q i; q=$(tn_eff qdisc); i=$(tn_default_iface)
  [[ -n $q && -n $i ]] && command -v tc >/dev/null 2>&1 || return 0
  tc qdisc replace dev "$i" root "$q" >>"$LOG" 2>&1 || true
  return 0
}
tn_set_profile() {   # name -> clears manual overrides
  in_list "$1" "${TN_PROFILES[@]}" || return 2
  ss_dirs; local k o
  for o in "${TN_KEYS[@]}"; do k=${o%%|*}; cfg_del "$TN_CONF" "o_$k"; done
  cfg_set "$TN_CONF" profile "$1"
  tn_apply
}
tn_set_value() {   # key value ("" = remove my value) -> 0 ok, 2 invalid, 1 apply failed
  local key=$1 val=$2 old; old=$(tn_cfg "o_$key")
  tn_kind "$key" >/dev/null || return 2
  [[ -z $val ]] || tn_value_ok "$key" "$val" || return 2
  ss_dirs
  if [[ -n $val ]]; then cfg_set "$TN_CONF" "o_$key" "$val"; else cfg_del "$TN_CONF" "o_$key"; fi
  tn_apply && return 0
  if [[ -n $old ]]; then cfg_set "$TN_CONF" "o_$key" "$old"; else cfg_del "$TN_CONF" "o_$key"; fi
  [[ -f $TN_SYSCTL ]] && tn_apply >/dev/null 2>&1
  return 1
}
tn_remove() { rm -f "$TN_SYSCTL"; : > "$TN_CONF" 2>/dev/null; sysctl --system >/dev/null 2>&1 || true; return 0; }

# ---------- menus ----------
tn_profile_menu() {
  section "Network profile"
  info "Writes $TN_SYSCTL and loads it now. No reboot needed."
  [[ $(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null) == bbr ]] || info "BBR is not active yet; the profiles switch it on when the kernel has it."
  local -a items=() descs=(); local i
  for i in "${!TN_PROFILES[@]}"; do items+=("${TN_PROFILE_NAMES[$i]}"); descs+=("${TN_PROFILE_DESC[$i]}"); done
  items+=("Back"); descs+=("Return")
  choose "Which profile?" items descs 0
  (( MENU_SEL < ${#TN_PROFILES[@]} )) || return 0
  local p=${TN_PROFILES[$MENU_SEL]}
  [[ -n $(grep -h '^o_' "$TN_CONF" 2>/dev/null) ]] && warn "Your manual values will be replaced by the profile."
  tn_profile_values "$p" | sed 's/^/    /'
  confirm "Apply the ${TN_PROFILE_NAMES[$MENU_SEL]} profile?" 1 || { info "Cancelled."; return 0; }
  steps_begin 1; run "Writing and loading the settings" tn_set_profile "$p"; finish $?
}
tn_values_menu() {
  section "Network values by hand"
  info "Pick a value to change it. [manual] = your value, (profile) = from the profile, ○ = kernel default."
  local -a items=() descs=(); local o k r d v s
  for o in "${TN_KEYS[@]}"; do
    IFS='|' read -r k r d <<<"$o"; v=$(tn_eff "$k"); s=$(tn_src "$k")
    case $s in manual) items+=("$k  [$v] manual") ;; profile) items+=("$k  ($v) profile") ;; *) items+=("$k  ○") ;; esac
    descs+=("$d")
  done
  items+=("Back"); descs+=("Return")
  choose "Which value?" items descs 0
  (( MENU_SEL < ${#TN_KEYS[@]} )) || return 0
  tn_edit "${TN_KEYS[$MENU_SEL]%%|*}"
}
tn_edit() {   # key
  local key=$1 kind cur v; kind=$(tn_kind "$key") || return 1; cur=$(tn_cfg "o_$key")
  info "$key — effective now: $(tn_eff "$key" | sed 's/^$/kernel default/')   (${key}: $(tn_src "$key"))"
  case $kind in
    enum:*)
      local -a vals=(); IFS=, read -ra vals <<<"${kind#enum:}"
      local -a items=("${vals[@]}" "Remove my value" "Back") descs=(); local x
      for x in "${vals[@]}"; do descs+=("$key = $x"); done; descs+=("Use the profile value" "Return")
      choose "$key ?" items descs 0
      if (( MENU_SEL == ${#vals[@]} )); then v=""; elif (( MENU_SEL > ${#vals[@]} )); then return 0; else v=${vals[$MENU_SEL]}; fi ;;
    *) ask_line "$key (empty = keep, - = remove my value)"; v=${REPLY_LINE// /}
       [[ -n $v ]] || { info "Kept."; return 0; }
       [[ $v == - ]] && v="" ;;
  esac
  if [[ $key == qdisc && $v == cake ]]; then modprobe sch_cake >/dev/null 2>&1 || warn "sch_cake did not load: this kernel may not have CAKE."; fi
  steps_begin 1; run "Writing and loading the settings" tn_set_value "$key" "$v"; local rc=$?
  finish $rc
  (( rc == 0 )) || { [[ -n $v ]] && ! tn_value_ok "$key" "$v" && err "That value is not valid for $key."; return 1; }
}
tn_show() {
  section "Network values"
  local o k line
  printf '  %-34s %-14s %s\n' "kernel value" "now" "wanted"
  for o in cc:net.ipv4.tcp_congestion_control qdisc:net.core.default_qdisc tfo:net.ipv4.tcp_fastopen idle:net.ipv4.tcp_slow_start_after_idle lowat:net.ipv4.tcp_notsent_lowat bufmax:net.core.rmem_max mtuprobe:net.ipv4.tcp_mtu_probing ecn:net.ipv4.tcp_ecn backlog:net.core.netdev_max_backlog; do
    k=${o%%:*}; line=${o#*:}
    printf '  %-34s %-14s %s\n' "$line" "$(sysctl -n "$line" 2>/dev/null || echo '?')" "$(tn_eff "$k" | sed 's/^$/-/')"
  done
  [[ -f $TN_SYSCTL ]] && { printf '\n  %s%s%s\n' "$BOLD" "$TN_SYSCTL" "$RST"; sed 's/^/    /' "$TN_SYSCTL"; } || info "No tuning file written yet."
}
tn_undo() {
  section "Undo network tuning"
  [[ -f $TN_SYSCTL ]] || { info "Nothing to undo."; return 0; }
  confirm "Delete $TN_SYSCTL and forget the profile?" 0 || { info "Cancelled."; return 0; }
  steps_begin 1; run "Removing the tuning" tn_remove; finish $?
  info "Values already in memory stay until the next reboot (or set them back by hand)."
}

# ---------- latency monitor ----------
tn_host_ok() { [[ ${#1} -le 253 && $1 =~ ^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?$ ]] || valid_ip "$1"; }
tn_gateway() { ip route show default 2>/dev/null | awk '{print $3; exit}'; }
tn_targets() { local g; g=$(tn_gateway); [[ -n $g ]] && echo "$g"; echo 1.1.1.1; echo 8.8.8.8; echo 9.9.9.9; local t; for t in $(tn_cfg targets); do echo "$t"; done; }
tn_ping_stats() {   # host count -> "loss min avg max mdev" (empty when nothing answered)
  local out; out=$(ping -c "${2:-10}" -i "${TN_PING_GAP:-0.2}" -W 2 -q "$1" 2>/dev/null) || true
  awk '
    /packet loss/ { for (i=1;i<=NF;i++) if ($i ~ /%$/) { gsub("%","",$i); loss=$i } }
    /^(rtt|round-trip)/ { split($4, a, "/"); min=a[1]; avg=a[2]; max=a[3]; mdev=a[4] }
    END { if (avg != "") printf "%s %s %s %s %s\n", loss+0, min, avg, max, mdev }' <<<"$out"
}
tn_rate() {   # avg loss mdev -> good|ok|poor
  awk -v a="$1" -v l="$2" -v m="$3" 'BEGIN { if (l+0 > 5 || a+0 > 150 || m+0 > 40) print "poor"; else if (l+0 > 0 || a+0 > 60 || m+0 > 15) print "ok"; else print "good" }'
}
tn_latency_row() {   # host
  local st loss min avg max mdev r pct col
  st=$(tn_ping_stats "$1" "${2:-10}")
  if [[ -z $st ]]; then printf '    %-24s %sno answer%s\n' "$1" "$GRY" "$RST"; return 1; fi
  read -r loss min avg max mdev <<<"$st"
  r=$(tn_rate "$avg" "$loss" "$mdev")
  pct=$(awk -v a="$avg" 'BEGIN { p = a / 2; if (p > 100) p = 100; printf "%d", p }')
  dash_bar "$pct" 16
  case $r in good) col=$GRN ;; ok) col=$YEL ;; *) col=$RED ;; esac
  printf '    %-24s %s %s%6s ms%s  loss %s%%  jitter %s ms  %s%s%s\n' "$1" "$DASH_BAR" "$BOLD" "$avg" "$RST" "$loss" "$mdev" "$col" "$r" "$RST"
}
tn_cli_latency() {
  local h; for h in $(tn_targets); do tn_latency_row "$h" 5 | sed 's/\x1b\[[0-9;]*m//g'; done
}
tn_latency_quick() {
  section "Latency check"
  info "10 pings to each target. Jitter = how much the delay varies; loss above 0% hurts VPN speed the most."
  local h n=0; for h in $(tn_targets); do tn_latency_row "$h" 10 && n=$((n+1)); done
  (( n )) || { err "No target answered: this server may block ping or outgoing traffic."; return 1; }
  info "The first row is your provider's gateway: if it is slow, the problem is the data center, not the internet."
}
tn_latency_live() {   # host
  tn_host_ok "$1" || return 2
  local secs=${TN_LIVE_SECS:-30} step=${TN_LIVE_STEP:-1} i ms max=20 sum=0 n=0 lost=0 min="" top=0
  local -a v=()
  for (( i = 0; i < secs; i++ )); do
    ms=$(ping -c1 -W1 "$1" 2>/dev/null | sed -n 's/.*time=\([0-9.]*\) ms.*/\1/p' | head -n 1)
    if [[ -z $ms ]]; then lost=$((lost+1)); v+=("-"); else
      v+=("$ms"); n=$((n+1)); sum=$(awk -v s="$sum" -v m="$ms" 'BEGIN{print s+m}')
      min=$(awk -v a="${min:-$ms}" -v m="$ms" 'BEGIN{print (m<a)?m:a}'); top=$(awk -v a="$top" -v m="$ms" 'BEGIN{print (m>a)?m:a}')
    fi
    (( step > 0 )) && sleep "$step"
  done
  (( n )) || { err "No answer from $1."; return 1; }
  local scale; scale=$(awk -v t="$top" -v m="$max" 'BEGIN{print (t>m)?t:m}')
  local -a pct=(); local x; for x in "${v[@]}"; do if [[ $x == - ]]; then pct+=(100); else pct+=("$(awk -v a="$x" -v s="$scale" 'BEGIN{printf "%d", a*100/s}')"); fi; done
  dash_spark "${pct[*]}"
  printf '    %s%s%s\n' "$BOLD" "$DASH_SPARK" "$RST"
  printf '    min %s ms · avg %s ms · max %s ms · lost %s/%s   (scale 0-%s ms)\n' "$min" "$(awk -v s="$sum" -v n="$n" 'BEGIN{printf "%.1f", s/n}')" "$top" "$lost" "$secs" "$scale"
}
tn_target_add() { tn_host_ok "$1" || return 2; local cur; cur=$(tn_cfg targets); in_list "$1" $cur && return 3; ss_dirs; cfg_set "$TN_CONF" targets "$(xargs <<<"$cur $1")"; }
tn_target_remove() { local cur out="" t; cur=$(tn_cfg targets); in_list "$1" $cur || return 3; for t in $cur; do [[ $t == "$1" ]] || out+="$t "; done; if [[ -n $out ]]; then cfg_set "$TN_CONF" targets "$(xargs <<<"$out")"; else cfg_del "$TN_CONF" targets; fi; }
tn_latency_menu() {
  section "Latency monitor"
  local t; for t in $(tn_cfg targets); do printf '    your target: %s\n' "$t"; done
  local -a items=("Check all targets" "Live graph of one host (30 s)" "Add a target" "Remove a target" "Back") descs=("Gateway, 1.1.1.1, 8.8.8.8, 9.9.9.9 and yours" "Delay per second as a sparkline" "A node, a client or any host you care about" "Forget one of yours" "Return")
  choose "What do you want to do?" items descs 0
  local h
  case $MENU_SEL in
    0) tn_latency_quick ;;
    1) ask_line "Host or IP [1.1.1.1]"; h=${REPLY_LINE// /}; [[ -n $h ]] || h=1.1.1.1
       tn_latency_live "$h"; [[ $? == 2 ]] && { err "Not a valid host name or IP."; return 1; } ;;
    2) ask_line "Host name or IP to add"; tn_target_add "${REPLY_LINE// /}"; case $? in 0) ok "Added." ;; 2) err "Not a valid host name or IP." ;; 3) info "Already listed." ;; esac ;;
    3) ask_line "Target to remove"; tn_target_remove "${REPLY_LINE// /}"; case $? in 0) ok "Removed." ;; *) err "That target is not in your list." ;; esac ;;
  esac
}

# ============================================================
#  CHECKLIST · what a fast, safe VPN server needs, with live status
#    entry: "group|id|title|why it matters|where to switch it on|check function|kind"
#    check function: rc 0 = in place, 1 = missing, 2 = not applicable here.  kind: core | optional | advice
# ============================================================
CHK_ITEMS=(
  "Security|sshkey|SSH: key login only|Passwords can be guessed, keys can not|Security › SSH port & settings › Settings by hand (PasswordAuthentication)|chk_sshkey|core"
  "Security|sshroot|SSH: root cannot use a password|Root is the most attacked account|Security › SSH & Fail2ban › Harden SSH|chk_sshroot|core"
  "Security|sshport|SSH on a non-default port|Removes most automated noise from the logs|Security › SSH port & settings › Change the SSH port|chk_sshport|optional"
  "Security|ufw|Firewall on, incoming denied by default|Only the ports you open are reachable|Security › Firewall (UFW) › Secure setup|chk_ufw|core"
  "Security|docker|Docker ports cannot bypass UFW|Docker publishes ports around UFW unless patched|Security › Firewall (UFW) › Secure setup|chk_docker|core"
  "Security|f2b|Fail2ban running|Bans addresses that keep failing logins|Security › Fail2ban (all options)|chk_f2b|core"
  "Security|cs|CrowdSec with a firewall bouncer|Shared blocklist of known attackers|Security › CrowdSec (all options)|chk_cs|optional"
  "Security|autoup|Automatic security updates|Patches arrive without you|System › System tools › OS security updates|chk_autoup|core"
  "Security|kernel|Kernel hardening|Blocks spoofing, redirects and some attacks at the kernel|Security › Hardening & intrusion protection|chk_kernel|optional"
  "Security|twofa|SSH two-factor|A stolen key alone is no longer enough|Security › Hardening & intrusion protection|chk_2fa|optional"
  "Security|apparmor|AppArmor enforcing|Confines services if one is compromised|OS feature: apt install apparmor apparmor-utils|chk_apparmor|optional"
  "Security|audit|auditd file-change log|Tells you what changed after an incident|Security › Audit & extra tools|chk_audit|optional"
  "Security|ntp|Clock synchronised|TLS, logs and 2FA codes depend on a correct clock|System › System tools › Timezone and NTP|chk_ntp|core"
  "Security|alerts|Alerts reach your phone|You hear about problems before users do|Monitor › Notifications|chk_alerts|core"
  "Security|monitor|Health check running|Watches disk, RAM, services, nodes and certificates|Monitor|chk_monitor|core"
  "Security|backup|Scheduled backup|The only real answer to disk loss or a wrong command|Backup › Schedule|chk_backup|core"
  "Speed|bbr|BBR congestion control|Much better throughput on long or lossy paths|System › Speed profiles & latency › Network profile|chk_bbr|core"
  "Speed|qdisc|fq / fq_codel / cake queue|BBR needs pacing; also limits bufferbloat|System › Speed profiles & latency|chk_qdisc|core"
  "Speed|tfo|TCP Fast Open|Saves one round trip on new connections|System › Speed profiles & latency › Values by hand|chk_tfo|optional"
  "Speed|mtu|MTU probing on|Stops pages that hang when a path has a smaller MTU|System › Speed profiles & latency › Values by hand|chk_mtu|core"
  "Speed|profile|A network profile is applied|Buffers and queues sized on purpose, not by default|System › Speed profiles & latency › Network profile|chk_profile|core"
  "Speed|cap|Connection capacity sized for RAM|Many simultaneous VPN users need conntrack and file limits|System › Speed & network › Connection capacity|chk_cap|core"
  "Speed|dns|Fast cached DNS|Every connection starts with a lookup|System › Speed & network › DNS resolvers|chk_dns|optional"
  "Speed|zram|zram compressed swap|More usable memory on small servers|System › Speed & network › zram|chk_zram|optional"
  "Speed|trim|Weekly TRIM|Keeps SSD and virtual disks fast|System › Speed & network › Weekly TRIM|chk_trim|optional"
  "Ping|latency|Check latency to the gateway and resolvers|A slow gateway means a bad data center, not a bad setup|System › Speed profiles & latency › Latency monitor|chk_none|advice"
  "Ping|region|Host nodes near your users|Distance is the biggest part of ping; no setting beats it|Choose the data center (check with the Latency monitor)|chk_none|advice"
  "Ping|transit|Use a transit/relay node for far or filtered routes|A good route to a relay can beat a direct bad one|Remnawave tab: add a second node|chk_none|advice"
  "Ping|transport|Pick the transport for the path|Low-overhead TCP transports for clean links, UDP-based ones for lossy links|Remnawave panel: inbound settings|chk_none|advice"
  "Ping|mtu2|Same MTU on every tunnel|A wrong MTU makes sites hang or slow|System › Speed & network › Speed, latency and MTU test|chk_none|advice"
  "Ping|offpeak|Run backups and scans off-peak|Heavy jobs add delay for users|Backup › Schedule · Security › Scanners|chk_none|advice"
)
chk_none() { return 2; }
chk_sshd() { sshd -T 2>/dev/null | awk -v k="$1" '$1==k {sub(/^[^ ]+ /,""); print tolower($0); exit}'; }
chk_sshkey()  { local v; v=$(chk_sshd passwordauthentication); [[ -n $v ]] || return 2; [[ $v == no ]]; }
chk_sshroot() { local v; v=$(chk_sshd permitrootlogin); [[ -n $v ]] || return 2; [[ $v != yes ]]; }
chk_sshport() { local p; p=$(detect_ssh_ports); [[ -n $p ]] || return 2; ! in_list 22 $p; }
chk_ufw()     { command -v ufw >/dev/null 2>&1 || return 1; ufw_is_active && ufw status verbose 2>/dev/null | grep -q '^Default: *\(deny\|reject\) (incoming)'; }
chk_docker()  { command -v docker >/dev/null 2>&1 || return 2; grep -q '^# BEGIN UFW AND DOCKER$' "${FW_AFTER_RULES:-/etc/ufw/after.rules}" 2>/dev/null; }
chk_f2b()     { command -v fail2ban-client >/dev/null 2>&1 && systemctl is-active --quiet fail2ban 2>/dev/null; }
chk_cs()      { declare -F csx_up >/dev/null || return 1; csx_up && csx_bouncer_up; }
chk_autoup()  { [[ $PM == apt ]] || return 2; sx_autoup_on; }
chk_kernel()  { declare -F h2_kernel_on >/dev/null || return 2; h2_kernel_on; }
chk_2fa()     { declare -F h2_2fa_on >/dev/null || return 2; h2_2fa_on; }
chk_apparmor(){ systemctl is-active --quiet apparmor 2>/dev/null; }
chk_audit()   { systemctl is-active --quiet auditd 2>/dev/null; }
chk_ntp()     { [[ $(timedatectl show -p NTPSynchronized --value 2>/dev/null) == yes ]]; }
chk_alerts()  { declare -F notify_any >/dev/null && notify_any; }
chk_monitor() { systemctl is-enabled --quiet "${MON_TIMER:-server-setup-monitor}.timer" 2>/dev/null; }
chk_backup()  { systemctl is-enabled --quiet "${BK_TIMER:-server-setup-backup}.timer" 2>/dev/null; }
chk_bbr()     { [[ $(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null) == bbr ]]; }
chk_qdisc()   { local q; q=$(sysctl -n net.core.default_qdisc 2>/dev/null); in_list "$q" fq fq_codel cake; }
chk_tfo()     { local v; v=$(sysctl -n net.ipv4.tcp_fastopen 2>/dev/null); [[ $v =~ ^[0-9]+$ ]] && (( v >= 1 )); }
chk_mtu()     { local v; v=$(sysctl -n net.ipv4.tcp_mtu_probing 2>/dev/null); [[ $v =~ ^[0-9]+$ ]] && (( v >= 1 )); }
chk_profile() { [[ -f $TN_SYSCTL ]]; }
chk_cap()     { declare -F pf_cap_on >/dev/null || return 2; pf_cap_on; }
chk_dns()     { declare -F pf_dns_on >/dev/null || return 2; pf_dns_on; }
chk_zram()    { declare -F pf_zram_on >/dev/null || return 2; pf_zram_on; }
chk_trim()    { declare -F pf_trim_on >/dev/null || return 2; pf_trim_on; }

chk_status() {   # fn -> ok | miss | na
  local rc; "$1" >/dev/null 2>&1; rc=$?
  case $rc in 0) echo ok ;; 2) echo na ;; *) echo miss ;; esac
}
chk_score() {   # prints "done total" for core items
  local it g id ti wy wh fn kind st d=0 t=0
  for it in "${CHK_ITEMS[@]}"; do
    IFS='|' read -r g id ti wy wh fn kind <<<"$it"; [[ $kind == core ]] || continue
    st=$(chk_status "$fn"); [[ $st == na ]] && continue
    t=$((t+1)); [[ $st == ok ]] && d=$((d+1))
  done
  printf '%s %s' "$d" "$t"
}
chk_badge() { local d t; read -r d t < <(chk_score); (( t )) || { printf '%s○ n/a' "$GRY"; return; }; (( d * 100 / t >= 80 )) && printf '%s● %s/%s core items' "$GRN" "$d" "$t" || printf '%s● %s/%s core items' "$YEL" "$d" "$t"; }
chk_print() {   # [-v] verbose -> where + why for items that are missing
  local verbose=${1:-0} it g id ti wy wh fn kind st last="" mark
  for it in "${CHK_ITEMS[@]}"; do
    IFS='|' read -r g id ti wy wh fn kind <<<"$it"
    [[ $g != "$last" ]] && { printf '\n  %s%s%s\n' "$BOLD" "$g" "$RST"; last=$g; }
    if [[ $kind == advice ]]; then printf '    %s→%s %s\n' "$CYN" "$RST" "$ti"; (( verbose )) && printf '        %s%s · %s%s\n' "$GRY" "$wy" "$wh" "$RST"; continue; fi
    st=$(chk_status "$fn")
    case $st in ok) mark="${GRN}✔${RST}" ;; na) mark="${GRY}–${RST}" ;; *) [[ $kind == core ]] && mark="${RED}✘${RST}" || mark="${YEL}○${RST}" ;; esac
    printf '    %s %s%s' "$mark" "$ti" "$( [[ $kind == optional ]] && printf '  %s(optional)%s' "$GRY" "$RST" )"; echo
    [[ $st == miss ]] && (( verbose )) && printf '        %s%s%s\n        %sWhere: %s%s\n' "$GRY" "$wy" "$RST" "$GRY" "$wh" "$RST"
  done
}
chk_menu() {
  section "Security & speed checklist"
  info "✔ in place · ✘ missing (core) · ○ missing (optional) · – not applicable here · → advice that no tool can check"
  chk_print 1
  local d t; read -r d t < <(chk_score)
  echo; (( t )) && { dash_bar $(( d * 100 / t )) 30; printf '  Core items  %s  %s%s/%s%s\n' "$DASH_BAR" "$BOLD" "$d" "$t" "$RST"; }
  info "Each missing item shows why it matters and the menu where you switch it on."
  info "Also worth knowing (not installed by this tool): AIDE (file integrity), psad (port-scan detection), unattended reboots for kernel updates."
}
chk_cli() { chk_print 1 | sed 's/\x1b\[[0-9;]*m//g'; local d t; read -r d t < <(chk_score); echo; echo "core: $d/$t"; }
#<<END:tune>>

#<<MODULE:bedolaga>>
# ============================================================
#  BEDOLAGA · bedolaga-bot (Telegram bot for selling Remnawave subscriptions, with web admin)
#
#  The guided install follows the repository's own steps, in this order:
#    1. git clone <repo> and cd into it
#    2. mkdir -p ./logs ./data ./data/backups ./data/referral_qr   (+ ./uploads ./locales, the compose file mounts them)
#       chmod -R 755 ./logs ./data ; chown -R 1000:1000 ...         (the container runs as uid 1000)
#    3. cp .env.example .env   (never overwrites an existing .env)
#    4. fill in .env: guided wizard, or any single key by hand (the file has ~500 keys), or your editor
#    5. docker compose -f docker-compose.local.yml up -d --build    (local compose: Postgres + Redis + bot,
#       attached to the panel's remnawave-network)
#    6. docker compose logs -f
#  Secrets are typed hidden, written to a root-only .env, and never put on a command line.
# ============================================================
BB_CONF="${BB_CONF:-$SS_ETC/bedolaga.conf}"
BB_DEFAULT_DIR="/opt/bedolaga-bot"
BB_DEFAULT_REPO="https://github.com/shoreshvan/Remnawave-Bot.git"
BB_DEFAULT_COMPOSE="docker-compose.local.yml"
BB_BACKUP_DIR="${BB_BACKUP_DIR:-$SS_STATE/bedolaga-backups}"
BB_CONTAINER="remnawave_bot"
BB_DB_CONTAINER="remnawave_bot_db"
bb_cfg()     { cfg_get "$BB_CONF" "$1" "${2:-}"; }
bb_dir()     { local d; d=$(bb_cfg dir); printf '%s' "${d:-$BB_DEFAULT_DIR}"; }
bb_repo()    { local d; d=$(bb_cfg repo); printf '%s' "${d:-$BB_DEFAULT_REPO}"; }
bb_compose() { local d; d=$(bb_cfg compose); printf '%s' "${d:-$BB_DEFAULT_COMPOSE}"; }
bb_envf()    { printf '%s' "${BB_ENVF_OVR:-$(bb_dir)/.env}"; }
bb_envx()    { printf '%s/.env.example' "$(bb_dir)"; }

register_module_bedolaga() {
  register_task "Manage" bedolaga "bedolaga-bot" "Clone, prepare folders, fill .env, start with docker compose;Every .env key by hand, with search and backups;Update, logs, webhook check, backup, remove" bb_menu bb_badge 0
  register_cli --bedolaga bb_cli_status "bedolaga-bot status"
}
bb_installed() { [[ -d $(bb_dir)/.git && -f $(bb_envx) ]]; }
bb_state() { docker inspect -f '{{.State.Status}}' "$BB_CONTAINER" 2>/dev/null; }
bb_badge() {
  bb_installed || { printf '%s○ not installed' "$GRY"; return; }
  case $(bb_state) in
    running) printf '%s● running' "$GRN" ;;
    "")      printf '%s○ installed, not started' "$YEL" ;;
    *)       printf '%s● %s' "$YEL" "$(bb_state)" ;;
  esac
}
bb_need() { bb_installed && return 0; warn "bedolaga-bot is not installed. Use \"Install (guided)\" first."; return 1; }
bb_menu() {
  sub_menu "Manage › bedolaga-bot" \
    "Status|Containers, web API, missing settings, version|bb_status" \
    "Install (guided)|Clone, folders and permissions, .env, start|bb_install" \
    "Settings wizard|Token, admins, webhook, web API, panel connection|bb_configure" \
    "Edit .env by hand|Any key: set, search, disable, reset, editor, restore|bb_env_menu" \
    "Start · stop · restart|Rebuild with docker-compose.local.yml, apply .env changes, stop, down|bb_ctl_menu" \
    "Logs|Follow live or show the last lines|bb_logs_menu" \
    "Cabinet (web)|Build the web cabinet from source, Nginx site, bot settings|bc_menu|bc_badge" \
    "Update|git pull and rebuild, with a copy of .env first|bb_update" \
    "Webhook & reverse proxy|Telegram's view of the webhook, Nginx block, local test|bb_webhook_menu" \
    "Backup|.env, data folder and a database dump|bb_backup" \
    "Remove|Stop the containers; the database is kept unless you say so|bb_remove"
}

# ---------- docker compose helpers ----------
bb_dc() { ( cd "$(bb_dir)" && docker compose -f "$(bb_compose)" "$@" ); }
bb_docker_ok() { command -v docker >/dev/null 2>&1 && docker compose version >/dev/null 2>&1; }
bb_prereq() {
  if ! bb_docker_ok; then
    warn "Docker with the compose plugin is not installed."
    confirm "Install Docker now?" 1 || return 1
    task_docker || return 1
    bb_docker_ok || { err "Docker is still not usable."; return 1; }
  fi
  command -v git >/dev/null 2>&1 && return 0
  need_debian_family "Installing git" || return 1
  pm_install git >>"$LOG" 2>&1 && command -v git >/dev/null 2>&1
}

# ---------- validation ----------
bb_dir_ok()  { [[ $1 =~ ^/[A-Za-z0-9_./-]+$ && $1 != *..* && $1 != / && $1 != /etc* && $1 != /usr* && $1 != /bin* && $1 != /boot* && $1 != /root ]]; }
bb_repo_ok() { [[ $1 =~ ^https://[A-Za-z0-9.-]+(:[0-9]+)?/[A-Za-z0-9._/-]+$ ]]; }
bb_key_ok()  { [[ $1 =~ ^[A-Z][A-Z0-9_]{0,80}$ ]]; }
bb_val_ok()  { [[ ${#1} -le 2000 && $1 != *$'\n'* && $1 != *$'\r'* ]]; }
bb_token_ok(){ [[ $1 =~ ^[0-9]{6,12}:[A-Za-z0-9_-]{30,}$ ]]; }
bb_ids_ok()  { [[ $1 =~ ^[0-9]+(,[0-9]+)*$ ]]; }
bb_url_ok()  { [[ $1 =~ ^https?://[A-Za-z0-9.-]+(:[0-9]+)?(/[A-Za-z0-9._~%/-]*)?$ ]]; }
bb_hook_url_ok() { [[ $1 =~ ^https://[A-Za-z0-9.-]+(:[0-9]+)?$ ]]; }
bb_path_ok() { [[ $1 =~ ^/[A-Za-z0-9_/-]*$ ]]; }
bb_secret_ok() { [[ $1 =~ ^[A-Za-z0-9_-]{16,256}$ ]]; }
bb_port_ok() { [[ $1 =~ ^[0-9]{1,5}$ ]] && (( 10#$1 >= 1024 && 10#$1 <= 65535 )); }
bb_origins_ok() { [[ $1 == '*' ]] || { local o; for o in ${1//,/ }; do bb_hook_url_ok "$o" || bb_url_ok "$o" || return 1; done; [[ -n $1 ]]; }; }
bb_is_secret() { [[ $1 =~ (TOKEN|SECRET|PASSWORD|PASSPHRASE|API_KEY|_KEY$|^DATABASE_URL$) ]]; }
bb_mask() {   # key value -> printable
  local v=$2
  [[ -z $v ]] && { printf '(empty)'; return; }
  if bb_is_secret "$1"; then printf '%s… (%s chars)' "${v:0:3}" "${#v}"; else printf '%s' "$v"; fi
}

# ---------- .env read / write ----------
bb_env_get() {   # key [file] -> value of the last active assignment, quotes and trailing comment removed
  local f=${2:-$(bb_envf)} line v
  [[ -f $f ]] && bb_key_ok "$1" || return 1
  line=$(grep -E "^${1}=" "$f" | tail -n 1) || return 1
  v=${line#*=}
  case $v in
    \"*) v=${v#\"}; v=${v%%\"*} ;;
    \'*) v=${v#\'}; v=${v%%\'*} ;;
    *)   v=${v%%[[:space:]]#*}; v=${v%"${v##*[![:space:]]}"} ;;
  esac
  printf '%s' "$v"
}
bb_env_has() { grep -qE "^${1}=" "$(bb_envf)" 2>/dev/null; }
bb_env_quote() {   # value -> the text to put after KEY=   (compose env_file rules)
  local v=$1
  if [[ -z $v || $v =~ ^[A-Za-z0-9_@%+=:,./-]+$ ]]; then printf '%s' "$v"
  elif [[ $v != *"'"* ]]; then printf "'%s'" "$v"
  elif [[ $v != *'"'* && $v != *'$'* && $v != *'\'* && $v != *'`'* ]]; then printf '"%s"' "$v"
  else return 1; fi
}
bb_env_backup() {
  local f; f=$(bb_envf); [[ -f $f ]] || return 1
  local n="$f.bak-$(date +%Y%m%d-%H%M%S)" i=1
  while [[ -e $n ]]; do n="$f.bak-$(date +%Y%m%d-%H%M%S)-$i"; i=$((i+1)); done
  cp -p "$f" "$n" || return 1
  ls -1t "$f".bak-* 2>/dev/null | tail -n +11 | xargs -r rm -f
}
bb_env_write() {   # tmpfile -> replaces .env keeping its mode
  local f; f=$(bb_envf)
  chmod --reference="$f" "$1" 2>/dev/null || chmod 600 "$1"
  mv -f "$1" "$f"
}
bb_env_set() {   # key value -> 0 ok, 1 io error, 2 invalid
  bb_key_ok "$1" && bb_val_ok "$2" || return 2
  local f q tmp; f=$(bb_envf); [[ -f $f ]] || return 1
  q=$(bb_env_quote "$2") || return 2
  tmp=$(mktemp "$f.XXXXXX") || return 1
  K=$1 Q=$q awk '
    { L[NR] = $0 }
    END {
      k = ENVIRON["K"]; q = ENVIRON["Q"]; act = 0; com = 0
      for (i = 1; i <= NR; i++) {
        if (L[i] ~ ("^" k "=")) { if (!act) act = i; else drop[i] = 1 }
        else if (!com && L[i] ~ ("^#[ \t]*" k "=")) com = i
      }
      for (i = 1; i <= NR; i++) {
        if (drop[i]) continue
        if (i == act) { print k "=" q; continue }
        print L[i]
        if (!act && i == com) print k "=" q
      }
      if (!act && !com) print k "=" q
    }' "$f" > "$tmp" || { rm -f "$tmp"; return 1; }
  bb_env_write "$tmp" || return 1
  [[ $(bb_env_get "$1") == "$2" ]]
}
bb_env_disable() {   # key -> comments the active line(s) out (the key falls back to the default)
  bb_key_ok "$1" || return 2
  bb_env_has "$1" || return 3
  local f tmp; f=$(bb_envf); tmp=$(mktemp "$f.XXXXXX") || return 1
  K=$1 awk '{ if ($0 ~ ("^" ENVIRON["K"] "=")) print "# " $0; else print }' "$f" > "$tmp" || { rm -f "$tmp"; return 1; }
  bb_env_write "$tmp"
}
bb_env_reset() {   # key -> value from .env.example, or disabled when the example only has it commented
  bb_key_ok "$1" || return 2
  local x=$(bb_envx)
  if grep -qE "^$1=" "$x" 2>/dev/null; then bb_env_set "$1" "$(bb_env_get "$1" "$x")"
  else bb_env_disable "$1"; local rc=$?; (( rc == 3 )) && return 0; return $rc; fi
}
bb_env_active() { grep -E '^[A-Z][A-Z0-9_]*=' "$(bb_envf)" 2>/dev/null; }
bb_env_search() {   # word -> matching lines of .env.example with the comment line above
  local re='^[A-Za-z0-9_ .-]+$'
  [[ -n $1 && $1 =~ $re ]] || return 2
  local out; out=$(grep -n -i -B1 -- "$1" "$(bb_envx)" | grep -vE '^--$' | cut -c1-200)
  [[ -n $out ]] || return 1
  printf '%s\n' "$out"
}

# ---------- install ----------
bb_clone() {
  local d r; d=$(bb_dir); r=$(bb_repo)
  if [[ -d $d/.git ]]; then echo "already cloned: $d"; return 0; fi
  if [[ -e $d ]] && [[ -n $(ls -A "$d" 2>/dev/null) ]]; then echo "$d exists and is not empty"; return 1; fi
  mkdir -p "$(dirname "$d")" && git clone "$r" "$d"
}
bb_prepare_dirs() {
  local d; d=$(bb_dir); cd "$d" || return 1
  mkdir -p ./logs ./data ./data/backups ./data/referral_qr ./uploads ./locales || return 1
  chmod -R 755 ./logs ./data || return 1
  chown -R 1000:1000 ./logs ./data ./uploads ./locales
}
bb_make_env() {
  local d; d=$(bb_dir); cd "$d" || return 1
  [[ -f .env.example ]] || { echo ".env.example is missing in $d"; return 1; }
  if [[ -f .env ]]; then echo ".env already exists, kept"; chmod 600 .env; return 0; fi
  cp .env.example .env && chmod 600 .env
}
bb_install() {
  section "Install bedolaga-bot"
  info "Steps: clone → create folders and permissions → .env → fill it in → docker compose up → logs."
  bb_prereq || return 1
  local d r; d=$(bb_dir); r=$(bb_repo)
  ask_line "Install folder [$d]"; [[ -n $REPLY_LINE ]] && d=${REPLY_LINE// /}
  bb_dir_ok "$d" || { err "That folder is not allowed. Use a path like /opt/bedolaga-bot."; return 1; }
  ask_line "Repository [$r]"; [[ -n $REPLY_LINE ]] && r=${REPLY_LINE// /}
  bb_repo_ok "$r" || { err "Not a valid https:// repository URL."; return 1; }
  confirm "Clone $r into $d?" 1 || { info "Cancelled."; return 0; }
  ss_dirs; cfg_set "$BB_CONF" dir "$d"; cfg_set "$BB_CONF" repo "$r"
  steps_begin 3
  run "Cloning the repository"                  bb_clone        || { finish 1; return 1; }
  run "Creating folders and setting permissions" bb_prepare_dirs || { finish 1; return 1; }
  run "Creating .env from .env.example"         bb_make_env     || { finish 1; return 1; }
  finish 0
  [[ -f $d/$(bb_compose) ]] || { err "$(bb_compose) is missing in the repository; set another compose file in the Start menu."; return 1; }
  echo
  info "Now the settings. You can skip the wizard and edit .env later (Edit .env by hand)."
  confirm "Fill in the settings now?" 1 && bb_configure
  echo
  if bb_ready_to_start; then confirm "Start the bot now (docker compose -f $(bb_compose) up -d --build)?" 1 && { bb_up && bb_after_start; }
  else warn "Some required settings are still missing (see Status). Start it from Start · stop · restart when they are set."; fi
}
bb_after_start() {
  info "Follow the logs with: Manage › bedolaga-bot › Logs   (or: cd $(bb_dir) && docker compose -f $(bb_compose) logs -f)"
  confirm "Show the logs now?" 1 && bb_follow
  return 0
}

# ---------- settings wizard ----------
bb_ask() {   # key label validator [secret] -> sets BB_ANS ("" = keep); returns 1 to skip
  local key=$1 label=$2 val=$3 secret=${4:-0} cur ans
  cur=$(bb_env_get "$key"); BB_ANS=""
  while :; do
    if (( secret )); then
      ask_secret "$label${cur:+ [Enter keeps the current value]}"; ans=$REPLY_SECRET
    else
      ask_line "$label${cur:+ [$cur]}"; ans=$REPLY_LINE; ans=${ans// /}
    fi
    [[ -n $ans ]] || return 0
    if "$val" "$ans"; then BB_ANS=$ans; return 0; fi
    err "That value is not valid for $key."
    confirm "Try again?" 1 || return 0
  done
}
bb_put() {   # key value label
  [[ -n $2 ]] || return 0
  bb_env_set "$1" "$2"; case $? in 0) ok "$1 saved" ;; 2) err "$1: value rejected" ;; *) err "$1: could not write .env" ;; esac
}
bb_configure() {
  section "bedolaga-bot settings"
  bb_need || return 1
  [[ -f $(bb_envf) ]] || { err ".env does not exist yet. Run the guided install."; return 1; }
  info "Press Enter to keep the current value. Secrets are typed hidden. Every change goes into $(bb_envf) after a backup."
  bb_env_backup >/dev/null
  local mode cur
  echo; printf '  %sTelegram%s\n' "$BOLD" "$RST"
  bb_ask BOT_TOKEN "Bot token from @BotFather" bb_token_ok 1; bb_put BOT_TOKEN "$BB_ANS"
  bb_ask ADMIN_IDS "Admin Telegram IDs (comma separated, e.g. 123456789,987654321)" bb_ids_ok; bb_put ADMIN_IDS "${BB_ANS//[[:space:]]/}"
  echo; printf '  %sHow the bot receives updates%s\n' "$BOLD" "$RST"
  local -a mi=("webhook" "polling") md=("Telegram calls your domain (needs a public https URL and a reverse proxy)" "The bot asks Telegram for updates (no domain needed)")
  cur=$(bb_env_get BOT_RUN_MODE); cur=${cur%%[[:space:]]*}
  choose "Run mode (now: ${cur:-unset})" mi md 0
  mode=${mi[$MENU_SEL]}; bb_put BOT_RUN_MODE "$mode"
  if [[ $mode == webhook ]]; then
    bb_ask WEBHOOK_URL "Public webhook address, https only, no path (e.g. https://hooks.example.com)" bb_hook_url_ok; bb_put WEBHOOK_URL "$BB_ANS"
    bb_ask WEBHOOK_PATH "Webhook path [/webhook]" bb_path_ok; bb_put WEBHOOK_PATH "$BB_ANS"
    [[ -n $(bb_env_get WEBHOOK_PATH) ]] || bb_put WEBHOOK_PATH /webhook
    if [[ -z $(bb_env_get WEBHOOK_SECRET_TOKEN) ]] || confirm "Create a new random webhook secret token?" 0; then
      bb_put WEBHOOK_SECRET_TOKEN "$(rand_hex 24)"
    fi
  fi
  echo; printf '  %sWeb API (also serves the webhook)%s\n' "$BOLD" "$RST"
  local -a ei=("true" "false") ed=("Needed for webhook mode, the mini app and the admin panel" "Off")
  choose "WEB_API_ENABLED (now: $(bb_env_get WEB_API_ENABLED))" ei ed 0
  bb_put WEB_API_ENABLED "${ei[$MENU_SEL]}"
  if [[ ${ei[$MENU_SEL]} == true ]]; then
    bb_ask WEB_API_PORT "Web API port, 1024-65535 [8080]" bb_port_ok; bb_put WEB_API_PORT "$BB_ANS"
    bb_ask WEB_API_ALLOWED_ORIGINS "Allowed origins (comma separated https URLs, or *)" bb_origins_ok; bb_put WEB_API_ALLOWED_ORIGINS "$BB_ANS"
    if [[ -z $(bb_env_get WEB_API_DEFAULT_TOKEN) ]] || confirm "Create a new random web API token?" 0; then
      bb_put WEB_API_DEFAULT_TOKEN "$(rand_hex 24)"
    fi
    [[ $(bb_env_get WEB_API_BIND) == 0.0.0.0 ]] && warn "WEB_API_BIND is 0.0.0.0: Docker publishes the port to the internet and UFW does NOT block it. Keep 127.0.0.1 and use the reverse proxy."
  fi
  echo; printf '  %sRemnawave panel%s\n' "$BOLD" "$RST"
  bb_ask REMNAWAVE_API_URL "Panel address (e.g. https://panel.example.com)" bb_url_ok; bb_put REMNAWAVE_API_URL "$BB_ANS"
  bb_ask REMNAWAVE_API_KEY "Panel API token (Panel › Settings › API tokens)" bb_secret_ok 1; bb_put REMNAWAVE_API_KEY "$BB_ANS"
  echo; bb_summary
  bb_issues
}
bb_summary() {
  local k v; printf '  %sCurrent values%s\n' "$BOLD" "$RST"
  for k in BOT_TOKEN ADMIN_IDS BOT_RUN_MODE WEBHOOK_URL WEBHOOK_PATH WEBHOOK_SECRET_TOKEN WEB_API_ENABLED WEB_API_PORT WEB_API_BIND WEB_API_ALLOWED_ORIGINS WEB_API_DEFAULT_TOKEN REMNAWAVE_API_URL REMNAWAVE_API_KEY; do
    v=$(bb_env_get "$k"); printf '    %-26s %s\n' "$k" "$(bb_mask "$k" "$v")"
  done
}
bb_issues() {   # prints problems; rc 0 = none
  local n=0 m v
  v=$(bb_env_get BOT_TOKEN);  bb_token_ok "$v" || { warn "BOT_TOKEN is not set"; n=$((n+1)); }
  v=$(bb_env_get ADMIN_IDS);  bb_ids_ok "$v"   || { warn "ADMIN_IDS is not set"; n=$((n+1)); }
  v=$(bb_env_get REMNAWAVE_API_URL); { [[ -n $v && $v != *panel.example.com* ]] && bb_url_ok "$v"; } || { warn "REMNAWAVE_API_URL is still the example"; n=$((n+1)); }
  v=$(bb_env_get REMNAWAVE_API_KEY); { [[ -n $v && $v != your_api_key_here ]]; } || { warn "REMNAWAVE_API_KEY is not set"; n=$((n+1)); }
  m=$(bb_env_get BOT_RUN_MODE); m=${m%%[[:space:]]*}
  if [[ $m == webhook ]]; then
    v=$(bb_env_get WEBHOOK_URL); bb_hook_url_ok "$v" || { warn "BOT_RUN_MODE=webhook but WEBHOOK_URL is not a valid https address"; n=$((n+1)); }
    [[ $(bb_env_get WEB_API_ENABLED) == true ]] || { warn "Webhook mode needs WEB_API_ENABLED=true"; n=$((n+1)); }
    [[ -n $(bb_env_get WEBHOOK_SECRET_TOKEN) ]] || { warn "WEBHOOK_SECRET_TOKEN is empty (anyone could post fake updates)"; n=$((n+1)); }
  fi
  [[ $(bb_env_get WEB_API_ENABLED) == true && -z $(bb_env_get WEB_API_DEFAULT_TOKEN) ]] && { warn "WEB_API_DEFAULT_TOKEN is empty"; n=$((n+1)); }
  [[ $(bb_env_get WEB_API_BIND) == 0.0.0.0 ]] && { warn "WEB_API_BIND=0.0.0.0 publishes the port to the internet; UFW cannot block it"; n=$((n+1)); }
  (( n == 0 )) && { ok "No missing or risky settings found."; return 0; }
  return 1
}
bb_ready_to_start() { bb_issues >/dev/null 2>&1; }

# ---------- .env by hand ----------
bb_env_menu() {
  section "bedolaga-bot .env"
  bb_need || return 1
  [[ -f $(bb_envf) ]] || { err ".env does not exist yet. Run the guided install."; return 1; }
  info "$(bb_envf): $(bb_env_active | wc -l) active keys. The example file lists about $(grep -cE '^#?[[:space:]]*[A-Z][A-Z0-9_]*=' "$(bb_envx)") keys."
  local -a items=("Set a key" "Search the example file" "Show active keys" "Disable a key" "Reset a key to the example" "Open in an editor" "Restore a backup" "Back")
  local -a descs=("Type the key and its value" "Find a key by a word, with the comment above it" "Everything that is set now (secrets masked)" "Comment it out so the default applies" "Take the value from .env.example" "nano, or vi when nano is missing; checked afterwards" "Go back to an earlier copy of .env" "Return")
  choose "What do you want to do?" items descs 0
  local k v rc
  case $MENU_SEL in
    0) ask_line "Key (e.g. SUPPORT_USERNAME)"; k=${REPLY_LINE// /}; k=${k^^}
       bb_key_ok "$k" || { err "A key is capital letters, digits and _."; return 1; }
       if ! bb_env_has "$k" && ! grep -qE "^#?[[:space:]]*$k=" "$(bb_envx)"; then warn "$k is not in .env.example; the bot may ignore it."; confirm "Set it anyway?" 0 || return 0; fi
       info "Now: $(bb_mask "$k" "$(bb_env_get "$k")")"
       if bb_is_secret "$k"; then ask_secret "New value for $k"; v=$REPLY_SECRET; else ask_line "New value for $k"; v=$REPLY_LINE; fi
       [[ -n $v ]] || { info "Kept."; return 0; }
       bb_env_backup >/dev/null; bb_env_set "$k" "$v"; rc=$?
       case $rc in 0) ok "$k saved." ;; 2) err "That value cannot be written safely (quotes, \$ or line breaks)." ; return 1 ;; *) err "Could not write .env."; return 1 ;; esac
       info "Apply it with: Start · stop · restart › Apply .env changes (a plain restart does not re-read .env)." ;;
    1) ask_line "Word to search for"; v=$REPLY_LINE
       k=$(bb_env_search "$v"); rc=$?
       case $rc in 0) printf '%s\n' "$k" | sed 's/^/    /' ;; 1) info "Nothing found." ;; *) err "Use letters, digits, space . _ -"; return 1 ;; esac ;;
    2) bb_env_active | while IFS= read -r l; do k=${l%%=*}; printf '    %-34s %s\n' "$k" "$(bb_mask "$k" "$(bb_env_get "$k")")"; done ;;
    3) ask_line "Key to disable"; k=${REPLY_LINE// /}; k=${k^^}; bb_env_backup >/dev/null
       bb_env_disable "$k"; case $? in 0) ok "$k disabled (commented out)." ;; 3) info "$k is not active." ;; *) err "Invalid key."; return 1 ;; esac ;;
    4) ask_line "Key to reset"; k=${REPLY_LINE// /}; k=${k^^}; bb_env_backup >/dev/null
       bb_env_reset "$k" && ok "$k reset." || { err "Could not reset $k."; return 1; } ;;
    5) bb_edit ;;
    6) bb_restore ;;
  esac
}
bb_edit() {
  local ed; for ed in "${EDITOR:-}" nano vi; do [[ -n $ed ]] && command -v "$ed" >/dev/null 2>&1 && break; ed=""; done
  [[ -n $ed ]] || { err "No editor found (nano or vi)."; return 1; }
  bb_env_backup >/dev/null
  "$ed" "$(bb_envf)"
  chmod 600 "$(bb_envf)"
  local bad; bad=$(grep -nvE '^([A-Z][A-Z0-9_]*=.*|[[:space:]]*#.*|[[:space:]]*)$' "$(bb_envf)" | head -n 5)
  if [[ -n $bad ]]; then warn "These lines are not KEY=value or comments; compose may refuse the file:"; printf '    %s\n' "$bad"; return 1; fi
  ok ".env looks valid."; bb_issues
}
bb_restore() {
  local -a files=(); mapfile -t files < <(ls -1t "$(bb_envf)".bak-* 2>/dev/null | head -n 10)
  (( ${#files[@]} )) || { info "No backups of .env yet."; return 0; }
  local -a items=() descs=(); local f
  for f in "${files[@]}"; do items+=("${f##*.bak-}"); descs+=("Restore this copy"); done
  items+=("Back"); descs+=("Return")
  choose "Which copy?" items descs 0
  (( MENU_SEL < ${#files[@]} )) || return 0
  confirm "Replace the current .env with the copy from ${items[$MENU_SEL]}? The current one is saved first." 0 || return 0
  local keep; keep=$(mktemp "$(bb_envf).XXXXXX") || return 1
  cp -p "${files[$MENU_SEL]}" "$keep" || { rm -f "$keep"; return 1; }
  bb_env_backup >/dev/null; bb_env_write "$keep" && ok "Restored."
}

# ---------- run / stop / logs ----------
bb_up() {
  bb_docker_ok || { err "Docker is not available."; return 1; }
  [[ -f $(bb_dir)/$(bb_compose) ]] || { err "$(bb_compose) not found in $(bb_dir)."; return 1; }
  steps_begin 1
  run "docker compose -f $(bb_compose) up -d --build" bb_dc up -d --build; local rc=$?
  finish $rc
  (( rc == 0 )) && { sleep "${BB_WAIT:-3}"; ok "Container state: $(bb_state | sed 's/^$/not found/')"; }
  return $rc
}
bb_ctl_menu() {
  section "bedolaga-bot start · stop"
  bb_need || return 1
  local -a items=("Build and start" "Restart" "Apply .env changes" "Stop" "Down (remove containers, keep data)" "Compose file" "Back")
  local -a descs=("docker compose -f $(bb_compose) up -d --build" "docker compose restart (does NOT re-read .env)" "Recreate the bot container so it reads .env again" "Stop without removing" "docker compose down; volumes stay" "Now: $(bb_compose)  (docker-compose.local.yml or docker-compose.yml)" "Return")
  choose "What do you want to do?" items descs 0
  local f
  case $MENU_SEL in
    0) bb_up && bb_after_start ;;
    1) steps_begin 1; run "Restarting" bb_dc restart; finish $? ;;
    2) bb_apply ;;
    3) steps_begin 1; run "Stopping" bb_dc stop; finish $? ;;
    4) confirm "Remove the containers? The database and files are kept." 0 || return 0; steps_begin 1; run "Removing the containers" bb_dc down; finish $? ;;
    5) ask_line "Compose file name in $(bb_dir) [$(bb_compose)]"; f=${REPLY_LINE// /}; [[ -n $f ]] || return 0
       [[ $f =~ ^docker-compose[A-Za-z0-9._-]*\.ya?ml$ && -f $(bb_dir)/$f ]] || { err "That file is not in $(bb_dir)."; return 1; }
       cfg_set "$BB_CONF" compose "$f"; ok "Using $f." ;;
  esac
}
bb_apply() {   # compose reads env_file only when a container is created, so "restart" would keep the old values
  bb_docker_ok || { err "Docker is not available."; return 1; }
  steps_begin 1
  run "Recreating the bot container (docker compose up -d --force-recreate bot)" bb_dc up -d --force-recreate bot; local rc=$?
  finish $rc
  (( rc == 0 )) && { sleep "${BB_WAIT:-3}"; ok "Container state: $(bb_state | sed 's/^$/not found/')"; }
  return $rc
}
bb_follow() {
  printf '\n  %sFollowing logs, press Ctrl+C to stop and return to the menu.%s\n\n' "$GRY" "$RST"
  trap ':' INT
  bb_dc logs -f -t --tail 100
  trap on_int INT
}
bb_logs_menu() {
  section "bedolaga-bot logs"
  bb_need || return 1
  local -a items=("Follow live" "Last 200 lines" "Bot only, last 200" "Back") descs=("docker compose logs -f" "All services" "Just the bot container" "Return")
  choose "What do you want to do?" items descs 0
  local tmp
  case $MENU_SEL in
    0) bb_follow ;;
    1) tmp=$(mktemp); bb_dc logs --no-color --tail 200 > "$tmp" 2>&1; ui_view_file "bedolaga-bot logs" "$tmp"; rm -f "$tmp" ;;
    2) tmp=$(mktemp); bb_dc logs --no-color --tail 200 bot > "$tmp" 2>&1; ui_view_file "bedolaga-bot logs (bot)" "$tmp"; rm -f "$tmp" ;;
  esac
}

# ---------- status ----------
bb_status() {
  section "bedolaga-bot status"
  bb_need || return 1
  local d; d=$(bb_dir)
  printf '  Folder    %s\n  Compose   %s\n  Repo      %s\n' "$d" "$(bb_compose)" "$(git -C "$d" remote get-url origin 2>/dev/null)"
  printf '  Version   %s (%s)\n' "$(git -C "$d" describe --tags --always 2>/dev/null)" "$(git -C "$d" log -1 --format=%cs 2>/dev/null)"
  echo
  if bb_docker_ok; then bb_dc ps -a 2>&1 | sed 's/^/    /' | head -n 12; else warn "Docker is not available."; fi
  echo
  bb_health
  echo
  bb_issues
}
bb_health() {   # asks the web API on this machine (the compose file binds it to 127.0.0.1)
  local port tok bind code
  [[ $(bb_env_get WEB_API_ENABLED) == true ]] || { info "Web API is off (WEB_API_ENABLED is not true)."; return 0; }
  port=$(bb_env_get WEB_API_PORT); port=${port:-8080}; tok=$(bb_env_get WEB_API_DEFAULT_TOKEN); bind=$(bb_env_get WEB_API_BIND); bind=${bind:-127.0.0.1}
  [[ $bind == 0.0.0.0 ]] && bind=127.0.0.1
  code=$(printf 'header = "X-API-Key: %s"\n' "$tok" | curl -K - -sS -m 6 -o /dev/null -w '%{http_code}' "http://$bind:$port/health" 2>/dev/null)
  case $code in 200) ok "Web API answers on $bind:$port (/health 200)." ;; 000|"") err "Web API does not answer on $bind:$port. Is the bot running? See the logs." ;; *) warn "Web API answered HTTP $code on $bind:$port." ;; esac
}
bb_cli_status() { bb_status 2>&1 | sed 's/\x1b\[[0-9;]*m//g'; }

# ---------- update ----------
bb_pg_note() {   # the repo's compose refuses to start on a PostgreSQL 15 volume without make pg-upgrade
  local v; v=$(docker volume ls -q 2>/dev/null)
  grep -qE '(^|_)postgres_data$' <<<"$v" && ! grep -qE '(^|_)postgres18_data$' <<<"$v" || return 0
  warn "An old PostgreSQL 15 volume was found and no PostgreSQL 18 volume. Before starting the new version run:"
  printf '    cd %s && make pg-upgrade\n' "$(bb_dir)"
  return 1
}
bb_update() {
  section "Update bedolaga-bot"
  bb_need || return 1
  local d n; d=$(bb_dir)
  git -C "$d" fetch --quiet origin >>"$LOG" 2>&1 || { err "git fetch failed (see $LOG)."; return 1; }
  n=$(git -C "$d" rev-list --count 'HEAD..@{u}' 2>/dev/null || echo 0)
  if [[ ${n:-0} == 0 ]]; then ok "Already up to date ($(git -C "$d" describe --tags --always))."; return 0; fi
  info "$n new commit(s):"; git -C "$d" log --oneline 'HEAD..@{u}' | head -n 15 | sed 's/^/    /'
  git -C "$d" diff --quiet HEAD -- 2>/dev/null || warn "Tracked files were changed locally; the update may refuse. Your .env is not tracked, so it is safe."
  bb_pg_note || { confirm "Continue anyway?" 0 || return 0; }
  confirm "Update now (git pull, then rebuild)? A copy of .env is made first." 1 || { info "Cancelled."; return 0; }
  bb_env_backup >/dev/null
  steps_begin 2
  run "git pull --ff-only" git -C "$d" pull --ff-only || { finish 1; err "The pull failed. Local changes or a diverged branch? Nothing was rebuilt."; return 1; }
  run "Rebuilding and restarting" bb_dc up -d --build || { finish 1; return 1; }
  finish 0
  ok "Now at $(git -C "$d" describe --tags --always). Check the logs for migration messages."
}

# ---------- webhook & reverse proxy ----------
bb_tg_call() {   # method -> JSON (the token travels through curl's stdin config, not the command line)
  local tok; tok=$(bb_env_get BOT_TOKEN); bb_token_ok "$tok" || return 1
  printf 'url = "https://api.telegram.org/bot%s/%s"\n' "$tok" "$1" | curl -K - -sS -m 15 2>/dev/null
}
bb_webhook_info() {
  local j; j=$(bb_tg_call getWebhookInfo) || { err "BOT_TOKEN is not set or invalid."; return 1; }
  [[ -n $j ]] || { err "Telegram did not answer (network, or a blocked api.telegram.org)."; return 1; }
  grep -q '"ok":true' <<<"$j" || { err "Telegram refused the request (wrong token?)."; return 1; }
  local u p e
  u=$(sed -n 's/.*"url":"\([^"]*\)".*/\1/p' <<<"$j"); p=$(sed -n 's/.*"pending_update_count":\([0-9]*\).*/\1/p' <<<"$j"); e=$(sed -n 's/.*"last_error_message":"\([^"]*\)".*/\1/p' <<<"$j")
  printf '  Webhook URL      %s\n  Pending updates  %s\n  Last error       %s\n' "${u:-(none registered)}" "${p:-0}" "${e:-none}"
  local want m; m=$(bb_env_get BOT_RUN_MODE); m=${m%%[[:space:]]*}
  want="$(bb_env_get WEBHOOK_URL)$(bb_env_get WEBHOOK_PATH)"
  if [[ $m == webhook ]]; then
    [[ -z $u ]] && warn "Webhook mode, but Telegram has no webhook registered. The bot registers it when it starts: check the logs."
    [[ -n $u && $u != "$want" ]] && warn "Telegram has $u but .env says $want."
    [[ -n $e ]] && warn "Telegram could not deliver: $e (usually the reverse proxy or the certificate)."
  fi
  return 0
}
bb_proxy_block() {
  local host port path
  host=$(bb_env_get WEBHOOK_URL); host=${host#https://}; host=${host%%:*}; host=${host:-hooks.example.com}
  port=$(bb_env_get WEB_API_PORT); port=${port:-8080}
  cat <<EOF
    # Add to the Nginx that already runs for the panel (it is on the same Docker network as the bot):
    server {
        server_name ${host};
        listen 443 ssl;
        listen [::]:443 ssl;
        http2 on;

        location / {
            proxy_http_version 1.1;
            proxy_pass http://${BB_CONTAINER}:${port};
            proxy_set_header Host \$host;
            proxy_set_header X-Real-IP \$remote_addr;
            proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
            proxy_set_header X-Forwarded-Proto \$scheme;
        }
        # + the same ssl_certificate lines as your other server blocks, with a certificate for ${host}
    }
EOF
}
bb_webhook_menu() {
  section "bedolaga-bot webhook & reverse proxy"
  bb_need || return 1
  local -a items=("What Telegram sees" "Nginx block to copy" "Create the Nginx site for me" "Test the local web API" "Back")
  local -a descs=("getWebhookInfo: registered URL, pending updates, last error" "A server block for your webhook domain" "Certificate + server block in the panel's Nginx, tested before it goes live" "/health on 127.0.0.1" "Return")
  choose "What do you want to do?" items descs 0
  case $MENU_SEL in
    0) bb_webhook_info ;;
    1) bb_proxy_block
       info "The bot's port is published on 127.0.0.1 only. The panel's Nginx reaches it as ${BB_CONTAINER}:PORT through the shared remnawave-network (the local compose file attaches the bot to it)."
       info "Issue a certificate for the webhook domain first (Remnawave › Domains & SSL); the domain's DNS must point to this server." ;;
    2) bc_hooks_site ;;
    3) bb_health ;;
  esac
}

# ---------- backup / remove ----------
bb_db_dump() {   # file
  local u db; u=$(bb_env_get POSTGRES_USER); u=${u:-remnawave_user}; db=$(bb_env_get POSTGRES_DB); db=${db:-remnawave_bot}
  docker exec "$BB_DB_CONTAINER" pg_dump -U "$u" "$db" 2>>"$LOG" | gzip > "$1" && [[ -s $1 ]] && (( ${PIPESTATUS[0]} == 0 ))
}
bb_backup() {
  section "bedolaga-bot backup"
  bb_need || return 1
  local ts out dump d; ts=$(date +%Y%m%d-%H%M%S); d=$(bb_dir)
  mkdir -p "$BB_BACKUP_DIR" && chmod 700 "$BB_BACKUP_DIR"
  out="$BB_BACKUP_DIR/bedolaga-files-$ts.tar.gz"; dump="$BB_BACKUP_DIR/bedolaga-db-$ts.sql.gz"
  ( umask 077; tar -czf "$out" -C "$d" .env data uploads locales 2>>"$LOG" ) && ok "Files: $out" || { err "tar failed (see $LOG)."; return 1; }
  if [[ $(bb_state) == running || -n $(docker ps -q -f "name=$BB_DB_CONTAINER" 2>/dev/null) ]]; then
    ( umask 077; bb_db_dump "$dump" ) && ok "Database: $dump" || { rm -f "$dump"; warn "Database dump failed (see $LOG)."; }
  else warn "The database container is not running; only files were saved."; fi
  info "The archive contains .env with your tokens: keep it private. Restore = unpack over the folder and 'gunzip -c dump | docker exec -i $BB_DB_CONTAINER psql -U USER DB'."
}
bb_remove() {
  section "Remove bedolaga-bot"
  bb_need || return 1
  warn "This stops and removes the bot's containers."
  confirm "Remove the containers?" 0 || { info "Cancelled."; return 0; }
  steps_begin 1; run "docker compose down" bb_dc down; finish $? || return 1
  info "The database volume and the folder $(bb_dir) were kept. Start again any time."
  confirm "Also delete the database and Redis volumes (all bot data, cannot be undone)?" 0 || return 0
  ask_line "Type DELETE to confirm"
  [[ $REPLY_LINE == DELETE ]] || { info "Cancelled; volumes kept."; return 0; }
  steps_begin 1; run "docker compose down -v" bb_dc down -v; finish $?
}
#<<END:bedolaga>>

#<<MODULE:bbcab>>
# ============================================================
#  BBCAB · Bedolaga web cabinet (React front end for bedolaga-bot) + Nginx sites for the bot
#
#  Follows the cabinet repository's own instructions, "Option B: build from source":
#    1. bot .env: CABINET_ENABLED=true, CABINET_JWT_SECRET, CABINET_ALLOWED_ORIGINS   (then the bot is recreated)
#    2. git clone <cabinet repo>; cp .env.example .env; set VITE_API_URL / VITE_TELEGRAM_BOT_USERNAME /
#       VITE_APP_NAME / VITE_APP_LOGO
#    3. docker compose build cabinet-frontend / create / docker cp .../html/. ./cabinet-dist/ / rm -sf
#    4. copy cabinet-dist to /srv/cabinet
#    5. reverse proxy: /api/* -> remnawave_bot:PORT (prefix removed), everything else -> static files, SPA fallback
#  Everything runs on ONE server: the panel's Nginx container (remnawave-nginx) serves the cabinet and the bot's
#  webhook domain, and reaches the bot through the shared Docker network remnawave-network.
#  The Nginx edits are marked blocks, snapshotted first, tested in a throw-away container, undone on failure,
#  and put back when the Nginx task rewrites its files.
# ============================================================
BC_DEFAULT_DIR="/opt/bedolaga-cabinet"
BC_DEFAULT_REPO="https://github.com/BEDOLAGA-DEV/bedolaga-cabinet.git"
BC_DEFAULT_WEB="/srv/cabinet"
BC_CONTAINER="cabinet_frontend"
BC_NAMES="cabinet hooks"
bc_cfg()  { cfg_get "$BB_CONF" "$1" "${2:-}"; }
bc_dir()  { local d; d=$(bc_cfg cab_dir);  printf '%s' "${d:-$BC_DEFAULT_DIR}"; }
bc_repo() { local d; d=$(bc_cfg cab_repo); printf '%s' "${d:-$BC_DEFAULT_REPO}"; }
bc_web()  { local d; d=$(bc_cfg cab_web);  printf '%s' "${d:-$BC_DEFAULT_WEB}"; }
bc_domain() { bc_cfg cabinet_domain; }
bc_envf() { printf '%s/.env' "$(bc_dir)"; }
bc_installed() { [[ -d $(bc_dir)/.git ]]; }
bc_published() { [[ -s $(bc_web)/index.html ]]; }
bc_env_get() { bb_env_get "$1" "$(bc_envf)"; }
bc_env_set() { BB_ENVF_OVR="$(bc_envf)" bb_env_set "$1" "$2"; }
bc_dcx() { ( cd "$(bc_dir)" && docker compose "$@" ); }

register_module_bbcab() {
  register_cli --cabinet bc_cli_status "bedolaga web cabinet status"
}
bc_vhost_on() { grep -qF "# >>> server-setup bedolaga $1 >>>" "$NG_DIR/nginx.conf" 2>/dev/null; }
bc_badge() {
  if bc_published && bc_vhost_on cabinet; then printf '%s● served' "$GRN"
  elif bc_published; then printf '%s● built, no site' "$YEL"
  else printf '%s○ not installed' "$GRY"; fi
}
bc_menu() {
  sub_menu "Manage › bedolaga-bot › Cabinet" \
    "Status|Files, domain, Nginx site, bot settings, live check|bc_status" \
    "Install (guided)|Build from source (option B), publish, Nginx site, bot settings|bc_install" \
    "Update & rebuild|git pull and rebuild, or rebuild only|bc_update" \
    "Branding & bot username|VITE_* values, then rebuild|bc_brand" \
    "Nginx site & SSL|Domain, certificate and server block in the panel's Nginx|bc_site" \
    "Bot settings|CABINET_* in the bot's .env, new JWT secret|bc_bot_menu" \
    "Remove|Take the site down and delete the published files|bc_remove"
}

# ---------- validation ----------
bc_user_ok() { [[ $1 =~ ^[A-Za-z][A-Za-z0-9_]{3,31}$ ]]; }
bc_logo_ok() { [[ $1 =~ ^[A-Za-z0-9]{1,2}$ ]]; }
bc_name_ok() { local re='^[^[:cntrl:]"'"'"'$`\\]{1,40}$'; [[ $1 =~ $re ]]; }
bc_web_ok()  { bb_dir_ok "$1" && [[ $1 != /srv && $1 != /opt && $1 != /var && $1 != /home && $1 != /tmp && $1 != "$(bb_dir)" && $1 != "$(bc_dir)" ]]; }
bc_dom_ok()  { [[ $1 =~ ^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)+$ ]]; }
bc_ver_lt() {   # a b -> 0 when a < b (versions like v5.3.0-2-gabc)
  local a=${1#v} b=${2#v}; a=${a%%-*}; b=${b%%-*}
  [[ $a =~ ^[0-9]+(\.[0-9]+)*$ && $b =~ ^[0-9]+(\.[0-9]+)*$ && $a != "$b" ]] || return 1
  [[ $(printf '%s\n%s\n' "$a" "$b" | sort -V | head -n 1) == "$a" ]]
}
bc_bot_ver_note() {   # the cabinet needs the deep-link auth endpoints of bot v3.33.0 or newer
  local v; v=$(git -C "$(bb_dir)" describe --tags --abbrev=0 2>/dev/null) || return 0
  bc_ver_lt "$v" 3.33.0 && { warn "The bot is at $v; the cabinet needs v3.33.0 or newer (Telegram login would fail). Update the bot first."; return 1; }
  return 0
}

# ---------- build (option B) ----------
bc_prereq() { bb_prereq; }
bc_clone() {
  local d r; d=$(bc_dir); r=$(bc_repo)
  if [[ -d $d/.git ]]; then echo "already cloned: $d"; return 0; fi
  if [[ -e $d ]] && [[ -n $(ls -A "$d" 2>/dev/null) ]]; then echo "$d exists and is not empty"; return 1; fi
  mkdir -p "$(dirname "$d")" && git clone "$r" "$d"
}
bc_make_env() {
  local d; d=$(bc_dir); cd "$d" || return 1
  [[ -f .env.example ]] || { echo ".env.example is missing in $d"; return 1; }
  [[ -f .env ]] || cp .env.example .env || return 1
  chmod 600 .env
  bc_env_set VITE_API_URL /api && bc_env_set VITE_TELEGRAM_BOT_USERNAME "$BC_USER" \
    && bc_env_set VITE_APP_NAME "$BC_NAME" && bc_env_set VITE_APP_LOGO "$BC_LOGO"
}
bc_build() { bc_dcx build cabinet-frontend; }
bc_extract() {
  local d rc; d=$(bc_dir); cd "$d" || return 1
  docker compose rm -sf cabinet-frontend >/dev/null 2>&1
  docker compose create cabinet-frontend || return 1
  rm -rf ./cabinet-dist; mkdir -p ./cabinet-dist
  docker cp "$BC_CONTAINER:/usr/share/nginx/html/." ./cabinet-dist/; rc=$?
  docker compose rm -sf cabinet-frontend >/dev/null 2>&1
  (( rc == 0 )) && [[ -s ./cabinet-dist/index.html ]] || { echo "the image did not contain index.html"; return 1; }
}
bc_publish() {
  local d w; d=$(bc_dir); w=$(bc_web)
  [[ -s $d/cabinet-dist/index.html ]] || { echo "no build output in $d/cabinet-dist"; return 1; }
  if [[ -d $w && -n $(ls -A "$w" 2>/dev/null) && ! -f $w/.server-setup-cabinet && ! -f $w/index.html ]]; then
    echo "$w is not empty and does not look like a cabinet folder"; return 1
  fi
  mkdir -p "$w" || return 1
  find "$w" -mindepth 1 -delete || return 1       # the folder itself stays: Nginx has it bind-mounted
  cp -a "$d/cabinet-dist/." "$w/" || return 1
  : > "$w/.server-setup-cabinet"; chmod -R a+rX "$w"
}
bc_rebuild() {   # build, extract, publish (the Nginx mount sees the new files at once)
  steps_begin 3
  run "docker compose build cabinet-frontend (a few minutes)" bc_build   || { finish 1; return 1; }
  run "Taking the built files out of the image"                bc_extract || { finish 1; return 1; }
  run "Copying them to $(bc_web)"                              bc_publish || { finish 1; return 1; }
  finish 0
}

# ---------- bot side ----------
bc_origins_merge() {   # current new -> list containing new once
  local cur=$1 new=$2 o out=""
  for o in ${cur//,/ }; do [[ $o == "$new" ]] && continue; out+="${out:+,}$o"; done
  printf '%s' "${out:+$out,}$new"
}
bc_bot_apply() {   # domain miniapp(0|1)
  local dom=$1 o; bb_env_backup >/dev/null
  bb_env_set CABINET_ENABLED true || return 1
  bb_env_set CABINET_URL "https://$dom" || return 1
  o=$(bc_origins_merge "$(bb_env_get CABINET_ALLOWED_ORIGINS)" "https://$dom")
  bb_env_set CABINET_ALLOWED_ORIGINS "$o" || return 1
  [[ -n $(bb_env_get CABINET_JWT_SECRET) ]] || bb_env_set CABINET_JWT_SECRET "$(rand_hex 32)" || return 1
  if [[ ${2:-0} == 1 ]]; then bb_env_set MINIAPP_CUSTOM_URL "https://$dom" || return 1; fi
  return 0
}
bc_bot_recreate() {
  bb_ready_to_start || { warn "The bot's .env still has missing settings (see Status); not recreating it."; return 1; }
  bb_dc up -d --force-recreate bot
}
bc_bot_menu() {
  section "Cabinet settings in the bot's .env"
  bb_need || return 1
  local -a items=("Show values" "Apply the cabinet settings" "New JWT secret" "Back")
  local -a descs=("CABINET_* as they are now" "Enable, URL, allowed origins, JWT secret, mini app link, then recreate the bot" "Everybody is logged out of the cabinet" "Return")
  choose "What do you want to do?" items descs 0
  local k dom mini=0
  case $MENU_SEL in
    0) for k in CABINET_ENABLED CABINET_URL CABINET_JWT_SECRET CABINET_ALLOWED_ORIGINS MINIAPP_CUSTOM_URL MAIN_MENU_MODE; do printf '    %-26s %s\n' "$k" "$(bb_mask "$k" "$(bb_env_get "$k")")"; done ;;
    1) dom=$(bc_domain)
       if [[ -z $dom ]]; then ask_line "Cabinet domain (e.g. cabinet.example.com)"; dom=${REPLY_LINE// /}; bc_dom_ok "$dom" || { err "Not a valid domain."; return 1; }; fi
       confirm "Also point the bot's mini app button at the cabinet (MINIAPP_CUSTOM_URL)?" 1 && mini=1
       bc_bot_apply "$dom" "$mini" || { err "Could not write .env."; return 1; }
       ok "Saved. Recreating the bot so it reads .env."; steps_begin 1; run "docker compose up -d --force-recreate bot" bc_bot_recreate; finish $? ;;
    2) warn "A new secret logs every cabinet user out."
       confirm "Create a new CABINET_JWT_SECRET?" 0 || return 0
       bb_env_backup >/dev/null; bb_env_set CABINET_JWT_SECRET "$(rand_hex 32)" || { err "Could not write .env."; return 1; }
       ok "Saved. Apply it: Start · stop · restart › Apply .env changes." ;;
  esac
}

# ---------- Nginx sites (cabinet, hooks) ----------
bc_ng_cert() { printf '%s/bb_%s_fullchain.pem' "$NG_DIR" "$1"; }
bc_ng_key()  { printf '%s/bb_%s_privkey.key' "$NG_DIR" "$1"; }
bc_ng_certs_ok() { [[ -s $(bc_ng_cert "$1") && -s $(bc_ng_key "$1") ]]; }
bc_ng_mark_b() { printf '# >>> server-setup bedolaga %s >>>' "$1"; }
bc_ng_mark_e() { printf '# <<< server-setup bedolaga %s <<<' "$1"; }
bc_ng_strip() { awk -v b="$(bc_ng_mark_b "$1")" -v e="$(bc_ng_mark_e "$1")" '$0==b {skip=1} !skip {print} $0==e {skip=0}' "$2"; }
bc_ng_ssl() {   # name
  sed "s/@@NAME@@/$1/g" <<'EOF'

    # SSL (Mozilla Intermediate profile)
    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_ciphers ECDHE-ECDSA-AES128-GCM-SHA256:ECDHE-RSA-AES128-GCM-SHA256:ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384:ECDHE-ECDSA-CHACHA20-POLY1305:ECDHE-RSA-CHACHA20-POLY1305:DHE-RSA-AES128-GCM-SHA256:DHE-RSA-AES256-GCM-SHA384:DHE-RSA-CHACHA20-POLY1305;
    ssl_session_timeout 1d;
    ssl_session_cache shared:MozSSL:10m;
    ssl_session_tickets off;

    ssl_certificate "/etc/nginx/ssl/bb_@@NAME@@_fullchain.pem";
    ssl_certificate_key "/etc/nginx/ssl/bb_@@NAME@@_privkey.key";
    ssl_trusted_certificate "/etc/nginx/ssl/bb_@@NAME@@_fullchain.pem";

    ssl_stapling on;
    ssl_stapling_verify on;
    resolver 1.1.1.1 1.0.0.1 8.8.8.8 8.8.4.4 valid=60s;
    resolver_timeout 2s;

    gzip on;
    gzip_vary on;
    gzip_proxied any;
    gzip_comp_level 6;
    gzip_min_length 256;
    gzip_types text/plain text/css text/xml text/javascript application/javascript application/x-javascript application/json application/xml application/manifest+json application/wasm image/svg+xml font/ttf font/otf;
EOF
}
bc_ng_block() {   # name domain
  local name=$1 dom=$2 port ws="" up
  port=$(bb_env_get WEB_API_PORT); port=${port:-8080}; up="${BB_CONTAINER}:${port}"
  grep -q 'connection_upgrade' "$NG_DIR/nginx.conf" 2>/dev/null && ws='        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection $connection_upgrade;'
  bc_ng_mark_b "$name"; echo
  if [[ $name == cabinet ]]; then
    sed -e "s|@@DOMAIN@@|$dom|g" -e "s|@@UPSTREAM@@|$up|g" -e "s|@@WEB@@|$(bc_web)|g" <<'EOF' | bc_ng_ws "$ws"
server {
    server_name @@DOMAIN@@;

    listen 443 ssl;
    listen [::]:443 ssl;
    http2 on;

    root @@WEB@@;
    index index.html;

    # API: /api/x -> bot /x. The bot's address is resolved when a request arrives, so Nginx still starts
    # when the bot container is stopped (the panel's Nginx must never fail because of this site).
    # ^~ so that /api/.../file.png (uploads) is not caught by the static-file rule below
    location ^~ /api/ {
        resolver 127.0.0.11 valid=10s ipv6=off;
        set $bb_up @@UPSTREAM@@;
        rewrite ^/api/(.*)$ /$1 break;
        proxy_pass http://$bb_up;
        proxy_http_version 1.1;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
@@WS@@
        client_max_body_size 50m;
        proxy_read_timeout 3600s;
    }

    location ~* \.(?:js|css|woff2?|ttf|ico|png|jpe?g|svg|webp|gif)$ {
        expires 1y;
        add_header Cache-Control "public, immutable";
        access_log off;
    }

    # Single page app: unknown paths fall back to index.html
    location / {
        try_files $uri /index.html;
        add_header Cache-Control "no-cache, must-revalidate";
    }
EOF
  else
    sed -e "s|@@DOMAIN@@|$dom|g" -e "s|@@UPSTREAM@@|$up|g" <<'EOF' | bc_ng_ws "$ws"
server {
    server_name @@DOMAIN@@;

    listen 443 ssl;
    listen [::]:443 ssl;
    http2 on;

    # Telegram's webhook and the payment providers' callbacks go to the bot's web server
    location / {
        resolver 127.0.0.11 valid=10s ipv6=off;
        set $bb_up @@UPSTREAM@@;
        proxy_pass http://$bb_up;
        proxy_http_version 1.1;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
@@WS@@
        client_max_body_size 10m;
    }
EOF
  fi
  bc_ng_ssl "$name"
  echo "}"
  bc_ng_mark_e "$name"; echo
}
bc_ng_ws() {   # $1 = the two websocket lines, or empty -> the line is dropped
  if [[ -n $1 ]]; then awk -v t="$1" '$0=="@@WS@@" {print t; next} {print}'; else grep -v '^@@WS@@$'; fi
}
bc_ng_conf_apply() {   # name domain
  local f="$NG_DIR/nginx.conf" tmp esc
  [[ -f $f ]] || return 1
  esc=${2//./\\.}
  if bc_ng_strip "$1" "$f" | grep -qE "server_name[[:space:]]+([^;]*[[:space:]])?${esc}([[:space:]][^;]*)?;"; then
    echo "$2 already has a server block in nginx.conf that this tool did not create"; return 1
  fi
  tmp=$(mktemp "$f.XXXXXX") || return 1
  { bc_ng_strip "$1" "$f"; echo; bc_ng_block "$1" "$2"; } > "$tmp" || { rm -f "$tmp"; return 1; }
  chmod --reference="$f" "$tmp" 2>/dev/null; mv -f "$tmp" "$f"
  bc_vhost_on "$1"
}
bc_ng_mounts() {   # name -> the compose volume lines this site needs
  printf '%s\n' "./bb_${1}_fullchain.pem:/etc/nginx/ssl/bb_${1}_fullchain.pem:ro" "./bb_${1}_privkey.key:/etc/nginx/ssl/bb_${1}_privkey.key:ro"
  [[ $1 == cabinet ]] && printf '%s\n' "$(bc_web):$(bc_web):ro"
  return 0
}
bc_ng_compose_apply() {   # name
  local f="$NG_DIR/docker-compose.yml" m
  [[ -f $f ]] || return 1
  while IFS= read -r m; do
    grep -qF -- "- $m" "$f" && continue
    sed -i "/\.\/privkey\.key:\/etc\/nginx\/ssl\/privkey\.key:ro/a\\      - $m" "$f" || return 1
  done < <(bc_ng_mounts "$1")
  while IFS= read -r m; do grep -qF -- "- $m" "$f" || return 1; done < <(bc_ng_mounts "$1")
}
bc_ng_compose_strip() {   # name
  local f="$NG_DIR/docker-compose.yml" m
  [[ -f $f ]] || return 0
  while IFS= read -r m; do grep -vF -- "- $m" "$f" > "$f.tmp" && cat "$f.tmp" > "$f"; rm -f "$f.tmp"; done < <(bc_ng_mounts "$1")
  return 0
}
bc_ng_snapshot() {
  mkdir -p "$NG_DIR/.bb-backup" || return 1
  cp -a "$NG_DIR/nginx.conf" "$NG_DIR/docker-compose.yml" "$NG_DIR/.bb-backup/"
}
bc_ng_restore() { cp -a "$NG_DIR/.bb-backup/nginx.conf" "$NG_DIR/.bb-backup/docker-compose.yml" "$NG_DIR/" 2>/dev/null; }
# Re-running the Nginx task rewrites both files; put the bedolaga sites back (called from there).
bc_ng_reapply_conf() {
  local n d
  for n in $BC_NAMES; do
    d=$(bc_cfg "${n}_domain"); [[ -n $d ]] && bc_ng_certs_ok "$n" && bc_ng_conf_apply "$n" "$d" >/dev/null 2>&1
  done
  return 0
}
bc_ng_reapply_compose() {
  local n d
  for n in $BC_NAMES; do
    d=$(bc_cfg "${n}_domain"); [[ -n $d ]] && bc_ng_certs_ok "$n" && bc_ng_compose_apply "$n" >/dev/null 2>&1
  done
  return 0
}

bc_vhost_pre() {   # name -> checks that the panel's Nginx is there
  if ! command -v docker >/dev/null 2>&1 || ! docker info >/dev/null 2>&1; then err "Docker is missing or its daemon is not running."; return 1; fi
  if [[ ! -f $NG_DIR/nginx.conf || ! -f $NG_DIR/docker-compose.yml ]] || ! docker inspect remnawave-nginx >/dev/null 2>&1; then
    err "The panel's Nginx was not found in ${NG_DIR}. Run Remnawave › Nginx Proxy + SSL first."; return 1
  fi
  docker network inspect remnawave-network >/dev/null 2>&1 || { err "Docker network 'remnawave-network' not found."; return 1; }
  if ! bc_ng_certs_ok "$1"; then acme_domain_ports_ok || return 1; fi
  return 0
}
bc_vhost_domain() {   # name suggested -> BC_DOM (must be new, valid, and not another site's domain)
  local name=$1 sug=${2:-} d ok=0 other
  BC_DOM=""
  while (( ! ok )); do
    if [[ -n $sug ]]; then REPLY_DOMAIN=$sug; sug=""; info "Domain: $REPLY_DOMAIN"
    else ask_domain "Domain for the ${name} site (its DNS A record must point to this server)" || return 1; fi
    d=$REPLY_DOMAIN; ok=1
    for other in "$(rw_env_domain)" "$([[ -s $NG_SUB_FILE ]] && cat "$NG_SUB_FILE")" $(for n in $BC_NAMES; do [[ $n == "$name" ]] || bc_cfg "${n}_domain"; done); do
      [[ -n $other && $other == "$d" ]] && { err "$d is already used by another site on this Nginx."; ok=0; }
    done
  done
  zone_check "$d" || return 1
  BC_DOM=$d
}
bc_vhost_email() {
  BC_EMAIL=$(acme_account_email)
  if [[ -z $BC_EMAIL && ! -x $ACME_BIN ]]; then ask_email "Email for the SSL certificate account" || return 1; BC_EMAIL=$REPLY_EMAIL; fi
  return 0
}
bc_vhost_count() { echo 8; }
bc_vhost_issue()   { acme_issue "$BC_DOM" "$(bc_ng_key "$BC_NAME_V")" "$(bc_ng_cert "$BC_NAME_V")" "$NG_RELOAD_CMD"; }
bc_vhost_install() { acme_install_cert "$BC_DOM" "$(bc_ng_key "$BC_NAME_V")" "$(bc_ng_cert "$BC_NAME_V")" "$NG_RELOAD_CMD"; }
bc_vhost_conf()    { bc_ng_snapshot && bc_ng_conf_apply "$BC_NAME_V" "$BC_DOM"; }
bc_vhost_compose() { bc_ng_compose_apply "$BC_NAME_V"; }
bc_vhost_test()    {
  ng_test_conf || { echo "The new Nginx config is invalid; the previous files were restored and the live proxy was not touched."; bc_ng_restore; return 1; }
}
bc_vhost_restart() {
  ng_start && return 0
  bc_ng_restore; ng_start >/dev/null 2>&1
  echo "Nginx did not accept the config; the previous files were restored."; return 1
}
bc_vhost_save() { cfg_set "$BB_CONF" "${BC_NAME_V}_domain" "$BC_DOM"; }
bc_vhost_exec() {   # name domain  (BC_EMAIL set) -- only run steps, the caller does steps_begin/finish
  BC_NAME_V=$1; BC_DOM=$2
  run "Installing acme.sh"                                   acme_install "$BC_EMAIL"      || return 1
  run "Issuing the SSL certificate for ${BC_DOM}"            bc_vhost_issue                || return 1
  run "Installing the certificate files"                     bc_vhost_install              || return 1
  run "Adding the server block to nginx.conf"                bc_vhost_conf                 || return 1
  run "Mounting the certificate (and the files) in the Nginx compose" bc_vhost_compose     || { bc_ng_restore; return 1; }
  run "Testing the new config (live proxy untouched)"        bc_vhost_test                 || return 1
  run "Restarting Nginx"                                     bc_vhost_restart              || return 1
  run "Remembering the domain"                               bc_vhost_save                 || return 1
}
bc_vhost_remove_exec() {   # name
  BC_NAME_V=$1
  bc_ng_snapshot || return 1
  local f="$NG_DIR/nginx.conf" tmp; tmp=$(mktemp "$f.XXXXXX") || return 1
  bc_ng_strip "$1" "$f" > "$tmp" && chmod --reference="$f" "$tmp" 2>/dev/null && mv -f "$tmp" "$f" || { rm -f "$tmp"; return 1; }
  bc_ng_compose_strip "$1"
  ng_test_conf || { bc_ng_restore; echo "Invalid config after removal; restored."; return 1; }
  rm -f "$(bc_ng_cert "$1")" "$(bc_ng_key "$1")"
  ng_start || { bc_ng_restore; return 1; }
  cfg_del "$BB_CONF" "${1}_domain"
}

bc_manual_block() {
  local dom=${1:-cabinet.example.com}
  printf '    # Cabinet site for the panel Nginx (nginx.conf). Add the certificate files to its compose file as well.\n'
  bc_ng_block cabinet "$dom" | sed 's/^/    /'
}
bc_site() {
  section "Cabinet Nginx site & SSL"
  local -a items=("Create or change the site" "Show the server block" "Remove the site" "Back")
  local -a descs=("Domain, certificate, server block in the panel's Nginx" "To paste into another proxy by hand" "Server block, mounts and certificate files" "Return")
  choose "What do you want to do?" items descs 0
  local dom
  case $MENU_SEL in
    0) bc_vhost_pre cabinet || return 1
       bc_vhost_domain cabinet "$(bc_domain)" || { info "Cancelled."; return 0; }; dom=$BC_DOM
       bc_vhost_email || { info "Cancelled."; return 0; }
       warn "The panel's Nginx container is recreated (a few seconds without the panel). Its config is tested first."
       confirm "Create the site for ${dom}?" 1 || { info "Cancelled."; return 0; }
       steps_begin "$(bc_vhost_count)"; bc_vhost_exec cabinet "$dom"; local rc=$?; finish $rc
       (( rc == 0 )) && { ok "https://${dom} is set up."; bc_check; } ;;
    1) bc_manual_block "$(bc_domain)" ;;
    2) bc_vhost_on cabinet || { info "No cabinet site is configured."; return 0; }
       confirm "Remove the cabinet site (the published files stay)?" 0 || return 0
       steps_begin 1; run "Removing the server block, mounts and certificate" bc_vhost_remove_exec cabinet; finish $? ;;
  esac
}
bc_hooks_site() {
  section "Nginx site for the webhook domain"
  bb_need || return 1
  local u host rc; u=$(bb_env_get WEBHOOK_URL)
  bb_hook_url_ok "$u" || { err "WEBHOOK_URL in .env is not a valid https address. Set it in the Settings wizard first."; return 1; }
  host=${u#https://}
  [[ $host != *:* ]] || { err "WEBHOOK_URL has a port. The site listens on 443 only; use https://domain without a port."; return 1; }
  bc_vhost_pre hooks || return 1
  if bc_vhost_on hooks && [[ $(bc_cfg hooks_domain) == "$host" ]]; then ok "The site for $host already exists."; return 0; fi
  bc_vhost_domain hooks "$host" || { info "Cancelled."; return 0; }
  bc_vhost_email || { info "Cancelled."; return 0; }
  info "Everything on this domain goes to the bot's web server (Telegram webhook and payment callbacks)."
  warn "The panel's Nginx container is recreated (a few seconds without the panel). Its config is tested first."
  confirm "Create the site for ${BC_DOM}?" 1 || { info "Cancelled."; return 0; }
  steps_begin "$(bc_vhost_count)"; bc_vhost_exec hooks "$BC_DOM"; rc=$?; finish $rc
  (( rc == 0 )) && ok "https://${BC_DOM} now reaches the bot. Use \"What Telegram sees\" to check the webhook."
  return $rc
}

# ---------- live check, status ----------
bc_check() {
  local dom code; dom=$(bc_domain)
  [[ -n $dom ]] || { info "No cabinet domain yet."; return 0; }
  code=$(curl -sS -m 8 -o /dev/null -w '%{http_code}' --resolve "$dom:443:127.0.0.1" "https://$dom/" 2>/dev/null)
  case $code in 200) ok "Front end answers (https://$dom/ → 200)." ;; 000|"") err "https://$dom/ does not answer on this server (Nginx down or certificate problem)." ;; *) warn "https://$dom/ answered HTTP $code." ;; esac
  code=$(curl -sS -m 8 -o /dev/null -w '%{http_code}' --resolve "$dom:443:127.0.0.1" "https://$dom/api/cabinet/branding" 2>/dev/null)
  case $code in
    200) ok "API answers through /api (branding → 200)." ;;
    502|503|504) err "/api gives HTTP $code: the bot is not running or is not on the remnawave-network. Check the bot's logs and CABINET_ENABLED." ;;
    404) warn "/api/cabinet/branding → 404: CABINET_ENABLED is not true in the bot (recreate it after changing .env), or the bot is too old." ;;
    000|"") err "/api does not answer." ;;
    *) warn "/api/cabinet/branding answered HTTP $code." ;;
  esac
}
bc_status() {
  section "Cabinet status"
  bc_installed || { info "The cabinet is not installed. Use \"Install (guided)\"."; return 0; }
  local d w dom k; d=$(bc_dir); w=$(bc_web); dom=$(bc_domain)
  printf '  Source    %s\n  Repo      %s\n  Version   %s (%s)\n' "$d" "$(git -C "$d" remote get-url origin 2>/dev/null)" "$(git -C "$d" describe --tags --always 2>/dev/null)" "$(git -C "$d" log -1 --format=%cs 2>/dev/null)"
  if bc_published; then printf '  Published %s  (%s files, built %s)\n' "$w" "$(find "$w" -type f | wc -l)" "$(date -r "$w/index.html" '+%Y-%m-%d %H:%M' 2>/dev/null)"
  else printf '  Published not yet (%s is empty)\n' "$w"; fi
  printf '  Build     VITE_TELEGRAM_BOT_USERNAME=%s  VITE_APP_NAME=%s  VITE_APP_LOGO=%s\n' "$(bc_env_get VITE_TELEGRAM_BOT_USERNAME)" "$(bc_env_get VITE_APP_NAME)" "$(bc_env_get VITE_APP_LOGO)"
  printf '  Domain    %s\n' "${dom:-not set}"
  if bc_vhost_on cabinet; then
    printf '  Nginx     site present'
    bc_ng_certs_ok cabinet && printf ', certificate until %s' "$(openssl x509 -enddate -noout -in "$(bc_ng_cert cabinet)" 2>/dev/null | cut -d= -f2)"
    echo
  else printf '  Nginx     no cabinet site\n'; fi
  echo; printf '  %sBot side%s\n' "$BOLD" "$RST"
  if bb_installed; then
    for k in CABINET_ENABLED CABINET_URL CABINET_ALLOWED_ORIGINS CABINET_JWT_SECRET MINIAPP_CUSTOM_URL; do printf '    %-26s %s\n' "$k" "$(bb_mask "$k" "$(bb_env_get "$k")")"; done
    [[ $(bb_env_get CABINET_ENABLED) == true ]] || warn "CABINET_ENABLED is not true: the API answers 404 (Bot settings › Apply)."
    bc_bot_ver_note
  else warn "bedolaga-bot is not installed."; fi
  echo; bc_check
}
bc_cli_status() { bc_status 2>&1 | sed 's/\x1b\[[0-9;]*m//g'; }

# ---------- install / update / branding / remove ----------
bc_ask_branding() {   # fills BC_USER BC_NAME BC_LOGO (current values are the defaults)
  local def u j
  def=$(bc_env_get VITE_TELEGRAM_BOT_USERNAME 2>/dev/null); [[ $def == your_bot_username ]] && def=""
  if [[ -z $def ]] && j=$(bb_tg_call getMe 2>/dev/null) && grep -q '"ok":true' <<<"$j"; then
    u=$(sed -n 's/.*"username":"\([^"]*\)".*/\1/p' <<<"$j"); [[ -n $u ]] && { def=$u; info "The bot's username is @$u (from Telegram)."; }
  fi
  BC_USER=""
  while :; do
    ask_line "Bot username without @${def:+ [$def]}"; u=${REPLY_LINE// /}; u=${u#@}; u=${u:-$def}
    if bc_user_ok "$u"; then BC_USER=$u; break; fi
    err "A Telegram username is 4-32 letters, digits or _."; confirm "Try again?" 1 || return 1
  done
  [[ ${BC_USER,,} == *bot ]] || warn "Bot usernames normally end in \"bot\"; check it."
  def=$(bc_env_get VITE_APP_NAME 2>/dev/null); [[ -n $def && $def != "VPN Cabinet" ]] || def="My VPN"
  BC_NAME=$def; ask_line "Name shown in the header and the browser tab [$def]"
  if [[ -n $REPLY_LINE ]]; then bc_name_ok "$REPLY_LINE" && BC_NAME=$REPLY_LINE || warn "That name has characters this tool will not write; kept \"$def\"."; fi
  def=$(bc_env_get VITE_APP_LOGO 2>/dev/null); def=${def:-V}; BC_LOGO=$def; ask_line "Logo text, 1-2 characters [$def]"
  if [[ -n $REPLY_LINE ]]; then bc_logo_ok "${REPLY_LINE// /}" && BC_LOGO=${REPLY_LINE// /} || warn "Not 1-2 letters/digits; kept \"$def\"."; fi
  info "The name and logo are also read from the bot's admin panel at run time, so a rebuild is only needed for these first values."
  return 0
}
bc_install() {
  section "Install the Bedolaga cabinet (build from source, option B)"
  info "Steps: clone → .env (VITE_*) → docker compose build → take the files out → copy to the web folder → Nginx site → bot .env → recreate the bot."
  bb_need || return 1
  [[ -f $(bb_envf) ]] || { err "The bot has no .env yet."; return 1; }
  bc_bot_ver_note || { confirm "Continue anyway?" 0 || return 1; }
  bc_prereq || return 1
  local ram; ram=$(awk '/MemTotal/ {printf "%d", $2/1024}' /proc/meminfo 2>/dev/null)
  [[ -n $ram ]] && (( ram < 1500 )) && warn "Only ${ram} MB of RAM: the Node build can run out of memory. Add swap (System tab) before building."
  local d r w; d=$(bc_dir); r=$(bc_repo); w=$(bc_web)
  ask_line "Cabinet repository [$r]"; [[ -n $REPLY_LINE ]] && r=${REPLY_LINE// /}
  bb_repo_ok "$r" || { err "Not a valid https:// repository URL."; return 1; }
  ask_line "Source folder [$d]"; [[ -n $REPLY_LINE ]] && d=${REPLY_LINE// /}
  bb_dir_ok "$d" && [[ $d != "$(bb_dir)" ]] || { err "That folder is not allowed."; return 1; }
  ask_line "Folder that Nginx serves [$w]"; [[ -n $REPLY_LINE ]] && w=${REPLY_LINE// /}
  cfg_set "$BB_CONF" cab_dir "$d"; cfg_set "$BB_CONF" cab_web "$w"
  bc_web_ok "$w" || { err "That web folder is not allowed (use something like /srv/cabinet)."; return 1; }
  echo; bc_ask_branding || { info "Cancelled."; return 0; }
  local vh=1 dom="" mini=0
  if bc_vhost_pre cabinet; then
    bc_vhost_domain cabinet "$(bc_domain)" || { info "Cancelled."; return 0; }; dom=$BC_DOM
    bc_vhost_email || { info "Cancelled."; return 0; }
  else
    vh=0; warn "Without the panel's Nginx the site cannot be created here. The cabinet is built and a server block is shown for your own proxy."
    ask_line "Cabinet domain for the bot settings (e.g. cabinet.example.com)"; dom=${REPLY_LINE// /}
    bc_dom_ok "$dom" || { err "Not a valid domain."; return 1; }
  fi
  confirm "Also point the bot's mini app button at the cabinet (MINIAPP_CUSTOM_URL)?" 1 && mini=1
  echo
  info "Repository  : $r"; info "Source      : $d"; info "Web folder  : $w"; info "Domain      : https://$dom"
  info "Branding    : @$BC_USER · $BC_NAME · $BC_LOGO"
  (( vh )) && warn "The panel's Nginx is recreated at the end (a few seconds), after its config passed a test."
  warn "The bot container is recreated to read the new CABINET_* settings."
  confirm "Start the installation?" 1 || { info "Cancelled."; return 0; }
  cfg_set "$BB_CONF" cab_repo "$r"
  local n=6; (( vh )) && n=$(( n + $(bc_vhost_count) ))
  steps_begin "$n"
  run "Cloning the cabinet repository"                      bc_clone      || { finish 1; return 1; }
  run "Writing .env (VITE_API_URL, username, name, logo)"   bc_make_env   || { finish 1; return 1; }
  run "docker compose build cabinet-frontend (a few minutes)" bc_build    || { finish 1; return 1; }
  run "Taking the built files out of the image"             bc_extract    || { finish 1; return 1; }
  run "Copying them to ${w}"                                bc_publish    || { finish 1; return 1; }
  if (( vh )); then bc_vhost_exec cabinet "$dom" || { finish 1; return 1; }; else cfg_set "$BB_CONF" cabinet_domain "$dom"; fi
  run "Enabling the cabinet in the bot's .env"              bc_bot_apply "$dom" "$mini" || { finish 1; return 1; }
  finish 0
  steps_begin 1; run "Recreating the bot (docker compose up -d --force-recreate bot)" bc_bot_recreate; finish $?
  sleep "${BB_WAIT:-3}"
  echo; (( vh )) && bc_check || bc_manual_block "$dom"
  echo
  info "Telegram login: in @BotFather open Bot Settings › Domain and set ${BOLD}${dom}${RST} for @${BC_USER}."
  info "Open https://${dom} in a browser. Logs of the bot: Manage › bedolaga-bot › Logs."
  return 0
}
bc_update() {
  section "Update the cabinet"
  bc_installed || { warn "The cabinet is not installed."; return 1; }
  bc_prereq || return 1
  local d n; d=$(bc_dir)
  local -a items=("Pull the new version and rebuild" "Rebuild only" "Back") descs=("git pull --ff-only, then build and publish" "Same sources (after changing the branding, say)" "Return")
  choose "What do you want to do?" items descs 0
  case $MENU_SEL in
    0) git -C "$d" fetch --quiet origin >>"$LOG" 2>&1 || { err "git fetch failed (see $LOG)."; return 1; }
       n=$(git -C "$d" rev-list --count 'HEAD..@{u}' 2>/dev/null || echo 0)
       if [[ ${n:-0} == 0 ]]; then ok "Already up to date ($(git -C "$d" describe --tags --always))."; confirm "Rebuild anyway?" 0 || return 0
       else
         info "$n new commit(s):"; git -C "$d" log --oneline 'HEAD..@{u}' | head -n 15 | sed 's/^/    /'
         confirm "Pull and rebuild now?" 1 || { info "Cancelled."; return 0; }
         steps_begin 1; run "git pull --ff-only" git -C "$d" pull --ff-only || { finish 1; err "The pull failed; nothing was rebuilt."; return 1; }; finish 0
       fi
       bc_rebuild ;;
    1) bc_rebuild ;;
    *) return 0 ;;
  esac
  local rc=$?; (( rc == 0 )) && ok "Published. Reload the page in the browser (Ctrl+F5)."; return $rc
}
bc_brand() {
  section "Cabinet branding & bot username"
  bc_installed || { warn "The cabinet is not installed."; return 1; }
  bc_ask_branding || { info "Cancelled."; return 0; }
  bc_make_env >/dev/null 2>&1 || { err "Could not write the cabinet's .env."; return 1; }
  ok "Saved in $(bc_envf)."
  confirm "Rebuild now so the new values go into the front end?" 1 && bc_rebuild
}
bc_remove() {
  section "Remove the cabinet"
  bc_installed || bc_published || { info "Nothing to remove."; return 0; }
  warn "The site is taken down and the published files are deleted. The source folder and the bot's CABINET_* settings are kept."
  confirm "Continue?" 0 || { info "Cancelled."; return 0; }
  if bc_vhost_on cabinet; then steps_begin 1; run "Removing the Nginx site" bc_vhost_remove_exec cabinet || { finish 1; return 1; }; finish 0; fi
  local w; w=$(bc_web)
  if [[ -f $w/.server-setup-cabinet ]]; then find "$w" -mindepth 1 -delete && ok "Deleted the files in $w."
  elif [[ -d $w ]]; then warn "$w was not created by this tool; its files were left alone."; fi
  cfg_del "$BB_CONF" cabinet_domain
  if confirm "Also delete the source folder $(bc_dir)?" 0; then rm -rf -- "$(bc_dir)" && cfg_del "$BB_CONF" cab_dir && ok "Source folder deleted."; fi
  info "In the bot's .env, CABINET_ENABLED stays true; turn it off with Edit .env by hand if you no longer want the API."
}
#<<END:bbcab>>

#<<MODULE:doctor>>
# ============================================================
#  DOCTOR · read-only diagnosis of the whole server
#    system, network, Docker, containers, Nginx, certificates, DNS, firewall, services, logs, backups
#    Changes nothing. Prints no secrets. Exit code: 0 = all good, 1 = warnings, 2 = problems.
#    server-setup --doctor [--save] [--offline]
# ============================================================
DR_N=(0 0 0)
DR_OFFLINE="${DR_OFFLINE:-0}"
DR_IP=""

register_module_doctor() {
  register_task "More" dr_doctor "Doctor (full diagnosis)" "Reads everything and changes nothing;System, Docker, containers, certificates, DNS, firewall, backups;Every problem comes with the way to fix it" dr_task "" 1
  register_cli --doctor dr_cli "read-only diagnosis of this server: [--save] [--offline]"
}

dr_row() {   # level(0 ok,1 warn,2 bad) label detail
  local tag
  case $1 in 0) tag="${GRN}[ OK ]${RST}" ;; 1) tag="${YEL}[WARN]${RST}" ;; *) tag="${RED}[FAIL]${RST}" ;; esac
  printf '  %s %-26s %s\n' "$tag" "$2" "${3:-}"
  DR_N[$1]=$(( DR_N[$1] + 1 ))
}
dr_hint() { printf '           %s→ %s%s\n' "$GRY" "$*" "$RST"; }
dr_head() { printf '\n  %s%s%s\n' "$BOLD" "$1" "$RST"; }
dr_unit_exists() { systemctl list-unit-files --no-legend "$1.service" 2>/dev/null | grep -q "^$1\.service"; }

# ---------- 1. system ----------
dr_sys() {
  dr_head "System"
  local os cores load1 memt mema swp free_mb pct ino v oom
  os=$( . "${SS_ROOT:-}/etc/os-release" 2>/dev/null && echo "${PRETTY_NAME:-unknown}" )
  dr_row 0 "OS / kernel" "${os:-unknown}, $(uname -r 2>/dev/null)"
  cores=$(nproc 2>/dev/null || echo 1)
  load1=$(cut -d' ' -f1 /proc/loadavg 2>/dev/null)
  if [[ -n $load1 ]]; then
    if awk -v l="$load1" -v c="$cores" 'BEGIN { exit !(l > c * 2) }'; then dr_row 1 "Load" "$load1 on $cores core(s): the server is overloaded"; dr_hint "server-setup --stats, then look at the busiest container: docker stats --no-stream"
    else dr_row 0 "Load" "$load1 on $cores core(s)"; fi
  fi
  memt=$(awk '/^MemTotal/ {print int($2/1024)}' /proc/meminfo 2>/dev/null)
  mema=$(awk '/^MemAvailable/ {print int($2/1024)}' /proc/meminfo 2>/dev/null)
  swp=$(awk '/^SwapTotal/ {print int($2/1024)}' /proc/meminfo 2>/dev/null)
  if [[ -n $memt && -n $mema ]] && (( memt > 0 )); then
    pct=$(( mema * 100 / memt ))
    if   (( pct < 8 ));  then dr_row 2 "Memory" "${mema} of ${memt} MB free (${pct}%), swap ${swp:-0} MB"; dr_hint "Tune › Swap/zram, or a bigger plan: the kernel will start killing processes"
    elif (( pct < 15 )); then dr_row 1 "Memory" "${mema} of ${memt} MB free (${pct}%), swap ${swp:-0} MB"
    else dr_row 0 "Memory" "${mema} of ${memt} MB free (${pct}%), swap ${swp:-0} MB"; fi
    if (( ${swp:-0} == 0 && memt < 2500 )); then dr_row 1 "Swap" "none on a ${memt} MB server"; dr_hint "Tune › Swap / zram"; fi
  fi
  free_mb=$(df -Pm / 2>/dev/null | awk 'NR==2 {print $4}'); pct=$(df -P / 2>/dev/null | awk 'NR==2 {gsub("%","",$5); print $5}')
  if [[ -n $pct ]]; then
    if   (( pct >= 95 )); then dr_row 2 "Disk /" "${pct}% used, ${free_mb} MB free"; dr_hint "server-setup --docker-prune ; journalctl --vacuum-size=200M ; apt clean"
    elif (( pct >= 88 )); then dr_row 1 "Disk /" "${pct}% used, ${free_mb} MB free"; dr_hint "server-setup --docker-prune ; journalctl --vacuum-size=200M"
    else dr_row 0 "Disk /" "${pct}% used, ${free_mb} MB free"; fi
  fi
  ino=$(df -Pi / 2>/dev/null | awk 'NR==2 {gsub("%","",$5); print $5}')
  if [[ $ino =~ ^[0-9]+$ ]]; then
    if (( ino >= 90 )); then dr_row 1 "Inodes /" "${ino}% used"; else dr_row 0 "Inodes /" "${ino}% used"; fi
  fi
  if [[ -f /var/run/reboot-required ]]; then dr_row 1 "Reboot" "a reboot is pending (kernel or libc update)"; dr_hint "reboot when the VPN may be down for a minute; Extras › Scheduled reboot can do it at night"; else dr_row 0 "Reboot" "none pending"; fi
  v=$(timedatectl show -p NTPSynchronized --value 2>/dev/null)
  case $v in yes) dr_row 0 "Clock" "synchronised" ;; no) dr_row 1 "Clock" "not synchronised: certificates and TOTP break"; dr_hint "Tune › Time sync (chrony)" ;; *) dr_row 1 "Clock" "state unknown" ;; esac
  if command -v systemctl >/dev/null 2>&1; then
    v=$(systemctl --failed --no-legend --plain 2>/dev/null | grep -c '\.service')
    if (( v > 0 )); then dr_row 1 "Failed units" "$v failed: $(systemctl --failed --no-legend --plain 2>/dev/null | awk '/\.service/ {print $1}' | head -4 | tr '\n' ' ')"; dr_hint "systemctl --failed ; journalctl -u <unit> -n 50"
    else dr_row 0 "Failed units" "none"; fi
  fi
  if command -v journalctl >/dev/null 2>&1; then
    oom=$(journalctl -k --since "7 days ago" --no-pager -q 2>/dev/null | grep -ciE 'out of memory|oom-kill|oom_reaper')
    if (( ${oom:-0} > 0 )); then dr_row 1 "Out-of-memory kills" "${oom} line(s) in the last 7 days"; dr_hint "a container or service is being killed: add swap/RAM or set memory limits"; else dr_row 0 "Out-of-memory kills" "none in 7 days"; fi
  fi
}

# ---------- 2. network ----------
dr_net() {
  dr_head "Network"
  if [[ $DR_OFFLINE == 1 ]]; then dr_row 0 "Internet" "skipped (--offline)"; return 0; fi
  if getent hosts github.com >/dev/null 2>&1; then dr_row 0 "DNS (resolver)" "github.com resolves"; else dr_row 2 "DNS (resolver)" "cannot resolve github.com"; dr_hint "check /etc/resolv.conf ; resolvectl status"; fi
  if command -v curl >/dev/null 2>&1; then
    if curl -fsS -m 6 -o /dev/null https://github.com 2>/dev/null; then dr_row 0 "Internet (HTTPS)" "github.com reachable"; else dr_row 1 "Internet (HTTPS)" "cannot reach github.com over HTTPS"; fi
    DR_IP=$(ssl_public_ip 2>/dev/null)
    if [[ -n $DR_IP ]]; then dr_row 0 "Public IPv4" "detected"; else dr_row 1 "Public IPv4" "could not detect (needed to compare DNS records)"; fi
  fi
  if ip -6 addr show scope global 2>/dev/null | grep -q 'inet6'; then dr_row 0 "IPv6" "a global address is present"; else dr_row 0 "IPv6" "no global address (IPv4 only)"; fi
}

# ---------- 3. docker ----------
dr_docker_repo_stale() {   # read-only twin of docker_stale_repo_fix
  local f mine="download.docker.com/linux/${OS_ID:-}" bad=""
  [[ -n ${OS_ID:-} ]] || return 1
  for f in /etc/apt/sources.list.d/*.list /etc/apt/sources.list.d/*.sources /etc/apt/sources.list; do
    [[ -f $f ]] || continue
    grep -v '^[[:space:]]*#' "$f" 2>/dev/null | grep -q 'download\.docker\.com' || continue
    grep -v '^[[:space:]]*#' "$f" | grep 'download\.docker\.com' | grep -qvF "$mine" && bad+="$f "
  done
  [[ -n $bad ]] && { printf '%s' "${bad% }"; return 0; }
  return 1
}
dr_docker() {
  dr_head "Docker"
  local v n dj="${SS_ROOT:-}/etc/docker/daemon.json" bad
  if ! command -v docker >/dev/null 2>&1; then
    if [[ -f $RW_DIR/docker-compose.yml || -f $RN_DIR/docker-compose.yml ]]; then dr_row 2 "Docker" "not installed, but a panel/node folder exists"; else dr_row 1 "Docker" "not installed"; fi
    dr_hint "Setup › Install Docker"
    return 0
  fi
  if ! docker info >/dev/null 2>&1; then dr_row 2 "Docker daemon" "installed but not answering"; dr_hint "systemctl status docker ; journalctl -u docker -n 50"; return 0; fi
  v=$(docker version -f '{{.Server.Version}}' 2>/dev/null); dr_row 0 "Docker daemon" "running${v:+, version $v}"
  v=$(docker compose version --short 2>/dev/null)
  if [[ -n $v ]]; then dr_row 0 "Compose plugin" "$v"; else dr_row 2 "Compose plugin" "'docker compose' is missing"; dr_hint "apt install docker-compose-plugin (Install Docker does it)"; fi
  if bad=$(dr_docker_repo_stale); then dr_row 1 "Docker apt source" "points to another distro: $bad"; dr_hint "Install Docker moves it aside; until then 'apt update' fails with 404"; else dr_row 0 "Docker apt source" "fine"; fi
  if [[ -f $dj ]]; then
    if command -v python3 >/dev/null 2>&1 && ! python3 -c 'import json,sys; json.load(open(sys.argv[1]))' "$dj" 2>/dev/null; then dr_row 2 "daemon.json" "is not valid JSON: Docker will not start after a restart"; dr_hint "fix or remove $dj"
    elif grep -q 'max-size' "$dj" 2>/dev/null; then dr_row 0 "Container logs" "size-limited in daemon.json"
    else dr_row 1 "Container logs" "unlimited: a chatty container can fill the disk"; dr_hint "Docker › Log limits (log-opts max-size/max-file) in daemon.json"; fi
  else dr_row 1 "Container logs" "no daemon.json: logs are unlimited"; dr_hint "add log-opts max-size=10m max-file=3 to /etc/docker/daemon.json and restart Docker"; fi
  n=$(docker images -f dangling=true -q 2>/dev/null | wc -l)
  if (( n > 20 )); then dr_row 1 "Dangling images" "$n unused layers"; dr_hint "server-setup --docker-prune"; else dr_row 0 "Dangling images" "$n"; fi
}

# ---------- 4. containers ----------
dr_container_row() {   # name expected(0|1) status-text
  local name=$1 exp=$2 st=$3 rc=""
  rc=$(docker inspect -f '{{.RestartCount}}' "$name" 2>/dev/null)
  case $st in
    *"(unhealthy)"*)  dr_row 2 "$name" "$st"; dr_hint "docker logs --tail 50 $name" ;;
    Restarting*)      dr_row 2 "$name" "$st"; dr_hint "crash loop: docker logs --tail 50 $name" ;;
    Up*)
      if [[ $rc =~ ^[0-9]+$ ]] && (( rc >= 5 )); then dr_row 1 "$name" "$st, restarted ${rc} times"; dr_hint "docker logs --tail 50 $name"
      else dr_row 0 "$name" "$st"; fi ;;
    Exited*|Created*|Dead*) if (( exp )); then dr_row 2 "$name" "$st"; dr_hint "docker logs --tail 50 $name ; then --start"; else dr_row 1 "$name" "$st"; fi ;;
    *) dr_row 1 "$name" "$st" ;;
  esac
}
dr_containers() {
  dr_head "Containers"
  command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1 || { dr_row 0 "Containers" "skipped (Docker not running)"; return 0; }
  local line name st exp list; list=$(docker ps -a --format '{{.Names}}|{{.Status}}' 2>/dev/null)
  local -a want=()
  [[ -f $RW_DIR/docker-compose.yml ]]    && want+=(remnawave)
  [[ -f $NG_DIR/docker-compose.yml ]]    && want+=(remnawave-nginx)
  [[ -f $SP_DIR/docker-compose.yml ]]    && want+=(remnawave-subscription-page)
  [[ -f $RN_DIR/docker-compose.yml ]]    && want+=(remnanode)
  [[ -f "$(bb_dir)/docker-compose.local.yml" || -f "$(bb_dir)/docker-compose.yml" ]] && want+=("$BB_CONTAINER")
  for name in "${want[@]}"; do
    grep -q "^${name}|" <<<"$list" || { dr_row 2 "$name" "container does not exist"; dr_hint "its folder exists; run the task again or: docker compose up -d in that folder"; }
  done
  if [[ -z $list ]]; then (( ${#want[@]} )) || dr_row 0 "Containers" "none (nothing installed yet)"; return 0; fi
  while IFS='|' read -r name st; do
    [[ -n $name ]] || continue
    exp=0; in_list "$name" "${want[@]:-}" && exp=1
    dr_container_row "$name" "$exp" "$st"
  done <<<"$list"
  return 0
}

# ---------- 5. nginx ----------
dr_nginx() {
  dr_head "Nginx"
  if ! command -v docker >/dev/null 2>&1 || ! docker inspect remnawave-nginx >/dev/null 2>&1; then dr_row 0 "Nginx" "not installed here (nothing to check)"; return 0; fi
  if docker exec remnawave-nginx nginx -t >/dev/null 2>&1; then dr_row 0 "nginx -t" "configuration is valid"
  else dr_row 2 "nginx -t" "configuration test FAILS (a reload would break the sites)"; dr_hint "docker exec remnawave-nginx nginx -t   (shows the line); backups: $NG_DIR/nginx.conf.bak-*"; fi
  if [[ -f $NG_DIR/nginx.conf ]]; then
    if grep -q 'default_server' "$NG_DIR/nginx.conf"; then dr_row 0 "Site mode" "IP address site (default_server)"; elif grep -q 'ssl_reject_handshake on' "$NG_DIR/nginx.conf"; then dr_row 0 "Site mode" "protected: unknown host names are rejected"; fi
  fi
}

# ---------- 6. certificates ----------
dr_cert_row() {   # file
  local f=$1 end ep days san name
  [[ -s $f ]] || return 0
  end=$(openssl x509 -in "$f" -noout -enddate 2>/dev/null | cut -d= -f2) || return 0
  [[ -n $end ]] || return 0
  ep=$(date -d "$end" +%s 2>/dev/null) || return 0
  days=$(( ( ep - $(date +%s) ) / 86400 ))
  san=$(openssl x509 -in "$f" -noout -ext subjectAltName 2>/dev/null | grep -oE '(DNS:|IP Address:)[^, ]*' | head -1 | cut -d: -f2)
  name=${san:-$(basename "$f")}
  if is_ip_ident "$name"; then
    if   (( days < 0 )); then dr_row 2 "Cert $name" "IP certificate EXPIRED"; dr_hint "port 80 must be free and open; server-setup › Domains & SSL, then re-issue"
    elif (( days < 1 )); then dr_row 1 "Cert $name" "IP certificate expires within a day (renewal not running?)"; dr_hint "check cron and port 80: ~/.acme.sh/acme.sh --cron --home ~/.acme.sh"
    else dr_row 0 "Cert $name" "IP certificate, ${days} day(s) left (short-lived, renewed every 3-4 days)"; fi
  else
    if   (( days < 0 ));  then dr_row 2 "Cert $name" "EXPIRED ${days#-} day(s) ago"; dr_hint "re-issue: Domains & SSL; check that cron and port $(acme_domain_ports_text) work"
    elif (( days < 10 )); then dr_row 2 "Cert $name" "expires in ${days} day(s): automatic renewal is not working"; dr_hint "~/.acme.sh/acme.sh --cron --home ~/.acme.sh --force -d $name   (read its error)"
    elif (( days < 21 )); then dr_row 1 "Cert $name" "expires in ${days} day(s)"
    else dr_row 0 "Cert $name" "valid, ${days} day(s) left"; fi
  fi
}
dr_certs() {
  dr_head "Certificates"
  local f n=0 seen=""
  for f in "$NG_DIR"/*fullchain*.pem "$RN_DIR"/tls/fullchain.pem; do
    [[ -s $f ]] || continue
    [[ $seen == *"|$f|"* ]] && continue; seen+="|$f|"
    dr_cert_row "$f"; n=$((n+1))
  done
  (( n )) || dr_row 0 "Certificates" "none installed yet"
  if (( n )) || [[ -x $ACME_BIN ]]; then
    if [[ -x $ACME_BIN ]]; then
      if crontab -l 2>/dev/null | grep -q 'acme\.sh'; then dr_row 0 "Renewal cron" "acme.sh is scheduled ($(acme_mode) validation for domains)"
      else dr_row 2 "Renewal cron" "no acme.sh line in root's crontab: certificates will expire"; dr_hint "~/.acme.sh/acme.sh --install-cronjob"; fi
      if dr_unit_exists cron || dr_unit_exists crond; then
        if systemctl is-active --quiet cron 2>/dev/null || systemctl is-active --quiet crond 2>/dev/null; then dr_row 0 "cron service" "running"; else dr_row 2 "cron service" "not running: no renewals"; dr_hint "systemctl enable --now cron"; fi
      fi
    elif (( n )); then dr_row 1 "acme.sh" "certificates exist but acme.sh is not installed (no automatic renewal)"; fi
  fi
}

# ---------- 7. DNS of our domains ----------
dr_dns_row() {   # label domain
  local label=$1 d=$2 got
  [[ -n $d ]] || return 0
  is_ip_ident "$d" && { dr_row 0 "$label" "uses the IP address itself"; return 0; }
  got=$(getent ahostsv4 "$d" 2>/dev/null | awk 'NR==1 {print $1}')
  if [[ -z $got ]]; then dr_row 2 "$label $d" "does not resolve"; dr_hint "add an A record to this server at your DNS provider"
  elif [[ -z $DR_IP ]]; then dr_row 0 "$label $d" "resolves to $got"
  elif [[ $got == "$DR_IP" ]]; then dr_row 0 "$label $d" "points to this server"
  else dr_row 1 "$label $d" "points to $got, not to this server (fine behind a CDN/proxy, otherwise fix the A record)"; fi
}
dr_dns() {
  dr_head "Domain names"
  if [[ $DR_OFFLINE == 1 ]]; then dr_row 0 "Domains" "skipped (--offline)"; return 0; fi
  local pd sd cdom hd nd
  pd=$(rw_env_domain 2>/dev/null)
  [[ -f $NG_SUB_FILE ]] && sd=$(tr -d ' \r\n' < "$NG_SUB_FILE")
  cdom=$(cfg_get "$BB_CONF" cabinet_domain); hd=$(cfg_get "$BB_CONF" hooks_domain)
  if [[ -s $RN_DIR/tls/fullchain.pem ]]; then nd=$(openssl x509 -in "$RN_DIR/tls/fullchain.pem" -noout -ext subjectAltName 2>/dev/null | grep -oE '(DNS:|IP Address:)[^, ]*' | head -1 | cut -d: -f2); fi
  if [[ -z ${pd:-}${sd:-}${cdom:-}${hd:-}${nd:-} ]]; then dr_row 0 "Domains" "none configured"; return 0; fi
  dr_dns_row "Panel" "${pd:-}"; dr_dns_row "Subscription" "${sd:-}"; dr_dns_row "Cabinet" "${cdom:-}"; dr_dns_row "Bot webhook" "${hd:-}"; dr_dns_row "Node" "${nd:-}"
}

# ---------- 8. firewall and open ports ----------
dr_ports() {
  dr_head "Firewall and ports"
  local p sp pub addr port risky="" listed=""
  if command -v ufw >/dev/null 2>&1; then
    if ufw_is_active; then
      dr_row 0 "UFW" "active"
      ufw status verbose 2>/dev/null | grep -q '^Default: *\(deny\|reject\) (incoming)' || { dr_row 1 "UFW default" "incoming is not 'deny'"; dr_hint "Firewall › Secure setup"; }
      for sp in $(detect_ssh_ports 2>/dev/null); do
        if ufw status 2>/dev/null | grep -qE "^${sp}(/tcp)?[[:space:]]+(ALLOW|LIMIT)"; then dr_row 0 "SSH port $sp" "allowed in UFW"
        else dr_row 2 "SSH port $sp" "no ALLOW/LIMIT rule: you can lock yourself out"; dr_hint "ufw limit $sp/tcp   (before the next reboot or ufw reload)"; fi
      done
    else dr_row 1 "UFW" "installed but not active"; dr_hint "Firewall › Secure setup"; fi
  else dr_row 1 "UFW" "not installed: every listening port is reachable"; dr_hint "Firewall › Secure setup"; fi
  pub=$(ss -ltn 2>/dev/null | awk 'NR>1 {print $4}' | grep -vE '^(127\.|\[::1\]|::1)' | sed -E 's/.*[:.]([0-9]+)$/\1/' | sort -un | tr '\n' ' ')
  if [[ -z $pub ]]; then dr_row 0 "Listening on all interfaces" "nothing"
  else
    for port in $pub; do
      case $port in 3306|5432|6379|27017|9200|2375|2376|11211) risky+="$port " ;; esac
    done
    dr_row 0 "Listening publicly" "${pub% }"
    if [[ -n $risky ]]; then dr_row 2 "Exposed service" "port(s) ${risky% }: a database/cache/Docker API is reachable from outside"; dr_hint "bind it to 127.0.0.1 in its compose file; server-setup --exposure shows what Docker publishes"; fi
  fi
}

# ---------- 9. services ----------
dr_services() {
  dr_head "Services"
  command -v systemctl >/dev/null 2>&1 || { dr_row 0 "Services" "skipped (no systemd)"; return 0; }
  local s lvl seen=0
  for s in ssh sshd fail2ban crowdsec cron crond chrony chronyd systemd-timesyncd docker unattended-upgrades; do
    dr_unit_exists "$s" || continue
    seen=$((seen+1)); lvl=1; case $s in ssh|sshd|docker) lvl=2 ;; esac
    if systemctl is-active --quiet "$s" 2>/dev/null; then dr_row 0 "$s" "active"; else dr_row "$lvl" "$s" "installed but not active"; dr_hint "systemctl status $s ; systemctl restart $s"; fi
  done
  (( seen )) || dr_row 0 "Services" "no known service installed"
}

# ---------- 10. logs ----------
dr_logs() {
  dr_head "Logs (last 24 hours)"
  command -v journalctl >/dev/null 2>&1 || { dr_row 0 "Journal" "skipped (no journalctl)"; return 0; }
  local n; n=$(journalctl -p err --since "24 hours ago" --no-pager -q 2>/dev/null | wc -l)
  if   (( n > 300 )); then dr_row 1 "Errors in journal" "$n line(s): something is failing repeatedly"; dr_hint "journalctl -p err --since '24 hours ago' | cut -c1-160 | sort | uniq -c | sort -rn | head"
  else dr_row 0 "Errors in journal" "$n line(s)"; fi
  n=$(journalctl -u ssh -u sshd --since "24 hours ago" --no-pager -q 2>/dev/null | grep -c 'Failed password')
  if   (( n > 500 )); then dr_row 1 "SSH failed logins" "$n failed password attempts in 24 hours"; dr_hint "Security › SSH hardening (keys only) and Fail2ban"
  else dr_row 0 "SSH failed logins" "$n"; fi
}

# ---------- 11. backups, monitoring, secrets ----------
dr_backup() {
  dr_head "Backups, alerts, secrets"
  local d newest age f mode have=0
  [[ -f $RW_DIR/.env || -f $RN_DIR/docker-compose.yml || -f "$(bb_dir)/.env" ]] && have=1
  d=$(bk_dir 2>/dev/null)
  newest=$(bk_list_dir "$d" 2>/dev/null | head -n 1)
  if [[ -n $newest && -f $d/$newest ]]; then
    age=$(( ( $(date +%s) - $(stat -c %Y "$d/$newest") ) / 86400 ))
    if   (( age > 8 )); then dr_row 2 "Newest backup" "${age} day(s) old"; dr_hint "Backup › Create now, and check the schedule"
    elif (( age > 2 )); then dr_row 1 "Newest backup" "${age} day(s) old"
    else dr_row 0 "Newest backup" "${age} day(s) old"; fi
  elif (( have )); then dr_row 1 "Backups" "none yet"; dr_hint "server-setup --backup"
  else dr_row 0 "Backups" "nothing to back up yet"; fi
  if (( have )); then
    if chk_backup; then dr_row 0 "Backup schedule" "timer enabled"; else dr_row 1 "Backup schedule" "no timer: backups happen only when you run them"; dr_hint "Backup › Schedule"; fi
  fi
  if notify_any 2>/dev/null; then dr_row 0 "Alerts" "a Telegram/notification channel is configured"; else dr_row 1 "Alerts" "no notification channel: you will not hear about a failure"; dr_hint "Monitor › Notifications"; fi
  if chk_monitor 2>/dev/null; then dr_row 0 "Health monitor" "timer enabled"; else dr_row 1 "Health monitor" "not enabled"; dr_hint "Monitor › Health checks"; fi
  for f in "$RW_DIR/.env" "$(bb_dir)/.env" "$SS_ETC/notify.conf" "$SS_ETC/main.conf" "$SS_ETC/bedolaga.conf" "$SS_ETC/update.token"; do
    [[ -f $f ]] || continue
    mode=$(stat -c %a "$f" 2>/dev/null)
    case $mode in
      600|400) : ;;
      *) dr_row 1 "Secrets file mode" "$f is $mode (should be 600)"; dr_hint "chmod 600 $f" ;;
    esac
  done
  [[ -d $SS_ETC ]] && { mode=$(stat -c %a "$SS_ETC" 2>/dev/null); [[ $mode == 700 ]] || { dr_row 1 "Config folder mode" "$SS_ETC is $mode (should be 700)"; dr_hint "chmod 700 $SS_ETC"; }; }
  return 0
}

# ---------- run ----------
dr_run() {
  DR_N=(0 0 0); DR_IP=""
  printf '\n  %sserver-setup %s · doctor · %s · %s%s\n' "$BOLD" "$VERSION" "$(hostname 2>/dev/null)" "$(date '+%Y-%m-%d %H:%M %Z')" "$RST"
  dr_sys; dr_net; dr_docker; dr_containers; dr_nginx; dr_certs; dr_dns; dr_ports; dr_services; dr_logs; dr_backup
  echo
  if   (( DR_N[2] )); then err "${DR_N[2]} problem(s), ${DR_N[1]} warning(s), ${DR_N[0]} ok. Fix the [FAIL] lines first; each has the way to fix it under it."
  elif (( DR_N[1] )); then warn "${DR_N[1]} warning(s), ${DR_N[0]} ok. Nothing is broken right now."
  else ok "All ${DR_N[0]} checks are fine."; fi
  (( DR_N[2] )) && return 2
  (( DR_N[1] )) && return 1
  return 0
}

dr_save_file() { echo "$SS_STATE/doctor-$(date +%Y%m%d-%H%M%S).txt"; }
dr_strip() { sed -e 's/\x1b\[[0-9;?]*[A-Za-z]//g' -e 's/\r//g'; }

dr_cli() {
  local save=0 a rc f
  for a in "$@"; do
    case $a in
      --save) save=1 ;;
      --offline) DR_OFFLINE=1 ;;
      *) err "Usage: --doctor [--save] [--offline]"; return 2 ;;
    esac
  done
  if (( save )); then
    f=$(dr_save_file); ss_dirs
    local old; old=$(umask); umask 077
    dr_run 2>&1 | dr_strip | tee "$f"; rc=${PIPESTATUS[0]}
    umask "$old"
    echo; info "Saved: $f (no secrets inside; safe to paste into a support request)"
    return "$rc"
  fi
  dr_run
}

dr_task() {
  section "Doctor"
  info "Reads the whole server and changes nothing. This takes a few seconds."
  dr_run
  echo; info "Text version for a support request: ${BOLD}server-setup --doctor --save${RST}"
  return 0
}
#<<END:doctor>>

# ---------- OS detection ----------
OS_FAMILY=""        # debian | rhel
detect_os() {
  if [[ ! -r ${SERVER_SETUP_OSRELEASE:-/etc/os-release} ]]; then
    err "Cannot detect OS (/etc/os-release missing)."; return 1
  fi
  # shellcheck disable=SC1090
  . "${SERVER_SETUP_OSRELEASE:-/etc/os-release}"
  local id="${ID:-}" like="${ID_LIKE:-}"
  case "$id" in
    ubuntu|debian) OS_ID="$id"; OS_FAMILY=debian ;;
    rhel|centos|rocky|almalinux|ol|fedora) OS_ID="$id"; OS_FAMILY=rhel ;;
    *)
      if   [[ "$like" == *ubuntu* ]]; then OS_ID="ubuntu"; OS_FAMILY=debian
      elif [[ "$like" == *debian* ]]; then OS_ID="debian"; OS_FAMILY=debian
      elif [[ "$like" == *rhel* || "$like" == *fedora* || "$like" == *centos* ]]; then OS_ID="$id"; OS_FAMILY=rhel
      else err "Unsupported OS: ${PRETTY_NAME:-unknown} (Ubuntu/Debian; RHEL family is experimental)."; return 1
      fi ;;
  esac
  OS_CODENAME="${UBUNTU_CODENAME:-${VERSION_CODENAME:-}}"
  OS_PRETTY="${PRETTY_NAME:-$id}"
  if [[ $OS_FAMILY == debian && -z $OS_CODENAME ]]; then err "Cannot determine OS codename."; return 1; fi
  [[ $OS_FAMILY == rhel ]] && warn "RHEL family detected: the Docker, Remnawave, backup and monitoring parts work in principle but are UNTESTED here. UFW, SSH and Fail2ban modules are Debian/Ubuntu only."
  return 0
}
# Docker repository id used on download.docker.com for the RHEL family
docker_rhel_repo() { case $OS_ID in fedora) echo fedora ;; rhel) echo rhel ;; *) echo centos ;; esac; }

# ---------- apt wrapper ----------
# Nothing may ever ask a question while packages are installed:
#  - DEBIAN_FRONTEND=noninteractive      no debconf dialogs
#  - --force-confdef/--force-confold     "config file changed, keep yours or the maintainer's?" is answered
#                                        automatically: YOUR file stays (sshd_config, docker daemon.json ...)
#  - NEEDRESTART_SUSPEND                 no "which services should be restarted?" screen at the end of an upgrade.
#                                        Services keep running; a reboot (see "reboot required") loads new libraries.
#  - UCF_FORCE_CONFFOLD                  same answer for ucf-managed files
#  - APT_LISTCHANGES_FRONTEND=none       no changelog pager
export DEBIAN_FRONTEND=noninteractive
export NEEDRESTART_MODE=a NEEDRESTART_SUSPEND=1 UCF_FORCE_CONFFOLD=1 APT_LISTCHANGES_FRONTEND=none
APT=(apt-get -o DPkg::Lock::Timeout=180 -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold -y)

# ============================================================
#  TASK: UPDATE & UPGRADE
# ============================================================
update_exec() {
  run "Updating package lists"       pm_update  || return 1
  run "Upgrading installed packages" pm_upgrade || return 1
  if [[ -f /var/run/reboot-required ]]; then
    warn "A reboot is required to finish applying updates."
  fi
  return 0
}

task_update() {
  section "System update & upgrade"
  steps_begin 2
  update_exec
  finish $?
}

# ============================================================
#  TASK: DOCKER
# ============================================================
DOCKER_SKIP=0; DOCKER_TEST=0; DOCKER_GROUP=0

# An earlier attempt (another script, the wrong distro name, an older version of this tool) can leave a Docker apt source
# that points to a different distro than this machine, e.g. download.docker.com/linux/ubuntu on Debian trixie. Every
# "apt update" then fails with 404 before the correct source can be written. Such files are moved aside (not deleted).
docker_stale_repo_fix() {
  local f d moved=0 mine="download.docker.com/linux/${OS_ID}"
  d="$SS_STATE/docker-stale-repos"
  for f in /etc/apt/sources.list.d/*.list /etc/apt/sources.list.d/*.sources; do
    [[ -f $f ]] || continue
    grep -q 'download\.docker\.com' "$f" 2>/dev/null || continue
    grep -qF "$mine" "$f" && continue
    mkdir -p "$d" && mv -f "$f" "$d/$(basename "$f").$(date +%Y%m%d-%H%M%S)" && { echo "moved $f (it pointed to another distro) to $d"; moved=1; }
  done
  if [[ -f /etc/apt/sources.list ]] && grep -v '^[[:space:]]*#' /etc/apt/sources.list | grep 'download\.docker\.com' | grep -qvF "$mine"; then
    mkdir -p "$d" && cp -a /etc/apt/sources.list "$d/sources.list.$(date +%Y%m%d-%H%M%S)"
    sed -i "\\|download\\.docker\\.com|{\\|${mine}|!s|^[[:space:]]*deb|# disabled by server-setup: deb|}" /etc/apt/sources.list && echo "commented out Docker lines for another distro in /etc/apt/sources.list"
  fi
  return 0
}

docker_remove_conflicts() {
  local pkgs=(docker.io docker-doc docker-compose docker-compose-v2 podman-docker containerd runc)
  local installed
  [[ ${OS_FAMILY:-debian} == debian ]] && docker_stale_repo_fix
  installed=$(dpkg --get-selections "${pkgs[@]}" 2>/dev/null | cut -f1)
  if [[ -n "$installed" ]]; then
    # shellcheck disable=SC2086
    "${APT[@]}" remove $installed
  fi
  return 0
}

docker_add_key() {
  install -m 0755 -d /etc/apt/keyrings
  curl -fsSL "https://download.docker.com/linux/${OS_ID}/gpg" -o /etc/apt/keyrings/docker.asc
  chmod a+r /etc/apt/keyrings/docker.asc
}

docker_add_repo() {
  cat > /etc/apt/sources.list.d/docker.sources <<EOF
Types: deb
URIs: https://download.docker.com/linux/${OS_ID}
Suites: ${OS_CODENAME}
Components: stable
Architectures: $(dpkg --print-architecture)
Signed-By: /etc/apt/keyrings/docker.asc
EOF
}

# Ask all questions up front so the progress display is never interrupted.
docker_prepare() {
  DOCKER_SKIP=0; DOCKER_TEST=0; DOCKER_GROUP=0
  detect_os || return 1
  info "Detected: ${BOLD}${OS_PRETTY}${RST} (${OS_ID}/${OS_CODENAME})"

  if command -v docker >/dev/null 2>&1; then
    warn "Docker is already installed: $(docker --version 2>/dev/null)"
    if ! confirm "Reinstall / update Docker anyway?"; then
      DOCKER_SKIP=1
      return 0
    fi
  fi

  if [[ -n "${SUDO_USER:-}" && "$SUDO_USER" != "root" ]]; then
    confirm "Add user '${SUDO_USER}' to the docker group?" && DOCKER_GROUP=1
  fi
  confirm "Run the hello-world test container at the end?" && DOCKER_TEST=1
  return 0
}

docker_count() {
  if (( DOCKER_SKIP )); then echo 0
  elif [[ $OS_FAMILY == rhel ]]; then echo $(( 5 + DOCKER_GROUP + DOCKER_TEST ))
  else echo $(( 8 + DOCKER_GROUP + DOCKER_TEST )); fi
}
docker_rhel_conflicts() { dnf -y remove docker docker-client docker-client-latest docker-common docker-latest docker-logrotate docker-engine 2>/dev/null; return 0; }
docker_rhel_repo_add() { curl -fsSL "https://download.docker.com/linux/$(docker_rhel_repo)/docker-ce.repo" -o /etc/yum.repos.d/docker-ce.repo; }

docker_exec() {
  (( DOCKER_SKIP )) && return 0
  if [[ $OS_FAMILY == rhel ]]; then
    run "Removing conflicting packages"        docker_rhel_conflicts                     || return 1
    run "Adding Docker repository"             docker_rhel_repo_add                      || return 1
    run "Installing Docker Engine + plugins"   "$PM" -y install docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin || return 1
    run "Enabling Docker service"              systemctl enable --now docker             || return 1
    run "Checking the installation"            docker version                            || return 1
    if (( DOCKER_GROUP )); then run "Adding ${SUDO_USER} to docker group" usermod -aG docker "$SUDO_USER" || return 1; fi
    if (( DOCKER_TEST )); then run "Running hello-world test container" docker run --rm hello-world || return 1; fi
    echo; ok "$(docker --version)"; ok "$(docker compose version)"
    return 0
  fi
  run "Removing conflicting packages"        docker_remove_conflicts                   || return 1
  run "Updating package lists"               apt_run 1 update                          || return 1
  run "Installing prerequisites"             apt_run 2 install ca-certificates curl   || return 1
  run "Adding Docker's official GPG key"     docker_add_key                            || return 1
  run "Adding Docker repository"             docker_add_repo                           || return 1
  run "Refreshing package lists (Docker)"    apt_run 1 update                          || return 1
  run "Installing Docker Engine + plugins"   apt_run 2 install \
      docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin || return 1
  run "Enabling Docker service"              systemctl enable --now docker             || return 1
  if (( DOCKER_GROUP )); then
    run "Adding ${SUDO_USER} to docker group" usermod -aG docker "$SUDO_USER"          || return 1
  fi
  if (( DOCKER_TEST )); then
    run "Running hello-world test container" docker run --rm hello-world               || return 1
  fi
  echo
  ok "$(docker --version)"
  ok "$(docker compose version)"
  (( DOCKER_GROUP )) && info "Log out and back in for the docker group to take effect."
  return 0
}

task_docker() {
  section "Docker installation"
  docker_prepare || return 1
  local n; n=$(docker_count)
  if (( n == 0 )); then info "Nothing to do."; return 0; fi
  echo
  steps_begin "$n"
  docker_exec
  finish $?
}

# ============================================================
#  TASK: REMNAWAVE PANEL
# ============================================================
RW_DIR="/opt/remnawave"
RW_RAW="https://raw.githubusercontent.com/remnawave/backend/refs/heads/main"
RW_DOMAIN=""

# Re-runs keep the old files as *.bak-<time> instead of overwriting them.
rw_prepare_dir() {
  mkdir -p "$RW_DIR" || return 1
  local ts f; ts=$(date +%Y%m%d-%H%M%S)
  for f in .env docker-compose.yml; do
    if [[ -f "$RW_DIR/$f" ]]; then mv "$RW_DIR/$f" "$RW_DIR/$f.bak-$ts" || return 1; fi
  done
  return 0
}

rw_download() {
  cd "$RW_DIR" || return 1
  curl -fsSL -o docker-compose.yml "$RW_RAW/docker-compose-prod.yml" || return 1
  curl -fsSL -o .env "$RW_RAW/.env.sample" || return 1
  chmod 600 .env
}

rw_gen_secrets() {
  cd "$RW_DIR" || return 1
  local v
  for v in APP_SECRET METRICS_PASS WEBHOOK_SECRET_HEADER; do
    sed -i "s/^${v}=.*/${v}=$(rand_hex 64)/" .env || return 1
  done
  ! grep -q '^APP_SECRET=change_me' .env        # fails if the placeholder survived
}

rw_gen_dbpass() {
  cd "$RW_DIR" || return 1
  local pw; pw=$(rand_hex 24)
  sed -i "s/^POSTGRES_PASSWORD=.*/POSTGRES_PASSWORD=${pw}/" .env || return 1
  sed -i "s|^\(DATABASE_URL=\"postgresql://postgres:\)[^@]*\(@.*\)|\1${pw}\2|" .env || return 1
  grep -q "^DATABASE_URL=\"postgresql://postgres:${pw}@" .env   # verify the URL really changed
}

rw_set_domains() {
  cd "$RW_DIR" || return 1
  [[ -z $RW_DOMAIN ]] && return 0        # no domain yet: FRONT_END_DOMAIN stays "*" (any origin), set it later in Domains & SSL
  sed -i "s|^FRONT_END_DOMAIN=.*|FRONT_END_DOMAIN=${RW_DOMAIN}|" .env || return 1
  sed -i "s|^SUB_PUBLIC_DOMAIN=.*|SUB_PUBLIC_DOMAIN=${RW_DOMAIN}/api/sub|" .env || return 1
  grep -q "^FRONT_END_DOMAIN=${RW_DOMAIN}\$" .env && grep -q "^SUB_PUBLIC_DOMAIN=${RW_DOMAIN}/api/sub\$" .env
}

rw_compose_up() {
  cd "$RW_DIR" || return 1
  compose_up
}

# Ask everything up front (domain etc.) so the progress display is never interrupted.
rw_prepare() {
  RW_DOMAIN=""
  if ! command -v docker >/dev/null 2>&1 || ! docker compose version >/dev/null 2>&1; then
    err "Docker / Docker Compose plugin not found. Run 'Install Docker' first."
    return 1
  fi
  if ! docker info >/dev/null 2>&1; then
    err "The Docker daemon is not running (try: systemctl start docker)."
    return 1
  fi

  if [[ -e "$RW_DIR/.env" || -e "$RW_DIR/docker-compose.yml" ]]; then
    warn "Existing files found in ${RW_DIR}."
    warn "Continuing creates NEW secrets and a NEW database password (old files are kept as *.bak-<time>)."
    warn "If the database volume already exists it keeps the OLD password and the panel will not connect."
    confirm "Continue anyway?" || { info "Cancelled."; return 1; }
    echo
  fi

  info "No domain yet? Press Enter on the next question: you can add it later in ${BOLD}Remnawave › Domains & SSL${RST}."
  local v
  while true; do
    printf '  %s?%s Panel domain (e.g. panel.example.com) %s(empty = no domain yet)%s\n  %s❯%s ' "$YEL" "$RST" "$GRY" "$RST" "$CYN" "$RST"
    IFS= read -r v || v=""
    v=${v//[[:space:]]/}; v=${v,,}; v=${v#http://}; v=${v#https://}; v=${v%%/*}
    if [[ -z $v ]]; then RW_DOMAIN=""; break; fi
    if ssl_ident_ok "$v"; then RW_DOMAIN=$v; break; fi
    err "Invalid domain. Example: panel.example.com (a public IPv4 address also works, with a short-lived certificate)"
  done

  echo
  if [[ -n $RW_DOMAIN ]]; then
    info "Panel domain : ${BOLD}${RW_DOMAIN}${RST}"
    info "Subscription : ${BOLD}${RW_DOMAIN}/api/sub${RST}"
  else
    info "Panel domain : ${BOLD}none yet${RST}  (FRONT_END_DOMAIN stays *, add the domain later)"
  fi
  info "Install dir  : ${BOLD}${RW_DIR}${RST}"
  echo
  confirm "Start installation?" 0 || { info "Cancelled."; return 1; }
  return 0
}

rw_count() { echo 6; }

rw_exec() {
  run "Creating ${RW_DIR}"                          rw_prepare_dir  || return 1
  run "Downloading compose file and .env template"  rw_download     || return 1
  run "Generating app / metrics / webhook secrets"  rw_gen_secrets  || return 1
  run "Generating database password"                rw_gen_dbpass   || return 1
  run "Setting panel & subscription domains"        rw_set_domains  || return 1
  run "Pulling images and starting containers"      rw_compose_up   || return 1
  return 0
}

rw_summary() {
  echo
  ok "Remnawave containers started in ${RW_DIR}"
  if [[ -n $RW_DOMAIN ]]; then
    info "The panel listens on ${BOLD}127.0.0.1:3000${RST} only, so a reverse proxy with SSL is needed for ${BOLD}${RW_DOMAIN}${RST}."
  else
    info "No domain yet: the panel listens on ${BOLD}127.0.0.1:3000${RST} only. For a temporary look, from your own computer run:"
    info "  ${BOLD}ssh -L 3000:127.0.0.1:3000 user@this-server${RST}   then open ${BOLD}http://localhost:3000${RST}"
    info "When the domain is ready: ${BOLD}Remnawave › Domains & SSL › Panel domain${RST} (sets it, then Nginx + SSL)."
  fi
  info "Config: ${RW_DIR}/.env   ·   Compose: ${RW_DIR}/docker-compose.yml"
}

# docker compose logs -f -t   (Ctrl+C stops the logs but keeps this tool running)
rw_follow_logs() {
  local dir=${1:-$RW_DIR}
  printf '\n  %sFollowing logs, press Ctrl+C to stop and return to the menu.%s\n\n' "$GRY" "$RST"
  trap ':' INT
  ( cd "$dir" && docker compose logs -f -t )
  trap on_int INT
}

task_remnawave() {
  section "Remnawave Panel"
  rw_prepare || return 1
  echo
  steps_begin "$(rw_count)"
  rw_exec; local rc=$?
  finish $rc
  if (( rc == 0 )); then
    rw_summary
    rw_follow_logs
  fi
}

# ============================================================
#  TASK: NGINX REVERSE PROXY + SSL (for Remnawave)
#  Follows: https://docs.rw/install/reverse-proxies/nginx
# ============================================================
NG_DIR="$RW_DIR/nginx"
NG_DOMAIN=""; NG_EMAIL=""; NG_UFW=0
ACME_BIN="/root/.acme.sh/acme.sh"
NG_RELOAD_CMD="docker exec remnawave-nginx nginx -s reload"

# Panel domain as saved in /opt/remnawave/.env (FRONT_END_DOMAIN)
rw_env_domain() {
  grep -m1 '^FRONT_END_DOMAIN=' "$RW_DIR/.env" 2>/dev/null | cut -d= -f2- | tr -d '\r "'
}

ng_open_ufw() {
  if is_ip_ident "$NG_DOMAIN"; then ufw allow 443/tcp && ufw allow 80/tcp comment 'acme.sh IP certificate issue/renewal' || return 1
  else ufw allow 443/tcp && acme_domain_ufw_allow || return 1; fi
  # With the Docker protection active, a published port also needs a "route allow".
  if grep -q '^# BEGIN UFW AND DOCKER$' "$FW_AFTER_RULES" 2>/dev/null; then
    ufw route allow proto tcp from any to any port 443
  fi
}

ng_install_deps() {
  pm_update || return 1
  pm_install cron socat || return 1
  systemctl enable --now cron 2>/dev/null || systemctl enable --now crond 2>/dev/null || true
}

# ---------- acme.sh helpers (shared by Nginx, Subscription Page and Node) ----------
# Email of the existing acme.sh account (empty if acme.sh is not set up yet)
acme_account_email() {
  grep -m1 '^ACCOUNT_EMAIL=' /root/.acme.sh/account.conf 2>/dev/null | cut -d= -f2- | tr -d "'\" "
}

# ---------- how a DOMAIN certificate is validated ----------
#  auto (default): http-01 on port 80 first; if that fails (or port 80 is taken), TLS-ALPN on port 8443.
#  http          : http-01 on port 80 only (what every CA supports, and the most reliable).
#  alpn          : TLS-ALPN on 8443 only (the Remnawave docs command; the CA must be able to reach 8443 -> 443).
# IP addresses always use http-01 on port 80 (Let's Encrypt short-lived profile), whatever is set here.
acme_mode() {
  local m=${ACME_MODE:-}
  [[ -n $m ]] || m=$(cfg_get "$MAIN_CONF" acme_mode auto)
  case $m in http|alpn|auto) printf '%s' "$m" ;; *) printf 'auto' ;; esac
}
# ports a domain certificate needs, as a space separated list: "80 8443"
acme_domain_ports() {
  case $(acme_mode) in http) echo "80" ;; alpn) echo "8443" ;; *) echo "80 8443" ;; esac
}
# "80/tcp and 8443/tcp" for prompts
acme_domain_ports_text() {
  case $(acme_mode) in http) echo "80/tcp" ;; alpn) echo "8443/tcp" ;; *) echo "80/tcp and 8443/tcp" ;; esac
}
# At least one validation port must be free (auto needs only one of the two).
acme_domain_ports_ok() {
  case $(acme_mode) in
    http) if port_in_use 80;   then err "Port 80 is already in use. It is needed for certificate issuance and renewal (http-01)."; return 1; fi ;;
    alpn) if port_in_use 8443; then err "Port 8443 is already in use. It is needed for certificate issuance and renewal."; return 1; fi ;;
    *)    if port_in_use 80 && port_in_use 8443; then err "Ports 80 and 8443 are both in use. One of them must be free for certificate issuance and renewal."; return 1; fi ;;
  esac
  return 0
}
# opens the validation ports of a domain certificate in UFW
acme_domain_ufw_allow() {
  local p
  for p in $(acme_domain_ports); do
    ufw allow "$p/tcp" comment 'acme.sh certificate issue/renewal' >/dev/null || return 1
  done
}

# acme_install EMAIL
acme_install() {
  export HOME=/root
  if [[ -x "$ACME_BIN" ]]; then
    echo "acme.sh is already installed, skipping."
    return 0
  fi
  local tmp rc; tmp=$(mktemp) || return 1
  curl -fsSL https://get.acme.sh -o "$tmp" || { rm -f "$tmp"; return 1; }
  sh "$tmp" "email=$1"; rc=$?
  rm -f "$tmp"
  (( rc == 0 )) && [[ -x "$ACME_BIN" ]]
}

# acme_issue DOMAIN KEYFILE FULLCHAIN [RELOADCMD]   (same flags as the Remnawave docs)
# acme.sh's exit code is ignored on purpose: on a first run its reload hook fails because the
# target container does not exist yet, and an unchanged certificate makes it "skip" with code 2.
# Success means: both certificate files exist.
acme_issue() {
  export HOME=/root
  if is_ip_ident "$1"; then acme_issue_ip "$@"; return; fi
  local mode rc=1; mode=$(acme_mode)
  # http-01 on port 80 (needs socat for acme.sh's own listener)
  if [[ $mode != alpn ]] && ! port_in_use 80; then
    if command -v socat >/dev/null 2>&1 || pm_install socat; then
      if ufw_is_active && ! ufw status 2>/dev/null | grep -qE '^80(/tcp)?[[:space:]]+ALLOW'; then
        echo "warning: UFW is active and port 80/tcp is not allowed; http-01 validation will fail until it is"
      fi
      "$ACME_BIN" --issue --standalone --httpport 80 -d "$1" --key-file "$2" --fullchain-file "$3" \
        ${4:+--reloadcmd "$4"} 2>&1 | acme_progress
      rc=${PIPESTATUS[0]}
      # rc 2 = "already issued, not due for renewal yet": fine, the next step copies the existing
      # certificate to the target files (they may be missing after a reinstall).
      (( rc == 0 || rc == 2 )) && return 0
      [[ $mode == http ]] && return 1
      echo "http-01 on port 80 failed; trying TLS-ALPN on port 8443 ..."
    elif [[ $mode == http ]]; then
      echo "socat is required for http-01 validation"; return 1
    fi
  elif [[ $mode == http ]]; then
    echo "port 80 is in use: http-01 validation needs it"; return 1
  fi
  if port_in_use 8443; then echo "port 8443 is in use: TLS-ALPN validation needs it"; return 1; fi
  "$ACME_BIN" --issue --standalone -d "$1" --key-file "$2" --fullchain-file "$3" \
    --alpn --tlsport 8443 ${4:+--reloadcmd "$4"} 2>&1 | acme_progress
  rc=${PIPESTATUS[0]}
  (( rc == 0 || rc == 2 ))
}

# Certificate for an IP address: Let's Encrypt only, "shortlived" profile, http-01 on port 80 (acme.sh standalone needs socat).
# --days 3: acme.sh renews when 3 days are left, and its daily cron job is frequent enough for a 6-day certificate.
acme_issue_ip() {
  local ip=$1 key=$2 full=$3 reload=${4:-} rc
  command -v socat >/dev/null 2>&1 || pm_install socat || { echo "socat is required for the IP certificate"; return 1; }
  if ! "$ACME_BIN" --help 2>&1 | grep -q -- '--certificate-profile'; then
    "$ACME_BIN" --upgrade 2>&1 | tail -n 3
    "$ACME_BIN" --help 2>&1 | grep -q -- '--certificate-profile' || { echo "this acme.sh is too old for IP certificates (no --certificate-profile)"; return 1; }
  fi
  if port_in_use 80; then echo "port 80 is in use: the IP certificate is validated (and renewed) over port 80"; return 1; fi
  if ufw_is_active && ! ufw status 2>/dev/null | grep -qE '^80(/tcp)?[[:space:]]+ALLOW'; then
    echo "warning: UFW is active and port 80/tcp is not allowed; the validation will fail until it is"
  fi
  "$ACME_BIN" --issue --server letsencrypt --standalone --httpport 80 -d "$ip" --certificate-profile shortlived --days 3 \
    --key-file "$key" --fullchain-file "$full" ${reload:+--reloadcmd "$reload"} 2>&1 | acme_progress
  rc=${PIPESTATUS[0]}
  (( rc == 0 || rc == 2 ))
}

# acme_install_cert DOMAIN KEYFILE FULLCHAIN [RELOADCMD]
acme_install_cert() {
  export HOME=/root
  "$ACME_BIN" --install-cert -d "$1" --key-file "$2" --fullchain-file "$3" \
    ${4:+--reloadcmd "$4"}
  [[ -s "$2" && -s "$3" ]]
}

ng_install_acme() { acme_install "$NG_EMAIL"; }

ng_make_dir() { mkdir -p "$NG_DIR"; }

ng_issue_cert()   { acme_issue "$NG_DOMAIN" "$NG_DIR/privkey.key" "$NG_DIR/fullchain.pem" "$NG_RELOAD_CMD"; }
ng_install_cert() { acme_install_cert "$NG_DOMAIN" "$NG_DIR/privkey.key" "$NG_DIR/fullchain.pem" "$NG_RELOAD_CMD"; }

ng_write_conf() {
  local f="$NG_DIR/nginx.conf"
  if [[ -f "$f" ]]; then cp -a "$f" "$f.bak-$(date +%Y%m%d-%H%M%S)"; fi
  cat > "$f" <<'EOF'
upstream remnawave {
    server remnawave:3000;
}

map $http_upgrade $connection_upgrade {
    default upgrade;
    ""      close;
}

server {
    server_name REPLACE_WITH_YOUR_DOMAIN;

    listen 443 ssl reuseport;
    listen [::]:443 ssl reuseport;
    http2 on;

    location / {
        proxy_http_version 1.1;
        proxy_pass http://remnawave;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection $connection_upgrade;
    }

    # SSL (Mozilla Intermediate profile)
    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_ciphers ECDHE-ECDSA-AES128-GCM-SHA256:ECDHE-RSA-AES128-GCM-SHA256:ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384:ECDHE-ECDSA-CHACHA20-POLY1305:ECDHE-RSA-CHACHA20-POLY1305:DHE-RSA-AES128-GCM-SHA256:DHE-RSA-AES256-GCM-SHA384:DHE-RSA-CHACHA20-POLY1305;
    ssl_session_timeout 1d;
    ssl_session_cache shared:MozSSL:10m;
    ssl_session_tickets off;

    ssl_certificate "/etc/nginx/ssl/fullchain.pem";
    ssl_certificate_key "/etc/nginx/ssl/privkey.key";
    ssl_trusted_certificate "/etc/nginx/ssl/fullchain.pem";

    ssl_stapling on;
    ssl_stapling_verify on;
    resolver 1.1.1.1 1.0.0.1 8.8.8.8 8.8.4.4 208.67.222.222 208.67.220.220 valid=60s;
    resolver_timeout 2s;

    # Gzip
    gzip on;
    gzip_vary on;
    gzip_proxied any;
    gzip_comp_level 6;
    gzip_buffers 16 8k;
    gzip_http_version 1.1;
    gzip_min_length 256;
    gzip_types
        text/plain
        text/css
        text/xml
        text/javascript
        application/javascript
        application/x-javascript
        application/json
        application/xml
        application/rss+xml
        application/atom+xml
        application/xhtml+xml
        application/manifest+json
        application/wasm
        image/svg+xml
        font/ttf
        font/otf
        application/vnd.ms-fontobject;
}

# Reject TLS handshakes for any other hostname / direct IP access
server {
    listen 443 ssl default_server;
    listen [::]:443 ssl default_server;
    server_name _;
    ssl_reject_handshake on;
}
EOF
  sed -i "s/REPLACE_WITH_YOUR_DOMAIN/${NG_DOMAIN}/" "$f" || return 1
  if is_ip_ident "$NG_DOMAIN"; then
    # Clients send no hostname when they connect to an IP, so this site must be the default one; the "reject every other
    # name" block would otherwise refuse them. Let's Encrypt IP certificates have no OCSP responder: stapling is dropped.
    sed -i -e 's/ssl reuseport;/ssl reuseport default_server;/' -e '/^# Reject TLS handshakes/,$d' -e '/^    ssl_stapling/d' "$f" || return 1
  fi
  ng_sub_reapply_conf     # keep the subscription page block if it was added before
  bc_ng_reapply_conf      # keep the bedolaga-bot sites (cabinet, webhook) if they were added before
}

ng_write_compose() {
  local f="$NG_DIR/docker-compose.yml"
  if [[ -f "$f" ]]; then cp -a "$f" "$f.bak-$(date +%Y%m%d-%H%M%S)"; fi
  cat > "$f" <<'EOF'
services:
  remnawave-nginx:
    image: nginx:1.30
    container_name: remnawave-nginx
    hostname: remnawave-nginx
    volumes:
      - ./nginx.conf:/etc/nginx/conf.d/default.conf:ro
      - ./fullchain.pem:/etc/nginx/ssl/fullchain.pem:ro
      - ./privkey.key:/etc/nginx/ssl/privkey.key:ro
    restart: always
    ports:
      - '0.0.0.0:443:443'
    networks:
      - remnawave-network

networks:
  remnawave-network:
    name: remnawave-network
    driver: bridge
    external: true
EOF
  ng_sub_reapply_compose  # keep the subscription page certificate mounts
  bc_ng_reapply_compose   # keep the bedolaga-bot sites' mounts
}

ng_start() {
  cd "$NG_DIR" || return 1
  docker compose up -d --force-recreate || return 1
  local i
  for (( i = 0; i < 20; i++ )); do
    [[ "$(docker inspect -f '{{.State.Running}}' remnawave-nginx 2>/dev/null)" == "true" ]] && break
    sleep 1
  done
  sleep 2
  docker exec remnawave-nginx nginx -t
}

# Ask everything up front (domain, email, firewall) so the progress display is never interrupted.
ng_prepare() {
  NG_DOMAIN=""; NG_EMAIL=""; NG_UFW=0
  if ! command -v docker >/dev/null 2>&1 || ! docker info >/dev/null 2>&1; then
    err "Docker is missing or its daemon is not running."
    return 1
  fi
  if ! docker network inspect remnawave-network >/dev/null 2>&1; then
    err "Docker network 'remnawave-network' not found. Install the Remnawave Panel first."
    return 1
  fi
  if [[ "$(docker inspect -f '{{.State.Running}}' remnawave 2>/dev/null)" != "true" ]]; then
    err "The 'remnawave' container is not running. Install/start the Remnawave Panel first."
    return 1
  fi

  if port_in_use 443; then
    if docker inspect remnawave-nginx >/dev/null 2>&1; then
      warn "An existing 'remnawave-nginx' container was found; it will be recreated."
    else
      err "Port 443 is already in use by another service."
      return 1
    fi
  fi

  local d; d=$(rw_env_domain)
  if ssl_ident_ok "$d" && confirm "Use the panel address '${d}' for Nginx and SSL?" 0; then
    NG_DOMAIN=$d
  else
    ask_ssl_target "Domain for Nginx + SSL (e.g. panel.example.com)" || { info "Cancelled."; return 1; }
    NG_DOMAIN=$REPLY_DOMAIN
  fi
  if is_ip_ident "$NG_DOMAIN"; then
    if port_in_use 80; then err "Port 80 is already in use. An IP certificate is validated (and renewed) over port 80."; return 1; fi
  else
    acme_domain_ports_ok || return 1
  fi

  case "$NG_DOMAIN" in
    *.ru|*.su|*.xn--p1ai)
      warn "ZeroSSL does not support .ru / .su / .рф domains (see the Remnawave docs)."
      confirm "Continue anyway?" || { info "Cancelled."; return 1; } ;;
  esac

  ask_email "Email for the SSL certificate account" || { info "Cancelled."; return 1; }
  NG_EMAIL=$REPLY_EMAIL

  if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -q '^Status: active'; then
    if is_ip_ident "$NG_DOMAIN"; then
      warn "UFW is active; ports 443 and 80 must be open."
      confirm "Open 443/tcp and 80/tcp in UFW now?" 0 && NG_UFW=1
    else
      warn "UFW is active; ports 443 and $(acme_domain_ports_text) must be open."
      confirm "Open 443/tcp and $(acme_domain_ports_text) in UFW now?" 0 && NG_UFW=1
    fi
  fi

  echo
  if is_ip_ident "$NG_DOMAIN"; then
    info "IP address  : ${BOLD}${NG_DOMAIN}${RST}  (Let's Encrypt short-lived certificate)"
  else
    info "Domain      : ${BOLD}${NG_DOMAIN}${RST}"
  fi
  info "Email       : ${BOLD}${NG_EMAIL}${RST}"
  info "Install dir : ${BOLD}${NG_DIR}${RST}"
  if is_ip_ident "$NG_DOMAIN"; then
    warn "The certificate lasts about 6 days; acme.sh renews it every 3-4 days over port 80, which must stay free and open."
    warn "Anyone who opens https://${NG_DOMAIN}/ reaches the panel login: the 'reject unknown host names' protection is switched off, because clients send no host name for an IP."
    warn "Only one site can use the bare IP; other sites (subscription page, cabinet) keep their own domains."
  else
    warn "The DNS A record of ${NG_DOMAIN} must already point to this server."
  fi
  echo
  confirm "Start installation?" 0 || { info "Cancelled."; return 1; }
  return 0
}

ng_count() { echo $(( 8 + NG_UFW )); }

ng_exec() {
  if (( NG_UFW )); then
    run "Opening the ports in UFW"                  ng_open_ufw      || return 1
  fi
  run "Installing cron and socat"                 ng_install_deps  || return 1
  run "Installing acme.sh"                        ng_install_acme  || return 1
  run "Creating ${NG_DIR}"                        ng_make_dir      || return 1
  run "Issuing SSL certificate for ${NG_DOMAIN}"  ng_issue_cert    || return 1
  run "Installing certificate files"              ng_install_cert  || return 1
  run "Writing nginx.conf"                        ng_write_conf    || return 1
  run "Writing docker-compose.yml"                ng_write_compose || return 1
  run "Starting the Nginx container"              ng_start         || return 1
  return 0
}

ng_summary() {
  echo
  ok "Nginx is running with SSL for ${NG_DOMAIN}"
  info "Open ${BOLD}https://${NG_DOMAIN}${RST} to reach the panel login page."
  if is_ip_ident "$NG_DOMAIN"; then info "acme.sh renews the IP certificate automatically every 3-4 days; keep port 80 open and free."
  else info "acme.sh renews the certificate automatically; keep port $(acme_domain_ports_text) open and free (validation method: $(acme_mode))."; fi
}

task_nginx() {
  section "Nginx reverse proxy + SSL"
  ng_prepare || return 1
  echo
  steps_begin "$(ng_count)"
  ng_exec; local rc=$?
  finish $rc
  if (( rc == 0 )); then
    ng_summary
    if [[ -f $RW_DIR/.env && $(rw_env_domain) != "$NG_DOMAIN" ]]; then
      if confirm "Save ${NG_DOMAIN} as the panel domain in ${RW_DIR}/.env and restart the panel?" 0; then
        pd_apply "$NG_DOMAIN"
      fi
    fi
    rw_follow_logs "$NG_DIR"
  fi
}

# ============================================================
#  TASK: SUBSCRIPTION PAGE (bundled), Nginx variant
#  Follows: https://docs.rw/install/subscription-page/bundled
#  It EDITS the existing nginx.conf / compose of the Nginx task (never replaces them).
# ============================================================
SP_DIR="$RW_DIR/subscription"
NG_SUB_FILE="$NG_DIR/.sub-domain"     # remembers the subscription domain across Nginx re-runs
SP_DOMAIN=""; SP_EMAIL=""; SP_TOKEN=""

ng_sub_certs_ok() { [[ -s "$NG_DIR/subdomain_fullchain.pem" && -s "$NG_DIR/subdomain_privkey.key" ]]; }

# The server block for the subscription domain (same TLS profile as the panel block).
ng_sub_server_block() {   # $1 = domain
  sed "s/REPLACE_SUB_DOMAIN/$1/" <<'EOF'
server {
    server_name REPLACE_SUB_DOMAIN;

    listen 443 ssl;
    listen [::]:443 ssl;
    http2 on;

    location / {
        proxy_http_version 1.1;
        proxy_pass http://remnawave-subscription-page;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_set_header X-Forwarded-Host $host;
        proxy_set_header X-Forwarded-Port $server_port;
        proxy_send_timeout 60s;
        proxy_read_timeout 60s;
    }

    # SSL (Mozilla Intermediate profile)
    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_ciphers ECDHE-ECDSA-AES128-GCM-SHA256:ECDHE-RSA-AES128-GCM-SHA256:ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384:ECDHE-ECDSA-CHACHA20-POLY1305:ECDHE-RSA-CHACHA20-POLY1305:DHE-RSA-AES128-GCM-SHA256:DHE-RSA-AES256-GCM-SHA384:DHE-RSA-CHACHA20-POLY1305;
    ssl_session_timeout 1d;
    ssl_session_cache shared:MozSSL:10m;
    ssl_session_tickets off;

    ssl_certificate "/etc/nginx/ssl/subdomain_fullchain.pem";
    ssl_certificate_key "/etc/nginx/ssl/subdomain_privkey.key";
    ssl_trusted_certificate "/etc/nginx/ssl/subdomain_fullchain.pem";

    ssl_stapling on;
    ssl_stapling_verify on;
    resolver 1.1.1.1 1.0.0.1 8.8.8.8 8.8.4.4 208.67.222.222 208.67.220.220 valid=60s;
    resolver_timeout 2s;

    # Gzip
    gzip on;
    gzip_vary on;
    gzip_proxied any;
    gzip_comp_level 6;
    gzip_buffers 16 8k;
    gzip_http_version 1.1;
    gzip_min_length 256;
    gzip_types
        text/plain
        text/css
        text/xml
        text/javascript
        application/javascript
        application/x-javascript
        application/json
        application/xml
        application/rss+xml
        application/atom+xml
        application/xhtml+xml
        application/manifest+json
        application/wasm
        image/svg+xml
        font/ttf
        font/otf
        application/vnd.ms-fontobject;
}
EOF
}

# Idempotent: adds the upstream (top) and the server block (bottom) only when missing.
ng_sub_conf_apply() {   # DOMAIN [nobackup]
  local d=$1 f="$NG_DIR/nginx.conf" need=0
  [[ -f $f ]] || return 1
  grep -q '^upstream remnawave-subscription-page' "$f" || need=1
  grep -q "server_name ${d};" "$f" || need=1
  if (( need )) && [[ ${2:-} != nobackup ]]; then
    cp -a "$f" "$f.bak-$(date +%Y%m%d-%H%M%S)" || return 1
  fi
  if ! grep -q '^upstream remnawave-subscription-page' "$f"; then
    sed -i '1i upstream remnawave-subscription-page {\n    server remnawave-subscription-page:3010;\n}\n' "$f" || return 1
  fi
  if ! grep -q "server_name ${d};" "$f"; then
    { echo; ng_sub_server_block "$d"; } >> "$f" || return 1
  fi
  grep -q '^upstream remnawave-subscription-page' "$f" && grep -q "server_name ${d};" "$f"
}

# Idempotent: mounts the two subscription certificate files into the Nginx container.
ng_sub_compose_apply() {   # [nobackup]
  local f="$NG_DIR/docker-compose.yml"
  [[ -f $f ]] || return 1
  if ! grep -q 'subdomain_fullchain.pem' "$f"; then
    if [[ ${1:-} != nobackup ]]; then cp -a "$f" "$f.bak-$(date +%Y%m%d-%H%M%S)" || return 1; fi
    sed -i '/\.\/privkey\.key:\/etc\/nginx\/ssl\/privkey\.key:ro/a\      - ./subdomain_fullchain.pem:/etc/nginx/ssl/subdomain_fullchain.pem:ro\n      - ./subdomain_privkey.key:/etc/nginx/ssl/subdomain_privkey.key:ro' "$f" || return 1
  fi
  grep -q 'subdomain_fullchain.pem' "$f" && grep -q 'subdomain_privkey.key' "$f"
}

# Re-running the Nginx task rewrites both files; put the subscription parts back.
ng_sub_reapply_conf() {
  [[ -s "$NG_SUB_FILE" ]] && ng_sub_certs_ok || return 0
  ng_sub_conf_apply "$(cat "$NG_SUB_FILE")" nobackup
}
ng_sub_reapply_compose() {
  [[ -s "$NG_SUB_FILE" ]] && ng_sub_certs_ok || return 0
  ng_sub_compose_apply nobackup
}

sp_set_panel_domain() {
  cd "$RW_DIR" || return 1
  cp -a .env ".env.bak-$(date +%Y%m%d-%H%M%S)" || return 1
  sed -i "s|^SUB_PUBLIC_DOMAIN=.*|SUB_PUBLIC_DOMAIN=${SP_DOMAIN}|" .env || return 1
  grep -q "^SUB_PUBLIC_DOMAIN=${SP_DOMAIN}\$" .env
}

# Same effect as the docs' "docker compose down remnawave && docker compose up -d"
sp_restart_panel() {
  cd "$RW_DIR" || return 1
  docker compose up -d --force-recreate remnawave || return 1
  local i
  for (( i = 0; i < 30; i++ )); do
    [[ "$(docker inspect -f '{{.State.Running}}' remnawave 2>/dev/null)" == "true" ]] && return 0
    sleep 1
  done
  echo "The 'remnawave' container did not come back up."
  return 1
}

sp_write_files() {
  mkdir -p "$SP_DIR" && cd "$SP_DIR" || return 1
  local ts; ts=$(date +%Y%m%d-%H%M%S)
  [[ -f docker-compose.yml ]] && { cp -a docker-compose.yml "docker-compose.yml.bak-$ts" || return 1; }
  [[ -f .env ]]               && { cp -a .env ".env.bak-$ts" || return 1; }
  cat > docker-compose.yml <<'EOF'
services:
  remnawave-subscription-page:
    image: remnawave/subscription-page:latest
    container_name: remnawave-subscription-page
    hostname: remnawave-subscription-page
    restart: always
    env_file:
      - .env
    ports:
      - '127.0.0.1:3010:3010'
    networks:
      - remnawave-network

networks:
  remnawave-network:
    driver: bridge
    external: true
EOF
  : > .env && chmod 600 .env || return 1        # the API token lives here
  cat > .env <<EOF
APP_PORT=3010
REMNAWAVE_PANEL_URL=http://remnawave:3000
REMNAWAVE_API_TOKEN=${SP_TOKEN}
EOF
}

sp_start() { cd "$SP_DIR" && compose_up; }

sp_issue_cert()   { acme_issue "$SP_DOMAIN" "$NG_DIR/subdomain_privkey.key" "$NG_DIR/subdomain_fullchain.pem" "$NG_RELOAD_CMD"; }
sp_install_cert() { acme_install_cert "$SP_DOMAIN" "$NG_DIR/subdomain_privkey.key" "$NG_DIR/subdomain_fullchain.pem" "$NG_RELOAD_CMD"; }

# Snapshot the live Nginx files so a bad config can be undone without downtime.
sp_snapshot() {
  mkdir -p "$NG_DIR/.sp-backup" || return 1
  cp -a "$NG_DIR/nginx.conf" "$NG_DIR/docker-compose.yml" "$NG_DIR/.sp-backup/" || return 1
  rm -f "$NG_DIR/.sp-backup/.sub-domain"
  if [[ -f "$NG_SUB_FILE" ]]; then cp -a "$NG_SUB_FILE" "$NG_DIR/.sp-backup/.sub-domain" || return 1; fi
  return 0
}

sp_restore_nginx() {
  cp -a "$NG_DIR/.sp-backup/nginx.conf" "$NG_DIR/.sp-backup/docker-compose.yml" "$NG_DIR/" || return 1
  if [[ -f "$NG_DIR/.sp-backup/.sub-domain" ]]; then
    cp -a "$NG_DIR/.sp-backup/.sub-domain" "$NG_SUB_FILE"
  else
    rm -f "$NG_SUB_FILE"
  fi
}

sp_nginx_conf() {
  sp_snapshot || return 1
  ng_sub_conf_apply "$SP_DOMAIN" || return 1
  echo "$SP_DOMAIN" > "$NG_SUB_FILE"
}

sp_nginx_compose() { ng_sub_compose_apply; }

# nginx -t in a throw-away container with EVERY certificate file in the Nginx folder (and the cabinet's web folder) mounted,
# so sites added by other tasks (subscription page, bedolaga cabinet / webhook) never make the test fail.
ng_test_conf() {
  local img f w=/srv/cabinet; local -a v=()
  img=$(awk '$1=="image:" {print $2; exit}' "$NG_DIR/docker-compose.yml")
  v+=(-v "$NG_DIR/nginx.conf:/etc/nginx/conf.d/default.conf:ro")
  for f in "$NG_DIR"/*.pem "$NG_DIR"/*.key; do [[ -f $f ]] && v+=(-v "$f:/etc/nginx/ssl/${f##*/}:ro"); done
  declare -F bc_web >/dev/null && w=$(bc_web)
  [[ -d $w ]] && v+=(-v "$w:$w:ro")
  docker run --rm --network remnawave-network "${v[@]}" "${img:-nginx:1.30}" nginx -t
}

# Validate the new config in a throw-away container BEFORE touching the live proxy.
sp_nginx_test() {
  local rc
  ng_test_conf; rc=$?
  if (( rc != 0 )); then
    echo "New Nginx config is invalid, restoring the previous files (the live proxy was not touched)."
    sp_restore_nginx
    return 1
  fi
}

# Ask everything up front so the progress display is never interrupted.
sp_prepare() {
  SP_DOMAIN=""; SP_EMAIL=""; SP_TOKEN=""
  if ! command -v docker >/dev/null 2>&1 || ! docker info >/dev/null 2>&1; then
    err "Docker is missing or its daemon is not running."; return 1
  fi
  if [[ ! -f "$RW_DIR/.env" ]]; then
    err "Panel files not found in ${RW_DIR}. Install the Remnawave Panel first."; return 1
  fi
  if ! docker network inspect remnawave-network >/dev/null 2>&1; then
    err "Docker network 'remnawave-network' not found. Install the Remnawave Panel first."; return 1
  fi
  if [[ "$(docker inspect -f '{{.State.Running}}' remnawave 2>/dev/null)" != "true" ]]; then
    err "The 'remnawave' container is not running. Start the Remnawave Panel first."; return 1
  fi
  local ng_ok=1
  [[ -f "$NG_DIR/nginx.conf" && -f "$NG_DIR/docker-compose.yml" ]] || ng_ok=0
  docker inspect remnawave-nginx >/dev/null 2>&1 || ng_ok=0
  if (( ! ng_ok )); then
    err "Nginx for Remnawave not found. Run 'Nginx Proxy + SSL' first (this follows the Nginx variant of the docs)."
    return 1
  fi
  acme_domain_ports_ok || return 1
  if [[ -f "$SP_DIR/docker-compose.yml" ]]; then
    warn "A subscription page already exists in ${SP_DIR}. Its files will be backed up and replaced."
    confirm "Continue?" || { info "Cancelled."; return 1; }
    echo
  fi

  local panel_domain ok_d=0
  panel_domain=$(rw_env_domain)
  while (( ! ok_d )); do
    ask_domain "Subscription page domain (e.g. sub.example.com)" || { info "Cancelled."; return 1; }
    if [[ $REPLY_DOMAIN == "$panel_domain" ]]; then
      err "It must differ from the panel domain (${panel_domain}); sub-paths are not supported by Remnawave."
    else
      ok_d=1
    fi
  done
  SP_DOMAIN=$REPLY_DOMAIN
  zone_check "$SP_DOMAIN" || { info "Cancelled."; return 1; }

  SP_EMAIL=$(acme_account_email)
  if [[ -z $SP_EMAIL && ! -x $ACME_BIN ]]; then
    ask_email "Email for the SSL certificate account" || { info "Cancelled."; return 1; }
    SP_EMAIL=$REPLY_EMAIL
  fi

  echo
  info "The API token is created inside the panel:"
  info "  1. open ${BOLD}https://${panel_domain:-your-panel-domain}${RST} and finish the first-time registration"
  info "  2. go to ${BOLD}Settings → API Tokens${RST} and create a token"
  info "  3. paste it below"
  echo
  local tok_ok=0
  while (( ! tok_ok )); do
    ask_secret "API token"
    [[ -n $REPLY_SECRET ]] || { info "Cancelled."; return 1; }
    if (( ${#REPLY_SECRET} < 20 )); then err "That is too short to be an API token."; else tok_ok=1; fi
  done
  SP_TOKEN=$REPLY_SECRET

  echo
  info "Subscription domain : ${BOLD}${SP_DOMAIN}${RST}   (panel SUB_PUBLIC_DOMAIN will be set to it)"
  info "API token           : ${BOLD}${SP_TOKEN:0:6}…${RST} (${#SP_TOKEN} characters)"
  info "Install dir         : ${BOLD}${SP_DIR}${RST}"
  warn "The DNS A record of ${SP_DOMAIN} must already point to this server."
  warn "The panel container is restarted (a few seconds of downtime) and Nginx is recreated."
  echo
  confirm "Start installation?" 0 || { info "Cancelled."; return 1; }
  return 0
}

sp_count() { echo 11; }

sp_exec() {
  run "Setting SUB_PUBLIC_DOMAIN in the panel .env"      sp_set_panel_domain || return 1
  run "Restarting the panel container"                    sp_restart_panel    || return 1
  run "Writing subscription page compose and .env"        sp_write_files      || return 1
  run "Starting the subscription page container"          sp_start            || return 1
  run "Installing acme.sh"                                acme_install "$SP_EMAIL" || return 1
  run "Issuing SSL certificate for ${SP_DOMAIN}"          sp_issue_cert       || return 1
  run "Installing certificate files"                      sp_install_cert     || return 1
  run "Adding the Nginx upstream and server block"        sp_nginx_conf       || return 1
  run "Mounting the certificates in the Nginx compose"    sp_nginx_compose    || { sp_restore_nginx; return 1; }
  run "Testing the new Nginx config (live proxy untouched)" sp_nginx_test     || return 1
  run "Restarting Nginx"                                  ng_start            || return 1
  return 0
}

sp_summary() {
  echo
  ok "Subscription page is running for ${SP_DOMAIN}"
  info "Users open ${BOLD}https://${SP_DOMAIN}/<shortUuid>${RST}"
  info "Customise it in the panel: Subpage Builder (apps, texts, branding)."
  info "Config: ${SP_DIR}/.env   ·   Nginx: ${NG_DIR}/nginx.conf"
}

task_subscription() {
  section "Subscription page (bundled)"
  sp_prepare || return 1
  echo
  steps_begin "$(sp_count)"
  sp_exec; local rc=$?
  finish $rc
  if (( rc == 0 )); then
    sp_summary
    rw_follow_logs "$SP_DIR"
  fi
}

# ============================================================
#  TASK: REMNAWAVE NODE (runs on a SEPARATE server)
#  Follows: https://docs.rw/install/remnawave-node
#  Extra: a tls/ folder inside the node folder with an acme.sh certificate.
# ============================================================
RN_DIR="/opt/remnanode"
RN_COMPOSE=""; RN_PORT=""; RN_SSL=0; RN_DOMAIN=""; RN_EMAIL=""
RN_PANEL_IP=""; RN_OPEN8443=0; RN_UFW=0; RN_MOUNT=0
RN_RELOAD_CMD="docker restart remnanode >/dev/null 2>&1 || true"

# Port from a pasted / saved node compose (NODE_PORT=2222 or NODE_PORT: 2222); reads stdin.
node_port_from_stdin() {
  grep -oE 'NODE_PORT[=:][[:space:]]*"?[0-9]+' | grep -oE '[0-9]+$' | head -1
}

ufw_is_active() { command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -q '^Status: active'; }

rn_make_dir() { mkdir -p "$RN_DIR/tls" && chmod 700 "$RN_DIR/tls"; }

rn_write_compose() {
  cd "$RN_DIR" || return 1
  if [[ -f docker-compose.yml ]]; then
    cp -a docker-compose.yml "docker-compose.yml.bak-$(date +%Y%m%d-%H%M%S)" || return 1
  fi
  : > docker-compose.yml && chmod 600 docker-compose.yml || return 1     # contains SECRET_KEY
  printf '%s' "$RN_COMPOSE" > docker-compose.yml
  docker compose -f docker-compose.yml config -q
}

rn_open_ufw() {
  if [[ -n $RN_PANEL_IP && -n $RN_PORT ]]; then
    ufw allow from "$RN_PANEL_IP" to any port "$RN_PORT" proto tcp comment 'Remnawave node API (panel only)' || return 1
  fi
  if (( RN_OPEN8443 )); then
    if is_ip_ident "$RN_DOMAIN"; then ufw allow 80/tcp comment 'acme.sh IP certificate issue/renewal' || return 1
    else acme_domain_ufw_allow || return 1; fi
  fi
  return 0
}

rn_issue_cert()   { acme_issue "$RN_DOMAIN" "$RN_DIR/tls/privkey.key" "$RN_DIR/tls/fullchain.pem" "$RN_RELOAD_CMD"; }
rn_install_cert() { acme_install_cert "$RN_DOMAIN" "$RN_DIR/tls/privkey.key" "$RN_DIR/tls/fullchain.pem" "$RN_RELOAD_CMD"; }

# Adds   volumes: - <tls dir>:<tls dir>:ro   to the node service, right after its cap_add block
# (or into an existing volumes list). Safe to run twice; the new file is validated before it replaces the old one.
RN_AWK_MOUNT='
function indent(l,   m) { match(l, /^ */); return RLENGTH }
function blank(l) { return l ~ /^[ \t]*$/ || l ~ /^[ \t]*#/ }
function block_end(k, ki,   j, last) {         # last content line of the block that starts at line k
  last = k
  for (j = k + 1; j <= se; j++) { if (blank(L[j])) continue; if (indent(L[j]) > ki) last = j; else break }
  return last
}
{ L[NR] = $0 }
END {
  n = NR; svc = 0
  for (i = 1; i <= n; i++) if (L[i] ~ /^[ ]+remnanode:[ ]*$/) { svc = i; break }
  if (!svc) {                                                # otherwise: the first service under "services:"
    for (i = 1; i <= n; i++) if (L[i] ~ /^services:[ ]*$/) { for (j = i + 1; j <= n; j++) if (!blank(L[j]) && L[j] ~ /^[ ]+[A-Za-z0-9_.-]+:[ ]*$/) { svc = j; break }; break }
  }
  if (!svc) { print "no service found in the compose file" > "/dev/stderr"; exit 2 }
  si = indent(L[svc]); ki = 0
  for (i = svc + 1; i <= n; i++) if (!blank(L[i])) { ki = indent(L[i]); break }
  if (ki <= si) { print "the service has no settings" > "/dev/stderr"; exit 2 }
  se = svc
  for (i = svc + 1; i <= n; i++) { if (blank(L[i])) continue; if (indent(L[i]) <= si) break; se = i }
  vol = 0; cap = 0
  for (i = svc + 1; i <= se; i++) {
    if (blank(L[i]) || indent(L[i]) != ki) continue
    if (L[i] ~ /^[ ]*volumes:/) vol = i
    if (L[i] ~ /^[ ]*cap_add:/) cap = i
  }
  step = 2
  if (cap && cap < se) { for (i = cap + 1; i <= se; i++) if (!blank(L[i]) && indent(L[i]) > ki) { step = indent(L[i]) - ki; break } }
  pad = sprintf("%" ki "s", ""); ipad = sprintf("%" (ki + step) "s", "")
  if (vol) {
    if (L[vol] !~ /^[ ]*volumes:[ ]*$/) { print "volumes is written in a form this tool will not edit" > "/dev/stderr"; exit 2 }
    at = block_end(vol, ki); add1 = ipad "- " mount; add2 = ""
  } else if (cap) {
    at = block_end(cap, ki); add1 = pad "volumes:"; add2 = ipad "- " mount
  } else {
    at = se; while (at > svc && blank(L[at])) at--
    add1 = pad "volumes:"; add2 = ipad "- " mount
  }
  for (i = 1; i <= n; i++) { print L[i]; if (i == at) { print add1; if (add2 != "") print add2 } }
}'

rn_mount_tls() {
  local f="$RN_DIR/docker-compose.yml" mount="$RN_DIR/tls:$RN_DIR/tls:ro" tmp
  [[ -f $f ]] || { echo "no $f"; return 1; }
  if grep -qF -- "$RN_DIR/tls:" "$f"; then return 0; fi          # already mounted
  tmp=$(mktemp "$RN_DIR/.compose.XXXXXX") || return 1
  chmod 600 "$tmp"
  if ! awk -v mount="$mount" "$RN_AWK_MOUNT" "$f" > "$tmp"; then rm -f "$tmp"; return 1; fi
  if ! docker compose -f "$tmp" config -q; then rm -f "$tmp"; echo "the edited compose file is not valid, nothing was changed"; return 1; fi
  cp -a "$f" "$f.bak-$(date +%Y%m%d-%H%M%S)" || { rm -f "$tmp"; return 1; }
  mv "$tmp" "$f"
}

rn_start() { cd "$RN_DIR" && compose_up; }

rn_prepare() {
  RN_COMPOSE=""; RN_PORT=""; RN_SSL=0; RN_DOMAIN=""; RN_EMAIL=""
  RN_PANEL_IP=""; RN_OPEN8443=0; RN_UFW=0; RN_MOUNT=0
  if ! command -v docker >/dev/null 2>&1 || ! docker info >/dev/null 2>&1; then
    err "Docker is missing or its daemon is not running. Run 'Install Docker' first."; return 1
  fi
  info "This menu is for the NODE server (not the panel server)."
  echo

  if [[ -f "$RN_DIR/docker-compose.yml" ]]; then
    warn "A node already exists in ${RN_DIR}. Its compose file will be backed up and replaced."
    confirm "Continue?" || { info "Cancelled."; return 1; }
    echo
  fi

  info "In the panel: ${BOLD}Nodes → Management → +${RST}, fill the form, then click ${BOLD}Copy docker-compose.yml${RST}."
  ask_paste "Paste the copied docker-compose.yml here"
  RN_COMPOSE=$REPLY_TEXT
  if ! grep -q 'SECRET_KEY' <<< "$RN_COMPOSE" || ! grep -q 'services:' <<< "$RN_COMPOSE"; then
    err "That does not look like the node compose file (SECRET_KEY / services: not found)."
    return 1
  fi
  if ! grep -q 'remnawave/node' <<< "$RN_COMPOSE"; then
    warn "The image is not 'remnawave/node'. Make sure this is the file copied from the panel."
    confirm "Continue anyway?" || { info "Cancelled."; return 1; }
  fi
  RN_PORT=$(node_port_from_stdin <<< "$RN_COMPOSE")
  echo
  ok "Compose file received (node API port: ${BOLD}${RN_PORT:-unknown}${RST})"
  echo

  # ---- SSL in /opt/remnanode/tls ----
  if confirm "Get an SSL certificate for this node (saved in ${RN_DIR}/tls)?" 0; then
    RN_SSL=1
    ask_ssl_target "Node domain (its DNS A record must point to THIS server)" || { info "Cancelled."; return 1; }
    RN_DOMAIN=$REPLY_DOMAIN
    if is_ip_ident "$RN_DOMAIN"; then
      port_in_use 80 && { err "Port 80 is already in use. An IP certificate is validated (and renewed) over port 80."; return 1; }
    else
      acme_domain_ports_ok || return 1
      zone_check "$RN_DOMAIN" || { info "Cancelled."; return 1; }
    fi
    RN_EMAIL=$(acme_account_email)
    if [[ -z $RN_EMAIL && ! -x $ACME_BIN ]]; then
      ask_email "Email for the SSL certificate account" || { info "Cancelled."; return 1; }
      RN_EMAIL=$REPLY_EMAIL
    fi
    echo
  fi

  # ---- firewall ----
  if ufw_is_active; then
    if [[ -n $RN_PORT ]]; then
      local ip_ok=0
      while (( ! ip_ok )); do
        ask_line "Panel server IP that may reach the node port ${RN_PORT} (empty = do not open it)"
        RN_PANEL_IP=${REPLY_LINE// /}
        if [[ -z $RN_PANEL_IP ]]; then
          warn "Port ${RN_PORT} stays closed, so the panel cannot reach this node until you allow it."
          ip_ok=1
        elif valid_ip "$RN_PANEL_IP"; then
          ip_ok=1
        else
          err "Invalid address: $RN_PANEL_IP"
        fi
      done
    fi
    if (( RN_SSL )); then
      if is_ip_ident "$RN_DOMAIN"; then confirm "Open 80/tcp in UFW for the IP certificate (issuance and renewal)?" 0 && RN_OPEN8443=1
      else confirm "Open $(acme_domain_ports_text) in UFW for certificate issuance and renewal?" 0 && RN_OPEN8443=1; fi
    fi
    if [[ -n $RN_PANEL_IP ]] || (( RN_OPEN8443 )); then RN_UFW=1; fi
    echo
  else
    warn "UFW is not active. The node API port is reachable by everyone."
    info "Use Firewall → Secure setup; it detects this node and asks for the panel IP."
    echo
  fi

  RN_MOUNT=0
  if (( RN_SSL )) || [[ -s "$RN_DIR/tls/fullchain.pem" && -s "$RN_DIR/tls/privkey.key" ]]; then RN_MOUNT=1; fi

  info "Install dir : ${BOLD}${RN_DIR}${RST}"
  if (( RN_SSL )); then
    info "SSL         : ${BOLD}${RN_DOMAIN}${RST}  →  ${RN_DIR}/tls/{fullchain.pem,privkey.key}"
  else
    info "SSL         : skipped"
  fi
  if (( RN_MOUNT )); then info "Compose     : ${RN_DIR}/tls will be mounted read-only into the container"; fi
  if [[ -n $RN_PANEL_IP ]]; then info "Firewall    : port ${RN_PORT} only from ${BOLD}${RN_PANEL_IP}${RST}"; fi
  echo
  confirm "Start installation?" 0 || { info "Cancelled."; return 1; }
  return 0
}

rn_count() { echo $(( 3 + 4 * RN_SSL + RN_UFW + RN_MOUNT )); }

rn_exec() {
  run "Creating ${RN_DIR} and the tls folder"      rn_make_dir      || return 1
  run "Writing docker-compose.yml from the panel"  rn_write_compose || return 1
  if (( RN_UFW )); then
    run "Opening firewall ports for the node"      rn_open_ufw      || return 1
  fi
  if (( RN_SSL )); then
    run "Installing cron and socat"                ng_install_deps  || return 1
    run "Installing acme.sh"                       acme_install "$RN_EMAIL" || return 1
    run "Issuing SSL certificate for ${RN_DOMAIN}" rn_issue_cert    || return 1
    run "Installing certificate files into tls/"   rn_install_cert  || return 1
  fi
  if (( RN_MOUNT )); then
    run "Mounting tls/ into the node container"    rn_mount_tls     || return 1
  fi
  run "Starting the node container"                rn_start         || return 1
  return 0
}

rn_summary() {
  echo
  ok "Remnawave node started in ${RN_DIR}"
  info "Back in the panel: click ${BOLD}Next${RST}, choose a ${BOLD}Config Profile${RST}, then ${BOLD}Create${RST}."
  if (( RN_SSL )); then
    info "Certificate: ${RN_DIR}/tls/fullchain.pem and privkey.key (renewed by acme.sh, node restarts after renewal)."
    info "In the container the same path works in your Xray config: ${RN_DIR}/tls/fullchain.pem and privkey.key."
  fi
  info "Ports your Xray inbounds listen on must be opened separately (Firewall → extra public ports)."
}

task_node() {
  section "Remnawave node"
  rn_prepare || return 1
  echo
  steps_begin "$(rn_count)"
  rn_exec; local rc=$?
  finish $rc
  if (( rc == 0 )); then
    rn_summary
    rw_follow_logs "$RN_DIR"
  fi
}

# ============================================================
#  DOMAINS & SSL AFTER THE INSTALL
#  Nothing here reinstalls anything: secrets, database and containers stay as they are.
#   - Panel domain : edits FRONT_END_DOMAIN / SUB_PUBLIC_DOMAIN in the panel .env, restarts only the panel,
#                    then offers the Nginx + SSL task for the new domain
#   - Node SSL     : certificate -> /opt/remnanode/tls, tls/ mounted into the existing compose, node restarted
#   - Overview     : which domains and certificates exist and when they expire
# ============================================================
PD_DOMAIN=""

pd_set_env() {
  cd "$RW_DIR" || return 1
  cp -a .env ".env.bak-$(date +%Y%m%d-%H%M%S)" || return 1
  sed -i "s|^FRONT_END_DOMAIN=.*|FRONT_END_DOMAIN=${PD_DOMAIN}|" .env || return 1
  # with a subscription page installed SUB_PUBLIC_DOMAIN belongs to ITS domain; leave it alone
  if [[ ! -f "$SP_DIR/docker-compose.yml" ]]; then
    sed -i "s|^SUB_PUBLIC_DOMAIN=.*|SUB_PUBLIC_DOMAIN=${PD_DOMAIN}/api/sub|" .env || return 1
  fi
  grep -q "^FRONT_END_DOMAIN=${PD_DOMAIN}\$" .env
}

# pd_apply DOMAIN : two progress steps (edit .env, restart the panel)
pd_apply() {
  PD_DOMAIN=$1
  echo
  steps_begin 2
  run "Saving ${PD_DOMAIN} in the panel .env"  pd_set_env        || { finish 1; return 1; }
  run "Restarting the panel container"          sp_restart_panel  || { finish 1; return 1; }
  finish 0
}

# True when the Nginx container runs and its panel certificate is valid and covers the domain
pd_nginx_ready() {
  docker inspect remnawave-nginx >/dev/null 2>&1 || return 1
  [[ -s "$NG_DIR/fullchain.pem" ]] || return 1
  openssl x509 -in "$NG_DIR/fullchain.pem" -noout -checkend 0 >/dev/null 2>&1 || return 1
  openssl x509 -in "$NG_DIR/fullchain.pem" -noout -ext subjectAltName 2>/dev/null | grep -qE "(DNS:|IP Address:)${1//./\\.}(,|\$)"
}

task_panel_domain() {
  section "Panel domain"
  if [[ ! -f "$RW_DIR/.env" ]]; then
    err "Panel files not found in ${RW_DIR}. Install the Remnawave Panel first."; return 1
  fi
  if ! command -v docker >/dev/null 2>&1 || ! docker info >/dev/null 2>&1; then
    err "Docker is missing or its daemon is not running."; return 1
  fi
  local cur sub=""; cur=$(rw_env_domain)
  [[ -f "$NG_SUB_FILE" ]] && sub=$(tr -d ' \r\n' < "$NG_SUB_FILE")
  if ssl_ident_ok "$cur"; then
    info "Current panel domain: ${BOLD}${cur}${RST}"
  else
    info "No panel domain is set yet (FRONT_END_DOMAIN=${cur:-empty}). The panel works, but only on 127.0.0.1:3000."
  fi
  info "Secrets, database and users are NOT touched."
  echo
  local ok_d=0
  while (( ! ok_d )); do
    ask_ssl_target "Panel domain (its DNS A record must point to THIS server)" || { info "Cancelled."; return 1; }
    if [[ -n $sub && $REPLY_DOMAIN == "$sub" ]]; then
      err "That is the subscription domain. The panel needs its own domain."
    else
      ok_d=1
    fi
  done
  PD_DOMAIN=$REPLY_DOMAIN
  if [[ $PD_DOMAIN != "$cur" ]]; then
    warn "The panel container restarts (a few seconds of downtime)."
    confirm "Save ${PD_DOMAIN} as the panel domain?" 0 || { info "Cancelled."; return 1; }
    pd_apply "$PD_DOMAIN" || return 1
  else
    info "${PD_DOMAIN} is already the panel domain."
  fi
  echo
  if pd_nginx_ready "$PD_DOMAIN"; then
    ok "Nginx already serves a valid certificate for ${PD_DOMAIN}. Nothing more to do."
    return 0
  fi
  if confirm "Set up Nginx + SSL for ${PD_DOMAIN} now?" 0; then
    task_nginx
  else
    info "Later: Remnawave › Nginx Proxy + SSL."
  fi
}

ns_exec() {
  if (( RN_UFW )); then run "Opening the ports in UFW"   rn_open_ufw || return 1; fi
  run "Installing cron and socat"                 ng_install_deps  || return 1
  run "Installing acme.sh"                        acme_install "$RN_EMAIL" || return 1
  run "Issuing SSL certificate for ${RN_DOMAIN}"  rn_issue_cert    || return 1
  run "Installing certificate files into tls/"    rn_install_cert  || return 1
  run "Mounting tls/ into the node container"     rn_mount_tls     || return 1
  run "Restarting the node container"             rn_start         || return 1
  return 0
}

task_node_ssl() {
  section "Node SSL"
  RN_COMPOSE=""; RN_SSL=1; RN_DOMAIN=""; RN_EMAIL=""; RN_PANEL_IP=""; RN_PORT=""; RN_OPEN8443=0; RN_UFW=0; RN_MOUNT=1
  if ! command -v docker >/dev/null 2>&1 || ! docker info >/dev/null 2>&1; then
    err "Docker is missing or its daemon is not running."; return 1
  fi
  if [[ ! -f "$RN_DIR/docker-compose.yml" ]]; then
    err "No node found in ${RN_DIR}. Install the node first (Remnawave › Remnawave Node); you can skip SSL there."; return 1
  fi
  info "Adds an SSL certificate to a node that is already installed. The compose file is kept (SECRET_KEY untouched),"
  info "only the tls/ mount is added, then the node container restarts."
  echo
  if [[ -s "$RN_DIR/tls/fullchain.pem" ]]; then
    warn "A certificate already exists in ${RN_DIR}/tls. It will be replaced by the new certificate."
    confirm "Continue?" || { info "Cancelled."; return 1; }
    echo
  fi
  ask_ssl_target "Node domain (its DNS A record must point to THIS server)" || { info "Cancelled."; return 1; }
  RN_DOMAIN=$REPLY_DOMAIN
  if is_ip_ident "$RN_DOMAIN"; then
    port_in_use 80 && { err "Port 80 is already in use. An IP certificate is validated (and renewed) over port 80."; return 1; }
  else
    acme_domain_ports_ok || return 1
    zone_check "$RN_DOMAIN" || { info "Cancelled."; return 1; }
  fi
  RN_EMAIL=$(acme_account_email)
  if [[ -z $RN_EMAIL && ! -x $ACME_BIN ]]; then
    ask_email "Email for the SSL certificate account" || { info "Cancelled."; return 1; }
    RN_EMAIL=$REPLY_EMAIL
  fi
  if ufw_is_active; then
    if is_ip_ident "$RN_DOMAIN"; then confirm "Open 80/tcp in UFW for the IP certificate (issuance and renewal)?" 0 && { RN_OPEN8443=1; RN_UFW=1; }
    else confirm "Open $(acme_domain_ports_text) in UFW for certificate issuance and renewal?" 0 && { RN_OPEN8443=1; RN_UFW=1; }; fi
  fi
  echo
  info "Certificate : ${BOLD}${RN_DOMAIN}${RST}  →  ${RN_DIR}/tls/{fullchain.pem,privkey.key}"
  if is_ip_ident "$RN_DOMAIN"; then
    warn "IP certificate: valid about 6 days, renewed every 3-4 days over port 80 (keep it free and open); the node restarts at each renewal."
  else
    warn "The DNS A record of ${RN_DOMAIN} must already point to this server."
  fi
  warn "The node container restarts (a few seconds without traffic)."
  echo
  confirm "Start?" 0 || { info "Cancelled."; return 1; }
  echo
  steps_begin $(( 6 + RN_UFW ))
  ns_exec; local rc=$?
  finish $rc
  if (( rc == 0 )); then
    echo
    ok "Certificate for ${RN_DOMAIN} is in ${RN_DIR}/tls (acme.sh renews it and restarts the node)."
    is_ip_ident "$RN_DOMAIN" && info "Clients must connect to the IP address itself for this certificate to match."
    info "Use ${RN_DIR}/tls/fullchain.pem and privkey.key in your Xray config."
  fi
}

# Every domain this tool knows about and the state of its certificate
dm_cert_row() {   # label domain certfile
  local label=$1 dom=$2 f=$3 end days
  if [[ -z $dom ]]; then printf '  %s○%s %-14s %snot set%s\n' "$GRY" "$RST" "$label" "$GRY" "$RST"; return; fi
  if [[ -s $f ]] && end=$(openssl x509 -in "$f" -noout -enddate 2>/dev/null | cut -d= -f2); then
    days=$(( ( $(date -d "$end" +%s 2>/dev/null || echo 0) - $(date +%s) ) / 86400 ))
    if is_ip_ident "$dom"; then
      if (( days >= 1 )); then printf '  %s●%s %-14s %-32s %sIP cert (short-lived), %d days left, renewed every 3-4 days%s\n' "$GRN" "$RST" "$label" "$dom" "$GRY" "$days" "$RST"
      elif (( days >= 0 )); then printf '  %s●%s %-14s %-32s %sIP cert expires within a day: check port 80 and acme.sh%s\n' "$YEL" "$RST" "$label" "$dom" "$YEL" "$RST"
      else printf '  %s●%s %-14s %-32s %scert EXPIRED%s\n' "$RED" "$RST" "$label" "$dom" "$RED" "$RST"; fi
    elif (( days >= 15 )); then printf '  %s●%s %-14s %-32s %scert valid, %d days left%s\n' "$GRN" "$RST" "$label" "$dom" "$GRY" "$days" "$RST"
    elif (( days >= 0 )); then printf '  %s●%s %-14s %-32s %scert expires in %d days%s\n' "$YEL" "$RST" "$label" "$dom" "$YEL" "$days" "$RST"
    else printf '  %s●%s %-14s %-32s %scert EXPIRED%s\n' "$RED" "$RST" "$label" "$dom" "$RED" "$RST"; fi
  else
    printf '  %s●%s %-14s %-32s %sno certificate yet%s\n' "$YEL" "$RST" "$label" "$dom" "$YEL" "$RST"
  fi
}

task_domains_status() {
  section "Domains & certificates"
  local pd sd="" nd=""
  pd=$(rw_env_domain); ssl_ident_ok "$pd" || pd=""
  [[ -f "$NG_SUB_FILE" ]] && sd=$(tr -d ' \r\n' < "$NG_SUB_FILE")
  if [[ -s "$RN_DIR/tls/fullchain.pem" ]]; then
    nd=$(openssl x509 -in "$RN_DIR/tls/fullchain.pem" -noout -ext subjectAltName 2>/dev/null | grep -oE '(DNS:|IP Address:)[^, ]*' | head -1 | cut -d: -f2)
  fi
  dm_cert_row "Panel"        "$pd" "$NG_DIR/fullchain.pem"
  dm_cert_row "Subscription" "$sd" "$NG_DIR/subdomain_fullchain.pem"
  dm_cert_row "Node"         "$nd" "$RN_DIR/tls/fullchain.pem"
  echo
  if [[ -z $pd && -f "$RW_DIR/.env" ]]; then info "Panel has no domain yet → Domains & SSL › Panel domain."; fi
  if [[ -n $pd && -z $sd && -f "$RW_DIR/.env" ]]; then info "Subscription page: Remnawave › Subscription Page asks for its own domain."; fi
  if [[ -z $nd && -f "$RN_DIR/docker-compose.yml" ]]; then info "Node has no certificate → Domains & SSL › Node SSL."; fi
  if [[ -x $ACME_BIN ]]; then
    echo; info "acme.sh renews certificates by itself (cron). Registered:"
    HOME=/root "$ACME_BIN" --list 2>/dev/null | sed 's/^/    /' | head -12
  fi
}

# ---------- how domain certificates are validated (auto | http | alpn) ----------
task_acme_mode() {
  section "Certificate validation method"
  info "Now: ${BOLD}$(acme_mode)${RST}.  IP certificates always use port 80 (http-01), whatever you pick."
  local -a items=("auto" "http" "alpn")
  local -a descs=(
    "http-01 on port 80 first, TLS-ALPN on 8443 as the fallback (recommended)"
    "http-01 on port 80 only; every CA supports it; port 80 must be free and open"
    "TLS-ALPN on 8443 only (the command of the Remnawave docs); the CA reaches it only if 8443 is forwarded from 443")
  local def=0; [[ $(acme_mode) == http ]] && def=1; [[ $(acme_mode) == alpn ]] && def=2
  choose "Validation method for domain certificates" items descs "$def"
  ss_dirs; cfg_set "$MAIN_CONF" acme_mode "${items[MENU_SEL]}" && ok "Saved: ${items[MENU_SEL]}. The next certificate (and its renewals) use it."
  info "Certificates that exist keep the method they were issued with; re-issue one to change it."
}
cli_acme_mode() {
  case ${1:-show} in
    show) acme_mode; echo ;;
    auto|http|alpn) ss_dirs; cfg_set "$MAIN_CONF" acme_mode "$1" && ok "Validation method: $1" ;;
    *) err "Usage: --acme-mode [auto|http|alpn]"; return 1 ;;
  esac
}

dm_menu() {
  local -a items=("Panel domain" "Node SSL (add later)" "Domains & certificates" "Validation method" "Back")
  local -a descs=(
    "Set or change the panel domain without reinstalling, then Nginx + SSL"
    "Get a certificate for a node that was installed without one (compose is kept)"
    "Which domains exist, certificate state and days left"
    "How domain certificates are validated: port 80, port 8443 or both (auto)"
    "Return to the main screen")
  while true; do
    banner compact
    menu_title "Remnawave › Domains & SSL"
    SM_REDRAW=1
    select_menu items descs 0 "↑/↓ move  ·  Enter select  ·  q back"
    SM_REDRAW=0
    case $MENU_SEL in
      -1) continue ;;
      0) task_panel_domain;   pause ;;
      1) task_node_ssl;       pause ;;
      2) task_domains_status; pause ;;
      3) task_acme_mode;      pause ;;
      *) UI_COLLECT_AT=-999; return 0 ;;
    esac
    UI_COLLECT_AT=-999
  done
}

# ============================================================
#  TASK: FIREWALL (UFW), hardened profile
#
#  What the "secure setup" does:
#   - default deny incoming / allow outgoing, IPv6 filtering ON, logging low
#   - keeps the REAL SSH port(s) reachable (auto-detected), either rate-limited
#     for everyone or only from trusted IPs
#   - opens only the public ports you tick
#   - optional: closes Docker's UFW bypass (DOCKER-USER rules, ufw-docker method)
#   - backs up the old config and arms a rollback timer, so a mistake can
#     never lock you out for good
# ============================================================
FW_AFTER_RULES="/etc/ufw/after.rules"
FW_ROLLBACK_SECS=180
FW_SSH_PORTS=();  FW_SSH_MODE=0;  FW_SSH_IPS=()
FW_PUB_PORTS=();  FW_DOCKER=0;    FW_DOCKER_ALLOW=()
FW_NODE_PORT="";  FW_NODE_IP=""   # Remnawave node API port, reachable only from the panel IP
FW_WAS_ACTIVE=0;  FW_BACKUP_DIR=""; FW_ARMED_AT=0

# Ports sshd is really listening on (space separated).
# Order: live listeners, then systemd socket activation, then sshd_config.
detect_ssh_ports() {
  local out
  out=$(ss -ltnp 2>/dev/null | awk 'NR>1 && /"sshd"/ { n=split($4,a,":"); print a[n] }')
  if [[ -z $out ]]; then
    local lsn
    lsn=$(systemctl show ssh.socket sshd.socket -p Listen 2>/dev/null)
    out=$(sed -n 's/^Listen=.*:\([0-9][0-9]*\) (Stream)$/\1/p' <<< "$lsn")
  fi
  if [[ -z $out ]] && command -v sshd >/dev/null 2>&1; then
    out=$(sshd -T 2>/dev/null | awk '$1=="port" {print $2}')
  fi
  grep -E '^[0-9]+$' <<< "$out" | sort -un | tr '\n' ' '
}

# IP address of the machine you are logging in from (empty if unknown)
detect_client_ip() {
  local ip=""
  if [[ -n "${SSH_CONNECTION:-}" ]]; then
    ip=${SSH_CONNECTION%% *}
  else
    ip=$(who -m 2>/dev/null | sed -n 's/.*(\(.*\))$/\1/p')
  fi
  valid_ip "$ip" && echo "$ip"
  return 0
}

# Lines "container|proto|container_port|host_port" for ports Docker publishes on all interfaces
docker_published() {
  command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1 || return 0
  local re='^(0\.0\.0\.0|\[::\]):([0-9]+)->([0-9]+)/(tcp|udp)$'
  local name ports e
  local -a ent
  docker ps --format '{{.Names}}|{{.Ports}}' 2>/dev/null | while IFS='|' read -r name ports; do
    IFS=',' read -ra ent <<< "$ports"
    for e in "${ent[@]}"; do
      e=${e// /}
      if [[ $e =~ $re ]]; then
        echo "${name}|${BASH_REMATCH[4]}|${BASH_REMATCH[3]}|${BASH_REMATCH[2]}"
      fi
    done
  done | sort -u
}

docker_has_ranges() {
  docker ps --format '{{.Ports}}' 2>/dev/null | grep -Eq '(0\.0\.0\.0|\[::\]):[0-9]+-[0-9]+->'
}

# True if a "ufw route allow" for container port $1 / proto $2 exists
fw_route_allowed() {
  local port=$1 proto=$2
  ufw status 2>/dev/null | grep -Eq "^${port}(/${proto})?[[:space:]]+ALLOW[[:space:]]+FWD" && return 0
  grep -Eq "^### tuple ### route:allow (${proto}|any) ${port} " /etc/ufw/user.rules 2>/dev/null
}

fw_install() {   # install only when missing: configuring comes first if UFW is already there
  if pm_has ufw && command -v ufw >/dev/null 2>&1; then echo "UFW is already installed: skipping the installation."; return 0; fi
  apt_run 1 update && apt_run 2 install ufw
}

# Backup of the current config + a rollback script that restores it.
fw_backup() {
  mkdir -p "$FW_BACKUP_DIR" && chmod 700 "$FW_BACKUP_DIR" || return 1
  tar -czf "$FW_BACKUP_DIR/etc-ufw.tar.gz" -C / etc/ufw etc/default/ufw || return 1
  ufw status verbose > "$FW_BACKUP_DIR/ufw-status.txt" 2>&1 || true
  cat > "$FW_BACKUP_DIR/rollback.sh" <<EOF
#!/bin/bash
# Written by server-setup.sh: restores the firewall as it was before the change.
tar -xzf "${FW_BACKUP_DIR}/etc-ufw.tar.gz" -C / 2>/dev/null
ufw --force disable >/dev/null 2>&1
$( (( FW_WAS_ACTIVE )) && echo 'ufw --force enable >/dev/null 2>&1' )
exit 0
EOF
  chmod 700 "$FW_BACKUP_DIR/rollback.sh"
}

fw_defaults() {
  ufw --force reset                         || return 1
  sed -i 's/^IPV6=.*/IPV6=yes/' /etc/default/ufw || return 1
  ufw default deny incoming                 || return 1
  ufw default allow outgoing                || return 1
  ufw logging low                           || return 1
}

fw_rules_ssh() {
  local p ip
  for p in "${FW_SSH_PORTS[@]}"; do
    if (( FW_SSH_MODE == 0 )); then
      ufw limit "${p}/tcp" comment 'SSH rate-limited' || return 1
    else
      for ip in "${FW_SSH_IPS[@]}"; do
        ufw allow from "$ip" to any port "$p" proto tcp comment 'SSH trusted IP' || return 1
      done
    fi
  done
}

fw_rules_public() {
  local p
  for p in "${FW_PUB_PORTS[@]}"; do
    ufw allow "$p" comment 'public' || return 1
  done
  if [[ -n $FW_NODE_PORT && -n $FW_NODE_IP ]]; then
    ufw allow from "$FW_NODE_IP" to any port "$FW_NODE_PORT" proto tcp \
      comment 'Remnawave node API (panel only)' || return 1
  fi
}

# ufw-docker method: https://github.com/chaifeng/ufw-docker
FW_DOCKER_BEGIN="# BEGIN UFW AND DOCKER"
FW_DOCKER_END="# END UFW AND DOCKER"

fw_docker_patch() {
  [[ -f "$FW_AFTER_RULES" ]] || return 1
  sed -i "/^${FW_DOCKER_BEGIN}\$/,/^${FW_DOCKER_END}\$/d" "$FW_AFTER_RULES" || return 1
  [[ -n "$(tail -c1 "$FW_AFTER_RULES")" ]] && echo >> "$FW_AFTER_RULES"
  cat >> "$FW_AFTER_RULES" <<'EOF'
# BEGIN UFW AND DOCKER
*filter
:ufw-user-forward - [0:0]
:ufw-docker-logging-deny - [0:0]
:DOCKER-USER - [0:0]
-A DOCKER-USER -j ufw-user-forward

-A DOCKER-USER -j RETURN -s 10.0.0.0/8
-A DOCKER-USER -j RETURN -s 172.16.0.0/12
-A DOCKER-USER -j RETURN -s 192.168.0.0/16

-A DOCKER-USER -p udp -m udp --sport 53 --dport 1024:65535 -j RETURN

-A DOCKER-USER -j ufw-docker-logging-deny -p tcp -m tcp --tcp-flags FIN,SYN,RST,ACK SYN -d 192.168.0.0/16
-A DOCKER-USER -j ufw-docker-logging-deny -p tcp -m tcp --tcp-flags FIN,SYN,RST,ACK SYN -d 10.0.0.0/8
-A DOCKER-USER -j ufw-docker-logging-deny -p tcp -m tcp --tcp-flags FIN,SYN,RST,ACK SYN -d 172.16.0.0/12
-A DOCKER-USER -j ufw-docker-logging-deny -p udp -m udp --dport 0:32767 -d 192.168.0.0/16
-A DOCKER-USER -j ufw-docker-logging-deny -p udp -m udp --dport 0:32767 -d 10.0.0.0/8
-A DOCKER-USER -j ufw-docker-logging-deny -p udp -m udp --dport 0:32767 -d 172.16.0.0/12

-A DOCKER-USER -j RETURN

-A ufw-docker-logging-deny -m limit --limit 3/min --limit-burst 10 -j LOG --log-prefix "[UFW DOCKER BLOCK] "
-A ufw-docker-logging-deny -j DROP

COMMIT
# END UFW AND DOCKER
EOF
}

# Public ports also get a "route allow" (container port = same number), plus the ticked Docker ports.
fw_rules_docker() {
  fw_docker_patch || return 1
  local p
  for p in "${FW_PUB_PORTS[@]}" "${FW_DOCKER_ALLOW[@]}"; do
    ufw route allow proto "${p#*/}" from any to any port "${p%/*}" || return 1
  done
}

fw_disarm_timer() {
  systemctl stop ufw-safety-rollback.timer ufw-safety-rollback.service >/dev/null 2>&1 || true
  systemctl reset-failed ufw-safety-rollback.service >/dev/null 2>&1 || true
  if [[ -f /run/ufw-safety-rollback.pid ]]; then
    kill "$(cat /run/ufw-safety-rollback.pid)" 2>/dev/null || true
    rm -f /run/ufw-safety-rollback.pid
  fi
  return 0
}

# Dead-man switch: if nobody confirms (e.g. the SSH session died), the old config comes back.
# It fires a little AFTER the on-screen countdown so the interactive path always wins.
fw_arm_timer() {
  fw_disarm_timer
  local secs=$(( FW_ROLLBACK_SECS + 20 ))
  if command -v systemd-run >/dev/null 2>&1 && [[ -d /run/systemd/system ]]; then
    if systemd-run --quiet --unit=ufw-safety-rollback --on-active="${secs}s" /bin/bash "$FW_BACKUP_DIR/rollback.sh"; then
      return 0
    fi
  fi
  # No systemd (or systemd-run failed): the safety net must still exist, so use a detached process.
  setsid nohup bash -c "sleep $secs; bash '$FW_BACKUP_DIR/rollback.sh'" >/dev/null 2>&1 &
  echo $! > /run/ufw-safety-rollback.pid
  return 0
}

fw_rollback() {
  fw_disarm_timer
  if [[ -f "$FW_BACKUP_DIR/rollback.sh" ]]; then
    bash "$FW_BACKUP_DIR/rollback.sh" >>"$LOG" 2>&1
  fi
  return 0
}

fw_enable() {
  ufw --force enable || return 1
  sleep 1
}

fw_verify() {
  local st p
  st=$(ufw status verbose 2>&1) || return 1
  grep -q '^Status: active' <<< "$st"      || { echo "UFW is not active"; return 1; }
  grep -q 'deny (incoming)' <<< "$st"      || { echo "default incoming policy is not deny"; return 1; }
  for p in "${FW_SSH_PORTS[@]}"; do
    grep -Eq "^${p}/tcp[[:space:]]" <<< "$st" || { echo "no rule found for SSH port $p"; return 1; }
  done
  return 0
}

# Ask everything up front so the progress display is never interrupted.
fw_prepare() {
  FW_SSH_PORTS=(); FW_SSH_IPS=(); FW_PUB_PORTS=(); FW_DOCKER_ALLOW=()
  FW_DOCKER=0; FW_SSH_MODE=0; FW_WAS_ACTIVE=0; FW_NODE_PORT=""; FW_NODE_IP=""
  need_debian_family "The UFW firewall module" || return 1
  detect_os || return 1
  FW_BACKUP_DIR="/root/ufw-backup-$(date +%Y%m%d-%H%M%S)"

  # ---- existing firewall ----
  if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -q '^Status: active'; then
    FW_WAS_ACTIVE=1
    warn "UFW is already active on this server."
    if ! confirm "Reset ALL existing UFW rules and apply the secure profile? (a backup is made)" 0; then
      info "Cancelled."; return 1
    fi
    echo
  fi

  # ---- SSH ----
  local -a det
  read -ra det <<< "$(detect_ssh_ports)"
  if (( ${#det[@]} )); then
    FW_SSH_PORTS=("${det[@]}")
    info "SSH is listening on port(s): ${BOLD}${FW_SSH_PORTS[*]}${RST}  (these stay reachable)"
  else
    warn "Could not detect an SSH port."
    local ok_in=0
    while (( ! ok_in )); do
      ask_line "SSH port(s) to keep reachable (empty = none)"
      parse_ports "$REPLY_LINE" && ok_in=1
    done
    local p
    for p in "${PARSED_PORTS[@]}"; do FW_SSH_PORTS+=("${p%/*}"); done
    if (( ${#FW_SSH_PORTS[@]} == 0 )); then
      warn "No SSH port will be opened. If you manage this server over SSH you WILL lose access."
      confirm "Continue without any SSH rule?" || { info "Cancelled."; return 1; }
    fi
  fi

  local cip; cip=$(detect_client_ip)
  [[ -n $cip ]] && info "Your current IP appears to be ${BOLD}${cip}${RST}"
  echo

  local -a m_items=("Rate-limited, open to everyone" "Only from specific IP addresses")
  local -a m_desc=(
    "ufw limit: an IP opening 6+ connections in 30 s is blocked (brute-force protection)"
    "Strongest. Lockout risk if your IP changes (fix via provider console / VNC)")
  choose "How should SSH be exposed?" m_items m_desc 0
  FW_SSH_MODE=$MENU_SEL

  if (( FW_SSH_MODE == 1 )); then
    local ips_ok=0 ip t
    local -a toks
    while (( ! ips_ok )); do
      ask_line "Allowed SSH source IPs / CIDRs (space separated)${cip:+  [Enter = $cip]}"
      [[ -z "${REPLY_LINE// /}" && -n $cip ]] && REPLY_LINE=$cip
      read -ra toks <<< "$REPLY_LINE"
      if (( ${#toks[@]} == 0 )); then
        warn "Enter at least one address, or press Ctrl+C to cancel."
        continue
      fi
      ips_ok=1
      for t in "${toks[@]}"; do
        valid_ip "$t" || { err "Invalid address: $t"; ips_ok=0; break; }
      done
    done
    FW_SSH_IPS=("${toks[@]}")
    if [[ -n $cip ]] && ! in_list "$cip" "${FW_SSH_IPS[@]}"; then
      warn "Your current IP (${cip}) is not in the list. Your NEW sessions would be refused."
      confirm "Continue anyway?" || { info "Cancelled."; return 1; }
    fi
  fi
  echo

  # ---- public ports ----
  local -a p_items=("443/tcp    HTTPS  (Nginx / Remnawave panel)"
                    "8443/tcp   SSL issue & renewal (acme.sh)"
                    "80/tcp     HTTP")
  local -a p_desc=("Needed for the panel behind Nginx"
                   "Needed by the Remnawave Nginx guide for certificate issue/renewal"
                   "Only needed for HTTP sites or HTTP-01 certificates")
  local -a p_val=("443/tcp" "8443/tcp" "80/tcp")
  local -a p_chk=(1 1 0)
  multi_choose "Which public ports should be open?" p_items p_desc p_chk
  local i
  for i in "${!p_val[@]}"; do (( p_chk[i] )) && FW_PUB_PORTS+=("${p_val[i]}"); done

  local ext_ok=0
  while (( ! ext_ok )); do
    ask_line "Extra public ports (e.g. 2053 51820/udp), empty = none"
    parse_ports "$REPLY_LINE" && ext_ok=1
  done
  local q
  for q in "${PARSED_PORTS[@]}"; do
    in_list "$q" "${FW_PUB_PORTS[@]}" || FW_PUB_PORTS+=("$q")
  done
  echo

  # ---- Remnawave node API port: only from the panel server ----
  local nport
  nport=$(node_port_from_stdin < "$RN_DIR/docker-compose.yml" 2>/dev/null)
  if [[ -n $nport ]]; then
    info "A Remnawave node is installed here (API port ${BOLD}${nport}${RST}). Only the panel server should reach it."
    local nip_ok=0 nip
    while (( ! nip_ok )); do
      ask_line "Panel server IP allowed to reach port ${nport} (empty = keep it closed)"
      nip=${REPLY_LINE// /}
      if [[ -z $nip ]]; then
        warn "Port ${nport} stays closed, so the panel cannot reach this node."
        nip_ok=1
      elif valid_ip "$nip"; then
        FW_NODE_PORT=$nport; FW_NODE_IP=$nip; nip_ok=1
      else
        err "Invalid address: $nip"
      fi
    done
    echo
  fi

  # ---- Docker protection ----
  if command -v docker >/dev/null 2>&1; then
    info "Docker ${BOLD}bypasses UFW${RST}: a published port (-p 8080:80) stays open to the internet even if UFW denies it."
  else
    info "Docker is not installed yet. The protection can still be prepared now (it takes effect once Docker runs)."
  fi
  if confirm "Enable Docker protection? (published ports are blocked unless allowed)" 0; then
    FW_DOCKER=1
    if docker_has_ranges; then
      warn "Port ranges (e.g. 7000-7010) are not analysed; add them via 'Extra public ports' if needed."
    fi
    local -a d_items=() d_desc=() d_val=() d_chk=()
    local line name proto cport hport key
    while IFS='|' read -r name proto cport hport; do
      [[ -z $name ]] && continue
      key="${cport}/${proto}"
      in_list "$key" "${FW_PUB_PORTS[@]}" && continue          # already covered by a public port
      in_list "$key" "${d_val[@]}" && continue
      d_items+=("$(printf '%-10s %s  (host :%s)' "$key" "$name" "$hport")")
      d_desc+=("Published by container '$name'. Untick to keep it blocked from the internet.")
      d_val+=("$key"); d_chk+=(0)
    done < <(docker_published)
    if (( ${#d_items[@]} )); then
      echo
      multi_choose "Running containers publish these ports. Tick those that must be reachable from the internet" d_items d_desc d_chk
      for i in "${!d_val[@]}"; do (( d_chk[i] )) && FW_DOCKER_ALLOW+=("${d_val[i]}"); done
    fi
  fi

  # ---- summary ----
  echo
  info "SSH ports     : ${BOLD}${FW_SSH_PORTS[*]:-none}${RST}  ($( (( FW_SSH_MODE )) && echo "only from ${FW_SSH_IPS[*]}" || echo "rate-limited, any IP" ))"
  info "Public ports  : ${BOLD}${FW_PUB_PORTS[*]:-none}${RST}"
  if [[ -n $FW_NODE_IP ]]; then
    info "Node API      : ${BOLD}${FW_NODE_PORT}/tcp${RST} only from ${BOLD}${FW_NODE_IP}${RST}"
  fi
  if (( FW_DOCKER )); then
    info "Docker guard  : ${BOLD}on${RST}  (extra allowed: ${FW_DOCKER_ALLOW[*]:-none})"
  else
    warn "Docker guard  : off. Published container ports will still bypass the firewall."
  fi
  info "Defaults      : deny incoming · allow outgoing · IPv6 filtered · logging low"
  info "Backup        : ${FW_BACKUP_DIR}"
  warn "After activation you have ${FW_ROLLBACK_SECS}s to confirm; otherwise the old state is restored automatically."
  echo
  confirm "Apply the firewall now?" 0 || { info "Cancelled."; return 1; }
  return 0
}

fw_count() { echo $(( 8 + FW_DOCKER )); }

fw_exec() {
  run "Installing UFW"                              fw_install      || return 1
  run "Backing up the current firewall config"      fw_backup       || return 1
  run "Resetting rules, setting secure defaults"    fw_defaults     || { fw_rollback; return 1; }
  run "Configuring SSH access"                      fw_rules_ssh    || { fw_rollback; return 1; }
  run "Opening public ports"                        fw_rules_public || { fw_rollback; return 1; }
  if (( FW_DOCKER )); then
    run "Protecting Docker published ports"         fw_rules_docker || { fw_rollback; return 1; }
  fi
  run "Arming the ${FW_ROLLBACK_SECS}s safety rollback"        fw_arm_timer    || { fw_rollback; return 1; }
  run "Enabling the firewall"                       fw_enable       || { fw_rollback; err "Enable failed, previous state restored."; return 1; }
  run "Verifying SSH is still allowed"              fw_verify       || { fw_rollback; err "Verification failed, previous state restored."; return 1; }
  FW_ARMED_AT=$SECONDS
  return 0
}

# Countdown: Enter keeps the firewall, anything else rolls back.
fw_confirm_or_rollback() {
  local left key confirmed=0
  printf '\n  %s%s⚠  Test before you leave!%s\n' "$YEL" "$BOLD" "$RST"
  printf '  Open a %sNEW%s terminal and log in over SSH. This session stays alive either way.\n' "$BOLD" "$RST"
  printf '  Press %sEnter%s here to KEEP the firewall. Otherwise everything is rolled back automatically.\n\n' "$BOLD" "$RST"
  while read -rsn1 -t 0.05 _; do :; done            # drop keystrokes typed ahead
  tput civis 2>/dev/null
  while :; do
    left=$(( FW_ROLLBACK_SECS - (SECONDS - FW_ARMED_AT) ))
    (( left > 0 )) || break
    printf '\r\033[K  %s⏳%s Auto-rollback in %s%3ds%s  ·  press Enter to keep the firewall' \
      "$YEL" "$RST" "$BOLD" "$left" "$RST"
    if IFS= read -rsn1 -t 1 key; then
      if [[ -z $key ]]; then confirmed=1; break; fi
    fi
  done
  tput cnorm 2>/dev/null
  printf '\r\033[K'
  if (( confirmed )); then
    fw_disarm_timer
    ok "Firewall confirmed and active."
    info "Backup of the previous config: ${FW_BACKUP_DIR}"
    return 0
  fi
  fw_rollback
  err "No confirmation received, so the previous firewall state was restored."
  info "Backup: ${FW_BACKUP_DIR}"
  return 1
}

task_fw_secure() {
  section "Firewall (UFW), secure setup"
  fw_prepare || return 1
  echo
  steps_begin "$(fw_count)"
  fw_exec; local rc=$?
  finish $rc
  if (( rc == 0 )); then
    fw_confirm_or_rollback
  fi
}

# ---------- Status & audit ----------
fw_audit_listeners() {
  local st="$1" active=$2 proto port proc line mark
  printf '\n  %sServices listening on all interfaces%s\n' "$BOLD" "$RST"
  local seen=0
  while IFS='|' read -r proto port proc; do
    [[ -z $port ]] && continue
    [[ $proc == docker-proxy ]] && continue                 # covered by the Docker audit
    seen=1
    if (( ! active )); then
      mark="${RED}✘ no firewall${RST}"
    elif grep -Eq "^${port}(/${proto})?[[:space:]]" <<< "$st"; then
      mark="${GRN}✔ allowed${RST}"
    else
      mark="${YEL}⛔ denied by default${RST}"
    fi
    printf '    %-8s %-6s %-18s %s\n' "$proto" "$port" "$proc" "$mark"
  done < <(ss -lntup 2>/dev/null | awk 'NR>1 {
      n=split($5,a,":"); port=a[n]; addr=substr($5,1,length($5)-length(port)-1);
      proc="-"; if (match($0,/\(\("[^"]+"/)) proc=substr($0,RSTART+3,RLENGTH-4);
      if (addr=="0.0.0.0" || addr=="*" || addr=="[::]" || addr=="::") print $1"|"port"|"proc }' | sort -t'|' -k1,1 -k2,2n -u)
  (( seen )) || info "none"
}

fw_audit_docker() {
  command -v docker >/dev/null 2>&1 || return 0
  if ! docker info >/dev/null 2>&1; then warn "Docker is installed but its daemon is not running."; return 0; fi
  local guard=0 name proto cport hport mark found=0
  grep -q "^${FW_DOCKER_BEGIN}\$" "$FW_AFTER_RULES" 2>/dev/null && guard=1
  printf '\n  %sDocker published ports%s\n' "$BOLD" "$RST"
  if (( guard )); then
    ok "Docker protection is installed (DOCKER-USER rules in after.rules)"
  else
    err "Docker protection is NOT installed: published ports bypass UFW and are open to the internet"
  fi
  while IFS='|' read -r name proto cport hport; do
    [[ -z $name ]] && continue
    found=1
    if (( ! guard )); then          mark="${RED}✘ exposed${RST}"
    elif fw_route_allowed "$cport" "$proto"; then mark="${GRN}✔ allowed${RST}"
    else                            mark="${YEL}⛔ blocked${RST}"; fi
    printf '    %-24s host :%-6s container %-10s %s\n' "$name" "$hport" "${cport}/${proto}" "$mark"
  done < <(docker_published)
  (( found )) || info "no container publishes a port on all interfaces"
  docker_has_ranges && warn "Some containers publish port ranges; those are not analysed here."
  return 0
}

task_fw_status() {
  section "Firewall status & audit"
  if ! command -v ufw >/dev/null 2>&1; then
    warn "UFW is not installed. Use 'Secure setup' first."
    fw_audit_docker
    return 0
  fi
  local st active=0
  st=$(ufw status verbose 2>&1)
  if grep -q '^Status: active' <<< "$st"; then active=1; ok "UFW is ${BOLD}active${RST}"
  else err "UFW is ${BOLD}not active${RST}"; fi
  echo; sed 's/^/    /' <<< "$st"
  fw_audit_listeners "$st" "$active"
  fw_audit_docker
}

task_fw_disable() {
  section "Disable firewall"
  if ! command -v ufw >/dev/null 2>&1; then warn "UFW is not installed."; return 0; fi
  warn "The server will have no firewall (Docker rules from this tool stay in after.rules but are inactive)."
  confirm "Disable UFW now?" || { info "Cancelled."; return 0; }
  if ufw disable >>"$LOG" 2>&1; then ok "UFW disabled."; else err "Could not disable UFW (see $LOG)."; fi
}

fw_menu() {
  need_debian_family "The UFW firewall module" || { pause; return 99; }
  local -a items=("Secure setup (recommended)" "Rules by hand" "Status & audit" "Disable firewall" "Back")
  local -a descs=(
    "Deny-by-default, SSH protected, Docker bypass closed, auto-rollback safety net"
    "Add or delete rules, default policies, logging, ping on/off, reset"
    "Show UFW rules, what is listening, and which Docker ports are exposed"
    "Turn UFW off (emergency)"
    "Return to the main screen")
  while true; do
    banner compact
    menu_title "Security › Firewall (UFW)"
    SM_BADGE=()
    if ufw_is_active; then SM_BADGE[0]="${GRN}● UFW active"; else SM_BADGE[0]="${YEL}○ UFW inactive"; fi
    SM_REDRAW=1
    select_menu items descs 0 "↑/↓ move  ·  Enter select  ·  q back"
    SM_REDRAW=0; SM_BADGE=()
    case $MENU_SEL in
      -1) continue ;;
      0) task_fw_secure;  pause ;;
      1) fwx_menu ;;
      2) task_fw_status;  pause ;;
      3) task_fw_disable; pause ;;
      *) UI_COLLECT_AT=-999; return 0 ;;
    esac
    UI_COLLECT_AT=-999
  done
}

# ============================================================
#  SSH HARDENING + FAIL2BAN
#  - SSH settings go into a drop-in file that is read FIRST (00-...), because sshd keeps the
#    first value it sees. Your own sshd_config is never rewritten (only an Include line is added
#    when missing, and Port lines are commented out when you change the port).
#  - Every change has a backup, an automatic rollback timer and a "test in a new terminal" step.
# ============================================================
SSHD_DIR="${SSHD_DIR:-/etc/ssh}"
SYSD_DIR="${SYSD_DIR:-/etc/systemd/system}"
F2B_DIR="${F2B_DIR:-/etc/fail2ban}"
SSH_CONF_NAME="00-server-setup.conf"
SSH_ROLLBACK_SECS="${SSH_ROLLBACK_SECS:-120}"
SSH_UNIT="ssh-safety-rollback"
SSH_PIDFILE="/run/ssh-safety-rollback.pid"
SSH_BACKUP_DIR=""; SSH_ARMED_AT=0
SSH_LINES=(); SSH_NEWPORT=""; SSH_OLD_PORTS=(); SSH_CLOSE_OLD=0; SSH_UFW=0; SSH_SKIP_LINES=0

# ---- generic dead-man switch (used by the SSH module) ----
safety_disarm() {   # UNIT PIDFILE
  systemctl stop "$1.timer" "$1.service" >/dev/null 2>&1 || true
  systemctl reset-failed "$1.service" >/dev/null 2>&1 || true
  if [[ -f $2 ]]; then kill "$(cat "$2")" 2>/dev/null || true; rm -f "$2"; fi
  return 0
}
safety_arm() {      # UNIT PIDFILE SECONDS SCRIPT
  safety_disarm "$1" "$2"
  if command -v systemd-run >/dev/null 2>&1 && [[ -d /run/systemd/system ]]; then
    if systemd-run --quiet --unit="$1" --on-active="${3}s" /bin/bash "$4"; then
      return 0
    fi
  fi
  setsid nohup bash -c "sleep $3; bash '$4'" >/dev/null 2>&1 &
  echo $! > "$2"
  return 0
}

# ---- small helpers ----
ssh_svc()         { if systemctl cat ssh.service >/dev/null 2>&1; then echo ssh; else echo sshd; fi; }
ssh_socket_mode() { systemctl is-active --quiet ssh.socket 2>/dev/null; }
ssh_conf_path()   { echo "$SSHD_DIR/sshd_config.d/$SSH_CONF_NAME"; }
ssh_sock_path()   { echo "$SYSD_DIR/ssh.socket.d/server-setup.conf"; }

# Lines "user|home" for root and normal login users
ssh_users() {
  getent passwd | awk -F: '($3==0 || ($3>=1000 && $3<65534)) && $7 !~ /(nologin|false)$/ {print $1"|"$6}'
}

# Users that have at least one public key in authorized_keys
ssh_key_owners() {
  local u h
  while IFS='|' read -r u h; do
    [[ -f "$h/.ssh/authorized_keys" ]] || continue
    if grep -Eq '(^|[[:space:]])(ssh-(rsa|ed25519|dss)|ecdsa-sha2-nistp[0-9]+|sk-[a-z0-9@.-]+) ' "$h/.ssh/authorized_keys" 2>/dev/null; then
      echo "$u"
    fi
  done < <(ssh_users)
}

# OpenSSH >= 8.7 calls it KbdInteractiveAuthentication, older versions ChallengeResponseAuthentication
ssh_kbd_key() {
  if sshd -T -f "$SSHD_DIR/sshd_config" 2>/dev/null | grep -qi '^kbdinteractiveauthentication '; then
    echo KbdInteractiveAuthentication
  else
    echo ChallengeResponseAuthentication
  fi
}

# ssh_add_key USER "text with one or more public keys"  -> 0 if at least one key was installed
ssh_add_key() {
  local user=$1 text=$2 home line tmp n=0 ak
  home=$(getent passwd "$user" | cut -d: -f6)
  [[ -n $home && -d $home ]] || { err "No home directory for $user."; return 1; }
  install -d -m 700 "$home/.ssh" || return 1
  ak="$home/.ssh/authorized_keys"; touch "$ak" || return 1
  tmp=$(mktemp) || return 1
  while IFS= read -r line; do
    line=${line%$'\r'}
    [[ -z ${line//[[:space:]]/} || $line == \#* ]] && continue
    printf '%s\n' "$line" > "$tmp"
    local key_ok=0 key_re='^(ssh-(rsa|ed25519)|ecdsa-sha2-nistp[0-9]+|sk-[a-z0-9@.-]+)[[:space:]]+[A-Za-z0-9+/=]{20,}'
    if [[ $line =~ $key_re ]]; then
      key_ok=1
      if command -v ssh-keygen >/dev/null 2>&1; then
        ssh-keygen -l -f "$tmp" >/dev/null 2>&1 || key_ok=0
      fi
    fi
    if (( key_ok )); then
      grep -qxF -- "$line" "$ak" || printf '%s\n' "$line" >> "$ak"
      n=$(( n + 1 ))
    else
      err "Not a valid public key: ${line:0:45}..."
    fi
  done <<< "$text"
  rm -f "$tmp"
  chown -R "$user:$(id -gn "$user" 2>/dev/null || echo "$user")" "$home/.ssh" 2>/dev/null
  chmod 700 "$home/.ssh"; chmod 600 "$ak"
  (( n > 0 ))
}

ssh_offer_key() {
  printf '\n  %sHow to get a key%s  on YOUR computer run:  ssh-keygen -t ed25519   then show it with:  cat ~/.ssh/id_ed25519.pub\n\n' "$GRY" "$RST"
  confirm "Paste a public key now?" 0 || return 1
  local user=root
  if [[ -n ${SUDO_USER:-} && $SUDO_USER != root ]]; then
    local -a u=("root" "$SUDO_USER") d=("" "")
    choose "Install the key for which user?" u d 0; user=${u[MENU_SEL]}
  fi
  ask_paste "Paste your PUBLIC key (one line starting with ssh-ed25519 / ssh-rsa / ecdsa-...)"
  [[ -n ${REPLY_TEXT//[[:space:]]/} ]] || return 1
  ssh_add_key "$user" "$REPLY_TEXT" || return 1
  ok "Key installed for $user."
}

# ---- questions ----
ssh_prepare() {
  SSH_LINES=(); SSH_NEWPORT=""; SSH_OLD_PORTS=(); SSH_CLOSE_OLD=0; SSH_UFW=0
  if ! command -v sshd >/dev/null 2>&1 || [[ ! -f "$SSHD_DIR/sshd_config" ]]; then
    err "OpenSSH server (sshd) is not installed on this machine."; return 1
  fi
  SSH_BACKUP_DIR="/root/ssh-backup-$(date +%Y%m%d-%H%M%S)"

  local -a items=(
    "Key-only login (disable passwords)"
    "Root login with keys only"
    "Slow down brute force (3 tries, 30 s to log in)"
    "Disable X11 and agent forwarding"
    "Drop dead connections (after ~10 min)"
    "Change the SSH port")
  local -a descs=(
    "Needs an SSH key. Strongest single protection against password guessing"
    "PermitRootLogin prohibit-password: root can never log in with a password"
    "MaxAuthTries 3, LoginGraceTime 30, MaxStartups 10:30:60"
    "X11Forwarding no, AllowAgentForwarding no (TCP forwarding is left alone)"
    "ClientAliveInterval 300, ClientAliveCountMax 2"
    "Moves SSH to a port you choose, the old one stays open until you confirm")
  local -a chk=(1 1 1 1 1 0)
  multi_choose "Which SSH protections do you want?" items descs chk

  # ---- keys ----
  if (( chk[0] || chk[1] )); then
    local owners; owners=$(ssh_key_owners | tr '\n' ' ')
    if [[ -n $owners ]]; then
      info "SSH keys found for: ${owners}"
    else
      warn "No SSH key is installed for any user. Key-only login would lock you out."
      if ! ssh_offer_key; then
        warn "Skipping the key-based options (key-only login and root keys-only)."
        chk[0]=0; chk[1]=0
      fi
    fi
  fi
  if (( chk[0] )); then
    warn "Passwords will stop working over SSH. You will need the matching PRIVATE key on your computer."
    if ! confirm "Do you have that private key and can you log in with it?" 1; then
      info "Keeping password login."; chk[0]=0; chk[1]=0
    fi
  fi

  # ---- port ----
  if (( chk[5] )); then
    read -ra SSH_OLD_PORTS <<< "$(detect_ssh_ports)"
    (( ${#SSH_OLD_PORTS[@]} )) || SSH_OLD_PORTS=(22)
    local p
    while :; do
      ask_line "New SSH port (1024-65535, empty = skip)"
      p=${REPLY_LINE// /}
      if [[ -z $p ]]; then info "Port change skipped."; chk[5]=0; break; fi
      if [[ $p =~ ^[0-9]{1,5}$ ]] && (( 10#$p >= 1024 && 10#$p <= 65535 )); then
        p=$(( 10#$p ))
        if in_list "$p" "${SSH_OLD_PORTS[@]}"; then err "$p is already an SSH port."; continue; fi
        if port_in_use "$p"; then err "Port $p is used by another service."; continue; fi
        SSH_NEWPORT=$p; break
      fi
      err "Enter a number between 1024 and 65535."
    done
    if [[ -n $SSH_NEWPORT ]]; then
      ufw_is_active && SSH_UFW=1
      if confirm "After you confirm the new port works, close the old port(s) ${SSH_OLD_PORTS[*]}?" 0; then
        SSH_CLOSE_OLD=1
      fi
      if (( SSH_UFW )); then
        info "UFW is active: the new port gets a rate-limited rule automatically."
      else
        warn "If your provider has a cloud firewall, open port $SSH_NEWPORT there too."
      fi
    fi
  fi

  # ---- settings ----
  SSH_LINES=("PermitEmptyPasswords no")
  (( chk[0] )) && SSH_LINES+=("PasswordAuthentication no" "$(ssh_kbd_key) no" "PubkeyAuthentication yes")
  (( chk[1] )) && SSH_LINES+=("PermitRootLogin prohibit-password")
  (( chk[2] )) && SSH_LINES+=("MaxAuthTries 3" "LoginGraceTime 30" "MaxStartups 10:30:60")
  (( chk[3] )) && SSH_LINES+=("X11Forwarding no" "AllowAgentForwarding no")
  (( chk[4] )) && SSH_LINES+=("ClientAliveInterval 300" "ClientAliveCountMax 2")

  printf '\n  %sThese settings will be applied:%s\n' "$BOLD" "$RST"
  local l
  for l in "${SSH_LINES[@]}"; do printf '    %s%s%s\n' "$CYN" "$l" "$RST"; done
  [[ -n $SSH_NEWPORT ]] && printf '    %sPort %s%s %s(plus the current: %s)%s\n' "$CYN" "$SSH_NEWPORT" "$RST" "$GRY" "${SSH_OLD_PORTS[*]}" "$RST"
  echo
  confirm "Apply these SSH settings? (backup + automatic rollback are set up)" 0 || { info "Cancelled."; return 1; }
}

# ---- backup + rollback script ----
ssh_backup() {
  mkdir -p "$SSH_BACKUP_DIR" && chmod 700 "$SSH_BACKUP_DIR" || return 1
  local -a paths=("${SSHD_DIR#/}/sshd_config")
  [[ -d "$SSHD_DIR/sshd_config.d" ]] && paths+=("${SSHD_DIR#/}/sshd_config.d")
  [[ -d "$SYSD_DIR/ssh.socket.d" ]]  && paths+=("${SYSD_DIR#/}/ssh.socket.d")
  tar -czf "$SSH_BACKUP_DIR/etc-ssh.tar.gz" -C / "${paths[@]}" || return 1
  local svc sock=0
  svc=$(ssh_svc); ssh_socket_mode && sock=1
  {
    echo '#!/bin/bash'
    echo '# Written by server-setup.sh: puts the SSH configuration back as it was.'
    echo "rm -f '$(ssh_conf_path)' '$(ssh_sock_path)'"
    echo "tar -xzf '$SSH_BACKUP_DIR/etc-ssh.tar.gz' -C / 2>/dev/null"
    echo "systemctl daemon-reload >/dev/null 2>&1"
    (( sock )) && echo "systemctl restart ssh.socket >/dev/null 2>&1"
    echo "systemctl reload $svc >/dev/null 2>&1 || systemctl restart $svc >/dev/null 2>&1"
    if (( SSH_UFW )) && [[ -n $SSH_NEWPORT ]]; then
      echo "ufw --force delete limit ${SSH_NEWPORT}/tcp >/dev/null 2>&1"
    fi
    echo "exit 0"
  } > "$SSH_BACKUP_DIR/rollback.sh"
  chmod 700 "$SSH_BACKUP_DIR/rollback.sh"
}

ssh_arm_timer() { safety_arm "$SSH_UNIT" "$SSH_PIDFILE" $(( SSH_ROLLBACK_SECS + 20 )) "$SSH_BACKUP_DIR/rollback.sh"; }
ssh_rollback() {
  safety_disarm "$SSH_UNIT" "$SSH_PIDFILE"
  [[ -f "$SSH_BACKUP_DIR/rollback.sh" ]] && bash "$SSH_BACKUP_DIR/rollback.sh" >>"$LOG" 2>&1
  return 0
}

# ---- configuration files ----
ssh_ensure_include() {
  local main="$SSHD_DIR/sshd_config"
  grep -Eiq '^[[:space:]]*Include[[:space:]].*sshd_config\.d' "$main" && return 0
  sed -i "1i Include $SSHD_DIR/sshd_config.d/*.conf" "$main"
}

# Comment out Port lines everywhere except in our own file, so the ports in our file are the only ones
ssh_neutralize_ports() {
  local f
  for f in "$SSHD_DIR/sshd_config" "$SSHD_DIR"/sshd_config.d/*.conf; do
    [[ -f $f && $f != "$(ssh_conf_path)" ]] || continue
    sed -i -E 's/^([[:space:]]*Port[[:space:]]+[0-9].*)$/# server-setup disabled: \1/I' "$f" || return 1
  done
}

# ssh_write_conf [PORT...]
ssh_write_conf() {
  local conf; conf=$(ssh_conf_path)
  mkdir -p "$SSHD_DIR/sshd_config.d" || return 1
  local l p
  {
    echo "# Managed by server-setup.sh on $(date '+%F %T')"
    echo "# Named 00-... on purpose: sshd uses the FIRST value it finds for each option."
    for l in "${SSH_LINES[@]}"; do echo "$l"; done
    for p in "$@"; do echo "Port $p"; done
  } > "$conf" || return 1
  chmod 644 "$conf"
  ssh_ensure_include
}

ssh_write_socket() {   # PORT...
  mkdir -p "$SYSD_DIR/ssh.socket.d" || return 1
  local p
  {
    echo "[Socket]"
    echo "ListenStream="
    for p in "$@"; do echo "ListenStream=$p"; done
  } > "$(ssh_sock_path)"
}

ssh_apply_conf() {
  local -a ports=()
  if [[ -n $SSH_NEWPORT ]]; then
    ports=("${SSH_OLD_PORTS[@]}" "$SSH_NEWPORT")
    ssh_neutralize_ports || return 1
    ssh_socket_mode && { ssh_write_socket "${ports[@]}" || return 1; }
  else
    # keep ports chosen by an earlier run, otherwise sshd would fall back to 22
    local conf; conf=$(ssh_conf_path)
    [[ -f $conf ]] && read -ra ports <<< "$(awk '$1=="Port" {print $2}' "$conf" | tr '\n' ' ')"
  fi
  ssh_write_conf "${ports[@]}"
}

ssh_validate() { sshd -t -f "$SSHD_DIR/sshd_config"; }

ssh_reload() {
  local svc; svc=$(ssh_svc)
  systemctl daemon-reload || return 1
  if ssh_socket_mode; then systemctl restart ssh.socket || return 1; fi
  systemctl reload "$svc" || systemctl restart "$svc" || return 1
  sleep 1
}

ssh_open_ufw() { ufw limit "${SSH_NEWPORT}/tcp" comment 'SSH rate-limited'; }

# Checks the settings sshd really uses (sshd -T), and that the new port is listening
ssh_verify() {
  local eff l key want got i
  eff=$(sshd -T -f "$SSHD_DIR/sshd_config" 2>&1) || { echo "sshd -T failed"; return 1; }
  for l in "${SSH_LINES[@]}"; do
    (( ${SSH_SKIP_LINES:-0} )) && break
    key=${l%% *}; want=${l#* }; key=${key,,}; want=${want,,}
    got=$(awk -v k="$key" '$1==k { sub(/^[^ ]+ /,""); print; exit }' <<< "$eff"); got=${got,,}
    [[ $want == prohibit-password ]] && want=without-password
    [[ $got  == prohibit-password ]] && got=without-password
    if [[ $got != "$want" ]]; then echo "sshd uses '$key $got' but '$want' was requested"; return 1; fi
  done
  if [[ -n $SSH_NEWPORT ]]; then
    for i in 1 2 3 4 5; do port_in_use "$SSH_NEWPORT" && return 0; sleep 1; done
    echo "nothing is listening on port $SSH_NEWPORT"; return 1
  fi
  return 0
}

ssh_count() { echo $(( 6 + (SSH_UFW && ${#SSH_NEWPORT} > 0 ? 1 : 0) )); }

ssh_exec() {
  run "Backing up the SSH configuration"            ssh_backup     || return 1
  if (( SSH_UFW )) && [[ -n $SSH_NEWPORT ]]; then
    run "Opening port ${SSH_NEWPORT} in UFW"        ssh_open_ufw   || { ssh_rollback; return 1; }
  fi
  run "Writing the hardened SSH settings"           ssh_apply_conf || { ssh_rollback; return 1; }
  run "Checking the configuration (sshd -t)"        ssh_validate   || { ssh_rollback; err "sshd rejected the settings, nothing was changed."; return 1; }
  run "Arming the ${SSH_ROLLBACK_SECS}s safety rollback"         ssh_arm_timer  || { ssh_rollback; return 1; }
  run "Reloading SSH (your session stays connected)" ssh_reload    || { ssh_rollback; err "Reload failed, previous settings restored."; return 1; }
  run "Verifying the live settings"                 ssh_verify     || { ssh_rollback; err "Verification failed, previous settings restored."; return 1; }
  SSH_ARMED_AT=$SECONDS
  return 0
}

# After confirmation: keep only the new port
ssh_final_conf() {
  ssh_write_conf "$SSH_NEWPORT" || return 1
  if ssh_socket_mode; then ssh_write_socket "$SSH_NEWPORT" || return 1; fi
  ssh_validate
}
ssh_close_old_ufw() {
  local p
  (( SSH_UFW )) || return 0
  for p in "${SSH_OLD_PORTS[@]}"; do
    ufw --force delete limit "${p}/tcp" >/dev/null 2>&1
    ufw --force delete allow "${p}/tcp" >/dev/null 2>&1
    ufw --force delete allow "$p"       >/dev/null 2>&1
  done
  return 0
}
ssh_finalize() {
  echo
  steps_begin 3
  run "Switching SSH to the new port only"   ssh_final_conf      || return 1
  run "Reloading SSH"                        ssh_reload          || return 1
  run "Closing the old port(s) in UFW"       ssh_close_old_ufw   || return 1
  finish 0
  if (( SSH_UFW )); then
    local p
    for p in "${SSH_OLD_PORTS[@]}"; do
      if ufw status 2>/dev/null | grep -Eq "^${p}(/tcp)?[[:space:]]"; then
        warn "UFW still has a rule for port $p (maybe IP-restricted). Check:  ufw status numbered"
      fi
    done
  fi
}

# If Fail2ban's sshd jail was set up earlier, point it at the current ports
f2b_update_port() {
  local jail="$F2B_DIR/jail.d/server-setup.local" ports
  [[ -f $jail ]] || return 0
  ports=$(detect_ssh_ports | xargs | tr ' ' ',')
  [[ -n $ports ]] || return 0
  sed -i "/^\[sshd\]/,/^\[/ s/^port *=.*/port    = $ports/" "$jail"
  systemctl restart fail2ban >/dev/null 2>&1 || true
}

ssh_confirm_or_rollback() {
  local left key confirmed=0 target
  target=${SSH_NEWPORT:+ -p $SSH_NEWPORT}
  printf '\n  %s%s⚠  Test before you leave!%s\n' "$YEL" "$BOLD" "$RST"
  printf '  Open a %sNEW%s terminal and log in:  %sssh%s user@this-server%s\n' "$BOLD" "$RST" "$CYN" "$target" "$RST"
  printf '  (with your %skey%s if you disabled passwords). This session stays alive either way.\n' "$BOLD" "$RST"
  printf '  Press %sEnter%s here once the new login works. Otherwise everything is rolled back automatically.\n\n' "$BOLD" "$RST"
  while read -rsn1 -t 0.05 _; do :; done
  tput civis 2>/dev/null
  while :; do
    left=$(( SSH_ROLLBACK_SECS - (SECONDS - SSH_ARMED_AT) ))
    (( left > 0 )) || break
    printf '\r\033[K  %s⏳%s Auto-rollback in %s%3ds%s  ·  press Enter when the new login works' "$YEL" "$RST" "$BOLD" "$left" "$RST"
    if IFS= read -rsn1 -t 1 key; then
      if [[ -z $key ]]; then confirmed=1; break; fi
    fi
  done
  tput cnorm 2>/dev/null
  printf '\r\033[K'
  if (( confirmed )); then
    if [[ -n $SSH_NEWPORT ]] && (( SSH_CLOSE_OLD )); then
      if ! ssh_finalize; then
        ssh_rollback; err "Could not finish the port change, previous settings restored."; return 1
      fi
    fi
    safety_disarm "$SSH_UNIT" "$SSH_PIDFILE"
    f2b_update_port
    ok "SSH settings confirmed."
    info "Backup of the previous configuration: ${SSH_BACKUP_DIR}"
    return 0
  fi
  ssh_rollback
  err "No confirmation received, so the previous SSH settings were restored."
  info "Backup: ${SSH_BACKUP_DIR}"
  return 1
}

task_ssh_harden() {
  section "SSH hardening"
  ssh_prepare || return 1
  echo
  steps_begin "$(ssh_count)"
  ssh_exec; local rc=$?
  finish $rc
  if (( rc == 0 )); then ssh_confirm_or_rollback; fi
}

# ============================================================
#  FAIL2BAN
# ============================================================
F2B_LEVEL=1; F2B_RECIDIVE=1; F2B_IGNORE=(); F2B_PORTS=""; F2B_UFW=0

f2b_prepare() {
  F2B_IGNORE=(); F2B_PORTS=""; F2B_UFW=0
  need_debian_family "The Fail2ban module" || return 1
  detect_os || return 1
  local -a items=("Balanced" "Strict" "Paranoid")
  local -a descs=(
    "5 failed logins in 10 min  →  banned for 1 hour"
    "3 failed logins in 10 min  →  banned for 24 hours"
    "2 failed logins in 10 min  →  banned for 7 days")
  choose "How strict should the SSH protection be?" items descs 1
  F2B_LEVEL=$MENU_SEL
  if confirm "Also ban repeat offenders for a week (recidive)?" 0; then F2B_RECIDIVE=1; else F2B_RECIDIVE=0; fi

  local cip; cip=$(detect_client_ip)
  if [[ -n $cip ]] && confirm "Never ban your current IP ($cip)?" 0; then F2B_IGNORE+=("$cip"); fi
  local t ok_all
  while :; do
    ask_line "Other IPs that must never be banned (space/comma separated, empty = none)"
    ok_all=1
    local -a toks; read -ra toks <<< "$REPLY_LINE"
    for t in "${toks[@]}"; do valid_ip "$t" || { err "Invalid IP: $t"; ok_all=0; }; done
    (( ok_all )) && break
  done
  F2B_IGNORE+=("${toks[@]}")

  F2B_PORTS=$(detect_ssh_ports | xargs | tr ' ' ',')
  ufw_is_active && F2B_UFW=1
  info "Protected SSH port(s): ${F2B_PORTS:-ssh}   ·   ban method: $( (( F2B_UFW )) && echo UFW || echo 'default (iptables/nftables)')"
  confirm "Install and enable Fail2ban with these settings?" 0 || { info "Cancelled."; return 1; }
}

f2b_install() {   # install only what is missing
  local -a need=(); local p
  for p in fail2ban python3-systemd; do pm_has "$p" || need+=("$p"); done
  if (( ${#need[@]} == 0 )); then echo "Fail2ban is already installed: skipping the installation."; return 0; fi
  apt_run 1 update && apt_run 2 install "${need[@]}"
}

f2b_write_jail() {
  local maxretry bantime
  case $F2B_LEVEL in 0) maxretry=5; bantime=1h ;; 1) maxretry=3; bantime=24h ;; *) maxretry=2; bantime=7d ;; esac
  mkdir -p "$F2B_DIR/jail.d" || return 1
  {
    echo "# Managed by server-setup.sh on $(date '+%F %T')"
    echo "[DEFAULT]"
    echo "backend  = systemd"
    echo "findtime = 10m"
    echo "bantime  = $bantime"
    echo "maxretry = $maxretry"
    echo "ignoreip = 127.0.0.1/8 ::1 ${F2B_IGNORE[*]:-}"
    if (( F2B_UFW )); then
      echo "banaction = ufw"
      echo "banaction_allports = ufw"
    fi
    echo
    echo "[sshd]"
    echo "enabled = true"
    echo "port    = ${F2B_PORTS:-ssh}"
    if (( F2B_RECIDIVE )); then
      echo
      echo "[recidive]"
      echo "enabled  = true"
      echo "backend  = auto"
      echo "logpath  = /var/log/fail2ban.log"
      echo "bantime  = 1w"
      echo "findtime = 1d"
      echo "maxretry = 3"
    fi
  } > "$F2B_DIR/jail.d/server-setup.local" || return 1
  (( F2B_RECIDIVE )) && { touch /var/log/fail2ban.log; }
  return 0
}

f2b_test() {
  if ! fail2ban-client -t; then
    rm -f "$F2B_DIR/jail.d/server-setup.local"
    return 1
  fi
}

f2b_start() {
  systemctl enable fail2ban || return 1
  systemctl restart fail2ban || return 1
  local i
  for i in $(seq 1 20); do
    fail2ban-client ping >/dev/null 2>&1 && return 0
    sleep 1
  done
  echo "fail2ban did not answer within 20 seconds"; return 1
}

f2b_verify() { fail2ban-client status sshd; }

task_fail2ban() {
  section "Fail2ban"
  f2b_prepare || return 1
  echo
  steps_begin 5
  run "Installing Fail2ban"                    f2b_install    || { finish 1; return 1; }
  run "Writing the jail configuration"         f2b_write_jail || { finish 1; return 1; }
  run "Testing the configuration"              f2b_test       || { finish 1; err "Configuration test failed; the jail file was removed."; return 1; }
  run "Starting Fail2ban"                      f2b_start      || { finish 1; return 1; }
  run "Verifying the sshd jail"                f2b_verify     || { finish 1; return 1; }
  finish 0
  info "See bans anytime:  fail2ban-client status sshd      ·      unban:  use 'Unban an IP' in this menu"
}

# ---- status & audit ----
ssh_row() {   # LABEL VALUE LEVEL(0 good,1 warn,2 bad) NOTE
  local mark
  case $3 in 0) mark="${GRN}✔${RST}" ;; 1) mark="${YEL}!${RST}" ;; *) mark="${RED}✘${RST}" ;; esac
  printf '    %s %-24s %-16s %s%s%s\n' "$mark" "$1" "$2" "$GRY" "${4:-}" "$RST"
}

ssh_audit() {
  local eff ports v
  printf '  %sSSH daemon (effective settings)%s\n' "$BOLD" "$RST"
  if ! command -v sshd >/dev/null 2>&1 || ! eff=$(sshd -T -f "$SSHD_DIR/sshd_config" 2>/dev/null) || [[ -z $eff ]]; then
    warn "sshd is not installed or its configuration cannot be read."; return 0
  fi
  _ssh_get() { awk -v k="$1" '$1==k { sub(/^[^ ]+ /,""); print; exit }' <<< "$eff"; }
  ports=$(awk '$1=="port" {print $2}' <<< "$eff" | sort -un | xargs)
  ssh_row "Port" "${ports:-?}" 0 "$( [[ $ports == 22 ]] && echo 'default port: constant scanning, fail2ban recommended')"
  v=$(_ssh_get permitrootlogin)
  case $v in
    no)                              ssh_row "Root login" "$v" 0 "disabled" ;;
    without-password|prohibit-password|forced-commands-only) ssh_row "Root login" "$v" 0 "keys only" ;;
    *)                               ssh_row "Root login" "$v" 2 "root can log in with a password" ;;
  esac
  v=$(_ssh_get passwordauthentication)
  if [[ $v == no ]]; then ssh_row "Password login" "$v" 0 "keys only"; else ssh_row "Password login" "$v" 1 "passwords can be guessed"; fi
  v=$(_ssh_get pubkeyauthentication);     [[ $v == yes ]] && ssh_row "Key login" "$v" 0 || ssh_row "Key login" "$v" 1
  v=$(_ssh_get permitemptypasswords);     [[ $v == no  ]] && ssh_row "Empty passwords" "$v" 0 || ssh_row "Empty passwords" "$v" 2 "must be no"
  v=$(_ssh_get maxauthtries);             if [[ $v =~ ^[0-9]+$ ]] && (( v <= 4 )); then ssh_row "Max auth tries" "$v" 0; else ssh_row "Max auth tries" "${v:-?}" 1 "3 is recommended"; fi
  v=$(_ssh_get logingracetime);           if [[ $v =~ ^[0-9]+$ ]] && (( v <= 30 )); then ssh_row "Login grace time" "${v}s" 0; else ssh_row "Login grace time" "${v:-?}" 1 "30 is recommended"; fi
  v=$(_ssh_get x11forwarding);            [[ $v == no ]] && ssh_row "X11 forwarding" "$v" 0 || ssh_row "X11 forwarding" "$v" 1 "not needed on a server"
  v=$(_ssh_get allowagentforwarding);     [[ $v == no ]] && ssh_row "Agent forwarding" "$v" 0 || ssh_row "Agent forwarding" "$v" 1
  local owners; owners=$(ssh_key_owners | xargs)
  if [[ -n $owners ]]; then ssh_row "Authorized keys" "present" 0 "users: $owners"; else ssh_row "Authorized keys" "none" 1 "nobody can log in with a key yet"; fi
  [[ -f $(ssh_conf_path) ]] && info "Managed settings file: $(ssh_conf_path)"
  return 0
}

f2b_audit() {
  printf '\n  %sFail2ban%s\n' "$BOLD" "$RST"
  if ! command -v fail2ban-client >/dev/null 2>&1; then
    warn "Fail2ban is not installed. Use 'Install & configure Fail2ban'."; return 0
  fi
  if ! systemctl is-active --quiet fail2ban 2>/dev/null; then
    err "Fail2ban is installed but not running."; return 0
  fi
  ok "Fail2ban is running"
  local jails j st
  jails=$(fail2ban-client status 2>/dev/null | sed -n 's/.*Jail list:[[:space:]]*//p' | tr -d ',')
  if [[ -z $jails ]]; then warn "No jails are enabled."; return 0; fi
  for j in $jails; do
    st=$(fail2ban-client status "$j" 2>/dev/null)
    printf '    %s%-10s%s failed now: %-4s total failed: %-6s banned now: %-4s total banned: %s\n' "$CYN" "$j" "$RST" \
      "$(sed -n 's/.*Currently failed:[[:space:]]*//p' <<< "$st")" \
      "$(sed -n 's/.*Total failed:[[:space:]]*//p' <<< "$st")" \
      "$(sed -n 's/.*Currently banned:[[:space:]]*//p' <<< "$st")" \
      "$(sed -n 's/.*Total banned:[[:space:]]*//p' <<< "$st")"
    local ips; ips=$(sed -n 's/.*Banned IP list:[[:space:]]*//p' <<< "$st")
    [[ -n ${ips// /} ]] && printf '      %sbanned: %s%s\n' "$GRY" "$ips" "$RST"
  done
  return 0
}

task_ssh_status() {
  section "SSH & Fail2ban, status"
  ssh_audit
  f2b_audit
}

task_f2b_unban() {
  section "Unban an IP"
  if ! command -v fail2ban-client >/dev/null 2>&1 || ! systemctl is-active --quiet fail2ban 2>/dev/null; then
    warn "Fail2ban is not running."; return 0
  fi
  f2b_audit
  echo
  ask_line "IP address to unban (empty = cancel)"
  local ip=${REPLY_LINE// /}
  [[ -n $ip ]] || { info "Cancelled."; return 0; }
  if ! valid_ip "$ip"; then err "That is not a valid IP address."; return 1; fi
  if fail2ban-client unban "$ip" >>"$LOG" 2>&1; then ok "$ip was unbanned."; else err "Could not unban $ip (it may not be banned). See $LOG."; return 1; fi
}

ssh_menu() {
  need_debian_family "The SSH & Fail2ban module" || { pause; return 99; }
  local -a items=("Harden SSH" "Change SSH port" "SSH settings (by hand)" "Install & configure Fail2ban" "Fail2ban (all options)" "Status & audit" "Unban an IP" "Back")
  local -a descs=(
    "Key-only login, root keys-only, brute-force limits, optional new port, auto-rollback"
    "Stand-alone safe port switch-over: new port first, old one closed after you confirm"
    "Every sshd option by hand: who may log in, root login, crypto, banner"
    "Ban IPs that keep failing SSH logins (UFW-aware, never bans your own IP)"
    "Ban time, tries, whitelist, ban/unban, jails: every value by hand"
    "Effective SSH settings, authorized keys, Fail2ban jails and bans"
    "Remove a ban from Fail2ban"
    "Return to the main screen")
  while true; do
    banner compact
    menu_title "Security › SSH & Fail2ban"
    SM_BADGE=()
    SM_BADGE[0]="${GRN}● port ${UI_SSHP:-?}"
    if (( UI_F2B )); then SM_BADGE[1]="${GRN}● running"; else SM_BADGE[1]="${GRY}○ not running"; fi
    SM_REDRAW=1
    select_menu items descs 0 "↑/↓ move  ·  Enter select  ·  q back"
    SM_REDRAW=0; SM_BADGE=()
    case $MENU_SEL in
      -1) continue ;;
      0) task_ssh_harden;  pause ;;
      1) sshx_port_change; pause ;;
      2) sshx_values_menu; pause ;;
      3) task_fail2ban;    pause ;;
      4) f2x_menu ;;
      5) task_ssh_status;  pause ;;
      6) task_f2b_unban;   pause ;;
      *) UI_COLLECT_AT=-999; return 0 ;;
    esac
    UI_COLLECT_AT=-999
  done
}

# ============================================================
#  TASK: FULL SETUP
# ============================================================
task_full() {
  section "Full setup"
  docker_prepare || return 1
  local total=$(( 2 + $(docker_count) ))
  echo
  steps_begin "$total"
  update_exec && docker_exec
  local frc=$?
  finish $frc
  full_summary $frc
  # >>> when you add new tasks: add their *_prepare before steps_begin,
  # >>> add their *_count to $total, and call their *_exec after docker_exec.
}

# ============================================================
#  TAB MENU  (main screen)
#  tab_menu TABS ITEMS   ITEMS entries:  "tab_index|id|Label|bullet one;bullet two;bullet three"
#  Result: MENU_ID (item id, "exit" for q, "__resize" when the window size changed).
#  Keys: ←/→ or Tab switch tab · ↑/↓ move · Enter select · 1-9 pick · ? help · q exit
#  Per-item status text/colour comes from MI_BADGE[id]; MI_NEXT[id]=1 marks the suggested next step.
# ============================================================
TM_TAB=0; declare -ga TM_SEL=(0 0 0 0 0 0 0 0)
declare -gA MI_BADGE=() MI_OK=() MI_NEXT=()
UI_LAST_SIZE=""

ui_size_changed() {
  local now; now="$(term_cols)x$(term_rows)"
  if [[ $now != "$UI_LAST_SIZE" ]]; then UI_LAST_SIZE=$now; return 0; fi
  return 1
}

tab_menu() {
  local -n _tabs=$1 _mi=$2
  local nt=${#_tabs[@]} W rows t i j key rest rc entry fh maxn=0 cardn=4 lw rlw room
  local -a cnt=() sel_idx=() parts=() bul=()
  W=$(ui_width); rows=$(term_rows)
  for (( t = 0; t < nt; t++ )); do cnt[t]=0; done
  for entry in "${_mi[@]}"; do t=${entry%%|*}; cnt[t]=$(( cnt[t] + 1 )); done
  for (( t = 0; t < nt; t++ )); do (( cnt[t] > maxn )) && maxn=${cnt[t]}; done
  (( rows >= BANNER_H + maxn + 12 )) || cardn=1
  fh=$(( 2 + maxn + 1 + cardn + 1 ))
  lw=$(( W - 32 )); (( lw > 36 )) && lw=36; (( lw < 16 )) && lw=16
  (( TM_TAB >= nt )) && TM_TAB=0
  UI_LAST_SIZE="$(term_cols)x$rows"

  tput civis 2>/dev/null
  for (( i = 0; i < fh; i++ )); do printf '\n'; done
  local TM_TOP=0 start wid
  printf '\033[%dA' "$fh"; ui_cursor_row; TM_TOP=$UI_CROW; printf '\033[%dB' "$fh"
  ui_mouse_on
  local resized=0 chosen="" bar rule lab pre n row id label badge num bl pad bullets title hint

  while :; do
    t=$TM_TAB
    # items of the active tab
    sel_idx=(); for (( i = 0; i < ${#_mi[@]}; i++ )); do [[ ${_mi[i]%%|*} == "$t" ]] && sel_idx+=("$i"); done
    n=${#sel_idx[@]}
    (( TM_SEL[t] >= n )) && TM_SEL[t]=$(( n - 1 )); (( TM_SEL[t] < 0 )) && TM_SEL[t]=0

    ui_sync_on
    printf '\033[%dA' "$fh"
    # ---- tab bar + accent rule ----
    tm_bar _tabs
    printf '\r\033[K%s\n' "$TM_BAR"
    start=$TM_ACT_START; wid=$TM_ACT_WID
    (( start + wid > W )) && wid=$(( W - start )); (( wid < 0 )) && wid=0
    rule="  ${DGRY}$(rep '─' "$start")${RST}${CYN}${BOLD}$(rep '━' "$wid")${RST}${DGRY}$(rep '─' $(( W - start - wid > 0 ? W - start - wid : 0 )))${RST}"
    printf '\r\033[K%s\n' "$rule"

    # ---- rows ----
    for (( j = 0; j < maxn; j++ )); do
      if (( j >= n )); then printf '\r\033[K\n'; continue; fi
      entry=${_mi[sel_idx[j]]}; IFS='|' read -r _ id label bullets <<< "$entry"
      num=" $(( j + 1 ))"; [[ $id == exit ]] && num=" q"
      (( j >= 9 )) && num="  "
      badge=${MI_BADGE[$id]:-}
      rlw=$lw; room=$(( W + 2 - 9 ))                       # columns left for label + badge on this row
      if [[ -n ${MI_NEXT[$id]:-} ]]; then
        if (( lw + $(vlen "$badge") + 8 <= room )); then badge+="  ${CYN}${BOLD}◂ next${RST}"
        else badge+=" ${CYN}${BOLD}◂${RST}"; fi
      fi
      bl=$(vlen "$badge")
      (( rlw + bl > room )) && rlw=$(( room - bl )); (( rlw < 8 )) && rlw=8
      label=$(printf '%-*s' "$rlw" "${label:0:rlw}")
      if (( j == TM_SEL[t] )); then
        pad=$(( W - rlw - 7 - bl )); (( pad < 0 )) && pad=0
        row="  ${CYN}${BOLD}▌${RST}${SELBG} ${CYN}${num}${RST}${SELBG}  ${WHT}${BOLD}${label}${RST}${SELBG} ${badge}${RST}${SELBG}$(printf '%*s' "$pad" '')${RST}"
      else
        row="   ${GRY} ${num}${RST}  ${LGRY}${label}${RST} ${badge}${RST}"
      fi
      printf '\r\033[K%s\n' "$row"
    done

    # ---- info card ----
    printf '\r\033[K  %s%s%s\n' "$DGRY" "$(rep '─' "$W")" "$RST"
    entry=${_mi[sel_idx[TM_SEL[t]]]}; IFS='|' read -r _ id label bullets <<< "$entry"
    IFS=';' read -ra bul <<< "$bullets"
    if (( cardn == 4 )); then
      printf '\r\033[K  %s▸%s %s%s%s\n' "$CYN" "$RST" "$BOLD" "$label" "$RST"
      for (( j = 0; j < 3; j++ )); do
        if [[ -n ${bul[j]:-} ]]; then printf '\r\033[K    %s•%s %s%s%s\n' "$DGRY" "$RST" "$LGRY" "${bul[j]:0:W-6}" "$RST"
        else printf '\r\033[K\n'; fi
      done
    else
      printf '\r\033[K  %s↳%s %s%s%s\n' "$BLU" "$RST" "$LGRY" "${bul[0]:0:W-5}" "$RST"
    fi
    hint="←/→ tabs · ↑/↓ move · Enter select · 1-9 pick · ? help · q exit"
    (( ${#hint} > W )) && hint="←/→ tab · ↑/↓ · Enter · ? · q"
    printf '\r\033[K  %s%s%s\n' "$GRY" "$hint" "$RST"

    # ---- keys (polls every 0.4 s so a window resize is noticed) ----
    ui_sync_off
    while :; do
      ui_readkey 0.4; rc=$?
      if (( rc == 0 )); then break; fi
      if (( rc == 1 )); then
        if ui_size_changed; then resized=1; break; fi
        continue
      fi
      chosen=exit; break                                   # EOF
    done
    (( resized )) && { chosen=__resize; break; }
    [[ -n $chosen ]] && break
    case "$UI_KEY" in
      RIGHT|TAB|l|L)   TM_TAB=$(( (t + 1) % nt )) ;;
      LEFT|BTAB|h|H)   TM_TAB=$(( (t - 1 + nt) % nt )) ;;
      UP|k|K)          TM_SEL[t]=$(( (TM_SEL[t] - 1 + n) % n )) ;;
      DOWN|j|J)        TM_SEL[t]=$(( (TM_SEL[t] + 1) % n )) ;;
      ENTER)           IFS='|' read -r _ chosen _ <<< "${_mi[sel_idx[TM_SEL[t]]]}"; break ;;
      [1-9])           if (( UI_KEY <= n )); then TM_SEL[t]=$(( UI_KEY - 1 )); IFS='|' read -r _ chosen _ <<< "${_mi[sel_idx[TM_SEL[t]]]}"; break; fi ;;
      '?')             chosen=help; break ;;
      q|Q|ESC)         chosen=exit; break ;;
      MOUSE)
        if (( UI_MPRESS && TM_TOP > 0 )); then
          case $UI_MB in
            64) TM_SEL[t]=$(( (TM_SEL[t] - 1 + n) % n )) ;;
            65) TM_SEL[t]=$(( (TM_SEL[t] + 1) % n )) ;;
            0)  if (( UI_MY == TM_TOP )); then
                  for (( j = 0; j < nt; j++ )); do
                    (( TM_X0[j] > 0 && UI_MX >= TM_X0[j] && UI_MX <= TM_X1[j] )) && { TM_TAB=$j; break; }
                  done
                elif (( UI_MY >= TM_TOP + 2 && UI_MY < TM_TOP + 2 + n )); then
                  j=$(( UI_MY - TM_TOP - 2 ))
                  if (( j == TM_SEL[t] )); then IFS='|' read -r _ chosen _ <<< "${_mi[sel_idx[j]]}"; break
                  else TM_SEL[t]=$j; fi
                fi ;;
          esac
        fi ;;
    esac
  done

  ui_mouse_off
  printf '\033[%dA\033[J' "$fh"
  tput cnorm 2>/dev/null
  MENU_ID=$chosen
}
declare -ga TM_TABEXTRA=()

# ============================================================
#  TOOLS: system check, log viewer, display settings, help
# ============================================================
chk_row() {   # level(0 ok,1 warn,2 bad) label detail
  local mark
  case $1 in 0) mark="${GRN}✔${RST}" ;; 1) mark="${YEL}!${RST}" ;; *) mark="${RED}✘${RST}" ;; esac
  printf '    %s %-22s %s%s%s\n' "$mark" "$2" "$GRY" "${3:-}" "$RST"
  CHK_N[$1]=$(( CHK_N[$1] + 1 ))
}

task_check() {
  section "System check"
  local -a CHK_N=(0 0 0)
  local os arch free_mb mem_mb swap_mb v

  if (( EUID == 0 )); then chk_row 0 "Root privileges" "running as root"; else chk_row 2 "Root privileges" "run with sudo"; fi
  os=$( . /etc/os-release 2>/dev/null && echo "${PRETTY_NAME:-unknown}${ID:+ ($ID)}" )
  case $( . /etc/os-release 2>/dev/null && echo "${ID:-}" ) in
    ubuntu|debian) chk_row 0 "Operating system" "$os" ;;
    *)             chk_row 1 "Operating system" "$os (this tool targets Ubuntu / Debian)" ;;
  esac
  arch=$(uname -m)
  case $arch in x86_64|aarch64|arm64) chk_row 0 "CPU architecture" "$arch" ;; *) chk_row 1 "CPU architecture" "$arch (Docker images may be missing)" ;; esac

  free_mb=$(df -Pm / 2>/dev/null | awk 'NR==2 {print $4}')
  if   [[ -z $free_mb ]];        then chk_row 1 "Free disk space" "unknown"
  elif (( free_mb >= 5000 ));    then chk_row 0 "Free disk space" "$(( free_mb / 1024 )) GB free on /"
  elif (( free_mb >= 2000 ));    then chk_row 1 "Free disk space" "only $(( free_mb / 1024 )) GB free on /"
  else                                chk_row 2 "Free disk space" "only ${free_mb} MB free on /"; fi

  mem_mb=$(awk '/^MemTotal/ {printf "%d", $2/1024}' /proc/meminfo 2>/dev/null)
  swap_mb=$(awk '/^SwapTotal/ {printf "%d", $2/1024}' /proc/meminfo 2>/dev/null)
  if   [[ -z $mem_mb ]];         then chk_row 1 "Memory" "unknown"
  elif (( mem_mb >= 1800 ));     then chk_row 0 "Memory" "${mem_mb} MB RAM, ${swap_mb:-0} MB swap"
  elif (( mem_mb >= 900 ));      then chk_row 1 "Memory" "${mem_mb} MB RAM (the panel stack prefers 2 GB)"
  else                                chk_row 2 "Memory" "${mem_mb} MB RAM is too little for the panel"; fi

  if getent hosts download.docker.com >/dev/null 2>&1; then chk_row 0 "DNS" "download.docker.com resolves"; else chk_row 2 "DNS" "cannot resolve download.docker.com"; fi
  if command -v curl >/dev/null 2>&1; then
    if curl -fsS -m 6 -o /dev/null https://github.com 2>/dev/null; then chk_row 0 "Internet (HTTPS)" "github.com reachable"; else chk_row 2 "Internet (HTTPS)" "cannot reach github.com"; fi
  else chk_row 1 "Internet (HTTPS)" "curl is not installed yet"; fi

  v=$(timedatectl show -p NTPSynchronized --value 2>/dev/null)
  case $v in
    yes) chk_row 0 "Clock" "synchronised (needed for certificates)" ;;
    no)  chk_row 1 "Clock" "not synchronised, certificates may fail" ;;
    *)   chk_row 1 "Clock" "state unknown" ;;
  esac
  if [[ -f /var/run/reboot-required ]]; then chk_row 1 "Pending reboot" "a reboot is required"; else chk_row 0 "Pending reboot" "none"; fi

  local p busy=""
  for p in 80 443 8443; do port_in_use "$p" && busy+="$p "; done
  if [[ -z $busy ]]; then chk_row 0 "Ports 80 / 443 / 8443" "all free"; else chk_row 1 "Ports 80 / 443 / 8443" "in use: ${busy% } (fine if it is your own Nginx)"; fi
  if command -v docker >/dev/null 2>&1; then
    if docker info >/dev/null 2>&1; then chk_row 0 "Docker" "running"; else chk_row 1 "Docker" "installed but not running"; fi
  else chk_row 1 "Docker" "not installed (use the Install Docker task)"; fi

  echo
  if (( CHK_N[2] )); then err "${CHK_N[2]} problem(s), ${CHK_N[1]} warning(s), ${CHK_N[0]} passed. Fix the ✘ items first."
  elif (( CHK_N[1] )); then warn "${CHK_N[1]} warning(s), ${CHK_N[0]} passed. You can continue."
  else ok "All ${CHK_N[0]} checks passed. This server is ready."; fi
  return 0
}

task_log() {
  section "Log"
  if [[ ! -s $LOG ]]; then info "The log is empty: $LOG"; return 0; fi
  ui_view_file "Log · $LOG" "$LOG" bottom
  return 99
}

task_help() {
  section "Keys & tips"
  local -a k=(
    "←  →   Tab   Shift+Tab|Switch tabs on the main screen"
    "↑  ↓   k  j|Move in lists"
    "Enter|Select / confirm"
    "1 … 9|Jump straight to an item (numbers are per tab)"
    "Mouse|Click a tab or an item, wheel scrolls (Display settings can turn it off)"
    "y   n   ←  →|Answer Yes / No prompts"
    "Space   a|Toggle a checkbox / toggle all"
    "q   Esc|Back, or leave the tool on the main screen"
    "?|This help (main screen)"
    "Ctrl+C|Abort the running tool")
  local line
  for line in "${k[@]}"; do printf '    %s%-24s%s %s\n' "$CYN" "${line%%|*}" "$RST" "${line#*|}"; done
  echo
  info "The layout follows your window size. Resize it any time and the screen redraws."
  info "Colours: ${BOLD}NO_COLOR=1${RST} turns them off · theme and fonts: Display settings."
  info "Log file: ${LOG}"
}

task_glyphs() {
  section "Glyph test & font tips"
  printf '    %sBox%s      ╭──────╮ │ ├┤ ╰──────╯  ━━━  ▌\n' "$GRY" "$RST"
  printf '    %sStatus%s   %s✔%s ok   %s!%s warning   %s✘%s error   %s●%s on   %s○%s off   › ↳ ▸ ◆ ◉ ◂ • ⏎\n' "$GRY" "$RST" "$GRN" "$RST" "$YEL" "$RST" "$RED" "$RST" "$GRN" "$RST" "$GRY" "$RST"
  printf '    %sSpinner%s  ⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏\n' "$GRY" "$RST"
  make_bar 640 30; printf '    %sBar%s      %s  64%%\n' "$GRY" "$RST" "$BAR_OUT"
  printf '    %sArrows%s   ↑ ↓ ← →\n\n' "$GRY" "$RST"
  info "If anything above shows as a box □ or ?, your terminal font lacks those symbols."
  info "A server cannot change the font of the terminal you are using: set it in your terminal app."
  printf '\n    %sRecommended (free, clear, full box-drawing support):%s\n' "$BOLD" "$RST"
  printf '      JetBrains Mono  ·  Cascadia Code / Cascadia Mono  ·  Fira Code  ·  Source Code Pro  ·  DejaVu Sans Mono\n\n'
  printf '    %sWhere to change it:%s\n' "$BOLD" "$RST"
  printf '      Windows Terminal  Settings → Profiles → Defaults → Appearance → Font face\n'
  printf '      PuTTY             Window → Appearance → Font, and Translation → UTF-8\n'
  printf '      iTerm2            Settings → Profiles → Text → Font\n'
  printf '      macOS Terminal    Settings → Profiles → Text → Change\n'
  printf '      GNOME Terminal    Preferences → Profile → Custom font\n'
  printf '      VS Code           terminal.integrated.fontFamily\n'
  printf '      Termius / others  Settings → Terminal → Font\n'
}

task_display() {
  while true; do
    banner compact
    menu_title "More › Display settings"
    local -a items=("Theme: Ocean" "Theme: Emerald" "Theme: Sunset" "Theme: Mono (greyscale)" "Glyph test & font tips" "Back")
    local -a descs=("Cyan to violet (default)" "Green to blue" "Amber to pink" "No colour accents, easiest on the eyes" "Check that your font draws every symbol, and where to change the font" "Return to the main screen")
    SM_BADGE=()
    case $UI_THEME in ocean) SM_BADGE[0]="${GRN}● active" ;; emerald) SM_BADGE[1]="${GRN}● active" ;; sunset) SM_BADGE[2]="${GRN}● active" ;; mono) SM_BADGE[3]="${GRN}● active" ;; esac
    SM_REDRAW=1
    select_menu items descs 0 "↑/↓ move  ·  Enter select  ·  q back"
    SM_REDRAW=0; SM_BADGE=()
    case $MENU_SEL in
      -1) continue ;;
      0) ui_theme_apply ocean;   ui_theme_save ;;
      1) ui_theme_apply emerald; ui_theme_save ;;
      2) ui_theme_apply sunset;  ui_theme_save ;;
      3) ui_theme_apply mono;    ui_theme_save ;;
      4) task_glyphs; pause ;;
      *) return 0 ;;
    esac
  done
}

# ============================================================
#  MAIN MENU
# ============================================================
UI_DOCKER=0; UI_DOCKER_INST=0; UI_DOCKER_VER=""; UI_CONT=""; UI_UFW=0; UI_F2B=0; UI_SSHP=""

# Collects what the banner chips and the menu badges show (a few quick checks, each with a timeout)
UI_COLLECT_AT=-999
ui_collect() {
  if (( SECONDS - UI_COLLECT_AT < 5 )); then return 0; fi
  UI_COLLECT_AT=$SECONDS
  UI_DOCKER=0; UI_DOCKER_INST=0; UI_DOCKER_VER=""; UI_CONT=""; UI_UFW=0; UI_F2B=0
  if command -v docker >/dev/null 2>&1; then
    UI_DOCKER_INST=1
    if UI_CONT=$(timeout 3 docker ps --format '{{.Names}}' 2>/dev/null); then UI_DOCKER=1; else UI_CONT=""; fi
    UI_CONT=$(cut -d'|' -f1 <<< "$UI_CONT")
    UI_DOCKER_VER=$(timeout 3 docker --version 2>/dev/null | sed -n 's/^Docker version \([0-9][0-9.]*\).*/\1/p')
  fi
  ufw_is_active && UI_UFW=1
  systemctl is-active --quiet fail2ban 2>/dev/null && UI_F2B=1
  UI_SSHP=$(detect_ssh_ports | xargs | tr ' ' ',')
  return 0
}
ui_has_cont() { grep -qx -- "$1" <<< "$UI_CONT"; }

ui_chip() { # state(on|warn|off) text
  case $1 in
    on)   printf '%s●%s %s' "$GRN" "$RST" "$2" ;;
    warn) printf '%s●%s %s' "$YEL" "$RST" "$2" ;;
    *)    printf '%s○ %s%s' "$GRY" "$2" "$RST" ;;
  esac
}

ui_meter() { # label used total text
  local pct c bar="" i w=24 filled
  pct=$(( $3 > 0 ? $2 * 100 / $3 : 0 )); (( pct > 100 )) && pct=100
  if (( pct >= 90 )); then c=$RED; elif (( pct >= 70 )); then c=$YEL; else c=$GRN; fi
  filled=$(( pct * w / 100 ))
  # thin line glyphs (not full blocks): stacked meters stay visibly separate rows instead of merging into one slab
  for (( i = 0; i < w; i++ )); do if (( i < filled )); then bar+="━"; else bar+="─"; fi; done
  printf '%s%-7s%s%s%s%s%s%s %3d%%  %s%s%s' "$GRY" "$1" "$RST" "$c" "${bar:0:filled}" "$DGRY" "${bar:filled}" "$RST" "$pct" "$GRY" "$4" "$RST"
}

banner() {
  local mode=${1:-}
  clear
  ui_collect
  local rows cols full=0 os kern up load ip
  rows=$(term_rows); cols=$(term_cols)
  if (( rows < 22 )); then          # very small window: one header line, the menu needs the room
    printf '\n  %s%s%s  %sv%s%s\n\n' "$BOLD" "$(grad_text '◆ SERVER SETUP TOOLKIT')" "$RST" "$GRY" "$VERSION" "$RST"
    BANNER_H=3; return 0
  fi
  [[ $mode != compact ]] && (( rows >= 34 && cols >= 70 )) && full=1

  printf '\n'
  bx_top
  bx_lr "${BOLD}$(grad_text '◆ SERVER SETUP TOOLKIT')${RST}" "${GRY}v${VERSION}${RST}"
  if (( ! full )); then bx_sep; fi
  if (( full )); then
    os=$( . /etc/os-release 2>/dev/null && echo "${PRETTY_NAME:-Linux}" ); os=${os:-Linux}; os=${os:0:26}
    kern=$(uname -r 2>/dev/null)
    up=$(uptime -p 2>/dev/null | sed -e 's/^up //' -e 's/ weeks\?/w/' -e 's/ days\?/d/' -e 's/ hours\?/h/' -e 's/ minutes\?/m/' -e 's/,//g')
    load=$(cut -d' ' -f1-3 /proc/loadavg 2>/dev/null)
    ip=$(hostname -I 2>/dev/null | awk '{print $1}')
    bx_line "${GRY}Provision  ·  Secure  ·  Deploy  ·  Remnawave${RST}"
    bx_sep
    bx_kv "OS"   "$os"            "Kernel" "$kern"
    bx_kv "Host" "$(hostname)"    "IP"     "${ip:--}"
    bx_kv "Load" "${load:--}"     "Uptime" "${up:--}"
    dash_banner_meters
    bx_sep
  fi

  # status chips: as many as fit on one line
  local -a chips=()
  if   (( UI_DOCKER ));      then chips+=("$(ui_chip on Docker)")
  elif (( UI_DOCKER_INST )); then chips+=("$(ui_chip warn 'Docker (stopped)')")
  else                            chips+=("$(ui_chip off Docker)"); fi
  if (( UI_UFW )); then chips+=("$(ui_chip on UFW)"); else chips+=("$(ui_chip off UFW)"); fi
  chips+=("$(ui_chip on "SSH :${UI_SSHP:-?}")")
  if (( UI_F2B )); then chips+=("$(ui_chip on Fail2ban)"); else chips+=("$(ui_chip off Fail2ban)"); fi
  if ui_has_cont remnawave;                      then chips+=("$(ui_chip on Panel)"); else chips+=("$(ui_chip off Panel)"); fi
  if ui_has_cont remnawave-nginx;                then chips+=("$(ui_chip on Nginx)"); else chips+=("$(ui_chip off Nginx)"); fi
  if ui_has_cont remnawave-subscription-page;    then chips+=("$(ui_chip on Sub)");   else chips+=("$(ui_chip off Sub)"); fi
  if ui_has_cont remnanode;                      then chips+=("$(ui_chip on Node)");  else chips+=("$(ui_chip off Node)"); fi
  if [[ -f /var/run/reboot-required ]]; then chips+=("$(ui_chip warn 'Reboot needed')"); fi
  local line="" c nlines=0
  for c in "${chips[@]}"; do
    if [[ -z $line ]]; then line=$c
    elif (( $(vlen "$line") + 2 + $(vlen "$c") <= $(ui_width) - 4 )); then line+="  $c"
    else bx_line "$line"; nlines=$(( nlines + 1 )); line=$c; fi
  done
  bx_line "$line"; nlines=$(( nlines + 1 ))
  bx_bot
  local lg=$LOG max=$(( $(ui_width) - 6 ))
  (( ${#lg} > max )) && lg="…${lg: -$(( max - 1 ))}"
  printf '  %slog  %s%s\n\n' "$DGRY" "$lg" "$RST"
  if (( full )); then BANNER_H=$(( 15 + nlines )); else BANNER_H=$(( 7 + nlines )); fi
}

# Status shown in the main screen (uses what banner() just collected)
ui_status() {
  MI_BADGE=(); MI_OK=(); MI_NEXT=(); TM_TABEXTRA=()
  local g="${GRN}●" y="${YEL}●" d="${GRY}○"
  if   (( UI_DOCKER ));      then MI_BADGE[docker]="${g} ${UI_DOCKER_VER:+v$UI_DOCKER_VER }running";  MI_OK[docker]=1
  elif (( UI_DOCKER_INST )); then MI_BADGE[docker]="${y} installed, not running"
  else                            MI_BADGE[docker]="${d} not installed"; fi
  ui_status_cont panel remnawave                   "${RW_DIR:-/opt/remnawave}"
  ui_status_cont nginx remnawave-nginx             "${NG_DIR:-/opt/remnawave/nginx}"
  ui_status_cont sub   remnawave-subscription-page "${SP_DIR:-/opt/remnawave/subscription}"
  ui_status_cont node  remnanode                   "${RN_DIR:-/opt/remnanode}"
  if [[ -f "${RW_DIR:-/opt/remnawave}/.env" ]]; then
    local pdom; pdom=$(rw_env_domain)
    if ssl_ident_ok "$pdom"; then MI_BADGE[domains]="${g} ${pdom:0:24}"; else MI_BADGE[domains]="${YEL}○ no panel domain"; fi
  fi
  if (( UI_UFW )); then MI_BADGE[fw]="${g} active";   MI_OK[fw]=1; else MI_BADGE[fw]="${YEL}○ inactive"; fi
  if (( UI_F2B )); then MI_BADGE[ssh]="${g} fail2ban on"; MI_OK[ssh]=1; else MI_BADGE[ssh]="${d} fail2ban off"; fi
  [[ -f /var/run/reboot-required ]] && MI_BADGE[update]="${YEL}● reboot needed"

  # Remnawave tab: progress dots, and the first step that is not done yet is marked "next"
  local id dots="" done_n=0 next=""
  for id in panel nginx sub node; do
    if [[ -n ${MI_OK[$id]:-} ]]; then dots+="${GRN}●${RST}"; done_n=$(( done_n + 1 )); else dots+="${DGRY}○${RST}"; [[ -z $next ]] && next=$id; fi
  done
  TM_TABEXTRA[1]="$dots"
  # a node is normally installed on another server, so it never becomes "next" on a panel server
  if [[ -n $next && $next != node ]]; then MI_NEXT[$next]=1; fi
}
ui_status_cont() { # id container dir
  if ui_has_cont "$2"; then MI_BADGE[$1]="${GRN}● running"; MI_OK[$1]=1
  elif [[ -f "$3/docker-compose.yml" ]]; then MI_BADGE[$1]="${YEL}● installed, stopped"
  else MI_BADGE[$1]="${GRY}○ not installed"; fi
}

# ---------- the built-in menu entries (everything on screen comes from this registry) ----------
register_builtin_tasks() {
  (( REG_DONE )) && return 0
  REG_DONE=1
  # >>> NEW FEATURES: add a register_task line here (or call register_task from your own module function)
  register_task "System"    update  "Update & upgrade system" "Refreshes the package lists;Installs every available upgrade;Tells you if a reboot is needed" task_update
  register_task "System"    docker  "Install Docker"          "Adds Docker's official repository;Installs engine, CLI, containerd, buildx and compose;Optionally lets your user run docker" task_docker
  register_task "Remnawave" panel   "Remnawave Panel"         "Creates /opt/remnawave with compose and .env;Generates all secrets and the database password;Sets your domains and starts the stack" task_remnawave
  register_task "Remnawave" nginx   "Nginx Proxy + SSL"       "Issues the panel certificate with acme.sh;Runs Nginx on 443 with the protected-panel config;Renews the certificate automatically" task_nginx
  register_task "Remnawave" sub     "Subscription Page"       "Runs the bundled subscription page;Adds its own domain and certificate to Nginx;Needs an API token from the panel" task_subscription
  register_task "Remnawave" node    "Remnawave Node"          "For the separate node server;Compose comes from the panel, tls/ is mounted;Node port opened only for the panel IP" task_node
  register_task "Remnawave" domains "Domains & SSL (add later)" "Set or change the panel domain without reinstalling;Add SSL to a node installed without a domain;Overview of all domains and certificate expiry" dm_menu "" 0
  register_task "Security"  fw      "Firewall (UFW)"          "Deny by default, SSH rate-limited;Closes the Docker published-port bypass;Rollback timer protects you from lock-outs" fw_menu "" 0
  register_task "Security"  ssh     "SSH & Fail2ban"          "Key-only login, root keys-only, brute-force limits;Optional new SSH port with a safe switch-over;Fail2ban bans through UFW, your IP is never banned" ssh_menu "" 0
  local m
  for m in $(compgen -A function | grep '^register_module_' | sort); do "$m"; done   # modules add their own entries/tabs
  # the "More" tab is always last
  register_task "More"      full    "Run full setup"          "Update and upgrade the system;Install Docker;One combined progress display" task_full
  register_task "More"      check   "System check"            "OS, root, disk, memory, DNS, internet, clock;Pending reboot, free ports, Docker state;Tells you what to fix before you start" task_check
  register_task "More"      toolkit "Toolkit: install & update" "Install the command server-setup;Check for / install new versions only when you ask;Rollback copy before every update" toolkit_menu su_badge 0
  register_task "More"      log     "View log"                "Shows the last lines of the tool's log file" task_log
  register_task "More"      display "Display settings"        "Theme colours;Glyph test and font recommendations" task_display "" 0
  register_task "More"      help    "Keys & tips"             "Every keyboard shortcut in one place" task_help
  register_task "More"      exit    "Exit"                    "Close this tool" true "" 0
}

main_menu() {
  register_builtin_tasks
  local -a tabs=() mi=()
  ui_gfx_init
  ui_alt_on
  if (( ${SS_DRY:-0} )); then ui_toast warn "DRY RUN: install tasks only list their steps, nothing is changed"; fi
  while true; do
    reg_build tabs mi
    banner
    ui_status
    reg_badges
    ui_toast_show
    tab_menu tabs mi
    case $MENU_ID in
      __resize) continue ;;
      exit)     ui_teardown; printf '\n  %s%s✔ Bye!%s  %sLog: %s%s\n\n' "$GRN" "$BOLD" "$RST" "$GRY" "$LOG" "$RST"; exit 0 ;;
      help)     ui_alt_off; task_help; pause; ui_alt_on ;;
      *)        reg_run "$MENU_ID" ;;
    esac
    UI_COLLECT_AT=-999       # refresh the status chips after a task
  done
}

# Run only when executed, not when sourced (lets the functions be tested).
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  register_builtin_tasks
  _args=(); for _a in "$@"; do if [[ $_a == --dry-run ]]; then SS_DRY=1; else _args+=("$_a"); fi; done
  set -- "${_args[@]}"
  if (( ${SS_DRY:-0} )); then dry_on; fi
  if (( $# > 0 )); then cli_main "$@"; exit $?; fi
  require_tty
  ui_ascii_reexec "$@"
  main_menu
fi
