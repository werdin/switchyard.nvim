-- Minimal runtime for headless test runs. Clones plenary into .deps at the
-- repo root on first use so the suite works on a machine that has no plugin
-- manager. Kept outside tests/ so PlenaryBustedDirectory's recursive spec
-- scan of tests/ never sweeps up plenary's own bundled test suite.
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")
local deps = root .. "/.deps"
local plenary = deps .. "/plenary.nvim"

-- Gate on a marker that proves a *complete* install (plenary's own lua/
-- directory), not just isdirectory(plenary). A directory that exists but is
-- incomplete (e.g. an interrupted clone) would otherwise wedge the harness
-- forever, since every later run would see it and skip re-cloning.
if vim.fn.isdirectory(plenary .. "/lua/plenary") == 0 then
  vim.fn.delete(plenary, "rf")
  vim.fn.mkdir(deps, "p")
  local result = vim.fn.system({ "git", "clone", "--depth=1", "https://github.com/nvim-lua/plenary.nvim", plenary })
  if vim.v.shell_error ~= 0 then
    vim.fn.delete(plenary, "rf")
    -- error() alone is not enough here: on a headless nvim invocation the
    -- -u script failing does not abort the session, so the -c command that
    -- follows (e.g. PlenaryBustedDirectory, which is still undefined because
    -- we never reached plugin/plenary.vim) triggers E492 and nvim hangs
    -- forever waiting on stdin instead of exiting. os.exit terminates the
    -- process immediately with a readable message and a non-zero code.
    io.stderr:write("minimal_init: failed to clone plenary.nvim:\n" .. result .. "\n")
    os.exit(1)
  end
end

vim.opt.runtimepath:append(plenary)
vim.opt.runtimepath:append(root)
vim.opt.swapfile = false

-- The Makefile runs nvim with --noplugin (to keep the test env free of any
-- other locally installed plugins), which also blocks plenary's own
-- plugin/plenary.vim from auto-loading. Source it explicitly so the
-- PlenaryBustedFile/PlenaryBustedDirectory commands exist.
vim.cmd("runtime! plugin/plenary.vim")
