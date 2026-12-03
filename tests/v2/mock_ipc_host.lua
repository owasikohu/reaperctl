local root, directory = arg[1], arg[2]
package.path = root .. '/v2/lua/?.lua;' .. package.path
local track, revision, files, callback = nil,0,{},nil
local project, master = {}, {}
local host = {
  RecursiveCreateDirectory=function() return 1 end,
  EnumerateFiles=function(_,i) return files[i+1] end,
  defer=function(fn) callback=fn end,
  atexit=function() end,
  ShowConsoleMsg=function(msg) io.stderr:write(msg) end,
  EnumProjects=function() return project end,
  GetMasterTrack=function() return master end,
  GetTrackGUID=function(t) return t==master and 'master' or 'track' end,
  genGuid=function() return 'mock-guid' end,
  GetProjectName=function() return 'Test' end,
  GetProjectStateChangeCount=function() return revision end,
  TimeMap_GetTimeSigAtTime=function() return 4,4,120 end,
  CountTracks=function() return track and 1 or 0 end,
  GetTrack=function() return track end,
  ValidatePtr2=function(_,p) return p==track end,
  GetTrackName=function(t) return true,t.name end,
  GetMediaTrackInfo_Value=function() return 1 end,
  InsertTrackAtIndex=function() track={} end,
  GetSetMediaTrackInfo_String=function(t,_,name) t.name=name;return true end,
  Undo_BeginBlock2=function() end,
  Undo_EndBlock2=function() revision=revision+1 end,
  PreventUIRefresh=function() end,
  UpdateArrange=function() end,
}
local time=0
host.time_precise=function() time=time+1;return time end
local registry=require('reaperctl.dispatcher').new()
local adapter=require('reaperctl.adapter').new(host,'session')
require('reaperctl.semantic.system')(registry,'session')
require('reaperctl.semantic.project')(registry,adapter)
require('reaperctl.semantic.track')(registry,adapter,require('reaperctl.execution').new(host,adapter))
require('reaperctl.runtime').start('',{host=host,transport=require('reaperctl.ipc').open(directory,host),
  dispatch=registry.dispatch})
for line in io.lines() do
  files={}
  for name in line:gmatch('[^|]+') do files[#files+1]=name end
  callback()
  print('tick')
  io.flush()
end
