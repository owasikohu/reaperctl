local json = require('reaperctl.json')
local ipc = {protocol='reaperctl/2'}

local function failure(code, message, effects)
  return {ok=false, error={code=code, message=message, effects=effects or 'none'}}
end

function ipc.open(directory, host, fs)
  fs = fs or {open=io.open, rename=os.rename, remove=os.remove}
  assert(host.RecursiveCreateDirectory(directory, 0) ~= 0, 'IPC directory unavailable')
  local function path(name) return directory .. '/' .. name end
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
      if field ~= 'protocol' and field ~= 'id' and field ~= 'method' and field ~= 'params' then return end
    end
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
    host.EnumerateFiles(directory, -1)
    local files, pending, index = {}, {}, 0
    while true do
      local name = host.EnumerateFiles(directory, index)
      if not name then break end
      files[name] = true
      local id = name:match('^request%-([0-9a-f]+)%.json$')
      if id and #id == 32 then pending[#pending + 1] = id end
      index = index + 1
    end
    table.sort(pending)
    for _, id in ipairs(pending) do
      local request, running = 'request-' .. id .. '.json', 'running-' .. id .. '.json'
      if not files[running] and not files['response-' .. id .. '.json']
        and not files['response-' .. id .. '.tmp'] then
        -- A client may cancel between enumeration and claim.
        if fs.rename(path(request), path(running)) then
          local decoded = decode(running, id)
          local response = decoded and dispatch(decoded) or failure('INVALID_REQUEST', 'Invalid request envelope')
          publish(id, response, files)
          assert(fs.remove(path(running)), 'Claim cleanup failed')
        end
        return
      end
    end
  end
  return {poll=poll, close=function() end}
end

return ipc
