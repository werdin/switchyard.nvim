---@class SwitchyardSession
---@field id string            session identifier
---@field provider string      provider name, e.g. "claude"
---@field path string          path to the session file on disk
---@field mtime integer        last modification time, unix seconds
---@field title string?        agent-generated session title
---@field first_prompt string? first prompt the user sent
---@field last_prompt string?  last prompt the user sent
---@field message_count integer
---@field duration_sec integer?
---@field files string[]       files the agent edited
---@field version string?      agent version string

---@class SwitchyardProvider
---@field name string
--- Contract: `sessions_for` must invoke `cb` exactly once. A second invocation
--- is ignored (with a WARN notification naming the provider) so one flaky
--- provider cannot corrupt the aggregate result for every other provider. A
--- provider that never calls back at all is a known, accepted limitation for
--- v1: `M.sessions_for` will simply hang and never call its own callback.
---@field sessions_for fun(cwd: string, cb: fun(sessions: SwitchyardSession[]))
---@field resume_cmd fun(session: SwitchyardSession): string[]

local M = {}

---@type SwitchyardProvider[]
local registry = {}

--- Register a provider, replacing any previous one with the same name.
---@param provider SwitchyardProvider
function M.register(provider)
  assert(type(provider) == "table", "provider must be a table")
  assert(type(provider.name) == "string", "provider.name must be a string")
  assert(type(provider.sessions_for) == "function", "provider.sessions_for must be a function")
  assert(type(provider.resume_cmd) == "function", "provider.resume_cmd must be a function")

  for i, existing in ipairs(registry) do
    if existing.name == provider.name then
      registry[i] = provider
      return
    end
  end
  registry[#registry + 1] = provider
end

--- Drop every registered provider. Used by tests.
function M.reset()
  registry = {}
end

---@return SwitchyardProvider[]
function M.enabled()
  return registry
end

--- Gather sessions from every provider for `cwd`, newest first (ties broken
--- by ascending `id` so the order is deterministic across calls).
---@param cwd string
---@param cb fun(sessions: SwitchyardSession[])
function M.sessions_for(cwd, cb)
  local pending = #registry
  if pending == 0 then
    cb({})
    return
  end

  local all = {}
  for _, provider in ipairs(registry) do
    -- One-shot guard: a provider must call its callback exactly once. If it
    -- calls back again, ignore the extra call and warn instead of letting a
    -- premature `pending == 0` fire the aggregate early and silently drop
    -- every session still to come from the remaining providers.
    local done = false
    provider.sessions_for(cwd, function(sessions)
      if done then
        vim.notify(
          string.format(
            "switchyard: provider '%s' called its sessions_for callback more than once; ignoring the extra call",
            provider.name
          ),
          vim.log.levels.WARN
        )
        return
      end
      done = true

      for _, session in ipairs(sessions or {}) do
        all[#all + 1] = session
      end
      pending = pending - 1
      if pending == 0 then
        table.sort(all, function(a, b)
          local a_mtime, b_mtime = a.mtime or 0, b.mtime or 0
          if a_mtime ~= b_mtime then
            return a_mtime > b_mtime
          end
          return (a.id or "") < (b.id or "")
        end)
        cb(all)
      end
    end)
  end
end

return M
