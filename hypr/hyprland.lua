-- ---------------------------------------------------------------------------
--  Hyprland Lua configuration (~/.config/hypr/hyprland.lua)
--  Converted from ~/.config/hypr/hyprland.conf for Hyprland 0.57+
-- ---------------------------------------------------------------------------

-- --------------------------- MONITORS --------------------------------------
-- These static rules are the fallback (the normal laptop + DP-1 setup).
-- monitor-layout.py applies the conditional arrangement at login and after
-- monitor hotplug:
--   - eDP-1 only: eDP-1 horizontal at 0,0
--   - eDP-1 + DP-1, no HDMI: eDP-1 horizontal left; DP-1 vertical right
--   - HDMI-A-1 connected: HDMI-A-1 top-left, DP-1 below it, eDP-1 horizontal
--     and vertically centred on the right
hl.monitor({
    output    = "HDMI-A-1",
    disabled  = true,
})

hl.monitor({
    output    = "DP-5",
    mode      = "2560x1440@164.96",
    position  = "0x0",
    scale     = 1,
    transform = 0,
})

hl.monitor({
    output    = "DP-2",
    mode      = "1920x1080@60",
    position  = "640x1440",
    scale     = 1,
    transform = 0,
})

hl.monitor({
    output    = "DP-1",
    mode      = "1920x1080@60",
    position  = "640x1440",
    scale     = 1,
    transform = 0,
})

hl.monitor({
    output    = "eDP-1",
    mode      = "1920x1080@144",
    position  = "2560x720",
    scale     = 1,
    transform = 0,
})

-- ------------------------- ENVIRONMENT & AUTOSTART -------------------------
hl.env("XCURSOR_SIZE", "24")
hl.env("HYPRCURSOR_SIZE", "24")
hl.env("XCURSOR_THEME", "Layan-border-cursors")
hl.env("HYPRCURSOR_THEME", "Layan-border-cursors")
-- dark theme for GTK and Qt applications (dolphin, zen, ...)
hl.env("GTK_THEME", "Breeze-Dark")
hl.env("QT_STYLE_OVERRIDE", "Breeze")
hl.env("QT_QPA_PLATFORMTHEME", "kde")
hl.env("XDG_DATA_DIRS", (os.getenv("HOME") or "~") .. "/.local/share:" .. (os.getenv("XDG_DATA_DIRS") or "/usr/local/share:/usr/share"))

-- conditional monitor layout: applies now and whenever an output is added/removed
hl.on("hyprland.start", function()
    -- Disabled startup hyprlock so SDDM autologin goes straight to desktop after LUKS unlock
    -- hl.exec_cmd("hyprlock")
    hl.exec_cmd("hyprctl setcursor Layan-border-cursors 24")
    hl.exec_cmd("/usr/bin/python3 $HOME/.config/hypr/scripts/monitor-layout.py --watch")
    hl.exec_cmd("xrandr --output DP-5 --primary 2>/dev/null || true")
    hl.exec_cmd("$HOME/.config/hypr/scripts/wallpaper-autostart.sh")
    hl.exec_cmd("$HOME/.config/hypr/scripts/clipboard-watcher.sh")
    -- Audio echo cancellation & device routing (managed by systemd user unit audio-fix.service)
    hl.exec_cmd("systemctl --user start audio-fix.service")
    hl.exec_cmd("$HOME/.config/hypr/scripts/waybar-start.sh")
    -- notification daemon (the waybar bell counts its notifications)
    -- The notification daemon is started by the systemd user service (mako.service),
    -- so it does not need to be started here as well - a second mako only fails to
    -- get the D-Bus name and exits.
    -- Vesktop (Discord) startup disabled
    -- hl.exec_cmd("flatpak run dev.vencord.Vesktop")
    -- Stoat starts with the session (starts minimized to tray) once its web
    -- app is reachable; starting before the network is up leaves a blank,
    -- single-instance window that later launches cannot fix.
    hl.exec_cmd("$HOME/.config/hypr/scripts/stoat-start.sh")
    -- AULA F75 keyboard saves its configuration (RGB, End remapped to Play/Pause)
    -- directly into onboard hardware memory; no background daemon needed
    -- hl.exec_cmd("$HOME/.local/bin/f75-studio --hidden")
end)

-- --------------------------- GENERAL & LOOK AND FEEL -----------------------
local _ok_theme, _theme = pcall(dofile, os.getenv("HOME") .. "/.config/hypr/theme-colors.lua")
if not _ok_theme or type(_theme) ~= "table" then
    _theme = {
        active_border_1 = "rgba(4b0082ee)",
        active_border_2 = "rgba(7b1fa2ee)",
        inactive_border = "rgba(1a1a26aa)",
        shadow_color    = "rgba(4b008266)",
    }
end

