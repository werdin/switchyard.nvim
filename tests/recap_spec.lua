local recap = require("switchyard.recap")

-- `vim.tbl_extend("force", t, { field = nil })` does NOT clear `field`: a Lua
-- table constructor never creates a key whose value is nil, so tbl_extend
-- has nothing to override with and the original value survives. Use this
-- helper wherever a test needs a field to genuinely be absent.
local function without(t, ...)
  local copy = vim.deepcopy(t)
  for _, key in ipairs({ ... }) do
    copy[key] = nil
  end
  return copy
end

local SESSION = {
  id = "16761fd2-b62e-4b0e-ac98-b8e52a67e1a6",
  provider = "claude",
  title = "Add refund type to order widget",
  first_prompt = "add a refund type to the order widget",
  last_prompt = "check the tests once more",
  message_count = 32,
  duration_sec = 4800,
  version = "2.1.214",
  files = { "/repo/src/Order.php", "/repo/tests/RefundTest.php" },
  mtime = 1000,
}

-- Several tests above rely on `without()` to build a fixture with a field
-- genuinely absent (see the comment on its definition: naive tbl_extend with
-- a nil field is a no-op). Pin its own correctness so nobody "simplifies"
-- it back to tbl_extend and silently makes those tests vacuous again.
describe("without", function()
  it("nulls the requested field without touching the original", function()
    local s = without(SESSION, "title")
    assert.is_nil(s.title)
    assert.equals("Add refund type to order widget", SESSION.title)
  end)
end)

describe("recap.relative_time", function()
  it("renders seconds under a minute", function()
    assert.equals("just now", recap.relative_time(30, 40))
  end)

  it("renders whole minutes", function()
    assert.equals("5m ago", recap.relative_time(0, 300))
  end)

  it("renders whole hours", function()
    assert.equals("2h ago", recap.relative_time(0, 7200))
  end)

  it("renders whole days", function()
    assert.equals("3d ago", recap.relative_time(0, 3 * 86400))
  end)
end)

describe("recap.duration", function()
  it("renders minutes only when under an hour", function()
    assert.equals("20m", recap.duration(1200))
  end)

  it("renders hours and minutes", function()
    assert.equals("1h 20m", recap.duration(4800))
  end)

  it("renders days for spans over a day", function()
    -- Sessions get paused and resumed; a five-day span is real, and
    -- "119h 20m" would be unreadable.
    assert.equals("5d 0h", recap.duration(5 * 86400))
  end)

  it("renders a dash for nil", function()
    assert.equals("-", recap.duration(nil))
  end)
end)

describe("recap.session_lines", function()
  it("uses the title as the headline", function()
    local lines = recap.session_lines(SESSION, 1000)
    assert.is_truthy(lines[1]:find("Add refund type to order widget", 1, true))
  end)

  it("falls back to the first prompt when there is no title", function()
    local s = without(SESSION, "title")
    local lines = recap.session_lines(s, 1000)
    assert.is_truthy(lines[1]:find("add a refund type", 1, true))
  end)

  it("falls back to the session id when there is nothing else", function()
    local s = without(SESSION, "title", "first_prompt")
    local lines = recap.session_lines(s, 1000)
    assert.is_truthy(lines[1]:find("16761fd2", 1, true))
  end)

  it("shows provider, message count and duration on the meta line", function()
    local lines = recap.session_lines(SESSION, 1000)
    local meta = lines[2]
    assert.is_truthy(meta:find("claude 2.1.214", 1, true))
    assert.is_truthy(meta:find("32 msg", 1, true))
    assert.is_truthy(meta:find("1h 20m", 1, true))
  end)

  it("renders an unhydrated session without erroring", function()
    -- sessions_for returns stubs; only what the preview shows gets hydrated.
    local stub = { id = "abcdef12-3456", provider = "claude", path = "/x.jsonl", mtime = 900 }
    local lines = recap.session_lines(stub, 1000)
    assert.is_truthy(lines[1]:find("abcdef12", 1, true))
    assert.is_truthy(lines[2]:find("claude", 1, true))
  end)

  it("shows where the user left off", function()
    local lines = recap.session_lines(SESSION, 1000)
    assert.is_truthy(table.concat(lines, "\n"):find("check the tests once more", 1, true))
  end)

  it("omits the stopped-at line when there is no last prompt", function()
    local s = without(SESSION, "last_prompt")
    assert.is_falsy(table.concat(recap.session_lines(s, 1000), "\n"):find("stopped at"))
  end)

  it("lists file basenames, not full paths", function()
    local text = table.concat(recap.session_lines(SESSION, 1000), "\n")
    assert.is_truthy(text:find("Order.php", 1, true))
    assert.is_falsy(text:find("/repo/src", 1, true))
  end)

  it("truncates a long file list with a counter", function()
    local files = {}
    for i = 1, 10 do
      files[i] = "/repo/File" .. i .. ".php"
    end
    local s = vim.tbl_extend("force", SESSION, { files = files })
    local text = table.concat(recap.session_lines(s, 1000), "\n")
    assert.is_truthy(text:find("+7", 1, true))
  end)

  it("collapses newlines in a prompt to keep one line per field", function()
    local s = vim.tbl_extend("force", SESSION, { last_prompt = "first\nsecond\nthird" })
    for _, line in ipairs(recap.session_lines(s, 1000)) do
      assert.is_falsy(line:find("\n", 1, true))
    end
  end)
end)

