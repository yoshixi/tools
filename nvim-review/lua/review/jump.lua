-- LSP code jumps. A jump leaves the diff and opens the target in a separate
-- "walk" tab, so the diff windows keep their layout. <C-t> walks back.
local state = require('review.state')

local api = vim.api
local M = {}

local function notify(msg, level)
  vim.notify('review: ' .. msg, level or vim.log.levels.INFO)
end

local function capture()
  local s = state.current
  local buf = api.nvim_get_current_buf()
  local pos = api.nvim_win_get_cursor(0)
  if buf == s.bufs.old or buf == s.bufs.new then
    local side = buf == s.bufs.old and 'old' or 'new'
    return { review = true, side = side, path = s.files[s.idx].path, pos = pos }
  end
  return { path = api.nvim_buf_get_name(buf), pos = pos }
end

local function attach_walk_maps(buf)
  local s = state.current
  if s.mapped[buf] then
    return
  end
  s.mapped[buf] = true
  local function map(lhs, fn, desc)
    vim.keymap.set('n', lhs, fn, { buffer = buf, nowait = true, desc = 'review: ' .. desc })
    table.insert(s.maps, { buf = buf, mode = 'n', lhs = lhs })
  end
  map('gd', M.definition, 'go to definition')
  map('gr', M.references, 'go to references')
  map('<C-t>', M.back, 'jump back')
  map(state.config.prefix .. 'b', M.to_review, 'back to the review tab')
end

local function place(item)
  local s = state.current
  if s.walk_tab and api.nvim_tabpage_is_valid(s.walk_tab) then
    api.nvim_set_current_tabpage(s.walk_tab)
  else
    vim.cmd('tabnew')
    s.walk_tab = api.nvim_get_current_tabpage()
    local group = api.nvim_create_augroup('ReviewWalk', { clear = true })
    api.nvim_create_autocmd('BufWinEnter', {
      group = group,
      callback = function(ev)
        if state.current and api.nvim_get_current_tabpage() == state.current.walk_tab then
          attach_walk_maps(ev.buf)
        end
      end,
    })
  end
  vim.cmd('edit ' .. vim.fn.fnameescape(item.filename))
  local buf = api.nvim_get_current_buf()
  local lnum = math.min(item.lnum, api.nvim_buf_line_count(buf))
  api.nvim_win_set_cursor(0, { lnum, math.max(item.col - 1, 0) })
  vim.cmd('normal! zz')
  attach_walk_maps(buf)
end

local METHODS = { definition = 'textDocument/definition', references = 'textDocument/references' }
local TITLES = { definition = 'LSP definitions', references = 'LSP references' }

-- Send the request ourselves instead of vim.lsp.buf.definition/references:
-- those handle an empty answer differently in each Neovim version (0.10 says
-- nothing), and we always want to tell the user.
local function request(kind)
  local s = state.current
  if not s then
    return
  end
  local buf = api.nvim_get_current_buf()
  local clients = vim.lsp.get_clients({ bufnr = buf })
  if #clients == 0 then
    return notify('no LSP client on this buffer (jump from the new side)', vim.log.levels.WARN)
  end
  local origin = capture()
  local here = api.nvim_buf_get_name(buf)
  local params = vim.lsp.util.make_position_params(0, clients[1].offset_encoding)
  if kind == 'references' then
    params.context = { includeDeclaration = true }
  end

  vim.lsp.buf_request_all(buf, METHODS[kind], params, function(results)
    if state.current ~= s then
      return -- the review was closed while we waited
    end
    local items, first_error = {}, nil
    for client_id, res in pairs(results) do
      -- The failure is res.error in Neovim 0.10 and res.err in later versions.
      local failure = res.err or res.error
      first_error = first_error or (failure and failure.message)
      local client = vim.lsp.get_client_by_id(client_id)
      local result = res.result
      if result then
        local locations = vim.islist(result) and result or { result }
        vim.list_extend(items, vim.lsp.util.locations_to_items(locations, client and client.offset_encoding or clients[1].offset_encoding))
      end
    end
    table.sort(items, function(a, b)
      if a.filename ~= b.filename then
        return a.filename < b.filename
      end
      if a.lnum ~= b.lnum then
        return a.lnum < b.lnum
      end
      return a.col < b.col
    end)
    if #items == 0 then
      return notify(first_error and ('language server error: ' .. first_error) or 'nothing found')
    end
    local target = items[1]
    for _, it in ipairs(items) do
      if not (it.filename == here and it.lnum == origin.pos[1]) then
        target = it
        break
      end
    end
    table.insert(s.stack, origin)
    place(target)
    if #items > 1 then
      vim.fn.setqflist({}, ' ', { title = TITLES[kind], items = items })
      vim.cmd('copen | wincmd p')
    end
  end)
end

function M.definition()
  request('definition')
end

function M.references()
  request('references')
end

function M.back()
  local s = state.current
  local e = s and table.remove(s.stack)
  if not e then
    return notify('jump stack is empty')
  end
  if e.review then
    require('review.view').goto_pos(e.path, e.side, e.pos)
  elseif s.walk_tab and api.nvim_tabpage_is_valid(s.walk_tab) then
    api.nvim_set_current_tabpage(s.walk_tab)
    vim.cmd('edit ' .. vim.fn.fnameescape(e.path))
    pcall(api.nvim_win_set_cursor, 0, e.pos)
  else
    -- The walk tab was closed by hand: the trail is gone, go back to the diff.
    s.stack = {}
    api.nvim_set_current_tabpage(s.tab)
    notify('the walk tab was closed; back in the review')
  end
end

function M.to_review()
  local s = state.current
  if s then
    api.nvim_set_current_tabpage(s.tab)
  end
end

return M
