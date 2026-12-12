-- Human- and machine-readable field contracts, kept alongside API validation.
local write = {expected='snapshot'}
local page = {limit='integer 1..1000, default 100',offset='integer >=0, default 0'}
local midi = {item_id='item GUID',take_id='take GUID'}
local function contract(required, optional, result)
  return {required=required,optional=optional,result=result}
end
local function fields(base, extra)
  local out={}
  for k,v in pairs(base) do out[k]=v end
  for k,v in pairs(extra) do out[k]=v end
  return out
end
return {
  ['system.ping']=contract({}, {}, 'status, protocol, session_id'),
  ['system.list_methods']=contract({}, {}, 'methods: array of name, description, mode and schema'),
  ['system.batch']=contract(fields(write,{operations='1..32 [{method: track.rename|track.set_volume, params: object without expected}]'}),{},'applied_count, results, snapshot'),
  ['project.inspect']=contract({}, {}, 'snapshot, name, track_count, bpm, time_signature'),
  ['project.media']=contract({},page,'page of {track_id,item_id,kind,take_id?,length?,sample_rate?,channels?}'),
  ['track.list']=contract({},page,'page of {track_id,name,volume}'),
  ['track.create']=contract(fields(write,{name='UTF-8 name, 1..4096 bytes'}),{},'track_id, snapshot'),
  ['track.rename']=contract(fields(write,{track_id='track GUID',name='UTF-8 name, 1..4096 bytes'}),{},'track_id, snapshot'),
  ['track.set_volume']=contract(fields(write,{track_id='track GUID',volume='{unit:db,value:-120..12} or {unit:silence}'}),{},'track_id, snapshot'),
  ['item.list']=contract({track_id='track GUID'},page,'page of {item_id,start,duration}'),
  ['take.list']=contract({item_id='item GUID'},page,'page of {take_id,name,active,midi}'),
  ['item.create_midi']=contract(fields(write,{track_id='track GUID',start='position with project origin',duration='duration'}),{},'item_id, take_id, snapshot'),
  ['midi.notes.list']=contract(midi,page,'page of {index,pitch,velocity,channel,start,duration,selected,muted}, plus hash'),
  ['midi.notes.insert']=contract(fields(write,fields(midi,{notes='1..1000 [{pitch:0..127,velocity:1..127,channel:1..16,start:position,duration:duration}]'})),{},'count, snapshot'),
  ['midi.notes.transpose']=contract(fields(write,fields(midi,{hash='hash from list',indices='1..1000 distinct zero-based indices',semitones='integer -127..127'})),{},'count, snapshot'),
  ['midi.notes.delete']=contract(fields(write,fields(midi,{hash='hash from list',indices='1..1000 distinct zero-based indices'})),{},'count, snapshot'),
  ['fx.list']=contract({track_id='track GUID'},fields(page,{fx_id='FX GUID, selects parameter page'}),'page of {fx_id,name,enabled,parameter_count,container} or {index,name,value}'),
  ['fx.add']=contract(fields(write,{track_id='track GUID',name='full installed plugin name'}),{},'fx_id, snapshot'),
  ['fx.set_parameter']=contract(fields(write,{track_id='track GUID',fx_id='FX GUID',parameter='zero-based integer index',value='normalized number 0..1'}),{},'fx_id, parameter, snapshot'),
}
