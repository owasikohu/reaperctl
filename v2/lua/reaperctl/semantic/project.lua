local json = require('reaperctl.json')

return function(registry, adapter)
  registry.register('project.inspect', 'Inspect the active project', 'read',
    function(params) return next(params) == nil end,
    function() return {ok=true,result=adapter.inspect(adapter.active())} end)
  local function valid_page(params)
    for key, value in pairs(params) do
      if math.type(value) ~= 'integer' then return false end
      if key == 'offset' then
        if value < 0 then return false end
      elseif key == 'limit' then
        if value < 1 or value > 1000 then return false end
      else return false end
    end
    return true
  end
  local function listing(method, description, count_rows, describe)
    registry.register(method, description, 'read', valid_page, function(params)
      local project = adapter.active()
      local offset, limit = params.offset or 0, params.limit or 100
      local count, rows = count_rows(project), json.array()
      if offset < count then
        for index=offset,offset+math.min(limit,count-offset)-1 do
          rows[#rows+1] = describe(project,index)
        end
      end
      local more = offset + #rows < count
      return {ok=true,result={snapshot=adapter.snapshot(project), rows=rows, offset=offset,
        limit=limit, has_more=more, next_offset=more and offset+#rows or nil}}
    end)
  end
  listing('track.list', 'List regular project tracks', adapter.count, function(project,index)
    return adapter.describe(adapter.track(project,index))
  end)
  listing('project.media', 'Inspect active take sources across tracks', adapter.media_count, adapter.media_row)
end
