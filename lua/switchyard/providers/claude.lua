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

return M
