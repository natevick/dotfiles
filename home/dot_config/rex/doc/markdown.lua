local style = rex.tui.style
local M = {}

local PLAIN = {}
local HEADING = {
  { fg = "bright_magenta", bold = true, underline = true },
  { fg = "bright_blue", bold = true },
  { fg = "bright_cyan", bold = true },
}
local CODE = { fg = "yellow" }
local DIM = { dim = true }

local cache = {}
local function paint(fields, text)
  local names = {}
  for name, value in pairs(fields) do names[#names + 1] = name .. "=" .. tostring(value) end
  if #names == 0 then return text end
  table.sort(names)
  local id = table.concat(names, ",")
  cache[id] = cache[id] or style(fields)
  return cache[id](text)
end
M.paint = paint

local function with(base, extra)
  local merged = {}
  for k, v in pairs(base) do merged[k] = v end
  for k, v in pairs(extra) do merged[k] = v end
  return merged
end

function M.clean(text)
  return (tostring(text or ""):gsub("\t", "    "):gsub("%c", ""))
end

function M.lines(text)
  local out = {}
  for line in (text:gsub("\r\n", "\n") .. "\n"):gmatch("(.-)\n") do out[#out + 1] = line end
  if out[#out] == "" then out[#out] = nil end
  return out
end

local function word_at(text, i)
  return i >= 1 and i <= #text and text:sub(i, i):match("[%w_]") ~= nil
end

local function closing(text, mark, from)
  local at = from
  while true do
    local s = text:find(mark, at, true)
    if not s then return nil end
    local tight = s > from and not text:sub(s - 1, s - 1):match("%s")
    if tight and not (mark == "_" and word_at(text, s + 1)) then return s end
    at = s + 1
  end
end

local MARKS = {
  { "**", { bold = true } }, { "__", { bold = true } }, { "~~", { strikethrough = true } },
  { "*", { italic = true } }, { "_", { italic = true } },
}

local function add_link(links, target)
  if not links then return nil end
  for i, known in ipairs(links) do if known == target then return i end end
  links[#links + 1] = target
  return #links
end

local function inline(text, base, links, out)
  local i, plain = 1, {}
  local function flush()
    if #plain > 0 then out[#out + 1] = { text = table.concat(plain), fields = base } end
    plain = {}
  end
  while i <= #text do
    local rest, ch, took = text:sub(i), text:sub(i, i), nil
    if ch == "\\" and rest:match("^\\%p") then
      plain[#plain + 1] = rest:sub(2, 2)
      took = 2
    elseif ch == "`" then
      local ticks = rest:match("^`+")
      local e = text:find(ticks, i + #ticks, true)
      if e then
        flush()
        out[#out + 1] = { text = text:sub(i + #ticks, e - 1), fields = with(base, CODE) }
        took = e + #ticks - i
      end
    elseif ch == "[" or rest:sub(1, 2) == "![" then
      local label, target = rest:match("^!?(%b[])(%b())")
      if label then
        flush()
        local url = target:sub(2, -2):match("^%s*<?([^%s>]*)")
        inline(label:sub(2, -2), with(base, { fg = "cyan", underline = true }), nil, out)
        local n = url ~= "" and add_link(links, url)
        if n then out[#out + 1] = { text = "[" .. n .. "]", fields = with(base, DIM) } end
        took = #rest:match("^!?%b[]%b()")
      end
    elseif rest:match("^<?https?://") then
      local open = ch == "<" and "<" or ""
      local url = rest:sub(#open + 1):match("^[^%s<>`]+"):gsub("[%.,;:!%?%)%]'\"%*]+$", "")
      flush()
      out[#out + 1] = { text = url, fields = with(base, { fg = "cyan", underline = true }) }
      local n = add_link(links, url)
      if n then out[#out + 1] = { text = "[" .. n .. "]", fields = with(base, DIM) } end
      took = #open + #url
      if open ~= "" and rest:sub(took + 1, took + 1) == ">" then took = took + 1 end
    elseif not (ch == "_" and word_at(text, i - 1)) then
      for _, mark in ipairs(MARKS) do
        local token = mark[1]
        if rest:sub(1, #token) == token and not rest:sub(#token + 1, #token + 1):match("^%s?$") then
          local e = closing(text, token, i + #token)
          if e then
            flush()
            inline(text:sub(i + #token, e - 1), with(base, mark[2]), links, out)
            took = e + #token - i
            break
          end
        end
      end
    end
    if not took then
      plain[#plain + 1] = ch
      took = 1
    end
    i = i + took
  end
  flush()
  return out
end

function M.spans(text, base, links) return inline(M.clean(text), base or PLAIN, links, {}) end

local function pieces(text, width)
  local out, now, used = {}, {}, 0
  for ch in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
    local w = rex.text.width(ch)
    if used + w > width and #now > 0 then
      out[#out + 1] = table.concat(now)
      now, used = {}, 0
    end
    now[#now + 1] = ch
    used = used + w
  end
  if #now > 0 then out[#out + 1] = table.concat(now) end
  return out
end

function M.wrap(spans, width)
  width = math.max(1, width)
  local rows, row, used, gap = {}, {}, 0, nil
  local function newline() rows[#rows + 1] = row; row, used, gap = {}, 0, nil end
  local function put(word)
    for _, part in ipairs(word) do row[#row + 1] = part; used = used + rex.text.width(part.text) end
  end
  local word, size = {}, 0
  local function finish()
    if #word == 0 then return end
    if used > 0 and used + (gap and 1 or 0) + size > width then newline() end
    if gap and used > 0 then put{ gap } end
    gap = nil
    if size <= width then
      put(word)
    else
      for _, part in ipairs(word) do
        for _, piece in ipairs(pieces(part.text, width)) do
          if used > 0 and used + rex.text.width(piece) > width then newline() end
          put{ { text = piece, fields = part.fields } }
        end
      end
    end
    word, size = {}, 0
  end
  for _, span in ipairs(spans) do
    for space, solid in span.text:gmatch("(%s*)(%S*)") do
      if space ~= "" then finish(); gap = { text = " ", fields = span.fields } end
      if solid ~= "" then
        word[#word + 1] = { text = solid, fields = span.fields }
        size = size + rex.text.width(solid)
      end
    end
  end
  finish()
  if #row > 0 or #rows == 0 then rows[#rows + 1] = row end
  return rows
end

function M.width(row)
  local n = 0
  for _, part in ipairs(row) do n = n + rex.text.width(part.text) end
  return n
end

function M.print(frame, x, y, row, over)
  local out = {}
  for i, part in ipairs(row) do out[i] = paint(over and with(part.fields, over) or part.fields, part.text) end
  if #out > 0 then frame:print(x, y, unpack(out)) end
end

function M.text(row)
  local out = {}
  for i, part in ipairs(row) do out[i] = part.text end
  return table.concat(out)
end

local function split_row(line)
  local cells, now, code = {}, {}, false
  line = line:gsub("^%s*|", ""):gsub("|%s*$", "")
  local i = 1
  while i <= #line do
    local ch = line:sub(i, i)
    if ch == "\\" and line:sub(i + 1, i + 1) == "|" then
      now[#now + 1] = "|"
      i = i + 1
    elseif ch == "|" and not code then
      cells[#cells + 1] = table.concat(now)
      now = {}
    else
      if ch == "`" then code = not code end
      now[#now + 1] = ch
    end
    i = i + 1
  end
  cells[#cells + 1] = table.concat(now)
  for n, cell in ipairs(cells) do cells[n] = cell:match("^%s*(.-)%s*$") end
  return cells
end

local function is_rule(line)
  return line and line:find("|", 1, true) and line:find("-", 1, true) and line:match("^[%s|:%-]+$") ~= nil
end

local function table_rows(raw, width, links, emit)
  local cols, grid = 0, {}
  for r, line in ipairs(raw) do
    grid[r] = {}
    for c, cell in ipairs(split_row(line)) do
      grid[r][c] = M.spans(cell, r == 1 and { bold = true } or PLAIN, links)
      cols = math.max(cols, c)
    end
  end
  local want, total = {}, 0
  for c = 1, cols do
    want[c] = 1
    for r = 1, #grid do want[c] = math.max(want[c], grid[r][c] and M.width(grid[r][c]) or 0) end
    total = total + want[c]
  end
  local room = math.max(cols, width - 3 * (cols - 1))
  while total > room do
    local widest = 1
    for c = 2, cols do if want[c] > want[widest] then widest = c end end
    if want[widest] <= 1 then break end
    want[widest] = want[widest] - 1
    total = total - 1
  end
  for r = 1, #grid do
    local cells, tall = {}, 1
    for c = 1, cols do
      cells[c] = M.wrap(grid[r][c] or {}, want[c])
      tall = math.max(tall, #cells[c])
    end
    for n = 1, tall do
      local row = {}
      for c = 1, cols do
        local cell = cells[c][n] or {}
        for _, part in ipairs(cell) do row[#row + 1] = part end
        if c < cols then
          row[#row + 1] = { text = (" "):rep(want[c] - M.width(cell)), fields = PLAIN }
          row[#row + 1] = { text = " │ ", fields = DIM }
        end
      end
      emit(row)
    end
    if r == 1 then
      local bars = {}
      for c = 1, cols do bars[c] = ("─"):rep(want[c]) end
      emit{ { text = table.concat(bars, "─┼─"), fields = DIM } }
    end
  end
end

local function item_of(line)
  local indent, mark, body = line:match("^(%s*)([%-%*%+])%s+(.*)$")
  if not indent then indent, mark, body = line:match("^(%s*)(%d+[%.%)])%s+(.*)$") end
  return indent, mark, body
end

local function is_hr(line)
  local tight = line:gsub("%s", "")
  return #tight >= 3 and (tight:match("^%-+$") or tight:match("^%*+$") or tight:match("^_+$")) ~= nil
end

local function starts_block(lines, i)
  local line = lines[i]
  return line:match("^%s*$") or line:match("^#+%s") or line:match("^%s*```") or line:match("^%s*~~~")
    or line:match("^%s*>") or item_of(line) or is_hr(line) or is_rule(lines[i + 1])
end

function M.render(text, width)
  local lines, rows, links, heads = M.lines(text), {}, {}, {}
  local function emit(row) rows[#rows + 1] = row end
  local function gap() if #rows > 0 and #rows[#rows] > 0 then emit{} end end
  local function block(spans, lead, hang)
    local pad = M.width(lead)
    for n, row in ipairs(M.wrap(spans, width - pad)) do
      local full = {}
      for _, part in ipairs(n == 1 and lead or hang) do full[#full + 1] = part end
      for _, part in ipairs(row) do full[#full + 1] = part end
      emit(full)
    end
  end

  local i = 1
  if lines[1] == "---" then
    for e = 2, #lines do
      if lines[e] == "---" then
        for n = 2, e - 1 do block({ { text = M.clean(lines[n]), fields = DIM } }, {}, {}) end
        i = e + 1
        break
      end
    end
  end

  local nested = false
  while i <= #lines do
    local line = lines[i]
    local hashes, title = line:match("^(#+)%s+(.-)%s*#*%s*$")
    local fence = line:match("^%s*(```+)") or line:match("^%s*(~~~+)")
    local indent, mark, body = item_of(line)
    if line:match("^%s*$") then
      gap()
      nested = false
      i = i + 1
    elseif hashes and #hashes <= 6 then
      gap()
      heads[#heads + 1] = #rows + 1
      block(M.spans(title, HEADING[#hashes] or { bold = true }, links), {}, {})
      emit{}
      i = i + 1
    elseif fence then
      local inset = #line:match("^%s*")
      local lead = { { text = (" "):rep(math.min(inset, math.floor(width / 2))) .. "▏ ", fields = DIM } }
      i = i + 1
      while i <= #lines and not lines[i]:match("^%s*" .. fence) do
        local code = M.clean(lines[i])
        code = code:sub(math.min(inset, #code:match("^%s*")) + 1)
        local parts = pieces(code, math.max(1, width - M.width(lead)))
        if #parts == 0 then parts = { "" } end
        for _, part in ipairs(parts) do emit{ lead[1], { text = part, fields = { fg = "green" } } } end
        i = i + 1
      end
      i = i + 1
    elseif is_hr(line) then
      gap()
      emit{ { text = ("─"):rep(width), fields = DIM } }
      i = i + 1
    elseif line:find("|", 1, true) and is_rule(lines[i + 1]) then
      local raw = { line }
      i = i + 2
      while i <= #lines and lines[i]:find("|", 1, true) do raw[#raw + 1] = lines[i]; i = i + 1 end
      table_rows(raw, width, links, emit)
    elseif line:match("^%s*>") then
      local parts = {}
      while i <= #lines and lines[i]:match("^%s*>") do
        local said = lines[i]:gsub("^%s*>%s?", "")
        if said == "" then parts[#parts + 1] = "" else parts[math.max(1, #parts)] = (parts[#parts] or "") .. " " .. said end
        i = i + 1
      end
      local bar = { { text = "▌ ", fields = { fg = "blue" } } }
      for _, part in ipairs(parts) do block(M.spans(part, { italic = true }, links), bar, bar) end
    elseif indent then
      nested = true
      local depth = math.min(M.width{ { text = M.clean(indent) } }, math.floor(width / 2))
      local box, rest = body:match("^%[([ xX])%]%s+(.*)$")
      local bullet, fields = "• ", { fg = "blue" }
      if box then
        bullet, fields, body = box == " " and "☐ " or "☑ ", box == " " and { fg = "yellow" } or { fg = "green" }, rest
      elseif mark:match("%d") then
        bullet = mark .. " "
      end
      i = i + 1
      while i <= #lines and not starts_block(lines, i) do body = body .. " " .. lines[i]:match("^%s*(.-)%s*$"); i = i + 1 end
      block(M.spans(body, PLAIN, links),
        { { text = (" "):rep(depth), fields = PLAIN }, { text = bullet, fields = fields } },
        { { text = (" "):rep(depth + rex.text.width(bullet)), fields = PLAIN } })
    else
      local para = { line:match("^%s*(.-)%s*$") }
      local lead = (nested or line:match("^%s%s")) and { { text = (" "):rep(math.min(#line:match("^%s*"), math.floor(width / 2))), fields = PLAIN } } or {}
      i = i + 1
      while i <= #lines and not starts_block(lines, i) do para[#para + 1] = lines[i]:match("^%s*(.-)%s*$"); i = i + 1 end
      block(M.spans(table.concat(para, " "), PLAIN, links), lead, lead)
    end
  end
  while #rows > 0 and #rows[#rows] == 0 do rows[#rows] = nil end
  return { rows = rows, links = links, heads = heads }
end

return M
