local json = require('reaperctl.json')
local ipc = {protocol='reaperctl/2'}

local function failure(code, message, effects)
  return {ok=false, error={code=code, message=message, effects=effects or 'none'}}
end

function ipc.open(directory, host, fs, owner)
  fs = fs or {open=io.open, rename=os.rename, remove=os.remove}
  -- Windows can return zero for an existing, writable WSL UNC directory.
  -- In production the marker write and read-back below verify access.
  local created = host.RecursiveCreateDirectory(directory, 0)
  assert(created ~= 0 or owner, 'IPC directory unavailable')
  local function path(name) return directory .. '/' .. name end
  local function inventory()
    host.EnumerateFiles(directory, -1)
    local files = {}
    for index=0,9999 do
      local name = host.EnumerateFiles(directory, index)
      if not name then return files end
      files[name] = true
    end
    error('IPC directory entry limit exceeded')
  end
  local marker = path('runtime.owner')
  local startup = {}
  local function owns_queue()
    local file = fs.open(marker, 'rb')
    if not file then return false end
    local value = file:read(128)
    local closed = file:close()
    return closed and value == owner
  end
  if owner then
    startup = inventory()
    assert(not startup['runtime.owner'], 'IPC owner exists')
    local existing, _, errno = fs.open(marker, 'rb')
    if existing then existing:close(); error('IPC owner exists') end
    assert(errno == 2, 'Cannot check IPC owner')
    for name in pairs(startup) do
      if not name:match('^request%-[0-9a-f]+%.json$') then startup[name] = nil end
    end
    local file = assert(fs.open(marker,'wb'), 'Cannot claim IPC directory')
    local ok = file:write(owner)
    local closed = file:close()
    assert(ok and closed and owns_queue(), 'IPC owner publication failed')
  end
  local function decode(name, id)
    local file = fs.open(path(name), 'rb')
    if not file then return end
    local ok, bytes = pcall(file.read, file, json.request_limit + 1)
    local closed = file:close()
    if not ok or not closed or not bytes then return end
    local parsed, request = pcall(json.decode, bytes)
    if not parsed or type(request) ~= 'table' or request.protocol ~= ipc.protocol
      or request.id ~= id or type(request.method) ~= 'string'
      or type(request.params) ~= 'table' or request.params == json.null
      or json.is_array(request.params) then return end
    for field in pairs(request) do
      if field ~= 'protocol' and field ~= 'id' and field ~= 'method' and field ~= 'params' and field ~= 'expires_at' then return end
    end
    if request.expires_at ~= nil and
      (math.type(request.expires_at) ~= 'integer' or request.expires_at < 0) then return end
    return request
  end
  local function publish(id, response, files)
    response.id, response.protocol = id, ipc.protocol
    local ok, bytes = pcall(json.encode, response)
    if not ok then
      response = failure('INTERNAL_ERROR', 'Response encoding failed', 'unknown')
      response.id, response.protocol = id, ipc.protocol
      bytes = json.encode(response)
    end
    local temporary, final = 'response-' .. id .. '.tmp', 'response-' .. id .. '.json'
    assert(not files[temporary] and not files[final], 'Response collision')
    local file = assert(fs.open(path(temporary), 'wb'))
    local written, result = pcall(file.write, file, bytes)
    local closed = file:close()
    assert(written and result and closed, 'Response write failed')
    assert(fs.rename(path(temporary), path(final)), 'Response publication failed')
  end
  local function poll(dispatch)
    assert(not owner or owns_queue(), 'IPC ownership lost')
    local files = inventory()
    local chosen
    for name in pairs(files) do
      local id = name:match('^request%-([0-9a-f]+)%.json$')
      if id and #id == 32 and (not chosen or id < chosen)
        and not files['running-' .. id .. '.json']
        and not files['response-' .. id .. '.json']
        and not files['response-' .. id .. '.tmp'] then
        chosen = id
      end
    end
    if not chosen then return false end
    local request, running = 'request-' .. chosen .. '.json', 'running-' .. chosen .. '.json'
    if not fs.rename(path(request), path(running)) then return false end
    local decoded = decode(running, chosen)
    local response
    if startup[request] or (decoded and decoded.expires_at and decoded.expires_at <= os.time()) then
      response = failure('INVALID_REQUEST', 'Request predates this runtime or has expired')
    elseif not decoded then
      response = failure('INVALID_REQUEST', 'Invalid request envelope')
    else
      assert(not owner or owns_queue(), 'IPC ownership lost after claim')
      response = dispatch(decoded)
    end
    publish(chosen, response, files)
    assert(fs.remove(path(running)), 'Claim cleanup failed')
    startup[request] = nil
    return true
  end
  return {poll=poll, close=function()
    if owner and owns_queue() then assert(fs.remove(marker), 'IPC owner cleanup failed') end
  end}
end

return ipc
