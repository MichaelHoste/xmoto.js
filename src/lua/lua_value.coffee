# Values of the Lua 5.1 interpreter (see LuaVM in lua_interpreter.coffee).
#
# Lua values are JS values: nil = undefined, booleans, numbers (doubles),
# strings, LuaTable, functions (LuaFunction for the Lua and built-in
# functions, plain JS functions registered by the host) and LuaUserdata.
#
# Lua strings are "byte strings": JS strings whose characters are bytes
# (0-255), like C strings, so that #s, comparisons and escapes behave like in
# Lua. LuaVM converts the strings that come from or go to JS (UTF-8).

# Error raised by Lua code (error(), runtime errors, syntax errors) or by a JS
# function called from Lua.
#   new LuaError('bad argument #1 to ...')  from a JS function: LuaVM adds the
#                                           position of the Lua code that called it
#   .value: the Lua value of the error (a byte string most of the time)
#   .message: the error as a JS string ("level:12: attempt to call ...")
class LuaError extends Error
  constructor: (message, value, from_lua) ->
    lua_value = if arguments.length >= 2 then value else LuaValue.to_bytes(String(message))
    super(LuaValue.error_message(lua_value))
    @name     = 'LuaError'
    @value    = lua_value
    @from_lua = from_lua == true # raised by the VM (position already added)

class LuaUserdata
  constructor: ->
    @metatable = undefined

class LuaFunction
  @next_id: 1

  constructor: (name) ->
    @name = name
    @env  = undefined
    @id   = LuaFunction.next_id++

# Function written in Lua (proto: compiled function, upvals: boxes {v})
class LuaClosure extends LuaFunction
  constructor: (proto, upvals, env) ->
    super(proto.name)
    @proto  = proto
    @upvals = upvals
    @env    = env

  call: (args) ->
    @proto.invoke(this, args)

# Built-in function: fn(args) -> Array of results
class LuaNativeFunction extends LuaFunction
  constructor: (name, fn) ->
    super(name)
    @fn = fn

  call: (args) ->
    @fn(args)

# Entry of the hash part of a LuaTable
class LuaTableEntry
  constructor: (k, v, i) ->
    @k = k
    @v = v
    @i = i # index in table.entries

