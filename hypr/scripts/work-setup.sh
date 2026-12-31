#!/usr/bin/env bash
#
# Meta+W: Fast 3-monitor (or 2-monitor) work layout launcher.
# Matches monitors by connector name so swapping HDMI-A-1 won't break it.
#
#   3 monitors (HDMI-A-1 + DP-1 + eDP-1):
#     - eDP-1    : sw-tui (left), discordo (right-top), stoat-tui (right-bottom)
#     - HDMI-A-1 : qutebrowser on "Work" workspace (Gemini, ChatGPT, SwingMusic, Monkeytype, Chess, GitHub)
#     - DP-1     : qutebrowser on "Main" workspace (YouTube, SwingMusic, ChatGPT, Gemini),
#                  agy ChienGPT (right-top), ChienGPT shell (right-bottom)
#
#   2 monitors (DP-1 + eDP-1, no HDMI-A-1):
#     - DP-1     : qutebrowser on "Main" workspace (YouTube, SwingMusic, ChatGPT, Gemini),
#                  agy ChienGPT (right-top), ChienGPT shell (right-bottom)
#
set -uo pipefail

notify() {
    hyprctl notify 0 3000 "0xFFcba6f7" "${1:-Workspace}" "${2:-}" >/dev/null 2>&1 || true
}

focus_mon_ws() {
    local mon="$1" ws="$2"
    hyprctl dispatch "hl.dsp.focus({ monitor = '$mon' })" >/dev/null 2>&1
    hyprctl dispatch "hl.dsp.focus({ workspace = $ws })" >/dev/null 2>&1
}

get_mon_ws() {
    hyprctl -j monitors 2>/dev/null | jq -r --arg m "$1" '.[] | select(.name == $m) | .activeWorkspace.id // empty'
}

has_class_on_ws() {
    local cls="$1" ws="$2"
    hyprctl -j clients 2>/dev/null | jq -e --arg c "$cls" --argjson w "$ws" \
        'any(.[]; .workspace.id == $w and (.class == $c or .initialClass == $c))' >/dev/null 2>&1
}

count_qb_on_ws() {
    local ws="$1"
    hyprctl -j clients 2>/dev/null | jq --argjson w "$ws" \
        '[.[] | select(.workspace.id == $w and ((.class + .initialClass) | ascii_downcase | contains("qutebrowser")))] | length'
}

count_qb_total() {
    hyprctl -j clients 2>/dev/null | jq \
        '[.[] | select((.class + .initialClass) | ascii_downcase | contains("qutebrowser"))] | length'
}

wait_for_qb_total() {
    local want="$1" max_tries="${2:-45}" i=0
    while (( i < max_tries )); do
        local cur
        cur=$(count_qb_total)
        [[ "${cur:-0}" -ge "$want" ]] && return 0
        sleep 0.1
        ((i++))
    done
    return 1
}

wait_for_qb_count() {
    local ws="$1" want="$2" max_tries="${3:-35}" i=0
    while (( i < max_tries )); do
        local cur
        cur=$(count_qb_on_ws "$ws")
        [[ "${cur:-0}" -ge "$want" ]] && return 0
        sleep 0.08
        ((i++))
    done
    return 1
}

move_addr_to_ws() {
    local addr="$1" ws="$2"
    [[ -z "$addr" || -z "$ws" ]] && return 0
    local cur_ws
    cur_ws=$(hyprctl -j clients 2>/dev/null | jq -r --arg a "$addr" 'first(.[] | select(.address == $a) | .workspace.id) // empty')
    if [[ "$cur_ws" != "$ws" ]]; then
        hyprctl dispatch "hl.dsp.focus({ window = 'address:$addr' })" >/dev/null 2>&1
        hyprctl dispatch "hl.dsp.window.move({ workspace = $ws })" >/dev/null 2>&1
    fi
}

WS_HDMI=$(get_mon_ws "HDMI-A-1")
WS_DP=$(get_mon_ws "DP-1")
WS_EDP=$(get_mon_ws "eDP-1")

if [[ -z "$WS_DP" || -z "$WS_EDP" ]]; then
    notify "Work Setup" "Needs at least DP-1 and eDP-1 connected"
    exit 1
fi

