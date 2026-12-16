# Libraries of the Lua 5.1 interpreter opened by X-Moto: base (lbaselib.c),
# math (lmathlib.c) and table (ltablib.c). Built-in functions take the Array
# of their arguments and return the Array of their results.

# Pseudo-random generator of math.random: the rand() of the GNU libc (the
# TYPE_3 additive feedback generator), as X-Moto has on Linux. The values
# differ from the ones of X-Moto on Windows and macOS (other rand()).
class LuaRandom
  @RAND_MAX: 2147483647

  constructor: (seed = 1) ->
    @seed(seed)

  seed: (seed) ->
    seed = seed >>> 0
    seed = 1 if seed == 0
    r = new Array(34)
    r[0] = seed | 0
    word = seed
    for i in [1...31]
      hi   = Math.trunc(word / 127773)
      lo   = word % 127773
      word = 16807 * lo - 2836 * hi
      word += 2147483647 if word < 0
      r[i] = word
    r[i] = r[i - 31] for i in [31...34]
    @r = r
    @i = 34
    @next() for i in [0...310]
    return

  # rand(): 0 .. RAND_MAX
  next: ->
    r = @r
    i = @i
    v = (r[(i - 31) % 34] + r[(i - 3) % 34]) | 0
    r[i % 34] = v
    @i = i + 1
    (v >>> 0) >>> 1

