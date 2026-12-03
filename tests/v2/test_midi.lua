return function(test)
  test('MIDI prevalidates invalid bounds, source hashes and cleanup after partial insert', function()
    local json=require('reaperctl.json')
    local state={project_id='p',revision=0}
    local adapter={active=function() return 'p' end, snapshot=function() return state end,
      item_bounds=function() return 0,4 end}
    local inserts,sorts,blocks,editable=0,0,0,true
    local midi={
      resolve=function() return 'i','t' end, editable=function() return editable end,
      count=function() return 2 end, hash=function() return 'hash' end,
      note=function(_,i) return {pitch=60,index=i} end,
      insert=function(_,s,e,n)
        assert(s==0 and e==960 and n.channel==16)
        inserts=inserts+1
        if inserts==2 then error('injected') end
      end,
      sort=function() sorts=sorts+1 end,
    }
    local host={Undo_BeginBlock2=function() blocks=blocks+1 end,Undo_EndBlock2=function() end,
      PreventUIRefresh=function() end,UpdateArrange=function() end,
      MIDI_GetPPQPosFromProjTime=function(_,s) return 960*s end}
    local registry=require('reaperctl.dispatcher').new()
    require('reaperctl.semantic.midi')(registry,adapter,require('reaperctl.execution').new(host,adapter),
      require('reaperctl.time').new(host),midi)
    local function call(method,p)
      p.item_id,p.take_id='i','t'
      if method~='list' then p.expected=state end
      return registry.dispatch({method='midi.notes.'..method,params=p})
    end
    assert(call('list',{}).result.hash=='hash')
    assert(call('delete',{indices=json.array({0}),hash='wrong'}).error.code=='CONFLICT')
    assert(call('delete',{indices=json.array({2}),hash='hash'}).error.code=='INVALID_PARAMS')
    local n={pitch=60,velocity=1,channel=17,start={unit='seconds',origin='item',value=0},
      duration={unit='seconds',value=1}}
    assert(call('insert',{notes=json.array({n})}).error.code=='INVALID_PARAMS')
    n.channel=16;editable=false
    assert(call('insert',{notes=json.array({n})}).error.code=='UNSUPPORTED')
    assert(blocks==0)
    editable=true
    assert(call('insert',{notes=json.array({n,n})}).error.effects=='partial')
    assert(blocks==1 and inserts==2 and sorts==1)
  end)
end
