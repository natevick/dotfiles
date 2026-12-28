# Emits a normalized manifest of the shell "contract" — everything that must be
# identical across OSes. Run inside an interactive shell so the full config is
# loaded: zsh -i -c 'source scripts/shell-manifest.zsh'
#
# Deliberately excluded (differ per-OS by design): clipboard aliases
# xcopy/xpaste (pbcopy vs wl-copy vs xclip), PATH.
zmodload zsh/parameter

echo "env:EDITOR=${EDITOR:-MISSING}"

for t in mise starship fzf zoxide jq eza bat fd rg tmux vim; do
  if command -v "$t" >/dev/null 2>&1; then echo "tool:$t=present"; else echo "tool:$t=MISSING"; fi
done

# aliases.zsh defines these as functions when eza/bat exist, else as aliases.
# Newlines are flattened: the manifest is sorted, so an entry must be one line.
for c in ls ll la lt cat; do
  if [[ -n "${aliases[$c]:-}" ]]; then
    echo "command:$c=alias ${aliases[$c]}"
  elif [[ -n "${functions[$c]:-}" ]]; then
    echo "command:$c=function ${${functions[$c]//[$'\n\t']/ }}"
  else
    echo "command:$c=MISSING"
  fi
done

for a in grep zrc tmrc; do
  echo "alias:$a=${aliases[$a]:-MISSING}"
done

echo "env:FZF_DEFAULT_COMMAND=${FZF_DEFAULT_COMMAND:-MISSING}"
echo "env:FZF_CTRL_T_COMMAND=${FZF_CTRL_T_COMMAND:-MISSING}"
echo "env:FZF_CTRL_T_OPTS=${${FZF_CTRL_T_OPTS:+set}:-MISSING}"
echo "env:FZF_ALT_C_OPTS=${${FZF_ALT_C_OPTS:+set}:-MISSING}"

for o in sharehistory histignoredups histignorespace incappendhistory extendedhistory autocd interactivecomments; do
  echo "opt:$o=${options[$o]}"
done

echo "widget:up-line-or-beginning-search=${${widgets[up-line-or-beginning-search]:+set}:-MISSING}"
echo "widget:down-line-or-beginning-search=${${widgets[down-line-or-beginning-search]:+set}:-MISSING}"
