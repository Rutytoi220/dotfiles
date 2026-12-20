#!/usr/bin/env bash
#
# Super+Alt+P: Full Vaultwarden/rbw menu (search, autofill, copy, edit, add, delete, sync).
#
#   Enter        : Autofill (username + Tab + password) via wtype
#   Ctrl+c       : Copy password to clipboard
#   Ctrl+e       : Edit selected entry's password (preserves notes)
#   Ctrl+n       : Add a new login
#   Delete/Ctrl+d: Delete selected entry (with confirmation)
#   Ctrl+s       : Sync vault
#
set -uo pipefail

export PATH="$HOME/.local/bin:/usr/local/bin:/usr/bin:$PATH"
RBW="$HOME/.local/bin/rbw"
PW_EDITOR="$HOME/.local/bin/rbw-pw-editor"
THEME="$HOME/.config/rofi/menu.rasi"
MODE="${1:-type}"

notify() {
    hyprctl notify "${3:-0}" 3500 "0xFFcba6f7" "${1:-Vaultwarden}" "${2:-}" >/dev/null 2>&1 || true
}

# Unlock if locked (uses pinentry-gnome3)
if ! "$RBW" unlocked >/dev/null 2>&1; then
    "$RBW" unlock >/dev/null 2>&1 || exit 1
fi

prompt_text() {
    local prompt="$1" placeholder="$2" secret="${3:-0}"
    local extra=()
    [[ "$secret" == "1" ]] && extra+=(-password)
    rofi -dmenu "${extra[@]}" -theme "$THEME" \
        -p "$prompt" \
        -kb-row-down "Down" \
        -kb-row-up "Up" \
        -kb-accept-entry "Return,KP_Enter" \
        -kb-cancel "Escape" \
        -theme-str "inputbar { children: [ prompt, entry ]; } entry { placeholder: \"$placeholder\"; } listview { lines: 0; }" \
        2>/dev/null
}

# Load entries (id, label, user)
RAW=$("$RBW" list --raw 2>/dev/null) || { notify "Vaultwarden" "Failed to list entries" 3; exit 1; }
mapfile -t IDS < <(jq -r '.[] | select((.type // "" | ascii_downcase) == "login") | .id' <<< "$RAW")
mapfile -t NAMES < <(jq -r '.[] | select((.type // "" | ascii_downcase) == "login") | (.name // "Unnamed")' <<< "$RAW")
mapfile -t USERS < <(jq -r '.[] | select((.type // "" | ascii_downcase) == "login") | (.user // "")' <<< "$RAW")

pango_esc() {
    local s="${1:-}"
    s="${s//&/&amp;}"
    s="${s//</&lt;}"
    s="${s//>/&gt;}"
    printf '%s' "$s"
}

LABELS=()
for i in "${!IDS[@]}"; do
    esc_name=$(pango_esc "${NAMES[$i]}")
    if [[ -n "${USERS[$i]}" ]]; then
        esc_user=$(pango_esc "${USERS[$i]}")
        LABELS+=("${esc_name}  <span color='#8c92b0'>${esc_user}</span>")
    else
        LABELS+=("${esc_name}")
    fi
done

rc=0
IDX=$(printf '%s\n' "${LABELS[@]}" | rofi -dmenu -i -markup-rows -format i \
    -theme "$THEME" \
    -p "󰌾 Vaultwarden  (Enter user+pw · ^Ret pw · ^c copy · ^e edit · ^n new · Del rm · ^s sync)" \
    -kb-row-down "Down" \
    -kb-row-up "Up,Control+p" \
    -kb-accept-entry "Return,KP_Enter" \
    -kb-cancel "Escape" \
    -kb-remove-char-forward "" \
    -kb-clear-line "" \
    -kb-mode-complete "" \
    -kb-move-end "" \
    -kb-secondary-copy "" \
    -kb-accept-custom "" \
    -kb-custom-1 "Control+e" \
    -kb-custom-2 "Control+n" \
    -kb-custom-3 "Delete,Control+d" \
    -kb-custom-4 "Control+c" \
    -kb-custom-5 "Control+s" \
    -kb-custom-6 "Control+Return" \
    -theme-str 'inputbar { children: [ prompt, entry ]; } entry { placeholder: "Search logins…"; } listview { lines: 10; } window { width: 640px; }' \
    2>/dev/null) || rc=$?

# Ctrl+s: sync vault
if [[ "$rc" -eq 14 ]]; then
    notify "Vaultwarden" "Syncing…"
    "$RBW" sync >/dev/null 2>&1 && notify "Vaultwarden" "Synced!" || notify "Vaultwarden" "Sync failed" 3
    exit 0
fi

# Ctrl+n: add new entry
if [[ "$rc" -eq 11 ]]; then
    NEW_NAME=$(prompt_text "󰌾 Name" "e.g. github.com") || exit 0
    [[ -z "$NEW_NAME" ]] && exit 0
    NEW_USER=$(prompt_text "󰀄 Username" "email or username (optional)") || exit 0
    NEW_URI=$(prompt_text "󰖟 URL" "e.g. https://github.com/login") || exit 0
    NEW_PW=$(prompt_text "󰌾 Password" "Enter password" 1) || exit 0
    [[ -z "$NEW_PW" ]] && exit 0
    cmd=("$RBW" add)
    [[ -n "$NEW_URI" ]] && cmd+=(--uri "$NEW_URI")
    cmd+=("$NEW_NAME")
    [[ -n "$NEW_USER" ]] && cmd+=("$NEW_USER")
    if EDITOR="$PW_EDITOR" VISUAL="$PW_EDITOR" _QB_PW="$NEW_PW" "${cmd[@]}" >/dev/null 2>&1; then
        "$RBW" sync >/dev/null 2>&1 || true
        notify "Vaultwarden" "Added $NEW_NAME"
    else
        notify "Vaultwarden" "Failed to add $NEW_NAME" 3
    fi
    exit 0
