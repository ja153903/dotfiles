-- The agent board as a floating panel over the current tab: the first toggle opens it, later
-- toggles minimize or restore it, so the board keeps running and stays current between peeks.

local M = {}

M.label = "Agents panel"

local shell = "com.superlogical.terminal.shell"

-- The floating layer in window that holds a block matching pred, or nil.
local function layer_where(window, pred)
	for _, layer in ipairs(window.layers or {}) do
		if layer.kind ~= "tiled" then
			for _, block in ipairs(layer.blocks or {}) do
				if pred(block) then
					return layer
				end
			end
		end
	end
	return nil
end

local function window_of(view, window_id)
	for _, window in ipairs(view.windows or {}) do
		if window.window_id == window_id then
			return window
		end
	end
	return nil
end

local function board_command(client_id)
	local board = os.getenv("HOME") .. "/.config/rex/ui/agents/board.lua"
	-- A script has no client of its own; name this one so the board can switch its sessions.
	if client_id then
		return { "rex", "-C", client_id, "do", board, "--all" }
	end
	return { "rex", "do", board, "--all" }
end

local function open(client_id)
	return rex.session.new_layer({
		bounds = { 0.1, 0.1, 0.8, 0.8 },
		focus = true,
		layout = rex.layout.block({ flavor = shell, label = M.label, options = { command = board_command(client_id) } }),
	})
end

-- Toggle the board in the action's active window. One board per tab.
-- ponytail: per-window boards; share one across tabs if several running boards ever cost much.
function M.toggle(ctx)
	local view = rex.session.view({})
	local window = view and window_of(view, view.active_window_id)
	local layer = window and layer_where(window, function(block)
		return block.label == M.label
	end)
	local err
	if layer == nil then
		_, err = open(ctx.client_id)
	elseif layer.state == "minimized" then
		_, err = rex.session.set_layer_state({ layer_id = layer.layer_id, state = "normal", focus = true })
	else
		_, err = rex.session.set_layer_state({ layer_id = layer.layer_id, state = "minimized" })
	end
	if err ~= nil then
		rex.log("warn", "agents panel: " .. tostring(err))
	end
end

-- Close every board in every session, so the next open runs the current board.lua and label.
-- Returns how many were closed. Boards opened under an older M.label aren't found.
function M.close_all()
	-- Without this, calls on sessions other than the action's fail with 409 "not attached".
	local result, err = rex.call("session.attach_all", { event_scope = "session" })
	if result == nil then
		rex.log("warn", "agents panel: " .. tostring(err))
		return 0
	end
	local closed = 0
	for _, session in ipairs(result.sessions or {}) do
		local view = rex.call("session.view", { session_id = session.session_id })
		for _, window in ipairs(view and view.windows or {}) do
			local layer = layer_where(window, function(block)
				return block.label == M.label
			end)
			if layer then
				rex.call("session.close_layer", { session_id = session.session_id, layer_id = layer.layer_id })
				closed = closed + 1
			end
		end
	end
	return closed
end

-- Close every board, then open a fresh one in the action's active window.
function M.restart(ctx)
	M.close_all()
	local _, err = open(ctx.client_id)
	if err ~= nil then
		rex.log("warn", "agents panel: " .. tostring(err))
	end
end

-- Minimize the floating layer holding block_id. Returns false when the block isn't floating, as
-- when the board runs in a tab of its own.
function M.hide(block_id)
	local view = rex.session.view({})
	for _, window in ipairs(view and view.windows or {}) do
		local layer = layer_where(window, function(block)
			return block.block_id == block_id
		end)
		if layer then
			rex.session.set_layer_state({ layer_id = layer.layer_id, state = "minimized" })
			return true
		end
	end
	return false
end

return M
