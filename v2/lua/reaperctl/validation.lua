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

return {fields=fields,name=name,snapshot=snapshot}
