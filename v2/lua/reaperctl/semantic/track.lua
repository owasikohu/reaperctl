local failure = require('reaperctl.dispatcher').failure
local json = require('reaperctl.json')

local function fields(value, schema)
  if type(value) ~= 'table' or value == json.null or json.is_array(value) then return false end
  for key in pairs(value) do if not schema[key] then return false end end
  for key, check in pairs(schema) do if not check(value[key]) then return false end end
  return true
end

local function name(value)
  return type(value)=='string' and #value>0 and #value<=4096 and not value:find('%z')
end

local function snapshot(value)
  return fields(value,{project_id=name,revision=function(n) return math.type(n)=='integer' and n>=0 end})
end

local function volume(value)
  if type(value) ~= 'table' then return false end
  if value.unit == 'silence' then return fields(value,{unit=function() return true end}) end
  return value.unit == 'db' and fields(value,{unit=function() return true end,
    value=function(n) return type(n)=='number' and n>=-120 and n<=12 end})
end

return function(registry, adapter, execute)
  local function register(method, description, schema, prepare)
    schema.expected = snapshot
    registry.register(method,description,'write',function(params) return fields(params,schema) end,
      function(params) return execute('write',params.expected,function(project)
        return prepare(project,params)
      end) end)
  end
  local function update(project, params, apply)
    local track, code = adapter.resolve(project, params.track_id)
    if not track then return nil, failure(code,'Track GUID missing or ambiguous') end
    return function(mark)
      apply(track,params)
      mark()
      return {ok=true,result={track_id=params.track_id}}
    end
  end
  register('track.create','Append a named track',{name=name},function(project,params)
    return function(mark)
      local track = adapter.append(project)
      mark()
      adapter.rename(track,params.name)
      return {ok=true,result={track_id=adapter.track_id(track)}}
    end
  end)
  register('track.rename','Rename a track by GUID',{track_id=name,name=name},function(project,params)
    return update(project,params,function(track) adapter.rename(track,params.name) end)
  end)
  register('track.set_volume','Set track gain by GUID',{track_id=name,volume=volume},function(project,params)
    return update(project,params,function(track) adapter.set_volume(track,params.volume) end)
  end)
end