hl.config({
    general = {
        gaps_in     = 5,
        gaps_out    = 12,
        border_size = 8,
        col = {
            active_border   = { colors = { _theme.active_border_1, _theme.active_border_2 }, angle = 45 },
            inactive_border = _theme.inactive_border,
        },
        resize_on_border = false,
        allow_tearing    = false,
        layout           = "dwindle",
    },

    decoration = {
        rounding         = 15,
        rounding_power   = 2,
        active_opacity   = 1.0,
        inactive_opacity = 1.0,
        shadow = {
            enabled      = true,
            range        = 14,
            render_power = 3,
            color        = _theme.shadow_color,
        },
        blur = {
            enabled  = true,
            size     = 6,
            passes   = 3,
            vibrancy = 0.1696,
        },
    },

    animations = {
        enabled = true,
    },

    dwindle = {
        preserve_split = true,
        -- Anchor new windows to the focused window, not the mouse pointer.
        -- (true = prefer active window for splits, false = follow the cursor)
        use_active_for_splits = true,
        -- 0 = follow the mouse, 1 = always left/top, 2 = always right/bottom.
        -- 2 places new windows on the right when the focused window is wider
        -- than tall, and at the bottom when it is taller than wide.
        force_split = 2,
        -- Disable the cursor-triangle heuristic so the mouse never steers splits.
        smart_split = false,
    },

    master = {
        new_status = "slave",
        new_on_top = false,
    },

    scrolling = {
        fullscreen_on_one_column = true,
    },

    misc = {
        force_default_wallpaper = 0,
        disable_hyprland_logo   = true,
        disable_splash_rendering = true,
        background_color        = 0x11111b,
        -- Keep the focused monitor on the window with keyboard focus instead of
        -- switching to whichever monitor the pointer wanders onto. Without
        -- this, new windows (and launchers) open on the cursor's monitor.
        mouse_move_focuses_monitor = false,
    },

    -- --------------------------- INPUT ------------------------------------------
    -- Key repeat. Hyprland arms its own repeat timer for a bind that carries the
    -- repeating flag; the delay is how long a key has to be held before the repeat
    -- starts, the rate is how many times a second it fires afterwards.
    -- The default delay is 600ms, which feels slow when scrolling or resizing.
    input = {
        kb_layout     = "us",
        kb_variant    = "",
        kb_model      = "",
        kb_options    = "caps:hyper",
        kb_rules      = "",
        follow_mouse  = 1,
        mouse_refocus = true,
        sensitivity   = -0.60,
        accel_profile = "flat",
        repeat_delay  = 220,
        repeat_rate   = 40,
        touchpad = {
            natural_scroll = true,
            scroll_factor  = 1.5,
        },
    },

    -- --------------------------- CURSOR ----------------------------------------
    -- cursor.no_warps stops Hyprland from dragging the pointer into a window when
    -- the focus changes (the "mouse teleports to the middle of the screen" thing).
    -- It does NOT block explicit warps, so the SUPER+M teleport still works.
    cursor = {
        no_warps = true,
    },
})

-- --------------------------- DEVICES ---------------------------------------
-- The Ajazz mouse is happy with the global -0.60; the trackpad gets a much
-- faster sensitivity (+0.35, ~50% faster than its previous -0.15).
hl.device({
    name        = "-------ajazz-2.4g-8k",
    sensitivity = -0.60,
})

hl.device({
    name        = "compx-2.4g-wireless-receiver-mouse",
    sensitivity = -0.60,
})

hl.device({
    name        = "elan0788:00-04f3:321a-touchpad",
    sensitivity = 0.35,
})

hl.device({
    name        = "elan0788:00-04f3:321a-mouse",
    sensitivity = 0.35,
})

hl.device({
    name        = "epic-mouse-v1",
    sensitivity = -0.5,
})

-- --------------------------- ANIMATIONS ------------------------------------
hl.curve("easeOutQuint",   { type = "bezier", points = { { 0.23, 1 },    { 0.32, 1 } } })
hl.curve("easeInOutCubic", { type = "bezier", points = { { 0.65, 0.05 }, { 0.36, 1 } } })
hl.curve("linear",         { type = "bezier", points = { { 0, 0 },       { 1, 1 }    } })
hl.curve("easy",           { type = "spring", mass = 1, stiffness = 238.1191, damping = 24.21279333 })

