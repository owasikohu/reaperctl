return function(test)
  local adapter = require('reaperctl.adapter')
  test('project media pages report active sources without file paths', function()
    local items = {{}, {take='midi'}, {take='none'}, {take='audio'}}
    local host = {
      EnumProjects=function() return 1 end,
      CountMediaItems=function() return #items end,
      GetMediaItem=function(_,i) return items[i+1] end,
      ValidatePtr2=function(_,item) return not item.invalid end,
      GetMediaItemTrack=function() return 'track' end,
      GetTrackGUID=function(t) return t end,
      GetSetMediaItemInfo_String=function() return true,'item' end,
      GetSetMediaItemTakeInfo_String=function(t) return true,t end,
      GetActiveTake=function(item) return item.take end,
      TakeIsMIDI=function(t) return t=='midi' end,
      GetMediaItemTake_Source=function(t) if t=='audio' then return {} end end,
      GetMediaSourceLength=function() return 12.5,false end,
      GetMediaSourceSampleRate=function() return 44100 end,
      GetMediaSourceNumChannels=function() return 2 end,
    }
    local api = adapter.new(host,'session')
    api.snapshot=function() return {project_id='project',revision=1} end
    local registry=require('reaperctl.dispatcher').new()
    require('reaperctl.semantic.project')(registry,api)
    local function page(params) return registry.dispatch({method='project.media',params=params}) end
    local first=page({limit=2}).result
    assert(first.next_offset==2 and first.rows[1].kind=='empty' and first.rows[2].kind=='midi')
    local last=page({offset=2}).result
    local row=last.rows[2]
    assert(not last.has_more and last.rows[1].kind=='no_source')
    assert(row.kind=='source' and row.channels==2 and row.sample_rate==44100)
    assert(row.length.unit=='seconds' and row.length.value==12.5 and row.track_id=='track')
    assert(page({limit=0}).error.code=='INVALID_PARAMS')
    assert(page({path=true}).error.code=='INVALID_PARAMS')
    items[3].invalid=true
    assert(page({}).error.code=='INTERNAL_ERROR')
  end)
  test('active project snapshots and bounded ordered track pages', function()
    local tracks, project, serial = {{guid='first'}, {guid='second'}}, {}, 0
    local host = {
      EnumProjects=function() return project end,
      GetMasterTrack=function() return {guid='master'} end,
      GetTrackGUID=function(t) return t.guid end,
      GetProjectStateChangeCount=function() return 12 end,
      genGuid=function() serial=serial+1; return tostring(serial) end,
      CountTracks=function() return #tracks end,
      GetTrack=function(_,i) return tracks[i+1] end,
      ValidatePtr2=function(_,t) return not t.invalid end,
      GetTrackName=function() return true,'duplicate name' end,
      GetMediaTrackInfo_Value=function() return 1 end,
      GetProjectName=function() return 'Music' end,
      TimeMap_GetTimeSigAtTime=function() return 4,4,120 end,
    }
    local api = adapter.new(host,'session')
    local registry = require('reaperctl.dispatcher').new()
    require('reaperctl.semantic.project')(registry,api)
    local function call(method,params) return registry.dispatch({method=method,params=params}) end
    local before = call('project.inspect',{}).result
    assert(before.snapshot.revision==12 and before.bpm==120)
    local page=call('track.list',{limit=1}).result
    assert(page.rows[1].track_id=='first' and page.next_offset==1)
    assert(page.snapshot.project_id==before.snapshot.project_id)
    assert(call('track.list',{offset=math.maxinteger}).result.has_more==false)
    assert(call('track.list',{limit=1001}).error.code=='INVALID_PARAMS')
    assert(api.resolve(project,'second')==tracks[2])
    local _, missing=api.resolve(project,'missing')
    assert(missing=='RESOURCE_NOT_FOUND')
    tracks[2].guid='first'
    local _, conflict=api.resolve(project,'first')
    assert(conflict=='CONFLICT')
    tracks[2].invalid=true
    assert(call('track.list',{}).error.code=='INTERNAL_ERROR')
    tracks={}
    assert(require('reaperctl.json').encode(call('track.list',{}).result.rows)=='[]')
    project={}
    assert(call('project.inspect',{}).result.snapshot.project_id~=before.snapshot.project_id)
    assert(adapter.to_gain({unit='silence'})==0 and adapter.from_gain(0).unit=='silence')
    assert(math.abs(adapter.from_gain(adapter.to_gain({unit='db',value=-6})).value+6)<1e-12)
  end)
end
