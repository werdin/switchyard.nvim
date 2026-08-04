local picker = require("switchyard.picker")

describe("picker.status_text", function()
  it("reports dirty count", function()
    assert.equals("±3", picker.status_text({ dirty = 3 }))
  end)

  it("reports ahead count", function()
    assert.equals("↑2", picker.status_text({ dirty = 0, ahead = 2 }))
  end)

  it("reports behind count", function()
    assert.equals("↓4", picker.status_text({ dirty = 0, behind = 4 }))
  end)

  it("combines dirty, ahead and behind in order", function()
    assert.equals("±1 ↑2 ↓3", picker.status_text({ dirty = 1, ahead = 2, behind = 3 }))
  end)

  it("ignores a zero ahead or behind", function()
    assert.equals("±1", picker.status_text({ dirty = 1, ahead = 0, behind = 0 }))
  end)

  it("returns clean when everything is zero", function()
    assert.equals("clean", picker.status_text({ dirty = 0 }))
  end)

  it("returns clean when ahead/behind are absent and dirty is zero", function()
    assert.equals("clean", picker.status_text({ dirty = 0, ahead = nil, behind = nil }))
  end)

  it("returns a distinct 'unknown' marker when dirty is nil, never 'clean'", function()
    -- This is the hazard the spec calls out: a worktree whose git status
    -- could not be read must never be rendered as if it were confirmed clean.
    local text = picker.status_text({ dirty = nil })
    assert.equals("status unknown", text)
    assert.is_not.equals("clean", text)
  end)

  it("returns 'unknown' even when ahead/behind happen to be set alongside nil dirty", function()
    assert.equals("status unknown", picker.status_text({ dirty = nil, ahead = 1, behind = 1 }))
  end)
end)

describe("picker.current_worktree", function()
  local MAIN = { path = "/repo" }
  local NESTED = { path = "/repo/.claude/worktrees/feat-x" }
  local SIBLING = { path = "/repo/feature-x" }
  local worktrees = { MAIN, NESTED, SIBLING }

  it("matches a cwd exactly equal to a worktree root", function()
    assert.equals(MAIN, picker.current_worktree(worktrees, "/repo"))
  end)

  it("matches a cwd in a subdirectory of the main worktree, no nested worktree involved", function()
    assert.equals(MAIN, picker.current_worktree(worktrees, "/repo/src/lib"))
  end)

  it(
    "picks the nested .claude/worktrees/<branch> worktree over the main one when cwd is inside it",
    function()
      -- Nested worktrees live physically inside the main worktree's directory,
      -- so a naive prefix test would match both. Only the longest match --
      -- the nested one -- is the worktree the cursor is actually in.
      local result = picker.current_worktree(worktrees, "/repo/.claude/worktrees/feat-x/src")
      assert.equals(NESTED, result)
      assert.is_not.equals(MAIN, result)
    end
  )

  it("does not treat a sibling with a shared string prefix as a match", function()
    -- "/repo/feat" must not be considered inside "/repo/feature-x": this is
    -- exactly the trap a raw string-prefix comparison (rather than a
    -- segment-aware one) would fall into.
    local result = picker.current_worktree(worktrees, "/repo/feature-x/nested")
    assert.equals(SIBLING, result)
    assert.is_not.equals(MAIN, result)
  end)

  it("matches nothing when cwd is outside every worktree", function()
    assert.is_nil(picker.current_worktree(worktrees, "/elsewhere"))
  end)

  it("is not fooled by a sibling directory that merely shares a path prefix with no separator", function()
    -- "/repo/feat" itself (not a subdirectory of any worktree) must not match
    -- MAIN's "/repo" purely because "/repo/feat" starts with "/repo" as raw
    -- text; it does when segmented ("/repo/feat/" starts with "/repo/").
    assert.equals(MAIN, picker.current_worktree(worktrees, "/repo/feat"))
  end)

  it("tolerates a trailing slash on cwd", function()
    assert.equals(NESTED, picker.current_worktree(worktrees, "/repo/.claude/worktrees/feat-x/"))
  end)
end)
