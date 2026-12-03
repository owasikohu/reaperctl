local json=require('reaperctl.json')
local failure=require('reaperctl.dispatcher').failure
local validate=require('reaperctl.validation')
local time=require('reaperctl.time')
local function integer(min,max)
  return function(value) return math.type(value)=='integer' and value>=min and value<=max end
end
local function list(check)
  return function(value)
    if not json.is_array(value) or #value<1 or #value>1000 then return false end
    for _,entry in ipairs(value) do if not check(entry) then return false end end
    return true
  end
end

return function(registry,adapter,execute,clock,midi)
  local function scope()
    return {item_id=validate.name,take_id=validate.name}
  end
  local function resolve(p,project)
    local item,take,code=midi.resolve(project,p.item_id,p.take_id)
    if not take then return nil,nil,failure(code,'MIDI target unavailable') end
    return item,take
  end
  registry.register('midi.notes.list','List MIDI notes','read',function(p)
    local schema=scope()
    schema.offset=function(v) return v==nil or integer(0,math.maxinteger)(v) end
    schema.limit=function(v) return v==nil or integer(1,1000)(v) end
    return validate.fields(p,schema)
  end,function(p)
    local project=adapter.active()
    local _,take,rejection=resolve(p,project)
    if not take then return rejection end
    local offset,limit,count=p.offset or 0,p.limit or 100,midi.count(take)
    local rows=json.array()
    if offset<count then
      for i=offset,offset+math.min(limit,count-offset)-1 do rows[#rows+1]=midi.note(take,i) end
    end
    local more=offset+#rows<count
    return {ok=true,result={rows=rows,offset=offset,limit=limit,has_more=more,
      next_offset=more and offset+#rows or nil,hash=midi.hash(take),snapshot=adapter.snapshot(project)}}
  end)
  local function register(verb,schema,plan)
    schema.expected=validate.snapshot
    schema.item_id=validate.name
    schema.take_id=validate.name
    registry.register('midi.notes.'..verb,'MIDI note '..verb,'write',
      function(p) return validate.fields(p,schema) end,function(p)
      return execute('write',p.expected,function(project)
        local item,take,rejection=resolve(p,project)
        if not take then return nil,rejection end
        if not midi.editable(project,item,take) then
          return nil,failure('UNSUPPORTED','Use an active, unpooled, non-looping in-project MIDI take')
        end
        if p.hash and p.hash~=midi.hash(take) then
          return nil,failure('CONFLICT','MIDI source changed')
        end
        local edits=plan(p,project,item,take)
        if not edits then return nil,failure('INVALID_PARAMS','Invalid note index, pitch or interval') end
        return function(mark,finally)
          finally(function() midi.sort(take) end)
          for _,edit in ipairs(edits) do edit();mark() end
          return {ok=true,result={count=#edits}}
        end
      end)
    end)
  end
  register('insert',{notes=list(function(n)
    return validate.fields(n,{pitch=integer(0,127),velocity=integer(1,127),channel=integer(1,16),
      start=time.position,duration=time.duration})
  end)},function(p,project,item,take)
    local pos,length=adapter.item_bounds(item)
    local edits={}
    for _,note in ipairs(p.notes) do
      local s,e=clock.interval(project,note.start,note.duration,pos)
      if not s or s<pos-1e-9 or e>pos+length+1e-9 then return end
      local first,last=clock.ppq(take,s),clock.ppq(take,e)
      if not (first>=-2147483648 and last<=2147483647 and math.floor(last+.5)>math.floor(first+.5)) then return end
      edits[#edits+1]=function() midi.insert(take,first,last,note) end
    end
    return edits
  end)
  for _,verb in ipairs({'transpose','delete'}) do
    local schema={indices=list(integer(0,math.maxinteger)),hash=validate.name}
    if verb=='transpose' then schema.semitones=integer(-127,127) end
    register(verb,schema,function(p,_,__,take)
      local seen,indices,count,edits={}, {}, midi.count(take), {}
      for _,index in ipairs(p.indices) do
        if seen[index] or index>=count then return end
        seen[index]=true;indices[#indices+1]=index
      end
      table.sort(indices,function(a,b) return a>b end)
      for _,index in ipairs(indices) do
        if verb=='delete' then edits[#edits+1]=function() midi.delete(take,index) end
        else
          local pitch=midi.note(take,index).pitch+p.semitones
          if pitch<0 or pitch>127 then return end
          edits[#edits+1]=function() midi.transpose(take,index,pitch) end
        end
      end
      return edits
    end)
  end
end
