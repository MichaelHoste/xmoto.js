# Lua 5.1 interpreter, to run the scripts of the X-Moto levels.
#
# Like X-Moto (LuaLibBase.cpp), only the base, math and table libraries are
# opened: no string, os, io, debug or package. The code is parsed by
# LuaParser, compiled into JS closures by LuaCompiler and run here.
#
#   vm = new LuaVM({ print: (text) -> ... })
#   vm.load(code, 'level')                    # runs the main chunk (throws LuaError)
#   vm.register('Game', { GetTime: -> 1.5 })  # global table of JS functions
#   vm.has_function('Tick')
#   vm.call('Tick')                           # -> Array of results
#   vm.call_method('MyEntity', 'Touch')       # -> Array, or undefined if missing
#   vm.get_global(name), vm.set_global(name, value)
#
# JS values: nil = undefined, booleans, numbers, strings, LuaTable, functions.
# The JS functions registered are called with the Lua values (strings
# converted to JS strings) and return undefined (no result), an Array
# (several results) or a value. If they throw, the error becomes a Lua error
# raised where the Lua code called them (with the "chunk:line:" position).
#   new LuaVM(options)      options: print (text) -> (default console.log), max_depth
#   vm.call_function(fn, args...)   calls a Lua function value
#   LuaVM.to_number(v), LuaVM.to_string(v), LuaVM.type(v)   like lua_tonumber,
#                           lua_tostring (null if not convertible), lua_type
#
# Tested against the real Lua 5.1.5 vendored by X-Moto (test/lua). Known
# differences with it:
#  - no coroutines (coroutine.* raise an error, except coroutine.running())
#  - pairs/next: array part, then the other keys in insertion order (C Lua:
#    order of its hash table)
#  - math.random is the rand() of the GNU libc (X-Moto on Linux), other
#    systems have other rand()
#  - 1500 nested Lua calls at most ("stack overflow"; C Lua: ~16000), no
#    proper tail calls, expressions of tens of thousands of terms are too
#    complex for the JS stack
#  - tostring(0/0) is "nan" (like C Lua on macOS, "-nan" on Linux)
#  - length of tables with holes: the array part follows the rules of C Lua;
#    the hash part is rehashed when full (C Lua may rehash before, on collisions)
#  - addresses of tostring(table/function) are counters, collectgarbage and
#    gcinfo do nothing, __gc and __mode are ignored

