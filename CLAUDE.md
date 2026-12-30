# dotfiles — project guide

GNU Stow-managed dotfiles for a **Framework 16** (Ryzen AI 9 HX 370 / Radeon 890M) running
**Arch + Hyprland + Quickshell** — a "matte black" daily driver and the owner's primary machine.
Backed up to a **public** GitHub repo (`github.com/sipesdev/dotfiles`).

## How Stow wiring works here (read this first)

Every package is stowed with `--no-folding --target=$HOME`, so each tracked file in `~/.config/...`,
`~/.local/...`, and `~/` is a **symlink into this repo**. A symlink is not a copy — the repo file and the
live config file are the **same inode**. Consequences:

- **Editing a file here is already live.** There is no "deploy" step for content edits. Do NOT run
  `make stow` after editing a file — the link already exists.
- **Edit files at the repo path** (`~/Projects/dotfiles/...`), not through the `~/.config/...` symlink.
  An editor that saves atomically (write temp + rename over) can replace the symlink with a plain file and
  silently break the stow link. Editing the real file in the repo avoids this.
- After editing, **reload the affected app** (see below) — saving updates the file, the app still needs to
  re-read it.

### When stow IS needed (structural changes only)
| Situation | Command |
|---|---|
| Fresh machine after `git clone` | `make stow` (or `bash install.sh`) |
| Added a **new file** to a package, or a **new package** | `make stow` |
| **Renamed / moved / deleted** repo files | `make restow` (prunes dead links) |
| Preview without changing anything | `stow -n -v <pkg>` |
| A real file is blocking a symlink | `stow --adopt <pkg>` |

`make` targets: `stow`, `restow`, `unstow`, `list`. `PKGS` lives in the `Makefile` — update it when adding
a package.

