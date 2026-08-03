describe("test harness", function()
  it("loads the plugin runtime path", function()
    -- vim.fn.globpath returns "" (not nil) when nothing matches, so
    -- asserting is_not_nil would pass even with a broken runtimepath.
    -- Assert non-empty to actually verify lua/switchyard is reachable.
    local found = vim.fn.globpath(vim.o.runtimepath, "lua/switchyard")
    assert.is_not.equal("", found)
  end)
end)
