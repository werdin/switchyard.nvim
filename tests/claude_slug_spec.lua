local claude = require("switchyard.providers.claude")

describe("claude.slug", function()
  it("replaces every slash with a dash", function()
    assert.equals("-home-werdin-nixos-config", claude.slug("/home/werdin/nixos-config"))
  end)

  it("replaces dots with a dash, producing the double dash before claude", function()
    assert.equals(
      "-home-werdin-projects-api--claude-worktrees-feat-289",
      claude.slug("/home/werdin/projects/api/.claude/worktrees/feat-289")
    )
  end)

  it("replaces dots inside ordinary directory names", function()
    assert.equals("-home-werdin-projects-nodeart-app", claude.slug("/home/werdin/projects/nodeart.app"))
  end)

  it("strips a trailing slash so it does not add a dash", function()
    assert.equals("-home-werdin-repo", claude.slug("/home/werdin/repo/"))
  end)
end)
