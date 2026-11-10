-- Fixed synchronous Semantic API runtime. command/request are encoded by semantic.py.
local r = reaper
local function array() return setmetatable({}, {__json_array=true}) end
local function fail(code, message, details)
  error({code=code, message=message, details=details}, 0)
end
local function check(ok, message)
  if not ok then fail('api_failure', message) end
end
local project = r.EnumProjects(-1)
local function snapshot()
  return {project_id=tostring(project) .. ':' .. r.GetTrackGUID(r.GetMasterTrack(project)),
          revision=r.GetProjectStateChangeCount(project)}
end
local function item_guid(item)
  local ok, guid = r.GetSetMediaItemInfo_String(item, 'GUID', '', false)
  check(ok, 'Cannot read item GUID')
  return guid
end
local function take_guid(take)
  local ok, guid = r.GetSetMediaItemTakeInfo_String(take, 'GUID', '', false)
  check(ok, 'Cannot read take GUID')
  return guid
end
local function unique(values, guid, label)
  if #values == 0 then fail('not_found', label .. ' GUID not found', {guid=guid}) end
  if #values > 1 then fail('ambiguous_target', label .. ' GUID is duplicated', {guid=guid}) end
  return values[1]
end
local function track(guid)
  local found = {}
  for i=0,r.CountTracks(project)-1 do
    local t = r.GetTrack(project, i)
    if r.GetTrackGUID(t) == guid then found[#found+1] = t end
  end
  return unique(found, guid, 'Track')
end
local function item(guid)
  local found = {}
  for i=0,r.CountMediaItems(project)-1 do
    local it = r.GetMediaItem(project, i)
    if item_guid(it) == guid then found[#found+1] = it end
  end
  return unique(found, guid, 'Item')
end
local function take(it, guid)
  if not guid then
    local t = r.GetActiveTake(it)
    if not t then fail('not_found', 'Item has no active take') end
    if not r.TakeIsMIDI(t) then fail('invalid_target', 'Take is not MIDI') end
    return t
  end
  local found = {}
  for i=0,r.CountTakes(it)-1 do
    local t = r.GetTake(it, i)
    if take_guid(t) == guid then found[#found+1] = t end
  end
  local t = unique(found, guid, 'Take in item')
  if not r.TakeIsMIDI(t) then fail('invalid_target', 'Take is not MIDI') end
  return t
end
local function fx_index(t, guid)
  local found = {}
  -- Only top-level normal track FX; containers, input/take/master FX are outside PoC.
  for i=0,r.TrackFX_GetCount(t)-1 do
    if r.TrackFX_GetFXGUID(t, i) == guid then found[#found+1] = i end
  end
  return unique(found, guid, 'Track FX')
end
local function fx_info(t, i)
  local _, name = r.TrackFX_GetFXName(t, i, '')
  return {guid=r.TrackFX_GetFXGUID(t, i), name=name,
          parameter_count=r.TrackFX_GetNumParams(t, i), enabled=r.TrackFX_GetEnabled(t, i)}
end
local function track_info(t, detailed)
  local _, name = r.GetTrackName(t)
  local midi, audio = false, false
  for i=0,r.CountTrackMediaItems(t)-1 do
    local tk = r.GetActiveTake(r.GetTrackMediaItem(t, i))
    if tk then
      if r.TakeIsMIDI(tk) then midi=true else audio=true end
    end
  end
  local kind = midi and (audio and 'mixed' or 'midi') or (audio and 'audio' or 'empty')
  if r.GetMediaTrackInfo_Value(t, 'I_FOLDERDEPTH') == 1 then kind='folder' end
  local out = {guid=r.GetTrackGUID(t), name=name, kind=kind}
  if detailed then
    out.volume=r.GetMediaTrackInfo_Value(t, 'D_VOL')
    out.item_count=r.CountTrackMediaItems(t)
    out.fx_count=r.TrackFX_GetCount(t)
    out.selected=r.IsTrackSelected(t)
  end
  return out
end
local function item_info(it)
  local tk = r.GetActiveTake(it)
  local out = {guid=item_guid(it), track_guid=r.GetTrackGUID(r.GetMediaItemTrack(it)),
               start=r.GetMediaItemInfo_Value(it, 'D_POSITION'),
               length=r.GetMediaItemInfo_Value(it, 'D_LENGTH'), selected=r.IsMediaItemSelected(it)}
  if tk then out.take_guid=take_guid(tk); out.midi=r.TakeIsMIDI(tk) end
  return out
end
local function note(tk, index)
  local ok, selected, muted, s, e, channel, pitch, velocity = r.MIDI_GetNote(tk, index)
  check(ok, 'Cannot read MIDI note ' .. index)
  return {index=index, selected=selected, muted=muted,
          start=r.MIDI_GetProjTimeFromPPQPos(tk, s), ['end']=r.MIDI_GetProjTimeFromPPQPos(tk, e),
          channel=channel, pitch=pitch, velocity=velocity}
end
local function inspect()
  local num, denom, bpm = r.TimeMap_GetTimeSigAtTime(project, 0)
  local out = {snapshot=snapshot(), name=r.GetProjectName(project), bpm=bpm,
               time_signature={num, denom}, tracks=array(),
               selected_tracks=array(), selected_items=array()}
  local s, e = r.GetSet_LoopTimeRange2(project, false, false, 0, 0, false)
  out.time_selection={start=s, ['end']=e}
  for i=0,r.CountTracks(project)-1 do
    local t = r.GetTrack(project, i)
    local info = track_info(t, false)
    if request.fx then
      info.fx=array()
      for f=0,r.TrackFX_GetCount(t)-1 do info.fx[#info.fx+1]=fx_info(t, f) end
    end
    out.tracks[#out.tracks+1]=info
    if r.IsTrackSelected(t) then out.selected_tracks[#out.selected_tracks+1]=info.guid end
  end
  for i=0,r.CountSelectedMediaItems(project)-1 do
    out.selected_items[#out.selected_items+1]=item_info(r.GetSelectedMediaItem(project, i))
  end
  return out
end
local function query()
  local rows, seen, more = array(), 0, false
  local offset, limit = request.offset or 0, request.limit or 100
  local function emit(row)
    seen=seen+1
    if seen > offset then
      if #rows == limit then more=true; return false end
      rows[#rows+1]=row
    end
    return true
  end
  local kind = request.kind
  if kind == 'tracks' then
    if request.track_guid then emit(track_info(track(request.track_guid), true))
    else
      for i=0,r.CountTracks(project)-1 do
        if not emit(track_info(r.GetTrack(project, i), true)) then break end
      end
    end
  elseif kind == 'items' then
    local target = request.track_guid and track(request.track_guid)
    for i=0,r.CountMediaItems(project)-1 do
      local it = r.GetMediaItem(project, i)
      if not target or r.GetMediaItemTrack(it) == target then
        if not emit(item_info(it)) then break end
      end
    end
  elseif kind == 'fx' or kind == 'parameters' then
    local t = track(request.track_guid)
    if kind == 'fx' then
      for i=0,r.TrackFX_GetCount(t)-1 do if not emit(fx_info(t, i)) then break end end
    else
      local f = fx_index(t, request.fx_guid)
      for p=0,r.TrackFX_GetNumParams(t, f)-1 do
        local _, name = r.TrackFX_GetParamName(t, f, p, '')
        if not emit({index=p, name=name, value=r.TrackFX_GetParamNormalized(t, f, p)}) then break end
      end
    end
  elseif kind == 'notes' then
    local s, e = request.start, request['end']
    if request.selection then
      s, e = r.GetSet_LoopTimeRange2(project, false, false, 0, 0, false)
      if e <= s then fail('empty_selection', 'Select a nonempty time range first') end
    end
    local function read(it, tk)
      local ok, count = r.MIDI_CountEvts(tk)
      check(ok and ok ~= 0, 'Cannot count MIDI events')
      for n=0,count-1 do
        local row = note(tk, n)
        if not s or (row.start < e and row['end'] > s) then
          row.item_guid=item_guid(it); row.take_guid=take_guid(tk)
          if not emit(row) then return false end
        end
      end
      return true
    end
    if request.item_guid then
      local it = item(request.item_guid)
      read(it, take(it, request.take_guid))
    else
      for i=0,r.CountMediaItems(project)-1 do
        local it = r.GetMediaItem(project, i)
        local pos = r.GetMediaItemInfo_Value(it, 'D_POSITION')
        local tk = r.GetActiveTake(it)
        if tk and r.TakeIsMIDI(tk) and pos < e and pos+r.GetMediaItemInfo_Value(it, 'D_LENGTH') > s then
          if not read(it, tk) then break end
        end
      end
    end
  end
  local out = {snapshot=snapshot(), rows=rows, offset=offset, limit=limit, has_more=more}
  if more then out.next_offset=offset+#rows end
  return out
end
-- Conservatively refuse any shared pool in the target item, including inactive takes.
local function editable_midi(it, tk)
  if r.GetActiveTake(it) ~= tk then fail('unsupported_target', 'Editing inactive takes is unsupported') end
  if r.GetMediaItemInfo_Value(it, 'B_LOOPSRC') ~= 0 then
    fail('unsupported_target', 'Disable Loop source before editing MIDI')
  end
  local src = r.GetMediaItemTake_Source(tk)
  if r.GetMediaSourceFileName(src) ~= '' then
    fail('unsupported_target', 'File-backed MIDI is read-only in this PoC')
  end
  local ok, chunk = r.GetItemStateChunk(it, '', false)
  check(ok, 'Cannot verify MIDI pooling')
  local pools = {}
  for guid in chunk:gmatch('POOLEDEVTS%s+({[^}]+})') do pools[guid]=0 end
  for i=0,r.CountMediaItems(project)-1 do
    local good, other = r.GetItemStateChunk(r.GetMediaItem(project, i), '', false)
    check(good, 'Cannot verify MIDI pooling')
    for guid in other:gmatch('POOLEDEVTS%s+({[^}]+})') do
      if pools[guid] then pools[guid]=pools[guid]+1 end
    end
  end
  for _, count in pairs(pools) do
    if count > 1 then fail('unsupported_target', 'Unpool MIDI before editing shared sources') end
  end
end
local function edit()
  local current = snapshot()
  if request.expected.project_id ~= current.project_id or request.expected.revision ~= current.revision then
    fail('stale_state', 'Project changed; inspect/query again before editing', {current=current})
  end
  local plans = {}
  -- Resolve all GUIDs and validate every dynamic argument before the first write.
  for i, op in ipairs(request.operations) do
    local ok, plan = pcall(function()
      local p = {op=op}
      if op.track_guid then p.track=track(op.track_guid) end
      if op.item_guid then
        p.item=item(op.item_guid); p.take=take(p.item, op.take_guid)
        editable_midi(p.item, p.take)
        local pos = r.GetMediaItemInfo_Value(p.item, 'D_POSITION')
        local finish = pos+r.GetMediaItemInfo_Value(p.item, 'D_LENGTH')
        if op.notes then
          p.notes={}
          for _, n in ipairs(op.notes) do
            if n.start < pos or n['end'] > finish then fail('invalid_argument', 'Note must fit inside the item') end
            local s = r.MIDI_GetPPQPosFromProjTime(p.take, n.start)
            local e = r.MIDI_GetPPQPosFromProjTime(p.take, n['end'])
            if not (s == s and e == e and e > s and e < math.huge and s > -math.huge) then
              fail('invalid_argument', 'Invalid note PPQ conversion')
            end
            p.notes[#p.notes+1]={s=s, e=e, note=n}
          end
        else
          local counted, count = r.MIDI_CountEvts(p.take)
          check(counted and counted ~= 0, 'Cannot count MIDI events')
          p.indices={}
          for _, index in ipairs(op.indices) do
            if index >= count then fail('invalid_argument', 'Note index out of range', {note_index=index}) end
            local n = note(p.take, index)
            if op.semitones and (n.pitch+op.semitones < 0 or n.pitch+op.semitones > 127) then
              fail('invalid_argument', 'Transposed pitch outside 0..127', {note_index=index})
            end
            p.indices[#p.indices+1]=index
          end
          table.sort(p.indices, function(a,b) return a>b end)
        end
      end
      if op.fx_guid then
        p.fx=fx_index(p.track, op.fx_guid)
        if op.parameter >= r.TrackFX_GetNumParams(p.track, p.fx) then
          fail('invalid_argument', 'FX parameter index out of range')
        end
        local _, fx_type = r.TrackFX_GetNamedConfigParm(p.track, p.fx, 'fx_type')
        if fx_type == 'Container' then fail('unsupported_target', 'FX containers are unsupported') end
      end
      return p
    end)
    if not ok then
      local err = type(plan) == 'table' and plan or {code='validation_failed', message=tostring(plan)}
      err.operation_index=i-1; err.applied_count=0; err.partial=false
      error(err, 0)
    end
    plans[i]=plan
  end
  local applied, results, dirty = 0, array(), {}
  local function apply(p)
    local op, t = p.op, p.track
    if op.op == 'track.add' then
      local index = r.CountTracks(project)
      r.InsertTrackAtIndex(index, true)
      t=r.GetTrack(project, index)
      check(t and r.CountTracks(project) == index+1, 'Track insertion failed')
      check(r.GetSetMediaTrackInfo_String(t, 'P_NAME', op.name, true), 'Track naming failed')
      return {track_guid=r.GetTrackGUID(t)}
    elseif op.op == 'track.rename' then
      check(r.GetSetMediaTrackInfo_String(t, 'P_NAME', op.name, true), 'Track rename failed')
    elseif op.op == 'track.volume' then
      check(r.SetMediaTrackInfo_Value(t, 'D_VOL', op.volume), 'Track volume failed')
    elseif op.op == 'fx.parameter' then
      check(r.TrackFX_SetParamNormalized(t, p.fx, op.parameter, op.value), 'FX parameter update failed')
    else
      dirty[p.take]=true
      if op.op == 'notes.add' then
        for _, n in ipairs(p.notes) do
          check(r.MIDI_InsertNote(p.take, false, false, n.s, n.e, n.note.channel or 0,
                                 n.note.pitch, n.note.velocity, true), 'Note insertion failed')
        end
      elseif op.op == 'notes.delete' then
        for _, index in ipairs(p.indices) do check(r.MIDI_DeleteNote(p.take, index), 'Note deletion failed') end
      elseif op.op == 'notes.transpose' then
        for _, index in ipairs(p.indices) do
          local n=note(p.take, index)
          check(r.MIDI_SetNote(p.take, index, nil, nil, nil, nil, nil, n.pitch+op.semitones, nil, true),
                'Note transposition failed')
        end
      end
    end
    return {}
  end
  local ready = snapshot()
  if ready.project_id ~= current.project_id or ready.revision ~= current.revision then
    fail('stale_state', 'Project changed during validation; query again', {current=ready})
  end
  r.Undo_BeginBlock2(project)
  local ok, err = pcall(function()
    for i, p in ipairs(plans) do
      results[#results+1]=apply(p)
      applied=i
    end
  end)
  -- Always attempt all cleanup, even when a host API fails during cleanup.
  local cleanup_errors=array()
  local function cleanup(fn)
    local good, message=pcall(fn)
    if not good then cleanup_errors[#cleanup_errors+1]=tostring(message) end
  end
  for tk in pairs(dirty) do cleanup(function() r.MIDI_Sort(tk) end) end
  cleanup(function() r.Undo_EndBlock2(project, 'reaperctl semantic edit', -1) end)
  cleanup(function() r.TrackList_AdjustWindows(false) end)
  cleanup(function() r.UpdateArrange() end)
  if not ok or #cleanup_errors > 0 then
    local failure = type(err) == 'table' and err or {code='edit_failed', message=tostring(err or 'Cleanup failed')}
    failure.applied_count=applied; failure.results=results
    if not ok then failure.operation_index=applied end
    failure.partial=true; failure.failed_operation_may_have_changed=true
    failure.cleanup_errors=cleanup_errors
    failure.recovery='Inspect before retrying; use REAPER Undo to revert this edit block. No automatic rollback.'
    error(failure, 0)
  end
  return {snapshot=snapshot(), applied_count=applied, results=results}
end
local ok, result = pcall(function()
  if command == 'inspect' then return inspect() end
  if command == 'query' then return query() end
  return edit()
end)
if not ok then
  return {semantic_ok=false, error=type(result) == 'table' and result or
          {code='api_failure', message=tostring(result)}}
end
result.semantic_ok=true
return result
