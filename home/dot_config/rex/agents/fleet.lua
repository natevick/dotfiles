local TERMINAL = "com.superlogical.terminal"
local URGENCY = { blocked = 1, error = 2, done = 3, working = 4, idle = 5 }

local function call(method, args)
  local result, err = rex.block.call(TERMINAL, method, args)
  if not result then error(err, 0) end
  return result
end

local function most_urgent(records)
  local top
  for _, record in ipairs(records or {}) do
    if not top or (URGENCY[record.state] or 6) < (URGENCY[top.state] or 6) then top = record end
  end
  return top
end

local function scan()
  local found = {}
  for _, session in ipairs(assert(rex.call("session.list")).sessions or {}) do
    local sid = session.session_id
    if rex.session.attach{ session_id = sid } then
      local blocks = rex.session.list_blocks{ session_id = sid } or {}
      for _, block in ipairs(blocks.blocks or {}) do
        if block.creator_name == TERMINAL then
          local at = { session_id = sid, block_id = block.block_id }
          local status = rex.block.call(TERMINAL, "program_status", at)
          local record = most_urgent(status and status.records)
          if record then
            local title = rex.block.call(TERMINAL, "title", at)
            found[#found + 1] = {
              block_id = block.block_id,
              session_id = sid,
              window_id = block.window_id,
              session = session.label,
              title = title and title.title,
              app = record.effective_app or record.app,
              state = record.state,
              msg = record.msg,
            }
          end
        end
      end
    end
  end
  return { panes = found }
end

local function reply(args)
  local at = { session_id = args.session_id, block_id = args.block_id }
  assert(rex.session.attach{ session_id = args.session_id })
  local record = most_urgent(call("program_status", at).records)
  if not record then return { refused = "That agent is gone." } end
  if record.state == "blocked" then
    return { refused = "It's waiting on a prompt. Press enter to go there and answer it." }
  end
  at.parts = { { paste = args.text }, { key = "enter" } }
  call("input", at)
  return { sent = true }
end

local function owner_of(block_id)
  for _, session in ipairs(assert(rex.call("session.list")).sessions or {}) do
    local sid = session.session_id
    if rex.session.attach{ session_id = sid } then
      for _, block in ipairs((rex.session.list_blocks{ session_id = sid } or {}).blocks or {}) do
        if block.block_id == block_id then
          return rex.block.call(block.creator_name, "size", { session_id = sid, block_id = block_id }).owner
        end
      end
    end
  end
end

local function show(args)
  local client = owner_of(args.board_id)
  if not client then return nil, "no Rex app owns this board" end
  return rex.client.perform{
    client_id = client,
    action = "session.select",
    args = { session_id = args.session_id, window_id = args.window_id },
  }
end

local function focus(args)
  assert(rex.session.attach{ session_id = args.session_id })
  assert(rex.session.focus_block{ session_id = args.session_id, block_id = args.block_id })
  local shown, why = show(args)
  return { shown = shown ~= nil, why = why }
end

local verbs = { scan = scan, reply = reply, focus = focus }
return verbs[rex.args.verb or "scan"](rex.args)
