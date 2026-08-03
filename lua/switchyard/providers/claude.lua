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

--- Convert an ISO-8601 timestamp into a comparable epoch value.
--- Claude writes UTC timestamps such as "2026-07-27T17:02:02.945Z".
--- os.time reads the table as local time, so the result is offset from true
--- UTC -- harmless here because the value is only ever used as the difference
--- between two timestamps parsed the same way, where the offset cancels.
---@param iso string
---@return integer?
local function iso_to_epoch(iso)
  local y, mo, d, h, mi, s = iso:match("^(%d+)-(%d+)-(%d+)T(%d+):(%d+):(%d+)")
  if not y then
    return nil
  end
  return os.time({
    year = tonumber(y),
    month = tonumber(mo),
    day = tonumber(d),
    hour = tonumber(h),
    min = tonumber(mi),
    sec = tonumber(s),
  })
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
        local ts = obj.timestamp and iso_to_epoch(obj.timestamp)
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
