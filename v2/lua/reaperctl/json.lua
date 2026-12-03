-- BSD-3-Clause, see LICENSE-json.txt. Encoder adapted from the v1 bridge.
local json = {null = {}, request_limit = 1024^2, response_limit = 8 * 1024^2, depth_limit = 64}
local array_mt = {}
function json.array(value) return setmetatable(value or {}, array_mt) end
function json.is_array(value) return getmetatable(value) == array_mt end
local function finite(n) return n and n > -math.huge and n < math.huge end

local escapes = {['"']='"', ['\\']='\\', ['/']='/', b='\b', f='\f', n='\n', r='\r', t='\t'}
local function quote(value)
  assert(utf8.len(value), 'Invalid UTF-8')
  return '"' .. value:gsub('[%z\1-\31\\"]', function(c)
    if c == '"' or c == '\\' then return '\\' .. c end
    return ('\\u%04x'):format(c:byte())
  end) .. '"'
end

function json.encode(value, limit)
  local parts, size, seen = {}, 0, {}
  limit = limit or json.response_limit
  local function emit(part)
    size = size + #part
    assert(size <= limit, 'JSON size limit exceeded')
    parts[#parts + 1] = part
  end
  local function write(v, depth)
    local kind = type(v)
    if v == json.null then emit('null')
    elseif kind == 'boolean' then emit(tostring(v))
    elseif kind == 'string' then emit(quote(v))
    elseif kind == 'number' then
      assert(finite(v), 'Nonfinite number')
      -- Use full double precision and normalize the current locale's decimal separator.
      emit(math.type(v) == 'integer' and tostring(v) or
        (('%.17g'):format(v):gsub(('%.1f'):format(1.5):sub(2, -2):gsub('%W', '%%%0'), '.')))
    else
      assert(kind == 'table', 'Unsupported JSON value')
      assert(depth <= json.depth_limit, 'JSON depth limit exceeded')
      assert(not seen[v], 'JSON cycle')
      seen[v] = true
      local array, keys = json.is_array(v), {}
      for k in next, v do
        assert(array and math.type(k) == 'integer' and k >= 1 or
          not array and type(k) == 'string', 'Invalid JSON key')
        keys[#keys + 1] = k
      end
      table.sort(keys)
      emit(array and '[' or '{')
      for i, k in ipairs(keys) do
        if i > 1 then emit(',') end
        if array then assert(i == k, 'Sparse JSON array')
        else emit(quote(k)); emit(':') end
        write(rawget(v, k), depth + 1)
      end
      emit(array and ']' or '}')
      seen[v] = nil
    end
  end
  write(value, 1)
  return table.concat(parts)
end

function json.decode(source, limit)
  assert(type(source) == 'string', 'Expected JSON bytes')
  assert(#source <= (limit or json.request_limit), 'JSON size limit exceeded')
  assert(utf8.len(source), 'Invalid UTF-8')
  local pos = 1
  local function peek() return source:sub(pos, pos) end
  local function ws() pos = source:match('^[ \t\r\n]*()', pos) end
  local function consume(expected)
    assert(peek() == expected, 'Invalid JSON syntax')
    pos = pos + 1
  end
  local function hex()
    local digits = source:sub(pos, pos + 3)
    assert(#digits == 4 and digits:match('^%x+$'), 'Invalid Unicode escape')
    pos = pos + 4
    return tonumber(digits, 16)
  end
  local function str()
    consume('"')
    local chunks = {}
    while true do
      local stop = source:find('[%z\1-\31\\"]', pos)
      assert(stop, 'Unterminated JSON string')
      chunks[#chunks + 1] = source:sub(pos, stop - 1)
      pos = stop
      if peek() == '"' then
        pos = pos + 1
        return table.concat(chunks)
      end
      consume('\\')
      local escape = peek()
      pos = pos + 1
      if escape == 'u' then
        local code = hex()
        if code >= 0xd800 and code <= 0xdbff then
          consume('\\'); consume('u')
          local low = hex()
          assert(low >= 0xdc00 and low <= 0xdfff, 'Invalid surrogate pair')
          code = 0x10000 + (code - 0xd800) * 1024 + low - 0xdc00
        end
        assert(code < 0xd800 or code > 0xdfff, 'Invalid surrogate')
        chunks[#chunks + 1] = utf8.char(code)
      else
        chunks[#chunks + 1] = assert(escapes[escape], 'Invalid JSON escape')
      end
    end
  end
  local function digits()
    local finish = source:match('^[0-9]+()', pos)
    assert(finish, 'Expected JSON digits')
    pos = finish
  end
  local function number()
    local start = pos
    if peek() == '-' then pos = pos + 1 end
    if peek() == '0' then pos = pos + 1 else digits() end
    if peek() == '.' then pos = pos + 1; digits() end
    if peek():match('[eE]') then
      pos = pos + 1
      if peek():match('[+-]') then pos = pos + 1 end
      digits()
    end
    local value = tonumber(source:sub(start, pos - 1))
    assert(finite(value), 'Nonfinite JSON number')
    return value
  end
  local literals = {['true']=true, ['false']=false, ['null']=json.null}
  local function parse(depth)
    ws()
    local c = peek()
    if c == '"' then return str() end
    if c == '-' or c:match('[0-9]') then return number() end
    if c ~= '{' and c ~= '[' then
      local word = source:match('^[a-z]+', pos)
      assert(word and literals[word] ~= nil, 'Invalid JSON token')
      pos = pos + #word
      return literals[word]
    end
    assert(depth <= json.depth_limit, 'JSON depth limit exceeded')
    local array = c == '['
    local close = array and ']' or '}'
    local value = array and json.array() or {}
    pos = pos + 1
    ws()
    if peek() ~= close then
      while true do
        if array then value[#value + 1] = parse(depth + 1)
        else
          local key = str()
          assert(value[key] == nil, 'Duplicate JSON key')
          ws(); consume(':')
          value[key] = parse(depth + 1)
        end
        ws()
        if peek() == close then break end
        consume(','); ws()
      end
    end
    consume(close)
    return value
  end
  local value = parse(1)
  ws()
  assert(pos > #source, 'Trailing JSON input')
  return value
end

return json
