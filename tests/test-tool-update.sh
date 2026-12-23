#!/usr/bin/env bash
set -uo pipefail
SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/home/dot_local/bin/executable_tool-update"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/.local/bin"

pass=0; fail=0
stub() { printf '#!/bin/sh\n%s\n' "$2" > "$TMP/.local/bin/$1"; chmod +x "$TMP/.local/bin/$1"; }
run() { rm -f "$TMP/calls" "$TMP/note"; OUT=$(HOME="$TMP" TOOL_UPDATE_TRIES=1 sh "$SCRIPT" 2>&1); RC=$?; }
check() { if [ "$2" = "$3" ]; then pass=$((pass+1)); printf '  ok   %s\n' "$1"; else fail=$((fail+1)); printf '  FAIL %s\n        want: %s\n        got:  %s\n%s\n' "$1" "$3" "$2" "$OUT"; fi; }
has() { grep -qF -- "$1" <<<"$OUT" && echo yes || echo no; }
note() { cat "$TMP/note" 2>/dev/null || echo none; }
mise() { stub mise "echo \"\$*\" >> \"$TMP/calls\"
case \"\$1\" in self-update) exit $1 ;; upgrade) exit $2 ;; outdated) $3 ;; esac"; }

stub curl 'exit 0'
stub osascript "echo \"\$2\" > \"$TMP/note\""
NODE='{"node":{"name":"node","current":"24.1","latest":"24.2"}}'
FLY='{"flyctl":{"name":"flyctl","current":"1","latest":"2"},"node":{"name":"node","current":"24.1","latest":"24.2"}}'

mise 0 0 "echo '{}'"; run
check "all current: exits 0" "$RC" 0
check "all current: no notification" "$(note)" none
check "mise updates itself first" "$(head -1 "$TMP/calls")" "self-update -y"
check "every language is left out of the upgrade" "$(sed -n 2p "$TMP/calls")" "upgrade -y -x ruby -x node -x bun -x python -x go -x rust -x erlang -x elixir -x zig"

mise 0 0 "echo '$NODE'"; run
check "a newer language is not a failure" "$RC $(note)" "0 none"
check "but it is reported" "$(has 'available, not installed (language): node 24.1 -> 24.2')" yes

mise 0 0 "echo '$FLY'"; run
check "a tool still outdated is a failure, whatever the exit code said" "$RC" 1
check "the notification names the tool and not the language" "$(note)" 'display notification "could not update: flyctl — see /tmp/tool-update.log" with title "tool-update"'

mise 0 1 "echo '{}'"; run
check "a noisy exit code with nothing left outdated is fine" "$RC $(note)" "0 none"

mise 1 0 "echo '{}'"; run
check "mise failing to update itself is a failure" "$RC $(grep -c 'could not update: mise ' "$TMP/note")" "1 1"

mise 0 0 "echo '{}'"; stub rex-server-update 'exit 1'; run
check "a failed Rex server update is a failure" "$RC $(grep -c 'could not update: rex ' "$TMP/note")" "1 1"
stub rex-server-update 'exit 0'; run
check "a Rex server update that works is not" "$RC $(note)" "0 none"

mise 0 0 "exit 1"; run
check "mise that cannot list its tools is a failure, not all current" "$RC $(grep -c 'cannot list' "$TMP/note")" "1 1"

mise 0 0 "echo '{}'"; stub curl 'exit 6'; stub sleep 'exit 0'; run
check "offline: skipped with no notification, and mise is not run" "$RC $(note) $(cat "$TMP/calls" 2>/dev/null)" "0 none "

printf '\npassed %d, failed %d\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
