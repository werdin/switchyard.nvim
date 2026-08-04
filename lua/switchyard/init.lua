local M = {}

---@class SwitchyardConfig
---@field worktree_dir string   path, relative to the repository root, for new worktrees
---@field providers string[]    provider names to enable
---@field claude table          options forwarded to the claude provider

---@type SwitchyardConfig
local defaults = {
  worktree_dir = ".claude/worktrees",
  providers = { "claude" },
  claude = { cmd = { "claude" } },
}

---@type SwitchyardConfig
M.config = vim.deepcopy(defaults)

--- Configure the plugin and register the enabled providers.
---@param opts SwitchyardConfig?
function M.setup(opts)
  M.config = vim.tbl_deep_extend("force", vim.deepcopy(defaults), opts or {})
  if opts and opts.providers then
    M.config.providers = opts.providers -- replace outright, do not merge lists
  end

  local providers = require("switchyard.providers")
  providers.reset()

  -- One bad provider must not stop the others from loading, so every step
  -- that can raise is guarded: the require, the provider's own setup, and
  -- registration (which asserts on a malformed provider table).
  for _, name in ipairs(M.config.providers) do
    local ok, provider = pcall(require, "switchyard.providers." .. name)
    if not ok then
      vim.notify("switchyard: unknown provider " .. name, vim.log.levels.WARN)
    else
      local loaded = true
      if provider.setup then
        local setup_ok, err = pcall(provider.setup, M.config[name])
        if not setup_ok then
          loaded = false
          vim.notify(
            ("switchyard: provider %s failed to configure: %s"):format(name, err),
            vim.log.levels.WARN
          )
        end
      end
      if loaded then
        local reg_ok, err = pcall(providers.register, provider)
        if not reg_ok then
          vim.notify(
            ("switchyard: provider %s is not a valid provider: %s"):format(name, err),
            vim.log.levels.WARN
          )
        end
      end
    end
  end

  require("switchyard.actions").setup({ worktree_dir = M.config.worktree_dir })
end

--- Open the worktree picker.
---@param opts table?
function M.open(opts)
  require("switchyard.picker").worktrees(opts)
end

return M
