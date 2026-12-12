-- One review session at a time. `current` is nil when no review is open.
return {
  current = nil,
  -- list: 'auto' uses the snacks.nvim picker when present, 'panel' always uses the split.
  -- box_min_lines / box_max_lines: the comment box grows between these heights, then scrolls.
  config = { prefix = '<leader>r', list = 'auto', box_min_lines = 4, box_max_lines = 20, resize_step = 2 },
}
