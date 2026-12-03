return function(host)
  local api = {}
  function api.count(track) return host.TrackFX_GetCount(track) end
  function api.id(track,index) return host.TrackFX_GetFXGUID(track,index) end
  function api.container(track,index)
    local ok=host.TrackFX_GetNamedConfigParm(track,index,'container_count')
    return ok
  end
  function api.resolve(track,id)
    local match
    for i=0,api.count(track)-1 do
      if api.id(track,i)==id then
        if match then return nil,'CONFLICT' end
        match=i
      end
    end
    if not match then return nil,'RESOURCE_NOT_FOUND' end
    if api.container(track,match) then return nil,'UNSUPPORTED' end
    return match
  end
  function api.describe(track,index)
    local ok,name=host.TrackFX_GetFXName(track,index,'')
    assert(ok)
    return {fx_id=api.id(track,index),name=name,enabled=host.TrackFX_GetEnabled(track,index),
      parameter_count=host.TrackFX_GetNumParams(track,index),container=api.container(track,index)}
  end
  function api.parameter_count(track,index) return host.TrackFX_GetNumParams(track,index) end
  function api.parameter(track,index,p)
    local ok,name=host.TrackFX_GetParamName(track,index,p,'')
    assert(ok)
    return {index=p,name=name,value=host.TrackFX_GetParamNormalized(track,index,p)}
  end
  function api.installed(name)
    local matches=0
    for i=0,20000 do
      local ok,candidate=host.EnumInstalledFX(i)
      if not ok then
        if matches==1 then return true end
        return false,matches==0 and 'RESOURCE_NOT_FOUND' or 'CONFLICT'
      end
      if candidate==name then matches=matches+1 end
    end
    return false,'UNSUPPORTED'
  end
  function api.add(track,name)
    local index=host.TrackFX_AddByName(track,name,false,-1)
    assert(index>=0,'FX insertion failed')
    return index
  end
  function api.set(track,index,p,value)
    assert(host.TrackFX_SetParamNormalized(track,index,p,value),'FX parameter update failed')
  end
  return api
end
