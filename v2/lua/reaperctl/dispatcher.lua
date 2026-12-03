local json = require('reaperctl.json')
local contracts = require('reaperctl.contracts')
local dispatcher = {}

function dispatcher.failure(code, message, effects)
  return {ok=false, error={code=code, message=message, effects=effects or 'none'}}
end

function dispatcher.new()
  local methods = {}
  local registry = {}
  function registry.register(name, description, mode, validate, handler)
    assert(name:match('^[a-z][a-z0-9_.]*%.[a-z][a-z0-9_]*$') and not methods[name],
      'Invalid or duplicate method registration')
    methods[name] = {description=description, mode=mode, validate=validate, handler=handler}
  end
  function registry.list()
    local rows = json.array()
    for name, method in pairs(methods) do
      rows[#rows+1] = {name=name, description=method.description, mode=method.mode,schema=contracts[name]}
    end
    table.sort(rows, function(a,b) return a.name < b.name end)
    return rows
  end
  function registry.dispatch(request)
    local method = methods[request.method]
    if not method then return dispatcher.failure('METHOD_NOT_FOUND', 'Unknown method') end
    local params = request.params
    if type(params) ~= 'table' or params == json.null or json.is_array(params) then
      return dispatcher.failure('INVALID_PARAMS', 'Expected parameter object')
    end
    local valid, accepted = pcall(method.validate, params)
    if not valid then return dispatcher.failure('INTERNAL_ERROR', 'Validation failed') end
    if not accepted then return dispatcher.failure('INVALID_PARAMS', 'Invalid method parameters') end
    local ok, result = pcall(method.handler, params)
    if not ok then
      return dispatcher.failure('INTERNAL_ERROR', 'Request failed', method.mode == 'read' and 'none' or 'unknown')
    end
    return result
  end
  return registry
end

return dispatcher
