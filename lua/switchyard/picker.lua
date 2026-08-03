local git = require("switchyard.git")
local providers = require("switchyard.providers")
local recap = require("switchyard.recap")
local switch = require("switchyard.switch")

local M = {}

-- How many sessions a worktree preview reads and renders. Reading a session
-- file is the expensive part, so this bounds the cost of moving the cursor.
local PREVIEW_SESSIONS = 5

--- Short, aligned status suffix for a worktree row.
---@param wt SwitchyardWorktree
---@return string
function M.status_text(wt)
  -- nil dirty means git status failed for this worktree; do not let it fall
  -- through to "clean".
  if wt.dirty == nil then
    return "status unknown"
  end

  local parts = {}
  if wt.dirty > 0 then
    parts[#parts + 1] = "±" .. wt.dirty
  end
  if wt.ahead and wt.ahead > 0 then
    parts[#parts + 1] = "↑" .. wt.ahead
  end
  if wt.behind and wt.behind > 0 then
    parts[#parts + 1] = "↓" .. wt.behind
  end
  if #parts == 0 then
    return "clean"
  end
  return table.concat(parts, " ")
end

--- Build picker items from the worktrees of the repository at `cwd`.
---@param cwd string
---@param cb fun(items: table[])
local function collect(cwd, cb)
  git.worktrees(cwd, function(worktrees)
    if #worktrees == 0 then
      cb({})
      return
    end

    local items = {}
    local pending = #worktrees

    for index, wt in ipairs(worktrees) do
      providers.sessions_for(wt.path, function(sessions)
        items[index] = {
          idx = index,
          text = (wt.branch or wt.path) .. " " .. wt.path,
          file = wt.path,
          dir = true,
          worktree = wt,
          sessions = sessions,
        }
        pending = pending - 1
        if pending == 0 then
          cb(items)
        end
      end)
    end
  end)
end

--- Open the worktree picker for the repository containing the current directory.
---@param opts table?
function M.worktrees(opts)
  opts = opts or {}
  local cwd = opts.cwd or vim.fn.getcwd()

  if not git.root(cwd) then
    vim.notify("switchyard: not inside a git repository", vim.log.levels.WARN)
    return
  end

  collect(cwd, function(items)
    if #items == 0 then
      vim.notify("switchyard: no worktrees found", vim.log.levels.WARN)
      return
    end

    Snacks.picker({
      title = "Worktrees",
      items = items,
      format = function(item)
        local wt = item.worktree
        local ret = {}
        ret[#ret + 1] = { wt.path == vim.fn.getcwd() and "● " or "  ", "SnacksPickerIdx" }
        ret[#ret + 1] = { wt.branch or "(detached)", "SnacksPickerGitBranch" }
        ret[#ret + 1] = { " " }
        ret[#ret + 1] =
          { ("%d session%s"):format(#item.sessions, #item.sessions == 1 and "" or "s"), "SnacksPickerComment" }
        ret[#ret + 1] = { " · " }
        ret[#ret + 1] = { M.status_text(wt), "SnacksPickerLabel" }
        return ret
      end,
      preview = function(ctx)
        -- Sessions arrive unhydrated, because reading them all up front costs
        -- hundreds of milliseconds on a project with real history. Read only
        -- the handful this preview is about to show, and only for the worktree
        -- the cursor is actually on. Repeat visits hit the provider's cache.
        local shown = {}
        for i = 1, math.min(PREVIEW_SESSIONS, #ctx.item.sessions) do
          shown[i] = providers.hydrate(ctx.item.sessions[i])
        end

        local lines = recap.worktree_lines(ctx.item.worktree, shown, os.time())
        if #ctx.item.sessions > #shown then
          lines[#lines + 1] = ("… and %d older session(s)"):format(#ctx.item.sessions - #shown)
        end

        ctx.preview:reset()
        ctx.preview:set_title(ctx.item.worktree.branch or ctx.item.worktree.path)
        ctx.preview:set_lines(lines)
        ctx.preview:highlight({ ft = "markdown" })
      end,
      confirm = function(picker, item)
        picker:close()
        if item then
          switch.to(item.worktree.path)
        end
      end,
      actions = {
        switchyard_sessions = function(picker, item)
          if item then
            picker:close()
            -- TODO(task-12): M.sessions is added in Task 12. Once it exists
            -- unconditionally, this guard can go away.
            if M.sessions then
              M.sessions(item.worktree, item.sessions)
            else
              vim.notify("switchyard: session picker not implemented yet", vim.log.levels.WARN)
            end
          end
        end,
        switchyard_create = function(picker)
          picker:close()
          -- TODO(task-13): drop this pcall guard once actions.lua exists.
          local ok, actions = pcall(require, "switchyard.actions")
          if ok then
            actions.create(cwd)
          else
            vim.notify("switchyard: create action not implemented yet", vim.log.levels.WARN)
          end
        end,
        switchyard_delete = function(picker, item)
          if item then
            picker:close()
            -- TODO(task-14): drop this pcall guard once actions.lua exists.
            local ok, actions = pcall(require, "switchyard.actions")
            if ok then
              actions.delete(item.worktree)
            else
              vim.notify("switchyard: delete action not implemented yet", vim.log.levels.WARN)
            end
          end
        end,
        switchyard_yank = function(_, item)
          if item then
            vim.fn.setreg("+", item.worktree.path)
            vim.notify("switchyard: copied " .. item.worktree.path)
          end
        end,
      },
      win = {
        input = {
          keys = {
            ["<c-s>"] = { "switchyard_sessions", mode = { "n", "i" } },
            ["<c-n>"] = { "switchyard_create", mode = { "n", "i" } },
            ["<c-d>"] = { "switchyard_delete", mode = { "n", "i" } },
            ["<c-y>"] = { "switchyard_yank", mode = { "n", "i" } },
          },
        },
      },
    })
  end)
end

return M