hl.animation({ leaf = "global",             enabled = true, speed = 5.0, bezier = "default" })
hl.animation({ leaf = "border",             enabled = true, speed = 3.5, bezier = "easeOutQuint" })
hl.animation({ leaf = "borderangle",        enabled = true, speed = 35.0, bezier = "linear",         style = "loop" })
hl.animation({ leaf = "windows",            enabled = true, speed = 4.0, spring = "easy" })
hl.animation({ leaf = "windowsIn",          enabled = true, speed = 3.8, spring = "easy",           style = "popin 85%" })
hl.animation({ leaf = "windowsOut",         enabled = true, speed = 3.0, bezier = "easeOutQuint",   style = "popin 85%" })
hl.animation({ leaf = "windowsMove",        enabled = true, speed = 4.0, bezier = "easeOutQuint" })
hl.animation({ leaf = "layers",             enabled = true, speed = 3.5, bezier = "easeOutQuint" })
hl.animation({ leaf = "layersIn",           enabled = true, speed = 3.5, bezier = "easeOutQuint",   style = "fade" })
hl.animation({ leaf = "layersOut",          enabled = true, speed = 3.0, bezier = "easeOutQuint",   style = "fade" })
hl.animation({ leaf = "specialWorkspace",   enabled = true, speed = 3.5, bezier = "easeOutQuint",   style = "slidevert" })
hl.animation({ leaf = "specialWorkspaceIn", enabled = true, speed = 3.5, bezier = "easeOutQuint",   style = "slidevert" })
hl.animation({ leaf = "specialWorkspaceOut",enabled = true, speed = 3.0, bezier = "easeOutQuint",   style = "slidevert" })
hl.animation({ leaf = "workspaces",         enabled = true, speed = 3.5, bezier = "easeOutQuint",   style = "slidefade 20%" })
hl.animation({ leaf = "workspacesIn",       enabled = true, speed = 3.2, bezier = "easeOutQuint",   style = "slidefade 20%" })
hl.animation({ leaf = "workspacesOut",      enabled = true, speed = 3.2, bezier = "easeOutQuint",   style = "slidefade 20%" })
hl.animation({ leaf = "fade",               enabled = true, speed = 3.2, bezier = "easeInOutCubic" })
hl.animation({ leaf = "fadeIn",             enabled = true, speed = 2.8, bezier = "easeInOutCubic" })
hl.animation({ leaf = "fadeOut",            enabled = true, speed = 2.5, bezier = "easeInOutCubic" })
hl.animation({ leaf = "fadeLayers",         enabled = true, speed = 2.8, bezier = "easeInOutCubic" })
hl.animation({ leaf = "fadeLayersIn",       enabled = true, speed = 2.8, bezier = "easeInOutCubic" })
hl.animation({ leaf = "fadeLayersOut",      enabled = true, speed = 2.4, bezier = "easeInOutCubic" })
hl.animation({ leaf = "zoomFactor",         enabled = true, speed = 3.0, bezier = "easeOutQuint" })

-- --------------------------- GESTURE ---------------------------------------
hl.gesture({
    fingers   = 3,
    direction = "horizontal",
    action    = "workspace",
})

-- --------------------------- KEYBINDS --------------------------------------
local mainMod = "SUPER"

-- Physical Right Shift = Toggle Microphone Mute with OSD
hl.bind("Shift_R", hl.dsp.exec_cmd("$HOME/.config/hypr/scripts/mic-toggle.sh"))

-- Physical Right Ctrl = Instant Calculator & Unit Converter
hl.bind("Control_R", hl.dsp.exec_cmd("rofi -plugin-path $HOME/.local/lib/rofi -show calc"))

-- Manual Lock with SUPER + SHIFT + M (Meta+L is reserved for HJKL window focus)
hl.bind(mainMod .. " + SHIFT + M", hl.dsp.exec_cmd("hyprlock"))

-- Lid Switch: lock screen and turn off displays when lid is closed, turn on when opened
hl.bind("switch:on:Lid Switch", hl.dsp.exec_cmd("hyprlock & hyprctl dispatch dpms off"), { locked = true })
hl.bind("switch:off:Lid Switch", hl.dsp.exec_cmd("hyprctl dispatch dpms on"), { locked = true })

-- Password & TOTP Autofill / Manage (Vaultwarden via rofi)
hl.bind(mainMod .. " + ALT + P", hl.dsp.exec_cmd("env PATH=$HOME/.local/bin:$PATH $HOME/.config/hypr/scripts/pw-menu.sh type"))
hl.bind(mainMod .. " + ALT + SHIFT + P", hl.dsp.exec_cmd("env PATH=$HOME/.local/bin:$PATH $HOME/.config/hypr/scripts/pw-menu.sh copy"))

hl.bind(mainMod .. " + T", hl.dsp.exec_cmd("kitty"))
hl.bind(mainMod .. " + Q", hl.dsp.window.close())
-- a frozen app does not react to a polite close - this one is a SIGKILL
hl.bind(mainMod .. " + SHIFT + Q", hl.dsp.window.kill())
-- teleports the pointer to the bottom-left of DP-1 (or eDP-1 when HDMI-A-1 is
-- not connected) - the old SUPER+M "exit hyprland" shortcut is gone
hl.bind(mainMod .. " + M", hl.dsp.exec_cmd("$HOME/.config/hypr/scripts/mouse-teleport.sh"))
hl.bind(mainMod .. " + ALT + W", hl.dsp.exec_cmd("$HOME/.config/hypr/scripts/wallpaper-switcher.sh"))
hl.bind(mainMod .. " + W", hl.dsp.exec_cmd("$HOME/.config/hypr/scripts/work-setup.sh"))
hl.bind(mainMod .. " + E", hl.dsp.exec_cmd("kitty --class yazi -e yazi"))
-- a vim style file manager (h/j/k/l)
hl.bind(mainMod .. " + O", hl.dsp.exec_cmd("$HOME/.config/hypr/scripts/hfile"))
-- fuzzy window switcher
hl.bind(mainMod .. " + TAB", hl.dsp.exec_cmd("$HOME/.config/hypr/scripts/window-jumper.sh"))
-- emoji picker
hl.bind(mainMod .. " + period", hl.dsp.exec_cmd("rofi -plugin-path $HOME/.local/lib/rofi -show emoji"))
-- bare "wofi" does nothing ("I need a mode"), so name the mode explicitly
hl.bind(mainMod .. " + R", hl.dsp.exec_cmd("wofi --show drun --style=$HOME/.config/hypr/scripts/wofi-theme.css --normal-window --location center"))
-- universal application launcher & combi
hl.bind(mainMod .. " + SPACE", hl.dsp.exec_cmd("rofi -plugin-path $HOME/.local/lib/rofi -show combi"))
-- Hyper+G - Steam
hl.bind("MOD3 + G", hl.dsp.exec_cmd("steam"))
hl.bind(mainMod .. " + P", hl.dsp.window.pseudo())
hl.bind(mainMod .. " + Escape", hl.dsp.exec_cmd("$HOME/.config/hypr/scripts/power-actions.sh"))

