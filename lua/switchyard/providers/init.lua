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

--- Gather sessions from every provider for `cwd`, newest first.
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
    provider.sessions_for(cwd, function(sessions)
      for _, session in ipairs(sessions or {}) do
        all[#all + 1] = session
      end
      pending = pending - 1
      if pending == 0 then
        table.sort(all, function(a, b)
          return (a.mtime or 0) > (b.mtime or 0)
        end)
        cb(all)
      end
    end)
  end
end

return M
