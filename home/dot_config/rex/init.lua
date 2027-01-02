-- tmux (~/.tmux.conf), prefix ctrl+a
rex.bind("ctrl+a>ctrl+a", "pane.send_key", { key = "ctrl+a" })
rex.bind("ctrl+a>h", "pane.focus", { direction = "left" })
rex.bind("ctrl+a>j", "pane.focus", { direction = "down" })
rex.bind("ctrl+a>k", "pane.focus", { direction = "up" })
rex.bind("ctrl+a>l", "pane.focus", { direction = "right" })
rex.bind("ctrl+a>shift+\\", "pane.split", { direction = "right" })
rex.bind("ctrl+a>-", "pane.split", { direction = "down" })

-- ── Migrated from tmux (~/.tmux.conf), prefix ctrl+a ──────────────────────
-- ctrl+a>h/j/k/l and ctrl+a>- (tmux lines 5–8, 10): existing lines 3–6 and 8 above kept, by decision.
-- ctrl+a>shift+\ (tmux line 9) is already bound identically on line 7 above.
-- ctrl+a>ctrl+a prefix passthrough is already on line 2 above.

-- ── Migrated from Ghostty (config.ghostty) ────────────────────────────────
-- No keybind lines in the Ghostty config; nothing to bind.

if rex.plugin then
  rex.plugin{ name = "agents", module = "agents" }
  rex.plugin{ name = "todo", module = "todo" }
  rex.plugin{ name = "doc", module = "doc" }
end
