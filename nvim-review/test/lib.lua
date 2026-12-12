-- Helpers shared by the edge-case tests.
local M = {}

M.here = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h:h')
M.failures = 0
M.passed = 0

function M.case(name, fn)
  local ok, err = xpcall(fn, debug.traceback)
  io.stdout:write('\n' .. (ok and 'ok   ' or 'FAIL ') .. name .. '\n')
  if ok then
    M.passed = M.passed + 1
  else
    M.failures = M.failures + 1
    io.stdout:write(err .. '\n')
  end
end

function M.eq(want, got, what)
  if not vim.deep_equal(want, got) then
    error(string.format('%s\n  want: %s\n  got:  %s', what or 'not equal', vim.inspect(want), vim.inspect(got)), 2)
  end
end

function M.truthy(v, what)
  if not v then
    error(what or 'expected a truthy value', 2)
  end
end

function M.sh(dir, cmd)
  local r = vim.system({ 'sh', '-c', cmd }, { cwd = dir, text = true }):wait()
  assert(r.code == 0, cmd .. ': ' .. (r.stderr or ''))
  return r.stdout
end

function M.write(path, text)
  vim.fn.mkdir(vim.fn.fnamemodify(path, ':h'), 'p')
  local f = assert(io.open(path, 'wb'))
  f:write(text)
  f:close()
end

function M.read(path)
  local f = assert(io.open(path, 'rb'))
  local text = f:read('*a')
  f:close()
  return text
end

-- A repo with one commit holding `files` ({path = text}); returns its real path.
function M.repo(files)
  local dir = vim.fn.resolve(vim.fn.tempname())
  vim.fn.mkdir(dir, 'p')
  dir = vim.fn.resolve(dir)
  M.sh(dir, 'git init -q -b main && git config user.email t@t && git config user.name t && git config commit.gpgsign false')
  for path, text in pairs(files or { ['a.lua'] = 'one\ntwo\nthree\n' }) do
    M.write(dir .. '/' .. path, text)
  end
  M.sh(dir, 'git add -A && git commit -q -m init --allow-empty')
  return dir
end

-- Runs bin/review-nvim like an agent. Returns exit code, stdout, stderr.
function M.cli(dir, args, stdin)
  local cmd = vim.list_extend({ M.here .. '/bin/review-nvim' }, args)
  local r = vim.system(cmd, { cwd = dir, text = true, stdin = stdin }):wait()
  return r.code, r.stdout, r.stderr
end

function M.finish()
  io.stdout:write(string.format('\n%d passed, %d failed\n', M.passed, M.failures))
  vim.cmd(M.failures == 0 and 'qa!' or 'cq!')
end

return M
