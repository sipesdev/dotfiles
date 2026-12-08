-- Discord Rich Presence for Neovim, through Vesktop's arRPC socket ($XDG_RUNTIME_DIR/discord-ipc-0).
-- It lives and dies with Neovim, so unlike the Emacs daemon there is no frame tracking to do. Vesktop is not
-- autostarted, so reconnecting is on (cord's defaults then retry every 5 s, including when the first connect fails).
return {
  "vyfor/cord.nvim",
  event = "VeryLazy",
  build = ":Cord update",
  opts = {
    advanced = { discord = { reconnect = { enabled = true } } },
  },
}
