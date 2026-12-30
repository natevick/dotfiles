#!/usr/bin/env bash
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

pass=0; fail=0
check() { if [ "$2" = "$3" ]; then pass=$((pass+1)); printf '  ok   %s\n' "$1"; else fail=$((fail+1)); printf '  FAIL %s\n        want: %s\n        got:  %s\n' "$1" "$3" "$2"; fi; }
has() { if grep -qE -- "$1" <<<"$2"; then echo yes; else echo no; fi; }

cm() {
  local name=$1; shift
  mkdir -p "$TMP/$name"
  HOME="$TMP/$name" chezmoi --source "$REPO" --destination "$TMP/$name" --config "$TMP/$name.toml" \
    --persistent-state "$TMP/$name.db" --cache "$TMP/$name.cache" --no-tty "$@"
}
script() { cm "$1" execute-template < "$REPO/home/$2"; }

env -u DOTFILES_LIMITED -u DOTFILES_EMAIL bash -c "$(declare -f cm); REPO='$REPO' TMP='$TMP'; cm normal init --promptDefaults"
(export DOTFILES_LIMITED=1 DOTFILES_EMAIL=dev@example.com; cm limited init --promptDefaults)
printf '[data]\n  name = "x"\n  email = "x@example.com"\n  headless = false\n  container = false\n  agent = false\n' > "$TMP/older.toml"

echo "choosing the profile"
check "the variable turns it on" "$(cm limited execute-template '{{ .limited }} {{ .headless }} {{ .container }} {{ .agent }} {{ .email }}')" "true true false false dev@example.com"
check "it is off without the variable" "$(cm normal execute-template '{{ .limited }}')" false
check "a machine set up before it existed reads it as off" "$(cm older execute-template '{{ .limited }}')" false
cm limited init --promptDefaults
check "it stays on when set up again without the variable" "$(cm limited execute-template '{{ .limited }}')" true

