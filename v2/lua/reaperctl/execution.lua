local failure = require('reaperctl.dispatcher').failure
local execution = {}

function execution.new(host, adapter)
  local busy, faulted = false, false
  return function(mode, expected, prepare)
    if busy then return failure('BUSY', 'Nested execution is unavailable') end
    if mode ~= 'write' then
      busy = true
      local ok, result = pcall(prepare)
      busy = false
      if not ok then error(result, 0) end
      return result
    end
    if faulted then return failure('BUSY', 'Restart runtime after failed edit cleanup') end
    busy = true
    local project, undo, refresh, entered, changed
    local cleanup = {}
    local function run()
      project = adapter.active()
      local function fresh()
        local current = adapter.snapshot(project)
        return adapter.active() == project and current.project_id == expected.project_id
          and current.revision == expected.revision
      end
      if not fresh() then return failure('CONFLICT','Project snapshot changed') end
      local apply, rejection = prepare(project)
      if not apply then return rejection end
      if not fresh() then return failure('CONFLICT','Project snapshot changed') end
      undo = true
      host.Undo_BeginBlock2(project)
      refresh = true
      host.PreventUIRefresh(1)
      entered = true
      return apply(function() changed = true end, function(fn) cleanup[#cleanup+1]=fn end)
    end
    local ok, result = pcall(run)
    local function attempt(fn)
      if not pcall(fn) then faulted = true end
    end
    for i=#cleanup,1,-1 do attempt(cleanup[i]) end
    if refresh then attempt(function() host.PreventUIRefresh(-1) end) end
    if undo then
      attempt(function() host.Undo_EndBlock2(project,'reaperctl v2 edit',-1) end)
      attempt(host.UpdateArrange)
    end
    busy = false
    if faulted or not ok then
      return failure('EXECUTION_FAILED', faulted and 'Edit cleanup failed' or 'Edit failed',
        changed and 'partial' or (entered or undo) and 'unknown' or 'none')
    end
    if type(result) ~= 'table' or type(result.ok) ~= 'boolean'
      or (result.ok and type(result.result) ~= 'table')
      or (not result.ok and type(result.error) ~= 'table') then
      return failure('INTERNAL_ERROR','Invalid edit result',changed and 'partial' or entered and 'unknown' or 'none')
    end
    if entered and result.ok then
      local snapshot_ok, snapshot = pcall(adapter.snapshot, project)
      if not snapshot_ok then return failure('EXECUTION_FAILED','Snapshot unavailable',changed and 'partial' or 'unknown') end
      result.result.snapshot = snapshot
    end
    return result
  end
end

return execution