-- Hyprland ships SUPER+V -> togglefloating by default; it wins over our own
-- bind on the same key, so remove it first.
hl.unbind(mainMod .. " + V")

-- SUPER+V: pick an entry from the clipboard history and paste it
hl.bind(mainMod .. " + V", hl.dsp.exec_cmd("$HOME/.config/hypr/scripts/clipboard-picker.sh"))

-- SUPER+B: Bluetooth menu (keyboard only: type to filter, arrows, Enter, Esc)
hl.bind(mainMod .. " + B", hl.dsp.exec_cmd("$HOME/.config/hypr/scripts/bluetooth-menu.sh"))

-- fullscreen and floating
hl.bind(mainMod .. " + F", hl.dsp.window.fullscreen())
hl.bind(mainMod .. " + SHIFT + F", hl.dsp.window.float({ action = "toggle" }))

-- Every screen owns a strip of 5 workspaces: screen 1 has 1-5, screen 2 has
-- 6-10, screen 3 has 11-15 (see scripts/workspace-position.sh).
for ws = 1, 5 do
    hl.workspace_rule({ workspace = tostring(ws),      monitor = "HDMI-A-1", persistent = true, default = (ws == 1) })
    hl.workspace_rule({ workspace = tostring(ws + 5),  monitor = "eDP-1",    persistent = true, default = (ws == 1) })
    hl.workspace_rule({ workspace = tostring(ws + 10), monitor = "DP-1",     persistent = true, default = (ws == 1) })
end

-- META+1..5 switch to the workspace at that position on the screen you are on
-- (position 1 on screen 1 is workspace 1, on screen 2 it is workspace 6, on
-- screen 3 it is workspace 11). META+SHIFT moves the window there instead,
-- META+CTRL+1..3 jumps to another screen.
for i = 1, 5 do
    hl.bind(mainMod .. " + " .. i,         hl.dsp.exec_cmd("$HOME/.config/hypr/scripts/workspace-position.sh " .. i))
    hl.bind(mainMod .. " + SHIFT + " .. i, hl.dsp.exec_cmd("$HOME/.config/hypr/scripts/workspace-position.sh " .. i .. " move"))
end
for i = 1, 3 do
    hl.bind(mainMod .. " + CTRL + " .. i,  hl.dsp.exec_cmd("$HOME/.config/hypr/scripts/screen-action.sh focus " .. i))
end

-- ------------------------- HYPER (CAPS LOCK) SHORTCUTS ---------------------
-- kb_options = caps:hyper turns caps lock into the "hyper" modifier, which XKB
-- maps to mod3 - that is "MOD3" in a bind.
hl.bind("MOD3 + Z", hl.dsp.exec_cmd("floorp"))
hl.bind("MOD3 + Q", hl.dsp.exec_cmd("$HOME/.local/bin/qutebrowser-default"))
hl.bind("MOD3 + E", hl.dsp.exec_cmd("kitty --class yazi -e yazi"))
hl.bind("MOD3 + ALT + D", hl.dsp.exec_cmd("$HOME/.config/hypr/scripts/stoat-open.sh"))
hl.bind("MOD3 + S", hl.dsp.exec_cmd("kitty --class pulsemixer -o 'map escape close_window' -e pulsemixer"))
hl.bind("MOD3 + W", hl.dsp.exec_cmd("$HOME/.config/hypr/scripts/screenshot.sh window"))
hl.bind("MOD3 + F", hl.dsp.exec_cmd("$HOME/.config/hypr/scripts/screenshot.sh screen"))
hl.bind("MOD3 + P", hl.dsp.exec_cmd("$HOME/.config/hypr/scripts/power-menu.sh"))

-- Notification management (Mako)
hl.bind("MOD3 + N",           hl.dsp.exec_cmd("makoctl invoke"))
hl.bind("MOD3 + SHIFT + N",   hl.dsp.exec_cmd("makoctl dismiss"))
hl.bind("MOD3 + ALT + N",     hl.dsp.exec_cmd("makoctl dismiss -a"))

-- OCR: select region (mouse or HJKL / m), extract French/English text directly to clipboard
hl.bind("MOD3 + O", hl.dsp.exec_cmd("$HOME/.config/hypr/scripts/ocr.sh"))

