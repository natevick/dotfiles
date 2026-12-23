# Chezmoi workflow & conventions

## Day-to-day

```sh
chezmoi diff          # ALWAYS first — see what apply would change, in both directions
chezmoi apply         # write source → machine
chezmoi add ~/.file   # back-port a live hotfix into the source repo
chezmoi cd            # drop into this repo
```

If bare `chezmoi` errors with `stat ~/.local/share/chezmoi: no such file`, the generated config lost its `sourceDir`. Fix: `chezmoi init --source ~/.dotfiles` (the config template records `sourceDir` from `.chezmoi.sourceDir`, so this sticks).

## File naming (chezmoi conventions)

| Prefix/suffix | Meaning |
|---|---|
| `dot_` | `.` in the target name (`dot_zshrc` → `~/.zshrc`) |
| `executable_` | target gets +x |
| `.tmpl` | Go template, rendered with `[data]` from `~/.config/chezmoi/chezmoi.toml` |
| `modify_` | script that receives the current target file on stdin, emits the new content |
| `run_once_*` | runs once per machine (state in chezmoi's boltdb; won't re-fire without `chezmoi state` reset) |
| `run_onchange_*` | re-runs when its rendered content changes — `install-tools` embeds the hash of `cli-tools.toml.tmpl`, so editing that toml triggers `mise install` |

## Templating profiles

Two auto-detected dimensions + one prompt, set at `chezmoi init` in `home/.chezmoi.toml.tmpl`:

- `.chezmoi.os` — darwin vs linux (brew paths, editor, clipboard).
- `.container` — auto-true when `/.dockerenv` or `$CODESPACES`/`$REMOTE_CONTAINERS`/`$DEVCONTAINER`. Containers get the lean toolset (`{{ if not .container }}` gates in the mise tomls) and are always headless.
- `.headless` — prompted once; forces vim, skips GUI bits.

## Automation

- **Drift nudge**: `.zshrc` checks `chezmoi status` in a detached background job at most once a day and prints a one-shot warning at the next shell start if the machine drifted from the source.
- **Memory backup** (macOS): a launchd agent (`com.natevick.claude-memory-backup`, daily 10:15) mirrors `~/.claude/projects/*/memory` into the private `dotfiles-work` repo and pushes. Script: `~/.local/bin/claude-memory-backup`; log: `/tmp/claude-memory-backup.log`.
- **Tool updates** (macOS): a launchd agent (`com.natevick.tool-update`, daily 03:15 or at the next wake) updates mise, then every mise tool except languages, which it only reports. A tool that is still outdated afterwards counts as failed and raises a notification. Offline for 5 minutes: skipped. Script: `~/.local/bin/tool-update`; log: `/tmp/tool-update.log`.
- **Hourly sync**: `repo-sync` fast-forwards the chezmoi source, then `chezmoi apply`s; other clones are left alone (systemd `repo-sync.timer` on Linux, launchd `com.natevick.repo-sync` on macOS). On macOS the agent runs `dotfiles-hourly-sync`, which first runs `dotfiles-sync`, the push half: it re-adds chezmoi drift that changed *only* on the machine, then commits, rebases and pushes the chezmoi source clone, `~/.dotfiles-work` and `~/Projects/personal/scripts`. A clone without its pre-commit hook is never auto-committed (`pre-commit install` fixes it). Both-sides drift, template drift, rebase conflicts and hook-blocked commits are reported, never forced — status in `~/.local/state/{dotfiles,repo}-sync.status`, log `/tmp/repo-sync.log`, macOS notification when the push-side problem set changes.
- **Dependabot** PRs GitHub Actions bumps weekly; CI validates them.

## Traps

- **Keys in `home/dot_claude/modify_settings.json` are chezmoi-owned.** Change them in this repo, not the Claude Code UI — a UI change to one of those keys is reverted on the next apply. Everything else in `~/.claude/settings.json` is left alone by the merge.
- The Claude statusline needs `jq`; it's in the mise cli-tools list for that reason. `modify_settings.json` needs it too and does nothing without it, so `install.sh` applies a second time once the tools are there.
- `~/.gitignore_global` is the global git ignore (`core.excludesfile`). Git's default `~/.config/git/ignore` is unused here — don't add to it.
- CI (`.github/workflows/ci.yml`) runs `install.sh` in a throwaway Ubuntu container as the acceptance gate: non-interactive bootstrap must land a working shell. Keep it green.
- Weekly cross-OS validation (`.github/workflows/weekly.yml`, Mondays + manual dispatch): full workstation-profile install on real macOS and Ubuntu runners; `scripts/shell-manifest.zsh` emits the shell contract (tools, aliases, fzf wiring, history opts) and the run fails if the two OSes diverge. Per-OS-by-design items (EDITOR, clipboard aliases, PATH) are excluded from the manifest.
