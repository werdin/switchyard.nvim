local git = require("switchyard.git")

local SAMPLE = table.concat({
  "worktree /home/werdin/projects/ticketcrm/api",
  "HEAD 66fd2cce859a2dac91ec54df26919d9d9c3cca04",
  "branch refs/heads/fix-partner-place-duplicate-prices",
  "",
  "worktree /home/werdin/projects/ticketcrm/api-deploy-fix",
  "HEAD 8d1042ae899623ec16cd2dee720d00ce284fa098",
  "branch refs/heads/fix-deploy-jobs-downtime",
  "",
  "worktree /home/werdin/projects/ticketcrm/api/.claude/worktrees/feat-fixtures",
  "HEAD 38b82f4372fc1de40f1eed7aa86bd139ea1d6fbd",
  "branch refs/heads/feat-fixtures",
  "",
}, "\n")

local DETACHED = table.concat({
  "worktree /home/werdin/repo",
  "HEAD aaaa111",
  "branch refs/heads/main",
  "",
  "worktree /home/werdin/repo/wt/spike",
  "HEAD bbbb222",
  "detached",
  "",
}, "\n")

local BARE = table.concat({
  "worktree /home/werdin/repo.git",
  "bare",
  "",
  "worktree /home/werdin/repo/main",
  "HEAD cccc333",
  "branch refs/heads/main",
  "",
}, "\n")

-- Captured verbatim from real `git worktree list --porcelain` (git 2.55.0,
-- LC_ALL=C), against a throwaway repo built like this:
--   git init repo && cd repo && git commit --allow-empty -m init
--   git worktree add -b spike-branch "../wt spike" spike   # path with a space
--   git worktree add -b locked-branch ../wt-locked
--   git worktree lock --reason "long-running feature" ../wt-locked
--   rm -rf "../wt spike"                                   # makes it prunable
--   git worktree list --porcelain
-- Exercises two real-world shapes at once: a `locked`/`prunable` annotation
-- line (each followed by a free-text reason) and a worktree path containing
-- a space.
local REAL_CAPTURE = table.concat({
  "worktree /tmp/claude-1000/-home-werdin-nixos-config/972ca14e-1194-4f81-a8d3-109f40ee1a31/scratchpad/wt-demo/repo",
  "HEAD 160d38e7e7393a6c96f2f716747ee63f5b7a31d9",
  "branch refs/heads/main",
  "",
  "worktree /tmp/claude-1000/-home-werdin-nixos-config/972ca14e-1194-4f81-a8d3-109f40ee1a31/scratchpad/wt-demo/wt spike",
  "HEAD 160d38e7e7393a6c96f2f716747ee63f5b7a31d9",
  "branch refs/heads/spike-branch",
  "prunable gitdir file points to non-existent location",
  "",
  "worktree /tmp/claude-1000/-home-werdin-nixos-config/972ca14e-1194-4f81-a8d3-109f40ee1a31/scratchpad/wt-demo/wt-locked",
  "HEAD 160d38e7e7393a6c96f2f716747ee63f5b7a31d9",
  "branch refs/heads/locked-branch",
  "locked long-running feature",
  "",
}, "\n")

describe("git.parse_worktree_list", function()
  it("returns one entry per block", function()
    local wts = git.parse_worktree_list(SAMPLE)
    assert.equals(3, #wts)
  end)

  it("extracts path, head and short branch name", function()
    local wts = git.parse_worktree_list(SAMPLE)
    assert.equals("/home/werdin/projects/ticketcrm/api", wts[1].path)
    assert.equals("66fd2cce859a2dac91ec54df26919d9d9c3cca04", wts[1].head)
    assert.equals("fix-partner-place-duplicate-prices", wts[1].branch)
  end)

  it("marks only the first entry as main", function()
    local wts = git.parse_worktree_list(SAMPLE)
    assert.is_true(wts[1].is_main)
    assert.is_false(wts[2].is_main)
    assert.is_false(wts[3].is_main)
  end)

  it("finds worktrees outside .claude/worktrees", function()
    local wts = git.parse_worktree_list(SAMPLE)
    assert.equals("/home/werdin/projects/ticketcrm/api-deploy-fix", wts[2].path)
  end)

  it("handles detached worktrees", function()
    local wts = git.parse_worktree_list(DETACHED)
    assert.is_true(wts[2].detached)
    assert.is_nil(wts[2].branch)
  end)

  it("handles a bare main repository", function()
    local wts = git.parse_worktree_list(BARE)
    assert.is_true(wts[1].bare)
    assert.is_nil(wts[1].head)
    assert.equals("main", wts[2].branch)
  end)

  it("returns an empty list for empty input", function()
    assert.same({}, git.parse_worktree_list(""))
  end)

  it("ignores locked/prunable annotation lines without leaking stray fields", function()
    local wts = git.parse_worktree_list(REAL_CAPTURE)
    assert.equals(3, #wts)

    assert.equals(
      "/tmp/claude-1000/-home-werdin-nixos-config/972ca14e-1194-4f81-a8d3-109f40ee1a31/scratchpad/wt-demo/wt spike",
      wts[2].path
    )
    assert.equals("spike-branch", wts[2].branch)
    assert.is_nil(wts[2].prunable)
    assert.is_nil(wts[2].locked)
    assert.is_nil(wts[2].reason)

    assert.equals(
      "/tmp/claude-1000/-home-werdin-nixos-config/972ca14e-1194-4f81-a8d3-109f40ee1a31/scratchpad/wt-demo/wt-locked",
      wts[3].path
    )
    assert.equals("locked-branch", wts[3].branch)
    assert.is_nil(wts[3].prunable)
    assert.is_nil(wts[3].locked)
    assert.is_nil(wts[3].reason)
  end)

  it("does not truncate a worktree path containing a space", function()
    local wts = git.parse_worktree_list(REAL_CAPTURE)
    assert.equals(
      "/tmp/claude-1000/-home-werdin-nixos-config/972ca14e-1194-4f81-a8d3-109f40ee1a31/scratchpad/wt-demo/wt spike",
      wts[2].path
    )
  end)
end)
