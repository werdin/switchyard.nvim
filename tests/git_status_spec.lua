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

-- Real capture: upstream configured, then the remote branch was deleted and
-- `git fetch --prune` run locally. Git keeps `branch.upstream` but drops
-- `branch.ab` entirely — this is shape-identical to "ahead/behind not yet
-- computed", so a later change must not default ahead/behind to 0 here.
local UPSTREAM_GONE = table.concat({
  "# branch.oid 996bda9bc642942cc37fbc0aab1beddf9b41079e",
  "# branch.head main",
  "# branch.upstream origin/main",
}, "\n")

-- Real capture: `git mv old_name.txt new_name.txt` staged. Porcelain v2 emits
-- a single "2 R." line with the two paths tab-separated; this must count as
-- one changed entry, not two.
local RENAME = table.concat({
  "# branch.oid 30f9de73b1b680c73799e73c5c7eb4d5931b7ae3",
  "# branch.head main",
  "2 R. N... 100644 100644 100644 de24e3f6aa006368adbbd63c4354f65a825b0b5a de24e3f6aa006368adbbd63c4354f65a825b0b5a R100 new_name.txt\told_name.txt",
}, "\n")

-- Real capture: two branches merged with a conflicting edit to the same
-- file, `git merge` left mid-conflict. Porcelain v2 marks it with a "u" line.
local UNMERGED = table.concat({
  "# branch.oid c5d3d45e87b282778a93db2abf167a7f4c5f01a4",
  "# branch.head branch_b",
  "u UU N... 100644 100644 100644 100644 df967b96a579e45a18b8251732d16804b2e56a55 2930e61b1aa4ed093e18b78366ec793e169ff88f e3c8025608a6c4ddd7b1e451e7c0a1c74b489617 f.txt",
}, "\n")

-- Real capture: a repo with no commits yet. Git emits "# branch.oid (initial)"
-- instead of a real oid — a header line matching none of the three known
-- patterns — alongside one real untracked entry.
local UNRECOGNISED_HEADER = table.concat({
  "# branch.oid (initial)",
  "# branch.head main",
  "? u.txt",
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

  it("reports upstream but leaves ahead/behind nil when the ab line is absent", function()
    local st = git.parse_status(UPSTREAM_GONE)
    assert.equals("origin/main", st.upstream)
    assert.is_nil(st.ahead)
    assert.is_nil(st.behind)
  end)

  it("counts a rename as one changed entry, not two", function()
    assert.equals(1, git.parse_status(RENAME).dirty)
  end)

  it("counts an unmerged/conflict entry as dirty", function()
    assert.equals(1, git.parse_status(UNMERGED).dirty)
  end)

  it("ignores an unrecognised header line without inflating dirty", function()
    local st = git.parse_status(UNRECOGNISED_HEADER)
    assert.equals(1, st.dirty)
    assert.is_nil(st.upstream)
  end)
end)