class LuaVM

  # stack of calls deeper than this: "stack overflow" (the real Lua allows
  # ~16000 levels, the JS stack doesn't)
  @MAX_DEPTH: 1500
  @MAXTAGLOOP: 100
  # nested calls made by the VM or by built-in functions: metamethods, pcall,
  # iterators of the generic for... (LUAI_MAXCCALLS)
  @MAXCCALLS: 200

  # call made by the host or by a built-in function (no position)
  @C_SITE: { chunkid: '?', line: -1, kind: null, name: null, desc: null }

  constructor: (options = {}) ->
    @print_fn  = options.print or ((text) -> console.log(text))
    @globals   = new LuaTable()
    @sites     = []
    @funcs     = []
    @depth     = 0
    @ccalls    = 0
    @max_depth = options.max_depth or LuaVM.MAX_DEPTH
    LuaStdlib.open(this)

  # ---------- public API ----------

  # Parses and runs the main chunk. Returns its results
  load: (code, chunkname = 'level') ->
    main = @compile(LuaValue.to_bytes(code), '=' + chunkname)
    @api_call(main, [], null)

  # Creates (or completes) a global table of JS functions
  register: (name, functions) ->
    key   = LuaValue.to_bytes(name)
    table = @globals.get(key)
    if not (table instanceof LuaTable)
      table = new LuaTable()
      @globals.set(key, table)
    for own field, fn of functions
      table.set(LuaValue.to_bytes(field), LuaVM.to_lua(fn))
    table

  # Is the global a function (lua_isfunction, like X-Moto checks before calling)
  has_function: (name) ->
    LuaVM.is_function(@api_global(name))

  # Calls a global function, returns the Array of results
  call: (name, args...) ->
    fn = @api_global(name)
    @api_call(fn, args, "global '#{LuaValue.to_bytes(name)}'")

  # globals[table_name][field_name](args...) if both exist (X-Moto's
  # scriptCallTblVoid), else undefined
  call_method: (table_name, field_name, args...) ->
    table = @api_global(table_name)
    return undefined if not (table instanceof LuaTable)
    fn = @api_protect(=> @index(table, LuaValue.to_bytes(field_name), LuaVM.C_SITE, null))
    return undefined if not LuaVM.is_function(fn)
    @api_call(fn, args, "field '#{LuaValue.to_bytes(field_name)}'")

  # Calls a Lua function (value), returns the Array of results
  call_function: (fn, args...) ->
    @api_call(fn, args, null)

  get_global: (name) ->
    LuaVM.to_js(@globals.get(LuaValue.to_bytes(name)))

  set_global: (name, value) ->
    @globals.set(LuaValue.to_bytes(name), LuaVM.to_lua(value))
    return

  # lua_tonumber: number, or string convertible to a number, else null
  @to_number: (value) ->
    return value if typeof value == 'number'
    return LuaValue.str2number(value) if typeof value == 'string'
    null

  # lua_tostring: string, number formatted with "%.14g", else null
  @to_string: (value) ->
    return value if typeof value == 'string'
    return LuaValue.number2string(value) if typeof value == 'number'
    null

  # Lua type of a value ('nil', 'number', 'table'...)
  @type: (value) ->
    LuaValue.type(value)

  # ---------- conversions with JS ----------

  @to_lua: (v) ->
    if typeof v == 'string' then LuaValue.to_bytes(v)
    else if v == null then undefined
    else v

  @to_js: (v) ->
    if typeof v == 'string' then LuaValue.from_bytes(v) else v

  @is_function: (v) ->
    v instanceof LuaFunction or typeof v == 'function'

  @is_stack_overflow: (e) ->
    e instanceof RangeError or (e and e.name == 'InternalError' and /recursion/.test(e.message))

  api_global: (name) ->
    @api_protect(=> @index(@globals, LuaValue.to_bytes(name), LuaVM.C_SITE, null))

  # Runs fn, restores the stack and converts the JS errors
  api_protect: (fn) ->
    depth  = @depth
    ccalls = @ccalls
    try
      fn()
    catch e
      error = @lua_error(e)
      @depth  = depth
      @ccalls = ccalls
      throw error

  api_call: (fn, args, desc) ->
    lua_args = (LuaVM.to_lua(a) for a in args)
    site = if desc then new LuaSite('?', -1, null, null) else LuaVM.C_SITE
    site.desc = desc if desc
    results = @api_protect(=> @call_c(fn, lua_args, site))
    (LuaVM.to_js(r) for r in results)

  # JS error -> LuaError
  lua_error: (e) ->
    return e if e instanceof LuaError
    if LuaVM.is_stack_overflow(e)
      return new LuaError(null, @where(1) + 'stack overflow', true)
    error = new LuaError(null, "internal error: #{e and e.message or e}", true)
    error.cause = e
    error

  # ---------- compilation ----------

  # code: byte string, source: chunk name ('=level', '@file', or the code)
  # Returns the main function (LuaClosure). Throws LuaError (syntax errors)
  compile: (code, source) ->
    try
      parser = new LuaParser(code, LuaValue.chunkid(source, 80))
      ast    = parser.parse()
      proto  = new LuaCompiler(this, LuaValue.chunkid(source, 60)).compile(ast)
    catch e
      throw e if not LuaVM.is_stack_overflow(e)
      # expression too long for the JS stack (the real Lua accepts it)
      msg = "#{LuaValue.chunkid(source, 80)}: expression too complex"
      throw new LuaError(null, msg, true)
    new LuaClosure(proto, [], @globals)

  native: (name, fn) ->
    new LuaNativeFunction(name, fn)

  # ---------- calls ----------

  call_at: (fn, args, site) ->
    if not (fn instanceof LuaFunction)
      if typeof fn == 'function'
        return @call_js(fn, args, site)
      tm = @metamethod(fn, '__call')
      if tm instanceof LuaFunction
        args = [fn].concat(args)
        fn   = tm
      else if typeof tm == 'function'
        return @call_js(tm, [fn].concat(args), site)
      else
        @type_error(site, fn, 'call', site.desc)
    d = @depth
    @rt_error(site, 'stack overflow') if d >= @max_depth
    @sites[d] = site
    @funcs[d] = fn
    @depth = d + 1
    r = fn.call(args)
    @depth = d
    r

  # Call made by the VM (metamethods) or by a built-in function (luaD_call)
  call_c: (fn, args, site) ->
    c = @ccalls += 1
    if c >= LuaVM.MAXCCALLS
      @rt_error(site, 'C stack overflow') if c == LuaVM.MAXCCALLS
      throw new LuaError(null, 'error in error handling', true) if c >= LuaVM.MAXCCALLS + (LuaVM.MAXCCALLS >> 3)
    r = @call_at(fn, args, site)
    @ccalls = c - 1
    r

  # Calls a JS function registered by the host
  call_js: (fn, args, site) ->
    d = @depth
    @rt_error(site, 'stack overflow') if d >= @max_depth
    @sites[d] = site
    @funcs[d] = fn
    @depth = d + 1
    js_args = (LuaVM.to_js(a) for a in args)
    try
      r = fn.apply(null, js_args)
    catch e
      throw e if e instanceof LuaError and e.from_lua
      @depth = d + 1
      if e instanceof LuaError
        msg = e.value # (already a byte string)
      else if LuaVM.is_stack_overflow(e)
        msg = 'stack overflow'
      else
        msg = LuaValue.to_bytes(String(if e and e.message != undefined then e.message else e))
      msg = @where(1) + msg if typeof msg == 'string' # like luaL_error
      @depth = d
      throw new LuaError(null, msg, true)
    @depth = d
    if r == undefined
      []
    else if Array.isArray(r)
      (LuaVM.to_lua(x) for x in r)
    else
      [LuaVM.to_lua(r)]

  # Position of the function at the given level of the stack ("chunk:line: ")
  # 1 = function that called the running built-in function
  where: (level) ->
    site = @sites[@depth - level]
    if site and site.line > 0 then "#{site.chunkid}:#{site.line}: " else ''

  # ---------- errors ----------

  rt_error: (pos, msg) ->
    msg = "#{pos.chunkid}:#{pos.line}: #{msg}" if pos and pos.line > 0
    throw new LuaError(null, msg, true)

  type_error: (pos, v, op, desc) ->
    t = LuaValue.type(v)
    if desc
      @rt_error(pos, "attempt to #{op} #{desc} (a #{t} value)")
    else
      @rt_error(pos, "attempt to #{op} a #{t} value")

  # luaL_error in a built-in function: position of the Lua code that called it
  lib_error: (msg) ->
    throw new LuaError(null, @where(1) + msg, true)

  arg_error: (narg, extramsg) ->
    site = @sites[@depth - 1]
    name = if site then site.name else null
    if site and site.kind == 'method'
      narg -= 1
      @lib_error("calling '#{name}' on bad self (#{extramsg})") if narg == 0
    name = '?' if not name
    @lib_error("bad argument ##{narg} to '#{name}' (#{extramsg})")

  type_arg_error: (args, i, tname) ->
    got = if i >= args.length then 'no value' else LuaValue.type(args[i])
    @arg_error(i + 1, "#{tname} expected, got #{got}")

  # ---------- arguments of the built-in functions (i: 0-based) ----------

  check_any: (args, i) ->
    @arg_error(i + 1, 'value expected') if i >= args.length
    args[i]

  check_table: (args, i) ->
    v = args[i]
    @type_arg_error(args, i, 'table') if not (v instanceof LuaTable)
    v

  check_number: (args, i) ->
    v = args[i]
    return v if typeof v == 'number'
    n = LuaValue.tonumber(v)
    @type_arg_error(args, i, 'number') if n == null
    n

  check_int: (args, i) ->
    @check_number(args, i) | 0

  opt_int: (args, i, def) ->
    if args[i] == undefined then def else @check_int(args, i)

  opt_number: (args, i, def) ->
    if args[i] == undefined then def else @check_number(args, i)

  check_string: (args, i) ->
    v = args[i]
    return v if typeof v == 'string'
    return LuaValue.number2string(v) if typeof v == 'number'
    @type_arg_error(args, i, 'string')

  opt_string: (args, i, def) ->
    if args[i] == undefined then def else @check_string(args, i)

  check_function: (args, i) ->
    v = args[i]
    @type_arg_error(args, i, 'function') if not LuaVM.is_function(v)
    v

  # ---------- metamethods and operations (lvm.c) ----------

  metatable: (v) ->
    if v instanceof LuaTable or v instanceof LuaUserdata then v.metatable else undefined

  metamethod: (v, event) ->
    mt = if v instanceof LuaTable or v instanceof LuaUserdata then v.metatable else undefined
    if mt == undefined then undefined else mt.get_str(event)

  index: (o, k, pos, desc) ->
    loop_count = 0
    while loop_count < LuaVM.MAXTAGLOOP
      if o instanceof LuaTable
        v = o.get(k)
        return v if v != undefined
        mt = o.metatable
        return undefined if mt == undefined
        tm = mt.get_str('__index')
        return undefined if tm == undefined
      else
        tm = @metamethod(o, '__index')
        @type_error(pos, o, 'index', (if loop_count == 0 then desc else null)) if tm == undefined
      if LuaVM.is_function(tm)
        return @call_c(tm, [o, k], pos)[0]
      o = tm
      loop_count += 1
    @rt_error(pos, 'loop in gettable')

  settable_str: (o, k, v, pos, desc) ->
    if o instanceof LuaTable and o.metatable == undefined
      o.set(k, v)
    else
      @settable(o, k, v, pos, desc)
    return

  settable: (o, k, v, pos, desc) ->
    loop_count = 0
    while loop_count < LuaVM.MAXTAGLOOP
      if o instanceof LuaTable
        mt = o.metatable
        tm = if mt == undefined then undefined else mt.get_str('__newindex')
        if tm == undefined
          @rawset_checked(o, k, v, pos)
          return
        if o.get(k) != undefined
          o.set(k, v)
          return
        @check_key(k, pos)
        o.touch(k) # luaH_set creates the key before __newindex is called
      else
        tm = @metamethod(o, '__newindex')
        @type_error(pos, o, 'index', (if loop_count == 0 then desc else null)) if tm == undefined
      if LuaVM.is_function(tm)
        @call_c(tm, [o, k, v], pos)
        return
      o = tm
      loop_count += 1
    @rt_error(pos, 'loop in settable')

  set_env_global: (env, name, v, pos) ->
    if env.metatable == undefined
      env.set(name, v)
    else
      @settable(env, name, v, pos, null)
    return

  check_key: (k, pos) ->
    if k == undefined
      @rt_error(pos, 'table index is nil')
    else if typeof k == 'number' and k != k
      @rt_error(pos, 'table index is NaN')

  rawset_checked: (t, k, v, pos) ->
    @check_key(k, pos)
    t.set(k, v)
    return

  # SETLIST of a table constructor: stores values at stored+1..., returns the new count
  setlist: (t, values, stored) ->
    last = stored + values.length
    t.resize_array(last) if last > t.arr.length
    for v, i in values
      t.set(stored + i + 1, v)
    last

  @pow: (a, b) ->
    # C pow: pow(1, y) = 1 and pow(-1, +-inf) = 1, even for NaN
    return 1 if a == 1 or b == 0
    return 1 if a == -1 and (b == Infinity or b == -Infinity)
    Math.pow(a, b)

  arith: (event, a, b, pos, da, db) ->
    x = LuaValue.tonumber(a)
    y = LuaValue.tonumber(b)
    if x != null and y != null
      return switch event
        when '__add' then x + y
        when '__sub' then x - y
        when '__mul' then x * y
        when '__div' then x / y
        when '__mod' then x - Math.floor(x / y) * y
        when '__pow' then LuaVM.pow(x, y)
    tm = @metamethod(a, event)
    tm = @metamethod(b, event) if tm == undefined
    return @call_c(tm, [a, b], pos)[0] if tm != undefined
    if x == null
      @type_error(pos, a, 'perform arithmetic on', da)
    else
      @type_error(pos, b, 'perform arithmetic on', db)

  unm: (a, pos, desc) ->
    x = LuaValue.tonumber(a)
    return -x if x != null
    tm = @metamethod(a, '__unm')
    return @call_c(tm, [a, a], pos)[0] if tm != undefined
    @type_error(pos, a, 'perform arithmetic on', desc)

  len: (a, pos, desc) ->
    return a.length if typeof a == 'string'
    return a.length() if a instanceof LuaTable
    tm = @metamethod(a, '__len')
    return @call_c(tm, [a, undefined], pos)[0] if tm != undefined
    @type_error(pos, a, 'get length of', desc)

  concat: (a, b, pos, da, db) ->
    ta = typeof a
    tb = typeof b
    if (ta == 'string' or ta == 'number') and (tb == 'string' or tb == 'number')
      return LuaValue.tostr(a) + LuaValue.tostr(b)
    tm = @metamethod(a, '__concat')
    tm = @metamethod(b, '__concat') if tm == undefined
    return @call_c(tm, [a, b], pos)[0] if tm != undefined
    if ta == 'string' or ta == 'number'
      @type_error(pos, b, 'concatenate', db)
    else
      @type_error(pos, a, 'concatenate', da)

  # metamethod of comparison of two tables/userdata (get_compTM)
  comp_tm: (mt1, mt2, event) ->
    return undefined if mt1 == undefined
    tm1 = mt1.get_str(event)
    return undefined if tm1 == undefined
    return tm1 if mt1 == mt2
    return undefined if mt2 == undefined
    tm2 = mt2.get_str(event)
    return undefined if tm2 == undefined
    if tm1 == tm2 then tm1 else undefined

  # a == b for objects (a !== b)
  equals: (a, b, pos) ->
    if (a instanceof LuaTable and b instanceof LuaTable) or (a instanceof LuaUserdata and b instanceof LuaUserdata)
      tm = @comp_tm(a.metatable, b.metatable, '__eq')
      return LuaValue.truthy(@call_c(tm, [a, b], pos)[0]) if tm != undefined
    false

  order_error: (pos, a, b) ->
    t1 = LuaValue.type(a)
    t2 = LuaValue.type(b)
    if t1[2] == t2[2]
      @rt_error(pos, "attempt to compare two #{t1} values")
    else
      @rt_error(pos, "attempt to compare #{t1} with #{t2}")

  # -1: no metamethod
  order_tm: (a, b, event, pos) ->
    tm1 = @metamethod(a, event)
    return -1 if tm1 == undefined
    tm2 = @metamethod(b, event)
    return -1 if tm1 != tm2
    if LuaValue.truthy(@call_c(tm1, [a, b], pos)[0]) then 1 else 0

  less_than: (a, b, pos) ->
    t1 = LuaValue.type(a)
    return @order_error(pos, a, b) if t1 != LuaValue.type(b)
    return a < b if t1 == 'number' or t1 == 'string'
    res = @order_tm(a, b, '__lt', pos)
    return res == 1 if res != -1
    @order_error(pos, a, b)

  less_equal: (a, b, pos) ->
    t1 = LuaValue.type(a)
    return @order_error(pos, a, b) if t1 != LuaValue.type(b)
    return a <= b if t1 == 'number' or t1 == 'string'
    res = @order_tm(a, b, '__le', pos)
    return res == 1 if res != -1
    res = @order_tm(b, a, '__lt', pos)
    return res == 0 if res != -1
    @order_error(pos, a, b)

  # tostring() of the base library (with __tostring)
  tostring: (v) ->
    tm = @metamethod(v, '__tostring')
    return @call_c(tm, [v], LuaVM.C_SITE)[0] if tm != undefined
    LuaVM.raw_tostring(v)

  @raw_tostring: (v) ->
    switch typeof v
      when 'string'    then v
      when 'number'    then LuaValue.number2string(v)
      when 'boolean'   then (if v then 'true' else 'false')
      when 'undefined' then 'nil'
      else
        return 'nil' if v == null
        "#{LuaValue.type(v)}: #{LuaValue.address(v)}"
