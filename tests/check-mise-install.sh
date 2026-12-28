#!/usr/bin/env bash
# Checks a machine that mise-dot/install.sh set up: check-mise-install.sh "<tools>"
set -uo pipefail
export PATH="$HOME/.local/bin:$PATH"
cd "$HOME" || exit 1
fail=0
check() { if [ "$2" = "$3" ]; then printf '  ok   %s\n' "$1"; else fail=1; printf '  FAIL %s\n        want: %s\n        got:  %s\n' "$1" "$3" "$2"; fi; }

status=$(mise dot status --missing 2>&1) && status=""
check "nothing left to apply" "$status" ""
out=$(zsh -i -c 'echo SHELL_OK' 2>&1)
check "the shell starts" "$(grep -c SHELL_OK <<<"$out")" 1
check "without errors" "$(grep -iE 'command not found|no such file|parse error' <<<"$out")" ""
for tool in $1; do
  check "$tool runs" "$(zsh -i -c "$tool --version" >/dev/null 2>&1 && echo yes || echo no)" yes
done
for repo in .local/share/zinit/zinit.git .tmux/plugins/tpm; do
  check "$repo is cloned" "$(git -C "$repo" rev-parse --is-inside-work-tree 2>&1)" true
done
exit "$fail"
