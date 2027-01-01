# dotfiles

my arch + hyprland dotfiles. i just track `~/.config` directly with git using a deny-by-default [`.gitignore`](./.gitignore) so no random caches or tokens get pushed by accident.

![desktop](./assets/screenshot.png)

## what's in here

- **desktop / wm:** `hypr/` (0.57+ lua config, hyprlock, scripts), `waybar/`, `rofi/`, `mako/`, `dunst/`, `xdg-desktop-portal/`
- **terminal & editor:** `kitty/`, `nvim/`, `starship.toml`, `shell/` (`~/.bashrc`, `~/.bash_profile`)
- **audio & services:** `pipewire/`, `wireplumber/`, `systemd/user/`, `sunshine/`
- **other stuff:** `btop/`, `cava/`, `zathura/`, `opencode/`, `chess-tui/`, `klang/`, `shaztui/`, `gtk-3.0/`, `gtk-4.0/`

## one-command setup

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Rutytoi220/dotfiles/main/install.sh)
```

or from a local clone:

```bash
./install.sh            # check & install missing packages + link configs
./install.sh --dry-run  # preview without changing anything
./install.sh --skip-pkgs # only link configs
./install.sh --copy     # copy instead of symlinking
```

It checks for missing Arch packages (`hyprland`, `waybar`, `rofi`, `kitty`, `nvim`, `btop`, `cava`, `zsh`, `zellij`, `pipewire`, etc.), backs up any conflicting files in `~/.config` to `*.bak.<timestamp>`, links everything cleanly, and reloads Hyprland if running.

## how i use it

since `~/.config` is the repo itself, you can just run git inside any tracked folder:

```bash
cd ~/.config/hypr
git diff
git commit -am "tweak" && git push
```

if i want to track something new i just whitelist it in [`.gitignore`](./.gitignore) with `!/thing/`.
