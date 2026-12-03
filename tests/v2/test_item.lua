return function(test)
  test('item creation validates before writing and lists all takes', function()
    local snapshot={project_id='p',revision=0}
    local items={}
    local track={}
    local adapter={
      active=function() return 'p' end,
      snapshot=function() return snapshot end,
      resolve=function(_,id) if id=='t' then return track end;return nil,'RESOURCE_NOT_FOUND' end,
      resolve_item=function(_,id) return items[tonumber(id)] end,
      item_count=function() return #items end,
      item_at=function(_,i) return items[i+1] end,
      item_id=function(it) return it.id end,
      item_bounds=function(it) return it.start,it.length end,
      take_count=function(it) return #it.takes end,
      take_at=function(it,i) return it.takes[i+1] end,
      active_take=function(it) return it.takes[1] end,
      take_id=function(take) return take.id end,
      describe_take=function(take,active) return {name=take.name,active=take==active} end,
      create_midi=function(_,start,finish)
        local it={id='1',start=start,length=finish-start,takes={{id='k',name='旋律'}}}
        items[1]=it
        return it
      end,
      disable_loop=function(it) it.loop=false end,
    }
    local r=require('reaperctl.dispatcher').new()
    local run=require('reaperctl.execution').new({
      Undo_BeginBlock2=function() end, Undo_EndBlock2=function() end, PreventUIRefresh=function() end,
      UpdateArrange=function() end,
    },adapter)
    require('reaperctl.semantic.item')(r,adapter,run,require('reaperctl.time').new({}))
    local function call(method,params) return r.dispatch({method=method,params=params}) end
    assert(#call('item.list',{track_id='t'}).result.rows==0)
    local p={track_id='t',expected=snapshot,start={unit='seconds',origin='project',value=1},
      duration={unit='seconds',value=99999}}
    assert(call('item.create_midi',p).error.effects=='none' and #items==0)
    p.duration.value=2
    assert(call('item.create_midi',p).result.take_id=='k' and items[1].loop==false)
    assert(call('item.list',{track_id='t'}).result.rows[1].duration.value==2)
    items[1].takes[2]={id='k2',name='和音'}
    local takes=call('take.list',{item_id='1'}).result.rows
    assert(#takes==2 and takes[1].active and not takes[2].active and takes[2].name=='和音')
  end)
end
