return function(test)
  test('FX methods constrain plugins, GUIDs, chains and normalized values', function()
    local snapshot={project_id='p',revision=0}
    local adapter={active=function() return 'p' end,snapshot=function() return snapshot end,
      resolve=function() return 'track' end}
    local blocks, count, value=0,0,.4
    local host={Undo_BeginBlock2=function() blocks=blocks+1 end, Undo_EndBlock2=function() end,
      PreventUIRefresh=function() end, UpdateArrange=function() end,
      EnumInstalledFX=function(i) return i==0,'VSTi: ReaSynth (Cockos)' end,
      TrackFX_AddByName=function(_,_,record) assert(not record);count=2;return 0 end,
      TrackFX_GetCount=function() return count end,
      TrackFX_GetFXGUID=function(_,i) return i==0 and 'fx' or 'container' end,
      TrackFX_GetNamedConfigParm=function(_,i) return i==1 end,
      TrackFX_GetNumParams=function() return 1 end,
      TrackFX_GetParamName=function() return true,'Gain' end,
      TrackFX_GetParamNormalized=function() return value end,
      TrackFX_SetParamNormalized=function(_,_,_,v) if v==0 then return false end; value=v;return true end,
    }
    local r=require('reaperctl.dispatcher').new()
    require('reaperctl.semantic.fx')(r,adapter,require('reaperctl.execution').new(host,adapter),
      require('reaperctl.fx_adapter')(host))
    local function call(method,p)
      p.track_id='t'
      if method~='list' then p.expected=snapshot end
      return r.dispatch({method='fx.'..method,params=p})
    end
    assert(call('add',{name='FXADD:'}).error.code=='UNSUPPORTED')
    assert(call('add',{name='VST: missing'}).error.code=='RESOURCE_NOT_FOUND')
    assert(blocks==0)
    assert(call('add',{name='VSTi: ReaSynth (Cockos)'}).result.fx_id=='fx')
    assert(call('set_parameter',{fx_id='container',parameter=0,value=.5}).error.code=='UNSUPPORTED')
    assert(call('set_parameter',{fx_id='fx',parameter=0,value=1.1}).error.code=='INVALID_PARAMS')
    assert(call('set_parameter',{fx_id='fx',parameter=0,value=0}).error.effects=='unknown')
    assert(call('set_parameter',{fx_id='fx',parameter=0,value=.5}).ok)
    assert(call('list',{fx_id='fx'}).result.rows[1].value==.5)
    assert(blocks==3)
  end)
end
