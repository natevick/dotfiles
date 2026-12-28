#!/usr/bin/env bash
# Deploys the dotfiles twice, with chezmoi and with `mise dot`, into throwaway
# homes, and compares every path, mode and byte for each profile that fits this
# OS. Runs no install scripts and never touches the real home.
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$TMP"' EXIT
CHEZMOI="$(mise which chezmoi 2>/dev/null || command -v chezmoi)"
MISE="$(command -v mise)"
EMAIL=dev@example.com # not the default, so allowed_signers has to list it

if [ "$(uname)" = Darwin ]; then profiles="mac mac-headless limited"; else profiles="linux agent container limited"; fi

# What the apps have already written, so the merges have something to keep.
seed() {
  mkdir -p "$1/.claude" "$1/.codex" "$1/.grok"
  printf '{\n  "enabledPlugins": {"a@b": true},\n  "effortLevel": "low",\n  "env": {"MINE": "1"}\n}\n' > "$1/.claude/settings.json"
  printf '# mine\nmodel = "old"\n\n[projects."/x"]\ntrust_level = "trusted"\n' > "$1/.codex/config.toml"
  printf '[cli]\ninstaller = "x"\n\n[ui]\nyolo = true\ntheme = "dark"\n' > "$1/.grok/config.toml"
  chmod 600 "$1/.codex/config.toml" "$1/.grok/config.toml"
}

# run <home> <command...>: a clean environment, so the real config can't leak in
run() { local h=$1; shift; (cd "$h" && env -i HOME="$h" PATH=/usr/bin:/bin:/usr/sbin:/sbin LANG=C.UTF-8 "$@"); }

with_chezmoi() { # <home> <profile>
  local on=""
  case $2 in mac-headless | linux) on="headless" ;; agent) on="headless agent" ;;
    container) on="headless container" ;; limited) on="headless limited" ;; esac
  {
    printf '[data]\nname = "Nate Vick"\nemail = "%s"\n' "$EMAIL"
    for flag in headless container agent limited; do
      case " $on " in *" $flag "*) echo "$flag = true" ;; *) echo "$flag = false" ;; esac
    done
  } > "$TMP/$2.toml"
  run "$1" "$CHEZMOI" --source "$REPO" --destination "$1" --config "$TMP/$2.toml" --persistent-state "$TMP/$2.db" \
    --cache "$TMP/$2.cache" --no-tty --force apply --exclude=scripts
}

with_mise() { # <home> <profile> <apply|status> [args]
  local h=$1 p=$2; shift 2
  local cfg="$TMP/$p.mise"
  mkdir -p "$cfg/conf.d"
  cp "$REPO/mise-dot/dotfiles.toml" "$cfg/conf.d/dotfiles.toml"
  cp "$REPO/mise-dot/profiles/$p.toml" "$cfg/conf.d/profile.toml"
  printf '[vars]\nemail = "%s"\n' "$EMAIL" > "$cfg/config.local.toml"
  run "$h" MISE_CONFIG_DIR="$cfg" MISE_DOTFILES_ROOT="$REPO" MISE_STATE_DIR="$TMP/$p.state" MISE_DATA_DIR="$TMP/$p.data" \
    MISE_CACHE_DIR="$TMP/$p.mcache" MISE_YES=1 "$MISE" dot "$@"
}

# compare <profile> <empty|used>: exits non-zero on any difference
compare() {
  local p=$1 start=$2 rc=0 tool out d h
  TMP="$TMP/$p-$start"
  h="$TMP/home" # the same path for both tools, since some files contain it
  echo "$p, $start home"
  for tool in chezmoi mise; do
    rm -rf "$h"; mkdir -p "$h"
    if [ "$start" = used ]; then seed "$h"; fi
    # Twice, as install.sh does. On a new home mise sets directory permissions
    # before it writes the settings files that create those directories.
    for _ in 1 2; do
      if [ "$tool" = chezmoi ]; then out=$(with_chezmoi "$h" "$p" 2>&1); else out=$(with_mise "$h" "$p" apply 2>&1); fi ||
        { rc=1; printf '  FAIL %s apply\n%s\n' "$tool" "$out"; }
    done
    python3 -I "$REPO/tests/dotfiles-listing.py" "$h" > "$TMP/$tool.list" || rc=1
  done
  if out=$(with_mise "$h" "$p" status --missing 2>&1); then echo "  ok   mise has nothing left to apply"; else rc=1; printf '  FAIL mise has nothing left to apply\n%s\n' "$out"; fi
  if [ "$(wc -l < "$TMP/chezmoi.list")" -lt 15 ]; then rc=1; echo "  FAIL chezmoi deployed too little to compare"; fi
  if d=$(diff "$TMP/chezmoi.list" "$TMP/mise.list"); then echo "  ok   $(wc -l < "$TMP/mise.list" | tr -d ' ') paths match"; else rc=1; printf '  FAIL paths match (< chezmoi, > mise)\n%s\n' "$d"; fi
  return "$rc"
}

pids=()
for p in $profiles; do
  for start in empty used; do
    mkdir -p "$TMP/$p-$start"
    (compare "$p" "$start") > "$TMP/$p-$start.out" 2>&1 &
    pids+=("$!:$p-$start")
  done
done
failed=0
for entry in "${pids[@]}"; do
  wait "${entry%%:*}" || failed=$((failed + 1))
  cat "$TMP/${entry#*:}.out"
done
echo "$((${#pids[@]} - failed)) of ${#pids[@]} homes match"
[ "$failed" -eq 0 ]
