local git = require("switchyard.git")

local CLEAN_AHEAD = table.concat({
  "# branch.oid 02f6f2853b2b82911847223bcc69d8e1cef5bdbe",
  "# branch.head main",
  "# branch.upstream origin/main",
  "# branch.ab +1 -0",
}, "\n")

local DIRTY = table.concat({
  "# branch.oid abc123",
  "# branch.head feat/289",
  "# branch.upstream origin/feat/289",
  "# branch.ab +2 -1",
  "1 .M N... 100644 100644 100644 aaa bbb src/Order.php",
  "1 M. N... 100644 100644 100644 ccc ddd src/Refund.php",
  "? untracked.txt",
}, "\n")

local NO_UPSTREAM = table.concat({
  "# branch.oid abc123",
  "# branch.head feat/local-only",
}, "\n")

local DETACHED = table.concat({
  "# branch.oid abc123",
  "# branch.head (detached)",
}, "\n")

describe("git.parse_status", function()
  it("reads ahead and behind counts", function()
    local st = git.parse_status(CLEAN_AHEAD)
    assert.equals(1, st.ahead)
    assert.equals(0, st.behind)
  end)

  it("reports a clean tree as zero dirty files", function()
    assert.equals(0, git.parse_status(CLEAN_AHEAD).dirty)
  end)

  it("counts every non-header line as a changed path", function()
    assert.equals(3, git.parse_status(DIRTY).dirty)
  end)

  it("reads the upstream ref", function()
    assert.equals("origin/feat/289", git.parse_status(DIRTY).upstream)
  end)

  it("leaves ahead/behind nil when there is no upstream", function()
    local st = git.parse_status(NO_UPSTREAM)
    assert.is_nil(st.upstream)
    assert.is_nil(st.ahead)
    assert.is_nil(st.behind)
  end)

  it("reports a detached head", function()
    assert.is_true(git.parse_status(DETACHED).detached)
  end)

  it("handles empty input", function()
    assert.equals(0, git.parse_status("").dirty)
  end)
end)
