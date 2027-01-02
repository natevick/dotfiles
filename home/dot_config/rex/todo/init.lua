local md = require("doc.markdown")
local list = require("todo.list")
local style = rex.tui.style
local bold, dim, warn = style{ bold = true }, style{ dim = true }, style{ fg = "yellow" }

local DEFAULT = os.getenv("HOME") .. "/nate-todo/LIST.md"
local CHANGED = "The list changed underneath you, so nothing was written. Try again."

local Todo = rex.block_type{ name = "vick.todo.list", title = "To do" }

local function read(path)
  local handle, err = io.open(path, "rb")
  if not handle then return nil, err end
  local text, why = handle:read("*a")
  handle:close()
  return text, why
end

local function write(path, text)
  local temp = path .. ".rex-" .. tostring(os.time()) .. "-" .. math.random(1e9)
  local handle, err = io.open(temp, "wb")
  if not handle then return nil, err end
  local ok, why = handle:write(text)
  local closed, late = handle:close()
  if not ok or not closed then
    os.remove(temp)
    return nil, why or late or "the write failed"
  end
  local moved, problem = os.rename(temp, path)
  if not moved then os.remove(temp) end
  return moved, problem
end

local function join(lines) return #lines > 0 and table.concat(lines, "\n") .. "\n" or "" end

function Todo:load()
  local text, err = read(self.file)
  if text == self.text and err == self.failure then return end
  self.failure = err
  if text then
    local held = self:current()
    self.text = text
    self.lines, self.entries = list.parse(text)
    local again = held and list.locate(self.entries, held)
    if again then self.state.line = again.line end
    self.rows = nil
  end
  self:redraw()
end

function Todo:create()
  self.file = self.options.file or DEFAULT
  self.lines, self.entries = {}, {}
  self:load()
  self:every(1, function() self:load() end)
end

