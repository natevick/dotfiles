# Trial: `mise dot` instead of chezmoi

`mise-dot/` declares the same dotfiles for [`mise dot`](https://mise.jdx.dev/dotfiles.html). **chezmoi still runs every machine.** Nothing reads `mise-dot/` except the test.

## Layout

| Path | What it is |
|---|---|
| `mise-dot/dotfiles.toml` | Every file, in groups. Plain files point at `home/`, so there is one copy of each |
| `mise-dot/profiles/*.toml` | One per kind of machine: which groups it gets, and `vars.profile` for the templates |
| `mise-dot/templates/` | Tera versions of the chezmoi templates |
| `mise-dot/merge/` | The keys we own in the Claude, Codex and Grok settings |

`tests/test-mise-parity.sh` deploys both versions into throwaway homes and compares every path, permission and byte. Until the switch, a change to a template or a `modify_` script needs the same change here, and CI fails if it's missing. A new file in `home/` needs a line in `dotfiles.toml`.

## What changes with mise

- Plain files become links into the checkout. An edit in place is an edit to the repo, so there is no drift to reconcile, but a program that writes to a linked file writes into this public repo's checkout.
- `git pull` puts changes to linked files live at once. Templates and merges still need `mise dot apply`.
- `~/.ssh/config`, templates and settings merges stay regular files.

## Left before a switch

- **Install scripts.** The `home/run_*` scripts are not ported. `mise bootstrap` has sections for repositories (zinit, tpm), packages, launchd agents and systemd units; the rest would be bootstrap hooks. Hooks run every time, where chezmoi runs these once or on change, so each has to be safe to repeat.
- **Scripts that call chezmoi:** `install.sh`, `repo-sync`, `dotfiles-sync`, and the drift check in `.zshrc`.
- **First apply on a real machine.** mise won't replace an existing regular file with a link unless given `--force`, which keeps a backup. Read `mise dot diff` first: `--force` also replaces local edits.
