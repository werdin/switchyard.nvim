local switchyard = require("switchyard")
local providers = require("switchyard.providers")

describe("switchyard.setup", function()
  before_each(function()
    providers.reset()
  end)

  it("registers the claude provider by default", function()
    switchyard.setup({})
    local names = {}
    for _, p in ipairs(providers.enabled()) do
      names[#names + 1] = p.name
    end
    assert.same({ "claude" }, names)
  end)

  it("registers nothing when providers are disabled", function()
    switchyard.setup({ providers = {} })
    assert.same({}, providers.enabled())
  end)

  it("exposes the resolved configuration", function()
    switchyard.setup({ worktree_dir = "wt" })
    assert.equals("wt", switchyard.config.worktree_dir)
  end)

  it("is idempotent", function()
    switchyard.setup({})
    switchyard.setup({})
    assert.equals(1, #providers.enabled())
  end)

  it("keeps loading the remaining providers when one name is unknown", function()
    switchyard.setup({ providers = { "no_such_provider", "claude" } })
    assert.is_not_nil(providers.find("claude"))
  end)
end)
