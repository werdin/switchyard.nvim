local git = require("switchyard.git")
local path = require("switchyard.path")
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

    -- Deliberately not named `path`: that would shadow the module of the same
    -- name required at the top of this file.
    local target = root .. "/" .. config.worktree_dir .. "/" .. dir_name(branch)

    if vim.fn.isdirectory(target) == 1 then
      vim.notify("switchyard: " .. target .. " already exists", vim.log.levels.ERROR)
      return
    end

    vim.fn.mkdir(vim.fn.fnamemodify(target, ":h"), "p")

    -- Create the branch when it does not exist yet, otherwise check out the
    -- existing one into the new worktree.
    local exists = vim.system({ "git", "-C", root, "rev-parse", "--verify", "--quiet", branch }):wait().code == 0
    local cmd = exists and { "git", "-C", root, "worktree", "add", target, branch }
      or { "git", "-C", root, "worktree", "add", "-b", branch, target }

    local res = vim.system(cmd, { text = true }):wait()
    if res.code ~= 0 then
      vim.notify("switchyard: " .. (res.stderr or "git worktree add failed"), vim.log.levels.ERROR)
      return
    end

    switch.to(target)
  end)
end

--- Build the human-readable list of what deleting a worktree costs.
---@param wt SwitchyardWorktree
---@param info { session_count: integer, merged: boolean }
---@return string[]
function M.delete_report(wt, info)
  local lines = {
    "Delete worktree " .. (wt.branch or wt.path) .. "?",
    "",
    "  path:   " .. wt.path,
    "  branch: " .. (wt.branch or "(detached)"),
  }

  if wt.dirty == nil then
    lines[#lines + 1] = "  ! could not read this worktree's status — contents unknown"
  elseif wt.dirty > 0 then
    lines[#lines + 1] = "  ! " .. wt.dirty .. " file(s) with uncommitted changes"
  end

  if not info.merged and wt.branch then
    lines[#lines + 1] = "  ! branch is NOT merged into its base"
    if wt.ahead and wt.ahead > 0 then
      lines[#lines + 1] = "  ! " .. wt.ahead .. " commit(s) ahead of " .. (wt.upstream or "base")
    end
  end

  lines[#lines + 1] = "  " .. info.session_count .. " session(s) — kept in ~/.claude/projects"

  return lines
end

--- Check whether a branch is fully contained in the repository's HEAD.
---@param root string
---@param branch string?
---@return boolean
local function is_merged(root, branch)
  if not branch then
    return true
  end
  local cmd = { "git", "-C", root, "branch", "--merged", "HEAD", "--format=%(refname:short)" }
  local res = vim.system(cmd, { text = true }):wait()
  if res.code ~= 0 then
    return false
  end
  for line in (res.stdout or ""):gmatch("[^\n]+") do
    if vim.trim(line) == branch then
      return true
    end
  end
  return false
end

--- Remove a worktree after showing what it would cost.
--- git is invoked without --force, so it refuses to drop a dirty worktree on
--- its own; the report exists to make that visible beforehand.
---@param wt SwitchyardWorktree
function M.delete(wt)
  if wt.is_main then
    vim.notify("switchyard: refusing to delete the main worktree", vim.log.levels.ERROR)
    return
  end

  local root = git.root(wt.path)
  if not root then
    vim.notify("switchyard: cannot locate the repository root", vim.log.levels.ERROR)
    return
  end

  local providers = require("switchyard.providers")
  providers.sessions_for(wt.path, function(sessions)
    local report = M.delete_report(wt, {
      session_count = #sessions,
      merged = is_merged(root, wt.branch),
    })

    local choice = vim.fn.confirm(table.concat(report, "\n"), "&Delete\n&Cancel", 2)
    if choice ~= 1 then
      return
    end

    -- Leave the worktree before removing it, otherwise the cwd disappears --
    -- including when cwd is merely a subdirectory of it, not just its root.
    if path.contains(wt.path, vim.fn.getcwd()) then
      if not switch.to(root) then
        return
      end
    end

    local res = vim.system({ "git", "-C", root, "worktree", "remove", wt.path }, { text = true }):wait()
    if res.code ~= 0 then
      vim.notify("switchyard: " .. (res.stderr or "git worktree remove failed"), vim.log.levels.ERROR)
      return
    end

    if wt.branch then
      local delete_branch = vim.fn.confirm("Also delete branch " .. wt.branch .. "?", "&Yes\n&No", 2)
      if delete_branch == 1 then
        local bres = vim.system({ "git", "-C", root, "branch", "-d", wt.branch }, { text = true }):wait()
        if bres.code ~= 0 then
          vim.notify("switchyard: branch kept — " .. vim.trim(bres.stderr or ""), vim.log.levels.WARN)
        end
      end
    end

    vim.notify("switchyard: removed " .. wt.path)
  end)
end

return M
