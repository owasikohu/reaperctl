return function(test)
  test('batch preflight leaves tracks untouched and partial failure reports progress', function()
    local snapshot={project_id='p',revision=0}
    local track={name='old'}
    local blocks,ends=0,0
    local adapter={active=function() return 'p' end,snapshot=function() return snapshot end,
      resolve=function(_,id) if id=='t' then return track end;return nil,'RESOURCE_NOT_FOUND' end,
      rename=function(t,name) t.name=name end,
      set_volume=function() error('injected') end}
    local host={Undo_BeginBlock2=function() blocks=blocks+1 end,
      Undo_EndBlock2=function() ends=ends+1 end,PreventUIRefresh=function() end,UpdateArrange=function() end}
    local reg=require('reaperctl.dispatcher').new()
    local run=require('reaperctl.execution').new(host,adapter)
    require('reaperctl.semantic.batch')(reg,run,require('reaperctl.semantic.track')(reg,adapter,run))
    local function batch(second)
      return reg.dispatch({method='system.batch',params={expected=snapshot,operations=require('reaperctl.json').array({
        {method='track.rename',params={track_id='t',name='new'}},second,
      })}})
    end
    assert(batch({method='system.batch',params={}}).error.code=='INVALID_PARAMS')
    assert(batch({method='track.rename',params={track_id='absent',name='x'}}).error.details.applied_count==0)
    assert(track.name=='old' and blocks==0)
    local err=batch({method='track.set_volume',params={track_id='t',volume={unit='silence'}}}).error
    assert(track.name=='new' and blocks==1 and ends==1)
    assert(err.effects=='partial' and err.details.applied_count==1 and err.details.operation_index==1)
    local reply=batch({method='track.rename',params={track_id='t',name='last'}})
    assert(reply.ok and reply.result.applied_count==2 and track.name=='last' and blocks==2 and ends==2)
  end)
end