class LuaStdlib

  @open: (vm) ->
    G = vm.globals
    LuaStdlib.open_base(vm, G)
    G.set('math', LuaStdlib.open_math(vm))
    G.set('table', LuaStdlib.open_table(vm))
    return

  @register: (vm, table, functions) ->
    for own name, fn of functions
      table.set(name, vm.native(name, fn))
    table

  # ---------- base ----------

  @open_base: (vm, G) ->
    G.set('_G', G)
    G.set('_VERSION', 'Lua 5.1')

    LuaStdlib.register(vm, G, {
      assert: (args) ->
        vm.check_any(args, 0)
        if not LuaValue.truthy(args[0])
          vm.lib_error(vm.opt_string(args, 1, 'assertion failed!'))
        args

      collectgarbage: (args) ->
        options = ['stop', 'restart', 'collect', 'count', 'step', 'setpause', 'setstepmul']
        opt = vm.opt_string(args, 0, 'collect')
        vm.arg_error(1, "invalid option '#{opt}'") if options.indexOf(opt) < 0
        vm.opt_int(args, 1, 0)
        switch opt
          when 'count' then [64]
          when 'step'  then [false]
          else [0]

      error: (args) ->
        msg   = args[0]
        level = vm.opt_int(args, 1, 1)
        if (typeof msg == 'string' or typeof msg == 'number') and level > 0
          msg = vm.where(level) + LuaValue.tostr(msg)
        throw new LuaError(null, msg, true)

      gcinfo: (args) ->
        [64]

      getfenv: (args) ->
        f = LuaStdlib.getfunc(vm, args, true)
        if f instanceof LuaClosure then [f.env] else [vm.globals]

      getmetatable: (args) ->
        vm.check_any(args, 0)
        mt = vm.metatable(args[0])
        return [undefined] if mt == undefined
        protected_mt = mt.get_str('__metatable')
        [if protected_mt != undefined then protected_mt else mt]

      load: (args) ->
        reader = vm.check_function(args, 0)
        chunkname = vm.opt_string(args, 1, '=(load)')
        try
          code = ''
          loop
            piece = vm.call_c(reader, [], LuaVM.C_SITE)[0]
            break if piece == undefined
            piece = LuaValue.tostr(piece)
            vm.lib_error('reader function must return a string') if piece == null
            break if piece.length == 0
            code += piece
          [vm.compile(code, chunkname)]
        catch e
          throw e if not (e instanceof LuaError)
          [undefined, e.value]

      loadstring: (args) ->
        code = vm.check_string(args, 0)
        chunkname = vm.opt_string(args, 1, code)
        try
          [vm.compile(code, chunkname)]
        catch e
          throw e if not (e instanceof LuaError)
          [undefined, e.value]

      next: (args) ->
        t = vm.check_table(args, 0)
        r = t.next(args[1])
        if r == null then [undefined] else r

      pcall: (args) ->
        vm.check_any(args, 0)
        depth  = vm.depth
        ccalls = vm.ccalls
        try
          results = vm.call_c(args[0], args.slice(1), LuaVM.C_SITE)
        catch e
          error = vm.lua_error(e)
          vm.depth  = depth
          vm.ccalls = ccalls
          return [false, error.value]
        [true].concat(results)

      print: (args) ->
        tostring = vm.index(vm.globals, 'tostring', LuaVM.C_SITE, null)
        parts = []
        for v in args
          s = vm.call_c(tostring, [v], LuaVM.C_SITE)[0]
          s = LuaValue.tostr(s)
          vm.lib_error("'tostring' must return a string to 'print'") if s == null
          parts.push(s)
        vm.print_fn(LuaValue.from_bytes(parts.join('\t')))
        []

      rawequal: (args) ->
        vm.check_any(args, 0)
        vm.check_any(args, 1)
        [args[0] == args[1]]

      rawget: (args) ->
        t = vm.check_table(args, 0)
        vm.check_any(args, 1)
        [t.get(args[1])]

      rawset: (args) ->
        t = vm.check_table(args, 0)
        vm.check_any(args, 1)
        vm.check_any(args, 2)
        vm.rawset_checked(t, args[1], args[2], null)
        [t]

      select: (args) ->
        n = args.length
        if typeof args[0] == 'string' and args[0][0] == '#'
          return [n - 1]
        i = vm.check_int(args, 0)
        if i < 0 then i = n + i else if i > n then i = n
        vm.arg_error(1, 'index out of range') if i < 1
        args.slice(i)

      setfenv: (args) ->
        t = vm.check_table(args, 1)
        f = LuaStdlib.getfunc(vm, args, false)
        if typeof args[0] == 'number' and args[0] == 0
          vm.globals = t # environment of the thread
          return []
        if not (f instanceof LuaClosure)
          vm.lib_error("'setfenv' cannot change environment of given object")
        f.env = t
        [f]

      setmetatable: (args) ->
        t  = vm.check_table(args, 0)
        mt = args[1]
        if args.length < 2 or not (mt == undefined or mt instanceof LuaTable)
          vm.arg_error(2, 'nil or table expected')
        if t.metatable != undefined and t.metatable.get_str('__metatable') != undefined
          vm.lib_error('cannot change a protected metatable')
        t.metatable = mt
        [t]

      tonumber: (args) ->
        base = vm.opt_int(args, 1, 10)
        if base == 10
          vm.check_any(args, 0)
          n = LuaValue.tonumber(args[0])
          return [if n == null then undefined else n]
        s = vm.check_string(args, 0)
        vm.arg_error(2, 'base out of range') if not (2 <= base and base <= 36)
        n = LuaStdlib.strtoul(s, base)
        [if n == null then undefined else n]

      tostring: (args) ->
        vm.check_any(args, 0)
        [vm.tostring(args[0])]

      type: (args) ->
        vm.check_any(args, 0)
        [LuaValue.type(args[0])]

      unpack: (args) ->
        t = vm.check_table(args, 0)
        i = vm.opt_int(args, 1, 1)
        e = if args[2] == undefined then t.length() else vm.check_int(args, 2)
        return [] if i > e
        n = e - i + 1
        vm.lib_error('too many results to unpack') if n <= 0 or n >= 8000
        (t.get_int(k) for k in [i..e])

      xpcall: (args) ->
        vm.check_any(args, 1)
        handler = args[1]
        depth  = vm.depth
        ccalls = vm.ccalls
        try
          results = vm.call_c(args[0], [], LuaVM.C_SITE)
        catch e
          error = vm.lua_error(e)
          vm.depth  = depth
          vm.ccalls = ccalls
          try
            throw error if not LuaVM.is_function(handler)
            r = vm.call_c(handler, [error.value], LuaVM.C_SITE)
            return [false, r[0]]
          catch e2
            vm.depth  = depth
            vm.ccalls = ccalls
            return [false, 'error in error handling']
        [true].concat(results)

      newproxy: (args) ->
        u = new LuaUserdata()
        arg = args[0]
        if arg == true
          u.metatable = new LuaTable()
          vm.proxies ?= []
          vm.proxies.push(u.metatable)
        else if LuaValue.truthy(arg)
          valid = arg instanceof LuaUserdata and arg.metatable != undefined and vm.proxies and vm.proxies.indexOf(arg.metatable) >= 0
          vm.arg_error(1, 'boolean or proxy expected') if not valid
          u.metatable = arg.metatable
        [u]
    })

    vm.next_fn = G.get('next')

    ipairs_aux = vm.native('ipairs_aux', (args) ->
      i = vm.check_int(args, 1)
      t = vm.check_table(args, 0)
      i += 1
      v = t.get_int(i)
      if v == undefined then [] else [i, v]
    )
    vm.ipairs_aux = ipairs_aux
    LuaStdlib.register(vm, G, {
      ipairs: (args) ->
        t = vm.check_table(args, 0)
        [ipairs_aux, t, 0]
      pairs: (args) ->
        t = vm.check_table(args, 0)
        [vm.next_fn, t, undefined]
    })

    # coroutines are in the base library of Lua 5.1 but not supported here
    # (no level of X-Moto uses them)
    unsupported = (args) -> vm.lib_error('coroutines are not supported')
    G.set('coroutine', LuaStdlib.register(vm, new LuaTable(), {
      create: unsupported, resume: unsupported, status: unsupported,
      wrap: unsupported, yield: unsupported,
      running: (args) -> [undefined]
    }))
    return

  # Function at a level of the stack, or given (getfenv, setfenv)
  @getfunc: (vm, args, opt) ->
    f = args[0]
    return f if LuaVM.is_function(f)
    level = if opt then vm.opt_int(args, 0, 1) else vm.check_int(args, 0)
    vm.arg_error(1, 'level must be non-negative') if level < 0
    i = vm.depth - 1 - level
    vm.arg_error(1, 'invalid level') if i < 0
    vm.funcs[i]

  # strtoul + checks of tonumber(s, base). null if not a number
  @strtoul: (s, base) ->
    i = 0
    n = s.length
    i += 1 while i < n and LuaStdlib.is_space(s.charCodeAt(i))
    neg = false
    if s[i] == '+' or s[i] == '-'
      neg = s[i] == '-'
      i += 1
    if base == 16 and s[i] == '0' and (s[i + 1] == 'x' or s[i + 1] == 'X') and LuaStdlib.digit(s.charCodeAt(i + 2)) < 16
      i += 2
    start = i
    value = 0
    while i < n
      d = LuaStdlib.digit(s.charCodeAt(i))
      break if d >= base
      value = value * base + d
      i += 1
    return null if i == start # no digit
    i += 1 while i < n and LuaStdlib.is_space(s.charCodeAt(i))
    return null if i < n
    value = 18446744073709551615 if value > 18446744073709551615 # ULONG_MAX
    value = 18446744073709551616 - value if neg and value != 0
    value

  @is_space: (c) -> c == 32 or (c >= 9 and c <= 13)

  @digit: (c) ->
    if c >= 48 and c <= 57 then c - 48
    else if c >= 97 and c <= 122 then c - 87
    else if c >= 65 and c <= 90 then c - 55
    else 99

  # ---------- math ----------

  @open_math: (vm) ->
    random = new LuaRandom(1)
    math = LuaStdlib.register(vm, new LuaTable(), {
      abs:   (args) -> [Math.abs(vm.check_number(args, 0))]
      acos:  (args) -> [Math.acos(vm.check_number(args, 0))]
      asin:  (args) -> [Math.asin(vm.check_number(args, 0))]
      atan2: (args) -> [Math.atan2(vm.check_number(args, 0), vm.check_number(args, 1))]
      atan:  (args) -> [Math.atan(vm.check_number(args, 0))]
      ceil:  (args) -> [Math.ceil(vm.check_number(args, 0))]
      cosh:  (args) -> [Math.cosh(vm.check_number(args, 0))]
      cos:   (args) -> [Math.cos(vm.check_number(args, 0))]
      deg:   (args) -> [vm.check_number(args, 0) / (Math.PI / 180.0)]
      exp:   (args) -> [Math.exp(vm.check_number(args, 0))]
      floor: (args) -> [Math.floor(vm.check_number(args, 0))]
      fmod:  (args) -> [vm.check_number(args, 0) % vm.check_number(args, 1)]
      frexp: (args) -> LuaStdlib.frexp(vm.check_number(args, 0))
      ldexp: (args) -> [LuaStdlib.ldexp(vm.check_number(args, 0), vm.check_int(args, 1))]
      log10: (args) -> [Math.log10(vm.check_number(args, 0))]
      log:   (args) -> [Math.log(vm.check_number(args, 0))]
      max: (args) ->
        dmax = vm.check_number(args, 0)
        for i in [1...args.length] by 1
          d = vm.check_number(args, i)
          dmax = d if d > dmax
        [dmax]
      min: (args) ->
        dmin = vm.check_number(args, 0)
        for i in [1...args.length] by 1
          d = vm.check_number(args, i)
          dmin = d if d < dmin
        [dmin]
      modf: (args) ->
        x = vm.check_number(args, 0)
        if x == Infinity or x == -Infinity
          return [x, 0]
        ip = if x >= 0 then Math.floor(x) else Math.ceil(x)
        [ip, x - ip]
      pow:   (args) -> [LuaVM.pow(vm.check_number(args, 0), vm.check_number(args, 1))]
      rad:   (args) -> [vm.check_number(args, 0) * (Math.PI / 180.0)]
      random: (args) ->
        r = (random.next() % LuaRandom.RAND_MAX) / LuaRandom.RAND_MAX
        switch args.length
          when 0 then [r]
          when 1
            u = vm.check_int(args, 0)
            vm.arg_error(1, 'interval is empty') if not (1 <= u)
            [Math.floor(r * u) + 1]
          when 2
            l = vm.check_int(args, 0)
            u = vm.check_int(args, 1)
            vm.arg_error(2, 'interval is empty') if not (l <= u)
            [Math.floor(r * (u - l + 1)) + l]
          else
            vm.lib_error('wrong number of arguments')
      randomseed: (args) ->
        random.seed(vm.check_int(args, 0))
        []
      sinh:  (args) -> [Math.sinh(vm.check_number(args, 0))]
      sin:   (args) -> [Math.sin(vm.check_number(args, 0))]
      sqrt:  (args) -> [Math.sqrt(vm.check_number(args, 0))]
      tanh:  (args) -> [Math.tanh(vm.check_number(args, 0))]
      tan:   (args) -> [Math.tan(vm.check_number(args, 0))]
    })
    math.set('pi', Math.PI)
    math.set('huge', Infinity)
    math.set('mod', math.get('fmod')) # LUA_COMPAT_MOD
    vm.random = random
    math

  @frexp: (x) ->
    return [x, 0] if x == 0 or not isFinite(x)
    e = 0
    m = x
    if Math.abs(m) < 1e-300
      m *= 18446744073709551616 # 2^64
      e = -64
    k = Math.floor(Math.log2(Math.abs(m))) + 1
    m = m * Math.pow(2, -k)
    e += k
    while Math.abs(m) >= 1
      m /= 2
      e += 1
    while Math.abs(m) < 0.5
      m *= 2
      e -= 1
    [m, e]

  @ldexp: (m, e) ->
    while e > 1023
      m *= 8.98846567431158e307 # 2^1023
      e -= 1023
    while e < -1022
      m *= 2.2250738585072014e-308 # 2^-1022
      e += 1022
    m * Math.pow(2, e)

  # ---------- table ----------

  @open_table: (vm) ->
    aux_getn = (args) -> vm.check_table(args, 0).length()

    sort_comp = (t, comp, a, b) ->
      if comp != undefined
        LuaValue.truthy(vm.call_c(comp, [a, b], LuaVM.C_SITE)[0])
      else
        if (typeof a == 'number' and typeof b == 'number') or (typeof a == 'string' and typeof b == 'string')
          a < b
        else
          vm.less_than(a, b, null)

    # auxsort of ltablib.c (same comparisons, same order)
    auxsort = (t, comp, l, u) ->
      while l < u
        # sort elements a[l], a[(l+u)/2] and a[u]
        al = t.get_int(l)
        au = t.get_int(u)
        if sort_comp(t, comp, au, al) # a[u] < a[l]?
          t.set(l, au)
          t.set(u, al)
        break if u - l == 1 # only 2 elements
        i = Math.floor((l + u) / 2)
        ai = t.get_int(i)
        al = t.get_int(l)
        if sort_comp(t, comp, ai, al) # a[i] < a[l]?
          t.set(i, al)
          t.set(l, ai)
        else
          au = t.get_int(u)
          if sort_comp(t, comp, au, ai) # a[u] < a[i]?
            t.set(i, au)
            t.set(u, ai)
        break if u - l == 2 # only 3 elements
        P = t.get_int(i) # pivot
        t.set(i, t.get_int(u - 1))
        t.set(u - 1, P)
        # a[l] <= P == a[u-1] <= a[u], only need to sort from l+1 to u-2
        i = l
        j = u - 1
        loop # invariant: a[l..i] <= P <= a[j..u]
          # repeat ++i until a[i] >= P
          loop
            i += 1
            ai = t.get_int(i)
            break unless sort_comp(t, comp, ai, P)
            vm.lib_error('invalid order function for sorting') if i > u
          # repeat --j until a[j] <= P
          loop
            j -= 1
            aj = t.get_int(j)
            break unless sort_comp(t, comp, P, aj)
            vm.lib_error('invalid order function for sorting') if j < l
          break if j < i
          t.set(i, aj)
          t.set(j, ai)
        # swap pivot (a[u-1]) with a[i]
        a1 = t.get_int(u - 1)
        a2 = t.get_int(i)
        t.set(u - 1, a2)
        t.set(i, a1)
        # adjust so that smaller half is in [j..i] and larger one in [l..u]
        if i - l < u - i
          j = l
          i = i - 1
          l = i + 2
        else
          j = i + 1
          i = u
          u = j - 2
        auxsort(t, comp, j, i) # call recursively the smaller one
      return

    LuaStdlib.register(vm, new LuaTable(), {
      concat: (args) ->
        sep  = vm.opt_string(args, 1, '')
        t    = vm.check_table(args, 0)
        i    = vm.opt_int(args, 2, 1)
        last = if args[3] == undefined then t.length() else vm.check_int(args, 3)
        parts = []
        addfield = (k) ->
          v = LuaValue.tostr(t.get_int(k))
          vm.lib_error("invalid value (#{LuaValue.type(t.get_int(k))}) at index #{k} in table for 'concat'") if v == null
          parts.push(v)
        while i < last
          addfield(i)
          i += 1
        addfield(i) if i == last
        [parts.join(sep)]

      foreach: (args) ->
        t = vm.check_table(args, 0)
        f = vm.check_function(args, 1)
        k = undefined
        loop
          kv = t.next(k)
          break if kv == null
          k = kv[0]
          r = vm.call_c(f, [kv[0], kv[1]], LuaVM.C_SITE)[0]
          return [r] if r != undefined
        []

      foreachi: (args) ->
        n = aux_getn(args)
        t = args[0]
        f = vm.check_function(args, 1)
        for i in [1..n] by 1
          r = vm.call_c(f, [i, t.get_int(i)], LuaVM.C_SITE)[0]
          return [r] if r != undefined
        []

      getn: (args) ->
        [aux_getn(args)]

      maxn: (args) ->
        t = vm.check_table(args, 0)
        max = 0
        t.each((k, v) -> max = k if typeof k == 'number' and k > max)
        [max]

      insert: (args) ->
        e = aux_getn(args) + 1 # first empty element
        t = args[0]
        switch args.length
          when 2
            pos = e # insert new element at the end
          when 3
            pos = vm.check_int(args, 1) # 2nd argument is the position
            e = pos if pos > e # 'grow' array if necessary
            i = e
            while i > pos # move up elements
              t.set(i, t.get_int(i - 1))
              i -= 1
          else
            vm.lib_error("wrong number of arguments to 'insert'")
        t.set(pos, args[args.length - 1])
        []

      remove: (args) ->
        e = aux_getn(args)
        t = args[0]
        pos = vm.opt_int(args, 1, e)
        return [] if not (1 <= pos and pos <= e) # position is outside bounds
        result = t.get_int(pos)
        while pos < e
          t.set(pos, t.get_int(pos + 1))
          pos += 1
        t.set(e, undefined)
        [result]

      setn: (args) ->
        vm.check_table(args, 0)
        vm.lib_error("'setn' is obsolete")

      sort: (args) ->
        n = aux_getn(args)
        t = args[0]
        comp = args[1]
        vm.check_function(args, 1) if comp != undefined
        auxsort(t, comp, 1, n)
        []
    })
