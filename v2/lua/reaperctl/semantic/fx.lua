local json=require('reaperctl.json')
local v=require('reaperctl.validation')
local failure=require('reaperctl.dispatcher').failure
local function integer(n) return math.type(n)=='integer' and n>=0 end
local function normalized(n) return type(n)=='number' and n>=0 and n<=1 end

return function(registry,adapter,execute,fx)
  registry.register('fx.list','List track FX or one FX parameter page','read',function(p)
    return v.fields(p,{track_id=v.name,fx_id=function(n) return n==nil or v.name(n) end,
      offset=function(n) return n==nil or integer(n) end,
      limit=function(n) return n==nil or integer(n) and n>=1 and n<=1000 end})
  end,function(p)
    local project=adapter.active()
    local track,code=adapter.resolve(project,p.track_id)
    if not track then return failure(code,'Track unavailable') end
    local index
    if p.fx_id then
      index,code=fx.resolve(track,p.fx_id)
      if not index then return failure(code,'FX unavailable or unsupported') end
    end
    local count=index and fx.parameter_count(track,index) or fx.count(track)
    local offset,limit,rows=p.offset or 0,p.limit or 100,json.array()
    if offset<count then
      for i=offset,offset+math.min(limit,count-offset)-1 do
        rows[#rows+1]=index and fx.parameter(track,index,i) or fx.describe(track,i)
      end
    end
    local more=offset+#rows<count
    return {ok=true,result={rows=rows,offset=offset,limit=limit,has_more=more,
      next_offset=more and offset+#rows or nil,snapshot=adapter.snapshot(project)}}
  end)
  local function register(method,description,schema,prepare)
    schema.expected=v.snapshot; schema.track_id=v.name
    registry.register(method,description,'write',function(p) return v.fields(p,schema) end,function(p)
      return execute('write',p.expected,function(project)
        local track,code=adapter.resolve(project,p.track_id)
        if not track then return nil,failure(code,'Track unavailable') end
        return prepare(track,p)
      end)
    end)
  end
  register('fx.add','Add an installed plugin by exact name',{name=v.name},function(track,p)
    local format=p.name:match('^([^:]+): ')
    if format~='VST' and format~='VSTi' and format~='VST3' and format~='VST3i'
      and format~='AU' and format~='AUi' and format~='JS' and format~='CLAP' and format~='CLAPi' then
      return nil,failure('UNSUPPORTED','Use an installed plugin name with its format prefix')
    end
    local installed,code=fx.installed(p.name)
    if not installed then return nil,failure(code,'Installed plugin missing or ambiguous') end
    return function(mark)
      local index=fx.add(track,p.name)
      mark()
      return {ok=true,result={fx_id=fx.id(track,index)}}
    end
  end)
  register('fx.set_parameter','Set a normalized FX parameter',{fx_id=v.name,parameter=integer,value=normalized},function(track,p)
    local index,code=fx.resolve(track,p.fx_id)
    if not index then return nil,failure(code,'FX unavailable or unsupported') end
    if p.parameter>=fx.parameter_count(track,index) then
      return nil,failure('INVALID_PARAMS','Parameter index out of range')
    end
    return function(mark)
      fx.set(track,index,p.parameter,p.value)
      mark()
      return {ok=true,result={fx_id=p.fx_id,parameter=p.parameter}}
    end
  end)
end
