#!/bin/sh
# Setup that mise has no section for: setup.sh <profile>
# Runs as mise's final bootstrap hook, so on every `mise bootstrap`. Each step
# either checks what is already there or runs again only when its input changed.
set -eu

PROFILE=$1
REPO="$(CDPATH='' cd "$(dirname "$0")/.." && pwd)"
OS=$(uname)
STATE="${XDG_STATE_HOME:-$HOME/.local/state}/mise-dot"
REX_UNIT=/usr/lib/systemd/user/rex.socket
REX="${REX:-/usr/bin/rex}" # Ubuntu ships an unrelated `rex`, so not from the PATH
export PATH="$HOME/.local/bin:$HOME/.local/share/mise/shims:$PATH"

# on_change <name> <function> [files...]: runs the function when the files
# differ from its last successful run. Without files it runs once.
on_change() {
  _name=$1 _run=$2
  shift 2
  _now=$(cat /dev/null "$@" | cksum)
  [ "$(cat "$STATE/$_name" 2>/dev/null)" = "$_now" ] && return 0
  "$_run"
  mkdir -p "$STATE"
  printf '%s\n' "$_now" > "$STATE/$_name"
}

# ---- AI CLIs: they update themselves, so this only installs what is missing ----
# Fetched to a file first: `curl | sh` reports success when the download fails.
try_install() { # <name> <url> <interpreter> [args...]
  _name=$1 _url=$2
  shift 2
  _tmp=$(mktemp) || { echo "!!! $_name: mktemp failed — skipping" >&2; return 0; }
  echo "==> Installing $_name"
  if curl -fsSL "$_url" -o "$_tmp"; then
    "$@" "$_tmp" || echo "!!! $_name install script failed — skipping" >&2
  else
    echo "!!! $_name download failed (network or rate limit) — skipping" >&2
  fi
  rm -f "$_tmp"
}

# SHELL=/bin/sh keeps the PATH lines these two add out of the managed zshrc.
ai_clis() {
  [ -x "$HOME/.local/bin/claude" ] || try_install "Claude Code" https://claude.ai/install.sh bash
  [ -x "$HOME/.local/bin/codex" ] ||
    try_install "Codex CLI" https://chatgpt.com/codex/install.sh env CODEX_NON_INTERACTIVE=1 SHELL=/bin/sh sh
  [ -x "$HOME/.grok/bin/grok" ] || try_install "Grok CLI" https://x.ai/cli/install.sh env SHELL=/bin/sh bash
}

gh_extensions() {
  command -v gh >/dev/null 2>&1 || return 0
  if [ -z "${GH_TOKEN:-}" ] && [ -r "$HOME/.config/github-pats/natevick" ]; then
    GH_TOKEN="$(cat "$HOME/.config/github-pats/natevick")"
    export GH_TOKEN
  fi
  _ext=GitHubSecurityLab/gh-secure
  gh extension list 2>/dev/null | awk '{print $3}' | grep -qx "$_ext" && return 0
  echo "==> Installing gh extension $_ext"
  gh extension install "$_ext" || echo "!!! $_ext install failed — skipping" >&2
}

# ---- Linux services ----
rex_server_install() { "$REX" server install; }

# Starting rex.socket would take the socket from a server that may hold live
# sessions, so leave a running one alone; the units take over at the next boot.
rex_enable() {
  systemctl --user enable rex.socket rex.service
  if systemctl --user is-active --quiet rex.socket || [ ! -S "$XDG_RUNTIME_DIR/rex/server.sock" ]; then
    systemctl --user start rex.socket rex.service
  else
    echo "==> an existing rex server holds the socket, so the units start at next boot"
  fi
}

systemd_timers() {
  systemctl --user daemon-reload
  systemctl --user enable --now claude-memory-backup.timer repo-sync.timer
  # keeps timers firing when logged out
  loginctl enable-linger "$(id -un)" 2>/dev/null || sudo -n loginctl enable-linger "$(id -un)" 2>/dev/null ||
    echo "==> note: run 'loginctl enable-linger' manually so timers fire while logged out"
}

# ---- macOS ----
# Not in dotfiles.toml: mise stops the whole run when a link's source is missing.
rex_link() {
  _rex="/Applications/Rex.app/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex"
  if [ -e "$_rex" ]; then ln -sf "$_rex" "$HOME/.local/bin/rex"; fi
}

launchd_agents() {
  for _label in com.natevick.claude-memory-backup com.natevick.repo-sync com.natevick.tool-update; do
    launchctl bootout "gui/$(id -u)/$_label" 2>/dev/null || true
    launchctl bootstrap "gui/$(id -u)" "$HOME/Library/LaunchAgents/$_label.plist"
    echo "==> launchd agent loaded: $_label"
  done
}

sh "$REPO/home/run_once_after_install-system-packages.sh"
if [ "$PROFILE" = container ]; then exit 0; fi

ai_clis
if [ "$PROFILE" != limited ]; then gh_extensions; fi

if [ "$OS" = Linux ]; then
  XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
  export XDG_RUNTIME_DIR
  if [ "$PROFILE" = limited ]; then
    "$HOME/.local/bin/rex-server-update" || echo "!!! Rex server setup did not finish; the daily update tries again" >&2
  fi
  if [ -e "$REX_UNIT" ]; then
    on_change rex-server rex_server_install
    if [ "$PROFILE" != agent ]; then on_change rex-units rex_enable; fi
  fi
  if [ "$PROFILE" = personal ]; then
    _units="$REPO/home/dot_config/systemd/user"
    on_change systemd-timers systemd_timers "$_units"/claude-memory-backup.* "$_units"/repo-sync.*
  fi
elif [ "$PROFILE" = personal ]; then
  rex_link
  on_change launchd launchd_agents "$HOME"/Library/LaunchAgents/com.natevick.*.plist
fi
