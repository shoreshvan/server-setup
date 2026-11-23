#!/usr/bin/env bash
# Usage: ./release.sh 2.1.1   -> sets VERSION, runs the checks, rewrites server-setup.sh.sha256
# Then: git add -A && git commit -m "v2.1.1" && git push   (servers update with: server-setup --self-update)
set -euo pipefail
cd "$(dirname "$0")"
v=${1:?usage: ./release.sh X.Y.Z}
[[ $v =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "version must look like 2.1.1" >&2; exit 2; }
bash -n server-setup.sh
if grep -q $'\r' server-setup.sh; then echo "CRLF line endings found" >&2; exit 1; fi
if command -v shellcheck >/dev/null 2>&1; then shellcheck -S warning server-setup.sh || { echo "shellcheck found problems" >&2; exit 1; }
else echo "note: shellcheck is not installed, skipped"; fi
sed -i "s/^VERSION=.*/VERSION=\"$v\"/" server-setup.sh
grep -q "^VERSION=\"$v\"\$" server-setup.sh
bash -n server-setup.sh
sha256sum server-setup.sh > server-setup.sh.sha256
echo "released $v"; cat server-setup.sh.sha256
