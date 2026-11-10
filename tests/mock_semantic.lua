-- Stateful semantic host, exercised through the actual bridge and CLI.
local bridge = arg[1]
local files, callback, revision, serial = {}, nil, 0, 0
local tracks, items = {}, {}
local master = {guid='{MASTER}'}
local selection = {0, 4}
local undo_open, undo_count = false, 0
local current_project, source_file = 'PROJECT', ''
local function changed() revision=revision+1 end
local function new_track(name)
  serial=serial+1
  local t={guid='{T'..serial..'}', name=name, volume=1, fx={}}
  tracks[#tracks+1]=t
  return t
end
local t1, t2 = new_track('Same'), new_track('Same')
t1.fx={{guid='{FX1}', name='Synth', params={0.25, 0.75}}}
local tk={guid='{TAKE1}', notes={
  {s=0, e=960, pitch=60, velocity=100, channel=0},
  {s=1920, e=2880, pitch=64, velocity=90, channel=1},
  {s=4800, e=5760, pitch=67, velocity=80, channel=0}}}
local it={guid='{ITEM1}', track=t1, take=tk, pos=0, length=8, loop=0}
items[1]=it
local function track_items(t)
  local list={}
  for _, v in ipairs(items) do if v.track == t then list[#list+1]=v end end
  return list
end
reaper={
  get_action_context=function() return false, bridge end,
  RecursiveCreateDirectory=function() end,
  EnumerateFiles=function(_, index) return files[index+1] end,
  defer=function(fn) callback=fn end,
  ShowConsoleMsg=function(msg) io.stderr:write(msg) end,
  EnumProjects=function() return current_project, '' end,
  GetMasterTrack=function() return master end,
  GetProjectStateChangeCount=function() return revision end,
  GetProjectName=function() return 'Test.rpp' end,
  TimeMap_GetTimeSigAtTime=function() return 4,4,120 end,
  GetSet_LoopTimeRange2=function() return selection[1],selection[2] end,
  CountTracks=function() return #tracks end,
  GetTrack=function(_, i) return tracks[i+1] end,
  GetTrackGUID=function(t) return t.guid end,
  GetTrackName=function(t) return true,t.name end,
  IsTrackSelected=function(t) return t == t1 end,
  GetMediaTrackInfo_Value=function(t,k) return k == 'D_VOL' and t.volume or 0 end,
  CountTrackMediaItems=function(t) return #track_items(t) end,
  GetTrackMediaItem=function(t,i) return track_items(t)[i+1] end,
  CountMediaItems=function() return #items end,
  GetMediaItem=function(_,i) return items[i+1] end,
  CountSelectedMediaItems=function() return 1 end,
  GetSelectedMediaItem=function() return it end,
  GetMediaItemTrack=function(v) return v.track end,
  IsMediaItemSelected=function(v) return v == it end,
  GetSetMediaItemInfo_String=function(v) return true,v.guid end,
  GetActiveTake=function(v) return v.take end,
  CountTakes=function() return 1 end,
  GetTake=function(v) return v.take end,
  GetSetMediaItemTakeInfo_String=function(v) return true,v.guid end,
  TakeIsMIDI=function() return true end,
  GetMediaItemInfo_Value=function(v,k)
    return ({D_POSITION=v.pos,D_LENGTH=v.length,B_LOOPSRC=v.loop})[k]
  end,
  GetMediaItemTake_Source=function(v) return v end,
  GetMediaSourceFileName=function() return source_file end,
  GetItemStateChunk=function(v) return true,'<SOURCE MIDI\nPOOLEDEVTS '..(v.pool or '{POOL1}')..'\n>' end,
  MIDI_CountEvts=function(v) return 1,#v.notes,0,0 end,
  MIDI_GetNote=function(v,i)
    local n=v.notes[i+1]
    if not n then return false end
    return true,false,false,n.s,n.e,n.channel,n.pitch,n.velocity
  end,
  MIDI_GetProjTimeFromPPQPos=function(_,p) return p/960 end,
  MIDI_GetPPQPosFromProjTime=function(_,s) return s*960 end,
  MIDI_InsertNote=function(v,_,__,s,e,ch,p,vel)
    v.notes[#v.notes+1]={s=s,e=e,channel=ch,pitch=p,velocity=vel}; changed(); return true
  end,
  MIDI_DeleteNote=function(v,i) table.remove(v.notes,i+1); changed(); return true end,
  MIDI_SetNote=function(v,i,_,__,___,____,_____,pitch)
    v.notes[i+1].pitch=pitch; changed(); return true
  end,
  MIDI_Sort=function(v) table.sort(v.notes,function(a,b) return a.s<b.s end) end,
  TrackFX_GetCount=function(t) return #t.fx end,
  TrackFX_GetFXGUID=function(t,f) return t.fx[f+1].guid end,
  TrackFX_GetFXName=function(t,f) return true,t.fx[f+1].name end,
  TrackFX_GetNumParams=function(t,f) return #t.fx[f+1].params end,
  TrackFX_GetEnabled=function() return true end,
  TrackFX_GetNamedConfigParm=function() return true,'VSTi' end,
  TrackFX_GetParamName=function(_,__,p) return true,'Param '..p end,
  TrackFX_GetParamNormalized=function(t,f,p) return t.fx[f+1].params[p+1] end,
  TrackFX_SetParamNormalized=function(t,f,p,v) t.fx[f+1].params[p+1]=v; changed(); return true end,
  InsertTrackAtIndex=function() new_track(''); changed() end,
  GetSetMediaTrackInfo_String=function(t,_,name) t.name=name; changed(); return true,name end,
  SetMediaTrackInfo_Value=function(t,_,v)
    if v == 3 then error('injected host failure') end
    t.volume=v; changed(); return true
  end,
  Undo_BeginBlock2=function() assert(not undo_open); undo_open=true end,
  Undo_EndBlock2=function() assert(undo_open); undo_open=false; undo_count=undo_count+1 end,
  TrackList_AdjustWindows=function() end,
  UpdateArrange=function() end,
  -- Test-only controls, exposed solely by this mock host.
  test_state=function() return {revision=revision,undo_open=undo_open,undo_count=undo_count} end,
  test_project=function() current_project='OTHER_PROJECT' end,
  test_file=function() source_file='shared.mid'; changed() end,
  test_empty=function() tk.notes={}; changed() end,
  test_loop=function() it.loop=1; changed() end,
  test_pool=function() items[2]={guid='{ITEM2}',track=t2,take=tk,pos=0,length=8,loop=0}; changed() end,
  test_duplicate=function() t2.guid=t1.guid; changed() end,
}
dofile(bridge)
for line in io.lines() do
  files={}
  for file in line:gmatch('[^|]+') do files[#files+1]=file end
  assert(callback, 'Bridge stopped')()
  io.write('tick\n'); io.flush()
end
