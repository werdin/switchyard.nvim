local M = {}

local health = vim.health

-- Everything switchyard cannot work without, plus what it merely degrades
-- without: `git worktree list --porcelain` gained the fields we parse in 2.30,
-- and the workspace switch is built on persistence.nvim's per-cwd sessions.
local MIN_GIT = { 2, 30 }

--- Compare a parsed version against a minimum, both as {major, minor}.
---@param have integer[]
---@param want integer[]
---@return boolean
local function at_least(have, want)
  if have[1] ~= want[1] then
    return have[1] > want[1]
  end
  return have[2] >= want[2]
end

--- Extract {major, minor} from `git --version` output.
---@param output string
---@return integer[]?
function M.parse_git_version(output)
  local major, minor = output:match("(%d+)%.(%d+)")
  if not major then
    return nil
  end
  return { tonumber(major), tonumber(minor) }
end

local function check_neovim()
  if vim.fn.has("nvim-0.10") == 1 then
    health.ok("Neovim " .. tostring(vim.version()))
  else
    health.error("Neovim 0.10 or newer is required (uses vim.uv, vim.system, vim.lsp.get_clients)")
  end
end

local function check_git()
  if vim.fn.executable("git") == 0 then
    health.error("git not found in $PATH")
    return
  end

  local res = vim.system({ "git", "--version" }, { text = true }):wait()
  local version = res.code == 0 and M.parse_git_version(res.stdout or "") or nil
  if not version then
    health.warn("could not determine the git version; " .. table.concat(MIN_GIT, ".") .. " or newer is required")
  elseif at_least(version, MIN_GIT) then
    health.ok(("git %d.%d"):format(version[1], version[2]))
  else
    health.error(("git %d.%d found, %d.%d or newer is required"):format(version[1], version[2], MIN_GIT[1], MIN_GIT[2]))
  end
end

local function check_plugins()
  if pcall(require, "snacks") then
    health.ok("snacks.nvim found")
  else
    health.error("snacks.nvim not found — the picker cannot open without it")
  end

  if pcall(require, "persistence") then
    health.ok("persistence.nvim found")
  else
    health.warn(
      "persistence.nvim not found — switching still changes directory and wipes buffers, "
        .. "but no per-worktree session is saved or restored"
    )
  end

  if pcall(require, "neo-tree") then
    health.ok("neo-tree.nvim found — the file tree follows a switch")
  else
    health.info("neo-tree.nvim not found — optional, only used to re-root the file tree after a switch")
  end
end

local function check_providers()
  local providers = require("switchyard.providers").enabled()
  if #providers == 0 then
    health.warn("no session providers registered — call require('switchyard').setup()")
    return
  end

  for _, provider in ipairs(providers) do
    health.ok("provider " .. provider.name .. " registered")
  end

  -- The command is only spawned when a session is resumed, so a missing
  -- binary is a warning: the picker itself keeps working.
  local claude = require("switchyard").config.claude or {}
  local cmd = (claude.cmd or {})[1]
  if require("switchyard.providers").find("claude") and cmd then
    if vim.fn.executable(cmd) == 1 then
      health.ok(("claude command %q found"):format(cmd))
    else
      health.warn(("claude command %q not found in $PATH — resuming a session will fail"):format(cmd))
    end
  end
end

function M.check()
  health.start("switchyard")
  check_neovim()
  check_git()
  check_plugins()
  check_providers()
end

return M
