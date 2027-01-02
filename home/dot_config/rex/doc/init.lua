local md = require("doc.markdown")
local style = rex.tui.style
local bold, dim, warn = style{ bold = true }, style{ dim = true }, style{ fg = "yellow" }

local MAX_BYTES = 2 * 1024 * 1024
local MAX_WIDTH = 100

local Doc = rex.block_type{ name = "vick.doc.page", title = "Doc" }

local function base(path) return path:match("([^/]+)/*$") or path end

local function read(path)
  local handle, err = io.open(path, "rb")
  if not handle then return nil, err end
  local text, why = handle:read(MAX_BYTES + 1)
  handle:close()
  if why then return nil, why end
  text = text or ""
  if #text > MAX_BYTES then return nil, path .. " is over 2 MB." end
  if text:find("%z") then return nil, path .. " is not a text file." end
  return text
end

local function resolve(target, from)
  target = target:gsub("^file://", ""):gsub("#.*$", ""):gsub("%%(%x%x)", function(hex) return string.char(tonumber(hex, 16)) end)
  if target == "" then return nil end
  if target:sub(1, 2) == "~/" then return os.getenv("HOME") .. target:sub(2) end
  if target:sub(1, 1) == "/" then return target end
  return (from:match("^(.*/)") or "./") .. target
end

function Doc:load()
  local file = self.state.file
  if not file then
    self.failure = "No file yet. Run: rex-pane doc FILE"
    return
  end
  local text, err = read(file)
  if text == self.text and err == self.failure then return end
  self.failure = err
  if text then self.text, self.page = text, nil end
  self:redraw()
end

function Doc:show(file, top)
  self.state.file, self.state.top = file, top or 0
  self.text, self.page, self.notice, self.found = nil, nil, nil, nil
  self:set_title(base(file))
  self:load()
  self:redraw()
end

function Doc:create()
  self.state.back = self.state.back or {}
  self:show(self.state.file or self.options.file, self.state.top)
  self:every(1, function() self:load() end)
end

function Doc:layout(width)
  if not self.page or self.page_width ~= width then
    self.page, self.page_width = md.render(self.text or "", width), width
  end
  return self.page
end

