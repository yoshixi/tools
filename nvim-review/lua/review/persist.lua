-- Saves a session under .git so it never lands in a commit.
-- The nvim plugin and the CLI both use this file, so writes are atomic: a
-- reader never sees half a file.
local store = require('review.store')

local M = {}

function M.dir(git_dir)
  return git_dir .. '/review-nvim'
end

function M.path(git_dir, base)
  return M.dir(git_dir) .. '/' .. base:gsub('[^%w%-_.]', '_') .. '.json'
end

function M.save(path, s)
  vim.fn.mkdir(vim.fn.fnamemodify(path, ':h'), 'p')
  local tmp = string.format('%s.tmp%d', path, vim.uv.os_getpid())
  vim.fn.writefile({ store.dump(s) }, tmp)
  assert(vim.uv.fs_rename(tmp, path))
end

function M.load(path)
  if vim.fn.filereadable(path) == 0 then
    return nil
  end
  return store.load(table.concat(vim.fn.readfile(path), '\n'))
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
