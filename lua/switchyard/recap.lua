local M = {}

local MAX_FILES = 3
local MAX_PROMPT = 70

-- The "status" branch (git status unavailable) and the "upstream"/"changes"
-- branch (git status read fine) are mutually exclusive, but a user moving
-- the cursor between a readable and an unreadable worktree should not see
-- the block visibly jump. Aligning every label -- across both branches -- to
-- the width of the longest one keeps them consistent with each other, and
-- keeps working if a label is later renamed or another one added.
local WORKTREE_LABELS = { "path", "branch", "upstream", "changes", "status" }
local WORKTREE_LABEL_WIDTH = 0
for _, name in ipairs(WORKTREE_LABELS) do
  WORKTREE_LABEL_WIDTH = math.max(WORKTREE_LABEL_WIDTH, #name)
end

--- Render a "label: value" line, padding the label so its value lands in the
--- same column as every other label in WORKTREE_LABELS.
---@param name string
---@param value string
---@return string
local function labeled(name, value)
  return name .. ":" .. string.rep(" ", WORKTREE_LABEL_WIDTH - #name + 1) .. value
end

--- Squash a multi-line prompt into a single trimmed line and cap its length.
---@param text string?
---@param limit integer?
---@return string?
local function one_line(text, limit)
  if not text then
    return nil
  end
  local flat = vim.trim(text:gsub("%s+", " "))
  limit = limit or MAX_PROMPT
  if vim.fn.strchars(flat) > limit then
    flat = vim.fn.strcharpart(flat, 0, limit - 1) .. "…"
  end
  return flat
end

--- Render the gap between two unix timestamps as a short human string.
---@param then_ts integer
---@param now integer
---@return string
function M.relative_time(then_ts, now)
  local delta = math.max(0, now - then_ts)
  if delta < 60 then
    return "just now"
  elseif delta < 3600 then
    return math.floor(delta / 60) .. "m ago"
  elseif delta < 86400 then
    return math.floor(delta / 3600) .. "h ago"
  end
  return math.floor(delta / 86400) .. "d ago"
end

--- Render a span of seconds compactly. Sessions get paused and resumed days
--- later, so a span can legitimately be enormous -- render those as days
--- rather than as a three-digit hour count.
---@param seconds integer?
---@return string
function M.duration(seconds)
  if not seconds then
    return "-"
  end
  if seconds >= 86400 then
    local days = math.floor(seconds / 86400)
    local hours = math.floor((seconds % 86400) / 3600)
    return ("%dd %dh"):format(days, hours)
  end
  local hours = math.floor(seconds / 3600)
  local minutes = math.floor((seconds % 3600) / 60)
  if hours > 0 then
    return ("%dh %dm"):format(hours, minutes)
  end
  return ("%dm"):format(minutes)
end

--- Build the preview block for one session.
---@param session SwitchyardSession
---@param now integer unix seconds, injected so the output is testable
---@return string[]
function M.session_lines(session, now)
  local headline = one_line(session.title)
    or one_line(session.first_prompt)
    or session.id:sub(1, 8)

  -- A session that has not been hydrated yet carries only id/path/mtime, so
  -- every descriptive field has to tolerate nil.
  local meta = {}
  meta[#meta + 1] = session.version and (session.provider .. " " .. session.version) or session.provider
  if session.message_count then
    meta[#meta + 1] = session.message_count .. " msg"
  end
  if session.duration_sec then
    meta[#meta + 1] = M.duration(session.duration_sec)
  end
  meta[#meta + 1] = M.relative_time(session.mtime or now, now)

  local lines = {
    "▸ " .. headline,
    "  " .. table.concat(meta, " · "),
  }

  local stopped = one_line(session.last_prompt)
  if stopped then
    lines[#lines + 1] = "  stopped at: " .. stopped
  end

  local files = session.files or {}
  if #files > 0 then
    local names = {}
    for i = 1, math.min(MAX_FILES, #files) do
      names[#names + 1] = vim.fn.fnamemodify(files[i], ":t")
    end
    local suffix = #files > MAX_FILES and (" +" .. (#files - MAX_FILES)) or ""
    lines[#lines + 1] = "  files: " .. table.concat(names, " ") .. suffix
  end

  return lines
end

--- Build the whole preview for a worktree: header, git state, then sessions.
---@param worktree SwitchyardWorktree
---@param sessions SwitchyardSession[]
---@param now integer
---@return string[]
function M.worktree_lines(worktree, sessions, now)
  local lines = { "# " .. vim.fn.fnamemodify(worktree.path, ":t"), "" }

  lines[#lines + 1] = labeled("path", worktree.path)
  lines[#lines + 1] = labeled("branch", worktree.branch or (worktree.detached and "(detached)") or "-")

  -- A nil dirty count means `git status` could not be run for this worktree,
  -- so upstream/ahead/behind are unknown too. Say so rather than implying the
  -- tree is clean and in sync.
  if worktree.dirty == nil then
    lines[#lines + 1] = labeled("status", "unavailable (git status failed)")
  else
    if worktree.upstream then
      lines[#lines + 1] = labeled(
        "upstream",
        ("%s (ahead %d, behind %d)"):format(worktree.upstream, worktree.ahead or 0, worktree.behind or 0)
      )
    else
      lines[#lines + 1] = labeled("upstream", "none")
    end

    lines[#lines + 1] =
      labeled("changes", worktree.dirty == 0 and "clean" or (worktree.dirty .. " file(s) modified"))
  end
  lines[#lines + 1] = ""

  if #sessions == 0 then
    lines[#lines + 1] = "No sessions recorded for this worktree."
    return lines
  end

  lines[#lines + 1] = ("## Sessions (%d)"):format(#sessions)
  lines[#lines + 1] = ""
  for _, session in ipairs(sessions) do
    vim.list_extend(lines, M.session_lines(session, now))
    lines[#lines + 1] = ""
  end

  return lines
end

return M
