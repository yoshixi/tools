-- Saves a session under .git so it never lands in a commit.
-- The nvim plugin and the CLI both use this file. Two things keep it safe:
--   - writes are atomic (temp file + rename), so a reader never sees half a file
--   - changes go through with_lock, so two writers cannot overwrite each other
local store = require('review.store')

local M = {}

function M.dir(git_dir)
  return git_dir .. '/review-nvim'
end

-- Every byte that is not a letter, digit, - or _ becomes %XX. Two different
-- bases never share a file (feature/x and feature_x differ). Very long names are
-- cut and ended with a hash, to stay under file name limits.
function M.path(git_dir, base)
  local safe = base:gsub('[^%w%-_]', function(c)
    return string.format('%%%02X', c:byte())
  end)
  if #safe > 120 then
    safe = safe:sub(1, 100) .. '-' .. vim.fn.sha256(base):sub(1, 16)
  end
  return M.dir(git_dir) .. '/' .. safe .. '.json'
end

function M.save(path, s)
  vim.fn.mkdir(vim.fn.fnamemodify(path, ':h'), 'p')
  local tmp = string.format('%s.tmp%d', path, vim.uv.os_getpid())
  vim.fn.writefile({ store.dump(s) }, tmp)
  assert(vim.uv.fs_rename(tmp, path))
end

-- Returns the session; nil when there is no file; nil, 'corrupt' when the file
-- exists but cannot be read. Callers must not overwrite a corrupt file.
function M.load(path)
  if vim.fn.filereadable(path) == 0 then
    return nil
  end
  local s = store.load(table.concat(vim.fn.readfile(path), '\n'))
  if not s then
    return nil, 'corrupt'
  end
  return s
end

local LOCK_WAIT_MS = 10000
local LOCK_STALE_S = 10

-- Runs fn while holding <path>.lock. A lock older than LOCK_STALE_S belongs to
-- a crashed process and is removed. Returns what fn returns.
function M.with_lock(path, fn)
  vim.fn.mkdir(vim.fn.fnamemodify(path, ':h'), 'p')
  local lock = path .. '.lock'
  local deadline = vim.uv.hrtime() + (M.lock_wait_ms or LOCK_WAIT_MS) * 1e6
  while true do
    local fd = vim.uv.fs_open(lock, 'wx', 420)
    if fd then
      vim.uv.fs_write(fd, tostring(vim.uv.os_getpid()))
      vim.uv.fs_close(fd)
      break
    end
    local st = vim.uv.fs_stat(lock)
    if st and os.time() - st.mtime.sec > LOCK_STALE_S then
      vim.uv.fs_unlink(lock)
    elseif vim.uv.hrtime() > deadline then
      error('timed out waiting for ' .. lock, 0)
    else
      vim.uv.sleep(5)
    end
  end
  -- LuaJIT has no table.pack; fn returns at most three values (code, out, err).
  local res = { pcall(fn) }
  vim.uv.fs_unlink(lock)
  if not res[1] then
    error(res[2], 0)
  end
  return res[2], res[3], res[4]
end

-- Every saved session: { base, path, count }.
function M.sessions(git_dir)
  local dir = M.dir(git_dir)
  local out = {}
  if vim.fn.isdirectory(dir) == 0 then
    return out
  end
  for name, kind in vim.fs.dir(dir) do
    if kind == 'file' and name:match('%.json$') then
      local path = dir .. '/' .. name
      local s = M.load(path)
      if s then
        table.insert(out, { base = s.base, path = path, count = #s.comments })
      end
    end
  end
  table.sort(out, function(a, b)
    return a.base < b.base
  end)
  return out
end

return M
