-- Entry for `nvim -l`: called by bin/review-nvim.
local cli = require('review.cli')

local argv = {}
for i = 1, #arg do
  argv[i] = arg[i]
end

local code, out, err = cli.run(argv, {
  cwd = vim.uv.cwd(),
  stdin = function()
    -- A terminal would block waiting for typing; only read a pipe or file.
    if vim.uv.guess_handle(0) == 'tty' then
      return nil
    end
    return io.read('*a')
  end,
})

if out ~= '' then
  io.stdout:write(out)
end
if err ~= '' then
  io.stderr:write(err)
end
vim.cmd(code == 0 and 'qa!' or ('cquit ' .. code))
