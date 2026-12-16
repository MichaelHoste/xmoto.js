# Chipmunk of X-Moto: prime.h, cpHashSet.c, cpSpaceHash.c (see cp_vect.coffee)
#
# The order in which the shapes are collided (so the order of the arbiters in
# the solver) comes from these tables: chained lists with the newest element
# first, iterated table cell by table cell. They are reproduced as they are.

F32 = Math.fround

CP_PRIMES = [
  5, 11, 17, 37, 67, 131, 257, 521, 1031, 2053, 4099, 8209, 16411, 32771,
  65537, 131101, 262147, 524309, 1048583, 2097169, 4194319, 8388617,
  16777259, 33554467, 67108879, 134217757, 268435459, 536870923, 1073741827
]

cp_next_prime = (n) ->
  i = 0
  while n > CP_PRIMES[i]
    i++
    throw new Error('Chipmunk: no prime big enough') if i >= CP_PRIMES.length
  CP_PRIMES[i]

# cpHashSet: chained hash table, bins { elt, hash, next }
class CpHashSet

  constructor: (size, eql, trans) ->
    @size          = cp_next_prime(size)
    @entries       = 0
    @eql           = eql
    @trans         = trans
    @default_value = null
    @table         = new Array(@size).fill(null)

  is_full: ->
    @entries >= @size

  resize: ->
    new_size  = cp_next_prime(@size + 1)
    new_table = new Array(new_size).fill(null)

    for i in [0...@size]
      bin = @table[i]
      while bin
        next  = bin.next
        index = bin.hash % new_size
        bin.next = new_table[index]
        new_table[index] = bin
        bin = next

    @table = new_table
    @size  = new_size

  # hash: unsigned int
  insert: (hash, ptr, data) ->
    index = hash % @size

    bin = @table[index]
    bin = bin.next while bin && !@eql(ptr, bin.elt)

    if !bin
      bin = { hash: hash, elt: @trans(ptr, data), next: @table[index] }
      @table[index] = bin
      @entries++
      @resize() if @is_full()

    bin.elt

  remove: (hash, ptr) ->
    index = hash % @size
    prev  = null
    bin   = @table[index]

    while bin && !@eql(ptr, bin.elt)
      prev = bin
      bin  = bin.next

    if bin
      if prev then prev.next = bin.next else @table[index] = bin.next
      @entries--
      return bin.elt

    null

  find: (hash, ptr) ->
    index = hash % @size
    bin   = @table[index]
    bin   = bin.next while bin && !@eql(ptr, bin.elt)
    if bin then bin.elt else @default_value

  each: (func) ->
    for i in [0...@size]
      bin = @table[i]
      while bin
        func(bin.elt)
        bin = bin.next
    return

  # keeps the elements for which func returns true
  reject: (func) ->
    for i in [0...@size]
      prev = null
      bin  = @table[i]
      while bin
        next = bin.next
        if func(bin.elt)
          prev = bin
        else
          if prev then prev.next = next else @table[i] = next
          @entries--
        bin = next
    return


