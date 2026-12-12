-- Run from nvim-review/:  nvim --headless -u NONE --cmd 'set rtp+=.' -l test/run.lua
local here = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h:h')
local store = require('review.store')
local git = require('review.git')
local cli = require('review.cli')

local failures = 0
local function case(name, fn)
  local ok, err = xpcall(fn, debug.traceback)
  io.stdout:write((ok and 'ok   ' or 'FAIL ') .. name .. '\n')
  if not ok then
    failures = failures + 1
    io.stdout:write(err .. '\n')
  end
end

local function eq(want, got, what)
  if not vim.deep_equal(want, got) then
    error(string.format('%s\n  want: %s\n  got:  %s', what or 'not equal', vim.inspect(want), vim.inspect(got)), 2)
  end
end

local function sh(dir, cmd)
  local r = vim.system({ 'sh', '-c', cmd }, { cwd = dir, text = true }):wait()
  assert(r.code == 0, cmd .. ': ' .. (r.stderr or ''))
end

local function write(path, text)
  vim.fn.writefile(vim.split(text, '\n', { plain = true }), path)
end

-- store ---------------------------------------------------------------

case('store: export lists old before new, sorted by file and line', function()
  local s = store.new('main')
  store.add(s, { file = 'b.lua', side = 'new', start_line = 1, end_line = 1, code = 'x', body = 'b new' })
  store.add(s, { file = 'a.lua', side = 'new', start_line = 9, end_line = 9, code = 'y', body = 'a new 9' })
  store.add(s, { file = 'a.lua', side = 'old', start_line = 20, end_line = 21, code = 'z', body = 'a old' })
  store.add(s, { file = 'a.lua', side = 'new', start_line = 2, end_line = 2, code = 'w', body = 'a new 2' })
  local got = {}
  for _, c in ipairs(store.export(s).comments) do
    table.insert(got, c.comment)
  end
  eq({ 'a old', 'a new 2', 'a new 9', 'b new' }, got)
end)

case('store: encode gives the documented JSON shape', function()
  local s = store.new('main')
  store.add(s, { file = 'src/a.lua', side = 'new', start_line = 3, end_line = 4, code = 'l1\nl2', body = 'say "why"' })
  local want = table.concat({
    '{',
    '  "base": "main",',
    '  "comments": [',
    '    {',
    '      "id": 1,',
    '      "file": "src/a.lua",',
    '      "side": "new",',
    '      "start_line": 3,',
    '      "end_line": 4,',
    '      "code": "l1\\nl2",',
    '      "comment": "say \\"why\\""',
    '    }',
    '  ]',
    '}',
  }, '\n')
  eq(want, store.encode(s))
  eq('main', vim.json.decode(store.encode(s)).base)
end)

case('store: unescape_slashes turns \\/ into / but keeps a real backslash before a slash', function()
  -- What Neovim 0.10 writes for the strings  src/a.lua  and  a\/b  (backslash, slash).
  eq('"src/a.lua"', store.unescape_slashes('"src\\/a.lua"'))
  eq('"a\\\\/b"', store.unescape_slashes('"a\\\\\\/b"'))
  eq('"line\\nbreak and \\"quote\\""', store.unescape_slashes('"line\\nbreak and \\"quote\\""'))
end)

case('store: json never escapes slashes and round-trips awkward text', function()
  local text = 'paths src/a.lua and a\\/b, a quote " and a newline\n'
  local out = store.json({ file = 'src/a.lua', body = text })
  assert(not out:find('\\/', 1, true) or out:find('\\\\/', 1, true), out)
  eq({ file = 'src/a.lua', body = text }, vim.json.decode(out))
end)

case('store: encode with no comments is valid JSON', function()
  local out = vim.json.decode(store.encode(store.new('HEAD')))
  eq({}, out.comments)
end)

case('store: at() finds a comment anywhere in its range, on its side only', function()
  local s = store.new('main')
  store.add(s, { file = 'a', side = 'new', start_line = 5, end_line = 7, code = '', body = 'r' })
  eq('r', store.at(s, 'a', 'new', 6).body)
  eq(nil, store.at(s, 'a', 'old', 6))
  eq(nil, store.at(s, 'a', 'new', 8))
end)

case('store: dump and load keep comments, ids and reviewed marks', function()
  local s = store.new('main')
  store.add(s, { file = 'a', side = 'new', start_line = 1, end_line = 1, code = 'c', body = 'keep' })
  store.toggle_reviewed(s, 'a')
  local back = store.load(store.dump(s))
  eq('keep', back.comments[1].body)
  eq(true, back.reviewed.a)
  eq(2, back.next_id)
  eq(nil, store.load('not json'))
end)

-- git -----------------------------------------------------------------

case('git: parse_name_status reads modify, add, delete and rename', function()
  local out = 'M\tsrc/a.lua\nA\tnew.lua\nD\told.lua\nR087\tfrom.lua\tto.lua\n'
  eq({
    { status = 'M', old_path = 'src/a.lua', path = 'src/a.lua' },
    { status = 'A', path = 'new.lua' },
    { status = 'D', old_path = 'old.lua', path = 'old.lua' },
    { status = 'R', old_path = 'from.lua', path = 'to.lua' },
  }, git.parse_name_status(out))
end)

