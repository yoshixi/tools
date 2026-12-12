local state = require('review.state')
local view = require('review.view')

local M = {}

-- opts.prefix: leader for the review keymaps (default "<leader>r")
-- opts.list: "auto" (snacks picker if present) or "panel"
function M.setup(opts)
  state.config = vim.tbl_extend('force', state.config, opts or {})
end

M.start = view.start
M.stop = view.stop
M.add_comment = view.add_comment
M.delete_comment = view.delete_comment
M.list_comments = view.list_comments
M.toggle_reviewed = view.toggle_reviewed
M.copy = view.copy

return M
