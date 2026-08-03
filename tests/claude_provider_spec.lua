local claude = require("switchyard.providers.claude")

describe("claude.resume_cmd", function()
  it("builds a resume invocation for a session id", function()
    assert.same(
      { "claude", "--resume", "abc-123" },
      claude.resume_cmd({ id = "abc-123", provider = "claude" })
    )
  end)

  it("honours a configured command", function()
    claude.setup({ cmd = { "claude", "--dangerously-skip-permissions" } })
    assert.same(
      { "claude", "--dangerously-skip-permissions", "--resume", "abc-123" },
      claude.resume_cmd({ id = "abc-123", provider = "claude" })
    )
    claude.setup({})
  end)
end)

describe("claude.sessions_for", function()
  local tmp, projects

  before_each(function()
    tmp = vim.fn.tempname()
    projects = tmp .. "/projects"
    vim.fn.mkdir(projects, "p")
    claude.setup({ projects_dir = projects })
  end)

  after_each(function()
    vim.fn.delete(tmp, "rf")
    claude.setup({})
  end)

  it("returns an empty list when the project folder does not exist", function()
    local got
    claude.sessions_for("/no/such/place", function(s)
      got = s
    end)
    vim.wait(500, function()
      return got ~= nil
    end)
    assert.same({}, got)
  end)

  it("finds the session files of a working directory", function()
    local dir = projects .. "/" .. claude.slug("/home/werdin/repo")
    vim.fn.mkdir(dir, "p")
    local here = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h")
    vim.fn.writefile(vim.fn.readfile(here .. "/fixtures/session_full.jsonl"), dir .. "/s1.jsonl")

    local got
    claude.sessions_for("/home/werdin/repo", function(s)
      got = s
    end)
    vim.wait(1000, function()
      return got ~= nil
    end)

    assert.equals(1, #got)
    assert.equals("s1", got[1].id)
  end)

  it("does not read session files while listing them", function()
    -- Listing must stay cheap: a project folder here holds 72 MB of history.
    local dir = projects .. "/" .. claude.slug("/home/werdin/repo")
    vim.fn.mkdir(dir, "p")
    local here = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h")
    vim.fn.writefile(vim.fn.readfile(here .. "/fixtures/session_full.jsonl"), dir .. "/s1.jsonl")

    local got
    claude.sessions_for("/home/werdin/repo", function(s)
      got = s
    end)
    vim.wait(1000, function()
      return got ~= nil
    end)

    assert.is_nil(got[1].title)
    assert.is_nil(got[1].first_prompt)
    assert.is_nil(got[1].message_count)
  end)

  it("sorts newest first and breaks ties on id", function()
    local dir = projects .. "/" .. claude.slug("/home/werdin/repo")
    vim.fn.mkdir(dir, "p")
    for _, name in ipairs({ "bbb.jsonl", "aaa.jsonl" }) do
      vim.fn.writefile({ "{}" }, dir .. "/" .. name)
    end
    local t = 1700000000
    vim.uv.fs_utime(dir .. "/aaa.jsonl", t, t)
    vim.uv.fs_utime(dir .. "/bbb.jsonl", t, t)

    local got
    claude.sessions_for("/home/werdin/repo", function(s)
      got = s
    end)
    vim.wait(1000, function()
      return got ~= nil
    end)

    assert.equals("aaa", got[1].id)
    assert.equals("bbb", got[2].id)
  end)
end)

describe("claude.hydrate", function()
  local tmp, projects, dir

  before_each(function()
    tmp = vim.fn.tempname()
    projects = tmp .. "/projects"
    dir = projects .. "/" .. claude.slug("/home/werdin/repo")
    vim.fn.mkdir(dir, "p")
    claude.setup({ projects_dir = projects })
    local here = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h")
    vim.fn.writefile(vim.fn.readfile(here .. "/fixtures/session_full.jsonl"), dir .. "/s1.jsonl")
  end)

  after_each(function()
    vim.fn.delete(tmp, "rf")
    claude.setup({})
  end)

  it("fills in the descriptive fields", function()
    local session = { id = "s1", provider = "claude", path = dir .. "/s1.jsonl", mtime = 0 }
    claude.hydrate(session)
    assert.equals("Add refund type to order widget", session.title)
    assert.equals(2, session.message_count)
  end)

  it("returns the same table it was given", function()
    local session = { id = "s1", provider = "claude", path = dir .. "/s1.jsonl", mtime = 0 }
    assert.equals(session, claude.hydrate(session))
  end)

  it("is safe to call twice", function()
    local session = { id = "s1", provider = "claude", path = dir .. "/s1.jsonl", mtime = 0 }
    claude.hydrate(session)
    claude.hydrate(session)
    assert.equals("Add refund type to order widget", session.title)
  end)

  it("leaves a missing file alone instead of erroring", function()
    local session = { id = "gone", provider = "claude", path = dir .. "/gone.jsonl", mtime = 0 }
    assert.has_no.errors(function()
      claude.hydrate(session)
    end)
    assert.is_nil(session.title)
  end)
end)