-- warpd mouse navigation
hl.bind("MOD3 + C", hl.dsp.exec_cmd("killall warpd || $HOME/.local/bin/warpd --normal"))
hl.bind("MOD3 + X", hl.dsp.exec_cmd("killall warpd || $HOME/.local/bin/warpd --hint"))
hl.bind(mainMod .. " + ALT + C", hl.dsp.exec_cmd("killall warpd || $HOME/.local/bin/warpd --normal"))
hl.bind(mainMod .. " + ALT + X", hl.dsp.exec_cmd("killall warpd || $HOME/.local/bin/warpd --hint"))
hl.bind(mainMod .. " + ALT + G", hl.dsp.exec_cmd("killall warpd || $HOME/.local/bin/warpd --grid"))

-- ------------------------- HYPER + HJKL ARROWS ----------------------------
-- Hyper (Caps Lock) + HJKL behaves as native arrow keys across all applications.
-- Repeating is enabled so holding down the key smoothly repeats cursor movement.
local arrowKeys = {
    ["H"] = "Left",
    ["J"] = "Down",
    ["K"] = "Up",
    ["L"] = "Right",
}

for key, arrow in pairs(arrowKeys) do
    -- Pure Hyper + Key
    hl.bind("MOD3 + " .. key, hl.dsp.send_shortcut({ mods = "", key = arrow }), { repeating = true })

    -- Hyper + Shift + Key (for text selection)
    hl.bind("MOD3 + SHIFT + " .. key, hl.dsp.send_shortcut({ mods = "SHIFT", key = arrow }), { repeating = true })

    -- Hyper + Ctrl + Key (for word navigation)
    hl.bind("MOD3 + CTRL + " .. key, hl.dsp.send_shortcut({ mods = "CTRL", key = arrow }), { repeating = true })

    -- Hyper + Ctrl + Shift + Key (for word selection)
    hl.bind("MOD3 + CTRL + SHIFT + " .. key, hl.dsp.send_shortcut({ mods = "CTRL SHIFT", key = arrow }), { repeating = true })
end

-- ------------------------- HYPER SCROLLING --------------------------------
-- Continuous scrolling via hypr-scroll:
--   Hyper + U: scroll up
--   Hyper + D: scroll down
--   Hyper + , (<): scroll left
--   Hyper + . (>): scroll right
do
    local scrollBin   = "$HOME/.local/bin/hypr-scroll"
    local scrollSteps = 3
    local scrollTick  = 45
    local activeDir   = nil
    local originPos   = nil
    local targetWin   = nil
    local scrollTimer = nil

    local dirVectors = {
        ["comma"]  = { dx = -scrollSteps, dy = 0,            keys = { "comma", "less" } },
        ["period"] = { dx =  scrollSteps, dy = 0,            keys = { "period", "greater" } },
        ["u"]      = { dx = 0,            dy = -scrollSteps, keys = { "u", "U" } },
        ["d"]      = { dx = 0,            dy =  scrollSteps, keys = { "d", "D" } },
    }

    local function stopScroll()
        if not activeDir then return end
        activeDir = nil
        if scrollTimer then
            scrollTimer:set_enabled(false)
        end
        if originPos then
            local savedFollow = hl.get_config("input.follow_mouse")
            if not savedFollow or savedFollow == 0 then
                savedFollow = 1
            end
            hl.config({ input = { follow_mouse = 0 } })
            hl.dispatch(hl.dsp.cursor.move({ x = math.floor(originPos.x), y = math.floor(originPos.y) }))
            if targetWin and targetWin.address then
                hl.dispatch(hl.dsp.focus({ window = "address:" .. targetWin.address }))
            end
            originPos = nil
            targetWin = nil
            hl.timer(function()
                hl.config({ input = { follow_mouse = savedFollow } })
            end, { timeout = 80, type = "oneshot" })
        end
    end

    local function isKeyDownAny(keyList)
        for _, k in ipairs(keyList) do
            local ok, down = pcall(hl.is_key_down, k)
            if ok and down then return true end
        end
        return false
    end

    local function isHyperDown()
        for _, k in ipairs({ "Hyper_L", "Hyper_R", "Caps_Lock" }) do
            local ok, down = pcall(hl.is_key_down, k)
            if ok and down then return true end
        end
        return false
    end

    local function tickScroll()
        if not activeDir or not dirVectors[activeDir] then return end
        if not isHyperDown() or not isKeyDownAny(dirVectors[activeDir].keys) then
            stopScroll()
            return
        end
        local vec = dirVectors[activeDir]
        hl.exec_cmd(string.format("%s %d %d", scrollBin, vec.dx, vec.dy))
    end

    local function startScroll(dir)
        local vec = dirVectors[dir]
        if not vec then return end
        local w = hl.get_active_window()
        if not w then return end
        if not originPos then
            originPos = hl.get_cursor_pos()
            targetWin = w
        end
        activeDir = dir
        local cx = math.floor(w.at.x + w.size.x / 2)
        local cy = math.floor(w.at.y + w.size.y / 2)
        hl.dispatch(hl.dsp.cursor.move({ x = cx, y = cy }))

        hl.exec_cmd(string.format("%s %d %d", scrollBin, vec.dx, vec.dy))

        if not scrollTimer then
            scrollTimer = hl.timer(tickScroll, { timeout = scrollTick, type = "repeat" })
        else
            scrollTimer:set_enabled(true)
        end
    end

    -- Vertical scrolling: u (up) and d (down)
    for _, keyName in ipairs({ "u", "d" }) do
        local bindKey = string.upper(keyName)
        hl.bind("MOD3 + " .. bindKey, function() startScroll(keyName) end)
        hl.bind("MOD3 + " .. bindKey, function() stopScroll() end, { release = true })
        hl.bind("MOD3 + SHIFT + " .. bindKey, function() startScroll(keyName) end)
        hl.bind("MOD3 + SHIFT + " .. bindKey, function() stopScroll() end, { release = true })
    end

    -- Horizontal scrolling: comma (<) and period (>)
    hl.bind("MOD3 + comma", function() startScroll("comma") end)
    hl.bind("MOD3 + comma", function() stopScroll() end, { release = true })
    hl.bind("MOD3 + SHIFT + comma", function() startScroll("comma") end)
    hl.bind("MOD3 + SHIFT + comma", function() stopScroll() end, { release = true })
    hl.bind("MOD3 + less", function() startScroll("comma") end)
    hl.bind("MOD3 + less", function() stopScroll() end, { release = true })

    hl.bind("MOD3 + period", function() startScroll("period") end)
    hl.bind("MOD3 + period", function() stopScroll() end, { release = true })
    hl.bind("MOD3 + SHIFT + period", function() startScroll("period") end)
    hl.bind("MOD3 + SHIFT + period", function() stopScroll() end, { release = true })
    hl.bind("MOD3 + greater", function() startScroll("period") end)
    hl.bind("MOD3 + greater", function() stopScroll() end, { release = true })
