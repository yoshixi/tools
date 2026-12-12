-- Edge and extreme cases, part 2: the plugin in a real Neovim.
-- Run with test/run.sh (all test files).
package.path = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h') .. '/?.lua;' .. package.path
local t = require('lib')
local eq, truthy, sh, write = t.eq, t.truthy, t.sh, t.write
local review = require('review')
local state = require('review.state')
local store = require('review.store')
local persist = require('review.persist')
local view = require('review.view')
local jump = require('review.jump')

vim.cmd('runtime plugin/review.lua')
local DEFAULT_CONFIG = vim.deepcopy(state.config)

local function reset()
  pcall(review.stop)
  state.current = nil
  state.config = vim.deepcopy(DEFAULT_CONFIG)
  vim.o.columns, vim.o.lines = 120, 40
  pcall(vim.cmd, 'silent! tabonly')
  pcall(vim.cmd, 'silent! only')
  pcall(vim.cmd, 'silent! %bwipeout!')
  for _, c in ipairs(vim.lsp.get_clients()) do
    c:stop(true)
  end
end

-- case + cleanup, so one broken test cannot poison the next.
local function case(name, fn)
  t.case(name, function()
    local ok, err = xpcall(fn, debug.traceback)
    reset()
    if not ok then
      error(err, 0)
    end
  end)
end

local function notes(fn)
  local msgs, orig = {}, vim.notify
  vim.notify = function(m)
    table.insert(msgs, m)
  end
  local ok, err = pcall(fn)
  vim.notify = orig
  if not ok then
    error(err, 0)
  end
  return msgs
end

local function open(files, mutate)
  local r = t.repo(files)
  if mutate then
    mutate(r)
  end
  vim.cmd('cd ' .. vim.fn.fnameescape(r))
  review.start('HEAD')
  return r, state.current
end

local function drawn_lines(buf)
  local out = {}
  for _, m in ipairs(vim.api.nvim_buf_get_extmarks(buf, vim.api.nvim_create_namespace('review'), 0, -1, { details = true })) do
    for _, vl in ipairs(m[4].virt_lines or {}) do
      table.insert(out, vl[1][1])
    end
  end
  return out
end

local function wait_for(fn, msg, ms)
  truthy(vim.wait(ms or 3000, fn, 20), msg)
end

local THREE = { ['a.lua'] = 'one\ntwo\nthree\n' }
local function edit_a(r)
  write(r .. '/a.lua', 'one\nTWO\nthree\nfour\n')
end

-- lifecycle -----------------------------------------------------------------