-- cli: pure parts ----------------------------------------------------

case('cli: parse reads flags, --flag=value, booleans and positionals', function()
  local got = cli.parse({ 'edit', '7', '--body', 'new text', '--base=main', '--json' })
  eq({ 'edit', '7' }, got.positional)
  eq({ body = 'new text', base = 'main', json = true }, got.flags)
end)

case('cli: parse rejects a flag with no value', function()
  local got, err = cli.parse({ 'add', '--file' })
  eq(nil, got)
  eq('--file needs a value', err)
end)

case('cli: parse_range accepts N and N-M only', function()
  eq({ 3, 3 }, { cli.parse_range('3') })
  eq({ 3, 5 }, { cli.parse_range('3-5') })
  eq({}, { cli.parse_range('3-') })
  eq({}, { cli.parse_range('x') })
end)

case('cli: to_spec takes line as a number, a range string, or start_line/end_line', function()
  eq(7, cli.to_spec({ file = 'a', line = 7, body = 'b' }, 'agent').start_line)
  local r = cli.to_spec({ file = 'a', line = '7-9', body = 'b' }, 'agent')
  eq({ 7, 9 }, { r.start_line, r.end_line })
  local s = cli.to_spec({ file = 'a', start_line = 2, end_line = 4, body = 'b', author = 'me' }, 'agent')
  eq({ 2, 4, 'me' }, { s.start_line, s.end_line, s.author })
  eq('agent', cli.to_spec({ file = 'a', line = 1, body = 'b' }, 'agent').author)
end)

case('cli: to_spec explains what is missing', function()
  eq('each comment needs a line, like --line 12 or --line 12-15', select(2, cli.to_spec({ file = 'a', body = 'b' }, 'x')))
  eq('each comment needs a file', select(2, cli.to_spec({ line = 1, body = 'b' }, 'x')))
  eq('comment text is empty', select(2, cli.to_spec({ file = 'a', line = 1, body = '  ' }, 'x')))
  eq("side must be 'new' or 'old'", select(2, cli.to_spec({ file = 'a', line = 1, body = 'b', side = 'left' }, 'x')))
end)

case('cli: build_comment quotes the lines and checks the range', function()
  local lines = { 'one', 'two', 'three' }
  local spec = { file = 'a', side = 'new', start_line = 2, end_line = 3, body = 'b', author = 'agent' }
  eq('two\nthree', cli.build_comment(spec, lines).code)
  spec.end_line = 4
  eq('a has 3 lines on the new side, not 4', select(2, cli.build_comment(spec, lines)))
  spec.start_line, spec.end_line = 3, 2
  eq('bad line range 3-2', select(2, cli.build_comment(spec, lines)))
  spec.start_line, spec.end_line = 0, 1
  eq('bad line range 0-1', select(2, cli.build_comment(spec, lines)))
end)

case('cli: pick_base uses the flag, the only session, HEAD, or asks', function()
  eq('main', cli.pick_base('main', { { base = 'x' } }))
  eq('x', cli.pick_base(nil, { { base = 'x' } }))
  eq('HEAD', cli.pick_base(nil, {}))
  local base, err = cli.pick_base(nil, { { base = 'a' }, { base = 'b' } })
  eq(nil, base)
  eq('several saved reviews (a, b); pass --base', err)
end)

-- cli: the real script in a throwaway repo ------------------------------

local function mkrepo()
  local dir = vim.fn.resolve(vim.fn.tempname())
  vim.fn.mkdir(dir, 'p')
  dir = vim.fn.resolve(dir)
  sh(dir, 'git init -q && git config user.email t@t && git config user.name t')
  write(dir .. '/a.lua', 'one\ntwo\nthree')
  sh(dir, 'git add -A && git commit -q -m init')
  write(dir .. '/a.lua', 'one\nTWO\nthree\nfour')
  return dir
end

-- Runs bin/review-nvim like an agent would. Returns exit code, stdout, stderr.
local function run_cli(dir, args, stdin)
  local cmd = vim.list_extend({ here .. '/bin/review-nvim' }, args)
  local r = vim.system(cmd, { cwd = dir, text = true, stdin = stdin }):wait()
  return r.code, r.stdout, r.stderr
end

local repo2 = mkrepo()

case('cli bin: add prints the new comment, list and export show it', function()
  local code, out = run_cli(repo2, { 'add', '--file', 'a.lua', '--line', '2-3', '--body', 'handle empty input' })
  eq(0, code)
  eq('added #1 a.lua:2-3 (new)\n', out)
  local _, listed = run_cli(repo2, { 'list' })
  eq('#1 a.lua:2-3 (new) [agent]  handle empty input\n', listed)
  local _, exported = run_cli(repo2, { 'export' })
  local data = vim.json.decode(exported)
  eq({ id = 1, file = 'a.lua', side = 'new', start_line = 2, end_line = 3, code = 'TWO\nthree', comment = 'handle empty input', author = 'agent' }, data.comments[1])
end)

