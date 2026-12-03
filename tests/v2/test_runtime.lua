return function(test)
  local runtime = require('reaperctl.runtime')
  test('runtime schedules bounded work and survives dispatcher errors', function()
    local host, tick = require('mock_reaper')()
    local now, requests, shutdown, closed = 0, 0, nil, 0
    host.time_precise = function() return now end
    host.atexit = function(fn) shutdown = fn end
    host.ShowConsoleMsg = function(msg) error(msg) end
    local transport = {
      close=function() closed = closed + 1 end,
      poll=function(dispatch)
        requests = requests + 1
        local response = dispatch(requests)
        assert(response.ok == (requests ~= 1))
      end,
    }
    local options = {host=host, transport=transport, dispatch=function(number)
      if number == 1 then error('injected') end
      return {ok=true}
    end}
    runtime.start('.', options)
    assert(not pcall(runtime.start, '.', options))
    tick(); tick(); assert(requests == 1)
    now = 1; tick(); assert(requests == 2)
    shutdown(); shutdown(); tick()
    assert(runtime.state == 'STOPPED' and closed == 1 and requests == 2)
  end)
  test('runtime faults on transport failure and attempts cleanup', function()
    local host, tick = require('mock_reaper')()
    local logs = 0
    host.time_precise = function() return 0 end
    host.atexit = function() end
    host.ShowConsoleMsg = function() logs = logs + 1 end
    runtime.start('.', {host=host, dispatch=function() end, transport={
      poll=function() error('poll failure') end,
      close=function() error('close failure') end,
    }})
    tick(); tick()
    assert(runtime.state == 'FAULTED' and logs == 2)
  end)
end
