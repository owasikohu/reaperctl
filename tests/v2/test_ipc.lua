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
        if mode == 'rb' and not files[key] then return nil,'missing',2 end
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
  test('existing UNC queue requires verified marker access even when mkdir returns zero', function()
    local files = {}
    local host,fs = setup(files)
    host.RecursiveCreateDirectory = function() return 0 end
    local queue = ipc.open('音楽 queue',host,fs,'session')
    assert(files['runtime.owner']=='session')
    queue.close()
    assert(not files['runtime.owner'])
    host.EnumerateFiles = function() return nil end
    files['runtime.owner']='hidden'
    assert(not pcall(ipc.open,'音楽 queue',host,fs,'other'))
    assert(files['runtime.owner']=='hidden')
    files['runtime.owner']=nil
    fs.open=function(_,mode)
      if mode=='rb' then return nil,'missing',2 end
      return nil,'permission denied',13
    end
    assert(not pcall(ipc.open,'音楽 queue',host,fs,'other'))
  end)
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
  test('owner check rejects duplicate startup and stale requests on restart', function()
    local pending='request-'..a..'.json'
    local files={[pending]=request(a)}
    local host,fs=setup(files)
    local first=ipc.open('音楽 queue',host,fs,'first')
    assert(not pcall(ipc.open,'音楽 queue',host,fs,'second'))
    first.close()
    local second=ipc.open('音楽 queue',host,fs,'second')
    local calls=0
    second.poll(function() calls=calls+1 end)
    assert(calls==0 and json.decode(files['response-'..a..'.json']).error.effects=='none')
    files['runtime.owner']='unexpected'
    assert(not pcall(second.poll,function() calls=calls+1 end))
    second.close()
    assert(files['runtime.owner']=='unexpected')
  end)
  test('expired requests and untrusted file names never dispatch', function()
    local candidate=json.decode(request(a))
    candidate.expires_at=1
    local files={['request-'..a..'.json']=json.encode(candidate),
      ['request-../secret.json']='anything', ['request-'..b..'.json']='"\255"'}
    local host,fs=setup(files)
    local transport=ipc.open('音楽 queue',host,fs)
    for _=1,3 do transport.poll(function() error('Unexpected dispatch') end) end
    assert(files['request-../secret.json'])
    assert(json.decode(files['response-'..a..'.json']).error.effects=='none')
    assert(json.decode(files['response-'..b..'.json']).error.effects=='none')
  end)
  test('inventory limit faults before claiming any request', function()
    local files={['request-'..a..'.json']=request(a)}
    for i=1,10000 do files['junk-'..i]='x' end
    local host,fs=setup(files)
    local transport=ipc.open('音楽 queue',host,fs)
    assert(not pcall(transport.poll,function() error('Unexpected dispatch') end))
    assert(files['request-'..a..'.json'])
  end)

end
