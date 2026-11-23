#!/usr/bin/env bash
# One-line installer for server-setup.
#
#   curl -fsSL https://YOUR-HOST/install.sh | sudo SS_BASE=https://YOUR-HOST bash
#   (or)  sudo bash install.sh https://YOUR-HOST
#
# PRIVATE repository (GitHub): create a read-only token (fine-grained, only this repo,
# Contents = Read-only) and pass it as SS_TOKEN. It is sent to curl through stdin (never
# on a command line) and saved root-only for later "--self-update":
#   curl -fsSL -H "Authorization: token TOKEN" https://raw.githubusercontent.com/USER/REPO/main/install.sh \
#     | sudo SS_TOKEN=TOKEN SS_BASE=https://raw.githubusercontent.com/USER/REPO/main bash
#
# What it does: downloads server-setup.sh and server-setup.sh.sha256 from BASE,
# checks the checksum, checks the syntax, then runs "server-setup.sh --install"
# and saves BASE as the update source for "server-setup --self-update".
# It changes nothing else and starts nothing in the background.
#
# The checksum protects against damaged or partial downloads. It cannot protect
# against a compromised host (both files come from there). Host these files
# somewhere you control, or read the script before running it.
set -euo pipefail

BASE="${1:-${SS_BASE:-}}"
BASE="${BASE%/}"
[[ -n $BASE ]] || { echo "Usage: sudo bash install.sh https://HOST[/path]   (or set SS_BASE)" >&2; exit 2; }
case $BASE in https://*|file://*) ;; *) echo "BASE must start with https://" >&2; exit 2 ;; esac
[[ $EUID -eq 0 ]] || { echo "Run as root (sudo)." >&2; exit 1; }
for c in curl sha256sum bash; do command -v "$c" >/dev/null 2>&1 || { echo "Missing tool: $c" >&2; exit 1; }; done

T=$(mktemp -d /tmp/server-setup-install.XXXXXX)
trap 'rm -rf "$T"' EXIT
TOKEN="${SS_TOKEN:-}"; TOKEN="${TOKEN//[[:space:]\"\\]/}"
fetch() {
  if [[ -n $TOKEN ]]; then
    printf 'header = "Authorization: token %s"\n' "$TOKEN" | curl -K - -fsSL --proto '=https,file' --proto-redir '=https' --max-time 120 -o "$2" "$1"
  else
    curl -fsSL --proto '=https,file' --proto-redir '=https' --max-time 120 -o "$2" "$1"
  fi || { echo "Download failed: $1  (private repository? set SS_TOKEN)" >&2; exit 1; }
}

echo "› Downloading $BASE/server-setup.sh"
fetch "$BASE/server-setup.sh"        "$T/server-setup.sh"
fetch "$BASE/server-setup.sh.sha256" "$T/server-setup.sh.sha256"

want=$(awk '{print tolower($1); exit}' "$T/server-setup.sh.sha256")
[[ $want =~ ^[0-9a-f]{64}$ ]] || { echo "The .sha256 file is not valid." >&2; exit 1; }
have=$(sha256sum "$T/server-setup.sh" | awk '{print $1}')
[[ $want == "$have" ]] || { echo "CHECKSUM MISMATCH - nothing was installed." >&2; echo "  expected $want" >&2; echo "  got      $have" >&2; exit 1; }
bash -n "$T/server-setup.sh" || { echo "Syntax check failed - nothing was installed." >&2; exit 1; }
echo "✔ Checksum and syntax OK (sha256 ${have:0:16}…)"

bash "$T/server-setup.sh" --install
bash "$T/server-setup.sh" --set-update-url "$BASE/server-setup.sh" >/dev/null || echo "(could not save the update URL; set it later in More > Toolkit)"
if [[ -n $TOKEN ]]; then printf '%s\n' "$TOKEN" | bash "$T/server-setup.sh" --set-update-token >/dev/null || echo "(could not save the token; run: sudo server-setup --set-update-token)"; fi
echo "✔ Done. Run:  sudo server-setup"