describe("recap.worktree_lines", function()
  local WT = {
    path = "/repo/.claude/worktrees/feat-289",
    branch = "feat-289",
    dirty = 4,
    ahead = 2,
    behind = 1,
    upstream = "origin/feat-289",
  }

  it("shows the branch and the change count", function()
    local text = table.concat(recap.worktree_lines(WT, {}, 1000), "\n")
    assert.is_truthy(text:find("feat-289", 1, true))
    assert.is_truthy(text:find("4 file(s) modified", 1, true))
  end)

  it("shows upstream divergence", function()
    local text = table.concat(recap.worktree_lines(WT, {}, 1000), "\n")
    assert.is_truthy(text:find("ahead 2", 1, true))
    assert.is_truthy(text:find("behind 1", 1, true))
  end)

  it("says clean for a worktree with no changes", function()
    local clean = vim.tbl_extend("force", WT, { dirty = 0 })
    assert.is_truthy(table.concat(recap.worktree_lines(clean, {}, 1000), "\n"):find("clean", 1, true))
  end)

  it("says upstream none when there is no upstream", function()
    local local_only = without(WT, "upstream")
    assert.is_truthy(table.concat(recap.worktree_lines(local_only, {}, 1000), "\n"):find("none", 1, true))
  end)

  it("reports unavailable status instead of implying clean when dirty is nil", function()
    -- git.worktrees leaves dirty nil when `git status` could not be run.
    local unknown = { path = "/repo", branch = "main" }
    local text = table.concat(recap.worktree_lines(unknown, {}, 1000), "\n")
    assert.is_truthy(text:lower():find("unavailable", 1, true))
    assert.is_falsy(text:find("clean", 1, true))
  end)

  it("aligns every label's value to the same column", function()
    -- path/branch/upstream/changes all appear together on the "readable
    -- status" branch. Their values must all start at the same column, and
    -- must keep doing so if a label is renamed or a new one is added --
    -- hence computing the column from the longest label rather than
    -- hand-padding each string.
    local lines = recap.worktree_lines(WT, {}, 1000)
    local columns = {}
    for _, line in ipairs(lines) do
      local _, prefix_end = line:find("^%a+:%s+")
      if prefix_end then
        columns[#columns + 1] = prefix_end + 1
      end
    end
    assert.equals(4, #columns) -- path, branch, upstream, changes
    for _, col in ipairs(columns) do
      assert.equals(columns[1], col)
    end
  end)

  it("says so when a worktree has no sessions", function()
    local text = table.concat(recap.worktree_lines(WT, {}, 1000), "\n")
    assert.is_truthy(text:find("No sessions", 1, true))
  end)

  it("renders one recap block per session", function()
    local sessions = {
      { id = "aaaaaaaa-1", provider = "claude", title = "First thing", message_count = 1, files = {}, mtime = 900 },
      { id = "bbbbbbbb-2", provider = "claude", title = "Second thing", message_count = 2, files = {}, mtime = 950 },
    }
    local text = table.concat(recap.worktree_lines(WT, sessions, 1000), "\n")
    assert.is_truthy(text:find("Sessions (2)", 1, true))
    assert.is_truthy(text:find("First thing", 1, true))
    assert.is_truthy(text:find("Second thing", 1, true))
  end)
end)
