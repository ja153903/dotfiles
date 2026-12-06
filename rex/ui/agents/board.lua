-- A live board of every agent. Not loaded by init.lua: it is a script, run in a floating panel by
-- the agents_board action (or by hand: rex do ~/.config/rex/ui/agents/board.lua --all).

package.path = os.getenv("HOME") .. "/.config/rex/?.lua;" .. os.getenv("HOME") .. "/.config/rex/?/init.lua;" .. package.path

local fn = require("ui.fn")
local model = require("ui.agents.model")
local ops = require("ui.agents.ops")
local panel = require("ui.agents.panel")

local color = { blocked = "33", error = "31", done = "32", working = "34", idle = "90" }

local agents = {}
local selected_id = nil -- the selected agent's block_id, so the cursor survives a refresh
local closing = nil -- the agent waiting on a y/n before it is closed
local rows, cols = 24, 80

-- The pane's tty. The key reader is detached, so it has no controlling terminal of its own.
local tty = "/dev/" .. rex.exec({ "sh", "-c", "ps -o tty= -p $PPID" }).stdout:gsub("%s", "")

do
  local size = rex.exec({ "sh", "-c", 'stty size <"$0"', tty }).stdout
  local r, c = size:match("(%d+) (%d+)")
  rows, cols = tonumber(r) or rows, tonumber(c) or cols
end

-- An ISO 8601 time, such as 2026-12-05T09:50:33.73-05:00, as seconds since the epoch.
local function epoch(iso)
  local y, mo, d, h, mi, s, sign, oh, om = (iso or ""):match(
    "^(%d+)-(%d+)-(%d+)T(%d+):(%d+):(%d+)[%.%d]*([Z+-]?)(%d*):?(%d*)")
  if y == nil then return nil end
  local offset = (sign == "" or sign == "Z") and 0 or (tonumber(oh) * 3600 + tonumber(om) * 60) * (sign == "-" and -1 or 1)
  -- os.time reads the fields as local time; shift by the local offset, then by the record's.
  local now = os.time()
  local local_offset = os.difftime(now, os.time(os.date("!*t", now)))
  return os.time{ year = y, month = mo, day = d, hour = h, min = mi, sec = s } + local_offset - offset
end

local function age(iso)
  local t = epoch(iso)
  if t == nil then return "" end
  local secs = math.max(0, os.time() - t)
  if secs < 60 then return secs .. "s" end
  if secs < 3600 then return math.floor(secs / 60) .. "m" end
  if secs < 86400 then return math.floor(secs / 3600) .. "h" end
  return math.floor(secs / 86400) .. "d"
end

