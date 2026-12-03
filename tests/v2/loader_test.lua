assert(_VERSION == 'Lua 5.4', 'Lua 5.4 required')
local loader = assert(loadfile('v2/reaperctl.lua'))
local original_path = package.path
for _, script in ipairs({'/tmp/My Scripts/reaperctl.lua', [[C:\My Scripts\reaperctl.lua]], [[\\host\Share Name\reaperctl.lua]]}) do
  local directory = script:match('^(.*[/\\])')
  local calls = 0
  local env = {
    pcall=pcall, assert=assert, package={path=original_path},
    reaper={
      get_action_context=function() return false, script end,
      ShowConsoleMsg=function(message) error(message) end,
    },
  }
  env.require = function(name)
    assert(name == 'reaperctl.runtime')
    assert(env.package.path == directory .. 'lua/?.lua;' .. original_path)
    return {start=function(path)
      assert(path == directory)
      calls = calls + 1
    end}
  end
  assert(load(string.dump(loader), nil, 'b', env))()
  assert(calls == 1)
end
for _, script in ipairs({'/tmp/reaperctl.lua', 'reaperctl.lua', '/tmp/a;b/reaperctl.lua'}) do
  local log = {}
  local env = {
    pcall=pcall, assert=assert, package={path=original_path},
    require=function() error('/private/path: missing runtime') end,
    reaper={
      get_action_context=function() return false, script end,
      ShowConsoleMsg=function(message) log[#log + 1] = message end,
    },
  }
  assert(load(string.dump(loader), nil, 'b', env))()
  assert(#log == 1 and log[1]:find('could not start', 1, true))
  assert(not log[1]:find('/private/path', 1, true))
end
print('6 loader cases passed')
