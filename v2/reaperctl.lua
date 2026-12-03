-- Register this file as the v2 ReaScript Action.
local ok = pcall(function()
  local _, script = reaper.get_action_context()
  local directory = assert(script:match('^(.*[/\\])'), 'Missing Action directory')
  -- Lua's package.path syntax cannot represent literal semicolons or question marks.
  assert(not directory:find('[;?]'), 'Unsupported module path')
  package.path = directory .. 'lua/?.lua;' .. package.path
  require('reaperctl.runtime').start(directory)
end)
if not ok then
  reaper.ShowConsoleMsg('reaperctl v2 could not start. Check the Action location and runtime installation.\n')
end
