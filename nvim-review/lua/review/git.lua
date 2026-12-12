-- Thin git adapter. Only parse_name_status is pure; the rest runs git.
local M = {}

local function git(root, args)
  local cmd = vim.list_extend({ 'git', '-C', root, '-c', 'core.quotepath=false' }, args)
  local r = vim.system(cmd, { text = true }):wait()
  return r.code == 0, r.stdout or '', r.stderr or ''
end

function M.root(dir)
  local ok, out = git(dir, { 'rev-parse', '--show-toplevel' })
  return ok and vim.trim(out) or nil
end

function M.git_dir(root)
  local ok, out = git(root, { 'rev-parse', '--absolute-git-dir' })
  return ok and vim.trim(out) or nil
end

function M.resolves(root, ref)
  return (git(root, { 'rev-parse', '--verify', '--quiet', ref .. '^{commit}' }))
end

-- `git diff --name-status` lines. old_path is nil for added files.
function M.parse_name_status(text)
  local files = {}
  for line in vim.gsplit(text, '\n', { plain = true, trimempty = true }) do
    local f = vim.split(line, '\t', { plain = true })
    local code = f[1]:sub(1, 1)
    if (code == 'R' or code == 'C') and f[3] then
      table.insert(files, { status = code, old_path = f[2], path = f[3] })
    elseif code == 'A' then
      table.insert(files, { status = code, path = f[2] })
    else
      table.insert(files, { status = code, old_path = f[2], path = f[2] })
    end
  end
  return files
end

-- Working tree against `base`: staged, unstaged and untracked files.
function M.changed_files(root, base)
  local _, tracked = git(root, { 'diff', '--name-status', '-M', base })
  local files = M.parse_name_status(tracked)
  local _, untracked = git(root, { 'ls-files', '--others', '--exclude-standard' })
  for path in vim.gsplit(untracked, '\n', { plain = true, trimempty = true }) do
    table.insert(files, { status = 'A', path = path })
  end
  table.sort(files, function(a, b)
    return a.path < b.path
  end)
  return files
end

-- File content at `ref`, as lines. nil when the file does not exist there.
function M.show(root, ref, path)
  local ok, out = git(root, { 'show', ref .. ':' .. path })
  if not ok then
    return nil
  end
  local lines = vim.split(out, '\n', { plain = true })
  if lines[#lines] == '' then
    table.remove(lines)
  end
  return lines
end

return M
