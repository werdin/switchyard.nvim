---@class SwitchyardWorktree
---@field path string          absolute path of the worktree
---@field head string?         commit oid, nil for a bare repository
---@field branch string?       short branch name, nil when detached or bare
---@field is_main boolean      true for the first block, the main worktree
---@field detached boolean
---@field bare boolean
---@field dirty integer?       changed file count, filled in by status()
---@field ahead integer?       commits ahead of upstream
---@field behind integer?      commits behind upstream
---@field upstream string?     upstream ref name

local M = {}

--- Parse the output of `git worktree list --porcelain`.
--- Blocks are separated by a blank line; the first block is the main worktree.
---@param out string
---@return SwitchyardWorktree[]
function M.parse_worktree_list(out)
  local worktrees = {}
  local current = nil

  local function flush()
    if current then
      current.is_main = #worktrees == 0
      worktrees[#worktrees + 1] = current
      current = nil
    end
  end

  for line in (out .. "\n"):gmatch("([^\n]*)\n") do
    if line == "" then
      flush()
    else
      local key, value = line:match("^(%S+)%s*(.*)$")
      if key == "worktree" then
        flush()
        current = { path = value, detached = false, bare = false }
      elseif current then
        if key == "HEAD" then
          current.head = value
        elseif key == "branch" then
          current.branch = value:gsub("^refs/heads/", "")
        elseif key == "detached" then
          current.detached = true
        elseif key == "bare" then
          current.bare = true
        end
      end
    end
  end
  flush()

  return worktrees
end

return M
