#!/usr/bin/env bash
# shellcheck disable=SC2016
set -euo pipefail

command -v rex >/dev/null || { echo "test-rex-blocks: rex is not installed, so nothing was tested" >&2; exit 3; }

src="$(cd "$(dirname "$0")/.." && pwd)"
run="$(mktemp -d "${XDG_RUNTIME_DIR:-/tmp}/rexb.XXXX")"
work="$(mktemp -d)"
server=
cleanup() {
  [ -z "$server" ] || { kill "$server" 2>/dev/null || true; wait "$server" 2>/dev/null || true; }
  rm -rf "$run" "$work"
}
trap cleanup EXIT

cp -r "$src/home/dot_config/rex" "$work/cfg"
mkdir -p "$work/state" "$work/home/.local/bin" "$work/bin"
cp "$src/home/dot_local/bin/executable_rex-pane" "$work/home/.local/bin/rex-pane"
unset REX_BLOCK REX_SESSION REX_CLIENT
export HOME="$work/home" XDG_RUNTIME_DIR="$run" REX_CONFIG="$work/cfg/init.lua" REX_SERVER="unix://$run/s.sock"

rex server run --listen "$REX_SERVER" --state-dir "$work/state" --config "$REX_CONFIG" --restore=false >"$work/log" 2>&1 &
server=$!

passed=0 failed=0
ok() { passed=$((passed + 1)); echo "ok   $1"; }
bad() { failed=$((failed + 1)); echo "FAIL $1"; [ -z "${2:-}" ] || printf '%s\n' "$2" | sed 's/^/     /'; }
r() { rex --autostart=false "$@"; }
until_ok() { local n; for n in $(seq 50); do "$@" >/dev/null 2>&1 && return 0; sleep 0.1; done; return 1; }
screen() { r capture -s t -b "$1"; }
shows() { screen "$1" | grep -qF -- "$2"; }
lacks() { ! screen "$1" | grep -qF -- "$2"; }
see() { if until_ok shows "$2" "$3"; then ok "$1"; else bad "$1" "$(screen "$2")"; fi; }
gone() { if until_ok lacks "$2" "$3"; then ok "$1"; else bad "$1" "$(screen "$2")"; fi; }
has() { if until_ok grep -qxF -- "$3" "$2"; then ok "$1"; else bad "$1" "$(cat "$2")"; fi; }
hasnt() { sleep 0.5; if grep -qF -- "$3" "$2"; then bad "$1" "$(cat "$2")"; else ok "$1"; fi; }
size() { r block call -s t -b "$1" resize '{"columns":80,"rows":40}' >/dev/null; }
press() { local b="$1"; shift; printf '%b' "$*" | r send -s t -b "$b"; sleep 0.3; }

types() { r block types | grep -q vick.todo.list && r block types | grep -q vick.doc.page; }
until_ok types || { bad "the plugins load" "$(grep -E 'WARN|ERROR' "$work/log")"; exit 1; }
ok "the plugins load"

todo="$work/LIST.md"
cat >"$todo" <<'MD'
# Nate — to do

## Decisions
- [ ] **T1:** pick `one` of two
  - a detail line
- [x] old thing

## Terminal
- [ ] run /nowhere/else
MD
r new -c "$work" t >/dev/null
T="$(r block new -s t vick.todo.list "$(jq -nc --arg file "$todo" '{file: $file}')")"
size "$T"
see "todo: counts open and done" "$T" "2 open, 1 done"
see "todo: renders inline markdown" "$T" "☐ T1: pick one of two"
see "todo: shows detail lines" "$T" "a detail line"
see "todo: shows section headings" "$T" "Terminal"

press "$T" ' '
has "todo: space ticks the item in the file" "$todo" '- [x] **T1:** pick `one` of two'
press "$T" ' '
has "todo: space again unticks it" "$todo" '- [ ] **T1:** pick `one` of two'

press "$T" r; press "$T" 'go with one\r'
has "todo: reply is saved under the item" "$todo" '  - Nate: go with one'
if [ "$(grep -n -A2 'T1' "$todo" | tail -1)" = "6-  - Nate: go with one" ]; then ok "todo: reply lands after the details"; else bad "todo: reply lands after the details" "$(cat "$todo")"; fi

press "$T" a; press "$T" 'new one\r'
has "todo: add writes an unticked item" "$todo" '- [ ] new one'
see "todo: add shows up" "$T" "☐ new one"
press "$T" d
hasnt "todo: delete removes it" "$todo" 'new one'
press "$T" u
has "todo: undo brings it back" "$todo" '- [ ] new one'