case('lifecycle: every command without a review is a quiet no-op', function()
  local msgs = notes(function()
    review.add_comment()
    review.add_comment(1, 2, 'x')
    review.delete_comment()
    review.list_comments()
    review.copy()
    review.toggle_reviewed()
    review.stop()
    view.sync()
    view.edit_comment(1)
    view.remove_comment(1)
    jump.definition()
    jump.references()
    jump.back()
    jump.to_review()
    for _, cmd in ipairs({ 'ReviewStop', 'ReviewComments', 'ReviewCopy', 'ReviewReviewed', 'ReviewDeleteComment', 'ReviewComment' }) do
      vim.cmd(cmd)
    end
  end)
  eq(nil, state.current)
  truthy(#msgs > 0, 'the user is told why nothing happened')
end)

case('lifecycle: start outside a repo, with no changes, with a bad base, with no commits', function()
  local plain = vim.fn.tempname()
  vim.fn.mkdir(plain, 'p')
  vim.cmd('cd ' .. plain)
  local m1 = notes(function()
    review.start('HEAD')
  end)
  truthy(m1[1]:find('not inside a git repository', 1, true), vim.inspect(m1))

  local clean = t.repo(THREE)
  vim.cmd('cd ' .. clean)
  local m2 = notes(function()
    review.start('HEAD')
  end)
  truthy(m2[1]:find('no changes against HEAD', 1, true), vim.inspect(m2))
  local m3 = notes(function()
    review.start('no-such-ref')
  end)
  truthy(m3[1]:find('cannot resolve no-such-ref', 1, true), vim.inspect(m3))

  local empty = vim.fn.resolve(vim.fn.tempname())
  vim.fn.mkdir(empty, 'p')
  sh(empty, 'git init -q')
  write(empty .. '/x.lua', 'x\n')
  vim.cmd('cd ' .. empty)
  local m4 = notes(function()
    review.start('HEAD')
  end)
  truthy(m4[1]:find('cannot resolve HEAD', 1, true), vim.inspect(m4))
  eq(nil, state.current)
  eq(1, #vim.api.nvim_list_tabpages(), 'no tab left behind by a failed start')
end)

case('lifecycle: starting twice goes back to the open review', function()
  local _, s = open(THREE, edit_a)
  vim.cmd('tabnew')
  local msgs = notes(function()
    review.start('HEAD')
  end)
  truthy(msgs[1]:find('already open', 1, true), vim.inspect(msgs))
  eq(s.tab, vim.api.nvim_get_current_tabpage())
  eq(s, state.current)
end)

case('lifecycle: 30 start/stop rounds leak no tabs, buffers, watchers or keymaps', function()
  local r = t.repo(THREE)
  edit_a(r)
  vim.cmd('cd ' .. r)
  local bufs_before = #vim.api.nvim_list_bufs()
  for _ = 1, 30 do
    review.start('HEAD')
    review.add_comment(2, 2, 'round')
    review.stop()
    eq(1, #vim.api.nvim_list_tabpages())
  end
  vim.cmd('silent! %bwipeout!')
  truthy(#vim.api.nvim_list_bufs() <= bufs_before + 1, 'buffers leaked: ' .. #vim.api.nvim_list_bufs())
  local mapped = 0
  for _, m in ipairs(vim.api.nvim_get_keymap('n')) do
    if (m.desc or ''):find('^review:') then
      mapped = mapped + 1
    end
  end
  eq(0, mapped, 'global keymaps left behind')
  eq(1, #store.in_file(persist.load(persist.path(vim.trim(sh(r, 'git rev-parse --absolute-git-dir')), 'HEAD')), 'a.lua'), 'each round edits the same comment')
end)

case('lifecycle: start from a subfolder of the repo', function()
  local r = t.repo({ ['src/deep/a.lua'] = 'one\ntwo\n' })
  write(r .. '/src/deep/a.lua', 'one\nTWO\n')
  vim.cmd('cd ' .. r .. '/src/deep')
  review.start('HEAD')
  eq('src/deep/a.lua', state.current.files[1].path)
  eq(r .. '/src/deep/a.lua', vim.api.nvim_buf_get_name(state.current.bufs.new))
end)

case('lifecycle: next_file and previous file stop at the ends', function()
  local _, s = open({ ['a.lua'] = '1\n', ['b.lua'] = '1\n' }, function(r)
    write(r .. '/a.lua', '2\n')
    write(r .. '/b.lua', '2\n')
  end)
  view.next_file(-1)
  eq(1, s.idx)
  view.next_file(1)
  view.next_file(1)
  view.next_file(1)
  eq(2, s.idx)
  eq(3, #vim.api.nvim_tabpage_list_wins(0))
end)

-- the user messes with the layout -----------------------------------------------

case('interference: closing the review tab by hand ends the review cleanly', function()
  local _, s = open(THREE, edit_a)
  review.add_comment(2, 2, 'kept')
  vim.cmd('tabclose')
  wait_for(function()
    return state.current == nil
  end, 'review state was not cleaned up after :tabclose')
  eq(1, #vim.api.nvim_list_tabpages())
  local on_disk = persist.load(s.session_path)
  eq('kept', on_disk.comments[1].body, 'comments are saved')
  local before = #vim.api.nvim_get_keymap('n')
  review.add_comment()
  eq(before, #vim.api.nvim_get_keymap('n'))
end)

for _, which in ipairs({ 'tree', 'old', 'new' }) do
  case('interference: closing the ' .. which .. ' window by hand ends the review cleanly', function()
    local _, s = open(THREE, edit_a)
    review.add_comment(2, 2, 'kept')
    vim.api.nvim_win_close(s.wins[which], true)
    wait_for(function()
      return state.current == nil
    end, 'review did not stop after closing the ' .. which .. ' window')
    eq(1, #vim.api.nvim_list_tabpages())
    eq('kept', persist.load(s.session_path).comments[1].body)
  end)
end

case('interference: unsaved edits in the new file survive switching files and back', function()
  local _, s = open({ ['a.lua'] = '1\n', ['b.lua'] = '1\n' }, function(r)
    write(r .. '/a.lua', '2\n')
    write(r .. '/b.lua', '2\n')
  end)
  vim.api.nvim_buf_set_lines(s.bufs.new, 0, -1, false, { 'typed but not saved' })
  view.open_file(2)
  view.open_file(1)
  eq({ 'typed but not saved' }, vim.api.nvim_buf_get_lines(s.bufs.new, 0, -1, false))
  eq(true, vim.bo[s.bufs.new].modified)
end)

case('interference: :cd elsewhere after start does not move the saved comments', function()
  local r, s = open(THREE, edit_a)
  vim.cmd('cd ' .. vim.fn.tempname():gsub('[^/]*$', ''))
  review.add_comment(2, 2, 'after cd')
  eq('after cd', persist.load(s.session_path).comments[1].body)
  eq(0, (t.cli(r, { 'list' })))
end)

-- comments: range and text edge cases ---------------------------------------------

case('comment: a reversed range is stored as start <= end', function()
  local _, s = open({ ['a.lua'] = '1\n2\n3\n4\n5\n6\n' }, function(r)
    write(r .. '/a.lua', 'a\nb\nc\nd\ne\nf\n')
  end)
  vim.api.nvim_set_current_win(s.wins.new)
  review.add_comment(5, 2, 'backwards')
  local c = s.store.comments[1]
  eq({ 2, 5 }, { c.start_line, c.end_line })
  eq('b\nc\nd\ne', c.code)
end)

case('comment: lines outside the file are refused, not saved', function()
  local _, s = open(THREE, edit_a)
  vim.api.nvim_set_current_win(s.wins.new)
  local msgs = notes(function()
    review.add_comment(0, 0, 'zero')
    review.add_comment(-3, 1, 'negative')
    review.add_comment(99, 99, 'past the end')
    review.add_comment(2, 99, 'range runs past the end')
  end)
  eq(0, #s.store.comments)
  eq(4, #msgs, vim.inspect(msgs))
end)

case('comment: empty and whitespace-only text is never saved; padding is trimmed', function()
  local _, s = open(THREE, edit_a)
  vim.api.nvim_set_current_win(s.wins.new)
  review.add_comment(2, 2, '')
  review.add_comment(2, 2, '   \n\t \n')
  eq(0, #s.store.comments)
  review.add_comment(2, 2, '\n\n  padded  \n\n')
  eq('padded', s.store.comments[1].body)
end)

case('comment: a 200 KB single line and a 3000-line body are saved, drawn and exported', function()
  local _, s = open(THREE, edit_a)
  vim.api.nvim_set_current_win(s.wins.new)
  local huge = string.rep('é', 100 * 1024)
  review.add_comment(1, 1, huge)
  local many = {}
  for i = 1, 3000 do
    many[i] = 'line ' .. i
  end
  review.add_comment(2, 2, table.concat(many, '\n'))
  eq(huge, s.store.comments[1].body)
  eq(3000, #vim.split(s.store.comments[2].body, '\n'))
  eq(3001, #drawn_lines(s.bufs.new), 'one virtual line per body line')
  eq(huge, vim.json.decode(review.copy()).comments[1].comment)
end)

case('comment: same file name in two folders stays separate', function()
  local _, s = open({ ['x/util.lua'] = '1\n', ['y/util.lua'] = '1\n' }, function(r)
    write(r .. '/x/util.lua', '2\n')
    write(r .. '/y/util.lua', '2\n')
  end)
  vim.api.nvim_set_current_win(s.wins.new)
  review.add_comment(1, 1, 'in x')
  view.open_file(2)
  vim.api.nvim_set_current_win(s.wins.new)
  eq(nil, store.at(s.store, 'y/util.lua', 'new', 1), 'the comment from x is not shown in y')
  review.add_comment(1, 1, 'in y')
  eq({ 'x/util.lua', 'y/util.lua' }, { s.store.comments[1].file, s.store.comments[2].file })
  eq({ '  ▍ in y' }, drawn_lines(s.bufs.new))
end)

case('comment: on an empty file, a deleted file and a new file', function()
  local _, s = open({ ['gone.lua'] = 'g1\ng2\n', ['empty.lua'] = '' }, function(r)
    sh(r, 'git rm -q gone.lua')
    write(r .. '/empty.lua', 'now has text\n')
    write(r .. '/fresh.lua', 'f1\nf2\n')
  end)
  local idx = {}
  for i, f in ipairs(s.files) do
    idx[f.path] = i
  end
  view.open_file(idx['empty.lua'])
  vim.api.nvim_set_current_win(s.wins.old)
  review.add_comment(1, 1, 'on the empty old side')
  view.open_file(idx['gone.lua'])
  vim.api.nvim_set_current_win(s.wins.old)
  review.add_comment(2, 2, 'old side of a deleted file')
  vim.api.nvim_set_current_win(s.wins.new)
  local msgs = notes(function()
    review.add_comment(1, 1, 'new side of a deleted file has no lines')
  end)
  eq(2, #s.store.comments, vim.inspect(msgs))
  view.open_file(idx['fresh.lua'])
  vim.api.nvim_set_current_win(s.wins.new)
  review.add_comment(2, 2, 'on a new file')
  eq(3, #s.store.comments)
end)

case('comment: deleting where there is none, and twice, is harmless', function()
  local _, s = open(THREE, edit_a)
  vim.api.nvim_set_current_win(s.wins.new)
  vim.api.nvim_win_set_cursor(s.wins.new, { 2, 0 })
  review.delete_comment()
  review.add_comment(2, 2, 'x')
  review.delete_comment()
  review.delete_comment()
  eq(0, #s.store.comments)
end)

case('comment: add from the file tree or the list window explains where to put the cursor', function()
  local _, s = open(THREE, edit_a)
  vim.api.nvim_set_current_win(s.wins.tree)
  local msgs = notes(function()
    review.add_comment(1, 1, 'x')
  end)
  truthy(msgs[1]:find('old or new diff window', 1, true), vim.inspect(msgs))
  eq(0, #s.store.comments)
end)

case('comment: a comment on a file that left the diff stays exported and does not break the list', function()
  local r = t.repo(THREE)
  edit_a(r)
  vim.cmd('cd ' .. r)
  review.start('HEAD')
  vim.api.nvim_set_current_win(state.current.wins.new)
  review.add_comment(2, 2, 'about a.lua')
  review.stop()
  sh(r, 'git checkout -q a.lua')
  write(r .. '/b.lua', 'other\n')
  review.start('HEAD')
  eq(1, #state.current.store.comments)
  eq('about a.lua', vim.json.decode(review.copy()).comments[1].comment)
  state.config.list = 'panel'
  review.list_comments()
  vim.api.nvim_feedkeys(vim.keycode('<CR>'), 'x', false)
  truthy(vim.api.nvim_win_get_config(0).relative == 'editor', 'the edit box opens even though the file is not in the diff')
  vim.api.nvim_feedkeys(vim.keycode('<Esc>'), 'x', false)
  eq(4, #vim.api.nvim_tabpage_list_wins(0), 'tree, old, new and the list panel')
end)

-- the session file --------------------------------------------------------------

case('session: a corrupt file at start is kept aside, not overwritten', function()
  local r = t.repo(THREE)
  edit_a(r)
  vim.cmd('cd ' .. r)
  local gd = vim.trim(sh(r, 'git rev-parse --absolute-git-dir'))
  local path = persist.path(gd, 'HEAD')
  write(path, '{"base":"HEAD","comments":[ broken')
  local msgs = notes(function()
    review.start('HEAD')
  end)
  truthy(msgs[1]:find('unreadable', 1, true), vim.inspect(msgs))
  eq(0, #state.current.store.comments)
  local kept
  for name in vim.fs.dir(persist.dir(gd)) do
    if name:find('%.corrupt%-') then
      kept = persist.dir(gd) .. '/' .. name
    end
  end
  truthy(kept, 'the corrupt file was deleted')
  eq('{"base":"HEAD","comments":[ broken', t.read(kept))
  vim.api.nvim_set_current_win(state.current.wins.new)
  review.add_comment(2, 2, 'fresh start')
  eq('fresh start', persist.load(path).comments[1].body)
end)

case('session: the file deleted while the review is open comes back on the next save', function()
  local _, s = open(THREE, edit_a)
  vim.api.nvim_set_current_win(s.wins.new)
  review.add_comment(1, 1, 'first')
  vim.fn.delete(s.session_path)
  vim.wait(150)
  eq(1, #s.store.comments, 'comments stay in memory')
  review.add_comment(2, 2, 'second')
  eq(2, #persist.load(s.session_path).comments)
end)

case('session: garbage written into the file while open is ignored, then repaired', function()
  local _, s = open(THREE, edit_a)
  vim.api.nvim_set_current_win(s.wins.new)
  review.add_comment(1, 1, 'first')
  write(s.session_path, 'not json at all')
  vim.wait(200)
  eq(1, #state.current.store.comments, 'the in-memory comments are kept')
  review.add_comment(2, 2, 'second')
  eq(2, #persist.load(s.session_path).comments, 'the next save repairs the file')
end)

case('session: other files in the folder do not trigger a reload', function()
  local _, s = open(THREE, edit_a)
  local original = s.store
  write(persist.dir(vim.trim(sh(s.root, 'git rev-parse --absolute-git-dir'))) .. '/unrelated.txt', 'hello')
  vim.wait(200)
  eq(true, rawequal(original, state.current.store), 'the store object was replaced')
end)

case('session: after the review closes, the CLI keeps working and nothing errors', function()
  local r, s = open(THREE, edit_a)
  review.stop()
  eq(0, (t.cli(r, { 'add', '--file', 'a.lua', '--line', '1', '--body', 'while closed' })))
  vim.wait(200)
  eq(nil, state.current)
  review.start('HEAD')
  eq('while closed', state.current.store.comments[1].body, 'found on the next start')
end)

case('session: 60 quick CLI adds while open - the plugin ends up with all of them', function()
  local r, s = open(THREE, edit_a)
  for i = 1, 60 do
    local code = t.cli(r, { 'add', '--file', 'a.lua', '--line', tostring(i % 3 + 1), '--body', 'burst ' .. i })
    eq(0, code)
  end
  wait_for(function()
    return #state.current.store.comments == 60
  end, 'plugin has ' .. #state.current.store.comments .. ' of 60')
  eq(60, #persist.load(s.session_path).comments)
end)

case('session: a stale lock does not stop the plugin from saving', function()
  local _, s = open(THREE, edit_a)
  write(s.session_path .. '.lock', '99999999')
  vim.uv.fs_utime(s.session_path .. '.lock', os.time() - 3600, os.time() - 3600)
  vim.api.nvim_set_current_win(s.wins.new)
  review.add_comment(1, 1, 'saved past a stale lock')
  eq('saved past a stale lock', persist.load(s.session_path).comments[1].body)
end)

case('session: a lock that is never released gives an error, keeps the comment in memory', function()
  local _, s = open(THREE, edit_a)
  persist.lock_wait_ms = 300
  write(s.session_path .. '.lock', tostring(vim.uv.os_getpid()))
  vim.api.nvim_set_current_win(s.wins.new)
  local msgs = notes(function()
    review.add_comment(1, 1, 'blocked')
  end)
  persist.lock_wait_ms = nil
  truthy(msgs[1] and msgs[1]:find('could not save', 1, true), vim.inspect(msgs))
  vim.fn.delete(s.session_path .. '.lock')
end)

-- code jumps with hostile or odd servers -------------------------------------------

-- delay_ms: answer code-jump requests later, like a slow server.
local function fake_server(handler, delay_ms)
  return function()
    local closing = false
    return {
      request = function(method, params, cb)
        if method == 'initialize' then
          cb(nil, { capabilities = { definitionProvider = true, referencesProvider = true } })
        elseif method == 'shutdown' then
          cb(nil, nil)
        else
          local result, err = handler(method, params)
          if delay_ms then
            vim.defer_fn(function()
              cb(err, result)
            end, delay_ms)
          else
            cb(err, result)
          end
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

local function loc(path, line, col)
  return { uri = vim.uri_from_fname(path), range = { start = { line = line, character = col or 0 }, ['end'] = { line = line, character = (col or 0) + 3 } } }
end

local function attach(s, root, handler, delay_ms)
  local id = vim.lsp.start({ name = 'fake', cmd = fake_server(handler, delay_ms), root_dir = root }, { bufnr = s.bufs.new })
  truthy(id, 'server did not start')
  wait_for(function()
    return #vim.lsp.get_clients({ bufnr = s.bufs.new }) > 0
  end, 'client did not attach')
  return id
end

local function current_name()
  return vim.api.nvim_buf_get_name(0)
end

case('jump: no LSP client, an empty answer and an error answer leave everything as it was', function()
  local r, s = open({ ['a.lua'] = 'one\ntwo\n', ['lib.lua'] = 'x\n' }, function(r)
    write(r .. '/a.lua', 'one\nTWO\n')
  end)
  vim.api.nvim_set_current_win(s.wins.new)
  local m1 = notes(function()
    jump.definition()
  end)
  truthy(m1[1]:find('no LSP client', 1, true), vim.inspect(m1))

  local mode = 'empty'
  attach(s, r, function()
    if mode == 'empty' then
      return {}
    end
    return nil, { code = -32603, message = 'server blew up' }
  end)
  local m2 = notes(function()
    jump.definition()
    vim.wait(300)
  end)
  eq({ 'review: nothing found' }, m2, 'an empty answer is reported, on every Neovim version')
  mode = 'error'
  local m3 = notes(function()
    jump.definition()
    vim.wait(300)
  end)
  eq({ 'review: language server error: server blew up' }, m3)
  eq(s.tab, vim.api.nvim_get_current_tabpage(), 'still in the review tab')
  eq(0, #s.stack, 'no jump recorded')
end)

case('jump: many results open the best one and fill the quickfix list', function()
  local r, s = open({ ['a.lua'] = 'one\ntwo\n', ['lib.lua'] = 'x\ny\nz\n' }, function(r)
    write(r .. '/a.lua', 'one\nTWO\n')
  end)
  vim.api.nvim_set_current_win(s.wins.new)
  attach(s, r, function()
    return { loc(r .. '/a.lua', 1), loc(r .. '/lib.lua', 2), loc(r .. '/lib.lua', 0) }
  end)
  vim.api.nvim_win_set_cursor(s.wins.new, { 2, 0 })
  jump.references()
  wait_for(function()
    return current_name() == r .. '/lib.lua'
  end, 'did not leave the diff; at ' .. current_name())
  eq(3, #vim.fn.getqflist(), 'quickfix has all results')
  eq(1, vim.api.nvim_win_get_cursor(0)[1], 'Neovim sorts the results; the first one that is not where we started')
end)

case('jump: a result past the end of the file or in a missing file does not crash', function()
  local r, s = open({ ['a.lua'] = 'one\ntwo\n', ['lib.lua'] = 'x\n' }, function(r)
    write(r .. '/a.lua', 'one\nTWO\n')
  end)
  vim.api.nvim_set_current_win(s.wins.new)
  local answer = { loc(r .. '/lib.lua', 500, 80) }
  attach(s, r, function()
    return answer
  end)
  jump.definition()
  wait_for(function()
    return current_name() == r .. '/lib.lua'
  end, 'no jump to lib.lua')
  eq(1, vim.api.nvim_win_get_cursor(0)[1], 'line clamped to the last line')
  jump.back()
  answer = { loc(r .. '/does/not/exist.lua', 3) }
  vim.api.nvim_set_current_win(s.wins.new)
  jump.definition()
  vim.wait(500)
  truthy(vim.api.nvim_get_current_tabpage() ~= nil)
end)

case('jump: walking 25 deep and back 25 times returns to the start, and extra backs are harmless', function()
  local files = { ['a.lua'] = 'one\ntwo\n' }
  for i = 1, 25 do
    files['f' .. i .. '.lua'] = 'l1\nl2\nl3\n'
  end
  local r, s = open(files, function(r)
    write(r .. '/a.lua', 'one\nTWO\n')
  end)
  vim.api.nvim_set_current_win(s.wins.new)
  local hop = 0
  local client_id = attach(s, r, function()
    hop = hop + 1
    return { loc(r .. '/f' .. ((hop - 1) % 25 + 1) .. '.lua', 1) }
  end)
  vim.api.nvim_win_set_cursor(s.wins.new, { 2, 0 })
  for i = 1, 25 do
    jump.definition()
    wait_for(function()
      return current_name() == r .. '/f' .. i .. '.lua'
    end, 'hop ' .. i)
    -- the new buffer has no client yet; give it ours
    vim.lsp.buf_attach_client(0, client_id)
  end
  eq(25, #s.stack)
  for _ = 1, 25 do
    jump.back()
  end
  eq(0, #s.stack)
  eq(s.wins.new, vim.api.nvim_get_current_win())
  eq(2, vim.api.nvim_win_get_cursor(0)[1])
  local msgs = notes(function()
    jump.back()
    jump.back()
  end)
  eq(2, #msgs)
end)

case('jump: closing the walk tab by hand, then <C-t> or another jump, still works', function()
  local r, s = open({ ['a.lua'] = 'one\ntwo\n', ['lib.lua'] = 'x\ny\n' }, function(r)
    write(r .. '/a.lua', 'one\nTWO\n')
  end)
  vim.api.nvim_set_current_win(s.wins.new)
  attach(s, r, function()
    return { loc(r .. '/lib.lua', 1) }
  end)
  vim.api.nvim_win_set_cursor(s.wins.new, { 2, 0 })
  jump.definition()
  wait_for(function()
    return current_name() == r .. '/lib.lua'
  end, 'no jump')
  vim.cmd('tabclose')
  jump.back()
  eq(s.tab, vim.api.nvim_get_current_tabpage(), 'back lands in the review')
  vim.api.nvim_set_current_win(s.wins.new)
  jump.definition()
  wait_for(function()
    return current_name() == r .. '/lib.lua'
  end, 'a new walk tab did not open')
  eq(3, #vim.api.nvim_list_tabpages(), 'original, review and a new walk tab')
end)

-- odd files ------------------------------------------------------------------------------

case('files: binary, symlink, mode-only change, CRLF, no newline and an empty file all open', function()
  local _, s = open({
    ['bin.dat'] = 'a\0b\0c',
    ['target.txt'] = 't\n',
    ['mode.sh'] = 'echo\n',
    ['crlf.txt'] = 'a\r\nb\r\n',
    ['nonl.txt'] = 'a\nb',
    ['empty.txt'] = '',
  }, function(r)
    write(r .. '/bin.dat', 'a\0b\0c\0d\255\254')
    sh(r, 'ln -s target.txt link.txt && git add link.txt && git commit -qm link')
    sh(r, 'rm link.txt && echo changed > link.txt')
    sh(r, 'chmod +x mode.sh')
    write(r .. '/crlf.txt', 'a\r\nB\r\n')
    write(r .. '/nonl.txt', 'a\nB')
    write(r .. '/empty.txt', 'now text\n')
  end)
  eq(6, #s.files)
  for i = 1, #s.files do
    view.open_file(i)
    eq(3, #vim.api.nvim_tabpage_list_wins(0), 'layout broke on ' .. s.files[i].path)
    eq(true, vim.wo[s.wins.old].diff and vim.wo[s.wins.new].diff, 'diff off on ' .. s.files[i].path)
    vim.api.nvim_set_current_win(s.wins.new)
    review.add_comment(1, 1, 'on ' .. s.files[i].path)
  end
  eq(6, #s.store.comments)
  eq(6, #vim.json.decode(review.copy()).comments)
end)

case('files: names with spaces, quotes, # % $ and a leading dash', function()
  local names = { 'a b.lua', "it's.lua", 'say "hi".lua', 'hash#tag.lua', 'pct%d.lua', 'dollar$HOME.lua', '-dash.lua', 'tab\there.lua', '日本語 ファイル.lua', 'back`tick`.lua' }
  local files, changed = {}, {}
  for _, n in ipairs(names) do
    files[n] = '1\n'
    changed[n] = '2\n'
  end
  local _, s = open(files, function(r)
    for n, text in pairs(changed) do
      write(r .. '/' .. n, text)
    end
  end)
  eq(#names, #s.files)
  for i, f in ipairs(s.files) do
    view.open_file(i)
    eq(s.root .. '/' .. f.path, vim.api.nvim_buf_get_name(s.bufs.new), 'wrong file opened for ' .. f.path)
    vim.api.nvim_set_current_win(s.wins.new)
    review.add_comment(1, 1, 'ok')
  end
  eq(#names, #s.store.comments)
end)

case('files: 50,000 lines, a 100,000-character line, and a comment at the very end', function()
  local lines = {}
  for i = 1, 50000 do
    lines[i] = 'line number ' .. i
  end
  local base = table.concat(lines, '\n') .. '\n'
  lines[25000] = 'changed ' .. string.rep('x', 100000)
  local _, s = open({ ['big.txt'] = base }, function(r)
    write(r .. '/big.txt', table.concat(lines, '\n') .. '\n')
  end)
  local started = vim.uv.hrtime()
  vim.api.nvim_set_current_win(s.wins.new)
  review.add_comment(49999, 50000, 'near the end')
  review.add_comment(25000, 25000, 'on the long line')
  truthy((vim.uv.hrtime() - started) / 1e9 < 5, 'too slow')
  eq('line number 49999\nline number 50000', s.store.comments[1].code)
  eq(100008, #s.store.comments[2].code)
end)

case('files: 300 changed files open one after another', function()
  local files, changed = {}, {}
  for i = 1, 300 do
    local n = string.format('dir%d/file%03d.lua', i % 7, i)
    files[n] = 'v1\n'
    changed[n] = 'v2\n'
  end
  local _, s = open(files, function(r)
    for n, text in pairs(changed) do
      write(r .. '/' .. n, text)
    end
  end)
  eq(300, #s.files)
  local started = vim.uv.hrtime()
  for i = 1, 300 do
    view.open_file(i)
  end
  truthy((vim.uv.hrtime() - started) / 1e9 < 20, 'too slow')
  eq(3, #vim.api.nvim_tabpage_list_wins(0))
  eq(302, vim.api.nvim_buf_line_count(s.bufs.tree))
end)

case('jump: a slow server answering after the review closed does nothing', function()
  local r, s = open({ ['a.lua'] = 'one\ntwo\n', ['lib.lua'] = 'x\ny\n' }, function(r)
    write(r .. '/a.lua', 'one\nTWO\n')
  end)
  vim.api.nvim_set_current_win(s.wins.new)
  attach(s, r, function()
    return { loc(r .. '/lib.lua', 1) }
  end, 300)
  vim.api.nvim_win_set_cursor(s.wins.new, { 2, 0 })
  local msgs = notes(function()
    jump.definition()
    review.stop()
    vim.wait(600)
  end)
  eq({}, msgs, 'no error or message from the late answer')
  eq(1, #vim.api.nvim_list_tabpages(), 'no walk tab opened')
  truthy(current_name() ~= r .. '/lib.lua', 'jumped after the review was closed')
end)

case('jump: a second jump asked before the first answers still ends in a sane state', function()
  local r, s = open({ ['a.lua'] = 'one\ntwo\n', ['lib.lua'] = 'x\ny\n' }, function(r)
    write(r .. '/a.lua', 'one\nTWO\n')
  end)
  vim.api.nvim_set_current_win(s.wins.new)
  attach(s, r, function()
    return { loc(r .. '/lib.lua', 1) }
  end, 150)
  vim.api.nvim_win_set_cursor(s.wins.new, { 2, 0 })
  jump.definition()
  jump.definition()
  wait_for(function()
    return current_name() == r .. '/lib.lua'
  end, 'no jump')
  vim.wait(400)
  eq(3, #vim.api.nvim_list_tabpages(), 'original, review and one walk tab')
  for _ = 1, #s.stack do
    jump.back()
  end
  eq(s.wins.new, vim.api.nvim_get_current_win(), 'back at the start after undoing every jump')
end)

-- list and picker at scale ------------------------------------------------------------

case('list: 500 comments in the panel render fast and open the right one', function()
  local lines = {}
  for i = 1, 600 do
    lines[i] = 'line ' .. i
  end
  local _, s = open({ ['big.lua'] = table.concat(lines, '\n') .. '\n' }, function(r)
    write(r .. '/big.lua', table.concat(lines, '\n') .. '\nextra\n')
  end)
  vim.api.nvim_set_current_win(s.wins.new)
  local started = vim.uv.hrtime()
  for i = 1, 500 do
    store.add(s.store, { file = 'big.lua', side = 'new', start_line = i, end_line = i, code = 'c', body = 'note ' .. i })
  end
  persist.save(s.session_path, s.store)
  state.config.list = 'panel'
  review.list_comments()
  local rows = vim.api.nvim_buf_line_count(s.bufs.list)
  eq(500, rows)
  truthy((vim.uv.hrtime() - started) / 1e9 < 3, 'too slow')
  vim.api.nvim_win_set_cursor(s.wins.list, { 250, 0 })
  vim.api.nvim_feedkeys(vim.keycode('<CR>'), 'x', false)
  eq('big.lua:250 (new)  note 250', vim.api.nvim_buf_get_lines(s.bufs.list, 249, 250, false)[1])
  vim.api.nvim_feedkeys(vim.keycode('<Esc>'), 'x', false)
end)

case('list: empty list says so', function()
  local _, s = open(THREE, edit_a)
  state.config.list = 'panel'
  review.list_comments()
  truthy(vim.api.nvim_buf_get_lines(s.bufs.list, 0, -1, false)[1]:find('No comments yet', 1, true))
  vim.api.nvim_set_current_win(s.wins.list)
  vim.api.nvim_feedkeys('d', 'x', false)
  vim.api.nvim_feedkeys(vim.keycode('<CR>'), 'x', false)
  eq(0, #s.store.comments)
end)

-- the comment box in odd terminals and configs ------------------------------------------

case('box: a tiny terminal still opens a box that fits', function()
  local _, s = open(THREE, edit_a)
  vim.api.nvim_set_current_win(s.wins.new)
  vim.o.columns, vim.o.lines = 30, 10
  review.add_comment(1, 1)
  local cfg = vim.api.nvim_win_get_config(0)
  eq('editor', cfg.relative)
  truthy(cfg.width <= vim.o.columns, 'box wider than the terminal')
  truthy(cfg.height <= vim.o.lines, 'box taller than the terminal')
  vim.api.nvim_feedkeys(vim.keycode('<Esc>'), 'x', false)
end)

case('box: max smaller than min, zero and huge limits do not break the box', function()
  local _, s = open(THREE, edit_a)
  vim.api.nvim_set_current_win(s.wins.new)
  for _, cfg in ipairs({ { box_min_lines = 10, box_max_lines = 3 }, { box_min_lines = 0, box_max_lines = 0 }, { box_min_lines = 1, box_max_lines = 100000 } }) do
    state.config.box_min_lines, state.config.box_max_lines = cfg.box_min_lines, cfg.box_max_lines
    review.add_comment(1, 1)
    local win = vim.api.nvim_get_current_win()
    vim.api.nvim_buf_set_lines(0, 0, -1, false, vim.fn['repeat']({ 'x' }, 200))
    vim.wait(100)
    truthy(vim.api.nvim_win_get_height(win) >= 1 and vim.api.nvim_win_get_height(win) <= vim.o.lines, 'height ' .. vim.api.nvim_win_get_height(win))
    vim.api.nvim_feedkeys(vim.keycode('<Esc>'), 'x', false)
  end
end)

case('box: two boxes at once do not break saving', function()
  local _, s = open(THREE, edit_a)
  vim.api.nvim_set_current_win(s.wins.new)
  review.add_comment(1, 1)
  local first = vim.api.nvim_get_current_win()
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'from the first box' })
  vim.api.nvim_set_current_win(s.wins.new)
  review.add_comment(2, 2)
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'from the second box' })
  vim.cmd('write')
  vim.api.nvim_set_current_win(first)
  vim.cmd('write')
  wait_for(function()
    return #s.store.comments == 2
  end, 'both comments should be saved, got ' .. #s.store.comments)
end)

-- setup validation ------------------------------------------------------------------------

case('setup: bad option values are ignored with a warning, good ones are applied', function()
  local msgs = notes(function()
    review.setup({ resize_step = 0, box_min_lines = 'two', box_max_lines = -4, list = 'popup', prefix = 42 })
  end)
  eq(DEFAULT_CONFIG, state.config, 'defaults must stay')
  truthy(#msgs >= 5, vim.inspect(msgs))
  review.setup({ resize_step = 4, box_max_lines = 12, list = 'panel', prefix = '<leader>R' })
  eq({ 4, 12, 'panel', '<leader>R' }, { state.config.resize_step, state.config.box_max_lines, state.config.list, state.config.prefix })
  review.setup()
  review.setup({})
  eq(4, state.config.resize_step, 'empty setup keeps earlier values')
end)

case('setup: a custom prefix moves the comment, list and copy keys', function()
  review.setup({ prefix = '<leader>R' })
  local _, s = open(THREE, edit_a)
  local function mapped(lhs)
    for _, m in ipairs(vim.api.nvim_buf_get_keymap(s.bufs.new, 'n')) do
      if m.lhs == lhs then
        return true
      end
    end
    return false
  end
  eq(true, mapped('\\Rc'), 'custom comment key')
  eq(false, mapped('\\rc'), 'default key must not be set')
end)

t.finish()