SHARED_QM="$HOME/.config/qutebrowser/quickmarks"
SHARED_GM="$HOME/.config/qutebrowser/greasemonkey"
CHIEN_DIR="$HOME/Documents/ChienGPT"
QB_BASE="$HOME/.local/share/qutebrowser-work"
AUTOSAVE="$QB_BASE/data/sessions/_autosave.yml"
[[ -f "$HOME/.config/shell/local.env" ]] && source "$HOME/.config/shell/local.env"
SWINGMUSIC_URL="${SWINGMUSIC_URL:-https://music.example.invalid/}"

mkdir -p "$QB_BASE/config" "$QB_BASE/data/sessions" "$QB_BASE/cache"
ln -sfn "$SHARED_QM" "$QB_BASE/config/quickmarks"
ln -sfn "$SHARED_GM" "$QB_BASE/data/greasemonkey"

qb_is_running() {
    pgrep -f "qutebrowser.*qutebrowser-work" >/dev/null 2>&1
}

find_class_addr_on_ws() {
    local cls="$1" ws="$2"
    hyprctl -j clients 2>/dev/null | jq -r --arg c "$cls" --argjson w "$ws" \
        'first(.[] | select(.workspace.id == $w and (.class == $c or .initialClass == $c)) | .address) // empty'
}

all_class_addrs() {
    local cls="$1"
    hyprctl -j clients 2>/dev/null | jq -r --arg c "$cls" \
        '.[] | select(.class == $c or .initialClass == $c) | .address'
}

launch_term_on_mon() {
    local mon="$1" ws="$2" cls="$3"; shift 3
    if has_class_on_ws "$cls" "$ws"; then
        return 0
    fi
    local before_addrs
    before_addrs=$(all_class_addrs "$cls")
    focus_mon_ws "$mon" "$ws"
    setsid -f kitty --class "$cls" "$@" >/dev/null 2>&1
    local i=0 new_addr=""
    while (( i < 30 )); do
        while IFS= read -r a; do
            [[ -z "$a" ]] && continue
            if ! grep -Fxq -- "$a" <<< "$before_addrs"; then
                new_addr="$a"
                break
            fi
        done < <(all_class_addrs "$cls")
        if [[ -n "$new_addr" ]]; then
            move_addr_to_ws "$new_addr" "$ws"
            return 0
        fi
        sleep 0.08
        ((i++))
    done
}

