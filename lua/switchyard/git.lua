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

--- Strip a trailing "/.git" (with or without a trailing slash) from a
--- `--git-common-dir` value, turning it into the worktree root. Paths that do
--- not end in "/.git" are returned unchanged -- this covers bare repositories
--- (whose common-dir *is* the repository) and, incidentally, a submodule's
--- `.git/modules/<name>` metadata directory (see the caveat on `M.root`).
---@param path string
---@return string
function M.strip_git_dir_suffix(path)
  return (path:gsub("/%.git/?$", ""))
end

--- Find the root of the repository containing `cwd`, or nil if there is none.
---
--- Returns the *main* worktree's root even when `cwd` is inside a linked
--- worktree: `--git-common-dir` always resolves to the main repository's
--- shared git dir, and that is what Tasks 13/14 want (they operate on the
--- main repo, not the linked worktree `cwd` happens to be in).
---
--- Known limitation: called from inside a **submodule**, this returns the
--- submodule's metadata directory under the superproject
--- (`<super>/.git/modules/<name>`), not a working-tree path, because that
--- path does not end in `/.git` and `strip_git_dir_suffix` is a no-op on it.
--- Submodules combined with worktrees are out of scope for v1.
---@param cwd string
---@return string?
function M.root(cwd)
  local ok, out = pcall(function()
    return vim.system(
      { "git", "-C", cwd, "rev-parse", "--path-format=absolute", "--git-common-dir" },
      { text = true }
    ):wait()
  end)
  if not ok or out.code ~= 0 then
    return nil
  end
  return M.strip_git_dir_suffix(vim.trim(out.stdout))
end

--- List every worktree of the repository containing `cwd`, with git status
--- filled in. Calls `cb` on the main loop with the completed list exactly
--- once -- including when `git` cannot be spawned at all (for example, it is
--- missing from PATH), in which case `cb` receives an empty list.
---@param cwd string
---@param cb fun(worktrees: SwitchyardWorktree[])
function M.worktrees(cwd, cb)
  local spawned = pcall(
    vim.system,
    { "git", "-C", cwd, "worktree", "list", "--porcelain" },
    { text = true },
    function(res)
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

      local function settle()
        pending = pending - 1
        if pending == 0 then
          vim.schedule(function()
            cb(worktrees)
          end)
        end
      end

      for _, wt in ipairs(worktrees) do
        if wt.bare then
          -- A bare worktree genuinely has no working tree, so "0 changes" is
          -- a known-correct value here -- unlike the failure cases below,
          -- this is not standing in for "could not determine".
          wt.dirty = 0
          settle()
        else
          local status_spawned = pcall(
            vim.system,
            { "git", "-C", wt.path, "status", "--porcelain=v2", "--branch" },
            { text = true },
            function(sres)
              if sres.code == 0 then
                local st = M.parse_status(sres.stdout or "")
                wt.dirty = st.dirty
                wt.ahead = st.ahead
                wt.behind = st.behind
                wt.upstream = st.upstream
              end
              -- else: status could not be read (for example the worktree
              -- directory was deleted from disk / is prunable). Leave dirty,
              -- ahead, behind and upstream as nil rather than a dishonest 0,
              -- so callers can render "unknown" instead of mistaking it for
              -- "confirmed clean".
              settle()
            end
          )

          if not status_spawned then
            -- git could not be spawned at all for this worktree's status --
            -- same "unknown" outcome as a non-zero exit above.
            settle()
          end
        end
      end
    end
  )

  if not spawned then
    vim.schedule(function()
      cb({})
    end)
  end
end

return M