end

-- ------------------------- OTHER SHORTCUTS ---------------------------------
hl.bind(mainMod .. " + SHIFT + S",   hl.dsp.exec_cmd("$HOME/.config/hypr/scripts/screenshot.sh region"))
hl.bind(mainMod .. " + ALT + SPACE", hl.dsp.exec_cmd("$HOME/.config/hypr/scripts/toggle-layout.sh"))
hl.bind(mainMod .. " + D",           hl.dsp.exec_cmd("$HOME/.config/hypr/scripts/dashboard.sh"))

-- ------------------- VIM-STYLE WINDOW NAVIGATION ------------------------
-- focus: SUPER+H/J/K/L (repeating while key is held)
hl.bind(mainMod .. " + H", hl.dsp.focus({ direction = "left" }),  { repeating = true })
hl.bind(mainMod .. " + J", hl.dsp.focus({ direction = "down" }),  { repeating = true })
hl.bind(mainMod .. " + K", hl.dsp.focus({ direction = "up" }),    { repeating = true })
hl.bind(mainMod .. " + L", hl.dsp.focus({ direction = "right" }), { repeating = true })

-- move: SUPER+SHIFT+H/J/K/L
hl.bind(mainMod .. " + SHIFT + H", hl.dsp.exec_cmd("$HOME/.config/hypr/scripts/move-window-dir.sh l"))
hl.bind(mainMod .. " + SHIFT + J", hl.dsp.exec_cmd("$HOME/.config/hypr/scripts/move-window-dir.sh d"))
hl.bind(mainMod .. " + SHIFT + K", hl.dsp.exec_cmd("$HOME/.config/hypr/scripts/move-window-dir.sh u"))
hl.bind(mainMod .. " + SHIFT + L", hl.dsp.exec_cmd("$HOME/.config/hypr/scripts/move-window-dir.sh r"))

-- ------------------------- CROSS-SCREEN MOVES -----------------------------
-- These name the target screen explicitly:
--   J = DP-1 (portable), K = HDMI-A-1
--   (H was replaced by workspace switching below: Meta+Alt+H/L)
hl.bind(mainMod .. " + ALT + J", hl.dsp.window.move({ monitor = "DP-1" }))
hl.bind(mainMod .. " + ALT + K", hl.dsp.window.move({ monitor = "HDMI-A-1" }))

-- resize: SUPER+CTRL+H/J/K/L (native instantaneous dispatcher)
hl.bind(mainMod .. " + CTRL + H", hl.dsp.window.resize({ x = -30, y = 0, relative = true }), { repeating = true })
hl.bind(mainMod .. " + CTRL + J", hl.dsp.window.resize({ x = 0, y = 30, relative = true }),  { repeating = true })
hl.bind(mainMod .. " + CTRL + K", hl.dsp.window.resize({ x = 0, y = -30, relative = true }), { repeating = true })
hl.bind(mainMod .. " + CTRL + L", hl.dsp.window.resize({ x = 30, y = 0, relative = true }),  { repeating = true })

-- special workspace (scratchpad)
hl.bind(mainMod .. " + S",         hl.dsp.workspace.toggle_special("magic"))
hl.bind(mainMod .. " + ALT + S",   hl.dsp.window.move({ workspace = "special:magic" }))

-- Switch workspaces on current monitor with Meta + Alt + H/L (wraps within existing workspaces)
hl.bind(mainMod .. " + ALT + H", hl.dsp.focus({ workspace = "m-1" }))
hl.bind(mainMod .. " + ALT + L", hl.dsp.focus({ workspace = "m+1" }))

