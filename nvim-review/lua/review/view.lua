-- The review tab: file tree | old side | new side, plus comments.
local state = require('review.state')
local store = require('review.store')
local git = require('review.git')
local persist = require('review.persist')

local M = {}

local ns = vim.api.nvim_create_namespace('review')
local api = vim.api

local function S()
  return state.current
end

local function notify(msg, level)
  vim.notify('review: ' .. msg, level or vim.log.levels.INFO)
end

local scratch_count = 0

-- Names must be unique, and deleting a same-named buffer would close the window
-- that shows it (e.g. reopening the current file). So a counter makes each one new.
local function scratch(name, lines, path)
  scratch_count = scratch_count + 1
  local buf = api.nvim_create_buf(false, true)
  api.nvim_buf_set_name(buf, string.format('%s#%d', name, scratch_count))
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].buftype = 'nofile'
  vim.bo[buf].bufhidden = 'wipe'
  vim.bo[buf].swapfile = false
  vim.bo[buf].modifiable = false
  local ft = path and vim.filetype.match({ filename = path, contents = lines })
  if ft then
    vim.bo[buf].filetype = ft
    local lang = vim.treesitter.language.get_lang(ft)
    if lang then
      pcall(vim.treesitter.start, buf, lang)
    end
  end
  return buf
end

local function set_map(buf, mode, lhs, fn, desc)
  vim.keymap.set(mode, lhs, fn, { buffer = buf, nowait = true, desc = 'review: ' .. desc })
  table.insert(S().maps, { buf = buf, mode = mode, lhs = lhs })
end

local function save()
  local s = S()
  persist.save(s.session_path, s.store)
end

local function signature(st)
  return store.encode(st) .. vim.inspect(st.reviewed) .. st.next_id
end

-- Take the saved session if it differs from ours. A missing or unreadable file
-- is ignored: the next save of ours writes a good one. Returns true if changed.
local function adopt_disk()
  local s = S()
  local disk = persist.load(s.session_path)
  if disk and signature(disk) ~= signature(s.store) then
    s.store = disk
    return true
  end
  return false
end

-- The CLI (an agent) writes the same file. Pick up its changes.
function M.sync()
  if S() and adopt_disk() then
    M.refresh_comments()
    M.render_tree()
  end
end

-- Every change goes through here. Under the file lock it re-reads the file
-- first, so a comment an agent added a moment ago is not overwritten.
local function update(fn)
  local s = S()
  local ok, err = pcall(persist.with_lock, s.session_path, function()
    adopt_disk()
    fn(S().store)
    save()
  end)
  if not ok then
    return notify('could not save: ' .. tostring(err), vim.log.levels.ERROR)
  end
  M.refresh_comments()
  M.render_tree()
end

local function author_tag(c)
  return c.author and ('[' .. c.author .. '] ') or ''
end

