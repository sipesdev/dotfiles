# dotfiles

Framework 16 · Arch · Hyprland · Quickshell — managed with [GNU Stow](https://www.gnu.org/software/stow/).

![Desktop — Hyprland + Quickshell, matte black](assets/screenshot.png)

## About
This is my personally managed dotfiles for my Arch Linux installation. It comes with my Quickshell bar (per-module drawers for bluetooth, network, audio, display and power), GTK color overrides, my custom Kvantum theme, and a helper script for searching the local `arch-wiki-docs` for LLM searching.

## Packages
- `hypr`       → `~/.config/hypr`        (Hyprland Lua config)
- `quickshell` → `~/.config/quickshell`  (bar: per-module drawers -- bluetooth, network with live stats, audio, display, power)
- `localbin`   → `~/.local/bin`          (helper scripts; `network-probe` feeds the network drawer)
- `webapps`    → web2app PWA launchers + icons
- `shell`      → zsh/bash rc files
- `gtk`        → `~/.config/gtk-3.0`, `~/.config/gtk-4.0`  (matte-black GTK3/GTK4 overrides)
- `qt`         → `~/.config/{qt5ct,qt6ct,Kvantum}`         (Kvantum matte-black for Qt5/Qt6)
- `uwsm`       → `~/.config/uwsm/env`                      (login-phase env; activates the Qt theme)
- `kitty`      → `~/.config/kitty`, `~/.config/xdg-terminals.list`  (matte-black terminal; JetBrainsMono Nerd Font)
- `nvim`       → `~/.config/nvim`  (LazyVim config with the matte-black theme built from the Kitty palette; runs in herdr next to Claude Code and acts as its IDE)
- `etc`        → `/etc/NetworkManager/conf.d` (root; applied by `make dns`, not stowed)

Not stowed: `etc/` (root config, applied by `make dns`), `docs/` (`system-changes.md` records changes to untracked system files) and `tests/` (`make test` runs the pure-JS models behind the bar, the agent scripts and the Neovim helpers; `make nvim-check` exercises the live Neovim config).

## Deploy on a new machine
```sh
sudo pacman -S --needed stow git adw-gtk-theme papirus-icon-theme kvantum kvantum-qt5 qt5ct qt6ct hyprland quickshell kitty neovim lazygit tree-sitter-cli npm unzip pyright rust-analyzer ripgrep fd
git clone git@github.com:sipesdev/dotfiles.git ~/Projects/dotfiles
cd ~/Projects/dotfiles && bash install.sh   # or: make stow
make dns                                    # root: Cloudflare DNS for every connection (etc/NetworkManager/conf.d/20-dns.conf)
paru -S csharp-ls                           # AUR: the C# language server, run from PATH; its dotnet dependency is what Mason's csharpier needs
                                            # (needs an AUR helper such as paru installed first, or build csharp-ls with makepkg)
make nvim-bootstrap                         # first run only: install the lockfile's plugins, Mason tools and treesitter parsers
```

`make dns` installs the NetworkManager global-DNS override (`1.1.1.1` / `1.0.0.1`, overriding
DHCP for every present and future connection -- no switcher by design) and reloads NetworkManager.
Verify with `grep nameserver /etc/resolv.conf`; if the reload did not take, `sudo systemctl restart NetworkManager`.

## License
Released under the [GNU General Public License v3.0](LICENSE).