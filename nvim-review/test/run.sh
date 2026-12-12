#!/bin/sh
# Needs Neovim >= 0.10 and git. Run from anywhere.
here=$(cd "$(dirname "$0")/.." && pwd)
exec nvim --headless -u NONE --cmd "set rtp+=$here" -l "$here/test/run.lua"
