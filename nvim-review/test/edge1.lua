-- Edge and extreme cases, part 1: no UI. store, git, session file, CLI.
-- Run with test/run.sh (all test files).
package.path = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h') .. '/?.lua;' .. package.path
local t = require('lib')
local case, eq, truthy, sh, write, read = t.case, t.eq, t.truthy, t.sh, t.write, t.read
local store = require('review.store')
local git = require('review.git')
local persist = require('review.persist')
local cli = require('review.cli')

local function comment(file, l1, l2, body, extra)
  return vim.tbl_extend('force', { file = file, side = 'new', start_line = l1, end_line = l2 or l1, code = 'c', body = body or 'b' }, extra or {})
end

-- store ---------------------------------------------------------------------

case('store: ids are never reused after a delete', function()
  local s = store.new('HEAD')
  local a = store.add(s, comment('a', 1))
  local b = store.add(s, comment('a', 2))
  store.remove(s, b)
  eq(3, store.add(s, comment('a', 3)), 'next id keeps counting')
  store.remove(s, a)
  eq(4, store.add(s, comment('a', 4)))
end)

case('store: edit, remove and find on an unknown id', function()
  local s = store.new('HEAD')
  eq(false, store.edit(s, 99, 'x'))
  eq(false, store.remove(s, 99))
  eq(nil, store.find(s, 99))
end)

