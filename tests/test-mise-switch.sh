#!/usr/bin/env bash
# Takes a throwaway home from chezmoi to mise and back, with a local stand-in for
# GitHub, and checks that syncing works and that local edits survive. Installs
# the container profile's tools for real.
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$TMP"' EXIT
H="$TMP/home"
CHEZMOI="$(mise which chezmoi 2>/dev/null || command -v chezmoi)"
MISE="$(command -v mise)"
mkdir -p "$H/.local/bin" "$H/.config/chezmoi" "$TMP/up"
ln -s "$CHEZMOI" "$H/.local/bin/chezmoi"
ln -s "$MISE" "$H/.local/bin/mise"

# The working tree as a commit, in a clone that has an upstream.
(cd "$REPO" && git ls-files -z -co --exclude-standard | tar -c --null -T - -f -) | tar -x -C "$TMP/up"
up() { git -C "$TMP/up" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false -c core.hooksPath=/dev/null "$@"; }
up init -q -b main && up add -A && up commit -qm start
git clone -q "$TMP/up" "$H/.dotfiles"
printf 'sourceDir = "%s"\n[data]\nname = "x"\nemail = "nate@vick.codes"\nheadless = true\ncontainer = true\nagent = false\nlimited = false\n' "$H/.dotfiles" > "$H/.config/chezmoi/chezmoi.toml"

run() { (cd "$H" && env -i HOME="$H" PATH="$H/.local/bin:/usr/bin:/bin:/usr/sbin:/sbin" LANG=C.UTF-8 DOTFILES_SYNC_REPOS="" "$@" 2>&1); }
fail=0
check() { if [ "$2" = "$3" ]; then printf '  ok   %s\n' "$1"; else fail=1; printf '  FAIL %s\n        want: %s\n        got:  %s\n%s\n' "$1" "$3" "$2" "${OUT:-}"; fi; }
has() { if grep -qF -- "$1" <<<"$2"; then echo yes; else echo no; fi; }
install() { OUT=$(run "$H/.dotfiles/mise-dot/install.sh" container "$@"); RC=$?; }
sync() { OUT=$(run "$H/.local/bin/repo-sync"); RC=$?; }

echo "on chezmoi"
OUT=$(run chezmoi apply --exclude=scripts)
echo tmux >> "$TMP/up/home/dot_tmux.conf"; up commit -qam one
sync
check "repo-sync applies a new commit" "$RC $(tail -1 "$H/.tmux.conf")" "0 tmux"

echo "switching"
echo "# mine" >> "$H/.zshrc"
install --force-dotfiles
check "stops at a local edit" "$RC $(has .zshrc "$OUT") $(tail -1 "$H/.zshrc")" "1 yes # mine"
run chezmoi apply --force --exclude=scripts >/dev/null
install --force-dotfiles
check "installs over chezmoi's files" "$RC $(readlink "$H/.tmux.conf")" "0 $H/.dotfiles/./home/dot_tmux.conf"
check "leaves no drift" "$(run dotfiles-mise drift)" ""

echo "on mise"
echo tmux2 >> "$TMP/up/home/dot_tmux.conf"
sed -i.bak 's/^# ---- Editor ----$/# ---- Editor two ----/' "$TMP/up/mise-dot/templates/zshrc.tera"; rm "$TMP/up/mise-dot/templates/zshrc.tera.bak"
up commit -qam two
sync
check "repo-sync applies a new commit" "$RC $(tail -1 "$H/.tmux.conf") $(grep -c 'Editor two' "$H/.zshrc")" "0 tmux2 1"
check "and records it" "$(cat "$H/.local/state/mise-dot/applied")" "$(git -C "$TMP/up" rev-parse HEAD)"
OUT=$(run "$H/.local/bin/dotfiles-sync"); RC=$?
check "dotfiles-sync has nothing to report" "$RC" 0
OUT=$(run "$H/.dotfiles/install.sh"); RC=$?
check "the root install.sh stays on mise" "$RC $(has 'mise bootstrap' "$OUT")" "0 yes"

echo "# mine" >> "$H/.zshrc"
sync
check "repo-sync keeps an edited rendered file" "$RC $(has 'dotfiles-mise apply' "$OUT") $(tail -1 "$H/.zshrc")" "1 yes # mine"
OUT=$(run "$H/.local/bin/dotfiles-sync"); RC=$?
check "dotfiles-sync reports it" "$RC $(has 'mise: ~/.zshrc: edited on this machine' "$OUT")" "1 yes"
sed -i.bak '$d' "$H/.zshrc"; rm "$H/.zshrc.bak"

rm "$H/.tmux.conf" "$H/.config/rex/init.lua"; echo app > "$H/.tmux.conf"; echo app > "$H/.config/rex/init.lua"
OUT=$(run dotfiles-mise drift)
# shellcheck disable=SC2088 # literal output
check "a replaced link is reported" "$(has '~/.tmux.conf: a real file' "$OUT") $(has '~/.config/rex/init.lua: a real file' "$OUT")" "yes yes"
rm "$H/.tmux.conf" "$H/.config/rex/init.lua"
sync
check "and restored once it is gone" "$RC $(tail -1 "$H/.tmux.conf")" "0 tmux2"

echo "back to chezmoi"
rm "$H/.config/mise/conf.d/dotfiles.toml" "$H/.config/mise/conf.d/profile.toml"
OUT=$(run chezmoi apply --force --exclude=scripts); RC=$?
check "chezmoi takes the files back" "$RC $([ -L "$H/.tmux.conf" ] && echo link || echo file) $(tail -1 "$H/.tmux.conf")" "0 file tmux2"
check "without changing the clone" "$(git -C "$H/.dotfiles" status --porcelain)" ""
sync
check "and repo-sync uses it again" "$RC $(run chezmoi status --exclude=scripts)" "0 "
exit "$fail"
