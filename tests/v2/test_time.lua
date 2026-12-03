return function(test)
  local time = require('reaperctl.time')
  test('durations follow the tempo map across a signature and tempo boundary', function()
    local api=time.new({
      -- QN 4 is a 4/4 -> 3/4 marker and BPM changes from 120 to 60.
      TimeMap2_QNToTime=function(_,q) return q<=4 and q/2 or q-2 end,
      TimeMap2_timeToQN=function(_,s) return s<=2 and s*2 or s+2 end,
      MIDI_GetPPQPosFromProjTime=function(_,s) return (s-1)*960 end,
      MIDI_GetProjTimeFromPPQPos=function(_,q) return q/960+1 end,
    })
    local s,e=api.interval(nil,{unit='qn',origin='project',value=3},{unit='qn',value=2})
    assert(s==1.5 and e==3)
    assert(api.seconds(nil,{unit='qn',origin='item',value=2},1.5)==3)
    assert(api.seconds(nil,{unit='seconds',origin='item',value=.5},1.5)==2)
    assert(api.project_seconds({},api.ppq({},s))==s)
    assert(not pcall(api.seconds,nil,{unit='qn',origin='item',value=0}))
  end)
  test('time values reject mixed origins, units and nonfinite values', function()
    assert(not time.position({unit='qn',value=2}))
    assert(not time.position({unit='beats',origin='project',value=1}))
    assert(not time.position({unit='qn',origin='project',value=math.huge}))
    assert(not time.duration({unit='seconds',value=0}))
    assert(not time.duration({unit='qn',origin='item',value=1}))
  end)
end
