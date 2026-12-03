return function(test)
  local execution = require('reaperctl.execution')
  test('writes validate and open one undo block; reads do not open undo', function()
    local snapshot = {project_id='p', revision=1}
    local events = {}
    local host = {
      Undo_BeginBlock2=function() events[#events+1]='begin' end,
      PreventUIRefresh=function(value) events[#events+1]=tostring(value) end,
      Undo_EndBlock2=function() events[#events+1]='end' end,
      UpdateArrange=function() events[#events+1]='arrange' end,
    }
    local run = execution.new(host,{active=function() return 'p' end,snapshot=function() return snapshot end})
    assert(run('read',nil,function() return 7 end)==7)
    assert(run('write',{project_id='p',revision=0},error).error.effects=='none')
    assert(#events==0)
    local result = run('write',snapshot,function()
      return function(mark)
        assert(run('write',snapshot,error).error.code=='BUSY')
        mark()
        return {ok=true,result={}}
      end
    end)
    assert(result.ok and result.result.snapshot.revision==1)
    assert(table.concat(events,',')=='begin,1,-1,end,arrange')
  end)
  test('independent cleanup runs after failed edit and faults subsequent writes', function()
    local ended, refreshed, arranged = false,false,false
    local snapshot = {project_id='p',revision=1}
    local run = execution.new({
      Undo_BeginBlock2=function() end,
      PreventUIRefresh=function(delta) if delta==-1 then refreshed=true end end,
      Undo_EndBlock2=function() ended=true;error('injected cleanup failure') end,
      UpdateArrange=function() arranged=true end,
    },{active=function() return 'p' end,snapshot=function() return snapshot end})
    local result=run('write',snapshot,function()
      return function(mark) mark();error('injected handler failure') end
    end)
    assert(result.error.effects=='partial' and refreshed and ended and arranged)
    assert(run('write',snapshot,error).error.code=='BUSY')
  end)
end
