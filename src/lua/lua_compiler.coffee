# Compiler of the Lua 5.1 AST (LuaParser) into JS closures, run by LuaVM.
#
# Each expression becomes a function (fr) -> value, where fr is the LuaFrame of
# the running Lua function: fr.r = locals (slots), fr.u = upvalues (boxes),
# fr.va = varargs, fr.cl = closure (and its environment fr.cl.env).
# Locals captured by inner functions live in boxes ({v}), created when the
# local is declared: each iteration of a loop gets a fresh local.
# Statements return a signal: 0/undefined (normal), 1 (break), 2 (return,
# values in fr.ret).

class LuaBox
  constructor: (v) ->
    @v = v

class LuaFrame
  constructor: (cl, nslots) ->
    @cl  = cl
    @u   = cl.upvals
    @r   = new Array(nslots)
    @va  = undefined
    @ret = undefined

# Position in the code (for the error messages) and description of a call
# site: kind and name of the called function ("global 'foo'")
class LuaSite
  constructor: (chunkid, line, kind, name) ->
    @chunkid = chunkid
    @line    = line
    @kind    = kind
    @name    = name
    @desc    = if kind then "#{kind} '#{name}'" else null

# Compiled function
class LuaProto
  constructor: (name, chunkid, line) ->
    @name    = name
    @chunkid = chunkid
    @line    = line
    @invoke  = null # (closure, args) -> results

