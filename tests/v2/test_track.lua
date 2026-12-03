return function(test)
  test('track writes target GUIDs and report stale or partial effects', function()
    local revision, blocks, tracks = 0, 0, {{id='old',name='同名'}}
    local adapter = {
      active=function() return 'active' end,
      snapshot=function() return {project_id='p',revision=revision} end,
      append=function()
        local track={id='id-'..#tracks}
        tracks[#tracks+1]=track
        return track
      end,
      track_id=function(track) return track.id end,
      rename=function(track,name)
        if name=='fail' then error('injected') end
        track.name=name
      end,
      resolve=function(_,id)
        for _,track in ipairs(tracks) do if track.id==id then return track end end
        return nil,'RESOURCE_NOT_FOUND'
      end,
      set_volume=function(track,volume) track.volume=volume end,
    }
    local host = {Undo_BeginBlock2=function() blocks=blocks+1 end, PreventUIRefresh=function() end,
      Undo_EndBlock2=function() revision=revision+1 end, UpdateArrange=function() end}
    local r=require('reaperctl.dispatcher').new()
    require('reaperctl.semantic.track')(r,adapter,require('reaperctl.execution').new(host,adapter))
    local function call(method,params)
      params.expected=params.expected or adapter.snapshot()
      return r.dispatch({method='track.'..method,params=params})
    end
    local stale=adapter.snapshot()
    local created=call('create',{name='同名'})
    assert(created.result.track_id=='id-1' and created.result.snapshot.revision==1 and blocks==1)
    assert(call('rename',{expected=stale,track_id='id-1',name='stale'}).error.effects=='none')
    assert(call('rename',{track_id='missing',name='new'}).error.code=='RESOURCE_NOT_FOUND')
    assert(call('set_volume',{track_id='id-1',volume={unit='db',value=13}}).error.code=='INVALID_PARAMS')
    assert(blocks==1)
    assert(call('rename',{track_id='id-1',name='new'}).ok and tracks[1].name=='同名')
    assert(call('set_volume',{track_id='id-1',volume={unit='silence'}}).ok)
    assert(tracks[2].volume.unit=='silence')
    assert(call('create',{name='fail'}).error.effects=='partial' and blocks==4)
  end)
end
