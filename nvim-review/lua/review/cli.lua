-- Command line for agents: add, list, edit and delete review comments.
-- It edits the same session file the Neovim plugin uses, so a comment added
-- here appears in an open review right away.
local store = require('review.store')
local git = require('review.git')
local persist = require('review.persist')

local M = {}

M.HELP = [[
review-nvim: add and read review comments from the command line

Run inside the git repo. Comments are shared with the review.nvim plugin:
a comment added here shows up in an open Neovim review at once, and the
human can edit or delete it there.

Commands
  add     --file PATH --line N[-M] --body TEXT   add one comment
          [--side new|old] [--author NAME] [--base REF]
          --body is read from stdin when left out
  add     --json                                  add many; stdin is JSON:
          [{"file":"a.lua","line":"3-5","body":"...","side":"new","author":"x"}]
          (or one object). All are added, or none if any is invalid.
  list    [--json] [--base REF]                   show comments (--json: ids too)
  edit    ID --body TEXT [--base REF]             change a comment's text
  delete  ID [--base REF]                         remove a comment
  export  [--base REF]                            all comments as JSON (same as
                                                  the plugin's copy key)
  sessions                                        saved reviews and their sizes
  path    [--base REF]                            where the session file is

Notes
  --base is the ref the review compares against (the :ReviewStart argument).
  Left out, it is the only saved session, or HEAD when there is none.
  --file is a changed file, relative to the repo root. Lines are file lines on
  that side: --side new is the working tree file, --side old is the base.
  --author defaults to "agent".
  Exit codes: 0 ok, 1 failed (message on stderr), 2 bad usage.
]]

local BOOLEAN = { json = true, help = true }

-- argv → { positional = {...}, flags = {name = value|true} }, or nil + message.
function M.parse(argv)
  local out = { positional = {}, flags = {} }
  local i = 1
  while i <= #argv do
    local a = argv[i]
    local key, val = a:match('^%-%-([%w%-]+)=(.*)$')
    if key then
      out.flags[key] = val
    else
      key = a:match('^%-%-([%w%-]+)$')
      if not key then
        table.insert(out.positional, a)
      elseif BOOLEAN[key] then
        out.flags[key] = true
      else
        i = i + 1
        if argv[i] == nil then
          return nil, '--' .. key .. ' needs a value'
        end
        out.flags[key] = argv[i]
      end
    end
    i = i + 1
  end
  return out
end

-- '3' or '3-5' → 3, 3 or 3, 5. nil when it is neither.
function M.parse_range(text)
  text = tostring(text)
  local a, b = text:match('^(%d+)%-(%d+)$')
  if not a then
    a = text:match('^(%d+)$')
    b = a
  end
  if a then
    return tonumber(a), tonumber(b)
  end
end

-- One comment request, from flags or from a JSON item. Returns spec or nil + message.
function M.to_spec(item, default_author)
  local l1, l2
  if item.start_line then
    l1, l2 = item.start_line, item.end_line or item.start_line
  elseif type(item.line) == 'number' then
    l1, l2 = item.line, item.end_line or item.line
  elseif type(item.line) == 'string' then
    l1, l2 = M.parse_range(item.line)
  end
  local function whole(n)
    return type(n) == 'number' and n == math.floor(n)
  end
  if not (whole(l1) and whole(l2)) then
    return nil, 'each comment needs a line, like --line 12 or --line 12-15'
  end
  if type(item.file) ~= 'string' or item.file == '' then
    return nil, 'each comment needs a file'
  end
  local side = item.side or 'new'
  if side ~= 'new' and side ~= 'old' then
    return nil, "side must be 'new' or 'old'"
  end
  local text = item.body or item.comment or ''
  if type(text) ~= 'string' then
    return nil, 'comment text must be a string'
  end
  if item.author ~= nil and type(item.author) ~= 'string' then
    return nil, 'author must be a string'
  end
  local body = vim.trim(text)
  if body == '' then
    return nil, 'comment text is empty'
  end
  return {
    file = item.file,
    side = side,
    start_line = l1,
    end_line = l2,
    body = body,
    author = item.author or default_author,
  }
end

-- spec + the file's lines on that side → a comment ready for store.add.
function M.build_comment(spec, lines)
  if spec.start_line < 1 or spec.end_line < spec.start_line then
    return nil, string.format('bad line range %d-%d', spec.start_line, spec.end_line)
  end
  if spec.end_line > #lines then
    return nil, string.format('%s has %d lines on the %s side, not %d', spec.file, #lines, spec.side, spec.end_line)
  end
  return {
    file = spec.file,
    side = spec.side,
    start_line = spec.start_line,
    end_line = spec.end_line,
    code = table.concat(lines, '\n', spec.start_line, spec.end_line),
    body = spec.body,
    author = spec.author,
  }
end

-- Which review to use when --base is not given.
function M.pick_base(flag, sessions)
  if flag then
    return flag
  end
  if #sessions == 0 then
    return 'HEAD'
  end
  if #sessions == 1 then
    return sessions[1].base
  end
  local names = {}
  for _, s in ipairs(sessions) do
    table.insert(names, s.base)
  end
  return nil, 'several saved reviews (' .. table.concat(names, ', ') .. '); pass --base'
end

-- A plain whole number only: tonumber would also accept 0x1, 1e0 and 1.0.
local function parse_id(text)
  if type(text) == 'string' and text:match('^%d+$') then
    return tonumber(text)
  end
end

local function first_line(body)
  local first, more = body:match('^([^\n]*)(.*)$')
  return first .. (more ~= '' and ' …' or '')
end

local function describe(c)
  local range = c.start_line == c.end_line and tostring(c.start_line) or (c.start_line .. '-' .. c.end_line)
  return string.format('#%d %s:%s (%s)', c.id, c.file, range, c.side)
end

local function ok(out)
  return 0, out, ''
end

local function fail(msg, code)
  return code or 1, '', 'review-nvim: ' .. msg .. '\n'
end

-- Lines of a changed file on one side, or nil + message.
local function side_lines(ctx, file, side)
  local entry
  for _, f in ipairs(ctx.files) do
    if f.path == file then
      entry = f
    end
  end
  if not entry then
    return nil, string.format('%s is not changed against %s (changed: %d files)', file, ctx.base, #ctx.files)
  end
  if side == 'old' then
    local lines = entry.old_path and git.show(ctx.root, ctx.base, entry.old_path)
    return lines, not lines and (file .. ' has no old side (it is a new file)') or nil
  end
  if entry.status == 'D' then
    return nil, file .. ' is deleted, so it has no new side'
  end
  local path = ctx.root .. '/' .. file
  if vim.fn.filereadable(path) == 0 then
    return nil, 'cannot read ' .. file
  end
  -- Neovim shows a CRLF file without the \r; quote it the same way.
  return vim.tbl_map(function(line)
    return (line:gsub('\r$', ''))
  end, vim.fn.readfile(path))
end

local function body_from(parsed, io)
  local body = parsed.flags.body
  if body == nil then
    body = io.stdin()
  end
  return body and vim.trim(body) or ''
end

local MUTATING = { add = true, edit = true, delete = true }

-- Allowed options and how many arguments follow the command. A mistyped
-- option must be an error: --bse would otherwise write to the wrong review.
local COMMANDS = {
  add = { flags = { 'file', 'line', 'side', 'body', 'author', 'base', 'json' }, args = 0 },
  list = { flags = { 'json', 'base' }, args = 0 },
  export = { flags = { 'base' }, args = 0 },
  edit = { flags = { 'body', 'base' }, args = 1 },
  delete = { flags = { 'base' }, args = 1 },
  sessions = { flags = {}, args = 0 },
  path = { flags = { 'base' }, args = 0 },
}

-- Returns an error message, or nil when the command line is fine.
function M.check_usage(cmd, parsed)
  local spec = COMMANDS[cmd]
  local allowed = {}
  for _, f in ipairs(spec.flags) do
    allowed[f] = true
  end
  for flag in pairs(parsed.flags) do
    if not allowed[flag] and flag ~= 'help' then
      return string.format("unknown option --%s for '%s' (allowed: %s)", flag, cmd, #spec.flags > 0 and ('--' .. table.concat(spec.flags, ', --')) or 'none')
    end
  end
  if #parsed.positional - 1 > spec.args then
    return string.format("unexpected argument '%s' for '%s'", parsed.positional[spec.args + 2], cmd)
  end
end

local handlers = {}

function handlers.add(parsed, ctx, io)
  local author = parsed.flags.author or 'agent'
  local specs = {}
  if parsed.flags.json then
    local text = io.stdin()
    local okj, data = pcall(vim.json.decode, text or '')
    if not okj or type(data) ~= 'table' then
      return fail('--json needs a JSON object or array on stdin', 2)
    end
    local items = data[1] ~= nil and data or { data }
    for _, item in ipairs(items) do
      local spec, err = M.to_spec(item, author)
      if not spec then
        return fail(err)
      end
      table.insert(specs, spec)
    end
  else
    local body = body_from(parsed, io)
    local spec, err = M.to_spec({
      file = parsed.flags.file,
      line = parsed.flags.line,
      side = parsed.flags.side,
      body = body,
    }, author)
    if not spec then
      return fail(err, 2)
    end
    specs = { spec }
  end

  local built = {}
  for _, spec in ipairs(specs) do
    local lines, lerr = side_lines(ctx, spec.file, spec.side)
    if not lines then
      return fail(lerr)
    end
    local c, err = M.build_comment(spec, lines)
    if not c then
      return fail(err)
    end
    table.insert(built, c)
  end

  local added = {}
  for _, c in ipairs(built) do
    c.id = store.add(ctx.st, c)
    table.insert(added, c)
  end
  persist.save(ctx.path, ctx.st)

  if parsed.flags.json then
    return ok(store.json({ added = vim.tbl_map(function(c)
      return { id = c.id, file = c.file, side = c.side, start_line = c.start_line, end_line = c.end_line }
    end, added) }) .. '\n')
  end
  local out = {}
  for _, c in ipairs(added) do
    table.insert(out, 'added ' .. describe(c))
  end
  return ok(table.concat(out, '\n') .. '\n')
end

function handlers.list(parsed, ctx)
  if parsed.flags.json then
    return ok(store.encode(ctx.st) .. '\n')
  end
  local out = {}
  for _, c in ipairs(store.sorted(ctx.st)) do
    table.insert(out, string.format('%s [%s]  %s', describe(c), c.author or 'human', first_line(c.body)))
  end
  if #out == 0 then
    return ok('no comments for ' .. ctx.base .. '\n')
  end
  return ok(table.concat(out, '\n') .. '\n')
end

function handlers.export(_, ctx)
  return ok(store.encode(ctx.st) .. '\n')
end

function handlers.edit(parsed, ctx, io)
  local id = parse_id(parsed.positional[2])
  if not id then
    return fail('edit needs a comment id: review-nvim edit ID --body TEXT', 2)
  end
  local body = body_from(parsed, io)
  if body == '' then
    return fail('comment text is empty', 2)
  end
  if not store.edit(ctx.st, id, body) then
    return fail('no comment #' .. id .. ' in the ' .. ctx.base .. ' review')
  end
  persist.save(ctx.path, ctx.st)
  return ok(string.format('edited #%d\n', id))
end

function handlers.delete(parsed, ctx)
  local id = parse_id(parsed.positional[2])
  if not id then
    return fail('delete needs a comment id: review-nvim delete ID', 2)
  end
  if not store.remove(ctx.st, id) then
    return fail('no comment #' .. id .. ' in the ' .. ctx.base .. ' review')
  end
  persist.save(ctx.path, ctx.st)
  return ok(string.format('deleted #%d\n', id))
end

function handlers.path(_, ctx)
  return ok(ctx.path .. '\n')
end

-- io = { cwd = string, stdin = function() -> string|nil }
-- Returns exit code, stdout text, stderr text.
function M.run(argv, io)
  local parsed, perr = M.parse(argv)
  if not parsed then
    return fail(perr, 2)
  end
  local cmd = parsed.positional[1]
  if not cmd or cmd == 'help' or parsed.flags.help then
    return ok(M.HELP)
  end
  if not COMMANDS[cmd] then
    return fail("unknown command '" .. cmd .. "' (try --help)", 2)
  end
  local usage = M.check_usage(cmd, parsed)
  if usage then
    return fail(usage, 2)
  end

  local root = git.root(io.cwd)
  if not root then
    return fail('not inside a git repository')
  end
  local git_dir = git.git_dir(root)
  local sessions = persist.sessions(git_dir)

  if cmd == 'sessions' then
    if #sessions == 0 then
      return ok('no saved reviews\n')
    end
    local out = {}
    for _, s in ipairs(sessions) do
      table.insert(out, string.format('%s  %d comment(s)  %s', s.base, s.count, s.path))
    end
    return ok(table.concat(out, '\n') .. '\n')
  end

  local base, berr = M.pick_base(parsed.flags.base, sessions)
  if not base then
    return fail(berr)
  end
  if not git.resolves(root, base) then
    return fail('cannot resolve ' .. base)
  end
  local path = persist.path(git_dir, base)
  local ctx = {
    root = root,
    base = base,
    path = path,
    files = cmd == 'add' and git.changed_files(root, base) or {},
  }

  local function execute()
    local st, lerr = persist.load(path)
    if lerr then
      return fail(string.format('the session file is corrupt: %s\nmove it away or fix it, then try again', path))
    end
    ctx.st = st or store.new(base)
    return handlers[cmd](parsed, ctx, io)
  end

  if not MUTATING[cmd] then
    return execute()
  end
  -- Read stdin before taking the lock: a slow pipe must not block other writers.
  local cached, read = nil, false
  local real_stdin = io.stdin
  io = vim.tbl_extend('force', io, {
    stdin = function()
      if not read then
        cached, read = real_stdin(), true
      end
      return cached
    end,
  })
  if (cmd == 'add' and (parsed.flags.json or parsed.flags.body == nil)) or (cmd == 'edit' and parsed.flags.body == nil) then
    io.stdin()
  end
  local ok_lock, code, out, err = pcall(persist.with_lock, path, execute)
  if not ok_lock then
    return fail(code)
  end
  return code, out, err
end

return M