case('cli bin: the body can come from stdin, and the author can be named', function()
  local code, out = run_cli(repo2, { 'add', '--file', 'a.lua', '--line', '1', '--author', 'claude' }, 'text from a pipe\nsecond line\n')
  eq(0, code)
  eq('added #2 a.lua:1 (new)\n', out)
  local _, listed = run_cli(repo2, { 'list' })
  assert(listed:find('#2 a.lua:1 (new) [claude]  text from a pipe …', 1, true), listed)
end)

case('cli bin: add --json adds many, and adds none if one is invalid', function()
  local batch = vim.json.encode({
    { file = 'a.lua', line = '3', body = 'first' },
    { file = 'a.lua', line = 4, body = 'second', side = 'new' },
  })
  local code, out = run_cli(repo2, { 'add', '--json' }, batch)
  eq(0, code)
  eq({ { id = 3, file = 'a.lua', side = 'new', start_line = 3, end_line = 3 }, { id = 4, file = 'a.lua', side = 'new', start_line = 4, end_line = 4 } }, vim.json.decode(out).added)

  local bad = vim.json.encode({ { file = 'a.lua', line = 1, body = 'fine' }, { file = 'a.lua', line = 99, body = 'too far' } })
  local code2, _, err = run_cli(repo2, { 'add', '--json' }, bad)
  eq(1, code2)
  assert(err:find('a.lua has 4 lines on the new side, not 99', 1, true), err)
  local _, exported = run_cli(repo2, { 'export' })
  eq(4, #vim.json.decode(exported).comments, 'nothing from the bad batch was saved')
end)

case('cli bin: the old side quotes the base version', function()
  local code, out = run_cli(repo2, { 'add', '--file', 'a.lua', '--line', '2', '--side', 'old', '--body', 'was fine' })
  eq(0, code, out)
  local _, exported = run_cli(repo2, { 'export' })
  local last
  for _, c in ipairs(vim.json.decode(exported).comments) do
    if c.side == 'old' then
      last = c
    end
  end
  eq('two', last.code)
end)

case('cli bin: edit and delete change the comment, with clear errors', function()
  eq('edited #1\n', select(2, run_cli(repo2, { 'edit', '1', '--body', 'rewritten' })))
  assert(select(2, run_cli(repo2, { 'list' })):find('#1 a.lua:2-3 (new) [agent]  rewritten', 1, true))
  eq('deleted #1\n', select(2, run_cli(repo2, { 'delete', '1' })))
  local code, _, err = run_cli(repo2, { 'delete', '1' })
  eq(1, code)
  eq('review-nvim: no comment #1 in the HEAD review\n', err)
end)

case('cli bin: errors use exit codes 1 and 2 and say what to do', function()
  local code, _, err = run_cli(repo2, { 'add', '--file', 'nope.lua', '--line', '1', '--body', 'x' })
  eq(1, code)
  assert(err:find('nope.lua is not changed against HEAD', 1, true), err)
  local code2, _, err2 = run_cli(repo2, { 'add', '--file', 'a.lua', '--body', 'x' })
  eq(2, code2)
  assert(err2:find('needs a line', 1, true), err2)
  local code3 = run_cli(repo2, { 'frobnicate' })
  eq(2, code3)
  local plain = vim.fn.tempname()
  vim.fn.mkdir(plain, 'p')
  local code4, _, err4 = run_cli(plain, { 'list' })
  eq(1, code4)
  eq('review-nvim: not inside a git repository\n', err4)
end)

case('cli bin: --help and sessions work, and two reviews need --base', function()
  local code, out = run_cli(repo2, { '--help' })
  eq(0, code)
  assert(out:find('shared with the review.nvim plugin', 1, true), out)
  assert(select(2, run_cli(repo2, { 'sessions' })):find('HEAD  ', 1, true))
  sh(repo2, 'git branch other')
  eq(0, (run_cli(repo2, { 'add', '--base', 'other', '--file', 'a.lua', '--line', '1', '--body', 'on other' })))
  local code2, _, err = run_cli(repo2, { 'list' })
  eq(1, code2)
  eq('review-nvim: several saved reviews (HEAD, other); pass --base\n', err)
end)

-- review in a real repo -----------------------------------------------

local root = vim.fn.resolve(vim.fn.tempname())
vim.fn.mkdir(root, 'p')
root = vim.fn.resolve(root)
sh(root, 'git init -q && git config user.email t@t && git config user.name t')
write(root .. '/a.lua', 'local lib = require("lib")\nlocal x = 1\nreturn x')
write(root .. '/lib.lua', 'local M = {}\n\nfunction M.helper() end\nreturn M')
sh(root, 'git add -A && git commit -q -m init')
write(root .. '/a.lua', 'local lib = require("lib")\nlocal x = 1\nlib.helper()\nreturn x')
write(root .. '/b.lua', 'return "new file"')
vim.cmd('cd ' .. vim.fn.fnameescape(root))

local review = require('review')
local state = require('review.state')

local function wins_in_tab()
  return vim.api.nvim_tabpage_list_wins(0)
end

case('review: start opens tree, old and new windows in diff mode', function()
  review.start('HEAD')
  local s = state.current
  eq(3, #wins_in_tab())
  eq(true, vim.wo[s.wins.old].diff)
  eq(true, vim.wo[s.wins.new].diff)
  eq({ 'a.lua', 'b.lua' }, vim.tbl_map(function(f)
    return f.path
  end, s.files))
end)

case('review: old and new panes start with the same width, tree keeps its own', function()
  local s = state.current
  local old_w, new_w = vim.api.nvim_win_get_width(s.wins.old), vim.api.nvim_win_get_width(s.wins.new)
  assert(math.abs(old_w - new_w) <= 1, string.format('old=%d new=%d', old_w, new_w))
  eq(34, vim.api.nvim_win_get_width(s.wins.tree))
end)

case('review: Ctrl-Arrow style resizes work on the tree and keep their size across files', function()
  local s = state.current
  local before = vim.api.nvim_win_get_width(s.wins.tree)
  vim.api.nvim_set_current_win(s.wins.tree)
  vim.cmd('vertical resize +6')
  eq(before + 6, vim.api.nvim_win_get_width(s.wins.tree))
  require('review.view').open_file(1)
  eq(before + 6, vim.api.nvim_win_get_width(s.wins.tree), 'width kept after switching file')
  vim.cmd('vertical resize ' .. before)
  vim.api.nvim_set_current_win(s.wins.new)
end)

case('review: opening the file that is already shown keeps all three panes', function()
  local s = state.current
  require('review.view').open_file(s.idx)
  eq(3, #vim.api.nvim_tabpage_list_wins(0))
  eq(true, vim.wo[s.wins.old].diff)
  eq(true, vim.wo[s.wins.new].diff)
end)

case('review: old side shows the base version, new side the working file', function()
  local s = state.current
  eq({ 'local lib = require("lib")', 'local x = 1', 'return x' }, vim.api.nvim_buf_get_lines(s.bufs.old, 0, -1, false))
  eq(root .. '/a.lua', vim.api.nvim_buf_get_name(s.bufs.new))
  eq(4, vim.api.nvim_buf_line_count(s.bufs.new))
end)

case('review: a comment on the new side is exported with its code', function()
  local s = state.current
  vim.api.nvim_set_current_win(s.wins.new)
  review.add_comment(3, 3, 'guard against nil')
  local out = vim.json.decode(review.copy())
  eq({
    id = 1,
    file = 'a.lua',
    side = 'new',
    start_line = 3,
    end_line = 3,
    code = 'lib.helper()',
    comment = 'guard against nil',
  }, out.comments[1])
  eq(out.base, 'HEAD')
  eq(vim.fn.getreg('"'), store.encode(s.store))
end)

case('review: a range comment quotes every line in the range', function()
  vim.api.nvim_set_current_win(state.current.wins.new)
  review.add_comment(1, 2, 'split this')
  local out = vim.json.decode(review.copy())
  eq('local lib = require("lib")\nlocal x = 1', out.comments[1].code)
  eq(2, out.comments[1].end_line)
end)

case('review: commenting on a commented line edits it instead of adding', function()
  vim.api.nvim_set_current_win(state.current.wins.new)
  review.add_comment(3, 3, 'guard against nil, please')
  local out = vim.json.decode(review.copy())
  eq(2, #out.comments)
  eq('guard against nil, please', out.comments[2].comment)
end)

case('review: comments survive stop and a new start', function()
  review.stop()
  eq(1, #vim.api.nvim_list_tabpages())
  review.start('HEAD')
  eq(2, #state.current.store.comments)
end)

case('review: second file opens with its own diff and an empty old side', function()
  require('review.view').open_file(2)
  local s = state.current
  eq({ '' }, vim.api.nvim_buf_get_lines(s.bufs.old, 0, -1, false), 'an added file has an empty old side')
  eq(root .. '/b.lua', vim.api.nvim_buf_get_name(s.bufs.new))
end)

-- LSP jump with an in-process fake server ------------------------------

local function fake_server(target)
  return function()
    local closing = false
    return {
      request = function(method, _, cb)
        if method == 'initialize' then
          cb(nil, { capabilities = { definitionProvider = true, referencesProvider = true } })
        elseif method == 'textDocument/definition' then
          cb(nil, { { uri = vim.uri_from_fname(target), range = { start = { line = 2, character = 9 }, ['end'] = { line = 2, character = 15 } } } })
        else
          cb(nil, nil)
        end
        return true, 1
      end,
      notify = function()
        return true
      end,
      is_closing = function()
        return closing
      end,
      terminate = function()
        closing = true
      end,
    }
  end
end

case('jump: gd leaves the diff for the definition, <C-t> returns', function()
  local view = require('review.view')
  local jump = require('review.jump')
  view.open_file(1)
  local s = state.current
  local review_tab = s.tab
  vim.api.nvim_set_current_win(s.wins.new)
  local client = vim.lsp.start({ name = 'fake', cmd = fake_server(root .. '/lib.lua'), root_dir = root }, { bufnr = s.bufs.new })
  assert(client, 'fake server did not start')
  assert(vim.wait(2000, function()
    return #vim.lsp.get_clients({ bufnr = s.bufs.new }) > 0
  end), 'client never attached')

  vim.api.nvim_win_set_cursor(s.wins.new, { 3, 4 })
  jump.definition()
  assert(vim.wait(2000, function()
    return vim.api.nvim_buf_get_name(0) == root .. '/lib.lua'
  end), 'did not reach lib.lua')
  eq(3, vim.api.nvim_win_get_cursor(0)[1], 'definition line')
  eq(3, #vim.api.nvim_list_tabpages(), 'original + review + walk tab')
  eq(true, vim.wo[s.wins.new].diff, 'diff windows left alone')

  jump.back()
  eq(review_tab, vim.api.nvim_get_current_tabpage())
  eq(s.wins.new, vim.api.nvim_get_current_win())
  eq(3, vim.api.nvim_win_get_cursor(0)[1], 'cursor back where it was')
end)

case('jump: on the old side it explains there is no LSP', function()
  local s = state.current
  vim.api.nvim_set_current_win(s.wins.old)
  local msgs = {}
  local orig = vim.notify
  vim.notify = function(m)
    table.insert(msgs, m)
  end
  require('review.jump').definition()
  vim.notify = orig
  assert(msgs[1] and msgs[1]:find('no LSP client'), vim.inspect(msgs))
end)

case('review: the floating input saves on <A-CR> and cancels on <Esc>', function()
  local s = state.current
  local before = #s.store.comments
  vim.api.nvim_set_current_win(s.wins.new)
  review.add_comment(4, 4)
  local float = vim.api.nvim_get_current_win()
  eq('editor', vim.api.nvim_win_get_config(float).relative)
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'typed', 'two lines' })
  vim.api.nvim_feedkeys(vim.keycode('<A-CR>'), 'x', false)
  eq(before + 1, #s.store.comments)
  eq('typed\ntwo lines', s.store.comments[#s.store.comments].body)
  eq(s.wins.new, vim.api.nvim_get_current_win(), 'focus returns to the diff')

  review.add_comment(4, 4)
  eq('typed\ntwo lines', table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), '\n'), 'edit starts from the old text')
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'never saved' })
  vim.api.nvim_feedkeys(vim.keycode('<Esc>'), 'x', false)
  eq('typed\ntwo lines', s.store.comments[#s.store.comments].body, 'cancel keeps the old text')
end)

local function list_lines()
  return vim.api.nvim_buf_get_lines(state.current.bufs.list, 0, -1, false)
end

local function cursor_on(text)
  for i, l in ipairs(list_lines()) do
    if l:find(text, 1, true) then
      vim.api.nvim_win_set_cursor(0, { i, 0 })
      return
    end
  end
  error('no list line with: ' .. text .. '\n' .. table.concat(list_lines(), '\n'))
end

case('list: one line per comment, with file, lines, side and the first line of text', function()
  local s = state.current
  vim.api.nvim_set_current_win(s.wins.new)
  state.config.list = 'panel'
  review.list_comments()
  eq(s.wins.list, vim.api.nvim_get_current_win(), 'focus moves to the list')
  eq({
    'a.lua:1-2 (new)  split this',
    'a.lua:3 (new)  guard against nil, please',
    'a.lua:4 (new)  typed …',
  }, list_lines())
end)

case('list: <CR> opens the same box as adding, with the saved text, and saves the edit', function()
  local s = state.current
  vim.api.nvim_win_set_cursor(s.wins.new, { 1, 0 })
  cursor_on('a.lua:4')
  vim.api.nvim_feedkeys(vim.keycode('<CR>'), 'x', false)
  eq('editor', vim.api.nvim_win_get_config(0).relative, 'a floating box opened')
  eq('typed\ntwo lines', table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), '\n'), 'box starts with the saved text')
  eq(4, vim.api.nvim_win_get_cursor(s.wins.new)[1], 'diff scrolled to the comment')
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'typed and edited' })
  vim.api.nvim_feedkeys(vim.keycode('<A-CR>'), 'x', false)
  eq('a.lua:4 (new)  typed and edited', list_lines()[3], 'list redrawn')
  eq(s.wins.list, vim.api.nvim_get_current_win(), 'focus stays in the list')
end)

case('list: <Esc> in the box leaves the comment unchanged', function()
  cursor_on('a.lua:3')
  vim.api.nvim_feedkeys(vim.keycode('<CR>'), 'x', false)
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'never saved' })
  vim.api.nvim_feedkeys(vim.keycode('<Esc>'), 'x', false)
  eq('a.lua:3 (new)  guard against nil, please', list_lines()[2])
end)

