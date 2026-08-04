local git = require("switchyard.git")
local switch = require("switchyard.switch")

local M = {}

---@type table
local config = { worktree_dir = ".claude/worktrees" }

--- Merge user configuration into the actions module.
---@param opts table?
function M.setup(opts)
  config = vim.tbl_deep_extend("force", config, opts or {})
end

--- Turn a branch name into a directory-safe slug.
---@param branch string
---@return string
local function dir_name(branch)
  return (branch:gsub("[/\\:]", "-"))
end

--- Prompt for a branch name, create a worktree for it and switch into it.
---@param cwd string
function M.create(cwd)
  local root = git.root(cwd)
  if not root then
    vim.notify("switchyard: not inside a git repository", vim.log.levels.ERROR)
    return
  end

  vim.ui.input({ prompt = "New worktree branch: " }, function(branch)
    if not branch or branch == "" then
      return
    end

    local path = root .. "/" .. config.worktree_dir .. "/" .. dir_name(branch)

    if vim.fn.isdirectory(path) == 1 then
      vim.notify("switchyard: " .. path .. " already exists", vim.log.levels.ERROR)
      return
    end

    vim.fn.mkdir(vim.fn.fnamemodify(path, ":h"), "p")

    -- Create the branch when it does not exist yet, otherwise check out the
    -- existing one into the new worktree.
    local exists = vim.system({ "git", "-C", root, "rev-parse", "--verify", "--quiet", branch }):wait().code == 0
    local cmd = exists and { "git", "-C", root, "worktree", "add", path, branch }
      or { "git", "-C", root, "worktree", "add", "-b", branch, path }

    local res = vim.system(cmd, { text = true }):wait()
    if res.code ~= 0 then
      vim.notify("switchyard: " .. (res.stderr or "git worktree add failed"), vim.log.levels.ERROR)
      return
    end

    switch.to(path)
  end)
end

return M
