# Parser of Lua 5.1 (port of lparser.c): byte string -> AST, with the scopes
# resolved (locals, upvalues, globals), compiled by LuaCompiler.
#
# Expression nodes: { k: 'nil' | 'true' | 'false' | 'num' | 'str' | 'vararg' |
#   'function' | 'local' | 'upval' | 'global' | 'index' | 'call' | 'method' |
#   'bin' | 'and' | 'or' | 'not' | 'unm' | 'len' | 'table' | 'paren', ... }
# Statement nodes: { s: 'local' | 'assign' | 'call' | 'do' | 'while' |
#   'repeat' | 'if' | 'fornum' | 'forin' | 'localfunc' | 'return' | 'break', ... }
# Functions: { params, is_vararg, arg_var, uses_vararg, body, nslots, upvals, line, chunkid }

class LuaParser

  @MAXVARS:     200
  @MAXUPVALUES: 60
  @MAXCCALLS:   200

  # left and right priorities of the binary operators
  @PRIORITY: {
    '+': [6, 6], '-': [6, 6], '*': [7, 7], '/': [7, 7], '%': [7, 7],
    '^': [10, 9], '..': [5, 4],
    '==': [3, 3], '~=': [3, 3], '<': [3, 3], '<=': [3, 3], '>': [3, 3], '>=': [3, 3],
    'and': [2, 2], 'or': [1, 1]
  }
  @UNARY_PRIORITY: 8

  # source: byte string, chunkid: name of the chunk in the messages
  constructor: (source, chunkid) ->
    @lx      = new LuaLexer(source, chunkid)
    @chunkid = chunkid
    @fs      = null
    @level   = 0

  # Returns the main function
  parse: ->
    @lx.next()
    fs = @open_func(0)
    fs.is_vararg   = true # main function is always vararg
    fs.uses_vararg = true
    body = @chunk()
    @check('eof')
    @close_func(body, [])

  # Constant folding of arithmetic on numerals (constfolding of lcode.c)
  @fold: (op, a, b) ->
    return null if a.k != 'num' or b.k != 'num'
    x = a.v
    y = b.v
    r = switch op
      when '+' then x + y
      when '-' then x - y
      when '*' then x * y
      when '/' then (if y == 0 then NaN else x / y) # do not attempt to divide by 0
      when '%' then (if y == 0 then NaN else x - Math.floor(x / y) * y)
      when '^' then LuaVM.pow(x, y)
      else NaN
    return null if r != r # do not attempt to produce NaN
    { k: 'num', v: r }

  # ---------- helpers ----------

  error_expected: (token) ->
    @lx.syntax_error("'#{@lx.token2str(token)}' expected")

  error_limit: (limit, what) ->
    fs  = @fs
    msg = if fs.linedefined == 0
      "main function has more than #{limit} #{what}"
    else
      "function at line #{fs.linedefined} has more than #{limit} #{what}"
    @lx.lex_error(msg, null)

  testnext: (c) ->
    if @lx.tok == c
      @lx.next()
      true
    else
      false

  check: (c) ->
    @error_expected(c) if @lx.tok != c

  checknext: (c) ->
    @check(c)
    @lx.next()

  check_match: (what, who, where) ->
    if not @testnext(what)
      if where == @lx.line
        @error_expected(what)
      else
        @lx.syntax_error("'#{@lx.token2str(what)}' expected (to close '#{@lx.token2str(who)}' at line #{where})")

  str_checkname: ->
    @check('name')
    name = @lx.seminfo
    @lx.next()
    name

  enterlevel: ->
    @level += 1
    @lx.lex_error('chunk has too many syntax levels', null) if @level > LuaParser.MAXCCALLS

  leavelevel: ->
    @level -= 1

  block_follow: (token) ->
    token == 'else' or token == 'elseif' or token == 'end' or token == 'until' or token == 'eof'

  # ---------- functions and scopes ----------

  open_func: (line) ->
    fs = {
      parent:      @fs
      actvars:     []
      nslots:      0
      upvals:      []
      blocks:      []
      is_vararg:   false
      needs_arg:   false
      uses_vararg: false
      arg_var:     null
      linedefined: line
      pending:     0
    }
    @fs = fs
    fs

  close_func: (body, params) ->
    fs = @fs
    @fs = fs.parent
    {
      params:      params
      is_vararg:   fs.is_vararg
      needs_arg:   fs.needs_arg
      arg_var:     fs.arg_var
      uses_vararg: fs.uses_vararg
      body:        body
      nslots:      fs.nslots
      upvals:      fs.upvals
      line:        fs.linedefined
      chunkid:     @chunkid
    }

  # Declares a new local (not active yet)
  new_localvar: (name, n) ->
    fs = @fs
    @error_limit(LuaParser.MAXVARS, 'local variables') if fs.actvars.length + n + 1 > LuaParser.MAXVARS
    { name: name, slot: fs.nslots++, captured: false }

  adjustlocalvars: (vars) ->
    @fs.actvars.push(v) for v in vars
    return

  enterblock: (isbreakable) ->
    @fs.blocks.push({ isbreakable: isbreakable, nactvar: @fs.actvars.length })

  leaveblock: ->
    bl = @fs.blocks.pop()
    @fs.actvars.length = bl.nactvar

  # Resolves a name: { kind: 'local', v } | { kind: 'upval', idx } | null (global)
  find_var: (fs, name) ->
    for i in [fs.actvars.length - 1..0] by -1
      v = fs.actvars[i]
      return { kind: 'local', v: v } if v.name == name
    return null if not fs.parent
    found = @find_var(fs.parent, name)
    return null if not found
    if found.kind == 'local'
      found.v.captured = true
      for u, i in fs.upvals
        return { kind: 'upval', idx: i } if u.from_local and u.v == found.v
      desc = { name: name, from_local: true, v: found.v, slot: found.v.slot }
    else
      for u, i in fs.upvals
        return { kind: 'upval', idx: i } if not u.from_local and u.idx == found.idx
      desc = { name: name, from_local: false, idx: found.idx }
    if fs.upvals.length + 1 > LuaParser.MAXUPVALUES
      saved = @fs
      @fs = fs
      @error_limit(LuaParser.MAXUPVALUES, 'upvalues')
      @fs = saved
    fs.upvals.push(desc)
    { kind: 'upval', idx: fs.upvals.length - 1 }

  singlevar: (name, line) ->
    found = @find_var(@fs, name)
    if found == null
      { k: 'global', name: name, line: line }
    else if found.kind == 'local'
      { k: 'local', v: found.v, name: name }
    else
      { k: 'upval', idx: found.idx, name: name }

  # ---------- statements ----------

  chunk: ->
    stmts  = []
    islast = false
    @enterlevel()
    while not islast and not @block_follow(@lx.tok)
      stmt   = @statement()
      islast = stmt.s == 'return' or stmt.s == 'break'
      stmts.push(stmt)
      @testnext(';')
    @leavelevel()
    stmts

  block: ->
    @enterblock(false)
    body = @chunk()
    @leaveblock()
    body

  statement: ->
    line = @lx.line
    switch @lx.tok
      when 'if'       then @ifstat(line)
      when 'while'    then @whilestat(line)
      when 'do'
        @lx.next()
        body = @block()
        @check_match('end', 'do', line)
        { s: 'do', body: body }
      when 'for'      then @forstat(line)
      when 'repeat'   then @repeatstat(line)
      when 'function' then @funcstat(line)
      when 'local'
        @lx.next()
        if @testnext('function') then @localfunc() else @localstat()
      when 'return'   then @retstat()
      when 'break'
        @lx.next()
        found = false
        for bl in @fs.blocks
          found = true if bl.isbreakable
        @lx.syntax_error('no loop to break') if not found
        { s: 'break' }
      else
        @exprstat()

  cond: ->
    v = @expr()
    v = { k: 'false' } if v.k == 'nil' # 'falses' are all equal here
    v

  ifstat: (line) ->
    conds  = []
    blocks = []
    @lx.next() # skip IF
    conds.push(@cond())
    @checknext('then')
    blocks.push(@block())
    while @lx.tok == 'elseif'
      @lx.next()
      conds.push(@cond())
      @checknext('then')
      blocks.push(@block())
    else_block = null
    if @lx.tok == 'else'
      @lx.next()
      else_block = @block()
    @check_match('end', 'if', line)
    { s: 'if', conds: conds, blocks: blocks, else_block: else_block }

  whilestat: (line) ->
    @lx.next() # skip WHILE
    cond = @cond()
    @enterblock(true)
    @checknext('do')
    body = @block()
    @check_match('end', 'while', line)
    @leaveblock()
    { s: 'while', cond: cond, body: body }

  repeatstat: (line) ->
    @lx.next() # skip REPEAT
    @enterblock(true)  # loop block
    @enterblock(false) # scope block
    body = @chunk()
    @check_match('until', 'repeat', line)
    cond = @cond() # read condition (inside scope block)
    @leaveblock()
    @leaveblock()
    { s: 'repeat', body: body, cond: cond }

  forbody: (vars, hidden) ->
    @adjustlocalvars(hidden)
    @checknext('do')
    do_line = @lx.lastline
    @enterblock(false) # scope for declared variables
    @adjustlocalvars(vars)
    body = @block()
    @leaveblock()
    { body: body, do_line: do_line }

  fornum: (name, line) ->
    hidden = [@new_localvar('(for index)', 0), @new_localvar('(for limit)', 1), @new_localvar('(for step)', 2)]
    v = @new_localvar(name, 3)
    @checknext('=')
    start = @exp1()
    @checknext(',')
    limit = @exp1()
    step  = if @testnext(',') then @exp1() else null
    fb = @forbody([v], hidden)
    { s: 'fornum', v: v, start: start, limit: limit, step: step, body: fb.body, line: fb.do_line }

  forlist: (name1, line) ->
    hidden = [@new_localvar('(for generator)', 0), @new_localvar('(for state)', 1), @new_localvar('(for control)', 2)]
    vars = [@new_localvar(name1, 3)]
    nvars = 4
    while @testnext(',')
      vars.push(@new_localvar(@str_checkname(), nvars))
      nvars += 1
    @checknext('in')
    exprs = @explist1()
    fb = @forbody(vars, hidden)
    { s: 'forin', vars: vars, exprs: exprs, body: fb.body, line: line }

  forstat: (line) ->
    @enterblock(true) # scope for loop and control variables
    @lx.next() # skip 'for'
    name = @str_checkname()
    switch @lx.tok
      when '=' then stat = @fornum(name, line)
      when ',', 'in' then stat = @forlist(name, line)
      else @lx.syntax_error("'=' or 'in' expected")
    @check_match('end', 'for', line)
    @leaveblock()
    stat

  exp1: ->
    @expr()

  funcstat: (line) ->
    @lx.next() # skip FUNCTION
    # funcname: NAME {field} [':' NAME]
    name_line = @lx.line
    target = @singlevar(@str_checkname(), name_line)
    needself = false
    while @lx.tok == '.'
      target = @field(target)
    if @lx.tok == ':'
      needself = true
      target = @field(target)
    f = @body(needself, line)
    { s: 'assign', targets: [target], exprs: [f], line: line }

  localfunc: ->
    v = @new_localvar(@str_checkname(), 0)
    @adjustlocalvars([v])
    f = @body(false, @lx.line)
    { s: 'localfunc', v: v, f: f }

  localstat: ->
    vars = []
    loop
      vars.push(@new_localvar(@str_checkname(), vars.length))
      break unless @testnext(',')
    exprs = if @testnext('=') then @explist1() else []
    @adjustlocalvars(vars)
    { s: 'local', vars: vars, exprs: exprs }

  exprstat: ->
    v = @primaryexp()
    if v.k == 'call' or v.k == 'method'
      { s: 'call', call: v }
    else
      targets = [v]
      @check_assignable(v)
      while @testnext(',')
        t = @primaryexp()
        @check_assignable(t)
        targets.push(t)
      @checknext('=')
      exprs = @explist1()
      { s: 'assign', targets: targets, exprs: exprs, line: @lx.lastline }

  check_assignable: (v) ->
    if not (v.k == 'local' or v.k == 'upval' or v.k == 'global' or v.k == 'index')
      @lx.syntax_error('syntax error')

  retstat: ->
    @lx.next() # skip RETURN
    if @block_follow(@lx.tok) or @lx.tok == ';'
      exprs = []
    else
      exprs = @explist1()
    { s: 'return', exprs: exprs }

  # ---------- functions ----------

  body: (needself, line) ->
    @open_func(line)
    params = []
    @checknext('(')
    if needself
      self_var = @new_localvar('self', 0)
      params.push(self_var)
    # parlist
    fs = @fs
    if @lx.tok != ')'
      loop
        switch @lx.tok
          when 'name'
            params.push(@new_localvar(@str_checkname(), params.length))
          when '...'
            @lx.next()
            # LUA_COMPAT_VARARG: use 'arg' as default name
            fs.arg_var   = @new_localvar('arg', params.length)
            fs.is_vararg = true
            fs.needs_arg = true
          else
            @lx.syntax_error("<name> or '...' expected")
        break unless not fs.is_vararg and @testnext(',')
    @adjustlocalvars(params)
    @adjustlocalvars([fs.arg_var]) if fs.arg_var
    @checknext(')')
    body = @chunk()
    @check_match('end', 'function', line)
    { k: 'function', f: @close_func(body, params), line: line }

  # ---------- expressions ----------

  explist1: ->
    list = [@expr()]
    while @testnext(',')
      list.push(@expr())
    list

  field: (v) ->
    @lx.next() # skip the dot or colon
    key = { k: 'str', v: @str_checkname() }
    { k: 'index', obj: v, key: key, line: @lx.lastline }

  yindex: ->
    @lx.next() # skip the '['
    v = @expr()
    @checknext(']')
    v

  funcargs: (f, line) ->
    switch @lx.tok
      when '('
        @lx.syntax_error('ambiguous syntax (function call x new statement)') if line != @lx.lastline
        @lx.next()
        args = if @lx.tok == ')' then [] else @explist1()
        @check_match(')', '(', line)
      when '{'
        args = [@table_constructor()]
      when 'string'
        args = [{ k: 'str', v: @lx.seminfo }]
        @lx.next() # must use 'seminfo' before 'next'
      else
        @lx.syntax_error('function arguments expected')
    args

  prefixexp: ->
    switch @lx.tok
      when '('
        line = @lx.line
        @lx.next()
        e = @expr()
        @check_match(')', '(', line)
        if e.k == 'num' then e else { k: 'paren', e: e }
      when 'name'
        line = @lx.line
        @singlevar(@str_checkname(), line)
      else
        @lx.syntax_error('unexpected symbol')

  primaryexp: ->
    v = @prefixexp()
    loop
      switch @lx.tok
        when '.'
          v = @field(v)
        when '['
          key = @yindex()
          v = { k: 'index', obj: v, key: key, line: @lx.lastline }
        when ':'
          @lx.next()
          name = @str_checkname()
          self_line = @lx.lastline
          line = @lx.line
          args = @funcargs(v, line)
          v = { k: 'method', obj: v, name: name, args: args, line: line, self_line: self_line }
        when '(', 'string', '{'
          line = @lx.line
          args = @funcargs(v, line)
          v = { k: 'call', fn: v, args: args, line: line }
        else
          return v

  simpleexp: ->
    switch @lx.tok
      when 'number'
        v = { k: 'num', v: @lx.seminfo }
      when 'string'
        v = { k: 'str', v: @lx.seminfo }
      when 'nil'
        v = { k: 'nil' }
      when 'true'
        v = { k: 'true' }
      when 'false'
        v = { k: 'false' }
      when '...'
        fs = @fs
        @lx.syntax_error("cannot use '...' outside a vararg function") if not fs.is_vararg
        fs.needs_arg   = false # don't need 'arg'
        fs.uses_vararg = true
        v = { k: 'vararg' }
      when '{'
        return @table_constructor()
      when 'function'
        line = @lx.line
        @lx.next()
        return @body(false, line)
      else
        return @primaryexp()
    @lx.next()
    v

  table_constructor: ->
    line = @lx.line
    @checknext('{')
    items = []
    na = 0
    nh = 0
    loop
      break if @lx.tok == '}'
      switch @lx.tok
        when 'name'
          if @lx.lookahead() != '='
            items.push({ t: 'pos', val: @expr() })
            na += 1
          else
            items.push(@recfield())
            nh += 1
        when '['
          items.push(@recfield())
          nh += 1
        else
          items.push({ t: 'pos', val: @expr() })
          na += 1
      break unless @testnext(',') or @testnext(';')
    @check_match('}', '{', line)
    last = items[items.length - 1]
    multret = last != undefined and last.t == 'pos' and (last.val.k == 'call' or last.val.k == 'method' or last.val.k == 'vararg')
    na -= 1 if multret
    { k: 'table', items: items, na: na, nh: nh, multret: multret, line: line }

  recfield: ->
    if @lx.tok == 'name'
      key = { k: 'str', v: @str_checkname() }
    else
      key = @yindex()
    @checknext('=')
    val = @expr()
    { t: 'rec', key: key, val: val, line: @lx.lastline }

  expr: ->
    @subexpr(0).v

  # subexpr -> (simpleexp | unop subexpr) { binop subexpr }
  # where 'binop' is any binary operator with a priority higher than 'limit'
  subexpr: (limit) ->
    @enterlevel()
    tok = @lx.tok
    if tok == 'not' or tok == '-' or tok == '#'
      @lx.next()
      a = @subexpr(LuaParser.UNARY_PRIORITY).v
      line = @lx.lastline
      v = switch tok
        when 'not' then { k: 'not', a: a }
        when '-'
          if a.k == 'num' then { k: 'num', v: -a.v } else { k: 'unm', a: a, line: line }
        else { k: 'len', a: a, line: line }
    else
      v = @simpleexp()
    op = @lx.tok
    prio = LuaParser.PRIORITY[op]
    while prio != undefined and prio[0] > limit
      @lx.next()
      r = @subexpr(prio[1])
      line = @lx.lastline
      if op == 'and' or op == 'or'
        v = { k: op, a: v, b: r.v }
      else
        v = LuaParser.fold(op, v, r.v) or { k: 'bin', op: op, a: v, b: r.v, line: line }
      op   = r.op
      prio = LuaParser.PRIORITY[op]
    @leavelevel()
    { v: v, op: op }
