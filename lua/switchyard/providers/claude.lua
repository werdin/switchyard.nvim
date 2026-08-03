local M = {}

M.name = "claude"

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

return M
