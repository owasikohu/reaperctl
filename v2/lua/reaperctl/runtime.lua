local runtime = {state = 'STOPPED'}
local active

function runtime.stop()
  if not active then return end
  local current = active
  active = nil
  runtime.state = 'STOPPING'
  local ok = pcall(function() current.transport.close() end)
  runtime.state = ok and 'STOPPED' or 'FAULTED'
  if not ok then current.host.ShowConsoleMsg('reaperctl v2 cleanup failed.\n') end
end

function runtime.start(directory, options)
  assert(not active, 'Runtime already started')
  options = options or {}
  local host = options.host or reaper
  runtime.state = 'STARTING'
  local current = {host = host}
  local function fault()
    runtime.stop()
    runtime.state = 'FAULTED'
    host.ShowConsoleMsg('reaperctl v2 runtime stopped after a fatal error.\n')
  end
  local due = -math.huge
  local function tick()
    if active ~= current then return end
    local ok = pcall(function()
      local now = host.time_precise()
      if now >= due then
        local handled = current.transport.poll(function(request)
          local success, response = pcall(options.dispatch, request)
          if success then return response end
          return {ok=false, error={code='INTERNAL_ERROR', message='Request failed', effects='unknown'}}
        end)
        due = now + (handled and 0.020 or 0.050)
      end
      host.defer(tick)
    end)
    if not ok then fault() end
  end
  local ok, err = pcall(function()
    if not options.transport and not options.dispatch then
      local registry = require('reaperctl.dispatcher').new()
      local session_id = host.genGuid()
      require('reaperctl.semantic.system')(registry, session_id)
      local adapter = require('reaperctl.adapter').new(host, session_id)
      require('reaperctl.semantic.project')(registry, adapter)
      local execute = require('reaperctl.execution').new(host, adapter)
      local batchable = require('reaperctl.semantic.track')(registry, adapter, execute)
      require('reaperctl.semantic.batch')(registry, execute, batchable)
      local clock = require('reaperctl.time').new(host)
      require('reaperctl.semantic.item')(registry, adapter, execute, clock)
      require('reaperctl.semantic.midi')(registry, adapter, execute, clock,
        require('reaperctl.midi_adapter')(host, adapter, clock))
      require('reaperctl.semantic.fx')(registry,adapter,execute,require('reaperctl.fx_adapter')(host))
      local queue = os.getenv('REAPERCTL_IPC_DIR') or (directory .. '.reaperctl-ipc')
      current.transport = require('reaperctl.ipc').open(queue, host, nil, session_id)
      options.dispatch = registry.dispatch
    end
    assert(type(options.dispatch) == 'function', 'Dispatcher unavailable')
    current.transport = assert(current.transport or options.transport)
    active = current
    host.atexit(function()
      if active == current then runtime.stop() end
    end)
    runtime.state = 'RUNNING'
    host.defer(tick)
  end)
  if not ok then
    fault()
    error(err, 0)
  end
end

return runtime
