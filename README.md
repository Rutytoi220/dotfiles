# dotfiles

Arch Linux + Hyprland (`0.57+` Lua config) dotfiles, tracked directly in `~/.config` with a deny-by-default [`.gitignore`](./.gitignore) whitelist.

## Included Configs

- **WM & Desktop:** `hypr/` (`hyprland.lua`, `hyprlock.conf`, custom scripts & Wayland helpers), `waybar/`, `rofi/`, `mako/`, `dunst/`, `xdg-desktop-portal/`
- **Terminal & Editor:** `kitty/`, `nvim/`, `shell/` (`~/.bashrc`, `~/.bash_profile`)
- **Audio & Services:** `pipewire/`, `wireplumber/`, `systemd/user/`, `sunshine/`
- **CLI / TUI & Apps:** `btop/`, `cava/`, `zathura/`, `opencode/`, `chess-tui/`, `klang/`, `shaztui/`, `gtk-3.0/`, `gtk-4.0/`

## Everyday Usage

Because `~/.config` is the working tree itself, `git` works directly inside any tracked folder (e.g. `~/.config/hypr`, `~/.config/nvim`, `~/.config`):

```bash
cd ~/.config/hypr
git diff                 # see what changed
git checkout -- .        # discard uncommitted experiments
git commit -am "tweak" && git push
git revert HEAD          # revert last commit
```

To start tracking a new folder in `~/.config`, add `!/folder-name/` to `~/.config/.gitignore`.