echo '- [ ] added by an agent' >>"$todo"
see "todo: picks up an outside edit" "$T" "added by an agent"

press "$T" g
press "$T" e
sed -i 's/pick `one` of two/pick anything/' "$todo"
press "$T" ' mine\r'
hasnt "todo: an edit never overwrites an outside change" "$todo" 'mine'
see "todo: and says so" "$T" "changed underneath you"
press "$T" h
gone "todo: h hides done items" "$T" "old thing"
count="$(r block call -s t -b "$T" list '{}' | jq '.items | length')"
if [ "$count" = "$(grep -c '^- \[' "$todo")" ]; then ok "todo: list method returns every item"; else bad "todo: list method returns every item" "$count"; fi

doc="$work/a.md"
{
  printf '# Title here\n\nSome **bold** and snake_case_name and `code_x` with a [link](b.md) here.\n\n'
  printf '| Name | Value |\n|---|---|\n| alpha | a long value that has to wrap inside of its own column rather than run off the edge |\n\n'
  printf -- '- one\n  - two\n1. three\n- [ ] task\n\n> quoted\n\n```sh\necho "**raw**"\n```\n\nescape:\033[31mred\n'
  for n in $(seq 80); do printf '\n## Section %s\n\nbody %s\n' "$n" "$n"; done
} >"$doc"
printf '# Second\n\nfrom the link\n' >"$work/b.md"
D="$(r block new -s t -b "$T" --split=below --ratio 75 vick.doc.page "$(jq -nc --arg file "$doc" '{file: $file}')")"
size "$D"
see "doc: renders emphasis and keeps snake_case" "$D" "Some bold and snake_case_name and code_x with a link[1]"
see "doc: renders a table" "$D" "alpha │ a long value"
see "doc: leaves code alone" "$D" '▏ echo "**raw**"'
see "doc: nests lists" "$D" "  • two"
see "doc: draws tasks" "$D" "☐ task"
see "doc: strips control characters" "$D" "escape:[31mred"
press "$D" o
see "doc: o follows a relative link" "$D" "from the link"
press "$D" '\177'
see "doc: backspace goes back" "$D" "Title here"
press "$D" G
see "doc: G reaches the end" "$D" "body 80"
press "$D" g
see "doc: g returns to the top" "$D" "Title here"
press "$D" /; press "$D" 'body 40\r'
see "doc: find jumps to a match" "$D" "body 40"
press "$D" g; press "$D" '\033[<65;5;5M'
gone "doc: the wheel scrolls" "$D" "Title here"
press "$D" g
sed -i 's/Title here/Title changed/' "$doc"
see "doc: reloads on save" "$D" "Title changed"
rm "$doc"
see "doc: a deleted file shows an error" "$D" "no such file"
if r block call -s t -b "$D" open '{"file":"relative.md"}' >/dev/null 2>&1; then bad "doc: open refuses a relative path"; else ok "doc: open refuses a relative path"; fi

shell="$(r block ls -s t --json | jq -r 'first(.blocks[] | select(.flavor == "com.superlogical.terminal.shell") | .block_id)')"
pane() { REX_BLOCK="$shell" bash "$HOME/.local/bin/rex-pane" "$@"; }
docs() { r block ls -s t --json | jq --arg f "$1" '[.blocks[] | select(.flavor == $f)] | length'; }
pane doc "$work/b.md" >/dev/null
see "rex-pane: doc reuses the open block" "$D" "from the link"
pane todo "$todo" >/dev/null
if [ "$(docs vick.doc.page)$(docs vick.todo.list)" = 11 ]; then ok "rex-pane: opens no duplicates"; else bad "rex-pane: opens no duplicates"; fi
r block close -s t "$D" >/dev/null
pane doc "$work/b.md" >/dev/null
if [ "$(docs vick.doc.page)" = 1 ]; then ok "rex-pane: opens a doc block when there is none"; else bad "rex-pane: opens a doc block when there is none"; fi

echo "- [ ] read $work/b.md" >"$todo"
see "todo: shows the file item" "$T" "read"
press "$T" '\r'
see "todo: enter opens the file an item names" "$T" "Opened"

faults="$(grep -E 'callback failed|ignored unknown|is ignored' "$work/log" | grep -v 'file must be an absolute path' || true)"
if [ -z "$faults" ]; then ok "no callback failed"; else bad "no callback failed" "$faults"; fi

echo "$passed passed, $failed failed"
[ "$failed" = 0 ]
