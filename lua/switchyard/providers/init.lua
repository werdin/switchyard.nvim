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
---@field hydrate fun(session: SwitchyardSession): SwitchyardSession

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
  assert(type(provider.hydrate) == "function", "provider.hydrate must be a function")

  for i, existing in ipairs(registry) do
    if existing.name == provider.name then
      registry[i] = provider
      return
    end
  end
  registry[#registry + 1] = provider
end

--- Drop every registered provider, leaving the registry empty. Called by
--- tests to isolate examples, and by `setup()` (Task 15) at the start of
--- every configuration so re-running `setup()` doesn't accumulate stale
--- providers from a previous call.
function M.reset()
  registry = {}
end

---@return SwitchyardProvider[]
function M.enabled()
  return registry
end

--- Look up a registered provider by name.
---@param name string
---@return SwitchyardProvider|nil
function M.find(name)
  for _, provider in ipairs(registry) do
    if provider.name == name then
      return provider
    end
  end
  return nil
end

--- Fill in a session's descriptive fields via its own provider.
--- Sessions arrive from `sessions_for` carrying only id/path/mtime, because
--- reading them all eagerly is far too slow; callers hydrate what they show.
--- Returns the session unchanged if its provider is gone or has no hydrate.
---@param session SwitchyardSession
---@return SwitchyardSession
function M.hydrate(session)
  local provider = M.find(session.provider)
  if not provider or not provider.hydrate then
    return session
  end
  local ok, result = pcall(provider.hydrate, session)
  if not ok then
    vim.notify(
      ("switchyard: provider '%s' failed to hydrate a session: %s"):format(session.provider, result),
      vim.log.levels.WARN
    )
    return session
  end
  return result or session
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
    -- calls back again (or throws after already reporting), ignore the extra
    -- call/error instead of letting a premature `pending == 0` fire the
    -- aggregate early and silently drop every session still to come from the
    -- remaining providers.
    local done = false

    --- Settle this provider's contribution exactly once. Returns true the
    --- first time it is called for this provider, false on any later call.
    local function settle(sessions)
      if done then
        return false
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
      return true
    end

    local ok, err = pcall(provider.sessions_for, cwd, function(sessions)
      if not settle(sessions) then
        vim.notify(
          string.format(
            "switchyard: provider '%s' called its sessions_for callback more than once; ignoring the extra call",
            provider.name
          ),
          vim.log.levels.WARN
        )
      end
    end)

    if not ok then
      -- The provider raised synchronously, either before calling back at all
      -- or after already reporting. In the latter case `done` is already
      -- true, so `settle` below is a no-op and `pending` is not decremented
      -- a second time. In the former case this treats the provider as
      -- having reported zero sessions, so the aggregate still completes for
      -- everyone else instead of hanging or never firing.
      if settle({}) then
        vim.notify(
          string.format(
            "switchyard: provider '%s' threw an error in sessions_for; treating it as zero sessions: %s",
            provider.name,
            tostring(err)
          ),
          vim.log.levels.WARN
        )
      end
    end
  end
end

return M
