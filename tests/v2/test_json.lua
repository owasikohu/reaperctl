return function(test)
  local json = require('reaperctl.json')
  test('objects, arrays, null and booleans round trip', function()
    local source = '{"a":[{},[],null,true,false],"b":false}'
    local decoded = json.decode(source)
    assert(json.is_array(decoded.a) and not json.is_array(decoded.a[1]))
    assert(decoded.a[3] == json.null and decoded.a[5] == false)
    assert(json.encode(decoded) == source)
    assert(json.encode(json.array()) == '[]')
  end)
  test('Unicode, surrogate pairs, controls and escaped delimiters', function()
    local decoded = json.decode([=["日本語\ud83d\ude00\u0000\n\"\\\/"]=])
    assert(decoded == '日本語😀\0\n"\\/')
    assert(json.decode(json.encode(decoded)) == decoded)
  end)
  test('invalid tokens, grammar, duplicates and Unicode', function()
    for _, bad in ipairs({
      '', 'nil', 'NaN', 'Infinity', 'false false', '[1,]', '{"x":1,}',
      '{"x":false,"\\u0078":null}', '01', '-01', '+1', '1.', '1e+', '.1', '0x10',
      '1e9999', '"\\ud800"', '"\\ud800\\u0000"', '"\\udc00"', '"\\q"', '"\n"',
      '"\255"', '"\237\160\128"', '\239\187\191{}', '{}\v',
    }) do assert(not pcall(json.decode, bad), 'Accepted: ' .. bad) end
  end)
  test('finite numbers round trip with full precision', function()
    for _, value in ipairs({false, 0, -1, math.maxinteger, math.mininteger, 1.2345678901234567, 1e300, 1e-300}) do
      assert(json.decode(json.encode(value)) == value)
    end
  end)
  test('size and depth limits apply in both directions', function()
    assert(json.decode('[]', 2))
    assert(not pcall(json.decode, '[]', 1))
    assert(not pcall(json.decode, (' '):rep(json.request_limit + 1)))
    assert(not pcall(json.encode, json.array(), 1))
    local deep = ('['):rep(64) .. 'null' .. (']'):rep(64)
    local value = json.decode(deep)
    assert(json.encode(value) == deep)
    assert(not pcall(json.decode, '[' .. deep .. ']'))
    assert(not pcall(json.encode, json.array({value})))
  end)
  test('encoder rejects unsupported values without poisoning subsequent calls', function()
    local cycle = {}; cycle.self = cycle
    for _, bad in ipairs({cycle, {1}, json.array({[2]=1}), math.huge, 0/0, '\255', function() end}) do
      assert(not pcall(json.encode, bad))
    end
    assert(json.encode({ok=true}) == '{"ok":true}')
  end)
end
