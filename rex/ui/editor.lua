-- Open Neovim in the focused pane's directory, in a new tab, a split, or a floating pane.

local ops = require("ui.agents.ops")
local place = require("ui.place")

local shell = "com.superlogical.terminal.shell"

local function open(where)
  return function(ctx)
    local dir = ops.cwd(ctx) or os.getenv("HOME")
    local label = "nvim · " .. dir:match("([^/]+)/*$")
    local layout = rex.layout.block{ flavor = shell, label = label, options = { cwd = dir, command = { "nvim" } } }
    local _, err = place[where](ctx, label, layout)
    if err ~= nil then error(err, 0) end
  end
end

local function action(name, title, where)
  rex.action{ name = name, title = title, keywords = "editor nvim neovim vim", run = open(where) }
end

action("editor", "Open Neovim in Tab", "tab")
action("editor_split", "Open Neovim in Split", "split")
action("editor_float", "Open Neovim in Floating Pane", "float")
