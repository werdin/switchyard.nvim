local path = require("switchyard.path")

describe("path.contains", function()
  it("is true when child equals parent exactly", function()
    assert.is_true(path.contains("/repo", "/repo"))
  end)

  it("is true for a direct child", function()
    assert.is_true(path.contains("/repo", "/repo/src"))
  end)

  it("is true for a deep descendant", function()
    assert.is_true(path.contains("/repo", "/repo/a/b/c"))
  end)

  it("does not treat a sibling with a shared string prefix as contained", function()
    -- "/repo/feature-x" must not be considered inside "/repo/feat": this is
    -- exactly the trap a raw string-prefix comparison (rather than a
    -- segment-aware one) would fall into.
    assert.is_false(path.contains("/repo/feat", "/repo/feature-x"))
  end)

  it("tolerates a trailing slash on the parent", function()
    assert.is_true(path.contains("/repo/", "/repo/src"))
  end)

  it("tolerates a trailing slash on the child", function()
    assert.is_true(path.contains("/repo", "/repo/src/"))
  end)

  it("is false for a path that is not a descendant at all", function()
    assert.is_false(path.contains("/repo", "/elsewhere"))
  end)

  it("treats the root directory as containing everything", function()
    assert.is_true(path.contains("/", "/repo/src"))
  end)
end)
