-- Minimal runtime for headless test runs. Clones plenary into tests/.deps on
-- first use so the suite works on a machine that has no plugin manager.
local deps = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h") .. "/.deps"
local plenary = deps .. "/plenary.nvim"

if vim.fn.isdirectory(plenary) == 0 then
  vim.fn.mkdir(deps, "p")
  vim.fn.system({ "git", "clone", "--depth=1", "https://github.com/nvim-lua/plenary.nvim", plenary })
  -- PlenaryBustedDirectory recurses through every "*_spec.lua" file under the
  -- given directory with no way to exclude subpaths. Since plenary is vendored
  -- inside tests/.deps, its own bundled test suite would otherwise be swept
  -- into `make test` (and can fail for reasons unrelated to this plugin, e.g.
  -- curl_spec.lua's network-dependent tests). Drop it once, right after clone.
  vim.fn.delete(plenary .. "/tests", "rf")
end

vim.opt.runtimepath:append(plenary)
vim.opt.runtimepath:append(vim.fn.fnamemodify(deps, ":h:h"))
vim.opt.swapfile = false

-- The Makefile runs nvim with --noplugin (to keep the test env free of any
-- other locally installed plugins), which also blocks plenary's own
-- plugin/plenary.vim from auto-loading. Source it explicitly so the
-- PlenaryBustedFile/PlenaryBustedDirectory commands exist.
vim.cmd("runtime! plugin/plenary.vim")