function M.render_tree()
  local s = S()
  local lines = {}
  for i, f in ipairs(s.files) do
    lines[i] = string.format('%s %s %s', s.store.reviewed[f.path] and '✓' or ' ', f.status, f.path)
  end
  table.insert(lines, '')
  table.insert(lines, string.format('reviewed %d/%d', store.reviewed_count(s.store, s.files), #s.files))
  vim.bo[s.bufs.tree].modifiable = true
  api.nvim_buf_set_lines(s.bufs.tree, 0, -1, false, lines)
  vim.bo[s.bufs.tree].modifiable = false
  api.nvim_buf_clear_namespace(s.bufs.tree, ns, 0, -1)
  api.nvim_buf_set_extmark(s.bufs.tree, ns, s.idx - 1, 0, { line_hl_group = 'CursorLine' })
end

local render_list
local input

function M.refresh_comments()
  local s = S()
  render_list()
  local file = s.files[s.idx]
  for _, side in ipairs({ 'old', 'new' }) do
    local buf = s.bufs[side]
    api.nvim_buf_clear_namespace(buf, ns, 0, -1)
    local last = api.nvim_buf_line_count(buf) - 1
    for _, c in ipairs(store.in_file(s.store, file.path)) do
      if c.side == side then
        local virt = {}
        for _, text in ipairs(vim.split(c.body, '\n', { plain = true })) do
          table.insert(virt, { { '  ▍ ' .. author_tag(c) .. text, 'DiagnosticInfo' } })
        end
        api.nvim_buf_set_extmark(buf, ns, math.min(c.start_line - 1, last), 0, {
          sign_text = '●',
          sign_hl_group = 'DiagnosticInfo',
        })
        api.nvim_buf_set_extmark(buf, ns, math.min(c.end_line - 1, last), 0, { virt_lines = virt })
      end
    end
  end
end

local function side_of(buf)
  local s = S()
  if buf == s.bufs.old then
    return 'old'
  elseif buf == s.bufs.new then
    return 'new'
  end
end

-- Ctrl+Shift+h/j/k/l resize the current window, same directions as LazyVim's
-- Ctrl+Arrow: h narrower, l wider, k taller, j shorter.
local function attach_resize_maps(buf)
  local n = state.config.resize_step
  local function map(lhs, cmd)
    set_map(buf, 'n', lhs, function()
      vim.cmd(cmd)
    end, 'resize window')
  end
  map('<C-S-h>', 'vertical resize -' .. n)
  map('<C-S-l>', 'vertical resize +' .. n)
  map('<C-S-k>', 'resize +' .. n)
  map('<C-S-j>', 'resize -' .. n)
end

local function attach_maps(buf)
  local s = S()
  if s.mapped[buf] then
    return
  end
  s.mapped[buf] = true
  local p = state.config.prefix
  local jump = require('review.jump')
  attach_resize_maps(buf)
  set_map(buf, 'n', 'gd', jump.definition, 'go to definition')
  set_map(buf, 'n', 'gr', jump.references, 'go to references')
  set_map(buf, 'n', '<C-t>', jump.back, 'jump back')
  set_map(buf, 'n', ']f', function()
    M.next_file(1)
  end, 'next file')
  set_map(buf, 'n', '[f', function()
    M.next_file(-1)
  end, 'previous file')
  set_map(buf, 'n', p .. 'c', function()
    M.add_comment()
  end, 'comment')
  local function comment_on_selection()
    local first, last = vim.fn.line('v'), vim.fn.line('.')
    api.nvim_feedkeys(vim.keycode('<Esc>'), 'nx', false)
    M.add_comment(math.min(first, last), math.max(first, last))
  end
  set_map(buf, 'x', p .. 'c', comment_on_selection, 'comment on selection')
  -- Plain `a` starts a comment. That drops append, and in visual mode the aw/ap text objects.
  set_map(buf, 'n', 'a', function()
    M.add_comment()
  end, 'comment')
  set_map(buf, 'x', 'a', comment_on_selection, 'comment on selection')
  set_map(buf, 'n', p .. 'd', M.delete_comment, 'delete comment')
  set_map(buf, 'n', p .. 'l', M.list_comments, 'list comments')
  set_map(buf, 'n', p .. 'y', M.copy, 'copy comments as JSON')
  set_map(buf, 'n', p .. 'v', M.toggle_reviewed, 'toggle reviewed')
  set_map(buf, 'n', p .. 'q', M.stop, 'close review')
end

function M.open_file(idx)
  local s = S()
  local f = s and s.files[idx]
  if not f then
    return
  end
  s.idx = idx
  for _, w in ipairs({ s.wins.old, s.wins.new }) do
    api.nvim_win_call(w, function()
      vim.cmd('diffoff')
    end)
  end

  local old_lines = f.old_path and git.show(s.root, s.base, f.old_path) or {}
  s.bufs.old = scratch('review://' .. s.base .. '/' .. (f.old_path or f.path), old_lines, f.old_path or f.path)
  api.nvim_win_set_buf(s.wins.old, s.bufs.old)

  if f.status == 'D' then
    s.bufs.new = scratch('review://deleted/' .. f.path, {}, f.path)
    api.nvim_win_set_buf(s.wins.new, s.bufs.new)
  else
    api.nvim_win_call(s.wins.new, function()
      vim.cmd('edit ' .. vim.fn.fnameescape(s.root .. '/' .. f.path))
    end)
    s.bufs.new = api.nvim_win_get_buf(s.wins.new)
  end

  -- A % in a winbar is a format code (pct%d.lua would be an error): double it.
  local function bar(text)
    return (text:gsub('%%', '%%%%'))
  end
  vim.wo[s.wins.old].winbar = bar(' old  ' .. s.base .. ':' .. (f.old_path or f.path))
  vim.wo[s.wins.new].winbar = bar(' new  working tree: ' .. f.path)
  for _, w in ipairs({ s.wins.old, s.wins.new }) do
    api.nvim_win_call(w, function()
      vim.cmd('diffthis')
    end)
  end
  attach_maps(s.bufs.old)
  attach_maps(s.bufs.new)
  M.refresh_comments()
  M.render_tree()
  api.nvim_win_call(s.wins.new, function()
    pcall(vim.cmd, 'silent! normal! gg]c')
  end)
end

function M.next_file(delta)
  local s = S()
  if not s then
    return
  end
  local idx = s.idx + delta
  if idx >= 1 and idx <= #s.files then
    M.open_file(idx)
  end
end

local function layout(s)
  vim.cmd('tabnew')
  s.tab = api.nvim_get_current_tabpage()
  local blank = api.nvim_get_current_buf()
  s.wins.old = api.nvim_get_current_win()
  s.bufs.old = scratch('review://placeholder-old', {}, nil)
  api.nvim_win_set_buf(s.wins.old, s.bufs.old)
  api.nvim_buf_delete(blank, { force = true })
  vim.cmd('rightbelow vsplit')
  s.wins.new = api.nvim_get_current_win()
  s.bufs.new = scratch('review://placeholder-new', {}, nil)
  api.nvim_win_set_buf(s.wins.new, s.bufs.new)
  vim.cmd('topleft 34vnew')
  s.wins.tree = api.nvim_get_current_win()
  s.bufs.tree = api.nvim_get_current_buf()
  vim.bo[s.bufs.tree].buftype = 'nofile'
  vim.bo[s.bufs.tree].bufhidden = 'wipe'
  vim.bo[s.bufs.tree].swapfile = false
  vim.bo[s.bufs.tree].modifiable = false
  vim.wo[s.wins.tree].winfixwidth = true
  -- The tree took its width from the old pane only; share the rest evenly.
  vim.cmd('wincmd =')
  vim.wo[s.wins.tree].winbar = ' changed files'
  attach_resize_maps(s.bufs.tree)
  set_map(s.bufs.tree, 'n', '<CR>', function()
    local row = api.nvim_win_get_cursor(0)[1]
    if S().files[row] then
      M.open_file(row)
      api.nvim_set_current_win(S().wins.new)
    end
  end, 'open file')
  set_map(s.bufs.tree, 'n', 'r', function()
    local row = api.nvim_win_get_cursor(0)[1]
    if S().files[row] then
      update(function(st)
        store.toggle_reviewed(st, S().files[row].path)
      end)
    end
  end, 'toggle reviewed')
end

function M.start(base)
  if S() then
    api.nvim_set_current_tabpage(S().tab)
    return notify('a review is already open (:ReviewStop to close it)')
  end
  base = base or 'HEAD'
  local root = git.root(vim.fn.getcwd())
  if not root then
    return notify('not inside a git repository', vim.log.levels.ERROR)
  end
  if not git.resolves(root, base) then
    return notify('cannot resolve ' .. base, vim.log.levels.ERROR)
  end
  local files = git.changed_files(root, base)
  if #files == 0 then
    return notify('no changes against ' .. base)
  end
  local path = persist.path(git.git_dir(root), base)
  local loaded, problem = persist.load(path)
  if problem then
    -- Never overwrite a file we cannot read: keep it, and start a new review.
    local kept = path .. '.corrupt-' .. os.date('%Y%m%d-%H%M%S')
    vim.uv.fs_rename(path, kept)
    notify('the saved comments were unreadable; kept as ' .. kept, vim.log.levels.WARN)
  end
  state.current = {
    root = root,
    base = base,
    files = files,
    idx = 1,
    store = loaded or store.new(base),
    session_path = path,
    stack = {},
    maps = {},
    mapped = {},
    wins = {},
    bufs = {},
  }
  layout(S())
  M.open_file(1)
  M.watch()
  M.guard_layout()
  api.nvim_set_current_win(S().wins.new)
end

-- Watch the session folder (the file is replaced by rename, so watch the folder).
function M.watch()
  local s = S()
  local dir = vim.fn.fnamemodify(s.session_path, ':h')
  local name = vim.fn.fnamemodify(s.session_path, ':t')
  vim.fn.mkdir(dir, 'p')
  local ev = vim.uv.new_fs_event()
  ev:start(dir, {}, function(_, fname)
    if fname == name then
      vim.schedule(M.sync)
    end
  end)
  s.watcher = ev
end

-- If the user closes the review's tab or one of its windows, end the review
-- instead of leaving half a layout that errors on the next key.
function M.guard_layout()
  local s = S()
  local group = api.nvim_create_augroup('ReviewLayout', { clear = true })
  local function stop_later()
    vim.schedule(M.stop)
  end
  api.nvim_create_autocmd('WinClosed', {
    group = group,
    callback = function(ev)
      local cur = S()
      local closed = tonumber(ev.match)
      if cur and (closed == cur.wins.tree or closed == cur.wins.old or closed == cur.wins.new) then
        stop_later()
      end
    end,
  })
  api.nvim_create_autocmd('TabClosed', {
    group = group,
    callback = function()
      local cur = S()
      if cur and not api.nvim_tabpage_is_valid(cur.tab) then
        stop_later()
      end
    end,
  })
  return s
end

function M.stop()
  local s = S()
  if not s then
    return
  end
  pcall(api.nvim_del_augroup_by_name, 'ReviewLayout')
  pcall(persist.with_lock, s.session_path, function()
    adopt_disk()
    save()
  end)
  if s.watcher then
    s.watcher:stop()
    s.watcher:close()
  end
  state.current = nil
  for _, m in ipairs(s.maps) do
    if api.nvim_buf_is_valid(m.buf) then
      pcall(vim.keymap.del, m.mode, m.lhs, { buffer = m.buf })
      api.nvim_buf_clear_namespace(m.buf, ns, 0, -1)
    end
  end
  pcall(vim.api.nvim_del_augroup_by_name, 'ReviewWalk')
  -- s.walk_tab may be nil, so a plain ipairs over both would skip s.tab.
  local tabs = { s.tab }
  if s.walk_tab then
    table.insert(tabs, s.walk_tab)
  end
  for _, tab in ipairs(tabs) do
    if api.nvim_tabpage_is_valid(tab) then
      for _, w in ipairs(api.nvim_tabpage_list_wins(tab)) do
        api.nvim_win_call(w, function()
          vim.cmd('diffoff')
        end)
      end
      pcall(function()
        vim.cmd(api.nvim_tabpage_get_number(tab) .. 'tabclose')
      end)
    end
  end
end

-- Scroll a diff window to a comment or jump target; focus stays where it is.
function M.show_pos(path, side, pos)
  local s = S()
  for i, f in ipairs(s and s.files or {}) do
    if f.path == path then
      if i ~= s.idx then
        M.open_file(i)
      end
      pcall(api.nvim_win_set_cursor, s.wins[side], pos)
      api.nvim_win_call(s.wins[side], function()
        vim.cmd('normal! zz')
      end)
      return true
    end
  end
  return false
end

-- Used by jump.back to return into the diff.
function M.goto_pos(path, side, pos)
  if S() and M.show_pos(path, side, pos) then
    api.nvim_set_current_win(S().wins[side])
    return true
  end
  return false
end

local box_count = 0

function input(title, initial, on_done)
  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = 'wipe'
  -- acwrite + a name makes :w work; BufWriteCmd below does the saving.
  box_count = box_count + 1
  api.nvim_buf_set_name(buf, 'review://comment/' .. box_count)
  vim.bo[buf].buftype = 'acwrite'
  api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(initial, '\n', { plain = true }))
  vim.bo[buf].modified = false
  local width = math.min(70, vim.o.columns - 4)
  local cfg = state.config
  local function fit(height)
    return math.max(1, math.min(height, cfg.box_max_lines, vim.o.lines - 6))
  end
  local function place(height)
    return {
      relative = 'editor',
      width = width,
      height = height,
      row = math.floor((vim.o.lines - height) / 2),
      col = math.floor((vim.o.columns - width) / 2),
    }
  end
  local win = api.nvim_open_win(
    buf,
    true,
    vim.tbl_extend('force', place(fit(cfg.box_min_lines)), {
      style = 'minimal',
      border = 'rounded',
      title = ' ' .. title .. '  :w or <C-CR> save · <Esc> cancel ',
    })
  )
  vim.wo[win].wrap = true
  -- Grow with the text (wrapped lines count) up to box_max_lines, then scroll.
  local function resize()
    if not api.nvim_win_is_valid(win) then
      return
    end
    local wanted = api.nvim_win_text_height(win, {}).all
    local height = fit(math.max(wanted, cfg.box_min_lines))
    if height ~= api.nvim_win_get_height(win) then
      api.nvim_win_set_config(win, place(height))
    end
  end
  api.nvim_buf_attach(buf, false, {
    on_lines = function()
      vim.schedule(resize)
    end,
  })
  resize()
  local function close()
    if api.nvim_win_is_valid(win) then
      api.nvim_win_close(win, true)
    end
    vim.cmd('stopinsert')
  end
  local function finish(text)
    close()
    if text ~= '' then
      on_done(text)
    end
  end
  local function read()
    return vim.trim(table.concat(api.nvim_buf_get_lines(buf, 0, -1, false), '\n'))
  end
  local function confirm()
    finish(read())
  end
  -- :w reads the text now but closes later: with :wq the window is already
  -- gone by then, and closing at once would let the :q hit the diff window.
  api.nvim_create_autocmd('BufWriteCmd', {
    buffer = buf,
    callback = function()
      local text = read()
      vim.bo[buf].modified = false
      vim.schedule(function()
        finish(text)
      end)
    end,
  })
  -- <C-CR> needs a terminal with extended key support; <A-CR> and <C-s> are fallbacks.
  for _, mode in ipairs({ 'n', 'i' }) do
    for _, lhs in ipairs({ '<C-CR>', '<A-CR>', '<C-s>' }) do
      vim.keymap.set(mode, lhs, confirm, { buffer = buf })
    end
  end
  vim.keymap.set('n', '<Esc>', close, { buffer = buf })
  vim.keymap.set('n', 'q', close, { buffer = buf })
  vim.cmd('startinsert!')
end

-- body is optional: without it a floating window asks for the text.
function M.add_comment(l1, l2, body)
  local s = S()
  if not s then
    return notify('no review is open (:ReviewStart)')
  end
  local buf = api.nvim_get_current_buf()
  local side = side_of(buf)
  if not side then
    return notify('put the cursor in the old or new diff window')
  end
  local entry = s.files[s.idx]
  local file = entry.path
  l1 = l1 or api.nvim_win_get_cursor(0)[1]
  l2 = l2 or l1
  if l1 > l2 then
    l1, l2 = l2, l1
  end
  if side == 'new' and entry.status == 'D' then
    return notify(file .. ' is deleted, so it has no new side to comment on')
  end
  if l1 < 1 or l2 > api.nvim_buf_line_count(buf) then
    return notify(string.format('lines %d-%d are outside the file (it has %d lines)', l1, l2, api.nvim_buf_line_count(buf)))
  end
  local existing = store.at(s.store, file, side, l1)

  local function commit(text)
    text = vim.trim(text)
    if text == '' then
      return
    end
    update(function(st)
      -- The comment may have been deleted by an agent since the box opened.
      local current = existing and store.find(st, existing.id)
      if current then
        store.edit(st, current.id, text)
      else
        local code = table.concat(api.nvim_buf_get_lines(buf, l1 - 1, l2, false), '\n')
        store.add(st, { file = file, side = side, start_line = l1, end_line = l2, code = code, body = text })
      end
    end)
  end

  if body then
    return commit(body)
  end
  input(existing and 'edit comment' or 'new comment', existing and existing.body or '', commit)
end

function M.delete_comment()
  local s = S()
  local buf = api.nvim_get_current_buf()
  local side = s and side_of(buf)
  if not side then
    return
  end
  local c = store.at(s.store, s.files[s.idx].path, side, api.nvim_win_get_cursor(0)[1])
  if not c then
    return notify('no comment on this line')
  end
  update(function(st)
    store.remove(st, c.id)
  end)
end

local function comment_under_cursor()
  local s = S()
  return s.list_rows[api.nvim_win_get_cursor(0)[1]]
end

local function find_comment(id)
  for _, c in ipairs(S().store.comments) do
    if c.id == id then
      return c
    end
  end
end

function render_list()
  local s = S()
  if not (s.wins.list and api.nvim_win_is_valid(s.wins.list)) then
    return
  end
  local lines, rows = {}, {}
  for _, c in ipairs(store.sorted(s.store)) do
    local range = c.start_line == c.end_line and tostring(c.start_line) or (c.start_line .. '-' .. c.end_line)
    local first, more = c.body:match('^([^\n]*)(.*)$')
    table.insert(lines, string.format('%s:%s (%s)  %s%s%s', c.file, range, c.side, author_tag(c), first, more ~= '' and ' …' or ''))
    rows[#lines] = c.id
  end
  if #lines == 0 then
    lines = { 'No comments yet. Press <leader>rc on a diff line.' }
  end
  s.list_rows = rows
  local buf = s.bufs.list
  vim.bo[buf].modifiable = true
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  vim.wo[s.wins.list].winbar = string.format(' comments (%d)   <CR> open · d delete · y copy · q close', #s.store.comments)
end

local function close_list()
  local s = S()
  if s and s.wins.list and api.nvim_win_is_valid(s.wins.list) then
    api.nvim_win_close(s.wins.list, true)
  end
  if s then
    s.wins.list = nil
  end
end

-- Same box as adding a comment, filled with the saved text.
function M.edit_comment(id)
  local s = S()
  local c = s and id and find_comment(id)
  if not c then
    return
  end
  M.show_pos(c.file, c.side, { c.start_line, 0 })
  input('edit comment', c.body, function(text)
    update(function(st)
      store.edit(st, c.id, text)
    end)
  end)
end

function M.remove_comment(id)
  local s = S()
  if s and id and store.find(s.store, id) then
    update(function(st)
      store.remove(st, id)
    end)
  end
end

-- A panel under the diff: every comment in full, with jump, edit, delete, copy.
function M.panel()
  local s = S()
  api.nvim_set_current_tabpage(s.tab)
  if s.wins.list and api.nvim_win_is_valid(s.wins.list) then
    return api.nvim_set_current_win(s.wins.list)
  end
  vim.cmd('botright 12new')
  s.wins.list = api.nvim_get_current_win()
  s.bufs.list = api.nvim_get_current_buf()
  local buf = s.bufs.list
  vim.bo[buf].buftype = 'nofile'
  vim.bo[buf].bufhidden = 'wipe'
  vim.bo[buf].swapfile = false
  vim.bo[buf].modifiable = false
  vim.wo[s.wins.list].wrap = true
  vim.wo[s.wins.list].winfixheight = true
  s.list_rows = {}

  attach_resize_maps(buf)
  set_map(buf, 'n', '<CR>', function()
    M.edit_comment(comment_under_cursor())
  end, 'open comment')
  set_map(buf, 'n', 'd', function()
    M.remove_comment(comment_under_cursor())
  end, 'delete comment')
  set_map(buf, 'n', 'y', M.copy, 'copy comments as JSON')
  set_map(buf, 'n', 'q', close_list, 'close list')
  render_list()
end

-- Picker if snacks.nvim is there (same UI as the file finder), else the panel.
function M.list_comments()
  local s = S()
  if not s then
    return notify('no review is open (:ReviewStart)')
  end
  local pick = require('review.pick')
  if state.config.list ~= 'panel' and pick.available() then
    api.nvim_set_current_tabpage(s.tab)
    return pick.open(M, s)
  end
  M.panel()
end

function M.toggle_reviewed()
  local s = S()
  if s then
    update(function(st)
      store.toggle_reviewed(st, s.files[s.idx].path)
    end)
  end
end

function M.copy()
  local s = S()
  if not s then
    return notify('no review is open')
  end
  local json = store.encode(s.store)
  vim.fn.setreg('"', json)
  pcall(vim.fn.setreg, '+', json)
  pcall(vim.fn.setreg, '*', json)
  notify(string.format('copied %d comment(s) as JSON', #s.store.comments))
  return json
end

return M