prepare_qb_session() {
    local mode="$1" # "3mon" or "2mon"
    SWINGMUSIC_URL="$SWINGMUSIC_URL" AUTOSAVE_PATH="$AUTOSAVE" LAYOUT_MODE="$mode" python3 - <<'PY'
import os
import urllib.parse
import yaml

path = os.environ["AUTOSAVE_PATH"]
swing_url = os.environ["SWINGMUSIC_URL"]
mode = os.environ["LAYOUT_MODE"]

def host_of(url: str) -> str:
    try:
        return urllib.parse.urlparse(url).netloc.lower()
    except Exception:
        return ""

existing_windows = []
if os.path.isfile(path):
    try:
        with open(path, encoding="utf-8") as f:
            data = yaml.safe_load(f) or {}
        existing_windows = data.get("windows") or []
    except Exception:
        existing_windows = []

# Harvest best saved tab for each known site (preserving video/timecode/subpath)
saved_by_key = {}
saved_yt_tab = None
for w in existing_windows:
    for t in w.get("tabs") or []:
        hist = t.get("history") or []
        if not hist:
            continue
        cur = next((h for h in hist if h.get("active")), hist[-1])
        url = cur.get("url") or ""
        h = host_of(url)
        if "youtube.com" in h:
            if saved_yt_tab is None or "/watch" in url or "/shorts/" in url:
                saved_yt_tab = t
        elif "gemini.google.com" in h and "gemini" not in saved_by_key:
            saved_by_key["gemini"] = t
        elif "chatgpt.com" in h and "chatgpt" not in saved_by_key:
            saved_by_key["chatgpt"] = t
        elif ("swing" in h or h == host_of(swing_url)) and "swing" not in saved_by_key:
            saved_by_key["swing"] = t
        elif "monkeytype.com" in h and "monkeytype" not in saved_by_key:
            saved_by_key["monkeytype"] = t
        elif "chess.com" in h and "chess" not in saved_by_key:
            saved_by_key["chess"] = t
        elif "github.com" in h and "github" not in saved_by_key:
            saved_by_key["github"] = t

def make_tab(url: str, title: str, ws: str, source_tab=None, active: bool = False):
    if source_tab:
        hist = []
        for item in source_tab.get("history") or []:
            it = dict(item)
            it["workspace"] = ws
            it["pinned"] = False
            hist.append(it)
        if not hist:
            hist = [{"active": True, "pinned": False, "title": title, "url": url, "workspace": ws, "zoom": 1.0}]
    else:
        hist = [{"active": True, "pinned": False, "title": title, "url": url, "workspace": ws, "zoom": 1.0}]
    tab = {"history": hist}
    if active:
        tab["active"] = True
    return tab

icons = {"Main": "🏠", "Work": "💼"}
work_tabs = [
    make_tab("https://gemini.google.com/app", "Google Gemini", "Work", saved_by_key.get("gemini"), active=True),
    make_tab("https://chatgpt.com/", "ChatGPT", "Work", saved_by_key.get("chatgpt")),
    make_tab(swing_url, "Swing Music", "Work", saved_by_key.get("swing")),
    make_tab("https://monkeytype.com/", "Monkeytype", "Work", saved_by_key.get("monkeytype")),
    make_tab("https://www.chess.com/", "Chess.com", "Work", saved_by_key.get("chess")),
    make_tab("https://github.com/", "GitHub", "Work", saved_by_key.get("github")),
]
main_tabs = [
    make_tab("https://www.youtube.com/", "YouTube", "Main", saved_yt_tab, active=True),
    make_tab(swing_url, "Swing Music", "Main", saved_by_key.get("swing")),
    make_tab("https://chatgpt.com/", "ChatGPT", "Main", saved_by_key.get("chatgpt")),
    make_tab("https://gemini.google.com/app", "Google Gemini", "Main", saved_by_key.get("gemini")),
]

# Reuse saved window geometry if available
geom_work = existing_windows[0].get("geometry") if len(existing_windows) >= 1 else b""
geom_main = existing_windows[1].get("geometry") if len(existing_windows) >= 2 else geom_work

windows = []
if mode == "3mon":
    windows.append({
        "active": True,
        "workspaces": ["Main", "Work"],
        "active_workspace": "Work",
        "workspace_icons": icons,
        "geometry": geom_work,
        "tabs": work_tabs,
    })
    windows.append({
        "active": False,
        "workspaces": ["Main", "Work"],
        "active_workspace": "Main",
        "workspace_icons": icons,
        "geometry": geom_main,
        "tabs": main_tabs,
    })
else:
    # Single window holds both Main and Work tabs so switching workspaces shows everything
    work_tabs_bg = [dict(t) for t in work_tabs]
    for t in work_tabs_bg:
        t.pop("active", None)
    windows.append({
        "active": True,
        "workspaces": ["Main", "Work"],
        "active_workspace": "Main",
        "workspace_icons": icons,
        "geometry": geom_main,
        "tabs": main_tabs + work_tabs_bg,
    })

os.makedirs(os.path.dirname(path), exist_ok=True)
tmp = path + ".tmp"
with open(tmp, "w", encoding="utf-8") as f:
    yaml.safe_dump({"windows": windows}, f, allow_unicode=True, sort_keys=False)
os.replace(tmp, path)
PY
}

place_restored_qb_windows() {
    local ws_hdmi="$1" ws_dp="$2"
    local clients
    clients=$(hyprctl -j clients 2>/dev/null)
    local yt_addr other_addr
    yt_addr=$(jq -r 'first(.[] | select(((.class + .initialClass) | ascii_downcase | contains("qutebrowser")) and ((.title // "") | ascii_downcase | contains("youtube"))) | .address) // empty' <<< "$clients")
    other_addr=$(jq -r --arg yt "$yt_addr" 'first(.[] | select(((.class + .initialClass) | ascii_downcase | contains("qutebrowser")) and .address != $yt) | .address) // empty' <<< "$clients")
    if [[ -n "$ws_hdmi" && -n "$other_addr" ]]; then
        move_addr_to_ws "$other_addr" "$ws_hdmi"
    fi
    if [[ -n "$ws_dp" && -n "$yt_addr" ]]; then
        move_addr_to_ws "$yt_addr" "$ws_dp"
    fi
}