# Table with an array part and a hash part, like ltable.c: the sizes of the
# parts follow the rehash rules of Lua 5.1, so that the length operator (#)
# gives the same border as the real Lua for tables with holes. The hash part
# keeps the insertion order (iteration order of pairs/next): deterministic but
# not the same as C Lua.
class LuaTable
  @MAXBITS: 26
  @next_id: 1

  constructor: (narray = 0, nhash = 0) ->
    @arr       = if narray > 0 then new Array(narray) else []
    @hash      = new Map()
    @entries   = []
    @node_size = if nhash > 0 then LuaTable.twoto(LuaTable.ceillog2(nhash)) else 0
    @node_used = 0
    @metatable = undefined
    @id        = 0

  @ceillog2: (x) ->
    l = 0
    x -= 1
    while x >= 1
      x = Math.floor(x / 2)
      l += 1
    l

  @twoto: (x) -> Math.pow(2, x)

  # ---------- raw access ----------

  get: (k) ->
    if typeof k == 'number'
      if k > 0 and k <= @arr.length and (k | 0) == k
        return @arr[k - 1]
    e = @hash.get(k)
    if e == undefined then undefined else e.v

  get_str: (k) ->
    e = @hash.get(k)
    if e == undefined then undefined else e.v

  get_int: (k) ->
    if k > 0 and k <= @arr.length
      return @arr[k - 1]
    e = @hash.get(k)
    if e == undefined then undefined else e.v

  # Raw set (no metamethods). Errors for nil and NaN keys
  set: (k, v) ->
    if typeof k == 'number'
      if k > 0 and k <= @arr.length and (k | 0) == k
        @arr[k - 1] = v
        return
      throw new LuaError('table index is NaN') if k != k
    else if k == undefined
      throw new LuaError('table index is nil')
    e = @hash.get(k)
    if e != undefined
      e.v = v
    else
      @newkey(k, v)
    return

  # Creates the key (with a nil value) if it doesn't exist, like luaH_set
  touch: (k) ->
    if typeof k == 'number' and k > 0 and k <= @arr.length and (k | 0) == k
      return
    @newkey(k, undefined) if not @hash.has(k)
    return

  newkey: (k, v) ->
    if @node_used >= @node_size
      @rehash(k)
      if typeof k == 'number' and k > 0 and k <= @arr.length and (k | 0) == k
        @arr[k - 1] = v
        return
    e = new LuaTableEntry(k, v, @entries.length)
    @entries.push(e)
    @hash.set(k, e)
    @node_used += 1
    return

  # ---------- rehash (ltable.c) ----------

  @arrayindex: (k) ->
    if typeof k == 'number' and Math.floor(k) == k and k >= 1 and k <= 67108864 # 2^MAXBITS
      k
    else
      -1

  numusearray: (nums) ->
    ause = 0
    i    = 1
    ttlg = 1
    size = @arr.length
    for lg in [0..LuaTable.MAXBITS]
      lc  = 0
      lim = ttlg
      if lim > size
        lim = size
        break if i > lim
      while i <= lim
        lc += 1 if @arr[i - 1] != undefined
        i += 1
      nums[lg] += lc
      ause += lc
      ttlg *= 2
    ause

  rehash: (extra_key) ->
    nums = (0 for i in [0..LuaTable.MAXBITS])
    nasize   = @numusearray(nums)
    totaluse = nasize
    for e in @entries when e.v != undefined
      totaluse += 1
      k = LuaTable.arrayindex(e.k)
      if k > 0
        nums[LuaTable.ceillog2(k)] += 1
        nasize += 1
    k = LuaTable.arrayindex(extra_key)
    if k > 0
      nums[LuaTable.ceillog2(k)] += 1
      nasize += 1
    totaluse += 1

    # computesizes
    a      = 0
    na     = 0
    n      = 0
    twotoi = 1
    i      = 0
    while twotoi / 2 < nasize
      if nums[i] > 0
        a += nums[i]
        if a > twotoi / 2
          n  = twotoi
          na = a
      break if a == nasize
      i      += 1
      twotoi *= 2

    @resize(n, totaluse - na)

  resize: (nasize, nhsize) ->
    old_arr     = @arr
    old_entries = @entries
    oldasize    = old_arr.length

    @arr = old_arr.slice(0, nasize)
    @arr.length = nasize if @arr.length < nasize
    @hash      = new Map()
    @entries   = []
    @node_size = if nhsize > 0 then LuaTable.twoto(LuaTable.ceillog2(nhsize)) else 0
    @node_used = 0

    # re-insert vanishing slice of the array part
    if nasize < oldasize
      for i in [nasize...oldasize]
        v = old_arr[i]
        @set(i + 1, v) if v != undefined

    # re-insert elements of the old hash part
    for e in old_entries when e.v != undefined
      @set(e.k, e.v)
    return

  # luaH_resizearray (SETLIST of a table constructor)
  resize_array: (nasize) ->
    @resize(nasize, @node_size) if nasize > @arr.length
    return

  # ---------- length (luaH_getn) ----------

  length: ->
    j = @arr.length
    if j > 0 and @arr[j - 1] == undefined
      # there is a boundary in the array part: (binary) search for it
      i = 0
      while j - i > 1
        m = Math.floor((i + j) / 2)
        if @arr[m - 1] == undefined then j = m else i = m
      return i
    else if @node_size == 0
      return j
    else
      return @unbound_search(j)

  unbound_search: (j) ->
    i = j # i is zero or a present index
    j += 1
    # find 'i' and 'j' such that i is present and j is not
    while @get_int(j) != undefined
      i = j
      j *= 2
      if j > 2147483647 # overflow? linear search
        i = 1
        i += 1 while @get_int(i) != undefined
        return i - 1
    # binary search between them
    while j - i > 1
      m = Math.floor((i + j) / 2)
      if @get_int(m) == undefined then j = m else i = m
    i

  # ---------- traversal ----------

  # Raw next: returns [key, value] after key k (undefined: first), or null at
  # the end. Throws 'invalid key to next' for an unknown key.
  next: (k) ->
    i = 0
    if k != undefined
      if typeof k == 'number' and k > 0 and k <= @arr.length and (k | 0) == k
        i = k
      else
        e = @hash.get(k)
        throw new LuaError("invalid key to 'next'") if e == undefined
        return @next_entry(e.i + 1)
    while i < @arr.length
      v = @arr[i]
      return [i + 1, v] if v != undefined
      i += 1
    @next_entry(0)

  next_entry: (i) ->
    entries = @entries
    while i < entries.length
      e = entries[i]
      return [e.k, e.v] if e.v != undefined
      i += 1
    null

  # Iterates over the (non-nil) entries: fn(key, value)
  each: (fn) ->
    for v, i in @arr when v != undefined
      fn(i + 1, v)
    for e in @entries when e.v != undefined
      fn(e.k, e.v)
    return

  # ---------- helpers for JS ----------

  @from_object: (object) ->
    table = new LuaTable()
    table.set(k, v) for own k, v of object
    table

  @from_array: (array) ->
    table = new LuaTable(array.length, 0)
    table.arr[i] = v for v, i in array
    table

  to_array: ->
    (@get(i) for i in [1..@length()] by 1)

