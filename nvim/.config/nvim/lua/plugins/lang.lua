local function picked_python(client)
  for buf in pairs(client.attached_buffers) do
    local python = vim.b[buf].venv_selector_cached_applied
    if python then
      return python
    end
  end
end

local function project_venv_python(root_dir)
  local interpreter = ".venv/bin/python"
  local root = vim.fs.root(root_dir, function(name, dir)
    return name == ".venv" and vim.fn.executable(vim.fs.joinpath(dir, interpreter)) == 1
  end)
  return root and vim.fs.joinpath(root, interpreter)
end

local function use_python_env(client)
  if client.settings.python.pythonPath then
    return
  end
  local python = picked_python(client) or (client.root_dir and project_venv_python(client.root_dir))
  if python then
    client.settings = vim.tbl_deep_extend("force", client.settings, { python = { pythonPath = python } })
  end
end

return {
  {
    "neovim/nvim-lspconfig",
    opts = {
      servers = {
        -- from PATH, not Mason (pacman's copies in /usr/bin when Neovim starts outside an nvm shell)
        csharp_ls = { mason = false },
        pyright = { mason = false, on_init = use_python_env },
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
