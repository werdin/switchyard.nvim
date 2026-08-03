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

  local prompt = ("%d unsaved buffer(s):\n%s\n\nWhat should happen?"):format(
    #dirty,
    table.concat(names, "\n")
  )
  local choice = vim.fn.confirm(prompt, "&Save all\n&Discard\n&Cancel", 3)

  if choice == 1 then
    vim.cmd("silent! wall")
    return true
  elseif choice == 2 then
    return true
  end
  return false
end

--- Close every buffer so no path from the previous worktree survives.
local function wipe_buffers()
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_valid(buf) then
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

  if vim.fn.fnamemodify(path, ":p") == vim.fn.fnamemodify(vim.fn.getcwd(), ":p") then
    return true -- already there
  end

  if not confirm_dirty() then
    return false
  end

  vim.api.nvim_exec_autocmds("User", { pattern = "SwitchyardLeavePre" })

  local persistence_ok, persistence = pcall(require, "persistence")
  if persistence_ok then
    pcall(persistence.save)
  end

  wipe_buffers()
  vim.cmd.cd(vim.fn.fnameescape(path))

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
