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
| `~/.local/bin/dotfiles-mise` | Applies unattended without losing local edits, and reports them |

`tests/test-mise-parity.sh` deploys both versions into throwaway homes and compares every path, permission and byte. `tests/test-mise-setup.sh` does the same for the commands the install scripts run. CI also runs `install.sh` for real in a container, a limited account and on a Mac. Until the switch, a change to a template, a `modify_` script or a `run_` script needs the same change here, and CI fails if it's missing. A new file in `home/` needs a line in `dotfiles.toml`.

## What changes with mise

- Plain files become links into the checkout. An edit in place is an edit to the repo, so there is no drift to reconcile, but a program that writes to a linked file writes into this public repo's checkout.
- `git pull` puts changes to linked files live at once. Templates and merges still need `mise dot apply`.
- `~/.ssh/config`, templates and settings merges stay regular files.

## Syncing

A machine uses mise when `~/.config/mise/conf.d/dotfiles.toml` exists. The root `install.sh`, `repo-sync`, `dotfiles-sync` and the drift check in `.zshrc` look for it and use the right tool, so machines can move one at a time.

`mise dot apply` overwrites a rendered file you edited on the machine, with only a warning. Unattended runs use `dotfiles-mise apply` instead, which stops and names the file. After a new commit it runs the full `install.sh`, since tools or setup may have changed.

## Switching a machine

1. `chezmoi status` shows nothing. The installer checks this too.
2. `~/.dotfiles/mise-dot/install.sh <profile> --force-dotfiles`. chezmoi left real files where mise puts links, so the flag is needed once. Backups go to `~/.local/state/mise/dotfiles-backups`.
3. If the machine needs another git email, put it under `[vars]` in `~/.config/mise/config.local.toml` before step 2.

To go back: remove `dotfiles.toml` and `profile.toml` from `~/.config/mise/conf.d`, then run `chezmoi apply --force`.

`tests/test-mise-switch.sh` does all of this in a throwaway home.
