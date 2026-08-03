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

---@class SwitchyardStatus
---@field dirty integer
---@field ahead integer?
---@field behind integer?
---@field branch string?
---@field upstream string?
---@field detached boolean

--- Parse the output of `git status --porcelain=v2 --branch`.
--- Lines starting with "#" are headers; every other line is one changed entry
--- (a rename is a single line describing two paths, but still one entry).
---@param out string
---@return SwitchyardStatus
function M.parse_status(out)
  local status = { dirty = 0, detached = false }

  for line in (out .. "\n"):gmatch("([^\n]*)\n") do
    if line ~= "" then
      if line:sub(1, 1) == "#" then
        local head = line:match("^# branch%.head (.+)$")
        local upstream = line:match("^# branch%.upstream (.+)$")
        local ahead, behind = line:match("^# branch%.ab %+(%d+) %-(%d+)$")
        if head then
          if head == "(detached)" then
            status.detached = true
          else
            status.branch = head
          end
        elseif upstream then
          status.upstream = upstream
        elseif ahead then
          status.ahead = tonumber(ahead)
          status.behind = tonumber(behind)
        end
      else
        status.dirty = status.dirty + 1
      end
    end
  end

  return status
end

--- Find the root of the repository containing `cwd`, or nil if there is none.
---@param cwd string
---@return string?
function M.root(cwd)
  local out = vim.system(
    { "git", "-C", cwd, "rev-parse", "--path-format=absolute", "--git-common-dir" },
    { text = true }
  ):wait()
  if out.code ~= 0 then
    return nil
  end
  local common = vim.trim(out.stdout)
  -- --git-common-dir points at <root>/.git for a normal checkout and at the
  -- repository itself when bare.
  return (common:gsub("/%.git/?$", ""))
end

--- List every worktree of the repository containing `cwd`, with git status
--- filled in. Calls `cb` on the main loop with the completed list.
---@param cwd string
---@param cb fun(worktrees: SwitchyardWorktree[])
function M.worktrees(cwd, cb)
  vim.system({ "git", "-C", cwd, "worktree", "list", "--porcelain" }, { text = true }, function(res)
    if res.code ~= 0 then
      vim.schedule(function()
        cb({})
      end)
      return
    end

    local worktrees = M.parse_worktree_list(res.stdout or "")
    local pending = #worktrees

    if pending == 0 then
      vim.schedule(function()
        cb({})
      end)
      return
    end

    for _, wt in ipairs(worktrees) do
      if wt.bare then
        wt.dirty = 0
        pending = pending - 1
        if pending == 0 then
          vim.schedule(function()
            cb(worktrees)
          end)
        end
      else
        vim.system(
          { "git", "-C", wt.path, "status", "--porcelain=v2", "--branch" },
          { text = true },
          function(sres)
            if sres.code == 0 then
              local st = M.parse_status(sres.stdout or "")
              wt.dirty = st.dirty
              wt.ahead = st.ahead
              wt.behind = st.behind
              wt.upstream = st.upstream
            else
              wt.dirty = 0
            end
            pending = pending - 1
            if pending == 0 then
              vim.schedule(function()
                cb(worktrees)
              end)
            end
          end
        )
      end
    end
  end)
end

return M
