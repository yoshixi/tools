#!/bin/sh
# Needs Neovim >= 0.10 and git. Run from anywhere. NVIM=/path/to/nvim picks a
# different Neovim. Runs every test file and fails if any of them fails.
here=$(cd "$(dirname "$0")/.." && pwd)
status=0
for file in run edge1 edge2; do
  "${NVIM:-nvim}" --headless -u NONE --cmd "set rtp+=$here" -l "$here/test/$file.lua" || status=1
done
exit $status
