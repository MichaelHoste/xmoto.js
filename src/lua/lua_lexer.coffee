# Lexer of Lua 5.1 (port of llex.c).
#
# The source is a "byte string": a JS string whose characters are bytes
# (0-255), like the C strings of Lua (UTF-8 text is encoded by LuaVM before).
# Tokens: reserved words and symbols are their own text ('and', '==', '(' ...),
# the others are 'name', 'string', 'number' and 'eof'.

class LuaLexer

  @RESERVED: {
    'and': true, 'break': true, 'do': true, 'else': true, 'elseif': true,
    'end': true, 'false': true, 'for': true, 'function': true, 'if': true,
    'in': true, 'local': true, 'nil': true, 'not': true, 'or': true,
    'repeat': true, 'return': true, 'then': true, 'true': true, 'until': true,
    'while': true
  }

  # source: byte string, chunkid: name of the chunk for messages ("level", '[string "..."]')
  constructor: (source, chunkid) ->
    @src       = source
    @chunkid   = chunkid
    @pos       = 0
    @current   = if source.length > 0 then source.charCodeAt(0) else -1
    @line      = 1
    @lastline  = 1
    @buff      = ''

    # current token
    @tok       = 'eof'
    @seminfo   = undefined
    @raw       = ''   # text of the token in the buffer (for "near" in errors)
    @tokline   = 1

    # lookahead token
    @ahead     = null

  # ---------- characters ----------

  next_char: ->
    @pos += 1
    @current = if @pos < @src.length then @src.charCodeAt(@pos) else -1

  save_and_next: ->
    @buff += String.fromCharCode(@current)
    @next_char()

  save: (c) ->
    @buff += String.fromCharCode(c)

  is_newline: (c) -> c == 10 or c == 13
  is_digit:   (c) -> c >= 48 and c <= 57
  is_alpha:   (c) -> (c >= 65 and c <= 90) or (c >= 97 and c <= 122)
  is_alnum:   (c) -> (c >= 48 and c <= 57) or (c >= 65 and c <= 90) or (c >= 97 and c <= 122)
  is_space:   (c) -> c == 32 or (c >= 9 and c <= 13)

  check_next: (set) ->
    return false if @current < 0 or set.indexOf(String.fromCharCode(@current)) < 0
    @save_and_next()
    true

  inclinenumber: ->
    old = @current
    @next_char() # skip '\n' or '\r'
    @next_char() if @is_newline(@current) and @current != old # skip '\n\r' or '\r\n'
    @line += 1

  # ---------- errors ----------

  token2str: (token) ->
    switch token
      when 'name'   then '<name>'
      when 'string' then '<string>'
      when 'number' then '<number>'
      when 'eof'    then '<eof>'
      else
        if token.length == 1
          c = token.charCodeAt(0)
          if c < 32 or c == 127 then "char(#{c})" else token
        else
          token

  txt_token: (token) ->
    if token == 'name' or token == 'string' or token == 'number'
      @buff
    else
      @token2str(token)

  # token: the token to show with "near" (null: none)
  lex_error: (msg, token) ->
    msg = "#{@chunkid}:#{@line}: #{msg}"
    msg = "#{msg} near '#{@txt_token(token)}'" if token
    throw new LuaError(msg, msg, true)

  syntax_error: (msg) ->
    # the buffer must be the one of the current token
    @buff = @raw
    @lex_error(msg, @tok)

  # ---------- tokens ----------

  next: ->
    @lastline = @line
    if @ahead
      { tok: @tok, seminfo: @seminfo, raw: @raw, line: @tokline } = @ahead
      @ahead = null
    else
      @tok     = @llex()
      @raw     = @buff
      @tokline = @line
    return

  lookahead: ->
    saved = { tok: @tok, seminfo: @seminfo, raw: @raw, line: @tokline }
    tok     = @llex()
    @ahead  = { tok: tok, seminfo: @seminfo, raw: @buff, line: @line }
    { tok: @tok, seminfo: @seminfo, raw: @raw, line: @tokline } = saved
    @ahead.tok

  skip_sep: ->
    count = 0
    s = @current
    @save_and_next()
    while @current == 61 # '='
      @save_and_next()
      count += 1
    if @current == s then count else (-count) - 1

  read_long_string: (is_string, sep) ->
    @save_and_next() # skip 2nd '['
    @inclinenumber() if @is_newline(@current) # string starts with a newline? skip it
    loop
      c = @current
      if c == -1
        @lex_error((if is_string then 'unfinished long string' else 'unfinished long comment'), 'eof')
      else if c == 91 # '['
        if @skip_sep() == sep
          @save_and_next() # skip 2nd '['
          # LUA_COMPAT_LSTR == 1
          @lex_error('nesting of [[...]] is deprecated', '[') if sep == 0
      else if c == 93 # ']'
        if @skip_sep() == sep
          @save_and_next() # skip 2nd ']'
          break
      else if c == 10 or c == 13
        @save(10)
        @inclinenumber()
        @buff = '' if not is_string # avoid wasting space
      else
        if is_string then @save_and_next() else @next_char()
    if is_string
      @seminfo = @buff.substring(2 + sep, @buff.length - (2 + sep))
    return

  read_string: (del) ->
    @save_and_next()
    while @current != del
      c = @current
      if c == -1
        @lex_error('unfinished string', 'eof')
      else if c == 10 or c == 13
        @lex_error('unfinished string', 'string')
      else if c == 92 # '\\'
        @next_char() # do not save the '\'
        e = @current
        switch e
          when 97  then @save(7);  @next_char()  # \a
          when 98  then @save(8);  @next_char()  # \b
          when 102 then @save(12); @next_char()  # \f
          when 110 then @save(10); @next_char()  # \n
          when 114 then @save(13); @next_char()  # \r
          when 116 then @save(9);  @next_char()  # \t
          when 118 then @save(11); @next_char()  # \v
          when 10, 13
            @save(10)
            @inclinenumber()
          when -1
            null # will raise an error next loop
          else
            if not @is_digit(e)
              @save_and_next() # handles \\, \", \', and \?
            else # \xxx
              i = 0
              v = 0
              loop
                v = 10 * v + (@current - 48)
                @next_char()
                i += 1
                break unless i < 3 and @is_digit(@current)
              @lex_error('escape sequence too large', 'string') if v > 255
              @save(v)
      else
        @save_and_next()
    @save_and_next() # skip delimiter
    @seminfo = @buff.substring(1, @buff.length - 1)
    return

  read_numeral: ->
    loop
      @save_and_next()
      break unless @is_digit(@current) or @current == 46 # '.'
    if @check_next('Ee') # 'E'?
      @check_next('+-')  # optional exponent sign
    while @is_alnum(@current) or @current == 95 # '_'
      @save_and_next()
    n = LuaValue.str2number(@buff)
    @lex_error('malformed number', 'number') if n == null
    @seminfo = n
    return

  llex: ->
    @buff = ''
    loop
      c = @current
      switch c
        when 10, 13
          @inclinenumber()
          continue
        when 45 # '-'
          @next_char()
          return '-' if @current != 45
          # else is a comment
          @next_char()
          if @current == 91 # '['
            sep = @skip_sep()
            @buff = '' # 'skip_sep' may dirty the buffer
            if sep >= 0
              @read_long_string(false, sep) # long comment
              @buff = ''
              continue
          # else short comment
          @next_char() while not @is_newline(@current) and @current != -1
          continue
        when 91 # '['
          sep = @skip_sep()
          if sep >= 0
            @read_long_string(true, sep)
            return 'string'
          else if sep == -1
            return '['
          else
            @lex_error('invalid long string delimiter', 'string')
        when 61 # '='
          @next_char()
          if @current != 61 then return '=' else @next_char(); return '=='
        when 60 # '<'
          @next_char()
          if @current != 61 then return '<' else @next_char(); return '<='
        when 62 # '>'
          @next_char()
          if @current != 61 then return '>' else @next_char(); return '>='
        when 126 # '~'
          @next_char()
          if @current != 61 then return '~' else @next_char(); return '~='
        when 34, 39 # '"', "'"
          @read_string(c)
          return 'string'
        when 46 # '.'
          @save_and_next()
          if @check_next('.')
            if @check_next('.') then return '...' else return '..'
          else if not @is_digit(@current)
            return '.'
          else
            @read_numeral()
            return 'number'
        when -1
          return 'eof'
        else
          if @is_space(c)
            @next_char()
            continue
          else if @is_digit(c)
            @read_numeral()
            return 'number'
          else if @is_alpha(c) or c == 95
            loop
              @save_and_next()
              break unless @is_alnum(@current) or @current == 95
            word = @buff
            return word if LuaLexer.RESERVED.hasOwnProperty(word)
            @seminfo = word
            return 'name'
          else
            @next_char()
            return String.fromCharCode(c) # single-char tokens (+ - / ...)