case('list: d deletes the comment and a new comment shows up without reopening', function()
  local s = state.current
  local before = #s.store.comments
  vim.api.nvim_set_current_win(s.wins.list)
  cursor_on('a.lua:1-2')
  vim.api.nvim_feedkeys('d', 'x', false)
  eq(before - 1, #s.store.comments)
  assert(not table.concat(list_lines(), '\n'):find('a.lua:1-2', 1, true), 'row removed')

  vim.api.nvim_set_current_win(s.wins.new)
  review.add_comment(2, 2, 'fresh note')
  assert(table.concat(list_lines(), '\n'):find('fresh note', 1, true), 'list follows new comments')
end)

case('list: q closes the panel', function()
  local s = state.current
  vim.api.nvim_set_current_win(s.wins.list)
  vim.api.nvim_feedkeys('q', 'x', false)
  eq(nil, s.wins.list)
end)

local snacks_dir = vim.fn.expand('~/.local/share/nvim/lazy/snacks.nvim')
if vim.fn.isdirectory(snacks_dir) == 1 then
  vim.opt.rtp:append(snacks_dir)

  local function wait_picker()
    local p
    assert(vim.wait(3000, function()
      p = require('snacks').picker.get()[1]
      return p and #p:items() > 0
    end, 20), 'picker did not show items')
    return p
  end

  case('snacks: list opens in the snacks picker, one row per comment', function()
    local s = state.current
    state.config.list = 'auto'
    vim.api.nvim_set_current_win(s.wins.new)
    review.list_comments()
    local p = wait_picker()
    local texts = vim.tbl_map(function(i)
      return i.comment.body
    end, p:items())
    eq(#s.store.comments, #texts)
    p:close()
  end)

  case('snacks: confirm opens the add/edit box with the saved text', function()
    local s = state.current
    review.list_comments()
    local p = wait_picker()
    local want = p:current().comment
    p:action('confirm')
    assert(vim.wait(2000, function()
      return vim.api.nvim_win_get_config(0).relative == 'editor'
    end, 20), 'box did not open')
    eq(want.body, table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), '\n'))
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'edited via picker' })
    vim.api.nvim_feedkeys(vim.keycode('<A-CR>'), 'x', false)
    local saved
    for _, c in ipairs(s.store.comments) do
      if c.id == want.id then
        saved = c.body
      end
    end
    eq('edited via picker', saved)
  end)

  case('snacks: the delete action removes the comment and reopens the list', function()
    local s = state.current
    local before = #s.store.comments
    review.list_comments()
    local p = wait_picker()
    p:action('review_delete')
    eq(before - 1, #s.store.comments)
    local p2
    assert(vim.wait(3000, function()
      p2 = require('snacks').picker.get()[1]
      return p2 and #p2:items() == before - 1
    end, 20), 'list did not reopen with one fewer row')
    p2:close()
  end)
end

for _, key in ipairs({ '<C-CR>', '<C-s>' }) do
  case('review: the box also saves on ' .. key, function()
    local s = state.current
    vim.api.nvim_set_current_win(s.wins.new)
    review.add_comment(4, 4)
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'saved with ' .. key })
    vim.api.nvim_feedkeys(vim.keycode(key), 'x', false)
    eq('saved with ' .. key, store.at(s.store, 'a.lua', 'new', 4).body)
  end)