-- Cut or pad text to exactly width columns, counting UTF-8 characters rather than bytes.
local function fit(text, width)
  local out, n = {}, 0
  for ch in (text or ""):gsub("[%c]", " "):gmatch("[%z\1-\127\194-\244][\128-\191]*") do
    if n == width then
      out[#out] = "…"
      break
    end
    out[#out + 1], n = ch, n + 1
  end
  return table.concat(out) .. string.rep(" ", width - n)
end

local function selected_index()
  for i, agent in ipairs(agents) do
    if agent.block_id == selected_id then return i end
  end
  return #agents > 0 and 1 or nil
end

local function selected()
  local i = selected_index()
  return i and agents[i]
end

local function render()
  local out = { "\27[H\27[2J" }
  local waiting = #fn.filter(agents, model.needs_you)
  out[#out + 1] = string.format("\27[1m Agents\27[0m  %d running · \27[33m%d need you\27[0m  \27[90m%s\27[0m\r\n\r\n",
    #agents, waiting, os.date("%H:%M:%S"))

  if #agents == 0 then
    out[#out + 1] = " \27[90mNo agents. cmd+s c starts one.\27[0m\r\n"
  end

  local title_w = math.max(10, math.floor((cols - 34) * 0.45))
  local msg_w = math.max(0, cols - 34 - title_w - 16)
  local current = selected_index()
  for i, agent in ipairs(agents) do
    if i > rows - 5 then break end
    local line = string.format(" %s \27[%sm● %s\27[0m %s %s %s \27[90m%s %s\27[0m",
      i == current and "\27[1m▸" or " ",
      color[agent.state] or "0", fit(agent.state, 8), fit(age(agent.updated_at), 4),
      fit(model.provider_name(agent.app), 7),
      fit(model.to_item(agent).title, title_w),
      fit(agent.session_label, 16), fit(agent.msg, msg_w))
    out[#out + 1] = (i == current and "\27[7m" .. line or line) .. "\27[0m\r\n"
  end

  local footer = closing and string.format("\27[31mClose %s? y/n\27[0m", model.to_item(closing).title)
    or rex.client_id == nil and "\27[31mNo Rex app named, so enter and click can't switch sessions: run with rex -C CLIENT do …\27[0m"
    or "\27[90mj/k move · enter/click go · r review · x close · n next needing you · q hide · ^C quit\27[0m"
  out[#out + 1] = string.format("\27[%d;1H %s", rows, footer)
  io.write(table.concat(out))
  io.flush()
end

local function refresh()
  agents = model.list()
  render()
end

-- Many events arrive together (one status change can bring a title change), so refresh once.
local pending = nil
local function schedule()
  if pending and pending:active() then return end
  pending = rex.after(0.15, refresh)
end

local function move(delta)
  local i = selected_index()
  if i == nil then return end
  i = math.max(1, math.min(#agents, i + delta))
  selected_id = agents[i].block_id
  render()
end

local reader

-- Get the panel out of the way before jumping, or it stays floating over the tab it was opened in.
local function go(agent)
  panel.hide(rex.block_id)
  ops.focus(agent)
end

local function quit()
  io.write("\27[?1000l\27[?1006l\27[?25h\27[?1049l")
  io.flush()
  rex.exec({ "sh", "-c", 'stty sane <"$0"', tty }) -- os.execute raises in Rex
  if reader then reader:kill() end
  rex.stop(0)
end

local function on_key(key)
  if closing then
    if key == "y" then ops.close(closing) end
    closing = nil
    return render()
  end
  local agent = selected()
  if key == "\3" then return quit() end
  if key == "q" then
    if not panel.hide(rex.block_id) then quit() end
    return
  end
  if key == "j" or key == "\27[B" then return move(1) end
  if key == "k" or key == "\27[A" then return move(-1) end
  if key == "n" then
    local next_agent = fn.find(agents, model.needs_you)
    if next_agent then selected_id = next_agent.block_id; render(); go(next_agent) end
    return
  end
  if agent == nil then return end
  if key == "\r" then return go(agent) end
  if key == "r" then return ops.review(agent) end
  if key == "x" then closing = agent; return render() end
end

-- An SGR mouse report. Agents are drawn from screen row 3, under the header and a blank line.
local function on_mouse(button, row, released)
  if button == 64 then return move(-1) end -- wheel up
  if button == 65 then return move(1) end -- wheel down
  if button ~= 0 or released or closing then return end
  local agent = agents[row - 2]
  if agent == nil or row - 2 > rows - 5 then return end
  selected_id = agent.block_id
  render()
  go(agent)
end

-- Bytes read from the pane but not yet handled. dd hands them over one at a time, so an escape
-- sequence can arrive in pieces.
local input = ""

-- Handles the next whole key or mouse report at the start of input. Returns false while what's
-- there is only the start of an escape sequence.
local function take_input()
  local button, row, kind = input:match("^\27%[<(%d+);%d+;(%d+)([Mm])")
  if button then
    input = input:gsub("^\27%[<[%d;]+[Mm]", "")
    on_mouse(tonumber(button), tonumber(row), kind == "m")
    return true
  end
  if input:find("^\27%[<[%d;]*$") or input == "\27" or input == "\27[" then return false end
  local arrow = input:match("^\27%[%a")
  local key = arrow or input:sub(1, 1)
  input = input:sub(#key + 1)
  on_key(key)
  return true
end

-- Reads keys from the pane. It is detached so it outlives the top level, and it never sees EOF on
-- the tty. When the pane closes, rex do keeps running and its API calls hang, so it can't notice;
-- a background loop watches the pane from outside and ends both the script and the reader.
local script_pid = rex.exec({ "sh", "-c", "echo $PPID" }).stdout:gsub("%s", "")
local read_keys = '(while kill -0 "$1" 2>/dev/null && rex block inspect "$2" >/dev/null 2>&1; do sleep 2; done; '
  .. 'kill "$1" $$ 2>/dev/null) & stty raw -echo <"$0"; exec dd bs=1 <"$0" 2>/dev/null'
reader = rex.exec.start({ "sh", "-c", read_keys, tty, script_pid, rex.block_id }, {
  detach = true,
  stdout = function(data)
    input = input .. data
    -- API calls that wait on Rex (focusing an agent) never return inside this callback, so handle
    -- the input from a timer instead.
    rex.after(0, function()
      while input ~= "" do
        if not take_input() then break end
      end
    end)
  end,
})

for _, event in ipairs{
  "terminal.program_status_changed", "terminal.program_status_removed", "terminal.title_changed",
  "block_closed", "session_destroyed",
} do
  rex.on(event, schedule)
end

rex.on("terminal.size_changed", function(_, ev)
  if ev.block_id ~= rex.block_id then return end
  rows, cols = ev.rows, ev.columns
  render()
end)

rex.every(15, render) -- keep the ages current

io.write("\27[?1049h\27[?25l\27[?1000h\27[?1006h") -- alternate screen, no cursor, SGR mouse clicks
-- After the top level returns, rex do prints a "listening" line; draw over it.
rex.after(0.1, refresh)
