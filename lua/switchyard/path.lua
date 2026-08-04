--- Pure path-segment helpers.
---
--- Shared between picker.lua's "you are here" marker and actions.lua's "am I
--- inside the worktree being deleted" check, so the same question -- does
--- this path live inside that one -- is answered by one piece of logic
--- instead of two copies that can drift.
---
--- This module deliberately does not resolve symlinks: vim.fn.getcwd() is
--- already canonicalized by the kernel on Linux, and git records absolute
--- worktree paths, so both sides arrive already resolved. Do not add a
--- realpath call here -- it would make this module impure (filesystem
--- dependent) and slower for no observed gain.

local M = {}

--- Normalize a path for segment-wise comparison: strip any trailing
--- slash(es), then add back exactly one. Comparing two paths this way (with
--- both sides carrying a trailing separator) is what stops "/repo/feat" from
--- being mistaken for a prefix of "/repo/feature-x" -- a raw string-prefix
--- check would pass that, since "/repo/feat" literally starts "/repo/feat...".
---@param path string
---@return string
function M.with_trailing_sep(path)
  return (path:gsub("/+$", "")) .. "/"
end

--- Whether `child` is `parent` itself or lives somewhere beneath it,
--- compared on path segments rather than a raw string prefix.
---@param parent string
---@param child string
---@return boolean
function M.contains(parent, child)
  local parent_sep = M.with_trailing_sep(parent)
  local child_sep = M.with_trailing_sep(child)
  return child_sep:sub(1, #parent_sep) == parent_sep
end

--- Pick whichever of `candidates` most specifically contains `path` -- the
--- longest containing path wins. Worktrees created under
--- `.claude/worktrees/<branch>` live physically inside the main worktree's
--- directory, so `path` can legitimately be contained by more than one
--- candidate at once; only the longest match is the one that actually
--- contains it most specifically.
---@generic T
---@param candidates T[]
---@param get_path fun(item: T): string
---@param path string
---@return T?
function M.longest_containing(candidates, get_path, path)
  local best, best_len = nil, -1
  for _, item in ipairs(candidates) do
    local item_path = get_path(item)
    if M.contains(item_path, path) then
      local len = #M.with_trailing_sep(item_path)
      if len > best_len then
        best = item
        best_len = len
      end
    end
  end
  return best
end

return M