case('store: two comments on one line - at() gives the first added', function()
  local s = store.new('HEAD')
  store.add(s, comment('a', 5, 5, 'first'))
  store.add(s, comment('a', 5, 5, 'second'))
  eq('first', store.at(s, 'a', 'new', 5).body)
  eq(2, #store.in_file(s, 'a'))
end)

case('store: same line number on two sides and two files stay apart', function()
  local s = store.new('HEAD')
  store.add(s, comment('a', 1, 1, 'a-new'))
  store.add(s, comment('a', 1, 1, 'a-old', { side = 'old' }))
  store.add(s, comment('b', 1, 1, 'b-new'))
  eq('a-old', store.at(s, 'a', 'old', 1).body)
  eq('b-new', store.at(s, 'b', 'new', 1).body)
  eq(2, #store.in_file(s, 'a'))
end)

case('store: toggle_reviewed flips and counts only listed files', function()
  local s = store.new('HEAD')
  eq(true, store.toggle_reviewed(s, 'a'))
  eq(false, store.toggle_reviewed(s, 'a'))
  store.toggle_reviewed(s, 'a')
  store.toggle_reviewed(s, 'gone.lua')
  eq(1, store.reviewed_count(s, { { path = 'a' }, { path = 'b' } }), 'a file no longer in the diff is not counted')
end)

case('store: load rejects wrong shapes and fills missing fields', function()
  eq(nil, store.load(''))
  eq(nil, store.load('null'))
  eq(nil, store.load('[1,2]'))
  eq(nil, store.load('{"comments": "nope"}'))
  eq(nil, store.load('{"base": "x"}'))
  local s = store.load('{"base":"x","comments":[]}')
  eq({}, s.reviewed)
  eq(1, s.next_id)
  local s2 = store.load('{"base":"x","comments":[{"id":7,"file":"a","side":"new","start_line":1,"end_line":1,"code":"c","body":"b"}]}')
  eq(2, s2.next_id, 'no next_id in file: count from the comment list')
end)

case('store: unicode, emoji, tabs, control characters and quotes survive a round trip', function()
  local body = '日本語 🎉 tab\there "quote" back\\slash \1\2 end'
  local s = store.new('HEAD')
  store.add(s, comment('src/日本語.lua', 1, 1, body, { code = 'let s = "é"' }))
  local back = store.load(store.dump(s))
  eq(body, back.comments[1].body)
  local out = vim.json.decode(store.encode(s))
  eq(body, out.comments[1].comment)
  eq('src/日本語.lua', out.comments[1].file)
end)

case('store: a 1 MB comment round-trips', function()
  local body = string.rep('x', 1024 * 1024)
  local s = store.new('HEAD')
  store.add(s, comment('a', 1, 1, body))
  eq(body, store.load(store.dump(s)).comments[1].body)
  eq(#body, #vim.json.decode(store.encode(s)).comments[1].comment)
end)

case('store: 5000 comments stay sorted by file, side, line', function()
  local s = store.new('HEAD')
  for i = 5000, 1, -1 do
    store.add(s, comment(i % 2 == 0 and 'b.lua' or 'a.lua', i, i, 'n' .. i))
  end
  local list = store.sorted(s)
  eq(5000, #list)
  eq('a.lua', list[1].file)
  eq(1, list[1].start_line)
  for i = 2, #list do
    local a, b = list[i - 1], list[i]
    truthy(a.file < b.file or (a.file == b.file and a.start_line <= b.start_line), 'order broke at ' .. i)
  end
  truthy(#store.encode(s) > 0)
end)

case('store: export does not change the stored comments', function()
  local s = store.new('HEAD')
  store.add(s, comment('b', 2))
  store.add(s, comment('a', 1))
  store.export(s)
  eq('b', s.comments[1].file, 'storage order is untouched')
end)

-- git -----------------------------------------------------------------------

case('git: parse_name_status handles empty text, odd codes and spaces in paths', function()
  eq({}, git.parse_name_status(''))
  eq({}, git.parse_name_status('\n\n'))
  eq({ { status = 'T', old_path = 'link', path = 'link' } }, git.parse_name_status('T\tlink\n'))
  eq({ { status = 'M', old_path = 'a b/c d.lua', path = 'a b/c d.lua' } }, git.parse_name_status('M\ta b/c d.lua'))
  eq({ { status = 'C', old_path = 'x', path = 'y' } }, git.parse_name_status('C075\tx\ty'))
end)

case('git: changed_files sees staged, unstaged, untracked, deleted and renamed files', function()
  local r = t.repo({ ['keep.lua'] = 'k\n', ['gone.lua'] = 'g\n', ['old name.lua'] = 'line1\nline2\nline3\nline4\n', ['staged.lua'] = 's\n' })
  write(r .. '/keep.lua', 'k2\n')
  sh(r, 'git rm -q gone.lua')
  sh(r, 'git mv "old name.lua" "new name.lua"')
  write(r .. '/staged.lua', 's2\n')
  sh(r, 'git add staged.lua')
  write(r .. '/fresh.lua', 'new\n')
  write(r .. '/日本語.lua', 'unicode\n')
  local got = {}
  for _, f in ipairs(git.changed_files(r, 'HEAD')) do
    got[f.path] = f.status .. ':' .. tostring(f.old_path)
  end
  eq({
    ['keep.lua'] = 'M:keep.lua',
    ['gone.lua'] = 'D:gone.lua',
    ['new name.lua'] = 'R:old name.lua',
    ['staged.lua'] = 'M:staged.lua',
    ['fresh.lua'] = 'A:nil',
    ['日本語.lua'] = 'A:nil',
  }, got)
end)

case('git: changed_files ignores files that .gitignore hides and returns [] when clean', function()
  local r = t.repo({ ['.gitignore'] = 'build/\n*.log\n', ['a.lua'] = 'a\n' })
  write(r .. '/build/out.bin', 'x')
  write(r .. '/x.log', 'x')
  eq({}, git.changed_files(r, 'HEAD'))
end)

case('git: changed_files against a branch, a tag and a commit hash', function()
  local r = t.repo({ ['a.lua'] = '1\n' })
  sh(r, 'git tag v1')
  write(r .. '/a.lua', '2\n')
  sh(r, 'git commit -qam two && git switch -q -c feature/x')
  write(r .. '/a.lua', '3\n')
  local sha = vim.trim(sh(r, 'git rev-parse HEAD~1'))
  for _, base in ipairs({ 'main', 'v1', sha, 'HEAD~1', 'main~1' }) do
    eq(1, #git.changed_files(r, base), 'base ' .. base)
  end
  eq(true, git.resolves(r, 'feature/x'))
  eq(false, git.resolves(r, 'nope'))
  eq(false, git.resolves(r, '--evil'))
  eq(false, git.resolves(r, ''))
end)

case('git: show returns lines for empty, no-newline and CRLF files and nil for a missing one', function()
  local r = t.repo({ ['empty.txt'] = '', ['nonl.txt'] = 'a\nb', ['crlf.txt'] = 'a\r\nb\r\n' })
  eq({}, git.show(r, 'HEAD', 'empty.txt'))
  eq({ 'a', 'b' }, git.show(r, 'HEAD', 'nonl.txt'))
  eq({ 'a', 'b' }, git.show(r, 'HEAD', 'crlf.txt'), 'CR is dropped, like Neovim does for a dos file')
  eq(nil, git.show(r, 'HEAD', 'missing.txt'))
end)

case('git: root works from a subfolder and from outside a repo', function()
  local r = t.repo()
  vim.fn.mkdir(r .. '/deep/er', 'p')
  eq(r, git.root(r .. '/deep/er'))
  local plain = vim.fn.tempname()
  vim.fn.mkdir(plain, 'p')
  eq(nil, git.root(plain))
end)

case('git: a repo with no commit has no HEAD to compare with', function()
  local dir = vim.fn.resolve(vim.fn.tempname())
  vim.fn.mkdir(dir, 'p')
  sh(dir, 'git init -q')
  eq(false, git.resolves(dir, 'HEAD'))
end)

-- persist -------------------------------------------------------------------

case('persist: bases that differ only by punctuation get different files', function()
  local seen = {}
  for _, base in ipairs({ 'feature/x', 'feature_x', 'feature-x', 'feature.x', 'feature x', 'HEAD~1', 'HEAD^1', 'HEAD_1', 'a:b', 'a;b' }) do
    local path = persist.path('/g', base)
    truthy(not seen[path], base .. ' collides with ' .. tostring(seen[path]))
    seen[path] = base
  end
end)

case('persist: a very long or unusual base still gives a valid file name', function()
  for _, base in ipairs({ string.rep('long-branch-name/', 40), '日本語/ブランチ', "it's a \"branch\"", '..', '.', '-rf' }) do
    local path = persist.path('/g', base)
    local name = vim.fn.fnamemodify(path, ':t')
    truthy(#name <= 200, 'file name too long for ' .. base)
    truthy(not name:find('/', 1, true), 'slash in file name for ' .. base)
    truthy(name ~= '.json' and name:sub(1, 1) ~= '.' or name:find('%%'), 'hidden or empty name for ' .. base)
  end
end)

case('persist: save leaves no temp file and replaces the old content', function()
  local dir = vim.fn.tempname()
  local path = persist.path(dir, 'main')
  local s = store.new('main')
  persist.save(path, s)
  store.add(s, comment('a', 1))
  persist.save(path, s)
  eq(1, #persist.load(path).comments)
  local names = {}
  for name in vim.fs.dir(vim.fn.fnamemodify(path, ':h')) do
    table.insert(names, name)
  end
  eq(1, #names, vim.inspect(names))
end)

case('persist: load tells a missing file from a corrupt one', function()
  local dir = vim.fn.tempname()
  local path = persist.path(dir, 'main')
  eq({ nil, nil }, { persist.load(path) }, 'missing: nil, no error')
  vim.fn.mkdir(vim.fn.fnamemodify(path, ':h'), 'p')
  write(path, '{ not json')
  local s, err = persist.load(path)
  eq(nil, s)
  eq('corrupt', err)
end)

case('persist: sessions skips corrupt files, temp files and other folders', function()
  local dir = vim.fn.tempname()
  persist.save(persist.path(dir, 'good'), store.new('good'))
  write(persist.dir(dir) .. '/bad.json', 'garbage')
  write(persist.dir(dir) .. '/good.json.tmp123', '{}')
  write(persist.dir(dir) .. '/notes.txt', 'hi')
  vim.fn.mkdir(persist.dir(dir) .. '/sub.json', 'p')
  local got = {}
  for _, s in ipairs(persist.sessions(dir)) do
    table.insert(got, s.base)
  end
  eq({ 'good' }, got)
  eq({}, persist.sessions(vim.fn.tempname()), 'no review folder at all')
end)

-- cli: pure parts -----------------------------------------------------------

case('cli: parse keeps values that start with a dash and handles --flag=', function()
  local p = cli.parse({ 'add', '--body', '--not-a-flag', '--file=a=b.lua', '--author=' })
  eq('--not-a-flag', p.flags.body)
  eq('a=b.lua', p.flags.file)
  eq('', p.flags.author)
  eq({ 'add' }, p.positional)
end)

case('cli: parse_range rejects signs, hex, floats, spaces and huge numbers', function()
  for _, bad in ipairs({ '', ' ', '-1', '+1', '1.5', '0x10', '1e2', '3 -5', '3--5', '3-5-7', 'a-b', '१२' }) do
    eq({}, { cli.parse_range(bad) }, 'accepted: ' .. bad)
  end
  eq({ 0, 0 }, { cli.parse_range('0') }, 'zero parses; build_comment rejects it')
  eq({ 1, 1 }, { cli.parse_range('01') })
end)

case('cli: build_comment with a huge line number gives a clear error, not a crash', function()
  local spec = { file = 'a', side = 'new', start_line = 1, end_line = tonumber('99999999999999999999'), body = 'b' }
  local c, err = cli.build_comment(spec, { 'one' })
  eq(nil, c)
  truthy(err:find('has 1 lines', 1, true), err)
end)

case('cli: build_comment on an empty file says so', function()
  local c, err = cli.build_comment({ file = 'e', side = 'new', start_line = 1, end_line = 1, body = 'b' }, {})
  eq(nil, c)
  eq('e has 0 lines on the new side, not 1', err)
end)

case('cli: to_spec trims the body and takes author from the item', function()
  local s = cli.to_spec({ file = 'a', line = 1, body = '\n  text  \n', author = '' }, 'agent')
  eq('text', s.body)
  eq('', s.author, 'an explicit empty author is kept as given')
end)

-- cli: the real script --------------------------------------------------------

local function listed(r)
  local _, out = t.cli(r, { 'export' })
  return vim.json.decode(out).comments
end

case('cli bin: file names with spaces and unicode', function()
  local r = t.repo({ ['my dir/日本 語.lua'] = 'a\nb\n' })
  write(r .. '/my dir/日本 語.lua', 'a\nB\n')
  local code, out = t.cli(r, { 'add', '--file', 'my dir/日本 語.lua', '--line', '2', '--body', 'ユニコード 🎉' })
  eq(0, code, out)
  eq('ユニコード 🎉', listed(r)[1].comment)
  eq('my dir/日本 語.lua', listed(r)[1].file)
end)

case('cli bin: bodies with quotes, newlines, a leading dash and shell characters', function()
  local r = t.repo()
  write(r .. '/a.lua', 'one\nTWO\nthree\n')
  for i, body in ipairs({ '"double" and \'single\'', '-x --y', '$HOME `whoami` $(id) ; rm -rf /', 'line1\nline2\n\nline4', '\\n literal backslash n' }) do
    local code, out = t.cli(r, { 'add', '--file', 'a.lua', '--line', '2', '--body', body })
    eq(0, code, out)
    eq(body, listed(r)[i].comment)
  end
end)

case('cli bin: a 1 MB body from stdin', function()
  local r = t.repo()
  write(r .. '/a.lua', 'one\nTWO\nthree\n')
  local body = string.rep('abc ', 256 * 1024)
  local code, out = t.cli(r, { 'add', '--file', 'a.lua', '--line', '1' }, body)
  eq(0, code, out)
  eq(vim.trim(body), listed(r)[1].comment)
end)

case('cli bin: empty stdin and a whitespace-only body are refused', function()
  local r = t.repo()
  write(r .. '/a.lua', 'one\nTWO\nthree\n')
  eq(2, (t.cli(r, { 'add', '--file', 'a.lua', '--line', '1' }, '')))
  eq(2, (t.cli(r, { 'add', '--file', 'a.lua', '--line', '1', '--body', '   ' })))
  eq({}, listed(r))
end)

case('cli bin: line numbers - zero, reversed, past the end and not a number', function()
  local r = t.repo()
  write(r .. '/a.lua', 'one\nTWO\nthree\n')
  local cases = {
    { '0', 'bad line range' },
    { '3-1', 'bad line range' },
    { '1-99999999999999999999', 'has 3 lines' },
    { '4', 'has 3 lines' },
    { 'abc', 'needs a line' },
    { '1-', 'needs a line' },
    { '-1', 'needs a line' },
  }
  for _, c in ipairs(cases) do
    local code, _, err = t.cli(r, { 'add', '--file', 'a.lua', '--line', c[1], '--body', 'x' })
    truthy(code ~= 0, 'accepted line ' .. c[1])
    truthy(err:find(c[2], 1, true), 'line ' .. c[1] .. ': ' .. err)
  end
  eq({}, listed(r), 'nothing saved by the failed calls')
  eq(0, (t.cli(r, { 'add', '--file', 'a.lua', '--line', '1-3', '--body', 'whole file' })))
  eq(0, (t.cli(r, { 'add', '--file', 'a.lua', '--line', '3', '--body', 'last line' })))
end)

case('cli bin: edit and delete need a plain whole-number id', function()
  local r = t.repo()
  write(r .. '/a.lua', 'one\nTWO\nthree\n')
  t.cli(r, { 'add', '--file', 'a.lua', '--line', '1', '--body', 'x' })
  for _, id in ipairs({ 'abc', '0x1', '1e0', '1.0', '-1', '' }) do
    local code = t.cli(r, { 'delete', id })
    truthy(code ~= 0, 'delete accepted id ' .. id)
  end
  eq(1, #listed(r), 'still there')
  eq(0, (t.cli(r, { 'delete', '1' })))
end)

case('cli bin: deleted, new and renamed files', function()
  local r = t.repo({ ['gone.lua'] = 'g1\ng2\n', ['old.lua'] = 'l1\nl2\nl3\nl4\nl5\n' })
  sh(r, 'git rm -q gone.lua && git mv old.lua new.lua')
  write(r .. '/fresh.lua', 'f1\nf2\n')
  local function add(file, side)
    return t.cli(r, { 'add', '--file', file, '--line', '1', '--side', side, '--body', 'x' })
  end
  local code, _, err = add('gone.lua', 'new')
  eq(1, code)
  truthy(err:find('is deleted', 1, true), err)
  eq(0, (add('gone.lua', 'old')), 'the old side of a deleted file is fine')
  code, _, err = add('fresh.lua', 'old')
  eq(1, code)
  truthy(err:find('new file', 1, true), err)
  eq(0, (add('fresh.lua', 'new')))
  eq(0, (add('new.lua', 'old')), 'a renamed file: old side is read from the old path')
  code, _, err = add('old.lua', 'old')
  eq(1, code, 'the old name is not a changed path')
end)

case('cli bin: a base that does not exist, and a base starting with a dash', function()
  local r = t.repo()
  write(r .. '/a.lua', 'x\n')
  local code, _, err = t.cli(r, { 'list', '--base', 'nope' })
  eq(1, code)
  eq('review-nvim: cannot resolve nope\n', err)
  code = t.cli(r, { 'list', '--base=--upload-pack=evil' })
  eq(1, code)
end)

case('cli bin: base names with slashes keep separate reviews', function()
  local r = t.repo()
  sh(r, 'git branch feature/x && git branch feature_x')
  write(r .. '/a.lua', 'one\nTWO\nthree\n')
  eq(0, (t.cli(r, { 'add', '--base', 'feature/x', '--file', 'a.lua', '--line', '1', '--body', 'slash' })))
  eq(0, (t.cli(r, { 'add', '--base', 'feature_x', '--file', 'a.lua', '--line', '1', '--body', 'underscore' })))
  local _, a = t.cli(r, { 'export', '--base', 'feature/x' })
  local _, b = t.cli(r, { 'export', '--base', 'feature_x' })
  eq('slash', vim.json.decode(a).comments[1].comment)
  eq('underscore', vim.json.decode(b).comments[1].comment)
end)

case('cli bin: a corrupt session file is reported and never overwritten', function()
  local r = t.repo()
  write(r .. '/a.lua', 'one\nTWO\nthree\n')
  t.cli(r, { 'add', '--file', 'a.lua', '--line', '1', '--body', 'good' })
  local path = vim.trim(select(2, t.cli(r, { 'path' })))
  write(path, '{"base": "HEAD", "comments": [ truncated')
  local code, _, err = t.cli(r, { 'add', '--file', 'a.lua', '--line', '2', '--body', 'more' })
  eq(1, code)
  truthy(err:find('corrupt', 1, true) and err:find(path, 1, true), err)
  eq('{"base": "HEAD", "comments": [ truncated', read(path), 'the file is left as it was')
  for _, cmd in ipairs({ { 'list' }, { 'export' }, { 'delete', '1' }, { 'edit', '1', '--body', 'x' } }) do
    truthy(t.cli(r, cmd) ~= 0, table.concat(cmd, ' '))
  end
end)

case('cli bin: run from a subfolder and with a relative-looking --file', function()
  local r = t.repo({ ['src/a.lua'] = 'one\ntwo\n' })
  write(r .. '/src/a.lua', 'one\nTWO\n')
  local code, out = t.cli(r .. '/src', { 'add', '--file', 'src/a.lua', '--line', '2', '--body', 'from a subfolder' })
  eq(0, code, out)
  truthy(t.cli(r, { 'add', '--file', './src/a.lua', '--line', '2', '--body', 'x' }) ~= 0, '"./src/a.lua" is not the path git reports')
  truthy(t.cli(r, { 'add', '--file', '../src/a.lua', '--line', '2', '--body', 'x' }) ~= 0)
  truthy(t.cli(r, { 'add', '--file', '/etc/passwd', '--line', '1', '--body', 'x' }) ~= 0)
end)

case('cli bin: CRLF files and files with no final newline', function()
  local r = t.repo({ ['crlf.txt'] = 'a\r\nb\r\n', ['nonl.txt'] = 'a\nb' })
  write(r .. '/crlf.txt', 'a\r\nB\r\n')
  write(r .. '/nonl.txt', 'a\nB')
  eq(0, (t.cli(r, { 'add', '--file', 'crlf.txt', '--line', '2', '--body', 'crlf' })))
  eq(0, (t.cli(r, { 'add', '--file', 'nonl.txt', '--line', '2', '--body', 'nonl' })))
  eq(0, (t.cli(r, { 'add', '--file', 'nonl.txt', '--line', '2', '--side', 'old', '--body', 'old nonl' })))
  eq(3, #listed(r))
  for _, c in ipairs(listed(r)) do
    truthy(not c.code:find('\r', 1, true), 'a CR leaked into the quoted code')
  end
end)

case('cli bin: a binary file is refused or handled, never a crash', function()
  local r = t.repo({ ['img.bin'] = 'abc' })
  write(r .. '/img.bin', 'abc\0\1\2\255def\nmore\n')
  local code, out, err = t.cli(r, { 'add', '--file', 'img.bin', '--line', '1', '--body', 'binary' })
  truthy(code == 0 or code == 1, 'exit code ' .. code)
  truthy(not (err or ''):find('stack traceback', 1, true) and not (err or ''):find('E5108', 1, true), err)
  if code == 0 then
    eq(1, #listed(r))
    truthy(#store.encode({ base = 'x', comments = {}, next_id = 1, reviewed = {} }) > 0)
    vim.json.decode((select(2, t.cli(r, { 'export' }))))
  end
end)

case('cli bin: 25 parallel adds all land, with unique ids', function()
  local r = t.repo()
  write(r .. '/a.lua', 'one\nTWO\nthree\n')
  local procs = {}
  for i = 1, 25 do
    procs[i] = vim.system({ t.here .. '/bin/review-nvim', 'add', '--file', 'a.lua', '--line', tostring(i % 3 + 1), '--body', 'parallel ' .. i }, { cwd = r, text = true })
  end
  local failed = {}
  for i, p in ipairs(procs) do
    local res = p:wait()
    if res.code ~= 0 then
      table.insert(failed, i .. ': ' .. (res.stderr or ''))
    end
  end
  eq({}, failed, 'some adds failed')
  local comments = listed(r)
  eq(25, #comments, 'lost comments')
  local ids = {}
  for _, c in ipairs(comments) do
    truthy(not ids[c.id], 'duplicate id ' .. c.id)
    ids[c.id] = true
  end
end)

case('cli bin: parallel add, edit and delete mixed', function()
  local r = t.repo()
  write(r .. '/a.lua', 'one\nTWO\nthree\n')
  for i = 1, 6 do
    t.cli(r, { 'add', '--file', 'a.lua', '--line', '1', '--body', 'seed ' .. i })
  end
  local procs = {}
  for i = 1, 6 do
    procs[#procs + 1] = vim.system({ t.here .. '/bin/review-nvim', 'delete', tostring(i) }, { cwd = r, text = true })
    procs[#procs + 1] = vim.system({ t.here .. '/bin/review-nvim', 'add', '--file', 'a.lua', '--line', '2', '--body', 'new ' .. i }, { cwd = r, text = true })
  end
  for _, p in ipairs(procs) do
    eq(0, p:wait().code)
  end
  local comments = listed(r)
  eq(6, #comments, 'six deleted, six added')
  for _, c in ipairs(comments) do
    truthy(c.comment:find('^new '), 'a seed comment survived: ' .. c.comment)
  end
end)

case('cli bin: a stale lock file from a crashed process does not block forever', function()
  local r = t.repo()
  write(r .. '/a.lua', 'one\nTWO\nthree\n')
  t.cli(r, { 'add', '--file', 'a.lua', '--line', '1', '--body', 'first' })
  local path = vim.trim(select(2, t.cli(r, { 'path' })))
  write(path .. '.lock', '99999999')
  vim.uv.fs_utime(path .. '.lock', os.time() - 3600, os.time() - 3600)
  local started = vim.uv.hrtime()
  eq(0, (t.cli(r, { 'add', '--file', 'a.lua', '--line', '2', '--body', 'after crash' })))
  truthy((vim.uv.hrtime() - started) / 1e9 < 15, 'took too long')
  eq(2, #listed(r))
end)

-- cli: hostile --json input and mistyped options -----------------------------------

local function json_add(r, text)
  return t.cli(r, { 'add', '--json' }, text)
end

case('cli bin: --json with the wrong shape is a clear error, never a crash', function()
  local r = t.repo()
  write(r .. '/a.lua', 'one\nTWO\nthree\n')
  for _, bad in ipairs({ '', 'not json', 'null', '123', '"text"', 'true', '[]', '{}', '[1,2]', '["a"]', '[null]', '[[]]', '{"file":"a.lua"}' }) do
    local code, _, err = json_add(r, bad)
    truthy(code == 1 or code == 2, 'json ' .. bad .. ' gave exit ' .. code)
    truthy(not (err or ''):find('E5113', 1, true) and not (err or ''):find('stack traceback', 1, true), 'crash on ' .. bad .. ': ' .. err)
  end
  eq({}, listed(r), 'nothing saved')
end)

case('cli bin: --json items with wrong field types are refused', function()
  local r = t.repo()
  write(r .. '/a.lua', 'one\nTWO\nthree\n')
  for _, item in ipairs({
    '{"file":5,"line":1,"body":"x"}',
    '{"file":"a.lua","line":1,"body":5}',
    '{"file":"a.lua","line":[1],"body":"x"}',
    '{"file":"a.lua","line":{"a":1},"body":"x"}',
    '{"file":"a.lua","line":1,"body":"x","side":5}',
    '{"file":"a.lua","line":1.5,"body":"x"}',
    '{"file":"a.lua","line":-2,"body":"x"}',
    '{"file":"a.lua","line":1,"body":"x","author":7}',
  }) do
    local code, _, err = json_add(r, '[' .. item .. ']')
    truthy(code == 1 or code == 2, item .. ' gave exit ' .. code)
    truthy(not (err or ''):find('E5113', 1, true) and not (err or ''):find('stack traceback', 1, true), 'crash on ' .. item .. ': ' .. err)
  end
  eq({}, listed(r))
end)

case('cli bin: --json accepts start_line/end_line, a comment key, and 500 items at once', function()
  local r = t.repo()
  write(r .. '/a.lua', 'one\nTWO\nthree\n')
  local items = {}
  for i = 1, 500 do
    items[i] = { file = 'a.lua', line = i % 3 + 1, body = 'bulk ' .. i }
  end
  items[1] = { file = 'a.lua', start_line = 1, end_line = 3, comment = 'uses the comment key' }
  local code, out = json_add(r, vim.json.encode(items))
  eq(0, code, out)
  eq(500, #listed(r))
end)

case('cli bin: a mistyped option is an error, so nothing goes to the wrong review', function()
  local r = t.repo()
  write(r .. '/a.lua', 'one\nTWO\nthree\n')
  for _, args in ipairs({
    { 'add', '--file', 'a.lua', '--line', '1', '--body', 'x', '--bse', 'main' },
    { 'add', '--file', 'a.lua', '--lines', '1', '--body', 'x' },
    { 'list', '--jsno' },
    { 'edit', '1', '--text', 'x' },
    { 'delete', '1', '--force' },
    { 'sessions', '--base', 'main' },
  }) do
    local code, _, err = t.cli(r, args)
    eq(2, code, table.concat(args, ' ') .. ' -> ' .. err)
    truthy(err:find('unknown option', 1, true) or err:find('needs a value', 1, true), err)
  end
  eq({}, listed(r))
end)

case('cli bin: extra or missing arguments are errors', function()
  local r = t.repo()
  write(r .. '/a.lua', 'one\nTWO\nthree\n')
  t.cli(r, { 'add', '--file', 'a.lua', '--line', '1', '--body', 'x' })
  t.cli(r, { 'add', '--file', 'a.lua', '--line', '2', '--body', 'y' })
  eq(2, (t.cli(r, { 'delete', '1', '2' })))
  eq(2, (t.cli(r, { 'delete' })))
  eq(2, (t.cli(r, { 'edit', '1' , '--body', 'x', 'extra' })))
  eq(2, (t.cli(r, { 'list', 'oops' })))
  eq(2, #listed(r), 'nothing was deleted by the bad calls')
end)

t.finish()
