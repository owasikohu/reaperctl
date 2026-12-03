local adapter = {}

function adapter.to_gain(volume)
  if volume.unit == 'silence' then return 0 end
  return 10^(volume.value/20)
end

function adapter.from_gain(gain)
  if gain == 0 then return {unit='silence'} end
  return {unit='db', value=20*math.log(gain,10)}
end

function adapter.new(host, session_id)
  local api, ids = {}, {}
  function api.active()
    return assert(host.EnumProjects(-1), 'Missing active project')
  end
  function api.snapshot(project)
    local master = assert(host.GetMasterTrack(project))
    local identity = tostring(project) .. ':' .. host.GetTrackGUID(master)
    if not ids[identity] then ids[identity] = session_id .. ':' .. host.genGuid() end
    return {project_id=ids[identity], revision=host.GetProjectStateChangeCount(project)}
  end
  function api.count(project) return host.CountTracks(project) end
  function api.track(project, index)
    local track = host.GetTrack(project, index)
    assert(track and host.ValidatePtr2(project, track, 'MediaTrack*'), 'Invalid track pointer')
    return track
  end
  function api.resolve(project, id)
    local found
    for index=0,api.count(project)-1 do
      local track = api.track(project, index)
      if host.GetTrackGUID(track) == id then
        if found then return nil, 'CONFLICT' end
        found = track
      end
    end
    if not found then return nil, 'RESOURCE_NOT_FOUND' end
    return found
  end
  function api.describe(track)
    local ok, name = host.GetTrackName(track)
    assert(ok, 'Cannot read track name')
    return {track_id=host.GetTrackGUID(track), name=name,
      volume=adapter.from_gain(host.GetMediaTrackInfo_Value(track,'D_VOL'))}
  end
  function api.inspect(project)
    local numerator, denominator, bpm = host.TimeMap_GetTimeSigAtTime(project, 0)
    return {snapshot=api.snapshot(project), name=host.GetProjectName(project),
      track_count=api.count(project), bpm=bpm, time_signature={numerator=numerator, denominator=denominator}}
  end
  function api.append(project)
    local index = api.count(project)
    host.InsertTrackAtIndex(index, true)
    assert(api.count(project) == index+1, 'Track insertion failed')
    return api.track(project,index)
  end
  function api.rename(track, name)
    assert(host.GetSetMediaTrackInfo_String(track,'P_NAME',name,true), 'Track rename failed')
  end
  function api.set_volume(track, volume)
    assert(host.SetMediaTrackInfo_Value(track,'D_VOL',adapter.to_gain(volume)), 'Track volume failed')
  end
  function api.track_id(track) return host.GetTrackGUID(track) end
  return api
end

return adapter
