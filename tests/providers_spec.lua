local providers = require("switchyard.providers")

describe("providers registry", function()
  before_each(function()
    providers.reset()
  end)

  it("starts empty", function()
    assert.same({}, providers.enabled())
  end)

  it("returns registered providers in registration order", function()
    providers.register({ name = "a", sessions_for = function() end, resume_cmd = function() end })
    providers.register({ name = "b", sessions_for = function() end, resume_cmd = function() end })
    local names = {}
    for _, p in ipairs(providers.enabled()) do
      names[#names + 1] = p.name
    end
    assert.same({ "a", "b" }, names)
  end)

  it("replaces a provider registered twice under the same name", function()
    providers.register({ name = "a", sessions_for = function() end, resume_cmd = function() end })
    providers.register({ name = "a", sessions_for = function() end, resume_cmd = function() end })
    assert.equals(1, #providers.enabled())
  end)

  it("rejects a provider missing required fields", function()
    assert.has_error(function()
      providers.register({ name = "broken" })
    end)
  end)

  it("collects sessions from every provider", function()
    providers.register({
      name = "a",
      sessions_for = function(_, cb)
        cb({ { id = "1", provider = "a", mtime = 100 } })
      end,
      resume_cmd = function() end,
    })
    providers.register({
      name = "b",
      sessions_for = function(_, cb)
        cb({ { id = "2", provider = "b", mtime = 200 } })
      end,
      resume_cmd = function() end,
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
end)
