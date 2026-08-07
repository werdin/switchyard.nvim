local M = {}

--- Buffers that hold unsaved changes and would be lost by a switch.
---@return integer[]
local function modified_buffers()
  local dirty = {}
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].modified and vim.bo[buf].buftype == "" then
      dirty[#dirty + 1] = buf
    end
  end
  return dirty
end

--- Ask before discarding unsaved work. Returns false to abort the switch.
---@return boolean
local function confirm_dirty()
  local dirty = modified_buffers()
  if #dirty == 0 then
    return true
  end

  local names = {}
  for _, buf in ipairs(dirty) do
    names[#names + 1] = "  " .. vim.fn.fnamemodify(vim.api.nvim_buf_get_name(buf), ":.")
  end

  local prompt = ("%d unsaved buffer(s):\n%s\n\nWhat should happen?"):format(#dirty, table.concat(names, "\n"))
  local choice = vim.fn.confirm(prompt, "&Save all\n&Discard\n&Cancel", 3)

  if choice == 1 then
    vim.cmd("silent! wall")
    return true
  elseif choice == 2 then
    return true
  end
  return false
end

--- Whether the current workspace has anything worth persisting.
--- persistence.nvim's own VimLeavePre autocmd skips saving when there is
--- nothing open, via its `need` option. Calling persistence.save() directly
--- (as M.to does) bypasses that check, so we have to replicate the guard
--- here ourselves — otherwise saving from an empty workspace (e.g. right
--- after landing on the post-wipe scratch buffer) would overwrite a
--- previously good session for this directory with an empty one. Do not
--- remove this as "redundant": without it, save() is unconditional.
---@return boolean
local function has_saveable_buffer()
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if
      vim.api.nvim_buf_is_loaded(buf)
      and vim.fn.buflisted(buf) == 1
      and vim.bo[buf].buftype == ""
      and vim.api.nvim_buf_get_name(buf) ~= ""
    then
      return true
    end
  end
  return false
end

--- Close every buffer so no path from the previous worktree survives.
--- Deleting a live terminal buffer kills its job, and TermClose then reports
--- status -1 — which the plugin owning the job reads as a crash (claudecode.nvim
--- notifies "Claude exited with code -1"). The job is dying because we are
--- tearing the workspace down, so drop the buffer-local TermClose handlers first.
--- Buffer-lifecycle autocmds still fire, so plugin state is still cleaned up.
local function wipe_buffers()
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_valid(buf) then
      if vim.bo[buf].buftype == "terminal" then
        pcall(vim.api.nvim_clear_autocmds, { event = "TermClose", buffer = buf })
      end
      pcall(vim.api.nvim_buf_delete, buf, { force = true })
    end
  end
end

--- Stop language servers so they restart with the new root directory.
local function restart_lsp()
  for _, client in ipairs(vim.lsp.get_clients()) do
    pcall(function()
      client:stop(true)
    end)
  end
end

--- Point neo-tree at the new root, if it is loaded.
---@param path string
local function refresh_file_tree(path)
  local ok, manager = pcall(require, "neo-tree.sources.manager")
  if ok then
    pcall(manager.dir_changed, "filesystem", path)
  end
end

--- Resolve symlinks so two paths that name the same real directory compare
--- equal. Falls back to the raw (non-resolved) path when the target does
--- not exist, since fs_realpath returns nil in that case.
---@param path string
---@return string
local function real_path(path)
  return vim.uv.fs_realpath(path) or vim.fn.fnamemodify(path, ":p")
end

--- Replace the entire workspace with the one rooted at `path`.
--- persistence.nvim derives its session filename from getcwd() on every call,
--- so saving before the cd and loading after it gives one session per worktree
--- without any extra bookkeeping.
---@param path string
---@return boolean switched
function M.to(path)
  if vim.fn.isdirectory(path) == 0 then
    vim.notify("switchyard: no such directory: " .. path, vim.log.levels.ERROR)
    return false
  end

  if real_path(path) == real_path(vim.fn.getcwd()) then
    return true -- already there
  end

  if not confirm_dirty() then
    return false
  end

  vim.api.nvim_exec_autocmds("User", { pattern = "SwitchyardLeavePre" })

  local persistence_ok, persistence = pcall(require, "persistence")
  if persistence_ok and has_saveable_buffer() then
    pcall(persistence.save)
  end

  -- cd first, while every old buffer is still intact: if this fails (e.g. a
  -- directory that exists but cannot be entered), bail out before anything
  -- destructive happens. The only side effect so far is a correctly-saved
  -- session for the directory we are still sitting in, which is harmless.
  local cd_ok, cd_err = pcall(vim.cmd.cd, vim.fn.fnameescape(path))
  if not cd_ok then
    vim.notify("switchyard: failed to cd into " .. path .. ": " .. tostring(cd_err), vim.log.levels.ERROR)
    return false
  end

  wipe_buffers()

  if persistence_ok then
    pcall(persistence.load)
  end

  restart_lsp()
  refresh_file_tree(path)

  vim.api.nvim_exec_autocmds("User", { pattern = "SwitchyardEnter", data = { path = path } })
  vim.notify("switchyard: " .. vim.fn.fnamemodify(path, ":~"), vim.log.levels.INFO)

  return true
end

return M
