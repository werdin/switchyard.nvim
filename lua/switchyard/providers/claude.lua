local M = {}

M.name = "claude"

---@class SwitchyardClaudeConfig
---@field cmd string[]         base command used to launch the agent
---@field projects_dir string? override for the session storage root, for tests

---@type SwitchyardClaudeConfig
local defaults = { cmd = { "claude" } }

---@type SwitchyardClaudeConfig
local config = vim.deepcopy(defaults)

--- Apply configuration to this provider. Every call starts from the defaults,
--- so a field left out of `opts` is reset rather than carried over -- that is
--- what lets a test drop its temporary projects_dir again.
---@param opts SwitchyardClaudeConfig?
function M.setup(opts)
  config = vim.tbl_deep_extend("force", vim.deepcopy(defaults), opts or {})
end

--- Root of Claude Code's per-project session storage.
---@return string
function M.projects_dir()
  return config.projects_dir or vim.fn.expand("~/.claude/projects")
end

--- Build the shell command that resumes a session.
---@param session SwitchyardSession
---@return string[]
function M.resume_cmd(session)
  local cmd = vim.deepcopy(config.cmd)
  cmd[#cmd + 1] = "--resume"
  cmd[#cmd + 1] = session.id
  return cmd
end

--- Convert an absolute working directory into Claude's project folder name.
--- Both "/" and "." become "-", which is why a path containing ".claude"
--- produces a double dash. A rule that only replaces "/" is wrong.
---@param cwd string
---@return string
function M.slug(cwd)
  local path = cwd:gsub("/+$", "")
  return (path:gsub("[/.]", "-"))
end

--- Number of days since the Unix epoch (1970-01-01) for a civil calendar
--- date, via Howard Hinnant's days_from_civil algorithm. Pure integer
--- arithmetic -- no timezone, DST, or C library calendar function involved.
---@param y integer
---@param m integer
---@param d integer
---@return integer
local function days_from_civil(y, m, d)
  y = (m <= 2) and (y - 1) or y
  local era = math.floor((y >= 0 and y or (y - 399)) / 400)
  local yoe = y - era * 400 -- [0, 399]
  local mp = (m + 9) % 12 -- Mar = 0 .. Feb = 11
  local doy = math.floor((153 * mp + 2) / 5) + d - 1 -- [0, 365]
  local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy -- [0, 146096]
  return era * 146097 + doe - 719468
end

--- Convert an ISO-8601 UTC timestamp into a true Unix epoch value.
--- Claude writes UTC timestamps such as "2026-07-27T17:02:02.945Z". The
--- epoch is computed arithmetically from the date/time components instead
--- of routing them through os.time (which interprets the fields as *local*
--- time): that would make the result wrong by the local UTC offset whenever
--- two such timestamps straddle a DST transition on the machine running
--- Neovim. This function never touches the machine's timezone or DST rules.
---@param iso string
---@return integer?
function M.iso_to_epoch(iso)
  local y, mo, d, h, mi, s = iso:match("^(%d+)-(%d+)-(%d+)T(%d+):(%d+):(%d+)")
  if not y then
    return nil
  end
  local days = days_from_civil(tonumber(y), tonumber(mo), tonumber(d))
  return days * 86400 + tonumber(h) * 3600 + tonumber(mi) * 60 + tonumber(s)
end

--- Extract plain text from a message content field, which is either a string
--- or an array of content blocks.
---@param content any
---@return string?
local function content_text(content)
  if type(content) == "string" then
    return content
  end
  if type(content) ~= "table" then
    return nil
  end
  for _, block in ipairs(content) do
    if type(block) == "table" and block.type == "text" and type(block.text) == "string" then
      return block.text
    end
  end
  return nil
end

--- Meta prompts are slash-command wrappers and tool plumbing, not something
--- the user typed as a question.
---@param text string
---@return boolean
local function is_meta_prompt(text)
  return text:match("^<command%-message>") ~= nil
    or text:match("^<command%-name>") ~= nil
    or text:match("^<local%-command") ~= nil
end

local EDIT_TOOLS = { Edit = true, Write = true, MultiEdit = true }

--- Read one session file and extract the fields the picker needs.
--- Lines are pre-filtered with string.find before being decoded, because
--- session files reach a megabyte and most lines are irrelevant.
---@param path string
---@return SwitchyardSession?
function M.parse_session(path)
  local fd = io.open(path, "r")
  if not fd then
    return nil
  end

  local stat = vim.uv.fs_stat(path)

  local session = {
    id = vim.fn.fnamemodify(path, ":t:r"),
    provider = M.name,
    path = path,
    mtime = stat and stat.mtime.sec or 0,
    message_count = 0,
    files = {},
  }

  local seen_file = {}
  local first_ts, last_ts

  for line in fd:lines() do
    -- Cheap type dispatch before paying for JSON decoding.
    if line:find('"ai-title"', 1, true) then
      local ok, obj = pcall(vim.json.decode, line)
      if ok and obj.type == "ai-title" and obj.aiTitle then
        session.title = obj.aiTitle -- later records overwrite earlier ones
      end
    elseif line:find('"last-prompt"', 1, true) then
      local ok, obj = pcall(vim.json.decode, line)
      if ok and obj.type == "last-prompt" and obj.lastPrompt then
        session.last_prompt = obj.lastPrompt -- later records overwrite earlier ones
      end
    elseif line:find('"type":"system"', 1, true) then
      local ok, obj = pcall(vim.json.decode, line)
      if ok and obj.type == "system" then
        session.version = obj.version or session.version
        local ts = obj.timestamp and M.iso_to_epoch(obj.timestamp)
        if ts then
          first_ts = first_ts or ts
          last_ts = ts
        end
      end
    elseif line:find('"type":"user"', 1, true) then
      if not session.first_prompt then
        local ok, obj = pcall(vim.json.decode, line)
        if ok and obj.type == "user" and obj.message then
          local text = content_text(obj.message.content)
          if text and text ~= "" and not is_meta_prompt(text) then
            session.first_prompt = text
          end
        end
      end
    elseif line:find('"type":"assistant"', 1, true) then
      local ok, obj = pcall(vim.json.decode, line)
      if ok and obj.type == "assistant" and obj.message then
        session.message_count = session.message_count + 1
        local content = obj.message.content
        if type(content) == "table" then
          for _, block in ipairs(content) do
            if type(block) == "table" and block.type == "tool_use" and EDIT_TOOLS[block.name] then
              local file = block.input and block.input.file_path
              if file and not seen_file[file] then
                seen_file[file] = true
                session.files[#session.files + 1] = file
              end
            end
          end
        end
      end
    end
  end

  fd:close()

  if first_ts and last_ts then
    session.duration_sec = last_ts - first_ts
  end

  return session
end

-- Hydrated sessions keyed by file path, remembering the mtime and size they
-- were parsed at so a file that has grown is re-read and one that has not is
-- served from memory.
local cache = {}

--- List the sessions recorded for `cwd`, newest first, **without reading any
--- of them**. Only the directory listing and each file's stat are touched, so
--- this stays fast no matter how much history a project has accumulated.
---
--- The returned records carry only `id`, `provider`, `path` and `mtime`; every
--- descriptive field is nil until `M.hydrate` fills it in. That split exists
--- because session files are large -- a single real project folder here holds
--- 125 files totalling 72 MB, which takes about 180 ms to parse. Doing that for
--- every worktree before the picker opens froze the UI for a third of a second.
---
--- The folder name is the source of truth; the cwd recorded inside a session
--- file can be stale when the session moved into a worktree mid-conversation.
---@param cwd string
---@param cb fun(sessions: SwitchyardSession[])
function M.sessions_for(cwd, cb)
  local dir = M.projects_dir() .. "/" .. M.slug(cwd)

  local handle = vim.uv.fs_scandir(dir)
  if not handle then
    cb({})
    return
  end

  local sessions = {}
  while true do
    local name, kind = vim.uv.fs_scandir_next(handle)
    if not name then
      break
    end
    if kind ~= "directory" and name:sub(-6) == ".jsonl" then
      local path = dir .. "/" .. name
      local stat = vim.uv.fs_stat(path)
      if stat then
        sessions[#sessions + 1] = {
          id = name:sub(1, -7),
          provider = M.name,
          path = path,
          mtime = stat.mtime.sec,
        }
      end
    end
  end

  table.sort(sessions, function(a, b)
    if a.mtime ~= b.mtime then
      return a.mtime > b.mtime
    end
    return a.id < b.id
  end)

  cb(sessions)
end

--- Fill in a session's descriptive fields by reading its file, and return it.
--- Cheap to call repeatedly: results are cached per path until the file's
--- mtime or size changes. Callers hydrate only what they are about to show.
---@param session SwitchyardSession
---@return SwitchyardSession
function M.hydrate(session)
  local stat = vim.uv.fs_stat(session.path)
  if not stat then
    return session
  end

  local cached = cache[session.path]
  if not (cached and cached.mtime == stat.mtime.sec and cached.size == stat.size) then
    local parsed = M.parse_session(session.path)
    if not parsed then
      return session
    end
    cached = { mtime = stat.mtime.sec, size = stat.size, session = parsed }
    cache[session.path] = cached
  end

  -- Copy onto the caller's record so identity is preserved for anything
  -- already holding a reference to the stub. `mtime` is deliberately
  -- excluded: it means "the value observed when the folder was listed" and
  -- is what sessions_for's sort order was built from. parse_session's own
  -- mtime comes from an independent, later fs_stat call, so copying it here
  -- would let a partially hydrated list carry two different provenances
  -- under one field name with nothing marking which is which.
  for key, value in pairs(cached.session) do
    if key ~= "mtime" then
      session[key] = value
    end
  end
  return session
end

return M
