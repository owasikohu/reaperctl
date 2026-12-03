local json = require('reaperctl.json')

return function(registry, adapter)
  registry.register('project.inspect', 'Inspect the active project', 'read',
    function(params) return next(params) == nil end,
    function() return {ok=true,result=adapter.inspect(adapter.active())} end)
  registry.register('track.list', 'List regular project tracks', 'read', function(params)
    for key, value in pairs(params) do
      if math.type(value) ~= 'integer' then return false end
      if key == 'offset' then
        if value < 0 then return false end
      elseif key == 'limit' then
        if value < 1 or value > 1000 then return false end
      else return false end
    end
    return true
  end, function(params)
    local project = adapter.active()
    local offset, limit = params.offset or 0, params.limit or 100
    local count, rows = adapter.count(project), json.array()
    if offset < count then
      for index=offset,offset+math.min(limit,count-offset)-1 do
        rows[#rows+1] = adapter.describe(adapter.track(project,index))
      end
    end
    local more = offset + #rows < count
    return {ok=true,result={snapshot=adapter.snapshot(project), rows=rows, offset=offset,
      limit=limit, has_more=more, next_offset=more and offset+#rows or nil}}
  end)
end