function Doc:limit() return math.max(0, #(self.page and self.page.rows or {}) - (self.body or 1)) end

function Doc:scroll(by)
  self.state.top = math.max(0, math.min(self:limit(), (self.state.top or 0) + by))
  self.notice = nil
  self:redraw()
end

function Doc:head(step)
  local now = (self.state.top or 0) + 1
  local heads = self.page and self.page.heads or {}
  local goal
  if step > 0 then
    for _, at in ipairs(heads) do if at > now then goal = at; break end end
  else
    for _, at in ipairs(heads) do if at < now then goal = at end end
  end
  if goal then self:scroll(goal - now) end
end

function Doc:find(from)
  if not self.query or not self.page then return end
  local rows = self.page.rows
  for n = 1, #rows do
    local at = (from + n - 2) % #rows + 1
    if md.text(rows[at]):lower():find(self.query, 1, true) then
      self.found = at
      self.state.top = math.max(0, math.min(self:limit(), at - 3))
      self.notice = nil
      return self:redraw()
    end
  end
  self.found, self.notice = nil, "Not found: " .. self.query
  self:redraw()
end

function Doc:follow(target)
  if target:match("^https?://") then
    local ran, err = rex.exec({ "rex", "--autostart=false", "open", target }, { timeout = 10, env = { REX_BLOCK = self.id } })
    self.notice = ran and ran.ok and "Opened " .. target or "Couldn't open it: " .. md.clean(err or ran.stderr)
    return self:redraw()
  end
  local file = not target:match("^%a[%w+.-]*:") and resolve(target, self.state.file)
  local text, err
  if file then text, err = read(file) end
  if not text then
    self.notice = err or "Can't open " .. target
    return self:redraw()
  end
  table.insert(self.state.back, { file = self.state.file, top = self.state.top })
  self:show(file)
end

local keys = Doc.keys
keys["j"] = function(self) self:scroll(1) end
keys["down"] = keys["j"]
keys["k"] = function(self) self:scroll(-1) end
keys["up"] = keys["k"]
keys["space"] = function(self) self:scroll(math.max(1, (self.body or 2) - 2)) end
keys["page_down"] = keys["space"]
keys["b"] = function(self) self:scroll(-math.max(1, (self.body or 2) - 2)) end
keys["page_up"] = keys["b"]
keys["g"] = function(self) self:scroll(-math.huge) end
keys["home"] = keys["g"]
keys["shift+g"] = function(self) self:scroll(math.huge) end
keys["end"] = keys["shift+g"]
keys["]"] = function(self) self:head(1) end
keys["["] = function(self) self:head(-1) end
keys["/"] = function(self)
  local query = self:input{ title = "Find", text = self.query }
  if query and query ~= "" then
    self.query = query:lower()
    self:find((self.state.top or 0) + 1)
  end
end
keys["n"] = function(self) self:find((self.found or 0) + 1) end
keys["o"] = function(self)
  local links = self.page and self.page.links or {}
  if #links == 0 then self.notice = "No links here."; return self:redraw() end
  local pick = #links == 1 and "1" or self:input{ title = "Open link 1-" .. #links }
  if not pick or pick == "" then return end
  local target = links[tonumber(pick)]
  if target then return self:follow(target) end
  self.notice = "No link " .. md.clean(pick) .. "."
  self:redraw()
end
keys["backspace"] = function(self)
  local last = table.remove(self.state.back)
  if last then self:show(last.file, last.top) end
end
keys["y"] = function(self)
  if not self.state.file then return end
  self:copy(self.state.file)
  self.notice = "Copied the path."
  self:redraw()
end
keys["q"] = function(self) self:close() end

Doc.on["mouse"] = function(self, ev)
  if ev.kind == "wheel" and ev.dy then self:scroll(ev.dy * 3) end
end

function Doc:draw(frame)
  local width, height = frame.width, frame.height
  self.body = math.max(1, height - 3)
  local page = self:layout(math.max(10, math.min(MAX_WIDTH, width - 3)))
  self.state.top = math.max(0, math.min(self:limit(), self.state.top or 0))
  local top = self.state.top

  local name = md.clean(self.state.file and base(self.state.file) or "Doc")
  local where = #page.rows > self.body and math.floor(100 * math.min(#page.rows, top + self.body) / #page.rows) .. "%" or ""
  frame:print(2, 1, bold(rex.text.truncate(name, math.max(1, width - 8))))
  if where ~= "" then frame:print(math.max(1, width - #where), 1, dim(where)) end

  for n = 1, self.body do
    local row = page.rows[top + n]
    if not row then break end
    md.print(frame, 2, n + 2, row, self.found == top + n and { reverse = true } or nil)
  end

  local foot = self.failure or self.notice
  frame:print(2, height, foot and warn(rex.text.truncate(md.clean(foot), width - 2))
    or dim(rex.text.truncate("↑↓ scroll  [ ] heading  / find  o link" .. (#self.state.back > 0 and "  ⌫ back" or "") .. "  y path  q close", width - 2)))
end

Doc.methods.open = {
  description = "Show a file in this block. The path must be absolute.",
  args = { file = "string" },
  run = function(self, args)
    if args.file:sub(1, 1) ~= "/" then error("file must be an absolute path", 0) end
    local text, err = read(args.file)
    if not text then error(err, 0) end
    if args.file ~= self.state.file then
      if self.state.file then table.insert(self.state.back, { file = self.state.file, top = self.state.top }) end
      self:show(args.file)
    end
    return { file = args.file }
  end,
}

Doc.methods.status = {
  description = "Report the file on screen, the scroll position and any error.",
  args = {},
  run = function(self)
    return { file = self.state.file, top = self.state.top, rows = self.page and #self.page.rows, failure = self.failure }
  end,
}
