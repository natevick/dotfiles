# Trial: `mise dot` instead of chezmoi

`mise-dot/` declares the same dotfiles for [`mise dot`](https://mise.jdx.dev/dotfiles.html). **chezmoi still runs every machine.** Only the tests use `mise-dot/`.

## Layout

| Path | What it is |
|---|---|
| `mise-dot/dotfiles.toml` | Every file, in groups. Plain files point at `home/`, so there is one copy of each |
| `mise-dot/profiles/*.toml` | One per kind of machine: which groups it gets, and `vars.profile` for the templates |
| `mise-dot/templates/` | Tera versions of the chezmoi templates |
| `mise-dot/merge/` | The keys we own in the Claude, Codex and Grok settings |
| `mise-dot/setup.sh` | Setup mise has no section for: AI CLIs, services, the gh extension. Runs after every `mise bootstrap` |
| `mise-dot/install.sh` | Sets up a machine: `install.sh <profile>` |

`tests/test-mise-parity.sh` deploys both versions into throwaway homes and compares every path, permission and byte. `tests/test-mise-setup.sh` does the same for the commands the install scripts run. CI also runs `install.sh` for real in a container, a limited account and on a Mac. Until the switch, a change to a template, a `modify_` script or a `run_` script needs the same change here, and CI fails if it's missing. A new file in `home/` needs a line in `dotfiles.toml`.

## What changes with mise

- Plain files become links into the checkout. An edit in place is an edit to the repo, so there is no drift to reconcile, but a program that writes to a linked file writes into this public repo's checkout.
- `git pull` puts changes to linked files live at once. Templates and merges still need `mise dot apply`.
- `~/.ssh/config`, templates and settings merges stay regular files.

## Left before a switch

- **Scripts that call chezmoi:** the root `install.sh`, `repo-sync`, `dotfiles-sync`, and the drift check in `.zshrc`.
- **First apply on a real machine.** mise stops at the first regular file it would replace with a link. `install.sh <profile> --force-dotfiles` replaces them and keeps backups in `~/.local/state/mise/dotfiles-backups`. Run `chezmoi status` first, so no local edit gets replaced.
- **Email.** `dotfiles.toml` has the default. Override it per machine under `[vars]` in `~/.config/mise/config.local.toml`.
