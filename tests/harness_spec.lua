describe("test harness", function()
  it("puts the repo root on the runtimepath", function()
    -- vim.fn.globpath returns "" (not nil) when nothing matches, so
    -- asserting is_not_nil would pass even with a broken runtimepath.
    -- Probe for a file that is committed today (this file's own sibling,
    -- minimal_init.lua) rather than lua/switchyard, which doesn't exist
    -- until a later task adds real source files.
    local found = vim.fn.globpath(vim.o.runtimepath, "tests/minimal_init.lua")
    assert.is_not.equal("", found)
  end)
end)