end

local function wait_comment(line, body)
  assert(vim.wait(2000, function()
    local c = store.at(state.current.store, 'a.lua', 'new', line)
    return c and c.body == body
  end, 10), 'comment was not saved: ' .. body)
end

case('review: plain a opens the comment box in insert mode', function()
  local s = state.current
  vim.api.nvim_set_current_win(s.wins.new)
  vim.api.nvim_win_set_cursor(s.wins.new, { 2, 0 })
  vim.api.nvim_feedkeys('a', 'x', false)
  eq('editor', vim.api.nvim_win_get_config(0).relative, 'the box opened')
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'from a' })
  vim.cmd('write')
  wait_comment(2, 'from a')
  eq(s.wins.new, vim.api.nvim_get_current_win(), 'focus back in the diff')
  eq('editor' == vim.api.nvim_win_get_config(0).relative, false)
end)

case(':w in the box saves and closes it', function()
  local s = state.current
  vim.api.nvim_set_current_win(s.wins.new)
  review.add_comment(4, 4)
  eq(store.at(s.store, 'a.lua', 'new', 4).body, table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), '\n'), 'box has the saved text')
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'saved by :w' })
  vim.cmd('write')
  wait_comment(4, 'saved by :w')
  eq(false, vim.bo.modified)
end)

