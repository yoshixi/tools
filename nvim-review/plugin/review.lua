if vim.g.loaded_review_nvim then
  return
end
vim.g.loaded_review_nvim = true

local function review()
  return require('review')
end

vim.api.nvim_create_user_command('ReviewStart', function(o)
  review().start(o.fargs[1])
end, { nargs = '?', desc = 'Start a review: working tree against [base] (default HEAD)' })

vim.api.nvim_create_user_command('ReviewStop', function()
  review().stop()
end, { desc = 'Close the review (comments stay saved)' })

vim.api.nvim_create_user_command('ReviewComment', function(o)
  review().add_comment(o.line1, o.line2)
end, { range = true, desc = 'Add or edit a comment on the line or selection' })

vim.api.nvim_create_user_command('ReviewDeleteComment', function()
  review().delete_comment()
end, { desc = 'Delete the comment on this line' })

vim.api.nvim_create_user_command('ReviewComments', function()
  review().list_comments()
end, { desc = 'List comments and jump to one' })

vim.api.nvim_create_user_command('ReviewCopy', function()
  review().copy()
end, { desc = 'Copy all comments as JSON' })

vim.api.nvim_create_user_command('ReviewReviewed', function()
  review().toggle_reviewed()
end, { desc = 'Toggle reviewed on the current file' })
