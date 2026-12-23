#!/usr/bin/env bash
set -uo pipefail
SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/home/dot_local/bin/executable_dotfiles-sync"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/.local/bin"

pass=0; fail=0
stub() { printf '#!/bin/sh\n%s\n' "$2" > "$TMP/.local/bin/$1"; chmod +x "$TMP/.local/bin/$1"; }
run() { rm -f "$TMP/state/dotfiles-sync.status"; OUT=$(HOME="$TMP" XDG_STATE_HOME="$TMP/state" DOTFILES_SYNC_REPOS="" sh "$SCRIPT" 2>&1); RC=$?; }
check() { if [ "$2" = "$3" ]; then pass=$((pass+1)); printf '  ok   %s\n' "$1"; else fail=$((fail+1)); printf '  FAIL %s\n        want: %s\n        got:  %s\n%s\n' "$1" "$3" "$2" "$OUT"; fi; }
has() { grep -qF -- "$1" <<<"$OUT" && echo yes || echo no; }
problems() { sed 1d "$TMP/state/dotfiles-sync.status"; }
chezmoi_status() {
  local stdout=$1 stderr=$2 code=$3
  stub chezmoi "[ \"\$1\" = status ] || exit 1
[ -z '$stdout' ] || echo '$stdout'
[ -z '$stderr' ] || echo '$stderr' >&2
exit $code"
}

stub osascript 'exit 0'
stub jq 'exit 0'
TEMPLATE='chezmoi: warning: config file template has changed, run chezmoi init to regenerate config file'
INIT="- chezmoi: config file template changed — run 'chezmoi init'"
DELETED="- chezmoi: .foo: locally 'D' (added/deleted) — resolve by hand"

chezmoi_status '' '' 0; run
check "no drift is OK" "$RC $(problems)" "0 "

chezmoi_status '' "$TEMPLATE" 0; run
check "a changed config template says to run chezmoi init" "$RC $(problems)" "1 $INIT"

chezmoi_status 'DA .foo' "$TEMPLATE" 0; run
check "drift is still reported next to a warning" "$RC $(problems)" "1 $INIT
$DELETED"

chezmoi_status '' 'chezmoi: warning: something else' 0; run
check "any other warning is logged, not a problem" "$RC $(problems) $(has 'chezmoi: warning: something else')" "0  yes"

chezmoi_status '' 'chezmoi: broken template' 1; run
check "a failed status reports why" "$RC $(problems)" "1 - chezmoi status failed: chezmoi: broken template"

printf '\npassed %d, failed %d\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