## Packages
- `hypr`       → `~/.config/hypr`              (Hyprland config — **Lua**, see below)
- `quickshell` → `~/.config/quickshell`        (bar + control center — Quickshell 0.3.0 QML)
- `localbin`   → `~/.local/bin`                (helper scripts)
- `webapps`    → `~/.local/share/applications` (web2app PWA `.desktop` launchers + `icons/`)
- `shell`      → `~`                            (`.zshrc`, `.zprofile`, `.bashrc`, `.bash_profile`)
- `gtk`        → `~/.config/gtk-3.0`, `gtk-4.0` (matte-black GTK3/GTK4 overrides — see theming below)
- `qt`         → `~/.config/qt5ct`, `qt6ct`, `Kvantum` (Kvantum matte-black for Qt5/Qt6)
- `uwsm`       → `~/.config/uwsm/env`           (login-phase session env; **activates** the Qt theme)
- `kitty`      → `~/.config/kitty`, `~/.config/xdg-terminals.list` (matte-black terminal, the only one installed; `JetBrainsMono Nerd Font`, matches the Quickshell `Theme.qml` system font; Kitty graphics pass through herdr, so images render in panes; xdg-terminals.list excludes kitty-open.desktop, Kitty's URL opener, which uwsm's terminal search would otherwise pick; `kitty_mod+z` is unmapped so Ctrl+Shift+Z reaches Neovim as redo)
- `steam`      → `~/.local/share/applications/steam.desktop` (shadows the vendor launcher so every entry point starts Steam with `-pipewire`, the Wayland portal capture path for Remote Play)
- `nvim`       → `~/.config/nvim`              (LazyVim config; Claude Code's IDE from a herdr pane — see Neovim below)
- `agents`     → `~/.agents/skills`             (cross-harness agent skills; `make agents-setup` links them into `~/.claude/skills`)
- `systemd`    → `~/.config/systemd/user`, `~/.config/environment.d` (the crash-watch unit, enabled once via `make agents-setup`; the user-manager PATH, `~/.local/bin` — uwsm exports the login shell's PATH over it, so `uwsm/env` prepends the same)

## Theming (`gtk/`, `qt/`, `uwsm/`) — matte black across toolkits
GTK apps use `adw-gtk3-dark` recolored to matte black by `gtk-3.0/gtk.css` + `gtk-4.0/gtk.css`
(`#121212` bg / `#bebebe` fg / `#e68e0d` accent). Qt apps use the **Kvantum** style (`MatteBlack`
theme) selected via `qt5ct`/`qt6ct`; the same palette drives `Kvantum/MatteBlack/MatteBlack.kvconfig`.
The Quickshell SNI tray context menus are native Qt `QMenu`s (see Quickshell note), so they follow the
Qt/Kvantum style — fixing Qt fixes the tray menus. What makes Qt actually load this: the env vars
`QT_QPA_PLATFORMTHEME=qt6ct` and `QT_STYLE_OVERRIDE=kvantum`, set in **both** `uwsm/env` (login-global)
and `hypr/modules/envs.lua` (in-session).
- **Kvantum owns the Qt palette; qt6ct is fonts/icons only.** `qt5ct/qt6ct.conf` set
  `custom_palette=false` + `style=kvantum` so the `MatteBlack` Kvantum theme is the single color
  source. Setting `custom_palette=true` layers qt6ct's `MatteBlack.conf` palette on top of Kvantum
  and produces "off" widget colors (wrong selection/disabled/menu tints) — don't re-enable it.
  (Omarchy themes Qt the same way: Kvantum-only via `QT_STYLE_OVERRIDE=kvantum`, no qt6ct palette.)
- **Do NOT edit via the qt6ct / Kvantum Manager GUIs.** Their atomic save replaces the stow symlink
  with a real file (silently de-stows it) and re-adds a volatile `[SettingsWindow]` geometry block to
  `qt6ct.conf`. Patch the repo files directly; if a GUI broke a link, re-`mv` the file in and `make stow`.
- The `MatteBlack` Kvantum theme is **vendored from [KvLibadwaita](https://github.com/GabePoel/KvLibadwaita)**
  (its `KvLibadwaitaDark` variant) — a libadwaita-style theme with flat widgets and rounded GTK-like
  menus. Earlier bases were rejected: `KvDark` was 3D/beveled; `KvGnomeDark` had blue baked into its
  SVG and non-rounded menus. Both `MatteBlack.svg` and `MatteBlack.kvconfig` are **real files** (not
  symlinks; self-contained, won't auto-update on `kvantum` upgrades) that were **recolored** from
  KvLibadwaita's mid-grey + blue to the matte `#121212` ramp + `#e68e0d` orange accent by a
  single-pass regex hex remap of the SVG + kvconfig; the script that did it is not in this repo.
  KvLibadwaita is a user-space theme (no system package); it is NOT a dependency once vendored.
- **Reload:** GTK/Qt do **not** hot-reload — relaunch the app. New env vars need a **re-login** (or a
  Quickshell process restart for the tray menus); `hyprctl reload` is not enough.
- **LibreOffice** is pinned to the `gtk3` VCL backend (`SAL_USE_VCLPLUGIN=gtk3` in both env files) so it is
  a GTK3 app for theming purposes — its menus, dialogs and toolbars read the stowed `gtk-3.0/settings.ini`
  + `gtk.css`, nothing LibreOffice-side is configured. Nothing under `~/.config/libreoffice` is stowed:
  LibreOffice rewrites `registrymodifications.xcu` atomically and would de-stow it. Icon theme left on auto
  (Colibre Dark), no grammar checker — both by choice. Spellcheck/hyphenation are plain packages
  (`hunspell-en_us`, `hyphen-en`) found via the compiled-in `/usr/share/{hunspell,hyphen}` paths — nothing
  to enable.
- **Spotifast** (`spotifast-bin`, egui — neither GTK nor Qt) takes a JSON palette:
  `spotifast/.config/spotifast/themes/Matte Black.json`, the output of the app's own Omarchy template
  (`/usr/share/spotifast/omarchy/spotifast.json.tpl`) for `#121212` / `#bebebe` / `#e68e0d`. `spotifast/` is
  **not** in `PKGS`: the app skips symlinks in its themes folder, so `make spotifast-theme` installs a real
  copy — re-run it after editing the repo file. Select it once in Settings → Appearance (`custom_theme` in
  `settings.json`, which the app rewrites — not tracked). Album-art tinting (`accent_from_art`) is a separate
  toggle: while on, pages and the player bar take the cover's colour; off gives fixed matte black throughout.

## Hyprland (`hypr/`) — it's Lua, not hyprlang
This build is configured in **Lua**, not the usual `.conf`/hyprlang. `hyprland.lua` is the entry point; it
loads `modules/*.lua` by **absolute path via `loadfile()`** (plain `require("modules.x")` does not resolve
in this build — don't use it). Modules: `animations, autostart, bindings, envs, input, looknfeel, monitors,
qconsole, windowrules`. The API surface (the `hl` global, `hl.bind`, `hl.dsp.*`) is described in the stub at
`/usr/share/hypr/stubs/hl.meta.lua` — consult it before guessing API shape. This applies to
`hyprctl dispatch` too: it evaluates its argument as Lua (`hyprctl dispatch 'hl.dsp.dpms("off")'`);
classic hyprlang forms like `hyprctl dispatch dpms off` fail to parse on this build. Also present:
`hypridle.conf`, `hyprlock.conf`, `hyprpaper.conf`, `wallpapers/`.
- `modules/qconsole.lua` — the Quake agent console: `SUPER+grave` toggles the dimmed special workspace
  `special:console`, seeded on first open with `agent --inline` (class `agent-console`). It is **tiled**
  and sized by the workspace's bottom gap (top half of the usable area), recomputed on monitor focus and
  layout changes; a window rule would freeze that size at map time, so don't reach for one.
- `SUPER+SHIFT+A` runs `~/.local/bin/agent`, whose terminal (class `agent-tui`) the `float-agent-tui` rule
  floats and centers at 60% x 60% — a different class from the console precisely so it is not floated.
- **eDP-1 is off while docked.** `uwsm/env` exports `EGPU_PRESENT` + `EGPU_DISPLAYS` (from
  `egpu-drm-devices`) at login and `modules/monitors.lua` turns both into a `disabled` rule on eDP-1:
  the panel is never enabled and never part of a dpms cycle — the cross-GPU blit aquamarine#324
  wedges. Lock-out guard: docked with nothing plugged into the eGPU keeps the panel on. To keep it
  anyway, set `EGPU_DISPLAYS=0` in `uwsm/env` and re-login; **never re-enable eDP-1 live** in a docked
  session on aquamarine 0.14.0. `egpu-dpms-guard` skips dpms-off only while docked with the panel
  still enabled.
- **eDP-1 drops to 60 Hz on battery while undocked** (165 Hz on AC; about 1 W saved). `modules/monitors.lua`
  picks the rate from `/sys/class/power_supply/ACAD/online` at load, and a 5 s `hl.timer` re-applies the
  rule when that flips (Hyprland has no power-supply event; each switch is a modeset, so the panel blinks
  once). Docked (`EGPU_PRESENT=1`) the rate is never touched.

**Reload:** `hyprctl reload`.

## Quickshell (`quickshell/`) — 0.3.0, hand-written QML
No `qmldir`. `Theme.qml`, `Sys.qml`, `Notifs.qml`, `Launcher.qml` and `Osd.qml` are `pragma Singleton`, auto-resolved by filename.
`shell.qml` carries `//@ pragma UseQApplication` (required for native SNI tray context menus). `Sys.qml`
holds cross-component state (ethernet/Wi-Fi hand-off, native NetworkManager and BlueZ state; auto-brightness owns the `autobrightness`
process).

**Do not trust the hot reload.** Quickshell watches the *inode*, and an editor that saves atomically
(write temp + rename — which includes most tools) replaces it, so the watcher ends up on a deleted file:
the FIRST save reloads, every save after it is silently ignored and you are testing stale QML. Restart
instead, and verify:

    pkill -x quickshell; sleep 1; setsid nohup quickshell >/dev/null 2>&1 < /dev/null &

Verify with `quickshell log` (the running instance sends stdout/stderr to `/dev/null`, but logs persist on
disk): look for `Configuration Loaded` with no `error` lines after it — ignore the recurring
`dbus`/`StatusNotifierItem`/`portal` warnings, which are benign.

### Bar modules (`BarDrawer` / `BarIcon`)
The right cluster is one pill per module (`BarIcon`; `Battery.qml` for power) and one drawer per
module: `BluetoothDrawer`, `NetworkDrawer`, `AudioDrawer`, `DisplayDrawer`, `PowerDrawer`, `AgentsDrawer`, all
`BarDrawer { barWindow: bar; key: "<name>"; anchorItem: <pill> }`. `BarDrawer.qml` owns the
popout shell (welded under the bar, `reveal` slide, `DrawerShadow`, focus grab); `Bar.qml` owns
arbitration: `openPopout` holds the open key, pills call `togglePopout(key)`, a drawer's grab
calls `closePopout(key)`, and a drawer is `shown` exactly while `openPopout === key` (never write
`shown`). The bar window is inside every grab so pill clicks never clear it. `Sys.qml` exposes the
native NetworkManager / BlueZ state (`wifiDevice`, `wifiNetwork`, `wifiStrength`, `btAdapter`,
`btConnected`) that both the pills and drawers read, owns Bluetooth power (`setBluetoothPower`, via the
rfkill soft block so the choice survives a reboot) and the one discovery session every monitor's Bluetooth
drawer shares (`btDrawersOpen`, `btOwesDiscoveryStop`: scan only while a drawer is open, stopped after
close against BlueZ's confirmed state) and the `bt-agent` pairing agent, which runs only for that same
window (`btAgent`, `running: btWantsDiscovery`); it is not autostarted. Stopping a `Process` sends
SIGTERM, which `bt-agent` catches without ever exiting, so the close also sends it SIGINT — drop that and
the auto-accept agent outlives the drawer, orphaned, one more per open.
It also owns the agents usage records (one `AgentRecord.qml`
`FileView` per file under `~/.local/state/agents/usage/`, the 900 s `agent-usage-update` poller, a 30 s
retry when a collector advises one, and `launchAgentTerminal()`); the agents pill is **hidden** unless some
record reports `ready`, and right-clicking it launches the agent terminal. Primitives: `DrawerHero`,
`SectionHeader`, `ListRow`, `SliderRow`, `TogglePill`/`ToggleRow`, `Pill`, `PowerBtn`, `BarSlider`. Logic
that can be pure lives in `NetModel.js` / `AudioModel.js` / `PowerModel.js` / `BtModel.js` /
`AgentModel.js` / `LauncherModel.js` / `ListSync.js` (in-place `ListModel` updates, so list delegates and their hover survive a
refresh) and is tested by `make test` — node over `tests/quickshell/`, python over `tests/agents/` (the
collectors' pure functions); both trees sit deliberately outside every stow package. The network drawer
polls `~/.local/bin/network-probe` (1.5 s) only while open; the agents drawer asks Sys for a
`--limits-only` refresh when it opens and a `--force` one from its header refresh button (dimmed, and a
no-op, while an update is already running).

### Launcher (`Launcher.qml` / `LauncherWindow.qml`)
The app launcher (`SUPER+SPACE`, and the Arch button in the bar) replaces Walker and its Elephant backend:
neither is bound or started, so nothing outside Quickshell is involved. `Launcher.qml` is a
`pragma Singleton` owning `opened` / `query` / `apps` / `calcExpr` / `calcText`; `LauncherWindow.qml` is
its view, one fullscreen `PanelWindow` declared once in `shell.qml` that shows on the focused monitor. It
lists **apps only** (`DesktopEntries`), ranked by `LauncherModel.js`, whose search half is ported from
`basecamp/omarchy` (`shell/services/AppSearch.js`, MIT) so scoring matches Omarchy; the pure logic is
tested by `make test` (`tests/quickshell/launchermodel.test.js`). Enter launches through
`uwsm-app -- <id>.desktop`, so the app is its own systemd scope and outlives the shell.
- **Calculator row:** a bare query only counts as math when it has a digit plus an operator, a paren or
  ` to ` (so `steam 2` or a year does not spawn `qalc`); a leading `=` forces it for anything. It runs
  `qalc -t -s "unicode off" -- <expr>`, one process at a time, latest expression wins, and the previous
  result stays up until the new one lands. Each run is capped at 2 s (`qalcLimit`, SIGTERM; qalc's own
  `-m` would print `aborted` as if it were a result), after which the row hides. Enter on the row copies
  the result with `wl-copy -n`. A one-off `qalc -e 1+1` at shell start refreshes the cached exchange
  rates (what Elephant's calculator did), so the first currency query is not stale.
- **Control:** `qs ipc call launcher toggle|open|close` (the Hyprland bind runs `toggle`, so a repeat
  press closes it, like Walker's `close_when_open`).
- **Window:** Overlay layer that fades in and out over `Theme.animMed` (`reveal`, as in `BarDrawer`:
  the surface stays mapped until the fade-out ends). Keyboard focus is Exclusive only while open and
  drops to None the moment it closes: Hyprland refuses focus to a window that maps under an exclusive
  layer and hands it back to the previous window on unmap, so holding it through the fade would open a
  fast app unfocused (measured 2026-10-16). `Launcher.opened` becoming true makes `Bar.qml` close any
  open drawer, so a popout never sits under the overlay.
- Every desktop-entry string, the query and the qalc output are `textFormat: Text.PlainText`
  (`.desktop` files are third-party). Like everything under `quickshell/`, restart Quickshell and check
  the log after an edit.

### Volume OSD (`Osd.qml` / `OsdWindow.qml`)
A display-only popup in the style of the macOS volume HUD: the audio drawer's OUTPUT (or INPUT) header and
`SliderRow` on their own, sliding out of the bar under the audio pill and back after 1.5 s (`Osd.timeout`;
each press restarts it, so a held key keeps it up). Only the keybinds raise it: the volume and mute keys in
`modules/bindings.lua` append `&& qs ipc call osd output` to their `wpctl` (mic mute: `osd input`), so the
drawer slider and the pill wheel never do. `Osd.qml` holds `kind` / `shown` and the `osd` IPC target;
`OsdWindow` is declared in `Bar.qml`, one per screen, and shows on the focused monitor only. It has
`mask: Region {}` (click-through, no keyboard), stays down while that bar's audio drawer is open (the
drawer's slider already moves), holds the notification stack like a popout, and moves to the Overlay layer at
the top of the screen under a fullscreen window, as `NotificationLayer` does.

### Notifications (`Notifs.qml`) — Quickshell owns the bus, not mako
`Notifs.qml` is the notification daemon: it owns `org.freedesktop.Notifications`, caps Normal and Low
notifications at 8s, and holds arrivals while a popout is open. Every sender-chosen string the shell
renders (notification summary, app name, body, action labels; SSIDs, Bluetooth and PipeWire names;
usage-record text) is `textFormat: Text.PlainText` — Qt's default `AutoText` parses HTML, and an `<img>`
in an SSID or a summary would make the bar fetch it. Notification images pass `NotifModel.localImage`,
which drops every non-local scheme, including one smuggled inside an `image://` provider path.
**Critical urgency is exempt from the
cap** — a critical card never starts its countdown and stays until clicked or dismissed (overflow past the
5 visible cards is the escape valve that stops the stack jamming). Two senders go critical: `crash-watch`,
whose sticky toast is the click target, and `/usr/bin/uwsm-app`, which sends one when an app fails to launch
(`agent` starts through it) — sticking is right for both. **Never leave that bus name unowned** — D-Bus then
returns `ServiceUnknown` and some apps abort rather than degrade, so any config error that stops Quickshell
loading also takes notifications down with it. Check with `busctl --user list | grep -i Notifications`.

**Screen-share mute:** while xdph's ScreenCast stream node exists (PipeWire `node.name`
`xdg-desktop-portal-hyprland`, `Video/Source`), Normal and Low arrivals are expired unseen, and Critical ones
and the cards already on screen are held until the share ends. That covers every portal share (Zoom, Meet,
Slack, Vesktop, OBS). Do not switch it to Hyprland's `screencast` / `screenshare.state` events: they are
frame-driven (a 500 ms stop timer), so a static screen reads as stopped. The webcam is also a `Video/Source`,
so the name match in `NotifModel.isScreenCast` is load-bearing.

mako is **uninstalled** (`pacman -Rns mako`); **do not reinstall it**. Its package ships a D-Bus service file
claiming `org.freedesktop.Notifications`, so an installed mako can always be activated into an unowned bus
and take it from Quickshell. Masking mako or dropping its autostart line does not prevent that.

Quickshell is therefore the only notification daemon on the box, and there is deliberately no fallback: if
it fails to load, notifications are down until it loads again. That is what makes a config error under
`quickshell/` more expensive than it looks — restart it and check the log (above) after any QML edit.
A restart does not lose a *pending* crash toast: `crash-watch`'s `notify-send` is blocked waiting for
the click and libnotify never returns once the server that showed the toast is gone, so `crash-watch`
polls the bus name's owner while it waits, kills the stranded waiter when a new connection holds the
name, and shows the toast again on the new server (ten rounds at most). `agent-crash <pid>` by hand
against the PID in `coredumpctl list` remains the fallback.

## Neovim (`nvim/`) — LazyVim in herdr, Claude Code's IDE
Terminal Neovim (0.12) on **LazyVim**, stowed as `nvim` → `~/.config/nvim` in the LazyVim starter layout.
Neither LazyVim nor lazy.nvim is vendored: `lua/config/lazy.lua` bootstraps lazy.nvim from its `stable`
branch and lazy.nvim fetches the rest into `~/.local/share/nvim` (untracked). The LazyVim extras (claudecode,
dap and test core, neo-tree, inc-rename, the dotnet / python / rust / typescript / json / yaml / markdown /
git langs) are `import`ed in `lua/config/lazy.lua`; every override or addition is one file per concern in
`lua/plugins/` (`claude`, `colorscheme`, `discord`, `git`, `lang`, `menu`, `neo-tree`); logic that can be
pure lives in `lua/user/` (`menu.lua` builds the right-click items, `herdr.lua` picks the Claude pane) so
`make test` can run it headless.
- **Stow-safe writes.** `lazy-lock.json` and `lazyvim.json` are tracked. lazy.nvim and LazyVim write them in
  place (no atomic rename), so the stow links survive, and `:Lazy update` shows up as a repo diff to commit.
  Edit the config at the repo path anyway.
- **Language servers.** `csharp_ls` and `pyright` come from PATH (`mason = false`: pacman's `pyright` and the
  AUR's `csharp-ls`, both in `/usr/bin`) and rust-analyzer from PATH via rustaceanvim; everything else is
  Mason's. csharp-ls rather than the dotnet extra's omnisharp because it is already installed and is the
  server used before the move; `lua/plugins/lang.lua` sets `omnisharp` and `fsautocomplete` to
  `enabled = false` and drops `fantomas` from Mason's list. pyright has no `textDocument/implementation` (Go
  to Implementation in Python finds nothing, and the menu hides it); basedpyright has had it since 1.34
  (`vim.g.lazyvim_python_lsp = "basedpyright"`, with `typeCheckingMode = "standard"` to keep pyright's
  diagnostics), and pyright was kept by choice on 2026-12-07. pyright does not look for a virtualenv itself
  and would report every third-party import as unresolved, so `lang.lua` points it at the nearest
  `.venv/bin/python` at or above the project root when it starts, even over a shell-activated env (as uv
  does); a `<leader>cv` pick (venv-selector, remembered per project) wins, and `:lsp restart` picks up a
  `.venv` created later. TypeScript is `vtsls` through Mason, so
  pacman's `typescript-language-server` is no longer used by anything here. `lang.lua` also adds the `qmljs`
  parser for the Quickshell QML. LazyVim installs missing parsers asynchronously at startup and quitting a
  short session kills the in-flight compiles (c_sharp, fsharp and gitcommit are the slowest), so a fresh
  clone runs `make nvim-bootstrap`, which waits for every Mason package and parser. It runs `Lazy! restore`,
  so it installs the plugin commits in `lazy-lock.json` rather than updating them, and it fails fast: exit 1,
  listing whatever did not install. It needs `unzip` (Mason's codelldb and stylua) and dotnet (Mason's
  csharpier is a NuGet package), which arrives only as a dependency of the AUR `csharp-ls`, so install that
  first (the README deploy block orders it so). The script runs through `--cmd`
  (`nvim --headless --cmd "luafile tests/nvim/bootstrap.lua"`, which the make target does) because lazy.nvim
  installs missing plugins at startup and then rewrites `lazy-lock.json` from whatever it checked out; the
  script snapshots the file before `init.lua`, restores the snapshot's pins, names any plugin left off its
  pin, and leaves the file byte-identical. Run with `-c` it refuses.
- **Theme.** `colors/matteblack.lua` is tokyonight `night` re-paletted in `on_colors` with the `kitty.conf`
  colours (keep the two in step; the terminal colours are `kitty.conf` color0-15, so `:terminal` looks like a
  Kitty window). tokyonight computes `util.bg`, `util.fg`, its 16 terminal colours and the rainbow before
  `on_colors` runs, so the file overrides those explicitly; the lualine theme
  (`lua/lualine/themes/matteblack.lua`) is built straight from the palette because calling tokyonight's own
  lualine theme re-runs its colour setup and resets `util.bg`. The background is transparent so Kitty's
  opacity shows through.
- **Claude Code as the IDE.** `claudecode.nvim` runs with `terminal.provider = "none"`: Claude Code lives in
  its own herdr pane and Neovim only serves the IDE protocol. Its WebSocket server writes
  `~/.claude/ide/<port>.lock` naming Neovim's pid and cwd; `claude --ide` (which `agent` passes) connects at
  startup only when exactly one IDE serves the cwd, and `/ide` connects by hand. The LazyVim extra lazy-loads
  on its keys, so no server would exist until a key press; `lua/plugins/claude.lua` loads it on `VeryLazy`
  instead, opens diffs in a new tab (`diff_opts.open_in_new_tab`) and disables the extra's terminal keys
  (`<leader>ac` / `ar` / `aC`). Keys: `<leader>ab` adds the buffer, `<leader>as` sends the selection (adds the
  file in neo-tree), `<leader>aa` / `<leader>ad` accept / deny the diff (in the diff tab `:w` accepts and `:q`
  rejects), `<leader>aS` shows status, and `<leader>af` focuses the Claude pane: `user/herdr.lua` runs
  `herdr agent list` and takes the claude agent in the same herdr tab first, then one in the same cwd. After a
  send, `User ClaudeCodeSendComplete` focuses that pane once per send (the event fires once per file, so a
  pending flag plus `vim.schedule` coalesces them). Two Claude sessions in the same directory both connect
  to one Neovim at once. Claude Code opens a proposed edit as a Neovim diff only when it asks permission for
  the edit; `agent` starts it in auto mode, which approves edits in the working directory without asking, so
  no diff tab appears there. Shift+Tab once switches the session to default mode (ask before edits), and
  `/config` "Diff tool" must be `auto` for diffs to go to the IDE.
- **`ide-wait` and the layouts.** The `hdl` / `tdl` AI panes run `ide-wait <dir> 10; <ai>`. The editor
  pane's command is queued into `hdl`'s own shell and only runs after `hdl` returns, so without the wait
  Claude would start before Neovim's server exists and miss the `--ide` auto-connect; the wait is bounded at
  10 s and the AI starts regardless.
- **Right-click and ctrl+click.** Right-click opens an `nvzone/menu` popup (`lua/plugins/menu.lua`; items in
  `lua/user/menu.lua`): only the LSP actions an attached client supports (definition, implementation, type
  definition, references, rename, code actions; `client:supports_method` per item), plus Format Document
  always, since it goes through LazyVim's formatter chain; Send Selection to Claude, Cut and Copy in Visual
  mode; Paste; Add File to Claude. In neo-tree it shows the tree's own list instead (`TREE_GROUPS`), each
  item only when the clicked source has its command; nvzone/menu's bundled tree menu is not used, because it
  calls commands neo-tree lacks (its Delete never worked) and is unmaintained. Tree items run as key input
  with the tree focused (`as_keypress`), because neo-tree's fuzzy popups open in Normal mode from a scheduled
  callback, and a right-click on the tree always moves the cursor to the clicked file, which is what the items
  act on. nvzone/menu acts on button press, so `open_at_mouse` discards the drag and release of a click that was
  pressed on the menu; otherwise they reach the window behind it (a one-cell nudge undid the click). It goes by
  where the button was pressed, never by the plugin's `menu.state`, which stays set after `<C-w>o` or a tab
  change removes the menu. From
  Visual mode the mapping leaves Visual first so `'<` / `'>` are the current selection and the items act on it
  (otherwise Cut acted on the previous selection). Ctrl+click jumps to the definition. herdr shows its own menu for a plain
  right-click on a pane, so Neovim claims its pane: on `UIEnter` it runs
  `herdr pane input --pane $HERDR_PANE_ID --right-click pane` (helper `route_right_click` in
  `lua/user/herdr.lua`, autocmds in `lua/plugins/menu.lua`, augroup `user_herdr_right_click`) and gives the
  pane back with `--right-click herdr` on `VimSuspend` and `VimLeavePre` (`VimResume` claims it again);
  right-clicking the pane frame still opens herdr's menu, and shells and other panes keep it. Neovim hands
  back only a pane it claimed, so headless runs (bootstrap, `nvim-check`) and a Neovim started from `:!` or
  `system()` (which do not set `$NVIM`) never touch herdr; a Neovim in another Neovim's `:terminal` (`$NVIM`
  set) never claims. If Neovim dies without `VimLeavePre` its pane keeps the passthrough:
  `herdr pane input --current --right-click herdr` restores it.
- **VS Code keys.** `lua/config/keymaps.lua` maps Ctrl+C to copy into the `+` register (the selection in
  Visual mode, the current line in Normal mode) and Ctrl+V to paste it (Normal `"+P`; Visual `"+P`, which
  replaces the selection without overwriting the clipboard; Insert and the command line insert it literally).
  Ctrl+Q is Vim's built-in Visual-block alias (and literal insert in Insert mode) and takes over from Ctrl+V.
  Terminal mode is left alone so lazygit and shells still get Ctrl+C, and buffer-local `<C-c><C-c>` maps
  (Neogit's commit editor) still win. Ctrl+Z is undo (Normal `u`, Insert `<C-o>u` staying in Insert, Visual
  leaves Visual first) and Ctrl+Shift+Z redo (`<C-S-Z>`: Normal `<C-r>`, Insert `<C-o><C-r>`, Visual
  `<Esc><C-r>`); Ctrl+Z no longer suspends Neovim (`:suspend` still does), and neither key is mapped in
  terminal or command-line mode, so shells keep job control. Ctrl+Shift+Z reaches Neovim only because Kitty's
  default `kitty_mod+z` (`scroll_to_prompt -1`) is unmapped in `kitty.conf`, and inside herdr only because
  Neovim negotiates the Kitty keyboard protocol through herdr (otherwise it arrives as a plain Ctrl+Z).
  Tested by `tests/nvim/check_keymaps.lua` with an in-memory clipboard provider, so nothing reaches the
  Wayland clipboard.
- **Scroll-bound windows.** `keymaps.lua` also maps the Normal-mode mouse wheel: over a window that does not
  have focus but has `'scrollbind'` (both sides of a diffview or Claude diff), the wheel focuses it first and
  then scrolls, so the other side follows. Neovim syncs `'scrollbind'` only from the current window and the
  wheel scrolls whatever is under the pointer, so without it the two sides drift apart. Elsewhere, and in
  Visual and Insert mode, the wheel is unchanged. Covered by `check_keymaps.lua`.
- **Git.** lazygit on `<leader>gg` (LazyVim's default; its graph and Worktrees tab), Neogit on `<leader>gn`
  (`graph_style = "kitty"`), `<leader>gN` for the all-branches commit graph and `<leader>gw` for the worktree
  popup. Diff views come from `dlyongemallo/diffview-plus.nvim` (the maintained fork of diffview.nvim; the Lua
  module is still `diffview`) under `<leader>gv`: `o` working tree, `m` branch against the default branch,
  `h` / `H` file / repo history, `c` close. neo-tree shows git markers and `:Neotree git_status` lists the
  changed files; `lua/plugins/neo-tree.lua` shows hidden (filtered) items by default
  (`filesystem.filtered_items.visible = true`, the state `H` toggles to): dotfiles and gitignored files
  appear dimmed, and `H` hides them.
- **Discord presence.** `cord.nvim` on `VeryLazy` talks to Vesktop's arRPC socket
  (`$XDG_RUNTIME_DIR/discord-ipc-0`) and shows the file and workspace name, no buttons; it is cleared when
  Neovim exits. Vesktop is not autostarted and cord's reconnect is off by default, so `plugins/discord.lua`
  turns it on (5 s interval).
- **Checks.** `make test` runs `tests/agents/test_ide_wait.py` and `tests/nvim/test_{menu,herdr}.lua`
  (`nvim --clean -l`) with the other suites; `make nvim-check` runs
  `tests/nvim/check_{config,integrations,keymaps,lsp,tree_menu}.lua` headless against the live config, each with a
  throwaway `CLAUDE_CONFIG_DIR` (`check_integrations` refuses the real one, since claudecode.nvim would
  publish a lock Claude Code sessions then connect to). Both test trees, `tests/nvim/` and `tests/agents/`,
  sit outside every stow package.
- **Editor.** `EDITOR` / `VISUAL` are `nvim` (login copy in `uwsm/env`, in-session copy in `modules/envs.lua`),
  so `git commit` and the `.zsh_agents` editor panes open it. `SUPER+SHIFT+E` runs `kitty --class nvim nvim`;
  the launcher's Neovim entry is the vendor `nvim.desktop` (`Terminal=true`, so `uwsm-app` finds Kitty
  through `xdg-terminals.list`).

## Helper scripts (`localbin/`)
- `backlight` — the only writer of the panel backlight: `get` / `set N` (linear, 0-100 of the safe
  range; the Display drawer), `up` / `down` (the brightness keys; exponential steps as before),
  `set-exp N` (autobrightness). Caps at 98% of `max_brightness` because `amdgpu_bl1` goes dark
  (`actual_brightness` 0) from raw ~64880 up; "100" is the brightest the panel actually reaches.
- `bluetooth-power` — `on` / `off` via `rfkill unblock|block bluetooth` (BlueZ's Powered is not persisted;
  the block is). `on` waits for `Powered: yes`, falling back to `bluetoothctl power on`. Explicit
  direction only.
- `autobrightness` — ALS-driven backlight. Does a one-shot read of `/sys/.../in_illuminance_raw` at start
  (because `monitor-sensor` only emits on change), then streams. Started/stopped by `Sys.autoBrightness`.
  Applies levels via `backlight set-exp`.
- `egpu-drm-devices` — emits `AQ_DRM_DEVICES` (NVIDIA first when docked); `--present` = the NVIDIA
  eGPU is on the PCI bus, `--displays` = a monitor is attached to it. Both are exported by `uwsm/env`.
- `egpu-dpms-guard` — hypridle's dpms-off gate: skips the off only while docked with eDP-1 still
  enabled (the aquamarine#324 wedge), otherwise the dpms-off runs.
- `inhibit-lock [reason...]` / `release-lock` (zsh aliases `il` / `rl`) — take / drop a logind `idle`
  block lock held by the transient user unit `inhibit-lock.service`, so it outlives the terminal. hypridle
  honours it (`ignore_systemd_inhibit` defaults false): no dim, lock or dpms-off while held; sleep and
  lid-close are untouched. Re-running `inhibit-lock` swaps the reason. Check with `systemd-inhibit --list`.
- `archwiki` — searches/renders the offline Arch Wiki (`arch-wiki-docs` package, mirror under
  `/usr/share/doc/arch-wiki/html/en`). `archwiki <query>` searches, `-t` titles only, `-r` renders an
  article to plain text via `python` (no lynx/w3m/pandoc on this box).
- `network-probe` — default-route interface snapshot (iface/ip/gateway/rx/tx bytes + a 1.1.1.1 ping) as
  `key\tvalue` lines; nothing when there is no route.
- `agent` — launches the default coding agent auto-approved: the harness named in `~/.config/agent/default`,
  else the first of claude/codex/gemini on `PATH`. `--inline` stays in the current terminal, `--prompt "..."`
  seeds the first message; otherwise it opens a floating kitty (class `agent-tui`, see the window rule).
  It does **not** `cd` anywhere — launching from `$HOME` starts the agent in `$HOME` (by request; Omarchy
  hopped to `~/Projects` to dodge the harness's workspace-trust prompt, an accepted trade-off here). For
  claude it passes `--ide`, which connects to Neovim's IDE server at startup when exactly one serves the cwd
  and is a no-op otherwise.
- `ide-wait <dir> [timeout_seconds]` — blocks until a Claude Code IDE server serves `<dir>`: some
  `${CLAUDE_CONFIG_DIR:-~/.claude}/ide/*.lock` lists it in `workspaceFolders` (as given or as its realpath)
  and names a live `pid`; unreadable or malformed locks are skipped. Polls every 0.2 s, silent. Exit 0 on a
  match, 1 on timeout (default 10 s), 2 on a usage error, so callers branch on the status; the `hdl` / `tdl`
  AI panes run it before starting the agent. Tested by `tests/agents/test_ide_wait.py`.
- `agent-crash` — `agent-crash <pid> [name] [signal]`: turns a coredump PID into an AI diagnosis. Adds
  the `coredumpctl` timestamp, `cd`s to this repo (the only place the agent may fix) and points it at the
  `diagnose-crash` skill. Runnable by hand against any PID in `coredumpctl list`. The prompt marks
  everything beyond PID/name/signal as untrusted evidence; the skill says the same.
- `crash-watch` — follows the journal for systemd-coredump entries (run by `crash-watch.service`) and
  believes an entry only when its `COREDUMP_FILENAME` is an existing root-owned core under
  `/var/lib/systemd/coredump` whose name carries the same PID and was written in the last five minutes (the
  `COREDUMP_*` fields themselves are forgeable by any local process via the 666 journal socket), takes the
  program name from that file name, and raises one sticky critical toast per program per 60 s for *this
  user's* crashes; clicking it runs `agent-crash`. Waits for the notification bus first, so a quickshell
  crash still announces itself once the shell is back, and shows a pending toast again on the new server
  when the shell restarts under it.
- `agent-usage-update` + `agent-usage-{claude,codex,gemini}` — usage records for the agents pill/drawer, one
  JSON file per agent at `~/.local/state/agents/usage/<id>.json` (written atomically; `--force` bypasses the
  scan and probe caches, `--limits-only` is accepted for CLI parity but the incremental transcript scan is
  cheap enough to run anyway). A collector prints **nothing** when its CLI is absent, and the updater then
  deletes the stale record so the pill self-hides — adding an agent is adding a collector. The claude
  collector reads `~/.claude/.credentials.json` at runtime; the token rides in the `Authorization` header
  only and is never printed, logged, or written into the record. Codex/gemini are ported but unverified —
  neither CLI is installed here, so nothing below their absent-CLI gate has ever run.
- `herdr` — shadows `/usr/bin/herdr` with a copy (`~/.local/share/herdr-kitty/herdr`) whose panes answer
  XTVERSION as `kitty(1.0)` instead of `libghostty`, by a same-length byte swap. Claude Code picks image
  thumbnails by that answer alone (no env var overrides it, `CLAUDE_CODE_IMAGE_THUMBNAILS=1` included) and
  refuses versions as old as `kitty(0.4)`. Rebuilt whenever the package or the copy changes; if the swap
  fails it warns and runs stock herdr. A running herdr server keeps its old name until it is restarted or
  handed off (`herdr server live-handoff --import-exe ~/.local/share/herdr-kitty/herdr`).
- `lucion` — one Claude session at a time on the MacBook `lucion`: `acquire [--for ..] [--wait N] [--ttl N]`,
  `release`, `status`. The lease is `~/.local/state/claude/lucion-lease.json`; it belongs to
  `CLAUDE_CODE_SESSION_ID` (subagents share it) and stays with that Claude process (`CLAUDE_PID`) when `/clear`
  changes the ID. It is free once released, once its time runs out or once its session's process is gone: a
  session's lease is renewed by each ssh use; a person's lasts for its --ttl (default 30 min). `acquire` on
  your own lease keeps its `--for` and `--ttl` unless you pass them. A command that runs longer than the TTL
  needs a longer `--ttl`. The untracked `~/.ssh/config` enforces it for ssh, scp and rsync with this block above
  `Host lucion`; `Match exec` is evaluated even when a shared connection is open, which a `ProxyCommand` check
  is not:

      Match originalhost lucion exec "[ $CLAUDE_CODE_SESSION_ID ] && ! ~/.local/bin/lucion permit"
          ProxyCommand false
          ControlPath none

  Exit 3 = not reserved, 4 = reserved by someone else. Callers without a session ID (a person in a terminal)
  always pass, even when the command is missing or cannot start, and may release any lease. Tested by
  `tests/agents/test_lucion.py`.
- `web2app`, `web2app-remove`.

## Shell (`shell/`) — agent workspace layouts
`.zshrc` sources `.zsh_agents`, the layout helpers ported from Omarchy Quattro: herdr splits `hdl` / `hds` /
`hdlm` / `hsl`, their tmux twins `tdl` / `tds` / `tdlm` / `tsl`, and the alias `a` = `agent --inline`. Every
function opens with `emulate -L ksh` so the upstream bash (0-based arrays, word splitting) ports verbatim —
keep that line if you edit one. One deliberate divergence: `hdl`/`hds` end the editor pane's command with
`&& exec ${SHELL:-zsh}` so quitting the editor drops to a shell instead of tearing the pane down (the tmux
twins type into a persistent shell already and need no such thing). It is `&&`, not `;`: with `;`, a
suspended editor (Neovim's `:suspend`, or another `$EDITOR`'s Ctrl+Z) let zsh carry on to the `exec`, which
replaced the shell holding the stopped job, so `fg` had nothing to resume (verified 2026-12-07); a suspended
job's status (148) skips the `&&` arm, and a clean quit still lands in a fresh shell. The editor pane runs
`${EDITOR:-nvim} .` (`hds` and `tds` run `nvim .` outright), and the AI panes of `hdl` / `tdl` run
`ide-wait <dir> 10; <ai>` so the agent starts after Neovim's Claude IDE server is up (see Neovim above); only
`a` (`agent`) passes `--ide`, so `hdl claude` starts a plain `claude` that waits on `ide-wait` but does not
auto-connect, and `/ide` connects it. herdr (`herdr-bin`) is installed and is the daily multiplexer, run
inside Kitty; its config (`~/.config/herdr/config.toml`) is not tracked. In a bare Kitty shell
(`TERM=xterm-kitty`) `ssh` is `kitten ssh`, which copies Kitty's terminfo to the host; herdr panes are
`xterm-256color` and keep plain ssh. Panes that start optional tools (hunk, opencode) just print
command-not-found.

## Conventions
- **No emojis in any source file or comment** — hard rule, no exceptions.
- Match the existing style/formatting of the file you're editing; **patch the real file**, don't stack
  workarounds around it.
- Shell commands on this machine run under **zsh**: unquoted `$var` does **not** word-split — pass literal
  args (`stow ... hypr quickshell`) or use an array, not an unquoted list variable.

## Backup / secrets
**Public** GitHub repo (`sipesdev/dotfiles`, verified `gh repo view --json visibility` 2026-08-21) —
everything committed is world-readable: file contents, commit messages, PR bodies and review threads.
Fully-qualified issue references (`owner/repo#N`, or the full URL) in a PR body, commit message, or
comment autolink and post a permanent public "mentioned this" event on the upstream issue's timeline
(such events cannot be removed afterwards). Default
to the non-linking forms — a code span (`` `hyprwm/aquamarine#324` ``) or the bare `aquamarine#324` — and
use the autolinking form only when the mention is deliberately meant for upstream. **PWAs only, no project
source repos**. Only the named packages are stowed, and `.gitignore` backstops secrets (`.env`, keys,
`*_history`, caches). **Never commit tokens, keys, or passwords** — scripts here read credentials at
runtime (the Network drawer's inline prompt hands a Wi-Fi key to NetworkManager through Quickshell's
`connectWithPsk`, never on a command line), nothing is hardcoded. Keep it that way.
- **System files (`etc/`)** are not stowed: `make dns` installs `etc/NetworkManager/conf.d/20-dns.conf`
  with sudo (Cloudflare global DNS, no switcher by design); verify with `grep nameserver /etc/resolv.conf`.
  Root-owned files changed in place without being tracked (`/etc`, the ESP) are recorded in
  `docs/system-changes.md`, newest first; add an entry for every such change.
