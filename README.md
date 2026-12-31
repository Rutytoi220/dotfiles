# dotfiles

my arch + hyprland dotfiles. i just track `~/.config` directly with git using a deny-by-default [`.gitignore`](./.gitignore) so no random caches or tokens get pushed by accident.

## what's in here

- **desktop / wm:** `hypr/` (0.57+ lua config, hyprlock, scripts), `waybar/`, `rofi/`, `mako/`, `dunst/`, `xdg-desktop-portal/`
- **terminal & editor:** `kitty/`, `nvim/`, `starship.toml`, `shell/` (`~/.bashrc`, `~/.bash_profile`)
- **audio & services:** `pipewire/`, `wireplumber/`, `systemd/user/`, `sunshine/`
- **other stuff:** `btop/`, `cava/`, `zathura/`, `opencode/`, `chess-tui/`, `klang/`, `shaztui/`, `gtk-3.0/`, `gtk-4.0/`

## how i use it

since `~/.config` is the repo itself, you can just run git inside any tracked folder:

```bash
cd ~/.config/hypr
git diff
git commit -am "tweak" && git push
```

if i want to track something new i just whitelist it in [`.gitignore`](./.gitignore) with `!/thing/`.
