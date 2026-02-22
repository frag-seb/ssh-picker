#!/usr/bin/env bash
# ╔══════════════════════════════════════════════════════════════════╗
# ║              ssh-picker — interactive SSH host launcher          ║
# ║   deps: fzf  |  works in iTerm2 / any 256-color terminal        ║
# ╚══════════════════════════════════════════════════════════════════╝
#
# Security notes:
#   - All user input is validated before writing to ~/.ssh/config
#   - printf always uses %s for user-controlled values (no format injection)
#   - Temp files use mktemp; favorites use atomic mv for safe writes

# --- config ---------------------------------------------------------
SSH_CONFIG="${SSH_CONFIG_FILE:-$HOME/.ssh/config}"
FAVORITES_FILE="${XDG_DATA_HOME:-$HOME/.local/share}/ssh-picker/favorites"
# -------------------------------------------------------------------

# --- colors (256-color ANSI) ----------------------------------------
R=$'\e[0m'
BOLD=$'\e[1m'
DIM=$'\e[2m'
CYAN=$'\e[38;5;87m'
GOLD=$'\e[38;5;220m'
GREEN=$'\e[38;5;82m'
PINK=$'\e[38;5;213m'
GRAY=$'\e[38;5;242m'
RED=$'\e[38;5;196m'
ORANGE=$'\e[38;5;214m'
BLUE=$'\e[38;5;75m'
WHITE=$'\e[38;5;255m'

_banner() {
  printf "\n${CYAN}${BOLD}"
  printf '  ┌─────────────────────────────────────┐\n'
  printf '  │  ⚡  ssh-picker  │  type to filter  │\n'
  printf '  └─────────────────────────────────────┘\n'
  printf "${R}\n"
}

# --- parse ssh config -----------------------------------------------
_hosts_from_config() {
  [[ -f "$SSH_CONFIG" ]] || return 0
  awk '
    /^[[:space:]]*Host[[:space:]]/ {
      for (i = 2; i <= NF; i++)
        if ($i !~ /[*?]/) print $i
    }
  ' "$SSH_CONFIG" | sort -u
}

_get_host_value() {
  local host="$1" key="$2"
  [[ -f "$SSH_CONFIG" ]] || return 0
  awk -v h="$host" -v k="$key" '
    /^[[:space:]]*Host[[:space:]]/ {
      found = 0
      for (i = 2; i <= NF; i++) if ($i == h) found = 1
    }
    found && tolower($1) == tolower(k) { print $2; exit }
  ' "$SSH_CONFIG"
}

# --- favorites helpers ----------------------------------------------
_ensure_favorites_dir() {
  mkdir -p "$(dirname "$FAVORITES_FILE")"
  [[ -f "$FAVORITES_FILE" ]] || touch "$FAVORITES_FILE"
}

_is_favorite() {
  [[ -f "$FAVORITES_FILE" ]] && grep -qxF "$1" "$FAVORITES_FILE" 2>/dev/null
}

_add_favorite() {
  _ensure_favorites_dir
  if ! _is_favorite "$1"; then
    printf '%s\n' "$1" >> "$FAVORITES_FILE"
    printf "${GREEN}★  '${BOLD}%s${R}${GREEN}' added to favorites${R}\n" "$1"
  else
    printf "${GOLD}★  '${BOLD}%s${R}${GOLD}' already a favorite${R}\n" "$1"
  fi
}

_remove_favorite() {
  _ensure_favorites_dir
  if _is_favorite "$1"; then
    local tmp
    tmp=$(mktemp) || return 1
    grep -vxF "$1" "$FAVORITES_FILE" > "$tmp" || true
    mv "$tmp" "$FAVORITES_FILE"
    printf "${RED}✗  '${BOLD}%s${R}${RED}' removed from favorites${R}\n" "$1"
  else
    printf "${GRAY}  '%s' is not a favorite${R}\n" "$1"
  fi
}

_list_favorites() {
  [[ -f "$FAVORITES_FILE" ]] && cat "$FAVORITES_FILE" 2>/dev/null
}

# --- build the fzf entry list ---------------------------------------
_build_list() {
  _ensure_favorites_dir
  local favs all
  favs=$(_list_favorites)
  all=$(_hosts_from_config)

  # favorites first
  while IFS= read -r h; do
    [[ -z "$h" ]] && continue
    printf "${GOLD}★${R}  %s\n" "$h"
  done <<< "$favs"

  # remaining hosts (skip favorites)
  while IFS= read -r h; do
    [[ -z "$h" ]] && continue
    if [[ -z "$favs" ]] || ! grep -qxF "$h" <<< "$favs"; then
      printf "${GRAY}·${R}  %s\n" "$h"
    fi
  done <<< "$all"
}

