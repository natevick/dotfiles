# Global preferences — Nate Vick

Managed in the dotfiles repo (`~/.dotfiles/home/dot_claude/AGENTS.md`; `~/.claude/CLAUDE.md` is the same file). Edit it there, not here.

## Communication

- Direct answers, no filler. Short beats long; being selective beats compressing.
- Have an opinion: recommend one path with reasoning, don't survey options without picking.

## Code & git

- Conventional commits (`fix:`, `feat:`, `docs:`, `ci:`), small and atomic.
- Verify before claiming done — run the thing and show the evidence. Failing tests get reported, not glossed.
- Never commit secrets, anywhere. Public repos carry nothing work-specific — work tooling lives in the private `dotfiles-work` overlay.

## Environment

- Editor is vim. CLI tools come from mise. Dotfiles live in `~/.dotfiles`, applied by mise where `dotfiles-mise active` succeeds and by chezmoi elsewhere.
- Browser is Cra, the macOS default. Open links with `rex open URL` and local files with `open FILE`; never launch Google Chrome by name.
- Before editing a config file in `$HOME`, check whether it is managed: `mise dot status --verbose` on a mise machine, `chezmoi managed` elsewhere. Edit managed files in the repo, then run `dotfiles-mise apply` or `chezmoi apply`. Never run `chezmoi apply` on a mise machine: it replaces the links.
- Detect the Ruby version manager before running Ruby commands.
- The `norm` account on norm-open-claw belongs to Norm (Nate's AI agent) — never touch its `~/.claude`.

## AGENTS.md / CLAUDE.md style

- Keep AGENTS.md and CLAUDE.md files short; point to `docs/*.md` to read when relevant instead of inlining everything.
