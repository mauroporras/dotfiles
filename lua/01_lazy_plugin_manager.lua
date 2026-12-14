--  See:
--    `:h lazy.nvim.txt` or https://github.com/folke/lazy.nvim for more info
--
--  To check the current status of your plugins, run
--    :Lazy
--
--  You can press `?` in this menu for help. Use `:q` to close the window
--
--  To update plugins you can run
--    :Lazy update
local lazypath = vim.fn.stdpath("data") .. "/lazy/lazy.nvim"
if not (vim.uv or vim.loop).fs_stat(lazypath) then
  local lazyrepo = "https://github.com/folke/lazy.nvim.git"
  local out = vim.fn.system({ "git", "clone", "--filter=blob:none", "--branch=stable", lazyrepo, lazypath })
  if vim.v.shell_error ~= 0 then
    vim.api.nvim_echo({
      { "Failed to clone lazy.nvim:\n", "ErrorMsg" },
      { out, "WarningMsg" },
      { "\nPress any key to exit..." },
    }, true, {})
    vim.fn.getchar()
    os.exit(1)
  end
end
vim.opt.rtp:prepend(lazypath)

local ONE_DAY = 86400 -- seconds

-- Setup lazy.nvim
require("lazy").setup({
  spec = {
    -- import your plugins
    { import = "plugins" },
  },
  -- Configure any other settings here. See the documentation for more details.
  -- colorscheme that will be used when installing plugins.
  install = { colorscheme = { "catppuccin-nvim" } },
  -- full screen UI
  ui = { size = { width = 1, height = 1 } },
  -- automatically check for plugin updates
  checker = {
    enabled = true,
    frequency = ONE_DAY * 7,
  },
  -- No plugin needs luarocks.
  -- This stops `:checkhealth lazy` from reporting the
  -- missing hererocks fallback.
  rocks = { enabled = false },
})

-- vim:foldmethod=marker