case(':wq in the box saves and leaves the diff windows alone', function()
  local s = state.current
  local wins = #vim.api.nvim_tabpage_list_wins(0)
  vim.api.nvim_set_current_win(s.wins.new)
  review.add_comment(4, 4)
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'saved by wq' })
  vim.cmd('wq')
  wait_comment(4, 'saved by wq')
  vim.wait(100)
  eq(wins, #vim.api.nvim_tabpage_list_wins(0), 'no extra window closed')
  eq(s.wins.new, vim.api.nvim_get_current_win())
end)

case(':q on an untouched box cancels without saving', function()
  local s = state.current
  vim.api.nvim_set_current_win(s.wins.new)
  review.add_comment(4, 4)
  vim.cmd('quit')
  eq('saved by wq', store.at(s.store, 'a.lua', 'new', 4).body)
  eq(s.wins.new, vim.api.nvim_get_current_win())
end)

case('review: a on a visual selection comments the whole range', function()
  local s = state.current
  vim.api.nvim_set_current_win(s.wins.new)
  vim.api.nvim_win_set_cursor(s.wins.new, { 1, 0 })
  vim.api.nvim_feedkeys(vim.keycode('Vj'), 'x', false)
  vim.api.nvim_feedkeys('a', 'x', false)
  eq('editor', vim.api.nvim_win_get_config(0).relative, 'the box opened')
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'range via a' })
  vim.cmd('write')
  assert(vim.wait(2000, function()
    local c = store.at(s.store, 'a.lua', 'new', 1)
    return c and c.body == 'range via a'
  end, 10), 'range comment not saved')
  local c = store.at(s.store, 'a.lua', 'new', 1)
  eq({ 1, 2 }, { c.start_line, c.end_line })
  eq('local lib = require("lib")\nlocal x = 1', c.code)