-- Scroll through existing workspaces with mainMod + scroll
hl.bind(mainMod .. " + mouse_down", hl.dsp.focus({ workspace = "e+1" }))
hl.bind(mainMod .. " + mouse_up",   hl.dsp.focus({ workspace = "e-1" }))

-- Move/resize windows with mainMod + LMB/RMB and dragging
hl.bind(mainMod .. " + mouse:272", hl.dsp.window.drag(),   { mouse = true })
hl.bind(mainMod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })

-- Laptop multimedia keys for volume and LCD brightness
hl.bind("XF86AudioRaiseVolume",  hl.dsp.exec_cmd("wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 1%+"), { locked = true, repeating = true })
hl.bind("XF86AudioLowerVolume",  hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 1%-"),      { locked = true, repeating = true })
hl.bind("XF86AudioMute",         hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"),     { locked = true, repeating = true })
hl.bind("XF86AudioMicMute",      hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"),   { locked = true, repeating = true })
hl.bind("XF86MonBrightnessUp",   hl.dsp.exec_cmd("brightnessctl -e4 -n2 set 5%+"),                  { locked = true, repeating = true })
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd("brightnessctl -e4 -n2 set 5%-"),                  { locked = true, repeating = true })

-- Media playback keys
hl.bind("XF86AudioNext",  hl.dsp.exec_cmd("media-control next"),       { locked = true })
hl.bind("XF86AudioPause", hl.dsp.exec_cmd("media-control play-pause"), { locked = true })
hl.bind("XF86AudioPlay",  hl.dsp.exec_cmd("media-control play-pause"), { locked = true })
hl.bind("XF86AudioPrev",  hl.dsp.exec_cmd("media-control previous"),   { locked = true })
-- Meta + Play/Pause: open floating Media Priority TUI (toggle)
hl.bind(mainMod .. " + XF86AudioPlay",  hl.dsp.exec_cmd("$HOME/.local/bin/media-priority-toggle"))
hl.bind(mainMod .. " + XF86AudioPause", hl.dsp.exec_cmd("$HOME/.local/bin/media-priority-toggle"))
hl.bind(mainMod .. " + Pause",          hl.dsp.exec_cmd("$HOME/.local/bin/media-priority-toggle"))

-- --------------------------- WINDOW RULES ----------------------------------
hl.window_rule({
    name           = "suppress-maximize-events",
    match          = { class = ".*" },
    suppress_event = "maximize",
})

hl.window_rule({
    name  = "fix-xwayland-drags",
    match = {
        class      = "^$",
        title      = "^$",
        xwayland   = true,
        float      = true,
        fullscreen = false,
        pin        = false,
    },
    no_focus = true,
})

hl.window_rule({
    name  = "move-hyprland-run",
    match = { class = "hyprland-run" },
    move  = "20 monitor_h-120",
    float = true,
})

-- wofi menus: floating rounded panel, no title bar
hl.window_rule({
    name     = "wofi-menus",
    match    = { class = "^(wofi)$" },
    float    = true,
    decorate = false,
    rounding = 18,
})

-- clipboard picker (Meta + V): floating kitty with fzf list + live preview
hl.window_rule({
    name     = "cliphist-picker",
    match    = { class = "^(cliphist-picker)$" },
    float    = true,
    center   = true,
    size     = "1100 700",
    decorate = false,
    rounding = 14,
})

hl.window_rule({
    name     = "cliphist-view",
    match    = { class = "^(cliphist-view)$" },
    float    = true,
    center   = true,
    size     = "1000 700",
    decorate = false,
    rounding = 14,
})

-- wallpaper picker: floating centered dialog
hl.window_rule({
    name   = "wallpaper-picker",
    match  = { class = "^(dev\\.local\\.wallpaper-picker)$" },
    float  = true,
    center = true,
})

-- pulsemixer floating window
hl.window_rule({
    name   = "pulsemixer-floating",
    match  = { class = "^(pulsemixer)$" },
    float  = true,
    center = true,
    size   = "800 500",
})

-- media-priority floating popup (Meta + Pause/Play)
hl.window_rule({
    name   = "media-priority-floating",
    match  = { class = "^(media-priority)$" },
    float  = true,
    center = true,
    size   = "760 420",
})

-- termfilechooser floating window
hl.window_rule({
    name   = "termfilechooser-floating",
    match  = { class = "^(termfilechooser)$" },
    float  = true,
    center = true,
    size   = "1000 650",
})

-- DELTARUNE Demo: keep floating at fixed on-screen coords (avoids x=-3520 scrolling offset)
hl.window_rule({
    name   = "deltarune-centered",
    match  = { class = "^steam_app_1690940$" },
    float  = true,
    move   = "640 240",
})

-- warpd layer surface: disable animations so overlay appears instantly without glitching
hl.layer_rule({
    name    = "warpd-noanim",
    match   = { namespace = "^warpd$" },
    no_anim = true,
})

-- Apply compositor blur and alpha threshold to Waybar's floating segmented pills
hl.layer_rule({
    name         = "waybar-blur",
    match        = { namespace = "^waybar$" },
    blur         = true,
    ignore_alpha = 0.2,
})

-- ------------------------- MOONLIGHT REMOTE TOGGLE -------------------------
-- Toggle with Ctrl + Alt + R (passes cleanly through ChromeOS & Moonlight Android).
-- Dynamically binds/unbinds ALT -> SUPER actions and CTRL + ALT -> Hyper arrows.
do
    local remoteEnabled = false

    local function enableRemoteBinds()
        -- Directional window focus (mirrors SUPER + H/J/K/L)
        hl.bind("ALT + H", hl.dsp.focus({ direction = "left" }),  { repeating = true })
        hl.bind("ALT + J", hl.dsp.focus({ direction = "down" }),  { repeating = true })
        hl.bind("ALT + K", hl.dsp.focus({ direction = "up" }),    { repeating = true })
        hl.bind("ALT + L", hl.dsp.focus({ direction = "right" }), { repeating = true })

        -- Move windows (mirrors SUPER + SHIFT + H/J/K/L)
        hl.bind("ALT + SHIFT + H", hl.dsp.exec_cmd("$HOME/.config/hypr/scripts/move-window-dir.sh l"))
        hl.bind("ALT + SHIFT + J", hl.dsp.exec_cmd("$HOME/.config/hypr/scripts/move-window-dir.sh d"))
        hl.bind("ALT + SHIFT + K", hl.dsp.exec_cmd("$HOME/.config/hypr/scripts/move-window-dir.sh u"))
        hl.bind("ALT + SHIFT + L", hl.dsp.exec_cmd("$HOME/.config/hypr/scripts/move-window-dir.sh r"))

        -- Workspaces 1-5 on active monitor via workspace-position.sh
        for i = 1, 5 do
            hl.bind("ALT + SHIFT + " .. i,        hl.dsp.exec_cmd("$HOME/.config/hypr/scripts/workspace-position.sh " .. i))
            hl.bind("ALT + CTRL + SHIFT + " .. i, hl.dsp.exec_cmd("$HOME/.config/hypr/scripts/workspace-position.sh " .. i .. " move"))
        end

        -- Core apps & window controls
        hl.bind("ALT + Q",         hl.dsp.exec_cmd("kitty"))
        hl.bind("ALT + C",         hl.dsp.window.close())
        hl.bind("ALT + SHIFT + C", hl.dsp.window.kill())
        hl.bind("ALT + E",         hl.dsp.exec_cmd("kitty --class yazi -e yazi"))
        hl.bind("ALT + R",         hl.dsp.exec_cmd("wofi --show drun --style=$HOME/.config/hypr/scripts/wofi-theme.css --normal-window --location center"))
        hl.bind("ALT + SPACE",     hl.dsp.exec_cmd("rofi -plugin-path $HOME/.local/lib/rofi -show combi"))
        hl.bind("ALT + V",         hl.dsp.exec_cmd("$HOME/.config/hypr/scripts/clipboard-picker.sh"))
        hl.bind("ALT + F",         hl.dsp.window.fullscreen())
        hl.bind("ALT + SHIFT + F", hl.dsp.window.float({ action = "toggle" }))
        hl.bind("ALT + S",         hl.dsp.workspace.toggle_special("magic"))
        hl.bind("ALT + D",         hl.dsp.exec_cmd("$HOME/.config/hypr/scripts/dashboard.sh"))
        hl.bind("ALT + grave",     hl.dsp.exec_cmd("$HOME/.config/hypr/scripts/window-jumper.sh"))

        -- Mirror MOD3 (Hyper) + HJKL arrow keys via CTRL + ALT + H/J/K/L
        for key, arrow in pairs(arrowKeys) do
            hl.bind("CTRL + ALT + " .. key,         hl.dsp.send_shortcut({ mods = "",      key = arrow }), { repeating = true })
            hl.bind("CTRL + ALT + SHIFT + " .. key, hl.dsp.send_shortcut({ mods = "SHIFT", key = arrow }), { repeating = true })
        end
    end

    local function disableRemoteBinds()
        local keys = {
            "ALT + H", "ALT + J", "ALT + K", "ALT + L",
            "ALT + SHIFT + H", "ALT + SHIFT + J", "ALT + SHIFT + K", "ALT + SHIFT + L",
            "ALT + Q", "ALT + C", "ALT + SHIFT + C", "ALT + E",
            "ALT + R", "ALT + SPACE", "ALT + V", "ALT + F",
            "ALT + SHIFT + F", "ALT + S", "ALT + D", "ALT + grave",
        }
        for _, k in ipairs(keys) do
            hl.unbind(k)
        end
        for i = 1, 5 do
            hl.unbind("ALT + SHIFT + " .. i)
            hl.unbind("ALT + CTRL + SHIFT + " .. i)
        end
        for key, _ in pairs(arrowKeys) do
            hl.unbind("CTRL + ALT + " .. key)
            hl.unbind("CTRL + ALT + SHIFT + " .. key)
        end
    end

    hl.bind("CTRL + ALT + R", function()
        remoteEnabled = not remoteEnabled
        if remoteEnabled then
            enableRemoteBinds()
            hl.exec_cmd("notify-send -t 2000 'Moonlight Remote Mode' 'ON (Alt = Super)'")
        else
            disableRemoteBinds()
            hl.exec_cmd("notify-send -t 2000 'Moonlight Remote Mode' 'OFF'")
        end
    end)
end

