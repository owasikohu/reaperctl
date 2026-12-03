-- A fresh host per test. Deferred callbacks advance only when the test ticks.
return function()
  local queue = {}
  local host = {}
  function host.defer(callback) queue[#queue + 1] = callback end
  local function tick()
    local callback = table.remove(queue, 1)
    if callback then callback() end
  end
  return host, tick
end
