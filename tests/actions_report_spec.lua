local actions = require("switchyard.actions")

local WT = {
  path = "/repo/.claude/worktrees/feat-295",
  branch = "feat-295",
  is_main = false,
  dirty = 3,
  ahead = 5,
  behind = 0,
  upstream = "origin/feat-295",
}

--- Copy `t` with `keys` removed.
--- `vim.tbl_extend("force", t, { key = nil })` does NOT work for this: a Lua
--- table constructor never creates a key whose value is nil, so the second
--- table is empty and the field survives. Tests written that way assert
--- nothing.
local function without(t, ...)
  local copy = vim.deepcopy(t)
  for _, key in ipairs({ ... }) do
    copy[key] = nil
  end
  return copy
end

describe("actions.delete_report", function()
  it("names the worktree path", function()
    local lines = actions.delete_report(WT, { session_count = 2, merged = false })
    assert.is_truthy(table.concat(lines, "\n"):find("/repo/.claude/worktrees/feat-295", 1, true))
  end)

  it("warns about uncommitted changes", function()
    local text = table.concat(actions.delete_report(WT, { session_count = 2, merged = false }), "\n")
    assert.is_truthy(text:find("3 file", 1, true))
  end)

  it("warns that the branch is not merged", function()
    local text = table.concat(actions.delete_report(WT, { session_count = 2, merged = false }), "\n")
    assert.is_truthy(text:lower():find("not merged", 1, true))
  end)

  it("says so when the branch is merged", function()
    local text = table.concat(actions.delete_report(WT, { session_count = 0, merged = true }), "\n")
    assert.is_falsy(text:lower():find("not merged", 1, true))
  end)

  it("states that sessions are kept", function()
    local text = table.concat(actions.delete_report(WT, { session_count = 2, merged = true }), "\n")
    assert.is_truthy(text:find("2 session", 1, true))
    assert.is_truthy(text:lower():find("kept", 1, true))
  end)

  it("reports a clean worktree without warnings", function()
    local clean = vim.tbl_extend("force", WT, { dirty = 0, ahead = 0 })
    local text = table.concat(actions.delete_report(clean, { session_count = 0, merged = true }), "\n")
    assert.is_falsy(text:find("uncommitted", 1, true))
  end)

  it("warns that the worktree state is unknown when status could not be read", function()
    -- git.worktrees leaves dirty nil when `git status` failed for a worktree.
    -- Deleting on the assumption that it is clean would be exactly wrong.
    local unknown = without(WT, "dirty", "ahead", "upstream")
    local text = table.concat(actions.delete_report(unknown, { session_count = 0, merged = false }), "\n")
    assert.is_truthy(text:lower():find("could not", 1, true))
    assert.is_falsy(text:find("uncommitted", 1, true))
  end)
end)
