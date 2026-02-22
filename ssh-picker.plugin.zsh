# ─────────────────────────────────────────────────────────────────
# ssh-picker — interactive SSH host launcher for oh-my-zsh
# https://github.com/frag-seb/ssh-picker
# ─────────────────────────────────────────────────────────────────

# Resolve plugin directory (works regardless of symlinks)
typeset -g SSH_PICKER_DIR="${0:A:h}"
typeset -g SSH_PICKER_SCRIPT="${SSH_PICKER_DIR}/ssh-picker.sh"

# --- aliases --------------------------------------------------------
alias sshp='bash "$SSH_PICKER_SCRIPT"'
alias sshfavs='bash "$SSH_PICKER_SCRIPT" --favs'
alias sshadd='bash "$SSH_PICKER_SCRIPT" --add'
alias sshrm='bash "$SSH_PICKER_SCRIPT" --remove'
alias sshnew='bash "$SSH_PICKER_SCRIPT" --new'
alias sshaudit='bash "$SSH_PICKER_SCRIPT" --audit'
alias sshdelete='bash "$SSH_PICKER_SCRIPT" --delete'
alias sshuninstall='bash "$SSH_PICKER_SCRIPT" --uninstall'

# --- keybinding (configurable via zstyle) ---------------------------
# Disable: zstyle ':omz:plugins:ssh-picker' keybinding 'none'
# Custom:  zstyle ':omz:plugins:ssh-picker' keybinding '^o'
typeset -g _ssh_picker_key
zstyle -s ':omz:plugins:ssh-picker' keybinding _ssh_picker_key || _ssh_picker_key='^s'

if [[ "$_ssh_picker_key" != "none" ]]; then
  bindkey -s "$_ssh_picker_key" 'sshp\n'
fi

unset _ssh_picker_key