echo "left out of a limited account"
managed="$(cm limited managed --include=files,symlinks)"
for path in Library/LaunchAgents .config/systemd .config/cmux .aerospace.toml .ssh/config .claude/skills/use-spark \
  .local/bin/claude-memory-backup .local/bin/dotfiles-hourly-sync .local/bin/dotfiles-sync .local/bin/github-pat-install .local/bin/rex .local/bin/git .local/bin/gh; do
  check "$path" "$(has "^${path//./\\.}(/|\$)" "$managed")" no
done
for f in run_onchange_after_load-launchd.sh.tmpl run_onchange_after_enable-systemd-timers.sh.tmpl \
  run_once_after_install-aerospace.sh.tmpl run_onchange_after_install-fonts.sh.tmpl; do
  check "$f does nothing" "$(script limited "$f" | tr -d '[:space:]')" ""
done
check "no gh extension install" "$(has 'gh extension' "$(script limited run_onchange_after_install-gh-extensions.sh.tmpl)")" no

echo "kept in a limited account"
for path in .zshrc .zshenv .gitconfig .claude/AGENTS.md .claude/settings.json .config/zsh/limited.zsh .local/bin/repo-sync .local/bin/tool-update; do
  check "$path" "$(has "^${path//./\\.}\$" "$managed")" yes
done
linux=$([ "$(uname)" = Linux ] && echo yes || echo no)
check "the Rex server on Linux, not on a Mac" "$(has '^.local/bin/rex-server-update$' "$managed") $(has rex-server-update "$(script limited run_onchange_after_install-rex-server.sh.tmpl)")" "$linux $linux"
check "Claude Code is installed" "$(has 'claude.ai/install.sh' "$(script limited run_onchange_after_install-ai-clis.sh.tmpl)")" yes

echo "contents"
git_limited="$(cm limited cat "$TMP/limited/.gitconfig")"
check "commits are not signed" "$(has 'gpgsign|signingkey' "$git_limited")" no
signers="$(cm limited cat "$TMP/limited/.config/git/allowed_signers")"
check "git trusts both signing keys" "$(grep -cE '^nate@vick\.codes[^ ]* namespaces="git" ssh-(rsa|ed25519) AAAA' <<<"$signers")" 2
check "git finds gh on the PATH" "$(has 'helper = !gh auth git-credential' "$git_limited")" yes
tools="$(cm limited cat "$TMP/limited/.config/mise/conf.d/cli-tools.toml")"
check "no 1Password CLI" "$(has '^op =' "$tools")" no
check "no Homebrew packages" "$(has 'bootstrap.packages]$' "$tools")" no
check "gh and the devcontainer CLI" "$(has '^gh =' "$tools") $(has 'devcontainers/cli' "$tools")" "yes yes"
check "updates run from the shell" "$(has 'repo-sync; .*tool-update' "$(cm limited cat "$TMP/limited/.zshrc")")" yes

echo "entered with sudo from another account"
enter() { env -i HOME=/home/dev SUDO_HOME="$1" SSH_AUTH_SOCK="$2" PATH=/home/me/bin:/home/dev/bin:/home/meg/bin:/usr/bin:/bin zsh -fc "source '$REPO/home/dot_config/zsh/limited.zsh'; echo \$PATH \${SSH_AUTH_SOCK-gone}"; }
check "that account's folders and SSH agent are dropped" "$(enter /home/me /home/me/agent.sock)" "/home/dev/bin:/home/meg/bin:/usr/bin:/bin gone"
check "an agent it can use stays" "$(enter /home/me "$TMP")" "/home/dev/bin:/home/meg/bin:/usr/bin:/bin $TMP"
check "nothing is dropped without sudo" "$(enter '' "$TMP")" "/home/me/bin:/home/dev/bin:/home/meg/bin:/usr/bin:/bin $TMP"

echo "a normal account is unchanged"
check "no Rex server install" "$(has 'rex-server-update' "$(cm normal managed)")$(script normal run_onchange_after_install-rex-server.sh.tmpl | tr -d '[:space:]')" no
check "no limited.zsh" "$(has 'limited\.zsh' "$(cm normal managed)")" no
check "no updates from the shell" "$(has 'repo-sync' "$(cm normal cat "$TMP/normal/.zshrc")")" no
check "keeps the 1Password CLI" "$(has '^op =' "$(cm older cat "$TMP/older/.config/mise/conf.d/cli-tools.toml")")" yes

if [ "${1:-}" = "--installed" ]; then
  echo "installed for real"
  cd "$HOME" || exit 1
  check "nothing left to apply" "$(chezmoi status 2>&1)" ""
  mkdir -p "$TMP/cache/zsh"; date +%Y%m%d > "$TMP/cache/zsh/chezmoi-drift.stamp"
  out="$(XDG_CACHE_HOME="$TMP/cache" zsh -i -c 'echo SHELL_OK' 2>&1)"
  check "the shell starts cleanly" "$(has SHELL_OK "$out") $(has 'command not found|no such file|parse error' "$out")" "yes no"
  for tool in mise node gh aws claude devcontainer starship fzf jq rg fd bat; do
    check "$tool runs" "$(zsh -c "$tool --version" >/dev/null 2>&1 && echo yes || echo no)" yes
  done
  if [ "$linux" = yes ]; then
    check "the Rex server answers" "$(zsh -c 'rex ls && rex server status' 2>&1 | grep -c '^version: ')" 1
  fi
  check "claude.ai connectors are off" "$(zsh -c 'echo $ENABLE_CLAUDEAI_MCP_SERVERS')" false
  log="$TMP/daily/zsh/daily-update.log"; done_line='^--- tool-update (OK|FAILED|skipped)'
  XDG_CACHE_HOME="$TMP/daily" zsh -i -c true >/dev/null 2>&1
  for _ in $(seq 90); do grep -qE -- "$done_line" "$log" 2>/dev/null && break; sleep 1; done
  check "the first shell of the day updates dotfiles and tools" "$(has '^(CURRENT|UPDATED|SKIPPED|FAILED) ' "$(cat "$log")") $(has "$done_line" "$(cat "$log")")" "yes yes"
fi

echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