# cpSpaceHash: spatial hash of the shapes (cells of celldim x celldim mapped
# on numcells chains). Handles: { obj, stamp }
#
# The cells of a bounding box are visited in the order of the C code, and a
# chain (table index) met a second time in the same box is skipped: in C,
# containsHandle() skips it when hashing (the chains are emptied before each
# rehash, so the handle is in a chain only if it was put there by this box),
# and querying a chain a second time does nothing (stamps). Skipping it
# without walking the chain gives the same tables, and the walk can stop when
# every chain has been met (huge boxes: long segments of the level).
class CpSpaceHash

  # A box of more cells than this is ignored (a body that has flown away:
  # X-Moto would freeze there)
  MAX_CELLS = 1e10

  constructor: (celldim, numcells, bbfunc) ->
    @alloc_table(cp_next_prime(numcells))
    @celldim    = F32(celldim)
    @bbfunc     = bbfunc
    @handle_set = new CpHashSet(0, ((obj, hand) -> obj == hand.obj), ((obj) -> { obj: obj, stamp: 0 }))
    @stamp      = 1

  alloc_table: (numcells) ->
    @numcells  = numcells
    @table     = new Array(numcells).fill(null)
    @seen      = new Float64Array(numcells) # visit of the chains in the current box
    @seen_id   = 0
    @two32_mod = 4294967296 % numcells
    @inv_numcells = 1 / numcells

  clear_hash: ->
    @table.fill(null)

  resize: (celldim, numcells) ->
    @clear_hash()
    @celldim = F32(celldim)
    @alloc_table(cp_next_prime(numcells))

  # hash_func(i, j, n) of C: (x*2185031351ul ^ y*4232417593ul) % n, with the
  # 64 bits unsigned long of Linux/macOS (x, y: unsigned int)
  hash_func: (i, j) ->
    x  = i >>> 0
    y  = j >>> 0
    hi = (CpSpaceHash.mul_hi(x, 2185031351) ^ CpSpaceHash.mul_hi(y, 4232417593)) >>> 0
    lo = (Math.imul(x, 2185031351) ^ Math.imul(y, 4232417593)) >>> 0
    @mod64(hi, lo)

  # (hi * 2^32 + lo) % numcells
  mod64: (hi, lo) ->
    n = @numcells
    if n < 67108864 # (products < 2^52: exact)
      @mod(@mod(hi) * @two32_mod + @mod(lo))
    else
      Number(((BigInt(hi) << 32n) | BigInt(lo)) % BigInt(n))

  # v % numcells for 0 <= v < 2^52 (faster than %: the quotient by a
  # multiplication, off by 1 at most, then corrected)
  mod: (v) ->
    n = @numcells
    r = v - Math.floor(v * @inv_numcells) * n
    if r < 0 then r + n else if r >= n then r - n else r

  # High 32 bits of the 64 bits product of 2 unsigned 32 bits integers
  @mul_hi: (a, b) ->
    al = a & 0xffff
    ah = a >>> 16
    bl = b & 0xffff
    bh = b >>> 16
    t  = al * bl
    t  = ah * bl + Math.floor(t / 65536)
    w1 = t % 65536
    w2 = Math.floor(t / 65536)
    t  = al * bh + w1
    ah * bh + w2 + Math.floor(t / 65536)

  # Calls func(index) for each chain of the cells of the box (int)(bb.l/dim)
  # ... (int)(bb.r/dim), the first time it is met
  each_chain: (bb, func) ->
    dim = @celldim
    l   = cp_float_to_int(F32(bb.l / dim))
    r   = cp_float_to_int(F32(bb.r / dim))
    b   = cp_float_to_int(F32(bb.b / dim))
    t   = cp_float_to_int(F32(bb.t / dim))

    return if r < l || t < b
    if (r - l + 1) * (t - b + 1) > MAX_CELLS
      console.warn('Chipmunk: shape too big for the spatial hash, ignored')
      return

    n = @numcells
    @seen_id++
    seen_id = @seen_id
    seen    = @seen
    met     = 0

    # y * 4232417593 of each row
    rows = t - b + 1
    if !@row_hi || @row_hi.length < rows
      @row_hi = new Float64Array(rows * 2)
      @row_lo = new Int32Array(rows * 2)
    row_hi = @row_hi
    row_lo = @row_lo
    for k in [0...rows]
      y = (b + k) >>> 0
      row_hi[k] = CpSpaceHash.mul_hi(y, 4232417593)
      row_lo[k] = Math.imul(y, 4232417593)

    i = l
    while i <= r
      x  = i >>> 0
      hx = CpSpaceHash.mul_hi(x, 2185031351)
      lx = Math.imul(x, 2185031351)
      for k in [0...rows]
        index = @mod64((hx ^ row_hi[k]) >>> 0, (lx ^ row_lo[k]) >>> 0)
        if seen[index] != seen_id
          seen[index] = seen_id
          met++
          func(index)
          return if met == n
      i++
    return

  hash_handle: (hand, bb) ->
    @each_chain(bb, (index) => @table[index] = { handle: hand, next: @table[index] })

  insert: (obj, id, bb) ->
    hand = @handle_set.insert(id, obj, null)
    @hash_handle(hand, bb)

  rehash_object: (obj, id) ->
    hand = @handle_set.find(id, obj)
    @hash_handle(hand, @bbfunc(obj))

  rehash: ->
    @clear_hash()
    @handle_set.each((hand) => @hash_handle(hand, @bbfunc(hand.obj)))

  remove: (obj, id) ->
    hand = @handle_set.remove(id, obj)
    hand.obj = null if hand

  each: (func) ->
    @handle_set.each((hand) -> func(hand.obj))

  query_chain: (bin, obj, func, data) ->
    while bin
      hand  = bin.handle
      other = hand.obj

      if hand.stamp != @stamp && obj != other && other
        func(obj, other, data)
        hand.stamp = @stamp

      bin = bin.next
    return

  query: (obj, bb, func, data) ->
    @each_chain(bb, (index) => @query_chain(@table[index], obj, func, data))
    @stamp++

  query_rehash: (func, data) ->
    @clear_hash()

    @handle_set.each((hand) =>
      obj = hand.obj
      @each_chain(@bbfunc(obj), (index) =>
        bin = @table[index]
        @query_chain(bin, obj, func, data)
        @table[index] = { handle: hand, next: bin }
      )
      @stamp++
    )
