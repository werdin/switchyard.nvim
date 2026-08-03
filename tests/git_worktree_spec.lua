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
end)
