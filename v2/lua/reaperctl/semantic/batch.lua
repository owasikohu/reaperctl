local json=require('reaperctl.json')
local v=require('reaperctl.validation')
local failure=require('reaperctl.dispatcher').failure

return function(registry,execute,methods)
  local function operations(value)
    if not json.is_array(value) or #value<1 or #value>32 then return false end
    for _,operation in ipairs(value) do
      if not v.fields(operation,{method=v.name,params=function(p) return type(p)=='table' end}) then return false end
      local method=methods[operation.method]
      if not method or not method.validate(operation.params) then return false end
    end
    return true
  end
  registry.register('system.batch','Apply a bounded batch of track edits','write',function(p)
    return v.fields(p,{expected=v.snapshot,operations=operations})
  end,function(p)
    return execute('write',p.expected,function(project)
      local plans={}
      for i,operation in ipairs(p.operations) do
        local apply,rejection=methods[operation.method].prepare(project,operation.params)
        if not apply then
          rejection.error.details={applied_count=0,operation_index=i-1}
          return nil,rejection
        end
        plans[i]=apply
      end
      return function(mark)
        local results=json.array()
        local wrote=false
        for i,apply in ipairs(plans) do
          local ok,response=pcall(apply,function() wrote=true;mark() end)
          if not ok then
            local err=failure('EXECUTION_FAILED','Batch operation failed',wrote and 'partial' or 'unknown')
            err.error.details={applied_count=#results,operation_index=i-1}
            return err
          end
          results[i]=response.result
        end
        return {ok=true,result={applied_count=#results,results=results}}
      end
    end)
  end)
end
