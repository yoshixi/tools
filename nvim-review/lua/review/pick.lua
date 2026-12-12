-- Comment list in the snacks.nvim picker (LazyVim's <leader><space> UI).
local store = require('review.store')

local M = {}

function M.available()
  local ok, snacks = pcall(require, 'snacks')
  return ok and snacks.picker ~= nil
end

local function location(c)
  local range = c.start_line == c.end_line and tostring(c.start_line) or (c.start_line .. '-' .. c.end_line)
  return string.format('%s:%s (%s)', c.file, range, c.side)
end

-- view: review.view, passed in to avoid a require cycle.
function M.open(view, s)
  local items = {}
  for _, c in ipairs(store.sorted(s.store)) do
    local ft = vim.filetype.match({ filename = c.file })
    table.insert(items, {
      text = c.file .. ' ' .. c.body, -- what the fuzzy search matches against
      comment = c,
      preview = { text = c.code .. '\n\n── comment ──\n' .. c.body, ft = ft, loc = false },
    })
  end
  if #items == 0 then
    return vim.notify('review: no comments yet')
  end

  local picker
  picker = require('snacks').picker.pick({
    title = 'Review comments',
    items = items,
    preview = 'preview',
    format = function(item)
      local first, more = item.comment.body:match('^([^\n]*)(.*)$')
      return {
        { location(item.comment), 'Directory' },
        { '  ' },
        { item.comment.author and ('[' .. item.comment.author .. '] ') or '', 'Comment' },
        { first .. (more ~= '' and ' …' or '') },
      }
    end,
    confirm = function(p, item)
      p:close()
      if item then
        vim.schedule(function()
          view.edit_comment(item.comment.id)
        end)
      end
    end,
    actions = {
      review_delete = function(p, item)
        if item then
          view.remove_comment(item.comment.id)
          p:close()
          vim.schedule(function()
            M.open(view, s)
          end)
        end
      end,
    },
    win = {
      input = { keys = { ['<c-d>'] = { 'review_delete', mode = { 'n', 'i' }, desc = 'delete comment' } } },
      list = { keys = { ['dd'] = 'review_delete' } },
    },
  })
  return picker
end

return M