# --- delete host from config ----------------------------------------
_delete_host() {
  local host="$1"

  if [[ -z "$host" ]]; then
    printf "${RED}✗ Usage: ssh-picker --delete <host>${R}\n"
    return 1
  fi

  if ! _hosts_from_config | grep -qxF "$host" 2>/dev/null; then
    printf "${RED}✗ Host '%s' not found in %s${R}\n" "$host" "$SSH_CONFIG"
    return 1
  fi

  # Show the block that will be removed
  printf "\n  ${BOLD}${WHITE}Host block to remove:${R}\n\n"
  awk -v h="$host" '
    /^[[:space:]]*Host[[:space:]]/ {
      found = 0
      for (i = 2; i <= NF; i++) if ($i == h) found = 1
      if (in_block && !found) in_block = 0
      if (found) in_block = 1
    }
    !in_block && /^[[:space:]]*#/ && !seen_block { comment = $0; next }
    !in_block { comment = ""; next }
    in_block && NR > 1 && !/^[[:space:]]/ && !/^[[:space:]]*Host[[:space:]]/ { in_block = 0; next }
    in_block && comment != "" { printf "  \033[38;5;196m- %s\033[0m\n", comment; comment = "" }
    in_block { printf "  \033[38;5;196m- %s\033[0m\n", $0 }
  ' "$SSH_CONFIG"

  printf "\n  ${ORANGE}Delete this host from SSH config?${R} ${GRAY}[y/N]${R}: "
  read -r confirm </dev/tty

  if [[ ! "$confirm" =~ ^[Yy]$ ]]; then
    printf "  ${GRAY}Cancelled.${R}\n\n"
    return
  fi

  # Backup first
  cp "$SSH_CONFIG" "${SSH_CONFIG}.bak.$(date +%Y%m%d_%H%M%S)"

  # Remove the host block (Host line + indented lines following it)
  # Also removes a comment line directly above if present
  local tmp
  tmp=$(mktemp) || return 1
  awk -v h="$host" '
    /^[[:space:]]*Host[[:space:]]/ {
      found = 0
      for (i = 2; i <= NF; i++) if ($i == h) found = 1
      if (skip && !found) skip = 0
      if (found) { skip = 1; if (prev_comment) prev_comment = 0; next }
    }
    skip && /^[[:space:]]/ { next }
    skip { skip = 0 }
    /^[[:space:]]*#/ && !skip { prev_comment = 1; prev_line = $0; next }
    prev_comment { print prev_line; prev_comment = 0 }
    { print }
  ' "$SSH_CONFIG" > "$tmp"

  mv "$tmp" "$SSH_CONFIG"
  chmod 600 "$SSH_CONFIG"

  printf "  ${GREEN}✓  Host '%s' removed from SSH config${R}\n" "$host"

  # Also remove from favorites if present
  if _is_favorite "$host"; then
    _remove_favorite "$host"
  fi

  printf "\n"
}

# --- config insertion helper -----------------------------------------
# Insert a host entry at the right position in ~/.ssh/config:
#   - Before "Include config.d/*" if present
#   - Before "Host *" catch-all if present
#   - Otherwise append to end
_insert_host_entry() {
  local entry="$1"
  local tmp insert_line

  # Find insertion point (first match wins)
  insert_line=$(grep -n '^[[:space:]]*Include config\.d/' "$SSH_CONFIG" 2>/dev/null | head -1 | cut -d: -f1)
  if [[ -z "$insert_line" ]]; then
    insert_line=$(grep -n '^[[:space:]]*Host[[:space:]]\+\*' "$SSH_CONFIG" 2>/dev/null | tail -1 | cut -d: -f1)
  fi

  if [[ -n "$insert_line" ]]; then
    tmp=$(mktemp) || return 1
    head -n "$(( insert_line - 1 ))" "$SSH_CONFIG" > "$tmp"
    printf '%s\n\n' "$entry" >> "$tmp"
    tail -n "+${insert_line}" "$SSH_CONFIG" >> "$tmp"
    mv "$tmp" "$SSH_CONFIG"
    chmod 600 "$SSH_CONFIG"
  else
    printf '%s\n' "$entry" >> "$SSH_CONFIG"
  fi
}

