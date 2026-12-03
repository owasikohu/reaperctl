local time = {}
local function finite(value)
  return type(value)=='number' and value > -math.huge and value < math.huge
end
local function valid(value, position)
  if type(value)~='table' or not finite(value.value) or value.value<0
    or (value.unit~='seconds' and value.unit~='qn') then return false end
  if position and value.origin~='project' and value.origin~='item' then return false end
  for key in pairs(value) do
    if key~='unit' and key~='value' and not (position and key=='origin') then return false end
  end
  return position or value.value>0
end
function time.position(value) return valid(value,true) end
function time.duration(value) return valid(value,false) end

function time.new(host)
  local api = {}
  function api.seconds(project, position, item_start)
    assert(time.position(position))
    local origin = 0
    if position.origin=='item' then
      assert(finite(item_start),'Item origin requires a resolved item')
      origin = item_start
    end
    local value = position.value
    if position.unit=='qn' then
      local qn = position.origin=='item' and host.TimeMap2_timeToQN(project,origin) or 0
      return host.TimeMap2_QNToTime(project,qn+value)
    end
    return origin+0.0+value
  end
  function api.interval(project, position, duration, item_start)
    assert(time.duration(duration))
    local start = api.seconds(project,position,item_start)
    if not finite(start) then return nil end
    local finish = start + 0.0 + duration.value
    if duration.unit=='qn' then
      finish = host.TimeMap2_QNToTime(project, host.TimeMap2_timeToQN(project,start)+duration.value)
    end
    if not finite(start) or not finite(finish) or finish<=start then return nil end
    return start, finish
  end
  function api.ppq(take, seconds) return host.MIDI_GetPPQPosFromProjTime(take,seconds) end
  function api.project_seconds(take, ppq) return host.MIDI_GetProjTimeFromPPQPos(take,ppq) end
  return api
end

return time
