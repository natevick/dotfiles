#!/bin/sh
# Sets a machine up with mise instead of chezmoi:
#   mise-dot/install.sh <profile> [mise bootstrap flags]
# Profiles are the names in profiles/. On a machine that already has dotfiles,
# mise stops at the first real file it would replace with a link. Pass
# --force-dotfiles to replace them; it keeps backups in ~/.local/state/mise.
set -eu

HERE="$(CDPATH='' cd "$(dirname "$0")" && pwd -P)"
REPO=$(dirname "$HERE")
if [ $# -eq 0 ] || [ ! -f "$HERE/profiles/$1.toml" ]; then
  echo "usage: $0 <profile> [flags]; profiles:" >&2
  for f in "$HERE"/profiles/*.toml; do echo "  $(basename "$f" .toml)"; done >&2
  exit 2
fi
PROFILE=$1
shift

DOTFILES_MISE="$REPO/home/dot_local/bin/executable_dotfiles-mise"
# Neither tool's local edits get overwritten: mise would replace them.
if "$DOTFILES_MISE" active; then
  edits=$("$DOTFILES_MISE" drift)
elif [ -f "$HOME/.config/chezmoi/chezmoi.toml" ] && command -v chezmoi >/dev/null 2>&1; then
  edits=$(chezmoi status --exclude=scripts)
else
  edits=""
fi
if [ -n "$edits" ]; then
  printf 'These differ from the repo. Sort them out first:\n%s\n' "$edits" >&2
  exit 1
fi

# The config names its sources under ~/.dotfiles, wherever the clone is.
[ -e "$HOME/.dotfiles" ] || ln -s "$REPO" "$HOME/.dotfiles"
if [ "$(cd "$HOME/.dotfiles" && pwd -P)" != "$REPO" ]; then
  echo "$HOME/.dotfiles is a different checkout than $REPO" >&2
  exit 1
fi

# The oldest release this config was tested with.
MISE_MIN=2026.12.19 sh "$REPO/home/run_once_before_install-mise.sh.tmpl"
export PATH="$HOME/.local/bin:$PATH"
cd "$HOME" # in the clone, mise would add this repo's own dev tools

mkdir -p "$HOME/.config/mise/conf.d"
ln -sf "$HOME/.dotfiles/mise-dot/dotfiles.toml" "$HOME/.config/mise/conf.d/dotfiles.toml"
ln -sf "$HOME/.dotfiles/mise-dot/profiles/$PROFILE.toml" "$HOME/.config/mise/conf.d/profile.toml"

# Packages go last and may fail: a missing app shouldn't hold back the dotfiles.
mise bootstrap --yes --skip packages "$@"
mise bootstrap packages apply --yes || echo "!!! some packages did not install; see above" >&2
# On a new home the first run creates ~/.codex and ~/.grok after it set permissions.
mise dot apply --yes

"$DOTFILES_MISE" record
git -C "$REPO" rev-parse HEAD > "${XDG_STATE_HOME:-$HOME/.local/state}/mise-dot/applied"
