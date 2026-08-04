local git = require("switchyard.git")

describe("git.strip_git_dir_suffix", function()
  it("strips /.git from a normal checkout's common-dir", function()
    assert.equals("/home/werdin/projects/api", git.strip_git_dir_suffix("/home/werdin/projects/api/.git"))
  end)

  it("leaves a bare repository path unchanged", function()
    local bare = "/home/werdin/projects/api.git"
    assert.equals(bare, git.strip_git_dir_suffix(bare))
  end)

  it("strips a trailing slash after /.git", function()
    assert.equals("/home/werdin/projects/api", git.strip_git_dir_suffix("/home/werdin/projects/api/.git/"))
  end)

  it("does not mangle a non-bare checkout whose directory legitimately ends in .git", function()
    assert.equals(
      "/tmp/scratch/myrepo.git",
      git.strip_git_dir_suffix("/tmp/scratch/myrepo.git/.git")
    )
  end)

  it("leaves a submodule's .git/modules metadata directory unchanged (known limitation)", function()
    local submodule_gitdir = "/home/werdin/projects/api/.git/modules/vendor-lib"
    assert.equals(submodule_gitdir, git.strip_git_dir_suffix(submodule_gitdir))
  end)
end)
