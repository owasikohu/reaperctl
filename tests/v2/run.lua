assert(_VERSION == 'Lua 5.4', 'Lua 5.4 required')
local root = arg[0]:match('^(.*)tests[/\\]v2[/\\]run%.lua$') or './'
package.path = root .. 'v2/lua/?.lua;' .. root .. 'tests/v2/?.lua;' .. package.path
local failures, count = 0, 0
local function test(name, run)
  count = count + 1
  local ok, err = xpcall(run, debug.traceback)
  if ok then print('ok - ' .. name)
  else
    failures = failures + 1
    io.stderr:write('not ok - ', name, '\n', err, '\n')
  end
end
require('test_json')(test)
require('test_runtime')(test)
require('test_ipc')(test)
require('test_dispatcher')(test)
require('test_project')(test)
require('test_execution')(test)
require('test_track')(test)
require('test_time')(test)
require('test_item')(test)
require('test_midi')(test)
require('test_fx')(test)
require('test_batch')(test)
test('mock defer runs one queued callback per tick', function()
  local host, tick = require('mock_reaper')()
  local calls = 0
  host.defer(function()
    calls = calls + 1
    host.defer(function() calls = calls + 1 end)
  end)
  assert(calls == 0)
  tick(); assert(calls == 1)
  tick(); assert(calls == 2)
end)
print(('%d tests, %d failures'):format(count, failures))
os.exit(failures == 0)