# Conversions and helpers shared by the VM and the libraries
class LuaValue
  @next_id: 1

  @type: (v) ->
    switch typeof v
      when 'undefined' then 'nil'
      when 'boolean'   then 'boolean'
      when 'number'    then 'number'
      when 'string'    then 'string'
      when 'function'  then 'function'
      else
        if v instanceof LuaTable then 'table'
        else if v instanceof LuaFunction then 'function'
        else if v instanceof LuaUserdata then 'userdata'
        else if v == null then 'nil'
        else 'userdata'

  @truthy: (v) -> v != undefined and v != false and v != null

  # ---------- numbers ----------

  # Like luaO_str2d (strtod + trailing spaces). null if not a number
  @NUMBER_REGEXP: /^[\t\n\v\f\r ]*([+-]?)(?:0[xX]([0-9a-fA-F]*)(?:\.([0-9a-fA-F]*))?(?:[pP]([+-]?[0-9]+))?|([0-9]+\.?[0-9]*(?:[eE][+-]?[0-9]+)?|\.[0-9]+(?:[eE][+-]?[0-9]+)?)|(inf(?:inity)?|nan(?:\([0-9A-Za-z_]*\))?))/i

  @str2number: (s) ->
    m = LuaValue.NUMBER_REGEXP.exec(s)
    return null if m == null
    sign = if m[1] == '-' then -1 else 1
    if m[5] != undefined
      n = Number(m[5])
    else if m[6] != undefined
      n = if m[6][0] == 'n' or m[6][0] == 'N' then NaN else Infinity
    else
      int  = m[2] or ''
      frac = m[3] or ''
      return null if int.length + frac.length == 0 # "0x": strtod reads "0" only
      n = 0
      n = n * 16 + parseInt(c, 16) for c in int
      scale = 1
      for c in frac
        scale /= 16
        n += parseInt(c, 16) * scale
      n *= Math.pow(2, parseInt(m[4], 10)) if m[4] != undefined
    rest = s.substring(m[0].length)
    return null if not /^[\t\n\v\f\r ]*$/.test(rest)
    sign * n

  # lua_tonumber: number, or string convertible to a number, else null
  @tonumber: (v) ->
    return v if typeof v == 'number'
    return LuaValue.str2number(v) if typeof v == 'string'
    null

  # "%.14g"
  @number2string: (n) ->
    if n == Math.floor(n) and n > -1e14 and n < 1e14
      return (if n == 0 and 1 / n < 0 then '-0' else '' + n)
    if not isFinite(n)
      return if n > 0 then 'inf' else if n < 0 then '-inf' else 'nan'
    LuaValue.format_g(n, 14)

  # printf("%.<p>g", n) for a finite non-zero n
  @format_g: (n, p) ->
    neg = n < 0
    a   = Math.abs(n)
    s   = a.toExponential(p - 1)
    e   = s.indexOf('e')
    digits = s.substring(0, 1) + s.substring(2, e)
    x      = parseInt(s.substring(e + 1), 10)

    # JS rounds the ties away from zero, C to even: check for an exact tie
    check = a.toExponential(p + 4)
    ce    = check.indexOf('e')
    if check.substring(p + 1, ce) == '50000'
      exact = LuaValue.exact_digits(a)
      if exact and exact.digits.length == p + 1 and exact.digits[p] == '5'
        truncated = exact.digits.substring(0, p)
        if parseInt(truncated[p - 1], 10) % 2 == 0
          digits = truncated
          x      = exact.exponent

    if x < -4 or x >= p
      mantissa = digits[0] + '.' + digits.substring(1)
      mantissa = mantissa.replace(/0+$/, '').replace(/\.$/, '')
      ax  = Math.abs(x)
      out = mantissa + 'e' + (if x < 0 then '-' else '+') + (if ax < 10 then '0' + ax else '' + ax)
    else
      if x >= 0
        int  = digits.substring(0, x + 1)
        frac = digits.substring(x + 1)
      else
        int  = '0'
        frac = '0'.repeat(-x - 1) + digits
      frac = frac.replace(/0+$/, '')
      out  = if frac.length > 0 then int + '.' + frac else int
    if neg then '-' + out else out

  # Exact decimal digits of a positive finite double (without trailing zeros)
  # and the exponent of the first digit: { digits, exponent }
  @exact_digits: (a) ->
    return null if typeof BigInt != 'function'
    buffer = new DataView(new ArrayBuffer(8))
    buffer.setFloat64(0, a)
    hi  = buffer.getUint32(0)
    lo  = buffer.getUint32(4)
    exp = (hi >>> 20) & 0x7FF
    mantissa = (BigInt(hi & 0xFFFFF) << BigInt(32)) + BigInt(lo)
    if exp == 0 then exp = 1 else mantissa += (BigInt(1) << BigInt(52))
    exp -= 1075
    if exp >= 0
      str   = (mantissa << BigInt(exp)).toString()
      point = str.length
    else
      str   = (mantissa * (BigInt(5) ** BigInt(-exp))).toString()
      point = str.length + exp
    stripped = str.replace(/^0+/, '')
    point   -= str.length - stripped.length
    { digits: stripped.replace(/0+$/, ''), exponent: point - 1 }

  # lua_tostring: string, number formatted, else null
  @tostr: (v) ->
    return v if typeof v == 'string'
    return LuaValue.number2string(v) if typeof v == 'number'
    null

  # ---------- strings ----------

  # JS string -> byte string (UTF-8)
  @to_bytes: (s) ->
    return s if not /[^\x00-\x7f]/.test(s)
    out = ''
    i = 0
    while i < s.length
      c = s.charCodeAt(i)
      if c >= 0xD800 and c <= 0xDBFF and i + 1 < s.length
        d = s.charCodeAt(i + 1)
        if d >= 0xDC00 and d <= 0xDFFF
          c = 0x10000 + ((c - 0xD800) << 10) + (d - 0xDC00)
          i += 1
      c = 0xFFFD if c >= 0xD800 and c <= 0xDFFF
      if c < 0x80
        out += String.fromCharCode(c)
      else if c < 0x800
        out += String.fromCharCode(0xC0 | (c >> 6), 0x80 | (c & 63))
      else if c < 0x10000
        out += String.fromCharCode(0xE0 | (c >> 12), 0x80 | ((c >> 6) & 63), 0x80 | (c & 63))
      else
        out += String.fromCharCode(0xF0 | (c >> 18), 0x80 | ((c >> 12) & 63), 0x80 | ((c >> 6) & 63), 0x80 | (c & 63))
      i += 1
    out

  # byte string (UTF-8) -> JS string. Invalid sequences: bytes kept as Latin-1
  @from_bytes: (s) ->
    return s if not /[\x80-\xff]/.test(s)
    out = ''
    i = 0
    n = s.length
    while i < n
      c = s.charCodeAt(i)
      if c < 0x80
        out += s[i]
        i += 1
        continue
      len = if c >= 0xF0 and c < 0xF5 then 4 else if c >= 0xE0 then 3 else if c >= 0xC2 and c < 0xE0 then 2 else 0
      len = 0 if c >= 0xF5
      ok  = len > 0 and i + len <= n
      if ok
        cp = c & (if len == 2 then 0x1F else if len == 3 then 0x0F else 0x07)
        for j in [1...len]
          d = s.charCodeAt(i + j)
          if (d & 0xC0) != 0x80
            ok = false
            break
          cp = (cp << 6) | (d & 63)
        ok = false if ok and ((len == 3 and cp < 0x800) or (len == 4 and (cp < 0x10000 or cp > 0x10FFFF)) or (cp >= 0xD800 and cp <= 0xDFFF))
      if ok
        out += String.fromCodePoint(cp)
        i += len
      else
        out += s[i]
        i += 1
    out

  # Message of an error value, as a JS string
  @error_message: (value) ->
    if typeof value == 'string'
      LuaValue.from_bytes(value)
    else if typeof value == 'number'
      LuaValue.number2string(value)
    else if value == undefined or value == null
      'nil'
    else
      "(error object is a #{LuaValue.type(value)} value)"

  # ---------- addresses (tostring of tables, functions...) ----------

  @address: (v) ->
    if v instanceof LuaTable or v instanceof LuaUserdata
      v.id = LuaValue.next_id++ if not v.id
      id = v.id
    else if v instanceof LuaFunction
      id = v.id
    else
      LuaValue.ids ?= new WeakMap()
      id = LuaValue.ids.get(v)
      if id == undefined
        id = LuaValue.next_id++
        LuaValue.ids.set(v, id)
    hex = (0x10000000 + id * 32).toString(16)
    '0x' + '00000000'.substring(hex.length) + hex

  # luaO_chunkid
  @chunkid: (source, bufflen) ->
    if source[0] == '='
      source.substring(1, bufflen)
    else if source[0] == '@'
      source = source.substring(1)
      bufflen -= 8 # sizeof(" '...' ")
      if source.length > bufflen
        '...' + source.substring(source.length - bufflen)
      else
        source
    else
      len = source.search(/[\n\r]/)
      len = source.length if len < 0
      bufflen -= 17 # sizeof(" [string \"...\"] ")
      len = bufflen if len > bufflen
      if len < source.length
        '[string "' + source.substring(0, len) + '..."]'
      else
        '[string "' + source + '"]'
