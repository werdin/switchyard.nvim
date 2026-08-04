local picker = require("switchyard.picker")
local providers = require("switchyard.providers")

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

describe("picker.hydrate_count", function()
  it("hydrates every session when the count is under the cap", function()
    assert.equals(3, picker.hydrate_count(3, 200))
  end)

  it("hydrates every session when the count exactly equals the cap", function()
    assert.equals(200, picker.hydrate_count(200, 200))
  end)

  it("stops at the cap when the count is over it", function()
    assert.equals(200, picker.hydrate_count(250, 200))
  end)

  it("hydrates nothing when there are no sessions", function()
    assert.equals(0, picker.hydrate_count(0, 200))
  end)
end)

describe("picker.sessions hydration cap", function()
  --- A minimal stub session for a fake provider, cheap enough to build 200+
  --- of without touching disk -- the cap logic doesn't care what a session
  --- actually contains, only how many of them there are.
  ---@param id string
  ---@param mtime integer
  ---@return SwitchyardSession
  local function fake_session(id, mtime)
    return { id = id, provider = "fake", path = "/fake/" .. id .. ".jsonl", mtime = mtime }
  end

  before_each(function()
    providers.reset()
    providers.register({
      name = "fake",
      sessions_for = function(_, cb)
        cb({})
      end,
      resume_cmd = function(s)
        return { "fake", "--resume", s.id }
      end,
      hydrate = function(s)
        s.title = "hydrated " .. s.id
        return s
      end,
    })
  end)

  after_each(function()
    providers.reset()
    _G.Snacks = nil
  end)

  --- Run picker.sessions with Snacks.picker stubbed out (no real UI) and
  --- vim.notify captured, and return the last captured (msg, level) pair.
  ---@param sessions SwitchyardSession[]
  ---@return string?, integer?
  local function run_with_capture(sessions)
    local captured_msg, captured_level
    local orig_notify = vim.notify
    vim.notify = function(msg, level)
      captured_msg, captured_level = msg, level
    end

    _G.Snacks = { picker = function() end }

    local ok, err = pcall(picker.sessions, { path = "/repo", branch = "main" }, sessions)

    vim.notify = orig_notify
    if not ok then
      error(err)
    end
    return captured_msg, captured_level
  end

  it("hydrates every session and does not notify when under the cap", function()
    local sessions = { fake_session("s1", 3), fake_session("s2", 2), fake_session("s3", 1) }

    local _, level = run_with_capture(sessions)

    assert.is_nil(level)
    assert.equals("hydrated s1", sessions[1].title)
    assert.equals("hydrated s2", sessions[2].title)
    assert.equals("hydrated s3", sessions[3].title)
  end)

  it("hydrates every session and does not notify when the count exactly equals the cap", function()
    local sessions = {}
    for i = 1, 200 do
      sessions[i] = fake_session(("s%d"):format(i), 200 - i)
    end

    local _, level = run_with_capture(sessions)

    assert.is_nil(level)
    assert.equals("hydrated s200", sessions[200].title)
  end)

  it("notifies at INFO with the count left unhydrated when the cap bites", function()
    local total = 205
    local sessions = {}
    for i = 1, total do
      sessions[i] = fake_session(("s%d"):format(i), total - i)
    end

    local msg, level = run_with_capture(sessions)

    assert.equals(vim.log.levels.INFO, level)
    assert.truthy(msg:find("5", 1, true))
    -- The newest 200 (sessions 1..200) are hydrated; the oldest 5 (201..205)
    -- are left as stubs, exactly like every session was before Task 12.
    assert.equals("hydrated s200", sessions[200].title)
    assert.is_nil(sessions[201].title)
    assert.is_nil(sessions[total].title)
  end)
end)
