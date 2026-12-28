#!/usr/bin/env bash
# Runs chezmoi's install scripts and mise-dot/setup.sh in throwaway homes, with
# stand-ins that only log, and compares the commands each one runs per profile.
# What mise declares instead (tools, repos, fonts, AeroSpace) is left out.
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$TMP"' EXIT
CHEZMOI="$(mise which chezmoi 2>/dev/null || command -v chezmoi)"
if [ "$(uname)" = Darwin ]; then profiles="mac limited"; else profiles="linux agent container limited"; fi

mkdir -p "$TMP/stubs"
for c in curl brew systemctl loginctl launchctl sudo gh git mise rex tmux vim rex-server-update; do
  cat > "$TMP/stubs/$c" <<'STUB'
#!/bin/sh
name=$(basename "$0")
echo "$name $*" | sed "s#$HOME#~#g; s# -o [^ ]*# -o FILE#" >> "$LOG"
case "$name $*" in
  "curl "*claude.ai*) bin=.local/bin/claude ;; "curl "*codex*) bin=.local/bin/codex ;; "curl "*x.ai/cli*) bin=.grok/bin/grok ;;
  "gh extension list") cat "$HOME/ext" 2>/dev/null; exit 0 ;;
  "gh extension install"*) echo "gh secure $3" > "$HOME/ext"; exit 0 ;;
  "systemctl --user is-active"*) exit 1 ;;
  *) exit 0 ;;
esac
# The "installer": logs what ran it, and puts the binary in place.
while [ "$1" != -o ]; do shift; done
printf 'echo "installer %s SHELL=${SHELL:-} ${CODEX_NON_INTERACTIVE:-}" >> "$LOG"; mkdir -p "$HOME/%s"; touch "$HOME/%s"; chmod +x "$HOME/%s"\n' \
  "$bin" "$(dirname "$bin")" "$bin" "$bin" > "$2"
STUB
  chmod +x "$TMP/stubs/$c"
done

new_home() { # both scripts put ~/.local/bin first, so the stand-ins go there
  mkdir -p "$1/.local/bin" "$1/run" "$1/tmp"
  cp "$TMP/stubs/"* "$1/.local/bin/"
}
run() { # <home> <command...>
  local h=$1; shift
  env -i HOME="$h" LOG="$h/log" PATH="$h/.local/bin:/usr/bin:/bin" SHELL=/bin/zsh TMPDIR="$h/tmp" XDG_RUNTIME_DIR="$h/run" REX="$h/.local/bin/rex" "$@"
}

fail=0
check() { if [ "$2" = "$3" ]; then printf '  ok   %s\n' "$1"; else fail=1; printf '  FAIL %s\n' "$1"; diff <(echo "$3") <(echo "$2") | sed 's/^/        /'; fi; }

for p in $profiles; do
  echo "$p"
  a="$TMP/$p/chezmoi"; b="$TMP/$p/mise"
  new_home "$a"; new_home "$b"
  for flag in headless container agent limited; do
    case "$p $flag" in "linux headless" | "agent headless" | "agent agent" | "container headless" | "container container" | "limited headless" | "limited limited") echo "$flag = true" ;; *) echo "$flag = false" ;; esac
  done | { printf '[data]\nname = "x"\nemail = "x@example.com"\n'; cat; } > "$TMP/$p.toml"
  for f in "$REPO"/home/run_*after_*; do
    case "$f" in *install-tools* | *install-zinit* | *install-fonts* | *install-aerospace*) continue ;; esac
    # shellcheck disable=SC2016 # $REX is for the script to expand
    run "$a" "$CHEZMOI" --source "$REPO" --config "$TMP/$p.toml" execute-template < "$f" | sed 's#/usr/bin/rex#"$REX"#' > "$TMP/script" || fail=1
    grep -q '[^[:space:]]' "$TMP/script" || continue
    run "$a" sh "$TMP/script" > "$TMP/out" 2>&1 || { fail=1; echo "  FAIL $(basename "$f")"; cat "$TMP/out"; }
  done
  mkdir -p "$b/Library/LaunchAgents"
  for l in claude-memory-backup repo-sync tool-update; do echo "$l" > "$b/Library/LaunchAgents/com.natevick.$l.plist"; done
  profile=$(sed -n 's/^profile = "\(.*\)"/\1/p' "$REPO/mise-dot/profiles/$p.toml")
  run "$b" sh "$REPO/mise-dot/setup.sh" "$profile" > "$TMP/out" 2>&1 || { fail=1; echo "  FAIL setup.sh"; cat "$TMP/out"; }
  touch "$a/log" "$b/log"
  check "$(wc -l < "$b/log" | tr -d ' ') commands match (< chezmoi, > mise)" "$(sort "$b/log")" "$(sort "$a/log")"

  : > "$b/log"
  run "$b" sh "$REPO/mise-dot/setup.sh" "$profile" > /dev/null 2>&1 || fail=1
  check "a second run changes nothing" "$(grep -vE '^(gh extension list|rex-server-update)' "$b/log")" ""
  if [ "$p" = mac ]; then
    if [ -d /Applications/Rex.app ]; then
      check "rex links into the app" "$(readlink "$b/.local/bin/rex")" "/Applications/Rex.app/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex"
    fi
    echo changed > "$b/Library/LaunchAgents/com.natevick.repo-sync.plist"; : > "$b/log"
    run "$b" sh "$REPO/mise-dot/setup.sh" "$profile" > /dev/null 2>&1 || fail=1
    check "a changed plist reloads the agents" "$(grep -c '^launchctl bootstrap' "$b/log")" 3
  fi
done
[ "$fail" -eq 0 ] && echo "all match"
exit "$fail"
