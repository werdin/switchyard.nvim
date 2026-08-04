local git = require("switchyard.git")
local providers = require("switchyard.providers")
local recap = require("switchyard.recap")
local switch = require("switchyard.switch")

local M = {}

-- How many sessions a worktree preview reads and renders. Reading a session
-- file is the expensive part, so this bounds the cost of moving the cursor.
local PREVIEW_SESSIONS = 5

-- How many sessions the session picker hydrates eagerly, before it ever
-- opens. Unlike the worktree level -- which lists sessions only as a count
-- and hydrates nothing until the cursor lands on a row -- this level's rows
-- *are* titles and prompts: an id-only label is close to useless when the
-- entire point of the screen is picking a session by what it was about. That
-- is worth paying for up front, but not without a bound: hydrating averages
-- ~2.7 ms/session cold (measured on real session files up to ~1.3 MB each),
-- and the largest worktree seen in practice has 54 sessions (~145 ms total,
-- once -- the provider caches hydration, so every later open of the same
-- worktree is near-instant). A long-lived main branch could accumulate far
-- more than that, so this cap keeps the worst case near half a second
-- instead of growing unbounded. Sessions arrive newest-first, so the ones
-- past the cap are the oldest and least likely to be what the user wants
-- right now; they still appear in the list, just with an id label instead of
-- a title, exactly like every row does before Task 12 hydrated anything.
local SESSION_HYDRATE_CAP = 200

