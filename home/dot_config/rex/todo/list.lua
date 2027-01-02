local M = {}

local function item_of(line)
  local indent, mark, box, text = line:match("^(%s*)([%-%*%+])%s+%[([ xX])%]%s+(.-)%s*$")
  if not indent then return nil end
  return { lead = indent .. mark .. " ", done = box ~= " ", text = text, raw = line, depth = #indent, notes = {} }
end

function M.parse(text)
  local lines, entries, current = {}, {}, nil
  for line in (text:gsub("\r\n", "\n") .. "\n"):gmatch("(.-)\n") do lines[#lines + 1] = line end
  if lines[#lines] == "" then lines[#lines] = nil end
  for n, line in ipairs(lines) do
    local item, heading = item_of(line), line:match("^#+%s+(.-)%s*$")
    if item then
      item.kind, item.line, item.last = "item", n, n
      entries[#entries + 1], current = item, item
    elseif heading then
      entries[#entries + 1], current = { kind = "heading", text = heading, line = n, top = line:match("^#%s") ~= nil }, nil
    elseif line:match("^%s*$") then
      current = nil
    elseif current and line:match("^%s") then
      current.notes[#current.notes + 1] = line:match("^%s*(.-)%s*$")
      current.last = n
    else
      entries[#entries + 1], current = { kind = "text", text = line:match("^%s*(.-)%s*$"), line = n }, nil
    end
  end
  return lines, entries
end

local function same(a, b)
  if a.raw ~= b.raw or #a.notes ~= #b.notes then return false end
  for i, note in ipairs(a.notes) do if note ~= b.notes[i] then return false end end
  return true
end

function M.locate(entries, wanted)
  local hit
  for _, entry in ipairs(entries) do
    if entry.kind == "item" and same(entry, wanted) then
      if entry.line == wanted.line then return entry end
      if hit then return nil end
      hit = entry
    end
  end
  return hit
end

local function splice(lines, first, last, new)
  local out = {}
  for n = 1, first - 1 do out[#out + 1] = lines[n] end
  for _, line in ipairs(new) do out[#out + 1] = line end
  for n = last + 1, #lines do out[#out + 1] = lines[n] end
  return out
end

local function raw(item, done, text) return item.lead .. (done and "[x] " or "[ ] ") .. text end

function M.toggle(lines, item) return splice(lines, item.line, item.line, { raw(item, not item.done, item.text) }) end
function M.edit(lines, item, text) return splice(lines, item.line, item.line, { raw(item, item.done, text) }) end
function M.remove(lines, item) return splice(lines, item.line, item.last, {}) end

function M.note(lines, item, text)
  return splice(lines, item.last + 1, item.last, { (" "):rep(item.depth + 2) .. "- Nate: " .. text })
end

function M.add(lines, entries, after, text)
  local new = "- [ ] " .. text
  if after then
    local last = after.last or after.line
    return splice(lines, last + 1, last, { new }), last + 1
  end
  local out = splice(lines, #lines + 1, #lines, { new })
  return out, #out
end

return M
