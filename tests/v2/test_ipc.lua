return function(test)
  local ipc, json = require('reaperctl.ipc'), require('reaperctl.json')
  local a, b = ('a'):rep(32), ('b'):rep(32)
  local function request(id)
    return json.encode({protocol=ipc.protocol,id=id,method='system.ping',params={}})
  end
  local function setup(files)
    local names
    local host = {
      RecursiveCreateDirectory=function() return 1 end,
      EnumerateFiles=function(_, index)
        if index >= 0 then return names[index+1] end
        names = {}
        for name in pairs(files) do names[#names+1] = name end
        table.sort(names, function(x,y) return x>y end)
      end,
    }
    local function name(path) return assert(path:match('^音楽 queue/(.+)$')) end
    local fs = {
      open=function(path,mode)
        local key = name(path)
        if mode == 'rb' and not files[key] then return end
        return {
          read=function(_,limit) return files[key]:sub(1,limit) end,
          write=function(_,bytes) files[key]=bytes; return true end,
          close=function() return true end,
        }
      end,
      rename=function(from,to)
        from,to=name(from),name(to)
        if not files[from] or files[to] then return nil end
        files[to],files[from]=files[from],nil
        return true
      end,
      remove=function(path) files[name(path)]=nil; return true end,
    }
    return host, fs
  end
  test('IPC claims lexical requests separately and ignores temporary or Lua files', function()
    local files = {['request-'..a..'.json']=request(a), ['request-'..b..'.json']=request(b),
                   ['request-'..a..'.tmp']='partial', ['request-'..a..'.lua']='error()'}
    local host, fs = setup(files)
    local transport = ipc.open('音楽 queue',host,fs)
    local registry = require('reaperctl.dispatcher').new()
    require('reaperctl.semantic.system')(registry, 'mock-session')
    files['request-'..b..'.json'] = request(b):gsub('system.ping', 'system.list_methods')
    local dispatch = registry.dispatch
    transport.poll(dispatch)
    local ping = json.decode(files['response-'..a..'.json'])
    assert(ping.id == a and ping.result.session_id == 'mock-session')
    assert(not files['response-'..b..'.json'])
    transport.poll(dispatch)
    local overview = json.decode(files['response-'..b..'.json'])
    assert(overview.id == b and #overview.result.methods == 2)
    assert(files['request-'..a..'.tmp'] and files['request-'..a..'.lua'])
  end)
  test('IPC rejects malformed and oversized claims before dispatch', function()
    for _, bad in ipairs({'{', request(b), (' '):rep(json.request_limit+1)}) do
      local files = {['request-'..a..'.json']=bad}
      local host,fs = setup(files)
      ipc.open('音楽 queue',host,fs).poll(function() error('must not dispatch') end)
      assert(json.decode(files['response-'..a..'.json']).error.code == 'INVALID_REQUEST')
    end
  end)
  test('IPC keeps failed publication claims and does not replay duplicate IDs', function()
    local files = {['request-'..a..'.json']=request(a)}
    local host,fs = setup(files)
    local rename = fs.rename
    fs.rename=function(from,to)
      if to:find('response-',1,true) then return nil end
      return rename(from,to)
    end
    local transport = ipc.open('音楽 queue',host,fs)
    local calls = 0
    local function dispatch() calls=calls+1;return {ok=true,result={}} end
    assert(not pcall(transport.poll, dispatch))
    assert(files['running-'..a..'.json'])
    files['request-'..a..'.json']=request(a)
    ipc.open('音楽 queue',host,fs).poll(dispatch)
    assert(calls == 1)
  end)
end
