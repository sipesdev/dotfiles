# GNU Stow dotfiles. `make` (or `make stow`) symlinks every package into $HOME.
STOW := stow --no-folding --verbose --target=$(HOME)
PKGS := hypr quickshell localbin webapps shell gtk qt uwsm kitty steam gamemode mangohud dxvk agents systemd nvim

.PHONY: all stow restow unstow list test nvim-bootstrap nvim-check
all: stow
stow:   ; $(STOW) $(PKGS)
restow: ; $(STOW) --restow $(PKGS)   # prune orphaned symlinks after renames
unstow: ; $(STOW) --delete $(PKGS)
list:   ; @echo $(PKGS)
test:   ; node --test tests/quickshell/*.test.js && PYTHONDONTWRITEBYTECODE=1 python tests/agents/test_collectors.py && PYTHONDONTWRITEBYTECODE=1 python tests/agents/test_crash_watch.py && PYTHONDONTWRITEBYTECODE=1 python tests/agents/test_ide_wait.py && PYTHONDONTWRITEBYTECODE=1 python tests/agents/test_lucion.py && nvim --clean -l tests/nvim/test_menu.lua && nvim --clean -l tests/nvim/test_herdr.lua   # pure JS + collector models; no .pyc inside the stow package

# ── System (root) config that stow cannot deliver ────────────────
# Global DNS override for NetworkManager (Cloudflare). Not a stow package: needs root.
DNS_CONF := etc/NetworkManager/conf.d/20-dns.conf
.PHONY: dns
dns:
	sudo install -Dm644 $(DNS_CONF) /$(DNS_CONF)
	sudo nmcli general reload conf
	sudo nmcli general reload dns-full
	@grep nameserver /etc/resolv.conf

# ── Spotifast palette (a copy, not a stow link) ──────────────────
# Spotifast skips symlinks in its themes folder, so the matte-black palette is
# installed as a real file. Re-run after editing the repo copy; the running app
# picks the change up by itself (reload-themes is belt and braces).
SPOTIFAST_THEME := .config/spotifast/themes/Matte Black.json
.PHONY: spotifast-theme
spotifast-theme:
	install -Dm644 "spotifast/$(SPOTIFAST_THEME)" "$(HOME)/$(SPOTIFAST_THEME)"
	-spotifast reload-themes

# ── Agent plumbing stow cannot deliver ───────────────────────────
# Claude Code reads skills from ~/.claude/skills (a skill dir may be a
# symlink); ~/.claude itself is not stowed. Idempotent.
.PHONY: agents-setup
agents-setup:
	mkdir -p $(HOME)/.claude/skills
	ln -sfn $(HOME)/.agents/skills/dotfiles $(HOME)/.claude/skills/dotfiles
	ln -sfn $(HOME)/.agents/skills/diagnose-crash $(HOME)/.claude/skills/diagnose-crash
	systemctl --user daemon-reload
	systemctl --user enable --now crash-watch.service
	systemctl --user is-active crash-watch.service

# ── Neovim (LazyVim) ─────────────────────────────────────────────
# nvim-bootstrap installs plugins, parsers and Mason tools headless (first run
# after a fresh clone). nvim-check exercises the live config; check_integrations
# refuses to run without a throwaway CLAUDE_CONFIG_DIR, hence the mktemp.
nvim-bootstrap:
	nvim --headless --cmd "luafile tests/nvim/bootstrap.lua"

nvim-check:
	@d=$$(mktemp -d); trap 'rm -r "$$d"' EXIT; \
	for t in check_config check_integrations check_keymaps check_lsp check_tree_menu; do \
		CLAUDE_CONFIG_DIR="$$d" nvim --headless -c "luafile tests/nvim/$$t.lua" || exit 1; \
	done
