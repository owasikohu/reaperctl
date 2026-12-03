local json = require('reaperctl.json')
local failure = require('reaperctl.dispatcher').failure
local validate = require('reaperctl.validation')
local time = require('reaperctl.time')

return function(registry, adapter, execute, clock)
  local function listing(method, field, resolver, count, row)
    registry.register(method,'List ' .. method:match('^%a+'), 'read',function(p)
      for key in pairs(p) do if key~=field and key~='limit' and key~='offset' then return false end end
      local limit,offset=p.limit,p.offset
      return validate.name(p[field])
        and (limit==nil or math.type(limit)=='integer' and limit>=1 and limit<=1000)
        and (offset==nil or math.type(offset)=='integer' and offset>=0)
    end,function(p)
      local project=adapter.active()
      local target, code=resolver(project,p[field])
      if not target then return failure(code,'Missing or ambiguous GUID') end
      local offset,limit,total=p.offset or 0,p.limit or 100,count(target)
      local rows=json.array()
      if offset<total then
        for i=offset,offset+math.min(limit,total-offset)-1 do rows[#rows+1]=row(target,i) end
      end
      local more=offset+#rows<total
      return {ok=true,result={rows=rows,offset=offset,limit=limit,has_more=more,
        next_offset=more and offset+#rows or nil,snapshot=adapter.snapshot(project)}}
    end)
  end
  listing('item.list','track_id',adapter.resolve,adapter.item_count,function(track,i)
    local item=adapter.item_at(track,i)
    local start,length=adapter.item_bounds(item)
    return {item_id=adapter.item_id(item),start={unit='seconds',origin='project',value=start},
      duration={unit='seconds',value=length}}
  end)
  listing('take.list','item_id',adapter.resolve_item,adapter.take_count,function(item,i)
    return adapter.describe_take(adapter.take_at(item,i),adapter.active_take(item))
  end)
  registry.register('item.create_midi','Create an empty MIDI item','write',function(p)
    return validate.fields(p,{expected=validate.snapshot,track_id=validate.name,duration=time.duration,
      start=function(pos) return time.position(pos) and pos.origin=='project' end})
  end,function(p)
    return execute('write',p.expected,function(project)
      local track,code=adapter.resolve(project,p.track_id)
      if not track then return nil,failure(code,'Missing or ambiguous track GUID') end
      local start,finish=clock.interval(project,p.start,p.duration)
      if not start or start<0 or finish>86400 then
        return nil,failure('INVALID_PARAMS','Item endpoints must lie within the first 24 hours')
      end
      return function(mark)
        local item=adapter.create_midi(track,start,finish)
        mark()
        adapter.disable_loop(item)
        local take=assert(adapter.active_take(item),'Missing MIDI take')
        return {ok=true,result={item_id=adapter.item_id(item),take_id=adapter.take_id(take)}}
      end
    end)
  end)
end
