# Port of X-Moto's CollisionSystem (src/xmoto/Collision.cpp): the level is a
# list of lines in a grid of ~3x3m cells. Only the wheels (and the rider's
# joints after a crash) touch them, the head only checks if it touches them.
#
# A line is solid on its left side (normal = (-dy, dx)): blocks are clockwise
# (Y-up) so the bike is on the outside, the limits of the level are
# counterclockwise so the bike is on the inside.
#
# X-Moto computes these values with 32-bit floats: Math.fround (F) keeps the
# same results.
#
# The checks of a step allocate nothing (no closure, no array or object made
# for a result): 100 steps per second, the garbage made the browser pause (a
# phone, Firefox). Each result is in a buffer, read before the next check.

F = Math.fround

class CollisionSystem

  CD_EPSILON    = F(0.01)
  SMALL         = F(0.0001)
  MERGE         = F(0.1)
  MIN_DEPTH     = F(0.01)
  COMPARE       = F(0.001)  # VECTOR_COMPARE_EPSILON

  NORMAL = new Float64Array(2) # (normalize_into: x, y)
  HITS   = new Float64Array(4) # (intersect_line_circle_into: x1, y1, x2, y2)

  # setDims
  constructor: (min_x, min_y, max_x, max_y) ->
    @min_x = F(min_x)
    @min_y = F(min_y)
    @max_x = F(max_x)
    @max_y = F(max_y)

    @grid_width  = Math.ceil(F(@max_x - @min_x) / 3.0) | 0
    @grid_height = Math.ceil(F(@max_y - @min_y) / 3.0) | 0
    @grid_width  = 1 if @grid_width  < 1
    @grid_height = 1 if @grid_height < 1

    @grid  = ([] for i in [0...(@grid_width * @grid_height)])
    @lines = []

    @dynamic_blocks  = [] # lines of dynamic blocks are checked before the grid
    @dynamic_touched = false # a dynamic block was touched (the bike can't sleep)

    @box          = new Float64Array(4) # (cells: min_cx, min_cy, max_cx, max_cy)
    @contacts     = [] # (collide_circle: the list, reused by the next call)
    @contact_pool = []

  # Lines of a dynamic block (X-Moto checks them first, outside of the grid)
  define_dynamic_block: (lines) ->
    block = { lines: [], grip: if lines.length then F(lines[0][4]) else F(20) }
    @update_dynamic_block(block, lines)
    @dynamic_blocks.push(block)
    block

  # The block moved: new lines (Block::updateCollisionLines)
  update_dynamic_block: (block, lines) ->
    block.lines = for [x1, y1, x2, y2, grip] in lines
      { x1: F(x1), y1: F(y1), x2: F(x2), y2: F(y2), grip: F(grip) }
    @update_dynamic_bounds(block)

  # Block::translateCollisionLines
  translate_dynamic_block: (block, x, y) ->
    for line in block.lines
      line.x1 = F(line.x1 + x)
      line.x2 = F(line.x2 + x)
      line.y1 = F(line.y1 + y)
      line.y2 = F(line.y2 + y)
    @update_dynamic_bounds(block)

  update_dynamic_bounds: (block) ->
    block.min_x = block.min_y = Infinity
    block.max_x = block.max_y = -Infinity
    for line in block.lines
      block.min_x = Math.min(block.min_x, line.x1, line.x2)
      block.min_y = Math.min(block.min_y, line.y1, line.y2)
      block.max_x = Math.max(block.max_x, line.x1, line.x2)
      block.max_y = Math.max(block.max_y, line.y1, line.y2)

  # defineLine
  define_line: (x1, y1, x2, y2, grip) ->
    line = { x1: F(x1), y1: F(y1), x2: F(x2), y2: F(y2), grip: F(grip) }
    @lines.push(line)

    min_x = Math.min(line.x1, line.x2)
    min_y = Math.min(line.y1, line.y2)
    max_x = Math.max(line.x1, line.x2)
    max_y = Math.max(line.y1, line.y2)

    box = @cells(min_x, min_y, max_x, max_y)

    for cx in [box[0]..box[2]] by 1
      for cy in [box[1]..box[3]] by 1
        @grid[cx + cy * @grid_width].push(line)

    line

  # Cell coordinates of a bounding box (clamped to the grid), in @box:
  # min_cx, min_cy, max_cx, max_cy
  cells: (min_x, min_y, max_x, max_y) ->
    w = F(@max_x - @min_x)
    h = F(@max_y - @min_y)

    min_cx = Math.floor(F(F(F(F(min_x - @min_x) - CD_EPSILON) * @grid_width ) / w))
    min_cy = Math.floor(F(F(F(F(min_y - @min_y) - CD_EPSILON) * @grid_height) / h))
    max_cx = Math.floor(F(F(F(F(max_x - @min_x) + CD_EPSILON) * @grid_width ) / w))
    max_cy = Math.floor(F(F(F(F(max_y - @min_y) + CD_EPSILON) * @grid_height) / h))

    min_cx = 0                if min_cx < 0
    min_cy = 0                if min_cy < 0
    max_cx = @grid_width  - 1 if max_cx > @grid_width  - 1
    max_cy = @grid_height - 1 if max_cy > @grid_height - 1

    box    = @box
    box[0] = min_cx
    box[1] = min_cy
    box[2] = max_cx
    box[3] = max_cy
    box

  # collideCircle: contacts of a circle (x, y, r) with the lines
  # [{ x, y, normal_x, normal_y, depth, grip }] (positions in floats). The
  # list and its contacts are reused by the next call: read them before.
  # The lines of the dynamic blocks around the circle first, then the lines of
  # the cells of the grid around it, in X-Moto's order (with duplicates)
  collide_circle: (x, y, r) ->
    x = F(x)
    y = F(y)
    r = F(r)

    contacts = @contacts
    contacts.length = 0
    min_x = F(x - r)
    min_y = F(y - r)
    max_x = F(x + r)
    max_y = F(y + r)

    for block in @dynamic_blocks
      continue if block.max_x < min_x || block.min_x > max_x || block.max_y < min_y || block.min_y > max_y
      for line in block.lines
        count = contacts.length
        @collide_circle_and_line(line, x, y, r, contacts)
        @dynamic_touched = true if contacts.length != count

    box = @cells(min_x, min_y, max_x, max_y)
    for cx in [box[0]..box[2]] by 1
      for cy in [box[1]..box[3]] by 1
        for line in @grid[cx + cy * @grid_width]
          @collide_circle_and_line(line, x, y, r, contacts)
    contacts

  # _CollideCircleAndLine
  collide_circle_and_line: (line, x, y, r, contacts) ->
    vx  = F(line.x2 - line.x1)
    vy  = F(line.y2 - line.y1)
    enx = -vy
    eny =  vx

    # Is circle "behind" the line? It can't touch
    return if F(F(enx * x) + F(eny * y)) < F(F(enx * line.x1) + F(eny * line.y1))

    # Too small?
    return if Math.abs(vx) < SMALL && Math.abs(vy) < SMALL

    # Line endings inside the circle?
    dx1 = F(line.x1 - x)
    dy1 = F(line.y1 - y)
    if F(Math.sqrt(F(F(dx1 * dx1) + F(dy1 * dy1)))) <= F(r + SMALL)
      normal = CollisionSystem.normalize_into(-dx1, -dy1)
      wx     = normal[0]
      wy     = normal[1]
      depth  = CollisionSystem.depth(x, y, r, line.x1, line.y1)
      @add_contact(contacts, line.x1, line.y1, wx, wy, depth, line.grip)

    dx2 = F(line.x2 - x)
    dy2 = F(line.y2 - y)
    if F(Math.sqrt(F(F(dx2 * dx2) + F(dy2 * dy2)))) <= F(r + SMALL)
      normal = CollisionSystem.normalize_into(-dx2, -dy2)
      wx     = normal[0]
      wy     = normal[1]
      depth  = CollisionSystem.depth(x, y, r, line.x2, line.y2)
      @add_contact(contacts, line.x2, line.y2, wx, wy, depth, line.grip)

    # Intersection points
    hits = CollisionSystem.intersect_line_circle_into(x, y, r, line.x1, line.y1, line.x2, line.y2)
    if hits > 0
      hit1_x = HITS[0]
      hit1_y = HITS[1]
      hit2_x = HITS[2]
      hit2_y = HITS[3]
      normal = CollisionSystem.normalize_into(enx, eny)
      wx     = normal[0]
      wy     = normal[1]
      depth  = CollisionSystem.circle_line_depth(x, y, r, line.x1, line.y1, line.x2, line.y2)
      @add_contact(contacts, hit1_x, hit1_y, wx, wy, depth, line.grip)
      @add_contact(contacts, hit2_x, hit2_y, wx, wy, depth, line.grip) if hits > 1

    return

  # _SetWheelContactParams + _AddContactToList (no contact closer than 10cm to another one)
  add_contact: (contacts, x, y, normal_x, normal_y, depth, grip) ->
    normal   = CollisionSystem.normalize_into(normal_x, normal_y)
    normal_x = normal[0]
    normal_y = normal[1]
    depth = 0.0 if depth < MIN_DEPTH

    for contact in contacts
      return if Math.abs(contact.x - x) < MERGE && Math.abs(contact.y - y) < MERGE

    contact = @contact_pool[contacts.length] ?= { x: 0, y: 0, normal_x: 0, normal_y: 0, depth: 0, grip: 0 }
    contact.x        = x
    contact.y        = y
    contact.normal_x = normal_x
    contact.normal_y = normal_y
    contact.depth    = depth
    contact.grip     = grip
    contacts.push(contact)

  # checkCircle: does the circle touch a line? (the dynamic blocks, then the grid)
  check_circle: (x, y, r) ->
    x = F(x)
    y = F(y)
    r = F(r)

    min_x = F(x - r)
    min_y = F(y - r)
    max_x = F(x + r)
    max_y = F(y + r)

    for block in @dynamic_blocks
      continue if block.max_x < min_x || block.min_x > max_x || block.max_y < min_y || block.min_y > max_y
      for line in block.lines
        return true if @check_circle_and_line(line, x, y, r)

    box = @cells(min_x, min_y, max_x, max_y)
    for cx in [box[0]..box[2]] by 1
      for cy in [box[1]..box[3]] by 1
        for line in @grid[cx + cy * @grid_width]
          return true if @check_circle_and_line(line, x, y, r)
    false

  # _CheckCircleAndLine
  check_circle_and_line: (line, x, y, r) ->
    vx  = F(line.x2 - line.x1)
    vy  = F(line.y2 - line.y1)
    enx = -vy
    eny =  vx

    return false if F(F(enx * x) + F(eny * y)) < F(F(enx * line.x1) + F(eny * line.y1))
    return false if Math.abs(vx) < SMALL && Math.abs(vy) < SMALL

    r2  = F(r * r)
    dx1 = F(line.x1 - x)
    dy1 = F(line.y1 - y)
    return true if F(F(dx1 * dx1) + F(dy1 * dy1)) <= r2

    dx2 = F(line.x2 - x)
    dy2 = F(line.y2 - y)
    return true if F(F(dx2 * dx2) + F(dy2 * dy2)) <= r2

    CollisionSystem.intersect_line_circle_into(x, y, r, line.x1, line.y1, line.x2, line.y2) > 0

  # collideLine (only "does it cross a line?" is used): both sides are solid
  # (the dynamic blocks, then the grid)
  check_line: (x1, y1, x2, y2) ->
    x1 = F(x1)
    y1 = F(y1)
    x2 = F(x2)
    y2 = F(y2)

    min_x = Math.min(x1, x2)
    min_y = Math.min(y1, y2)
    max_x = Math.max(x1, x2)
    max_y = Math.max(y1, y2)

    for block in @dynamic_blocks
      continue if block.max_x < min_x || block.min_x > max_x || block.max_y < min_y || block.min_y > max_y
      for line in block.lines
        if CollisionSystem.crosses(line, x1, y1, x2, y2)
          @dynamic_touched = true
          return true

    box = @cells(min_x, min_y, max_x, max_y)
    for cx in [box[0]..box[2]] by 1
      for cy in [box[1]..box[3]] by 1
        for line in @grid[cx + cy * @grid_width]
          return true if CollisionSystem.crosses(line, x1, y1, x2, y2)
    false

  # (check_line: the segment crosses this line)
  @crosses: (line, x1, y1, x2, y2) ->
    vx = F(line.x2 - line.x1)
    vy = F(line.y2 - line.y1)
    return false if Math.abs(vx) < SMALL && Math.abs(vy) < SMALL

    CollisionSystem.intersect_line_line(x1, y1, x2, y2, line.x1, line.y1, line.x2, line.y2)

  # Vector2f::normalize: [x, y]
  @normalize: (x, y) ->
    normal = CollisionSystem.normalize_into(x, y)
    [normal[0], normal[1]]

  # (normalize, in NORMAL: read it before the next call)
  @normalize_into: (x, y) ->
    length    = F(Math.sqrt(F(F(x * x) + F(y * y))))
    NORMAL[0] = F(x / length)
    NORMAL[1] = F(y / length)
    NORMAL

  # _CalculateDepth
  @depth: (cx, cy, r, px, py) ->
    dx    = F(cx - px)
    dy    = F(cy - py)
    dist  = F(Math.sqrt(F(F(dx * dx) + F(dy * dy))))
    depth = r - dist
    if depth < 0 then 0 else depth

  # _CalculateCircleLineDepth
  @circle_line_depth: (cx, cy, r, x1, y1, x2, y2) ->
    nx = F(y2 - y1)
    ny = F(-F(x2 - x1))
    rx = F(x1 - cx)
    ry = F(y1 - cy)

    length = F(Math.sqrt(F(F(nx * nx) + F(ny * ny))))
    if length > 0
      normal = CollisionSystem.normalize_into(nx, ny)
      nx     = normal[0]
      ny     = normal[1]
      f = F(F(rx * nx) + F(ry * ny))
      return r - Math.abs(f)
    0

  # intersectLineCircle2f (helpers/VMath.cpp): 0, 1 or 2 points [{ x, y }]
  @intersect_line_circle: (cx, cy, r, a0x, a0y, a1x, a1y) ->
    count = CollisionSystem.intersect_line_circle_into(cx, cy, r, a0x, a0y, a1x, a1y)
    ({ x: HITS[2 * i], y: HITS[2 * i + 1] } for i in [0...count])

  # (intersect_line_circle: the number of points, them in HITS)
  @intersect_line_circle_into: (cx, cy, r, a0x, a0y, a1x, a1y) ->
    # aabb check
    circle_0_x = F(cx - r)
    circle_0_y = F(cy - r)
    circle_1_x = F(cx + r)
    circle_1_y = F(cy + r)

    return 0 if Math.max(a0x, a1x) < circle_0_x || Math.min(a0x, a1x) > circle_1_x
    return 0 if Math.max(a0y, a1y) < circle_0_y || Math.min(a0y, a1y) > circle_1_y

    rdx = F(a1x - a0x)
    rdy = F(a1y - a0y)
    return 0 if Math.abs(rdx) < COMPARE && Math.abs(rdy) < COMPARE # almostEqual

    rl = F(Math.sqrt(F(F(rdx * rdx) + F(rdy * rdy))))
    rdx = F(rdx / rl)
    rdy = F(rdy / rl)

    vx  = F(a0x - cx)
    vy  = F(a0y - cy)
    b   = -F(F(vx * rdx) + F(vy * rdy))
    det = (b * b) - F(F(vx * vx) + F(vy * vy)) + F(r * r)
    det = 0 if det < 0 && det > -SMALL

    if det >= 0
      det = Math.sqrt(det)
      i1  = b - det
      i2  = b + det
      lo  = -SMALL
      hi  = rl + SMALL

      in1 = i1 > lo && i1 < hi
      in2 = i2 > lo && i2 < hi

      count = 0
      if in1
        i = F(i1)
        HITS[0] = F(a0x + F(rdx * i))
        HITS[1] = F(a0y + F(rdy * i))
        count   = 1
      if in2
        i = F(i2)
        HITS[2 * count]     = F(a0x + F(rdx * i))
        HITS[2 * count + 1] = F(a0y + F(rdy * i))
        count  += 1
      return count
    0

  # intersectLineLine2f (helpers/VMath.cpp)
  @intersect_line_line: (a0x, a0y, a1x, a1y, b0x, b0y, b1x, b1y) ->
    return false if Math.abs(F(a1x - a0x)) < COMPARE && Math.abs(F(a1y - a0y)) < COMPARE
    return false if Math.abs(F(b1x - b0x)) < COMPARE && Math.abs(F(b1y - b0y)) < COMPARE

    # aabb check
    return false if Math.max(a0x, a1x) < Math.min(b0x, b1x) || Math.min(a0x, a1x) > Math.max(b0x, b1x)
    return false if Math.max(a0y, a1y) < Math.min(b0y, b1y) || Math.min(a0y, a1y) > Math.max(b0y, b1y)

    # precise check
    nx  = -F(b1y - b0y)
    ny  =  F(b1x - b0x)
    den = F(F(nx * F(a1x - a0x)) + F(ny * F(a1y - a0y)))
    return false if Math.abs(den) < SMALL

    t = F(F(F(F(b0x * nx) + F(b0y * ny)) - F(F(a0x * nx) + F(a0y * ny))) / den)
    return false if t < 0 || t > 1

    nx  = -F(a1y - a0y)
    ny  =  F(a1x - a0x)
    den = F(F(nx * F(b1x - b0x)) + F(ny * F(b1y - b0y)))
    return false if Math.abs(den) < SMALL

    t = F(F(F(F(a0x * nx) + F(a0y * ny)) - F(F(b0x * nx) + F(b0y * ny))) / den)
    return false if t < 0 || t > 1

    true