--- Short, aligned status suffix for a worktree row.
---@param wt SwitchyardWorktree
---@return string
function M.status_text(wt)
  -- nil dirty means git status failed for this worktree; do not let it fall
  -- through to "clean".
  if wt.dirty == nil then
    return "status unknown"
  end

  local parts = {}
  if wt.dirty > 0 then
    parts[#parts + 1] = "±" .. wt.dirty
  end
  if wt.ahead and wt.ahead > 0 then
    parts[#parts + 1] = "↑" .. wt.ahead
  end
  if wt.behind and wt.behind > 0 then
    parts[#parts + 1] = "↓" .. wt.behind
  end
  if #parts == 0 then
    return "clean"
  end
  return table.concat(parts, " ")
end

--- Normalize a path for segment-wise comparison: strip any trailing
--- slash(es), then add back exactly one. Comparing two paths this way (with
--- both sides carrying a trailing separator) is what stops "/repo/feat" from
--- being mistaken for a prefix of "/repo/feature-x" -- a raw string-prefix
--- check would pass that, since "/repo/feat" literally starts "/repo/feat...".
---@param path string
---@return string
local function with_trailing_sep(path)
  return (path:gsub("/+$", "")) .. "/"
end

--- Pick which worktree the cursor is currently inside, for the "you are
--- here" marker. Worktrees created under `.claude/worktrees/<branch>` live
--- physically inside the main worktree's directory, so cwd can legitimately
--- match more than one worktree's path at once; the longest match is the one
--- that actually contains cwd most specifically, so that wins.
---@param worktrees SwitchyardWorktree[]
---@param cwd string
---@return SwitchyardWorktree?
function M.current_worktree(worktrees, cwd)
  local cwd_sep = with_trailing_sep(cwd)
  local best, best_len = nil, -1
  for _, wt in ipairs(worktrees) do
    local wt_sep = with_trailing_sep(wt.path)
    if cwd_sep:sub(1, #wt_sep) == wt_sep and #wt_sep > best_len then
      best = wt
      best_len = #wt_sep
    end
  end
  return best
end

--- Build picker items from the worktrees of the repository at `cwd`.
---@param cwd string
---@param cb fun(items: table[])
local function collect(cwd, cb)
  git.worktrees(cwd, function(worktrees)
    if #worktrees == 0 then
      cb({})
      return
    end

    local items = {}
    local pending = #worktrees

    for index, wt in ipairs(worktrees) do
      providers.sessions_for(wt.path, function(sessions)
        items[index] = {
          idx = index,
          text = (wt.branch or wt.path) .. " " .. wt.path,
          file = wt.path,
          dir = true,
          worktree = wt,
          sessions = sessions,
        }
        pending = pending - 1
        if pending == 0 then
          cb(items)
        end
      end)
    end
  end)
end

--- Open the worktree picker for the repository containing the current directory.
---@param opts table?
function M.worktrees(opts)
  opts = opts or {}
  local cwd = opts.cwd or vim.fn.getcwd()

  if not git.root(cwd) then
    vim.notify("switchyard: not inside a git repository", vim.log.levels.WARN)
    return
  end

  collect(cwd, function(items)
    if #items == 0 then
      vim.notify("switchyard: no worktrees found", vim.log.levels.WARN)
      return
    end

    -- Computed once here, not re-derived inside `format` -- snacks calls
    -- `format` per item on every redraw, and cwd/worktree membership does not
    -- change while the picker is open.
    local worktrees = {}
    for i, item in ipairs(items) do
      worktrees[i] = item.worktree
    end
    local current = M.current_worktree(worktrees, vim.fn.getcwd())

    Snacks.picker({
      title = "Worktrees",
      items = items,
      format = function(item)
        local wt = item.worktree
        local ret = {}
        ret[#ret + 1] = { wt == current and "● " or "  ", "SnacksPickerIdx" }
        ret[#ret + 1] = { wt.branch or "(detached)", "SnacksPickerGitBranch" }
        ret[#ret + 1] = { " " }
        ret[#ret + 1] =
          { ("%d session%s"):format(#item.sessions, #item.sessions == 1 and "" or "s"), "SnacksPickerComment" }
        ret[#ret + 1] = { " · " }
        ret[#ret + 1] = { M.status_text(wt), "SnacksPickerLabel" }
        return ret
      end,
      preview = function(ctx)
        -- Sessions arrive unhydrated, because reading them all up front costs
        -- hundreds of milliseconds on a project with real history. Read only
        -- the handful this preview is about to show, and only for the worktree
        -- the cursor is actually on. Repeat visits hit the provider's cache.
        local shown = {}
        for i = 1, math.min(PREVIEW_SESSIONS, #ctx.item.sessions) do
          shown[i] = providers.hydrate(ctx.item.sessions[i])
        end

        local lines = recap.worktree_lines(ctx.item.worktree, shown, os.time())
        if #ctx.item.sessions > #shown then
          lines[#lines + 1] = ("… and %d older session(s)"):format(#ctx.item.sessions - #shown)
        end

        ctx.preview:reset()
        ctx.preview:set_title(ctx.item.worktree.branch or ctx.item.worktree.path)
        ctx.preview:set_lines(lines)
        ctx.preview:highlight({ ft = "markdown" })
      end,
      confirm = function(picker, item)
        picker:close()
        if item then
          switch.to(item.worktree.path)
        end
      end,
      actions = {
        switchyard_sessions = function(picker, item)
          if item then
            picker:close()
            M.sessions(item.worktree, item.sessions)
          end
        end,
        switchyard_create = function(picker)
          picker:close()
          -- TODO(task-13): drop this pcall guard once actions.lua exists.
          local ok, actions = pcall(require, "switchyard.actions")
          if ok then
            actions.create(cwd)
          else
            vim.notify("switchyard: create action not implemented yet", vim.log.levels.WARN)
          end
        end,
        switchyard_delete = function(picker, item)
          if item then
            picker:close()
            -- TODO(task-14): drop this pcall guard once actions.lua exists.
            local ok, actions = pcall(require, "switchyard.actions")
            if ok then
              actions.delete(item.worktree)
            else
              vim.notify("switchyard: delete action not implemented yet", vim.log.levels.WARN)
            end
          end
        end,
        switchyard_yank = function(_, item)
          if item then
            vim.fn.setreg("+", item.worktree.path)
            vim.notify("switchyard: copied " .. item.worktree.path)
          end
        end,
      },
      win = {
        input = {
          keys = {
            ["<c-s>"] = { "switchyard_sessions", mode = { "n", "i" } },
            ["<c-n>"] = { "switchyard_create", mode = { "n", "i" } },
            ["<c-d>"] = { "switchyard_delete", mode = { "n", "i" } },
            ["<c-y>"] = { "switchyard_yank", mode = { "n", "i" } },
          },
        },
      },
    })
  end)
end

--- Open a terminal running `cmd` in `cwd`.
---@param cmd string[]
---@param cwd string
local function open_terminal(cmd, cwd)
  if Snacks and Snacks.terminal then
    Snacks.terminal(cmd, { cwd = cwd, win = { position = "float" } })
  else
    vim.cmd.tabnew()
    vim.fn.termopen(cmd, { cwd = cwd })
  end
end

--- How many of `count` sessions to hydrate given `cap`. Pulled out of
--- `M.sessions` so the cap arithmetic -- the only part of that function with
--- no Snacks/UI dependency -- can be unit tested directly.
---@param count integer
---@param cap integer
---@return integer
function M.hydrate_count(count, cap)
  return math.min(count, cap)
end

--- List the sessions of one worktree and resume the selected one.
---@param worktree SwitchyardWorktree
---@param sessions SwitchyardSession[]
function M.sessions(worktree, sessions)
  if #sessions == 0 then
    vim.notify("switchyard: no sessions for " .. (worktree.branch or worktree.path), vim.log.levels.WARN)
    return
  end

  -- Sessions arrive newest-first (see providers.sessions_for), so hydrating
  -- a prefix means hydrating the most recent ones and leaving only the
  -- oldest tail as stubs when the cap bites.
  local hydrate_count = M.hydrate_count(#sessions, SESSION_HYDRATE_CAP)
  for i = 1, hydrate_count do
    sessions[i] = providers.hydrate(sessions[i])
  end
  if hydrate_count < #sessions then
    vim.notify(
      ("switchyard: %d older session(s) listed but not searchable by content (hydrate cap reached)"):format(
        #sessions - hydrate_count
      ),
      vim.log.levels.INFO
    )
  end

  local items = {}
  for index, session in ipairs(sessions) do
    items[index] = {
      idx = index,
      text = table.concat({
        session.title or "",
        session.first_prompt or "",
        session.last_prompt or "",
        session.id,
      }, " "),
      file = session.path,
      session = session,
    }
  end

  local now = os.time()

  Snacks.picker({
    title = "Sessions · " .. (worktree.branch or vim.fn.fnamemodify(worktree.path, ":t")),
    items = items,
    format = function(item)
      local session = item.session
      return {
        { recap.relative_time(session.mtime or now, now), "SnacksPickerComment" },
        { "  " },
        { session.title or session.first_prompt or session.id:sub(1, 8), "SnacksPickerLabel" },
      }
    end,
    preview = function(ctx)
      ctx.preview:reset()
      ctx.preview:set_title(ctx.item.session.id:sub(1, 8))
      local lines = { "# Session", "" }
      vim.list_extend(lines, recap.session_lines(providers.hydrate(ctx.item.session), now))
      vim.list_extend(lines, { "", "id:   " .. ctx.item.session.id, "file: " .. ctx.item.session.path })
      ctx.preview:set_lines(lines)
      ctx.preview:highlight({ ft = "markdown" })
    end,
    confirm = function(picker, item)
      picker:close()
      if not item then
        return
      end
      if not switch.to(worktree.path) then
        return
      end
      local provider = providers.find(item.session.provider)
      if not provider then
        vim.notify("switchyard: no provider named " .. item.session.provider, vim.log.levels.ERROR)
        return
      end
      open_terminal(provider.resume_cmd(item.session), worktree.path)
    end,
    actions = {
      switchyard_back = function(picker)
        picker:close()
        M.worktrees()
      end,
    },
    win = {
      input = {
        keys = {
          ["<c-o>"] = { "switchyard_back", mode = { "n", "i" } },
        },
      },
    },
  })
end

return M
