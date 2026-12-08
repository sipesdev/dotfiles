-- Discord Rich Presence for Neovim, through Vesktop's arRPC socket ($XDG_RUNTIME_DIR/discord-ipc-0).
-- It lives and dies with Neovim, so unlike the Emacs daemon there is no frame tracking to do.
return {
  "vyfor/cord.nvim",
  event = "VeryLazy",
  build = ":Cord update",
  opts = {},
}
