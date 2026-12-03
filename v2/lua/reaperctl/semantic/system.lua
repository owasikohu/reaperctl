local ipc = require('reaperctl.ipc')
return function(registry, session_id)
  local function empty(params) return next(params) == nil end
  registry.register('system.ping', 'Check runtime availability', 'read', empty, function()
    return {ok=true, result={status='ready', protocol=ipc.protocol, session_id=session_id}}
  end)
  registry.register('system.list_methods', 'List available methods', 'read', empty, function()
    return {ok=true, result={methods=registry.list()}}
  end)
end
