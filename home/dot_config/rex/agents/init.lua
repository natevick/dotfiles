local function config_dir()
  local file = os.getenv("REX_CONFIG")
  if file and file ~= "" then return file:match("^(.*)[/\\]") or "." end
  local base = os.getenv("XDG_CONFIG_HOME")
  if not base or base == "" then base = os.getenv("HOME") .. "/.config" end
  return base .. "/rex"
end

local HELPER = config_dir() .. "/agents/fleet.lua"
local style = rex.tui.style

local STATES = {
  blocked = { rank = 1, mark = "▲", style = style{ fg = "yellow", bold = true } },
  error   = { rank = 2, mark = "✗", style = style{ fg = "red", bold = true } },
  done    = { rank = 3, mark = "✓", style = style{ fg = "green" } },
  working = { rank = 4, mark = "●", style = style{ fg = "blue" } },
  idle    = { rank = 5, mark = "○", style = style{ dim = true } },
}
local OTHER = { rank = 6, mark = "?", style = style{ dim = true } }
local bold, dim, warn, picked = style{ bold = true }, style{ dim = true }, style{ fg = "yellow" }, style{ reverse = true }

local Board = rex.block_type{ name = "vick.agents.board", title = "Agents" }

local function look(pane) return STATES[pane.state] or OTHER end
local function clean(text) return (tostring(text or ""):gsub("%c", " ")) end
local function name_of(pane)
  local title = clean(pane.title)
  return title ~= "" and title or clean(pane.app)
end

local function fleet(args)
  local ran, err = rex.exec(
    { "rex", "--autostart=false", "do", HELPER, "--json", "--args", "-" },
    { stdin = rex.json.encode(args), timeout = 5 })
  if not ran then return nil, err end
  if not ran.ok then return nil, ran.timed_out and "Rex took too long to answer." or clean(ran.stderr) end
  return rex.json.decode(ran.stdout)
end

function Board:refresh()
  local result, err = fleet{ verb = "scan" }
  self.failure = not result and (err or "No answer from Rex.") or nil
  if result then
    local panes = result.panes or {}
    table.sort(panes, function(a, b)
      local x, y = look(a).rank, look(b).rank
      if x ~= y then return x < y end
      local m, n = name_of(a), name_of(b)
      if m ~= n then return m < n end
      return a.block_id < b.block_id
    end)
    self.panes = panes
  end
  self:redraw()
end

function Board:create()
  self.panes = {}
  self:after(0, function() self:refresh() end)
  self:every(2, function() self:refresh() end)
end

function Board:current()
  for i, pane in ipairs(self.panes) do
    if pane.block_id == self.state.picked then return pane, i end
  end
  return self.panes[1], 1
end

function Board:step(by)
  local _, i = self:current()
  local pane = self.panes[math.max(1, math.min(#self.panes, i + by))]
  self.state.picked = pane and pane.block_id
  self.notice = nil
  self:redraw()
end

function Board:go()
  local pane = self:current()
  if not pane then return end
  local result, err = fleet{
    verb = "focus",
    board_id = self.id,
    session_id = pane.session_id,
    window_id = pane.window_id,
    block_id = pane.block_id,
  }
  if not result then
    self.notice = err
  elseif not result.shown then
    self.notice = "Focused in session " .. clean(pane.session) .. ", but the app didn't switch: " .. clean(result.why)
  else
    self.notice = nil
  end
  self:redraw()
end

function Board:answer()
  local pane = self:current()
  if not pane then return end
  if pane.state == "blocked" then
    self.notice = "It's waiting on a prompt. Press enter to go there and answer it."
    return self:redraw()
  end
  local text = self:input{ title = "Reply to " .. name_of(pane) }
  if not text or not text:match("%S") then return end
  local result, err = fleet{ verb = "reply", session_id = pane.session_id, block_id = pane.block_id, text = text }
  self.notice = not result and err or result.refused or ("Sent to " .. name_of(pane) .. ".")
  self:redraw()
end

Board.keys["down"] = function(self) self:step(1) end
Board.keys["up"] = function(self) self:step(-1) end
Board.keys["j"] = Board.keys["down"]
Board.keys["k"] = Board.keys["up"]
Board.keys["enter"] = function(self) self:go() end
Board.keys["r"] = function(self) self:answer() end

function Board:draw(frame)
  local width, height = frame.width, frame.height
  local waiting = 0
  for _, pane in ipairs(self.panes) do
    if look(pane).rank <= 2 then waiting = waiting + 1 end
  end
  frame:print(2, 1, bold("Agents"))
  if waiting > 0 then
    local text = waiting .. " waiting for you"
    frame:print(math.max(10, width - #text), 1, warn(text))
  end

  local names = 8
  for _, pane in ipairs(self.panes) do names = math.max(names, rex.text.width(name_of(pane))) end
  names = math.min(names, math.max(8, math.floor(width * 0.4)))

  local _, at = self:current()
  local rows = math.max(1, height - 4)
  local first = math.max(1, at - rows + 1)
  for i = first, math.min(#self.panes, first + rows - 1) do
    local pane = self.panes[i]
    local state, y = look(pane), 3 + i - first
    local name = rex.text.pad(rex.text.truncate(name_of(pane), names), names)
    local label = rex.text.pad(clean(pane.state), 8)
    local about = pane.msg and clean(pane.msg) or clean(pane.session)
    about = rex.text.truncate(about, math.max(0, width - names - 15))
    if i == at then
      local line = state.mark .. " " .. name .. " " .. label .. " " .. about
      frame:print(2, y, picked(rex.text.pad(line, math.max(0, width - 2))))
    else
      frame:print(2, y, state.style(state.mark), " ", bold(name), " ", state.style(label), " ", dim(about))
    end
  end
  if #self.panes == 0 and not self.failure then frame:print(2, 3, dim("No agents are reporting.")) end

  local foot = self.failure or self.notice
  frame:print(2, height, foot and warn(rex.text.truncate(clean(foot), width - 2))
    or dim("↑↓ choose   enter go   r reply"))
end

Board.methods.list = {
  description = "List the agents on the board, most urgent first.",
  args = {},
  run = function(self) return { panes = self.panes, notice = self.notice, failure = self.failure } end,
}
