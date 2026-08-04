local switch = require("switchyard.switch")

--- Register throwaway User-autocmd listeners for the switch lifecycle events
--- and return functions that report whether each fired.
local function watch_switchyard_autocmds()
  local leave_fired, enter_fired = false, false

  local leave_au = vim.api.nvim_create_autocmd("User", {
    pattern = "SwitchyardLeavePre",
    callback = function()
      leave_fired = true
    end,
  })
  local enter_au = vim.api.nvim_create_autocmd("User", {
    pattern = "SwitchyardEnter",
    callback = function()
      enter_fired = true
    end,
  })

  return {
    leave_fired = function()
      return leave_fired
    end,
    enter_fired = function()
      return enter_fired
    end,
    stop = function()
      vim.api.nvim_del_autocmd(leave_au)
      vim.api.nvim_del_autocmd(enter_au)
    end,
  }
end

describe("switch.to", function()
  local original_cwd

  before_each(function()
    original_cwd = vim.fn.getcwd()
  end)

  after_each(function()
    vim.fn.chdir(original_cwd)
  end)

  describe("a target that cannot be switched into", function()
    it("returns false and fires no autocmds for a nonexistent path", function()
      local watch = watch_switchyard_autocmds()

      local result = switch.to("/no/such/place/switchyard-does-not-exist")

      watch.stop()
      assert.is_false(result)
      assert.is_false(watch.leave_fired())
      assert.is_false(watch.enter_fired())
      assert.equals(original_cwd, vim.fn.getcwd())
    end)

    it("returns false for a file rather than a directory", function()
      local tmp = vim.fn.tempname()
      vim.fn.writefile({ "not a directory" }, tmp)

      local result = switch.to(tmp)

      vim.fn.delete(tmp)
      assert.is_false(result)
      assert.equals(original_cwd, vim.fn.getcwd())
    end)
  end)

  describe("already at the target", function()
    local dir

    before_each(function()
      dir = vim.fn.tempname()
      vim.fn.mkdir(dir, "p")
      vim.fn.chdir(dir)
    end)

    after_each(function()
      vim.fn.chdir(original_cwd)
      vim.fn.delete(dir, "rf")
    end)

    it("returns true without switching for the exact same directory", function()
      local watch = watch_switchyard_autocmds()

      local result = switch.to(dir)

      watch.stop()
      assert.is_true(result)
      assert.is_false(watch.leave_fired())
      assert.equals(dir, vim.fn.getcwd())
    end)

    it("returns true without switching when the path differs only by a trailing slash", function()
      local watch = watch_switchyard_autocmds()

      local result = switch.to(dir .. "/")

      watch.stop()
      assert.is_true(result)
      assert.is_false(watch.leave_fired())
      assert.equals(dir, vim.fn.getcwd())
    end)

    it("returns true without switching through a symlink to the current directory", function()
      local link = dir .. "-link"
      assert(vim.uv.fs_symlink(dir, link))
      local watch = watch_switchyard_autocmds()

      local result = switch.to(link)

      watch.stop()
      vim.fn.delete(link)
      assert.is_true(result)
      assert.is_false(watch.leave_fired())
    end)
  end)
end)