end)

case('review: a selection made upwards gives the same range', function()
  local s = state.current
  vim.api.nvim_set_current_win(s.wins.new)
  vim.api.nvim_win_set_cursor(s.wins.new, { 3, 0 })
  vim.api.nvim_feedkeys(vim.keycode('Vk'), 'x', false)
  vim.api.nvim_feedkeys('a', 'x', false)
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'upward' })
  vim.cmd('write')
  assert(vim.wait(2000, function()
    local c = store.at(s.store, 'a.lua', 'new', 2)
    return c and c.body == 'upward'
  end, 10), 'upward range not saved')
end)

local function box_height()
  return vim.api.nvim_win_get_height(0)
end

local function lines_of(n, text)
  local out = {}
  for i = 1, n do
    out[i] = (text or 'line ') .. i
  end
  return out
end

local function wait_height(want, msg)
  assert(vim.wait(2000, function()
    return box_height() == want
  end, 10), string.format('%s: want height %d, got %d', msg, want, box_height()))
end

case('box: grows with the text, caps at box_max_lines, shrinks back', function()
  local s = state.current
  vim.api.nvim_set_current_win(s.wins.new)
  state.config.box_min_lines = 4
  state.config.box_max_lines = 12
  review.add_comment(2, 2)
  local box = vim.api.nvim_get_current_win()
  wait_height(4, 'starts at the minimum')

  vim.api.nvim_buf_set_lines(0, 0, -1, false, lines_of(9))
  wait_height(9, 'grows to fit 9 lines')

  vim.api.nvim_buf_set_lines(0, 0, -1, false, lines_of(40))
  wait_height(12, 'stops at the maximum')
  eq(true, vim.api.nvim_win_is_valid(box))

  vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'short' })
  wait_height(4, 'shrinks back to the minimum')
  vim.api.nvim_feedkeys(vim.keycode('<Esc>'), 'x', false)
end)

case('box: a long line that wraps counts as several lines', function()
  local s = state.current
  vim.api.nvim_set_current_win(s.wins.new)
  review.add_comment(2, 2)
  local width = vim.api.nvim_win_get_width(0)
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { string.rep('x', width * 6 + 1) })
  wait_height(7, 'one line wrapped onto 7 rows')
  vim.api.nvim_feedkeys(vim.keycode('<Esc>'), 'x', false)
end)

case('box: stays centered while it grows', function()
  local s = state.current
  vim.api.nvim_set_current_win(s.wins.new)
  review.add_comment(2, 2)
  vim.api.nvim_buf_set_lines(0, 0, -1, false, lines_of(10))
  wait_height(10, 'grown')
  local cfg = vim.api.nvim_win_get_config(0)
  eq(math.floor((vim.o.lines - 10) / 2), cfg.row)
  vim.api.nvim_feedkeys(vim.keycode('<Esc>'), 'x', false)
end)

case('resize: Ctrl+Shift+h/l change width, in the tree, diff panes and panel', function()
  local s = state.current
  for _, name in ipairs({ 'tree', 'old', 'new' }) do
    local win = s.wins[name]
    vim.api.nvim_set_current_win(win)
    local before = vim.api.nvim_win_get_width(win)
    vim.api.nvim_feedkeys(vim.keycode('<C-S-l>'), 'x', false)
    eq(before + 2, vim.api.nvim_win_get_width(win), name .. ' wider with <C-S-l>')
    vim.api.nvim_feedkeys(vim.keycode('<C-S-h>'), 'x', false)
    eq(before, vim.api.nvim_win_get_width(win), name .. ' narrower with <C-S-h>')
  end
end)

case('resize: Ctrl+Shift+k/j change height of the comments panel', function()
  local s = state.current
  state.config.list = 'panel'
  vim.api.nvim_set_current_win(s.wins.new)
  review.list_comments()
  local win = s.wins.list
  local before = vim.api.nvim_win_get_height(win)
  vim.api.nvim_feedkeys(vim.keycode('<C-S-k>'), 'x', false)
  eq(before + 2, vim.api.nvim_win_get_height(win), 'taller with <C-S-k>')
  vim.api.nvim_feedkeys(vim.keycode('<C-S-j>'), 'x', false)
  eq(before, vim.api.nvim_win_get_height(win), 'shorter with <C-S-j>')
  vim.api.nvim_feedkeys('q', 'x', false)
end)