class LuaCompiler

  @BREAK:  1
  @RETURN: 2

  # chunkid: name of the chunk in the runtime errors
  constructor: (vm, chunkid) ->
    @vm      = vm
    @chunkid = chunkid

  site: (line, kind = null, name = null) ->
    new LuaSite(@chunkid, line, kind, name)

  # Description of the value of an expression in the error messages
  # (like getobjname of ldebug.c)
  desc: (n) ->
    switch n.k
      when 'local'  then "local '#{n.name}'"
      when 'upval'  then "upvalue '#{n.name}'"
      when 'global' then "global '#{n.name}'"
      when 'index'  then (if n.key.k == 'str' then "field '#{n.key.v}'" else "field '?'")
      when 'paren'  then @desc(n.e)
      else null

  # Site of a call (kind and name of the called function)
  call_site: (n) ->
    if n.k == 'method'
      return @site(n.line, 'method', n.name)
    f = n.fn
    f = f.e while f.k == 'paren'
    switch f.k
      when 'local'  then @site(n.line, 'local', f.name)
      when 'upval'  then @site(n.line, 'upvalue', f.name)
      when 'global' then @site(n.line, 'global', f.name)
      when 'index'  then @site(n.line, 'field', (if f.key.k == 'str' then f.key.v else '?'))
      else @site(n.line)

  is_multi: (n) ->
    n.k == 'call' or n.k == 'method' or n.k == 'vararg'

  # ---------- functions ----------

  compile: (ast) ->
    @proto(ast, 'main chunk')

  proto: (f, name) ->
    proto  = new LuaProto(name, @chunkid, f.line)
    saved_constants = @constants
    @constants = new Map()
    body   = @block(f.body)
    @constants = saved_constants
    nslots = f.nslots
    params = f.params
    np     = params.length
    pslots = (p.slot for p in params)
    pcapt  = (p.captured for p in params)
    any_captured = pcapt.indexOf(true) >= 0
    is_vararg    = f.is_vararg
    uses_vararg  = f.uses_vararg
    arg_var      = f.arg_var
    needs_arg    = f.needs_arg
    RETURN       = LuaCompiler.RETURN

    if not is_vararg and not any_captured and np <= 3
      # fast paths
      switch np
        when 0
          proto.invoke = (cl, args) ->
            fr = new LuaFrame(cl, nslots)
            if body(fr) == RETURN then fr.ret else []
        when 1
          s0 = pslots[0]
          proto.invoke = (cl, args) ->
            fr = new LuaFrame(cl, nslots)
            fr.r[s0] = args[0]
            if body(fr) == RETURN then fr.ret else []
        when 2
          s0 = pslots[0]
          s1 = pslots[1]
          proto.invoke = (cl, args) ->
            fr = new LuaFrame(cl, nslots)
            r = fr.r
            r[s0] = args[0]
            r[s1] = args[1]
            if body(fr) == RETURN then fr.ret else []
        when 3
          s0 = pslots[0]
          s1 = pslots[1]
          s2 = pslots[2]
          proto.invoke = (cl, args) ->
            fr = new LuaFrame(cl, nslots)
            r = fr.r
            r[s0] = args[0]
            r[s1] = args[1]
            r[s2] = args[2]
            if body(fr) == RETURN then fr.ret else []
    else
      proto.invoke = (cl, args) ->
        fr = new LuaFrame(cl, nslots)
        r = fr.r
        i = 0
        while i < np
          if pcapt[i] then r[pslots[i]] = new LuaBox(args[i]) else r[pslots[i]] = args[i]
          i += 1
        if is_vararg
          va = if args.length > np then args.slice(np) else []
          fr.va = va if uses_vararg
          if arg_var
            # LUA_COMPAT_VARARG: local 'arg' = { ..., n = #varargs } if '...' isn't used
            t = undefined
            if needs_arg
              t = new LuaTable(va.length, 1)
              t.arr[j] = v for v, j in va
              t.set('n', va.length)
            if arg_var.captured then r[arg_var.slot] = new LuaBox(t) else r[arg_var.slot] = t
        if body(fr) == RETURN then fr.ret else []
    proto

  closure: (n) ->
    proto  = @proto(n.f, 'function')
    ups    = n.f.upvals
    nups   = ups.length
    locals = (u.from_local for u in ups)
    index  = ((if u.from_local then u.slot else u.idx) for u in ups)
    if nups == 0
      (fr) -> new LuaClosure(proto, [], fr.cl.env)
    else
      (fr) ->
        upvals = new Array(nups)
        i = 0
        while i < nups
          upvals[i] = if locals[i] then fr.r[index[i]] else fr.u[index[i]]
          i += 1
        new LuaClosure(proto, upvals, fr.cl.env)

  # ---------- expressions ----------

  # (fr) -> value
  expr: (n) ->
    switch n.k
      when 'nil'   then -> undefined
      when 'true'  then -> true
      when 'false' then -> false
      when 'num'
        v = n.v
        if @constants.has(v) then v = @constants.get(v) else @constants.set(v, v)
        -> v
      when 'str'
        v = n.v
        -> v
      when 'vararg'
        (fr) -> fr.va[0]
      when 'function'
        @closure(n)
      when 'local'
        slot = n.v.slot
        if n.v.captured then (fr) -> fr.r[slot].v else (fr) -> fr.r[slot]
      when 'upval'
        idx = n.idx
        (fr) -> fr.u[idx].v
      when 'global' then @global_get(n)
      when 'index'  then @index_get(n)
      when 'call', 'method'
        c = @call(n)
        (fr) -> c(fr)[0]
      when 'paren' then @expr(n.e)
      when 'and'
        a = @expr(n.a)
        b = @expr(n.b)
        (fr) ->
          v = a(fr)
          if v == undefined or v == false then v else b(fr)
      when 'or'
        a = @expr(n.a)
        b = @expr(n.b)
        (fr) ->
          v = a(fr)
          if v == undefined or v == false then b(fr) else v
      when 'not'
        a = @expr(n.a)
        (fr) ->
          v = a(fr)
          v == undefined or v == false
      when 'unm' then @unary_minus(n)
      when 'len' then @length(n)
      when 'bin' then @binary(n)
      when 'table' then @table(n)
      else
        throw new Error("LuaCompiler: unknown expression #{n.k}")

  # (fr) -> Array of values (calls and '...' give all their values)
  multi: (n) ->
    switch n.k
      when 'call', 'method' then @call(n)
      when 'vararg' then (fr) -> fr.va
      else
        e = @expr(n)
        (fr) -> [e(fr)]

  # (fr) -> Array of values
  explist: (list) ->
    n = list.length
    return (-> []) if n == 0
    last = list[n - 1]
    if @is_multi(last)
      return @multi(last) if n == 1
      firsts = (@expr(e) for e in list[0...n - 1])
      lm     = @multi(last)
      (fr) ->
        out = []
        out.push(f(fr)) for f in firsts
        rest = lm(fr)
        out.push(v) for v in rest
        out
    else
      switch n
        when 1
          a = @expr(list[0])
          (fr) -> [a(fr)]
        when 2
          a = @expr(list[0])
          b = @expr(list[1])
          (fr) -> [a(fr), b(fr)]
        when 3
          a = @expr(list[0])
          b = @expr(list[1])
          c = @expr(list[2])
          (fr) -> [a(fr), b(fr), c(fr)]
        else
          fs = (@expr(e) for e in list)
          (fr) -> (f(fr) for f in fs)

  global_get: (n) ->
    vm   = @vm
    name = n.name
    pos  = @site(n.line)
    (fr) ->
      env = fr.cl.env
      e = env.hash.get(name)
      if e != undefined and e.v != undefined
        e.v
      else if env.metatable == undefined
        undefined
      else
        vm.index(env, name, pos, null)

  index_get: (n) ->
    vm   = @vm
    obj  = @expr(n.obj)
    pos  = @site(n.line)
    desc = @desc(n.obj)
    if n.key.k == 'str'
      key = n.key.v
      (fr) ->
        o = obj(fr)
        if o instanceof LuaTable
          e = o.hash.get(key)
          if e != undefined and e.v != undefined
            return e.v
          return undefined if o.metatable == undefined
        vm.index(o, key, pos, desc)
    else
      keyf = @expr(n.key)
      (fr) ->
        o = obj(fr)
        k = keyf(fr)
        if o instanceof LuaTable
          v = o.get(k)
          return v if v != undefined or o.metatable == undefined
        vm.index(o, k, pos, desc)

  # (fr) -> Array of results
  call: (n) ->
    vm   = @vm
    site = @call_site(n)
    if n.k == 'method'
      obj  = @expr(n.obj)
      name = n.name
      pos  = @site(n.self_line)
      desc = @desc(n.obj)
      args = n.args
      nargs = args.length
      if nargs == 0
        (fr) ->
          o = obj(fr)
          if o instanceof LuaTable and (e = o.hash.get(name)) != undefined and e.v != undefined
            f = e.v
          else
            f = vm.index(o, name, pos, desc)
          vm.call_at(f, [o], site)
      else if nargs == 1 and not @is_multi(args[0])
        a0 = @expr(args[0])
        (fr) ->
          o = obj(fr)
          if o instanceof LuaTable and (e = o.hash.get(name)) != undefined and e.v != undefined
            f = e.v
          else
            f = vm.index(o, name, pos, desc)
          vm.call_at(f, [o, a0(fr)], site)
      else
        list = @explist(args)
        (fr) ->
          o = obj(fr)
          if o instanceof LuaTable and (e = o.hash.get(name)) != undefined and e.v != undefined
            f = e.v
          else
            f = vm.index(o, name, pos, desc)
          vm.call_at(f, [o].concat(list(fr)), site)
    else
      fn   = @expr(n.fn)
      list = @explist(n.args)
      (fr) ->
        f = fn(fr)
        vm.call_at(f, list(fr), site)

  arith_fn: (op) ->
    switch op
      when '+' then '__add'
      when '-' then '__sub'
      when '*' then '__mul'
      when '/' then '__div'
      when '%' then '__mod'
      when '^' then '__pow'

  binary: (n) ->
    vm  = @vm
    a   = @expr(n.a)
    b   = @expr(n.b)
    pos = @site(n.line)
    da  = @desc(n.a)
    db  = @desc(n.b)
    switch n.op
      when '+'
        (fr) ->
          x = a(fr)
          y = b(fr)
          if typeof x == 'number' and typeof y == 'number' then x + y else vm.arith('__add', x, y, pos, da, db)
      when '-'
        (fr) ->
          x = a(fr)
          y = b(fr)
          if typeof x == 'number' and typeof y == 'number' then x - y else vm.arith('__sub', x, y, pos, da, db)
      when '*'
        (fr) ->
          x = a(fr)
          y = b(fr)
          if typeof x == 'number' and typeof y == 'number' then x * y else vm.arith('__mul', x, y, pos, da, db)
      when '/'
        (fr) ->
          x = a(fr)
          y = b(fr)
          if typeof x == 'number' and typeof y == 'number' then x / y else vm.arith('__div', x, y, pos, da, db)
      when '%'
        (fr) ->
          x = a(fr)
          y = b(fr)
          if typeof x == 'number' and typeof y == 'number' then x - Math.floor(x / y) * y else vm.arith('__mod', x, y, pos, da, db)
      when '^'
        (fr) ->
          x = a(fr)
          y = b(fr)
          if typeof x == 'number' and typeof y == 'number' then LuaVM.pow(x, y) else vm.arith('__pow', x, y, pos, da, db)
      when '..'
        (fr) ->
          x = a(fr)
          y = b(fr)
          if typeof x == 'string' and typeof y == 'string' then x + y else vm.concat(x, y, pos, da, db)
      when '=='
        (fr) ->
          x = a(fr)
          y = b(fr)
          if x == y then true else if typeof x != 'object' or typeof y != 'object' then false else vm.equals(x, y, pos)
      when '~='
        (fr) ->
          x = a(fr)
          y = b(fr)
          if x == y then false else if typeof x != 'object' or typeof y != 'object' then true else not vm.equals(x, y, pos)
      when '<'
        (fr) ->
          x = a(fr)
          y = b(fr)
          if (typeof x == 'number' and typeof y == 'number') or (typeof x == 'string' and typeof y == 'string') then x < y else vm.less_than(x, y, pos)
      when '<='
        (fr) ->
          x = a(fr)
          y = b(fr)
          if (typeof x == 'number' and typeof y == 'number') or (typeof x == 'string' and typeof y == 'string') then x <= y else vm.less_equal(x, y, pos)
      when '>'
        (fr) ->
          x = a(fr)
          y = b(fr)
          if (typeof x == 'number' and typeof y == 'number') or (typeof x == 'string' and typeof y == 'string') then y < x else vm.less_than(y, x, pos)
      when '>='
        (fr) ->
          x = a(fr)
          y = b(fr)
          if (typeof x == 'number' and typeof y == 'number') or (typeof x == 'string' and typeof y == 'string') then y <= x else vm.less_equal(y, x, pos)
      else
        throw new Error("LuaCompiler: unknown operator #{n.op}")

  unary_minus: (n) ->
    vm   = @vm
    a    = @expr(n.a)
    pos  = @site(n.line)
    desc = @desc(n.a)
    (fr) ->
      x = a(fr)
      if typeof x == 'number' then -x else vm.unm(x, pos, desc)

  length: (n) ->
    vm   = @vm
    a    = @expr(n.a)
    pos  = @site(n.line)
    desc = @desc(n.a)
    (fr) ->
      x = a(fr)
      if typeof x == 'string' then x.length
      else if x instanceof LuaTable then x.length()
      else vm.len(x, pos, desc)

  # int2fb + fb2int: size of the parts of a new table (OP_NEWTABLE)
  @fb: (x) ->
    e = 0
    while x >= 16
      x = (x + 1) >> 1
      e += 1
    return x if x < 8
    ((x - 8) + 8) << (e + 1 - 1)

  table: (n) ->
    vm    = @vm
    pos   = @site(n.line)
    na    = LuaCompiler.fb(n.na)
    nh    = LuaCompiler.fb(n.nh)
    items = n.items

    if items.length == 0
      return -> new LuaTable(na, nh)

    # only positional items (no multiple results): straight to the array part
    if n.nh == 0 and not n.multret and items.length <= 50
      fs = (@expr(item.val) for item in items)
      count = fs.length
      return (fr) ->
        t = new LuaTable(na, 0)
        arr = t.arr
        i = 0
        while i < count
          arr[i] = fs[i](fr)
          i += 1
        t

    # general case: fields set in order, positional values buffered and stored
    # by groups of 50 (SETLIST), like the code of luac
    ops = []
    for item, i in items
      last = i == items.length - 1
      if item.t == 'pos'
        if last and n.multret
          ops.push({ t: 'multi', f: @multi(item.val) })
        else
          ops.push({ t: 'pos', f: @expr(item.val) })
      else
        ops.push({ t: 'rec', k: @expr(item.key), f: @expr(item.val), pos: @site(item.line) })
    count = ops.length
    (fr) ->
      t       = new LuaTable(na, nh)
      pending = []
      stored  = 0
      i = 0
      while i < count
        op = ops[i]
        if pending.length == 50
          stored = vm.setlist(t, pending, stored)
          pending = []
        if op.t == 'pos'
          pending.push(op.f(fr))
        else if op.t == 'rec'
          k = op.k(fr)
          v = op.f(fr)
          vm.rawset_checked(t, k, v, op.pos)
        else
          pending.push(v) for v in op.f(fr)
        i += 1
      vm.setlist(t, pending, stored) if pending.length > 0
      t

  # ---------- statements ----------

  # (fr) -> signal
  block: (stmts) ->
    fs = (@stmt(s) for s in stmts)
    n  = fs.length
    switch n
      when 0 then -> 0
      when 1 then fs[0]
      when 2
        s0 = fs[0]
        s1 = fs[1]
        (fr) -> s0(fr) or s1(fr)
      when 3
        s0 = fs[0]
        s1 = fs[1]
        s2 = fs[2]
        (fr) -> s0(fr) or s1(fr) or s2(fr)
      else
        (fr) ->
          i = 0
          while i < n
            sig = fs[i](fr)
            return sig if sig
            i += 1
          0

  stmt: (s) ->
    switch s.s
      when 'local'     then @local_stat(s)
      when 'assign'    then @assign_stat(s)
      when 'call'
        c = @call(s.call)
        (fr) ->
          c(fr)
          0
      when 'do'        then @block(s.body)
      when 'while'     then @while_stat(s)
      when 'repeat'    then @repeat_stat(s)
      when 'if'        then @if_stat(s)
      when 'fornum'    then @fornum_stat(s)
      when 'forin'     then @forin_stat(s)
      when 'localfunc' then @localfunc_stat(s)
      when 'return'    then @return_stat(s)
      when 'break'     then -> 1
      else
        throw new Error("LuaCompiler: unknown statement #{s.s}")

  # Function that stores a value in a new local
  local_setter: (v) ->
    slot = v.slot
    if v.captured
      (fr, x) -> fr.r[slot] = new LuaBox(x)
    else
      (fr, x) -> fr.r[slot] = x

  local_stat: (s) ->
    vars  = s.vars
    exprs = s.exprs
    if vars.length == 1 and exprs.length == 1 and not @is_multi(exprs[0])
      slot = vars[0].slot
      e = @expr(exprs[0])
      if vars[0].captured
        return (fr) ->
          fr.r[slot] = new LuaBox(e(fr))
          0
      else
        return (fr) ->
          fr.r[slot] = e(fr)
          0
    setters = (@local_setter(v) for v in vars)
    nvars   = vars.length
    if exprs.length == 0
      return (fr) ->
        set(fr, undefined) for set in setters
        0
    list = @explist(exprs)
    (fr) ->
      values = list(fr)
      i = 0
      while i < nvars
        setters[i](fr, values[i])
        i += 1
      0

  localfunc_stat: (s) ->
    slot = s.v.slot
    f    = @closure(s.f)
    if s.v.captured
      (fr) ->
        box = fr.r[slot] = new LuaBox(undefined)
        box.v = f(fr)
        0
    else
      (fr) ->
        fr.r[slot] = f(fr)
        0

  # Target of an assignment: { prepare: (fr) -> state, store: (fr, state, value) }
  assign_target: (t, line) ->
    vm  = @vm
    pos = @site(line)
    switch t.k
      when 'local'
        slot = t.v.slot
        if t.v.captured
          { prepare: null, store: (fr, st, x) -> fr.r[slot].v = x }
        else
          { prepare: null, store: (fr, st, x) -> fr.r[slot] = x }
      when 'upval'
        idx = t.idx
        { prepare: null, store: (fr, st, x) -> fr.u[idx].v = x }
      when 'global'
        name = t.name
        { prepare: null, store: (fr, st, x) -> vm.set_env_global(fr.cl.env, name, x, pos) }
      when 'index'
        obj  = @expr(t.obj)
        desc = @desc(t.obj)
        if t.key.k == 'str'
          key = t.key.v
          {
            prepare: (fr) -> obj(fr)
            store:   (fr, o, x) -> vm.settable_str(o, key, x, pos, desc)
          }
        else
          keyf = @expr(t.key)
          {
            prepare: (fr) -> [obj(fr), keyf(fr)]
            store:   (fr, st, x) -> vm.settable(st[0], st[1], x, pos, desc)
          }

  assign_stat: (s) ->
    vm      = @vm
    targets = s.targets
    exprs   = s.exprs
    pos     = @site(s.line)

    if targets.length == 1 and exprs.length == 1 and not @is_multi(exprs[0])
      t = targets[0]
      e = @expr(exprs[0])
      switch t.k
        when 'local'
          slot = t.v.slot
          if t.v.captured
            return (fr) ->
              fr.r[slot].v = e(fr)
              0
          else
            return (fr) ->
              fr.r[slot] = e(fr)
              0
        when 'upval'
          idx = t.idx
          return (fr) ->
            fr.u[idx].v = e(fr)
            0
        when 'global'
          name = t.name
          return (fr) ->
            x   = e(fr)
            env = fr.cl.env
            if env.metatable == undefined and (entry = env.hash.get(name)) != undefined
              entry.v = x
            else
              vm.set_env_global(env, name, x, pos)
            0
        when 'index'
          obj  = @expr(t.obj)
          desc = @desc(t.obj)
          if t.key.k == 'str'
            key = t.key.v
            return (fr) ->
              o = obj(fr)
              x = e(fr)
              if o instanceof LuaTable and o.metatable == undefined and (entry = o.hash.get(key)) != undefined
                entry.v = x
              else
                vm.settable_str(o, key, x, pos, desc)
              0
          else
            keyf = @expr(t.key)
            return (fr) ->
              o = obj(fr)
              k = keyf(fr)
              x = e(fr)
              vm.settable(o, k, x, pos, desc)
              0

    # multiple assignment: evaluate the tables and keys of the targets, then
    # the values, then store from right to left (like luac)
    tgts  = (@assign_target(t, s.line) for t in targets)
    ntgts = tgts.length
    list  = @explist(exprs)
    (fr) ->
      states = new Array(ntgts)
      i = 0
      while i < ntgts
        states[i] = tgts[i].prepare(fr) if tgts[i].prepare
        i += 1
      values = list(fr)
      i = ntgts - 1
      while i >= 0
        tgts[i].store(fr, states[i], values[i])
        i -= 1
      0

  while_stat: (s) ->
    cond = @expr(s.cond)
    body = @block(s.body)
    (fr) ->
      while (c = cond(fr)) != undefined and c != false
        sig = body(fr)
        if sig
          break if sig == 1
          return sig
      0

  repeat_stat: (s) ->
    cond = @expr(s.cond)
    body = @block(s.body)
    (fr) ->
      loop
        sig = body(fr)
        if sig
          break if sig == 1
          return sig
        c = cond(fr)
        break if c != undefined and c != false
      0

  if_stat: (s) ->
    conds  = (@expr(c) for c in s.conds)
    blocks = (@block(b) for b in s.blocks)
    else_block = if s.else_block then @block(s.else_block) else null
    if conds.length == 1
      c0 = conds[0]
      b0 = blocks[0]
      if else_block
        (fr) ->
          c = c0(fr)
          if c != undefined and c != false then b0(fr) else else_block(fr)
      else
        (fr) ->
          c = c0(fr)
          if c != undefined and c != false then b0(fr) else 0
    else
      n = conds.length
      (fr) ->
        i = 0
        while i < n
          c = conds[i](fr)
          return blocks[i](fr) if c != undefined and c != false
          i += 1
        if else_block then else_block(fr) else 0

  fornum_stat: (s) ->
    vm    = @vm
    start = @expr(s.start)
    limit = @expr(s.limit)
    step  = if s.step then @expr(s.step) else null
    body  = @block(s.body)
    pos   = @site(s.line)
    slot  = s.v.slot
    captured = s.v.captured
    (fr) ->
      a = start(fr)
      b = limit(fr)
      c = if step then step(fr) else 1
      if typeof a != 'number'
        a = LuaValue.tonumber(a)
        vm.rt_error(pos, "'for' initial value must be a number") if a == null
      if typeof b != 'number'
        b = LuaValue.tonumber(b)
        vm.rt_error(pos, "'for' limit must be a number") if b == null
      if typeof c != 'number'
        c = LuaValue.tonumber(c)
        vm.rt_error(pos, "'for' step must be a number") if c == null
      r = fr.r
      i = a - c
      loop
        i += c
        break unless (if 0 < c then i <= b else b <= i)
        if captured then r[slot] = new LuaBox(i) else r[slot] = i
        sig = body(fr)
        if sig
          break if sig == 1
          return sig
      0

  forin_stat: (s) ->
    vm      = @vm
    list    = @explist(s.exprs)
    body    = @block(s.body)
    site    = new LuaSite(@chunkid, s.line, 'local', '(for generator)')
    site.desc = null # "attempt to call a nil value" (the register isn't a named local)
    setters = (@local_setter(v) for v in s.vars)
    nvars   = setters.length
    set0    = setters[0]
    set1    = setters[1]
    (fr) ->
      values = list(fr)
      f   = values[0]
      st  = values[1]
      ctl = values[2]
      next_fn = vm.next_fn
      loop
        if f == next_fn and st instanceof LuaTable
          rs = st.next(ctl)
          break if rs == null
        else if f == vm.ipairs_aux and st instanceof LuaTable and typeof ctl == 'number'
          k = (ctl | 0) + 1
          v = st.get_int(k)
          break if v == undefined
          rs = [k, v]
        else
          rs = vm.call_c(f, [st, ctl], site)
        ctl = rs[0]
        break if ctl == undefined
        if nvars == 2
          set0(fr, ctl)
          set1(fr, rs[1])
        else
          i = 0
          while i < nvars
            setters[i](fr, rs[i])
            i += 1
        sig = body(fr)
        if sig
          break if sig == 1
          return sig
      0

  return_stat: (s) ->
    exprs = s.exprs
    if exprs.length == 0
      return (fr) ->
        fr.ret = []
        2
    if exprs.length == 1 and not @is_multi(exprs[0])
      e = @expr(exprs[0])
      return (fr) ->
        fr.ret = [e(fr)]
        2
    list = @explist(exprs)
    (fr) ->
      fr.ret = list(fr)
      2