fi

[[ -z "$IDX" ]] && exit 0
ID="${IDS[$IDX]}"
NAME="${NAMES[$IDX]}"
USER="${USERS[$IDX]}"

# Ctrl+e: edit password, username, or both
if [[ "$rc" -eq 10 ]]; then
    WHAT=$(printf '%s\n' "Edit password" "Edit username" "Edit both" "Cancel" | rofi -dmenu -format i \
        -theme "$THEME" -p "󰏫 Edit $NAME" -theme-str 'listview { lines: 4; }' 2>/dev/null) || exit 0
    [[ "$WHAT" == "3" || -z "$WHAT" ]] && exit 0

    if [[ "$WHAT" == "0" ]]; then
        NEW_PW=$(prompt_text "󰏫 New password" "$NAME${USER:+ ($USER)}" 1) || exit 0
        [[ -z "$NEW_PW" ]] && exit 0
        if ERR=$(EDITOR="$PW_EDITOR" VISUAL="$PW_EDITOR" _QB_PW="$NEW_PW" "$RBW" edit "$ID" 2>&1); then
            "$RBW" sync >/dev/null 2>&1 || true
            notify "Vaultwarden" "Updated password for $NAME"
        else
            notify "Vaultwarden" "Edit failed: ${ERR:-unknown error}" 3
        fi
        exit 0
    fi

    # Username change (rbw has no in-place username edit, so recreate cleanly & remove old)
    NEW_USER=$(prompt_text "󰀄 New username" "${USER:-enter username}") || exit 0
    [[ -z "$NEW_USER" ]] && exit 0
    if [[ "$WHAT" == "2" ]]; then
        NEW_PW=$(prompt_text "󰏫 New password" "$NAME ($NEW_USER)" 1) || exit 0
        [[ -z "$NEW_PW" ]] && exit 0
    else
        NEW_PW=$("$RBW" get "$ID" 2>/dev/null | head -n 1)
        [[ -z "$NEW_PW" ]] && { notify "Vaultwarden" "Could not read current password" 3; exit 1; }
    fi
    OLD_URI=$(jq -r --arg id "$ID" 'first(.[] | select(.id == $id) | (.uris // [])[0] | if type == "object" then .uri else . end) // empty' <<< "$RAW")
    OLD_FOLDER=$(jq -r --arg id "$ID" 'first(.[] | select(.id == $id) | .folder) // empty' <<< "$RAW")
    cmd=("$RBW" add)
    [[ -n "$OLD_URI" ]] && cmd+=(--uri "$OLD_URI")
    [[ -n "$OLD_FOLDER" ]] && cmd+=(--folder "$OLD_FOLDER")
    cmd+=("$NAME" "$NEW_USER")
    if ERR=$(EDITOR="$PW_EDITOR" VISUAL="$PW_EDITOR" _QB_PW="$NEW_PW" "${cmd[@]}" 2>&1); then
        "$RBW" remove "$ID" >/dev/null 2>&1 || true
        "$RBW" sync >/dev/null 2>&1 || true
        notify "Vaultwarden" "Updated $NAME ($NEW_USER)"
    else
        notify "Vaultwarden" "Update failed: ${ERR:-unknown error}" 3
    fi
    exit 0
fi

# Delete / Ctrl+d: remove entry
if [[ "$rc" -eq 12 ]]; then
    CONF=$(printf '%s\n' "Delete $NAME${USER:+ ($USER)}" "Cancel" | rofi -dmenu -format i \
        -theme "$THEME" -p "󰆴 Confirm delete" -theme-str 'listview { lines: 2; }' 2>/dev/null) || exit 0
    if [[ "$CONF" == "0" ]]; then
        if "$RBW" remove "$ID" >/dev/null 2>&1; then
            "$RBW" sync >/dev/null 2>&1 || true
            notify "Vaultwarden" "Deleted $NAME"
        else
            notify "Vaultwarden" "Failed to delete $NAME" 3
        fi
    fi
    exit 0
fi

# Fetch password for type / copy
PW=$("$RBW" get "$ID" 2>/dev/null | head -n 1)
[[ -z "$PW" ]] && { notify "Vaultwarden" "No password stored for $NAME" 3; exit 1; }

# Ctrl+c OR copy mode: copy to clipboard
if [[ "$rc" -eq 13 || "$MODE" == "copy" ]]; then
    printf '%s' "$PW" | wl-copy
    notify "Vaultwarden" "Copied password for $NAME"
    exit 0
fi

# Ctrl+Return: type password ONLY (for 2-step logins like Google/ChatGPT)
if [[ "$rc" -eq 15 ]]; then
    sleep 0.12
    wtype -- "$PW"
    exit 0
fi

# Default Enter: autofill username + Tab + password via wtype
sleep 0.12
if [[ -n "$USER" ]]; then
    wtype -- "$USER"
    wtype -k Tab
fi
wtype -- "$PW"