case('resize: resize_step sets how far one key press moves', function()
  local s = state.current
  review.stop()
  state.config.resize_step = 5
  review.start('HEAD')
  s = state.current
  vim.api.nvim_set_current_win(s.wins.new)
  local before = vim.api.nvim_win_get_width(s.wins.new)
  vim.api.nvim_feedkeys(vim.keycode('<C-S-l>'), 'x', false)
  eq(before + 5, vim.api.nvim_win_get_width(s.wins.new))
  state.config.resize_step = 2
end)

-- live sync with the CLI --------------------------------------------------

local function cli_here(args, stdin)
  return run_cli(root, args, stdin)
end

local function wait_for(fn, msg)
  assert(vim.wait(3000, fn, 20), msg)
end

case('sync: a comment added by the CLI shows up in the open review', function()
  local s = state.current
  vim.api.nvim_set_current_win(s.wins.new)
  local before = #s.store.comments
  local code, out = cli_here({ 'add', '--file', 'a.lua', '--line', '2', '--author', 'claude', '--body', 'from the agent' })
  eq(0, code, out)
  wait_for(function()
    return #state.current.store.comments == before + 1
  end, 'plugin did not pick up the CLI comment')
  local c = state.current.store.comments[#state.current.store.comments]
  eq({ 'claude', 'from the agent' }, { c.author, c.body })
  local marks = vim.api.nvim_buf_get_extmarks(s.bufs.new, vim.api.nvim_create_namespace('review'), 0, -1, { details = true })
  local drawn = {}
  for _, m in ipairs(marks) do
    for _, vl in ipairs(m[4].virt_lines or {}) do
      table.insert(drawn, vl[1][1])
    end
  end
  assert(vim.tbl_contains(drawn, '  ▍ [claude] from the agent'), vim.inspect(drawn))
end)

case('sync: the agent comment appears in the comment list with its author', function()
  local s = state.current
  state.config.list = 'panel'
  review.list_comments()
  local text = table.concat(vim.api.nvim_buf_get_lines(s.bufs.list, 0, -1, false), '\n')
  assert(text:find('a.lua:2 (new)  [claude] from the agent', 1, true), text)
  cli_here({ 'add', '--file', 'a.lua', '--line', '4', '--body', 'while the list is open' })
  wait_for(function()
    return table.concat(vim.api.nvim_buf_get_lines(s.bufs.list, 0, -1, false), '\n'):find('while the list is open', 1, true)
  end, 'open list did not refresh')
  vim.api.nvim_set_current_win(s.wins.list)
  vim.api.nvim_feedkeys('q', 'x', false)
end)

case('sync: a human edit of an agent comment is saved and keeps the author', function()
  local s = state.current
  local target
  for _, c in ipairs(s.store.comments) do
    if c.author == 'claude' then
      target = c
    end
  end
  require('review.view').edit_comment(target.id)
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'edited by me' })
  vim.cmd('write')
  wait_for(function()
    return store.find(state.current.store, target.id).body == 'edited by me'
  end, 'edit not applied')
  local _, out = cli_here({ 'list' })
  assert(out:find('[claude]  edited by me', 1, true), out)
end)

case('sync: a CLI delete removes the comment from the open review', function()
  local s = state.current
  local target
  for _, c in ipairs(s.store.comments) do
    if c.author == 'claude' then
      target = c
    end
  end
  cli_here({ 'delete', tostring(target.id) })
  wait_for(function()
    return store.find(state.current.store, target.id) == nil
  end, 'plugin still has the deleted comment')
end)

case('sync: a human save right after a CLI add does not lose the agent comment', function()
  local s = state.current
  vim.api.nvim_set_current_win(s.wins.new)
  local code, out = cli_here({ 'add', '--file', 'a.lua', '--line', '1', '--author', 'claude', '--body', 'agent first' })
  eq(0, code, out)
  review.add_comment(2, 2, 'human right after') -- no wait: the file watcher may not have run
  local bodies = vim.tbl_map(function(c)
    return c.body
  end, state.current.store.comments)
  assert(vim.tbl_contains(bodies, 'agent first'), 'lost the agent comment: ' .. vim.inspect(bodies))
  assert(vim.tbl_contains(bodies, 'human right after'), vim.inspect(bodies))
  local _, exported = cli_here({ 'export' })
  local on_disk = vim.tbl_map(function(c)
    return c.comment
  end, vim.json.decode(exported).comments)
  assert(vim.tbl_contains(on_disk, 'agent first') and vim.tbl_contains(on_disk, 'human right after'), vim.inspect(on_disk))
end)

case('review: stop removes the keymaps it added', function()
  local s = state.current
  local buf = s.bufs.new
  review.stop()
  local leftover = vim.tbl_filter(function(m)
    return (m.desc or ''):find('^review:')
  end, vim.api.nvim_buf_get_keymap(buf, 'n'))
  eq(0, #leftover)
  eq(nil, state.current)
end)

io.stdout:write(failures == 0 and 'all passed\n' or (failures .. ' failed\n'))
vim.cmd(failures == 0 and 'qa!' or 'cq!')
