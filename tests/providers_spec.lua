local providers = require("switchyard.providers")

describe("providers registry", function()
  before_each(function()
    providers.reset()
  end)

  it("starts empty", function()
    assert.same({}, providers.enabled())
  end)

  it("returns registered providers in registration order", function()
    providers.register({
      name = "a",
      sessions_for = function() end,
      resume_cmd = function() end,
      hydrate = function() end,
    })
    providers.register({
      name = "b",
      sessions_for = function() end,
      resume_cmd = function() end,
      hydrate = function() end,
    })
    local names = {}
    for _, p in ipairs(providers.enabled()) do
      names[#names + 1] = p.name
    end
    assert.same({ "a", "b" }, names)
  end)

  it("replaces a provider registered twice under the same name", function()
    providers.register({
      name = "a",
      sessions_for = function() end,
      resume_cmd = function() end,
      hydrate = function() end,
    })
    providers.register({
      name = "a",
      sessions_for = function() end,
      resume_cmd = function() end,
      hydrate = function() end,
    })
    assert.equals(1, #providers.enabled())
  end)

  it("rejects a provider missing required fields", function()
    assert.has_error(function()
      providers.register({ name = "broken" })
    end)
  end)

  it("rejects a provider missing resume_cmd", function()
    assert.has_error(function()
      providers.register({ name = "broken", sessions_for = function() end })
    end)
  end)

  it("rejects a provider whose resume_cmd is not a function", function()
    assert.has_error(function()
      providers.register({
        name = "broken",
        sessions_for = function() end,
        resume_cmd = "not-a-function",
        hydrate = function() end,
      })
    end)
  end)

  it("rejects a provider missing hydrate", function()
    assert.has_error(function()
      providers.register({
        name = "broken",
        sessions_for = function() end,
        resume_cmd = function() end,
      })
    end)
  end)

  it("rejects a provider whose hydrate is not a function", function()
    assert.has_error(function()
      providers.register({
        name = "broken",
        sessions_for = function() end,
        resume_cmd = function() end,
        hydrate = "not-a-function",
      })
    end)
  end)

  it("collects sessions from every provider", function()
    providers.register({
      name = "a",
      sessions_for = function(_, cb)
        cb({ { id = "1", provider = "a", mtime = 100 } })
      end,
      resume_cmd = function() end,
      hydrate = function() end,
    })
    providers.register({
      name = "b",
      sessions_for = function(_, cb)
        cb({ { id = "2", provider = "b", mtime = 200 } })
      end,
      resume_cmd = function() end,
      hydrate = function() end,
    })

    local got
    providers.sessions_for("/tmp", function(s)
      got = s
    end)
    vim.wait(500, function()
      return got ~= nil
    end)

    assert.equals(2, #got)
    -- newest first
    assert.equals("2", got[1].id)
  end)

  it("ignores a provider's second callback invocation and keeps every other provider's sessions", function()
    providers.register({
      name = "flaky",
      sessions_for = function(_, cb)
        cb({ { id = "1", provider = "flaky", mtime = 100 } })
        cb({ { id = "2", provider = "flaky", mtime = 300 } }) -- must be ignored
      end,
      resume_cmd = function() end,
      hydrate = function() end,
    })
    providers.register({
      name = "good",
      sessions_for = function(_, cb)
        cb({ { id = "3", provider = "good", mtime = 200 } })
      end,
      resume_cmd = function() end,
      hydrate = function() end,
    })

    local fire_count = 0
    local got
    providers.sessions_for("/tmp", function(s)
      fire_count = fire_count + 1
      got = s
    end)

    assert.equals(1, fire_count)
    local ids = {}
    for _, s in ipairs(got) do
      ids[#ids + 1] = s.id
    end
    table.sort(ids)
    assert.same({ "1", "3" }, ids)
  end)

  it("warns via vim.notify at WARN level naming the offending provider on a second callback", function()
    local notified = {}
    local orig_notify = vim.notify
    vim.notify = function(msg, level)
      notified[#notified + 1] = { msg = msg, level = level }
    end

    providers.register({
      name = "flaky",
      sessions_for = function(_, cb)
        cb({})
        cb({})
      end,
      resume_cmd = function() end,
      hydrate = function() end,
    })

    local ok = pcall(function()
      providers.sessions_for("/tmp", function() end)
    end)
    vim.notify = orig_notify
    assert.is_true(ok)

    assert.equals(1, #notified)
    assert.equals(vim.log.levels.WARN, notified[1].level)
    assert.matches("flaky", notified[1].msg)
  end)

  it("does not warn when every provider behaves", function()
    local notify_count = 0
    local orig_notify = vim.notify
    vim.notify = function()
      notify_count = notify_count + 1
    end

    providers.register({
      name = "a",
      sessions_for = function(_, cb)
        cb({ { id = "1", provider = "a", mtime = 100 } })
      end,
      resume_cmd = function() end,
      hydrate = function() end,
    })

    providers.sessions_for("/tmp", function() end)
    vim.notify = orig_notify

    assert.equals(0, notify_count)
  end)

  it("breaks ties on id ascending when mtimes are equal", function()
    providers.register({
      name = "x",
      sessions_for = function(_, cb)
        cb({
          { id = "charlie", provider = "x", mtime = 200 },
          { id = "delta", provider = "x", mtime = 100 },
        })
      end,
      resume_cmd = function() end,
      hydrate = function() end,
    })
    providers.register({
      name = "y",
      sessions_for = function(_, cb)
        cb({
          { id = "alpha", provider = "y", mtime = 200 },
          { id = "bravo", provider = "y", mtime = 100 },
        })
      end,
      resume_cmd = function() end,
      hydrate = function() end,
    })

    local got
    providers.sessions_for("/tmp", function(s)
      got = s
    end)

    local ids = {}
    for _, s in ipairs(got) do
      ids[#ids + 1] = s.id
    end
    -- mtime 200 group first (alpha before charlie, ascending id), then mtime 100 group
    assert.same({ "alpha", "charlie", "bravo", "delta" }, ids)
  end)

  it("produces a deterministic order regardless of provider registration order", function()
    local function session(id, mtime)
      return { id = id, provider = "z", mtime = mtime }
    end

    providers.reset()
    providers.register({
      name = "p1",
      sessions_for = function(_, cb)
        cb({ session("charlie", 200), session("delta", 100) })
      end,
      resume_cmd = function() end,
      hydrate = function() end,
    })
    providers.register({
      name = "p2",
      sessions_for = function(_, cb)
        cb({ session("alpha", 200), session("bravo", 100) })
      end,
      resume_cmd = function() end,
      hydrate = function() end,
    })
    local got1
    providers.sessions_for("/tmp", function(s)
      got1 = s
    end)

    providers.reset()
    providers.register({
      name = "p2",
      sessions_for = function(_, cb)
        cb({ session("alpha", 200), session("bravo", 100) })
      end,
      resume_cmd = function() end,
      hydrate = function() end,
    })
    providers.register({
      name = "p1",
      sessions_for = function(_, cb)
        cb({ session("charlie", 200), session("delta", 100) })
      end,
      resume_cmd = function() end,
      hydrate = function() end,
    })
    local got2
    providers.sessions_for("/tmp", function(s)
      got2 = s
    end)

    local function ids_of(list)
      local ids = {}
      for _, s in ipairs(list) do
        ids[#ids + 1] = s.id
      end
      return ids
    end

    assert.same(ids_of(got1), ids_of(got2))
    assert.same({ "alpha", "charlie", "bravo", "delta" }, ids_of(got1))
  end)

  it("does not lose other providers' sessions when one provider throws before calling back", function()
    providers.register({
      name = "boom",
      sessions_for = function()
        error("boom exploded")
      end,
      resume_cmd = function() end,
      hydrate = function() end,
    })
    providers.register({
      name = "good",
      sessions_for = function(_, cb)
        cb({ { id = "1", provider = "good", mtime = 100 } })
      end,
      resume_cmd = function() end,
      hydrate = function() end,
    })

    local notified = {}
    local orig_notify = vim.notify
    vim.notify = function(msg, level)
      notified[#notified + 1] = { msg = msg, level = level }
    end

    local fire_count = 0
    local got
    local ok = pcall(function()
      providers.sessions_for("/tmp", function(s)
        fire_count = fire_count + 1
        got = s
      end)
    end)
    vim.notify = orig_notify

    assert.is_true(ok, "sessions_for must not raise even though one provider throws")
    assert.equals(1, fire_count)
    assert.equals(1, #got)
    assert.equals("1", got[1].id)

    assert.equals(1, #notified)
    assert.equals(vim.log.levels.WARN, notified[1].level)
    assert.matches("boom", notified[1].msg)
  end)

  it("does not double-settle a provider that calls back and then throws", function()
    providers.register({
      name = "flaky-throw",
      sessions_for = function(_, cb)
        cb({ { id = "1", provider = "flaky-throw", mtime = 100 } })
        error("boom after reporting")
      end,
      resume_cmd = function() end,
      hydrate = function() end,
    })
    providers.register({
      name = "good",
      sessions_for = function(_, cb)
        cb({ { id = "2", provider = "good", mtime = 200 } })
      end,
      resume_cmd = function() end,
      hydrate = function() end,
    })

    local fire_count = 0
    local got
    local ok = pcall(function()
      providers.sessions_for("/tmp", function(s)
        fire_count = fire_count + 1
        got = s
      end)
    end)

    assert.is_true(ok, "sessions_for must not raise even though one provider throws after reporting")
    assert.equals(1, fire_count)
    local ids = {}
    for _, s in ipairs(got) do
      ids[#ids + 1] = s.id
    end
    table.sort(ids)
    assert.same({ "1", "2" }, ids)
  end)

  it("finds a registered provider by name", function()
    local p = { name = "a", sessions_for = function() end, resume_cmd = function() end, hydrate = function() end }
    providers.register(p)
    assert.equals(p, providers.find("a"))
  end)

  it("returns nil from find() when no provider matches the name", function()
    assert.is_nil(providers.find("missing"))
  end)

  it("dispatches hydrate to the session's own provider", function()
    providers.register({
      name = "a",
      sessions_for = function() end,
      resume_cmd = function() end,
      hydrate = function(s)
        s.title = "hydrated by a"
        return s
      end,
    })
    providers.register({
      name = "b",
      sessions_for = function() end,
      resume_cmd = function() end,
      hydrate = function(s)
        s.title = "hydrated by b"
        return s
      end,
    })

    local session = { id = "1", provider = "b" }
    providers.hydrate(session)

    assert.equals("hydrated by b", session.title)
  end)

  it("returns the session untouched when its provider is unknown", function()
    local session = { id = "1", provider = "ghost" }
    local result = providers.hydrate(session)
    assert.equals(session, result)
    assert.is_nil(session.title)
  end)

  it("warns via vim.notify instead of propagating when hydrate throws", function()
    providers.register({
      name = "boom",
      sessions_for = function() end,
      resume_cmd = function() end,
      hydrate = function()
        error("hydrate exploded")
      end,
    })

    local notified = {}
    local orig_notify = vim.notify
    vim.notify = function(msg, level)
      notified[#notified + 1] = { msg = msg, level = level }
    end

    local session = { id = "1", provider = "boom" }
    local ok, result = pcall(providers.hydrate, session)
    vim.notify = orig_notify

    assert.is_true(ok, "providers.hydrate must not raise even though the provider's hydrate throws")
    assert.equals(session, result)
    assert.equals(1, #notified)
    assert.equals(vim.log.levels.WARN, notified[1].level)
    assert.matches("boom", notified[1].msg)
  end)
end)
