return function(host, adapter, clock)
  local api = {}
  function api.resolve(project,item_id,take_id)
    local item,code=adapter.resolve_item(project,item_id)
    if not item then return nil,nil,code end
    local take
    for i=0,adapter.take_count(item)-1 do
      local candidate=adapter.take_at(item,i)
      if adapter.take_id(candidate)==take_id then
        if take then return nil,nil,'CONFLICT' end
        take=candidate
      end
    end
    if not take then return nil,nil,'RESOURCE_NOT_FOUND' end
    if not host.TakeIsMIDI(take) then return nil,nil,'UNSUPPORTED' end
    return item,take
  end
  function api.editable(project,item,take)
    if take~=adapter.active_take(item) or host.GetMediaItemInfo_Value(item,'B_LOOPSRC')~=0
      or host.GetMediaSourceFileName(host.GetMediaItemTake_Source(take))~='' then return false end
    local ok,chunk=host.GetItemStateChunk(item,'',false)
    if not ok then return false end
    local pools={}
    for id in chunk:gmatch('POOLEDEVTS%s+({[^}]+})') do pools[id]=0 end
    if not next(pools) then return true end
    for i=0,host.CountMediaItems(project)-1 do
      local read,other=host.GetItemStateChunk(host.GetMediaItem(project,i),'',false)
      if not read then return false end
      for id in other:gmatch('POOLEDEVTS%s+({[^}]+})') do
        if pools[id] then
          pools[id]=pools[id]+1
          if pools[id]>1 then return false end
        end
      end
    end
    return true
  end
  function api.hash(take)
    local ok,hash=host.MIDI_GetHash(take,false)
    assert(ok)
    return hash
  end
  function api.count(take)
    local _,count=host.MIDI_CountEvts(take)
    assert(math.type(count)=='integer' and count>=0)
    return count
  end
  function api.note(take,index)
    local ok,selected,muted,s,e,ch,pitch,velocity=host.MIDI_GetNote(take,index)
    assert(ok)
    local start,finish=clock.project_seconds(take,s),clock.project_seconds(take,e)
    return {index=index,selected=selected,muted=muted,channel=ch+1,pitch=pitch,velocity=velocity,
      start={unit='seconds',origin='project',value=start},duration={unit='seconds',value=finish-start}}
  end
  function api.insert(take,s,e,n)
    assert(host.MIDI_InsertNote(take,false,false,s,e,n.channel-1,n.pitch,n.velocity,true))
  end
  function api.transpose(take,index,pitch)
    assert(host.MIDI_SetNote(take,index,nil,nil,nil,nil,nil,pitch,nil,true))
  end
  function api.delete(take,index) assert(host.MIDI_DeleteNote(take,index)) end
  function api.sort(take) host.MIDI_Sort(take) end
  return api
end
