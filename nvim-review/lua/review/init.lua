local state = require('review.state')
local view = require('review.view')

local M = {}

local function positive_int(v)
  return type(v) == 'number' and v >= 1 and v == math.floor(v)
end

local CHECKS = {
  prefix = function(v)
    return type(v) == 'string' and v ~= ''
  end,
  list = function(v)
    return v == 'auto' or v == 'panel'
  end,
  box_min_lines = positive_int,
  box_max_lines = positive_int,
  resize_step = positive_int,
}

-- opts.prefix: leader for the review keymaps (default "<leader>r")
-- opts.list: "auto" (snacks picker if present) or "panel"
-- opts.box_min_lines / box_max_lines: comment box height range
-- opts.resize_step: columns or rows per Ctrl+Shift+h/j/k/l press
-- A wrong value is ignored with a warning; the default stays.
function M.setup(opts)
  for key, value in pairs(opts or {}) do
    local check = CHECKS[key]
    if not check then
      vim.notify('review: unknown option ' .. tostring(key), vim.log.levels.WARN)
    elseif check(value) then
      state.config[key] = value
    else
      vim.notify(string.format('review: bad value for %s: %s', key, vim.inspect(value)), vim.log.levels.WARN)
    end
  end
end

M.start = view.start
M.stop = view.stop
M.add_comment = view.add_comment
M.delete_comment = view.delete_comment
M.list_comments = view.list_comments
M.toggle_reviewed = view.toggle_reviewed
M.copy = view.copy

return M