function Todo:items()
  local out = {}
  for _, entry in ipairs(self.entries) do if entry.kind == "item" then out[#out + 1] = entry end end
  return out
end

function Todo:current()
  local best
  for i, item in ipairs(self:items()) do
    if not best or item.line <= (self.state.line or 0) then best = { item, i } end
  end
  if best then return best[1], best[2] end
end

function Todo:step(by)
  local items = self:items()
  local _, at = self:current()
  if not at then return end
  self.state.line = items[math.max(1, math.min(#items, at + by))].line
  self.notice = nil
  self:redraw()
end

function Todo:change(item, edit, said)
  local before, err = read(self.file)
  if not before and item then
    self.notice = err
    return self:redraw()
  end
  local lines, entries = list.parse(before or "")
  local target = item and list.locate(entries, item)
  if item and not target then
    self:load()
    self.notice = CHANGED
    return self:redraw()
  end
  local after, line = edit(lines, target, entries)
  local text = join(after)
  local ok, why = write(self.file, text)
  if not ok then
    self.notice = "Couldn't save: " .. tostring(why)
    return self:redraw()
  end
  self.undo = { before = before or "", after = text }
  self:load()
  if line then self.state.line = line end
  self.notice = said
  self:redraw()
  return true
end

local function typed(self, title, text)
  local answer = self:input{ title = title, text = text }
  answer = answer and md.clean((answer:gsub("[\r\n]+", " "))):match("^%s*(.-)%s*$")
  return answer ~= "" and answer or nil
end

local keys = Todo.keys
keys["j"] = function(self) self:step(1) end
keys["down"] = keys["j"]
keys["k"] = function(self) self:step(-1) end
keys["up"] = keys["k"]
keys["g"] = function(self) self:step(-math.huge) end
keys["shift+g"] = function(self) self:step(math.huge) end
keys["space"] = function(self)
  local item = self:current()
  if item then self:change(item, list.toggle) end
end
keys["x"] = keys["space"]
keys["a"] = function(self)
  local item = self:current()
  local text = typed(self, "Add")
  if text then
    self:change(item, function(lines, target, entries) return list.add(lines, entries, target, text) end)
  end
end
keys["e"] = function(self)
  local item = self:current()
  local text = item and typed(self, "Edit", item.text)
  if text and text ~= item.text then
    self:change(item, function(lines, target) return list.edit(lines, target, text) end)
  end
end
keys["r"] = function(self)
  local item = self:current()
  local text = item and typed(self, "Reply")
  if text then
    self:change(item, function(lines, target) return list.note(lines, target, text) end, "Saved under the item. Norm sees it on the next read.")
  end
end
keys["d"] = function(self)
  local item = self:current()
  if item then self:change(item, list.remove, "Deleted. Press u to undo.") end
end
keys["u"] = function(self)
  local undo = self.undo
  if not undo then return end
  if read(self.file) ~= undo.after then
    self.notice = CHANGED
  else
    local ok, why = write(self.file, undo.before)
    self.undo, self.notice = not ok and undo or nil, ok and "Undone." or "Couldn't save: " .. tostring(why)
    self:load()
  end
  self:redraw()
end
keys["h"] = function(self)
  self.state.hide = not self.state.hide
  self.rows = nil
  self:redraw()
end

local function target_of(item)
  local links = {}
  md.spans(item.text .. " " .. table.concat(item.notes, " "), nil, links)
  if links[1] then return links[1] end
  for path in (item.text .. " " .. table.concat(item.notes, " ")):gmatch("~?/[%w%._%-/]+%.%w+") do
    return path:gsub("^~", os.getenv("HOME")), nil
  end
end

keys["enter"] = function(self)
  local item = self:current()
  local target = item and target_of(item)
  if not target then
    self.notice = "No link or file in this item."
    return self:redraw()
  end
  local argv = target:match("^https?://") and { "rex", "--autostart=false", "open", target }
    or { os.getenv("HOME") .. "/.local/bin/rex-pane", "doc", target }
  local ran, err = rex.exec(argv, { timeout = 10, env = { REX_BLOCK = self.id } })
  self.notice = ran and ran.ok and "Opened " .. target or "Couldn't open it: " .. md.clean(err or ran.stderr)
  self:redraw()
end
keys["q"] = function(self) self:close() end

Todo.on["mouse"] = function(self, ev)
  if ev.kind == "wheel" and ev.dy then return self:step(ev.dy) end
  if ev.kind == "press" and ev.button == "left" and self.rows then
    local row = self.rows[(self.top or 0) + ev.y - 2]
    if row and row.line then
      self.state.line = row.line
      self:redraw()
    end
  end
end

local GREY = { dim = true }

function Todo:layout(width)
  local rows = {}
  local function put(spans, lead, hang, line)
    for n, row in ipairs(md.wrap(spans, width - md.width(lead))) do
      local full = {}
      for _, part in ipairs(n == 1 and lead or hang) do full[#full + 1] = part end
      for _, part in ipairs(row) do full[#full + 1] = part end
      rows[#rows + 1] = { spans = full, line = line }
    end
  end
  for _, entry in ipairs(self.entries) do
    if entry.kind == "heading" and not entry.top then
      if #rows > 0 then rows[#rows + 1] = { spans = {} } end
      put(md.spans(entry.text, { fg = "bright_blue", bold = true }), {}, {})
    elseif entry.kind == "text" then
      put(md.spans(entry.text, GREY), {}, {})
    elseif entry.kind == "item" and not (entry.done and self.state.hide) then
      local pad = (" "):rep(math.min(entry.depth, 8))
      local lead = { { text = pad .. (entry.done and "☑ " or "☐ "), fields = { fg = entry.done and "green" or "yellow" } } }
      local hang = { { text = pad .. "  ", fields = {} } }
      put(md.spans(entry.text, entry.done and { dim = true, strikethrough = true } or {}), lead, hang, entry.line)
      for _, note in ipairs(entry.notes) do put(md.spans(note, { fg = "cyan" }), hang, hang, entry.line) end
    end
  end
  return rows
end

function Todo:draw(frame)
  local width, height = frame.width, frame.height
  local body, room = math.max(1, height - 3), math.max(10, width - 3)
  if not self.rows or self.rows_width ~= room then self.rows, self.rows_width = self:layout(room), room end

  local open, done = 0, 0
  for _, item in ipairs(self:items()) do if item.done then done = done + 1 else open = open + 1 end end
  local count = open .. " open" .. (done > 0 and ", " .. done .. " done" or "")
  frame:print(2, 1, bold("To do"))
  frame:print(math.max(9, width - #count), 1, open > 0 and warn(count) or dim(count))

  local now = self:current()
  local first, last
  for n, row in ipairs(self.rows) do
    if now and row.line == now.line then first, last = first or n, n end
  end
  local top = self.top or 0
  if first then
    if last > top + body then top = last - body end
    if first - 1 < top then top = first - 1 end
    if first <= 3 then top = 0 end
  end
  top = math.max(0, math.min(math.max(0, #self.rows - body), top))
  self.top = top

  for n = 1, body do
    local row = self.rows[top + n]
    if not row then break end
    local on = now and row.line == now.line
    if on then frame:print(1, n + 2, warn("▎")) end
    md.print(frame, 2, n + 2, row.spans, on and { bold = true, dim = false } or nil)
  end
  if #self.rows == 0 and not self.failure then frame:print(2, 3, dim("Nothing is waiting on you.")) end

  local foot = self.failure or self.notice
  frame:print(2, height, foot and warn(rex.text.truncate(md.clean(foot), width - 2))
    or dim(rex.text.truncate("space tick  r reply  ⏎ open  a add  e edit  d delete  u undo  h hide done", width - 2)))
end

Todo.methods.list = {
  description = "List the items, with their headings, notes and whether each is done.",
  args = {},
  run = function(self)
    self:load()
    local out, heading = {}, nil
    for _, entry in ipairs(self.entries) do
      if entry.kind == "heading" then heading = entry.text end
      if entry.kind == "item" then
        out[#out + 1] = { text = entry.text, done = entry.done, heading = heading, line = entry.line, notes = rex.json.array(entry.notes) }
      end
    end
    return { file = self.file, items = rex.json.array(out), failure = self.failure, notice = self.notice }
  end,
}
