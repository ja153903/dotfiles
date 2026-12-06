-- Where a new block opens: its own tab, a split beside the focused pane, or a floating pane.
-- Each takes the action's ctx, a label, and a rex.layout, and returns rex.session's result.

return {
  tab = function(_, label, layout)
    return rex.session.new_window{ window_label = label, layout = layout }
  end,
  split = function(ctx, _, layout)
    return rex.session.new_split{
      anchor_id = ctx.block_id, direction = "horizontal", side = "after", focus = true, layout = layout,
    }
  end,
  float = function(_, _, layout)
    return rex.session.new_layer{ bounds = { 0.1, 0.1, 0.8, 0.8 }, focus = true, layout = layout }
  end,
}