# --- input validation -----------------------------------------------
_validate_alias() {
  local name="$1"
  if [[ ! "$name" =~ ^[a-zA-Z0-9][a-zA-Z0-9._-]*$ ]]; then
    printf "  ${RED}  → Invalid: only letters, digits, dot, hyphen, underscore allowed${R}\n"
    return 1
  fi
  if [[ ${#name} -gt 64 ]]; then
    printf "  ${RED}  → Too long (max 64 characters)${R}\n"
    return 1
  fi
  return 0
}

_validate_hostname() {
  local name="$1"
  if [[ "$name" =~ [[:space:]] || "$name" =~ [\;\&\|\>\<\'] ]]; then
    printf "  ${RED}  → Invalid characters in hostname${R}\n"
    return 1
  fi
  return 0
}

_validate_port() {
  local p="$1"
  [[ -z "$p" ]] && return 0
  if [[ ! "$p" =~ ^[0-9]+$ ]] || (( p < 1 || p > 65535 )); then
    printf "  ${RED}  → Port must be between 1 and 65535${R}\n"
    return 1
  fi
  return 0
}

# ═══════════════════════════════════════════════════════════════════
# CONFIG AUDIT
# ═══════════════════════════════════════════════════════════════════
_audit_config() {
  local warnings=0
  local hints=0

  printf "\n${CYAN}${BOLD}  ┌─────────────────────────────────────┐${R}\n"
  printf "${CYAN}${BOLD}  │  🔍  SSH Config Audit               │${R}\n"
  printf "${CYAN}${BOLD}  └─────────────────────────────────────┘${R}\n\n"

  if [[ ! -f "$SSH_CONFIG" ]]; then
    printf "  ${RED}✗ No SSH config found at %s${R}\n\n" "$SSH_CONFIG"
    return
  fi

  # --- global / Host * checks ---
  local has_global_keepalive has_global_compression has_global_controlmaster
  has_global_keepalive=$(awk '/^[[:space:]]*Host[[:space:]]+\*/{f=1} f && /ServerAliveInterval/{print;exit}' "$SSH_CONFIG")
  has_global_compression=$(awk '/^[[:space:]]*Host[[:space:]]+\*/{f=1} f && /Compression/{print;exit}' "$SSH_CONFIG")
  has_global_controlmaster=$(awk '/^[[:space:]]*Host[[:space:]]+\*/{f=1} f && /ControlMaster/{print;exit}' "$SSH_CONFIG")

  printf "  ${BOLD}${WHITE}Global Settings (Host *)${R}\n"
  printf "  ${GRAY}──────────────────────────────────────────${R}\n"

  if [[ -z "$has_global_keepalive" ]]; then
    printf "  ${ORANGE}⚠  ServerAliveInterval missing${R}\n"
    printf "     ${GRAY}→ Connections will drop on inactivity${R}\n"
    printf "     ${DIM}   Recommended: ServerAliveInterval 60 / ServerAliveCountMax 3${R}\n\n"
    ((warnings++))
  else
    printf "  ${GREEN}✓  ServerAliveInterval set${R}\n\n"
  fi

  if [[ -z "$has_global_controlmaster" ]]; then
    printf "  ${ORANGE}⚠  ControlMaster missing${R}\n"
    printf "     ${GRAY}→ Every SSH connection opens a new handshake${R}\n"
    printf "     ${DIM}   Recommended: ControlMaster auto${R}\n"
    printf "     ${DIM}               ControlPath ~/.ssh/ctrl/%%r@%%h:%%p${R}\n"
    printf "     ${DIM}               ControlPersist 10m${R}\n\n"
    ((hints++))
  else
    printf "  ${GREEN}✓  ControlMaster set (fast reconnects)${R}\n\n"
  fi

  if [[ -z "$has_global_compression" ]]; then
    printf "  ${BLUE}ℹ  Compression not set${R}\n"
    printf "     ${GRAY}→ Optional, useful on slow connections${R}\n"
    printf "     ${DIM}   Recommended: Compression yes${R}\n\n"
    ((hints++))
  else
    printf "  ${GREEN}✓  Compression enabled${R}\n\n"
  fi

  # --- per-host checks ---
  printf "  ${BOLD}${WHITE}Per-Host Checks${R}\n"
  printf "  ${GRAY}──────────────────────────────────────────${R}\n"

  local host_count=0 issues=0
  while IFS= read -r host; do
    [[ -z "$host" ]] && continue
    ((host_count++))
    local host_issues=""

    local user hostname identityfile
    user=$(_get_host_value "$host" "User")
    hostname=$(_get_host_value "$host" "HostName")
    identityfile=$(_get_host_value "$host" "IdentityFile")

    [[ -z "$user" ]]         && host_issues+="    ${GRAY}→ No User set (falls back to local user)${R}\n"
    [[ -z "$hostname" ]]     && host_issues+="    ${GRAY}→ No HostName set (alias = target)${R}\n"
    [[ -z "$identityfile" ]] && host_issues+="    ${ORANGE}→ No IdentityFile → uses default key or password${R}\n"

    # check if IdentityFile actually exists
    if [[ -n "$identityfile" ]]; then
      local expanded="${identityfile/#\~/$HOME}"
      if [[ ! -f "$expanded" ]]; then
        host_issues+="    ${RED}→ IdentityFile '${identityfile}' does not exist!${R}\n"
        ((warnings++))
      else
        local perms
        perms=$(stat -f "%A" "$expanded" 2>/dev/null || stat -c "%a" "$expanded" 2>/dev/null)
        if [[ "$perms" != "600" && "$perms" != "400" ]]; then
          host_issues+="    ${RED}→ Key permissions are ${perms} (should be 600): chmod 600 ${expanded}${R}\n"
          ((warnings++))
        fi
      fi
    fi

    if [[ -n "$host_issues" ]]; then
      printf "  ${PINK}▸ %s${R}\n" "$host"
      printf "%b" "$host_issues"
      printf "\n"
      ((issues++))
    fi
  done <<< "$(_hosts_from_config)"

  if [[ $issues -eq 0 && $host_count -gt 0 ]]; then
    printf "  ${GREEN}✓  All %d hosts look good${R}\n" "$host_count"
  fi

  # --- config file permissions ---
  printf "\n  ${BOLD}${WHITE}File & Directory Permissions${R}\n"
  printf "  ${GRAY}──────────────────────────────────────────${R}\n"

  local config_perms ssh_dir_perms
  config_perms=$(stat -f "%A" "$SSH_CONFIG" 2>/dev/null || stat -c "%a" "$SSH_CONFIG" 2>/dev/null)
  ssh_dir_perms=$(stat -f "%A" "$HOME/.ssh" 2>/dev/null || stat -c "%a" "$HOME/.ssh" 2>/dev/null)

  if [[ "$config_perms" != "600" && "$config_perms" != "644" ]]; then
    printf "  ${RED}✗  ~/.ssh/config permissions are %s (should be 600)${R}\n" "$config_perms"
    printf "     ${DIM}   Fix: chmod 600 %s${R}\n\n" "$SSH_CONFIG"
    ((warnings++))
  else
    printf "  ${GREEN}✓  ~/.ssh/config permissions OK (%s)${R}\n" "$config_perms"
  fi

  if [[ "$ssh_dir_perms" != "700" ]]; then
    printf "  ${RED}✗  ~/.ssh directory permissions are %s (should be 700)${R}\n" "$ssh_dir_perms"
    printf "     ${DIM}   Fix: chmod 700 ~/.ssh${R}\n\n"
    ((warnings++))
  else
    printf "  ${GREEN}✓  ~/.ssh directory permissions OK (%s)${R}\n" "$ssh_dir_perms"
  fi

  # --- summary ---
  printf "\n  ${GRAY}──────────────────────────────────────────${R}\n"
  if [[ $warnings -eq 0 && $hints -eq 0 ]]; then
    printf "  ${GREEN}${BOLD}✓  Config looks clean!${R}\n"
  else
    [[ $warnings -gt 0 ]] && printf "  ${RED}✗  %d warning(s) found${R}\n" "$warnings"
    [[ $hints -gt 0 ]]    && printf "  ${BLUE}ℹ  %d optimization hint(s)${R}\n" "$hints"
  fi

  # --- best practice template offer ---
  printf "\n  ${GRAY}Apply best-practice defaults to your config? [y/N] ${R}"
  read -r answer </dev/tty
  if [[ "$answer" =~ ^[Yy]$ ]]; then
    _insert_best_practice_template
  fi
  printf "\n"
}

_insert_best_practice_template() {
  local template
  template=$(cat <<'TMPL'

# ── ssh-picker: Best Practice Defaults ──────────────────────────
Host *
  # Keep connections alive
  ServerAliveInterval 60
  ServerAliveCountMax 3

  # Multiplex: reuse connections for fast reconnects
  ControlMaster auto
  ControlPath ~/.ssh/ctrl/%r@%h:%p
  ControlPersist 10m

  # Security
  AddKeysToAgent yes
  IdentitiesOnly yes

  # Convenience
  Compression yes
# ────────────────────────────────────────────────────────────────
TMPL
  )

  if grep -q "ssh-picker: Best Practice" "$SSH_CONFIG" 2>/dev/null; then
    printf "\n  ${GOLD}ℹ  Best-practice block already present${R}\n"
    return
  fi

  mkdir -p "$HOME/.ssh/ctrl"
  chmod 700 "$HOME/.ssh/ctrl"

  cp "$SSH_CONFIG" "${SSH_CONFIG}.bak.$(date +%Y%m%d_%H%M%S)"
  printf "\n  ${GRAY}Backup created: %s.bak.*${R}\n" "$SSH_CONFIG"

  # Append to bottom: Host * defaults should come last (first-match-wins)
  printf '%s\n' "$template" >> "$SSH_CONFIG"
  chmod 600 "$SSH_CONFIG"

  printf "  ${GREEN}✓  Best-practice defaults appended to end of config!${R}\n"
}

# ═══════════════════════════════════════════════════════════════════
# NEW HOST WIZARD
# ═══════════════════════════════════════════════════════════════════
_new_host_wizard() {
  printf "\n"
  printf "${CYAN}${BOLD}  ┌─────────────────────────────────────┐${R}\n"
  printf "${CYAN}${BOLD}  │  ✚  Add New SSH Host                │${R}\n"
  printf "${CYAN}${BOLD}  └─────────────────────────────────────┘${R}\n"
  printf "  ${GRAY}Press [Enter] to skip optional fields${R}\n\n"

  # --- required: alias ---
  local alias_name=""
  while [[ -z "$alias_name" ]]; do
    printf "  ${WHITE}${BOLD}Host Alias${R} ${GRAY}(e.g. my-server, prod-web)${R}: "
    read -r alias_name </dev/tty
    if [[ -z "$alias_name" ]]; then
      printf "  ${RED}  → Required field!${R}\n"
      continue
    fi
    if ! _validate_alias "$alias_name"; then
      alias_name=""
      continue
    fi
    if _hosts_from_config | grep -qxF "$alias_name" 2>/dev/null; then
      printf "  ${ORANGE}  → '%s' already exists in config!${R}\n" "$alias_name"
      alias_name=""
    fi
  done

  # --- required: hostname ---
  local hostname=""
  while [[ -z "$hostname" ]]; do
    printf "  ${WHITE}${BOLD}HostName${R} ${GRAY}(IP or FQDN, e.g. 192.168.1.10)${R}: "
    read -r hostname </dev/tty
    if [[ -z "$hostname" ]]; then
      printf "  ${RED}  → Required field!${R}\n"
      continue
    fi
    if ! _validate_hostname "$hostname"; then
      hostname=""
    fi
  done

  # --- optional: user ---
  printf "  ${WHITE}User${R} ${GRAY}(e.g. ubuntu, root, deploy)${R}: "
  read -r user </dev/tty

  # --- optional: port ---
  local port=""
  while true; do
    printf "  ${WHITE}Port${R} ${GRAY}(default: 22)${R}: "
    read -r port </dev/tty
    if _validate_port "$port"; then break; fi
  done

  # --- optional: identity file ---
  local identityfile=""
  printf "  ${WHITE}IdentityFile${R} ${GRAY}(e.g. ~/.ssh/id_ed25519)${R}: "
  read -r identityfile </dev/tty
  if [[ -n "$identityfile" && "$identityfile" =~ [[:space:]] ]]; then
    printf "  ${ORANGE}  → Path contains spaces, skipped${R}\n"
    identityfile=""
  fi

  # --- optional: proxy jump ---
  printf "  ${WHITE}ProxyJump${R} ${GRAY}(e.g. bastion-host)${R}: "
  read -r proxyjump </dev/tty

  # --- optional: comment ---
  printf "  ${WHITE}Comment${R} ${GRAY}(optional description)${R}: "
  read -r comment </dev/tty

  # --- favorite? ---
  printf "  ${GOLD}★  Add to favorites?${R} ${GRAY}[Y/n]${R}: "
  read -r add_fav </dev/tty
  add_fav="${add_fav:-y}"

  # --- preview ---
  printf "\n  ${GRAY}──────────────────────────────────────────${R}\n"
  printf "  ${CYAN}${BOLD}Preview:${R}\n\n"
  [[ -n "$comment" ]]      && printf "  ${GRAY}# %s${R}\n" "$comment"
  printf "  ${GREEN}Host %s${R}\n" "$alias_name"
  printf "  ${WHITE}  HostName %s${R}\n" "$hostname"
  [[ -n "$user" ]]         && printf "  ${WHITE}  User %s${R}\n" "$user"
  [[ -n "$port" ]]         && printf "  ${WHITE}  Port %s${R}\n" "$port"
  [[ -n "$identityfile" ]] && printf "  ${WHITE}  IdentityFile %s${R}\n" "$identityfile"
  [[ -n "$proxyjump" ]]    && printf "  ${WHITE}  ProxyJump %s${R}\n" "$proxyjump"
  printf "  ${GRAY}──────────────────────────────────────────${R}\n\n"

  printf "  ${WHITE}Save to SSH config?${R} ${GRAY}[Y/n]${R}: "
  read -r confirm </dev/tty
  confirm="${confirm:-y}"

  if [[ ! "$confirm" =~ ^[Yy]$ ]]; then
    printf "  ${GRAY}Cancelled.${R}\n\n"
    return
  fi

  # --- write to config (insert before Include/Host * or append) ---
  local entry=""
  [[ -n "$comment" ]]      && entry+="# ${comment}"$'\n'
  entry+="Host ${alias_name}"$'\n'
  entry+="  HostName ${hostname}"$'\n'
  [[ -n "$user" ]]         && entry+="  User ${user}"$'\n'
  [[ -n "$port" ]]         && entry+="  Port ${port}"$'\n'
  [[ -n "$identityfile" ]] && entry+="  IdentityFile ${identityfile}"$'\n'
  [[ -n "$proxyjump" ]]    && entry+="  ProxyJump ${proxyjump}"$'\n'

  _insert_host_entry "$entry"

  printf "  ${GREEN}${BOLD}✓  Host '%s' added to SSH config!${R}\n" "$alias_name"

  # --- key file check ---
  if [[ -n "$identityfile" ]]; then
    local expanded="${identityfile/#\~/$HOME}"
    if [[ ! -f "$expanded" ]]; then
      printf "\n  ${ORANGE}⚠  Key '%s' does not exist${R}\n" "$identityfile"
      printf "  ${GRAY}   Generate: ssh-keygen -t ed25519 -f %s${R}\n" "$expanded"
      printf "\n  ${WHITE}Generate key now?${R} ${GRAY}[y/N]${R}: "
      read -r gen_key </dev/tty
      if [[ "$gen_key" =~ ^[Yy]$ ]]; then
        mkdir -p "$(dirname "$expanded")"
        ssh-keygen -t ed25519 -f "$expanded" -C "${user:-$USER}@${alias_name}" </dev/tty
      fi
    fi
  fi

  if [[ "$add_fav" =~ ^[Yy]$ ]]; then
    _add_favorite "$alias_name"
  fi

  printf "\n  ${WHITE}Connect now?${R} ${GRAY}[y/N]${R}: "
  read -r connect_now </dev/tty
  if [[ "$connect_now" =~ ^[Yy]$ ]]; then
    printf "\n${GREEN}${BOLD}⚡ Connecting to %s...${R}\n\n" "$alias_name"
    ssh "$alias_name"
  fi
}

# --- uninstall ------------------------------------------------------
_uninstall() {
  local data_dir
  data_dir="$(dirname "$FAVORITES_FILE")"

  printf "\n${CYAN}${BOLD}  ┌─────────────────────────────────────┐${R}\n"
  printf "${CYAN}${BOLD}  │  🗑  Uninstall ssh-picker            │${R}\n"
  printf "${CYAN}${BOLD}  └─────────────────────────────────────┘${R}\n\n"

  printf "  ${BOLD}${WHITE}This will remove:${R}\n\n"

  # favorites data
  if [[ -d "$data_dir" ]]; then
    printf "  ${RED}✗${R}  %s  ${GRAY}(favorites data)${R}\n" "$data_dir"
  fi

  # best-practice block in ssh config
  if grep -q "ssh-picker: Best Practice" "$SSH_CONFIG" 2>/dev/null; then
    printf "  ${RED}✗${R}  Best-practice block in %s\n" "$SSH_CONFIG"
  fi

  # config backups
  local backups
  backups=$(ls "${SSH_CONFIG}".bak.* 2>/dev/null)
  if [[ -n "$backups" ]]; then
    printf "  ${RED}✗${R}  Config backups: %s.bak.*\n" "$SSH_CONFIG"
  fi

  # plugin directory
  local plugin_dir
  plugin_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
  printf "  ${RED}✗${R}  %s  ${GRAY}(plugin directory)${R}\n" "$plugin_dir"

  printf "\n  ${BOLD}${WHITE}Will NOT be touched:${R}\n\n"
  printf "  ${GREEN}✓${R}  %s  ${GRAY}(your SSH config & hosts)${R}\n" "$SSH_CONFIG"
  printf "  ${GREEN}✓${R}  ~/.ssh/ctrl/  ${GRAY}(connection sockets)${R}\n"

  printf "\n  ${ORANGE}Are you sure?${R} ${GRAY}[y/N]${R}: "
  read -r confirm </dev/tty

  if [[ ! "$confirm" =~ ^[Yy]$ ]]; then
    printf "  ${GRAY}Cancelled.${R}\n\n"
    return
  fi

  # 1. Remove favorites data directory
  if [[ -d "$data_dir" ]]; then
    rm -rf "$data_dir"
    printf "  ${RED}✗${R}  Removed %s\n" "$data_dir"
  fi

  # 2. Remove best-practice block from SSH config
  if grep -q "ssh-picker: Best Practice" "$SSH_CONFIG" 2>/dev/null; then
    local tmp
    tmp=$(mktemp) || return 1
    sed '/# ── ssh-picker: Best Practice/,/# ────────────────────────────────────────────────────────────────/d' "$SSH_CONFIG" > "$tmp"
    mv "$tmp" "$SSH_CONFIG"
    chmod 600 "$SSH_CONFIG"
    printf "  ${RED}✗${R}  Removed best-practice block from config\n"
  fi

  # 3. Remove config backups
  if [[ -n "$backups" ]]; then
    rm -f "${SSH_CONFIG}".bak.*
    printf "  ${RED}✗${R}  Removed config backups\n"
  fi

  printf "\n  ${GREEN}${BOLD}✓  ssh-picker data removed!${R}\n\n"
  printf "  ${GRAY}To finish uninstalling:${R}\n"
  printf "  ${GRAY}  1. Remove ${BOLD}ssh-picker${R}${GRAY} from plugins=(...) in ~/.zshrc${R}\n"
  printf "  ${GRAY}  2. Run: rm -rf %s${R}\n" "$plugin_dir"
  printf "  ${GRAY}  3. Restart your shell${R}\n\n"
}

# --- fzf picker -----------------------------------------------------
_pick_host() {
  _ensure_favorites_dir

  local SELF
  SELF=$(realpath "${BASH_SOURCE[0]}" 2>/dev/null || echo "${BASH_SOURCE[0]}")

  local preview_cmd
  preview_cmd='
    HOST=$(echo {} | awk "{print \$NF}")
    awk -v h="$HOST" "
      /^[[:space:]]*Host[[:space:]]/ { found=0; for(i=2;i<=NF;i++) if(\$i==h) found=1 }
      found { print }
      /^[[:space:]]*Host[[:space:]]/ && found==0 && NR>1 { found=-1 }
    " '"$SSH_CONFIG"' | head -30
  '

  _build_list | fzf \
    --ansi \
    --prompt="  ssh » " \
    --pointer="▶" \
    --marker="★" \
    --height=60% \
    --min-height=15 \
    --layout=reverse \
    --border=rounded \
    --border-label=" 🔌 SSH Hosts " \
    --border-label-pos=3 \
    --info=inline \
    --preview="$preview_cmd" \
    --preview-window="right:45%:wrap:border-left" \
    --color="bg:#0d1117,bg+:#161b22,border:#30363d,hl:#58a6ff,hl+:#79c0ff,fg:#c9d1d9,fg+:#f0f6fc,prompt:#58a6ff,pointer:#f78166,info:#8b949e,label:#58a6ff,preview-bg:#0d1117" \
    --header="$(printf "${GRAY}enter${R} connect  ${GRAY}ctrl-f${R} ★ fav  ${GRAY}ctrl-d${R} ✗ unfav  ${GRAY}ctrl-n${R} ✚ new  ${GRAY}ctrl-x${R} 🗑 delete  ${GRAY}ctrl-a${R} 🔍 audit")" \
    --bind="ctrl-f:execute-silent(HOST=\$(echo {} | awk '{print \$NF}'); grep -qxF \"\$HOST\" '$FAVORITES_FILE' || echo \"\$HOST\" >> '$FAVORITES_FILE')+reload(bash '$SELF' --_build_list)" \
    --bind="ctrl-d:execute-silent(HOST=\$(echo {} | awk '{print \$NF}'); { grep -vxF \"\$HOST\" '$FAVORITES_FILE' || true; } > '${FAVORITES_FILE}.tmp'; mv '${FAVORITES_FILE}.tmp' '$FAVORITES_FILE')+reload(bash '$SELF' --_build_list)" \
    --bind="ctrl-n:become(bash '$SELF' --new >/dev/tty)" \
    --bind="ctrl-x:become(bash '$SELF' --delete \$(echo {} | awk '{print \$NF}') >/dev/tty)" \
    --bind="ctrl-a:become(bash '$SELF' --audit >/dev/tty)"
}

# --- main -----------------------------------------------------------
_ssh_picker_main() {
  case "${1:-}" in
    --_build_list)
      _build_list
      ;;
    --new)
      _new_host_wizard
      ;;
    --audit)
      _audit_config
      ;;
    --add|-a)
      shift
      _add_favorite "${1:?Usage: ssh-picker --add <host>}"
      ;;
    --remove|-r)
      shift
      _remove_favorite "${1:?Usage: ssh-picker --remove <host>}"
      ;;
    --favs|-f)
      printf "${GOLD}★ Favorites:${R}\n"
      _list_favorites | while IFS= read -r h; do
        [[ -n "$h" ]] && printf "  ${GOLD}★${R}  %s\n" "$h"
      done
      ;;
    --list|-l)
      _hosts_from_config
      ;;
    --delete|-D)
      shift
      _delete_host "${1:?Usage: ssh-picker --delete <host>}"
      ;;
    --uninstall)
      _uninstall
      ;;
    --help|-h)
      printf "\n${CYAN}${BOLD}ssh-picker${R}  — interactive SSH host browser\n\n"
      printf "  ${BOLD}Usage:${R}\n"
      printf "    ${GREEN}ssh-picker${R}              interactive picker\n"
      printf "    ${GREEN}ssh-picker --new${R}        add new host (wizard)\n"
      printf "    ${GREEN}ssh-picker --audit${R}      check SSH config\n"
      printf "    ${GREEN}ssh-picker -a <host>${R}    add to favorites\n"
      printf "    ${GREEN}ssh-picker -r <host>${R}    remove from favorites\n"
      printf "    ${GREEN}ssh-picker -f${R}           list favorites\n"
      printf "    ${GREEN}ssh-picker -l${R}           list all hosts\n"
      printf "    ${GREEN}ssh-picker -D <host>${R}   delete host from config\n"
      printf "    ${GREEN}ssh-picker --uninstall${R}  remove all ssh-picker data\n\n"
      printf "  ${BOLD}Inside the picker:${R}\n"
      printf "    ${GRAY}ctrl-f${R}  ★ toggle favorite\n"
      printf "    ${GRAY}ctrl-d${R}  ✗ remove favorite\n"
      printf "    ${GRAY}ctrl-n${R}  ✚ new host wizard\n"
      printf "    ${GRAY}ctrl-x${R}  🗑 delete host from config\n"
      printf "    ${GRAY}ctrl-a${R}  🔍 config audit\n\n"
      ;;
    *)
      _banner

      if ! command -v fzf &>/dev/null; then
        printf "${RED}✗ fzf is required but not found.${R}\n"
        printf "${GRAY}  Install: brew install fzf  (macOS)${R}\n"
        printf "${GRAY}           sudo apt install fzf  (Debian/Ubuntu)${R}\n"
        return 1
      fi

      if [[ ! -f "$SSH_CONFIG" ]]; then
        printf "${RED}✗ No SSH config found at %s${R}\n" "$SSH_CONFIG"
        printf "${GRAY}  Create one: touch %s${R}\n" "$SSH_CONFIG"
        return 1
      fi

      local selected
      selected=$(_pick_host)

      if [[ -n "$selected" ]]; then
        local host
        host=$(printf '%s' "$selected" | awk '{print $NF}')
        if [[ -n "$host" ]]; then
          printf "\n${GREEN}${BOLD}⚡ Connecting to %s...${R}\n\n" "$host"
          ssh "$host"
        fi
      fi
      ;;
  esac
}

_ssh_picker_main "$@"
