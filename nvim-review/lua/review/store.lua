-- Review comments and progress. Plain data in, plain data out: no I/O here.
local M = {}

-- Neovim 0.10 writes "/" as "\/" in JSON; 0.11 and later do not. Agents read
-- this output, so make it the same on both: no escaped slashes.
local ESCAPES_SLASH = vim.json.encode('/') ~= '"/"'

-- Walks the escape pairs left to right, so a real backslash before a slash
-- (written "\\" then "\/") stays intact.
function M.unescape_slashes(text)
  return (text:gsub('\\(.)', function(c)
    return c == '/' and '/' or '\\' .. c
  end))
end

function M.json(value)
  local text = vim.json.encode(value)
  return ESCAPES_SLASH and M.unescape_slashes(text) or text
end

local EXPORT_KEYS = { 'id', 'file', 'side', 'start_line', 'end_line', 'code', 'comment', 'author' }

function M.new(base)
  return { base = base, next_id = 1, comments = {}, reviewed = {} }
end

-- c: { file, side = 'old'|'new', start_line, end_line, code, body, author? }
function M.add(s, c)
  local id = s.next_id
  s.next_id = id + 1
  table.insert(s.comments, {
    id = id,
    file = c.file,
    side = c.side,
    start_line = c.start_line,
    end_line = c.end_line,
    code = c.code,
    body = c.body,
    author = c.author,
  })
  return id
end

function M.find(s, id)
  for _, c in ipairs(s.comments) do
    if c.id == id then
      return c
    end
  end
end

function M.edit(s, id, body)
  for _, c in ipairs(s.comments) do
    if c.id == id then
      c.body = body
      return true
    end
  end
  return false
end

function M.remove(s, id)
  for i, c in ipairs(s.comments) do
    if c.id == id then
      table.remove(s.comments, i)
      return true
    end
  end
  return false
end

function M.at(s, file, side, line)
  for _, c in ipairs(s.comments) do
    if c.file == file and c.side == side and line >= c.start_line and line <= c.end_line then
      return c
    end
  end
end

function M.in_file(s, file)
  local out = {}
  for _, c in ipairs(s.comments) do
    if c.file == file then
      table.insert(out, c)
    end
  end
  return out
end

function M.toggle_reviewed(s, file)
  s.reviewed[file] = (not s.reviewed[file]) or nil
  return s.reviewed[file] or false
end

function M.reviewed_count(s, files)
  local n = 0
  for _, f in ipairs(files) do
    if s.reviewed[f.path] then
      n = n + 1
    end
  end
  return n
end

-- Copies with ids, in the order they are exported and listed.
function M.sorted(s)
  local list = vim.deepcopy(s.comments)
  table.sort(list, function(a, b)
    if a.file ~= b.file then
      return a.file < b.file
    end
    if a.side ~= b.side then
      return a.side > b.side -- 'old' before 'new'
    end
    return a.start_line < b.start_line
  end)
  return list
end

-- The shape handed to agents. Line numbers are file lines on the given side.
function M.export(s)
  local comments = {}
  for _, c in ipairs(M.sorted(s)) do
    table.insert(comments, {
      id = c.id,
      file = c.file,
      side = c.side,
      start_line = c.start_line,
      end_line = c.end_line,
      code = c.code,
      comment = c.body,
      author = c.author,
    })
  end
  return { base = s.base, comments = comments }
end

-- Pretty JSON with a fixed key order, so output is stable and easy to read.
function M.encode(s)
  local ex = M.export(s)
  local items = {}
  for _, c in ipairs(ex.comments) do
    local fields = {}
    for _, k in ipairs(EXPORT_KEYS) do
      if c[k] ~= nil then
        table.insert(fields, '      ' .. M.json(k) .. ': ' .. M.json(c[k]))
      end
    end
    table.insert(items, '    {\n' .. table.concat(fields, ',\n') .. '\n    }')
  end
  local body = #items > 0 and ('\n' .. table.concat(items, ',\n') .. '\n  ') or ''
  return '{\n  "base": ' .. M.json(ex.base) .. ',\n  "comments": [' .. body .. ']\n}'
end

function M.dump(s)
  return vim.json.encode(s)
end

function M.load(text)
  local ok, s = pcall(vim.json.decode, text)
  if not ok or type(s) ~= 'table' or type(s.comments) ~= 'table' then
    return nil
  end
  s.reviewed = s.reviewed or {}
  s.next_id = s.next_id or (#s.comments + 1)
  return s
end

return M