setup_dp_terms() {
    local ws="$1"
    launch_term_on_mon "DP-1" "$ws" "ws-chien-agy" --directory "$CHIEN_DIR" \
        -e bash -lc 'agy --conversation=ada1bae1-66b2-4be1-87fe-97c7115d2b91; exec bash'
    local agy_addr
    agy_addr=$(find_class_addr_on_ws "ws-chien-agy" "$ws")
    [[ -n "$agy_addr" ]] && hyprctl dispatch "hl.dsp.focus({ window = 'address:$agy_addr' })" >/dev/null 2>&1
    launch_term_on_mon "DP-1" "$ws" "ws-chien-sh" --directory "$CHIEN_DIR"
}

if [[ -n "$WS_HDMI" ]]; then
    # 1. eDP-1: sw-tui (left), discordo (right-top), stoat-tui (right-bottom)
    launch_term_on_mon "eDP-1" "$WS_EDP" "ws-sw-tui" -e sw-tui
    launch_term_on_mon "eDP-1" "$WS_EDP" "ws-discordo" -e discordo
    dc_addr=$(find_class_addr_on_ws "ws-discordo" "$WS_EDP")
    [[ -n "$dc_addr" ]] && hyprctl dispatch "hl.dsp.focus({ window = 'address:$dc_addr' })" >/dev/null 2>&1
    launch_term_on_mon "eDP-1" "$WS_EDP" "ws-stoat-tui" -e stoat-tui

    # 2. qutebrowser: restore clean Work (HDMI-A-1) + Main (DP-1) windows in one shot
    if ! qb_is_running; then
        prepare_qb_session "3mon"
        focus_mon_ws "HDMI-A-1" "$WS_HDMI"
        setsid -f "$HOME/.local/bin/qutebrowser-default" >/dev/null 2>&1
        wait_for_qb_total 2 50
        sleep 0.4
        place_restored_qb_windows "$WS_HDMI" "$WS_DP"
    else
        place_restored_qb_windows "$WS_HDMI" "$WS_DP"
        if [[ "$(count_qb_on_ws "$WS_HDMI")" -lt 1 ]]; then
            focus_mon_ws "HDMI-A-1" "$WS_HDMI"
            "$HOME/.local/bin/qutebrowser-default" \
                ":open -w https://gemini.google.com/app" \
                ":workspace-new Work" \
                ":workspace-icon 💼 Work" \
                ":open -t https://chatgpt.com/" \
                ":open -t $SWINGMUSIC_URL" \
                ":open -t https://monkeytype.com/" \
                ":open -t https://www.chess.com/" \
                ":open -t https://github.com/" >/dev/null 2>&1
            wait_for_qb_count "$WS_HDMI" 1 35
        fi
        if [[ "$(count_qb_on_ws "$WS_DP")" -lt 1 ]]; then
            focus_mon_ws "DP-1" "$WS_DP"
            "$HOME/.local/bin/qutebrowser-default" \
                ":open -w https://www.youtube.com/" \
                ":open -t $SWINGMUSIC_URL" \
                ":open -t https://chatgpt.com/" \
                ":open -t https://gemini.google.com/app" >/dev/null 2>&1
            wait_for_qb_count "$WS_DP" 1 35
        fi
    fi

    # 3. DP-1 right-side terminals
    setup_dp_terms "$WS_DP"

    focus_mon_ws "HDMI-A-1" "$WS_HDMI"
    notify "Work Setup" "Done (HDMI-A-1: Work · DP-1: Main · eDP-1: TUIs)"
else
    # 2-monitor mode (eDP-1 + DP-1 only)
    if ! qb_is_running; then
        prepare_qb_session "2mon"
        focus_mon_ws "DP-1" "$WS_DP"
        setsid -f "$HOME/.local/bin/qutebrowser-default" >/dev/null 2>&1
        wait_for_qb_total 1 50
    elif [[ "$(count_qb_on_ws "$WS_DP")" -lt 1 ]]; then
        focus_mon_ws "DP-1" "$WS_DP"
        "$HOME/.local/bin/qutebrowser-default" \
            ":open -w https://www.youtube.com/" \
            ":open -t $SWINGMUSIC_URL" \
            ":open -t https://chatgpt.com/" \
            ":open -t https://gemini.google.com/app" >/dev/null 2>&1
        wait_for_qb_count "$WS_DP" 1 35
    fi
    setup_dp_terms "$WS_DP"
    focus_mon_ws "DP-1" "$WS_DP"
    notify "Work Setup" "Done (DP-1: Main)"
fi
