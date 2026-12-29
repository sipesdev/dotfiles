local function use_project_venv(_, config)
  local python = config.settings.python
  if python.pythonPath or not config.root_dir then
    return
  end
  local venv = vim.fs.find(".venv", { path = config.root_dir, upward = true, type = "directory" })[1]
  if venv then
    python.pythonPath = venv .. "/bin/python"
  end
end

return {
  {
    "neovim/nvim-lspconfig",
    opts = {
      servers = {
        -- from PATH, not Mason (pacman's copies in /usr/bin when Neovim starts outside an nvm shell)
        csharp_ls = { mason = false },
        pyright = { mason = false, before_init = use_project_venv },
        -- csharp_ls and pyright replace these
        omnisharp = { enabled = false },
        fsautocomplete = { enabled = false },
      },
    },
  },
  {
    "mason-org/mason.nvim",
    opts = function(_, opts)
      opts.ensure_installed = vim.tbl_filter(function(name)
        return name ~= "fantomas"
      end, opts.ensure_installed or {})
    end,
  },
  {
    "nvim-treesitter/nvim-treesitter",
    opts = function(_, opts)
      -- the Quickshell QML in this repo
      opts.ensure_installed = opts.ensure_installed or {}
      table.insert(opts.ensure_installed, "qmljs")
    end,
  },
}
