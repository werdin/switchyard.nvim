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
