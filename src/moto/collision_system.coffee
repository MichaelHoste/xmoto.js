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

F = Math.fround

class CollisionSystem

  CD_EPSILON    = F(0.01)
  SMALL         = F(0.0001)
  MERGE         = F(0.1)
  MIN_DEPTH     = F(0.01)
  COMPARE       = F(0.001)  # VECTOR_COMPARE_EPSILON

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

  # Lines of the dynamic blocks around a bounding box
  each_dynamic_line: (min_x, min_y, max_x, max_y, callback) ->
    for block in @dynamic_blocks
      continue if block.max_x < min_x || block.min_x > max_x || block.max_y < min_y || block.min_y > max_y
      for line in block.lines
        return true if callback(line) == true
    false

  # defineLine
  define_line: (x1, y1, x2, y2, grip) ->
    line = { x1: F(x1), y1: F(y1), x2: F(x2), y2: F(y2), grip: F(grip) }
    @lines.push(line)

    min_x = Math.min(line.x1, line.x2)
    min_y = Math.min(line.y1, line.y2)
    max_x = Math.max(line.x1, line.x2)
    max_y = Math.max(line.y1, line.y2)

    [min_cx, min_cy, max_cx, max_cy] = @cells(min_x, min_y, max_x, max_y)

    for cx in [min_cx..max_cx] by 1
      for cy in [min_cy..max_cy] by 1
        @grid[cx + cy * @grid_width].push(line)

    line

  # Cell coordinates of a bounding box (clamped to the grid)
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

    [min_cx, min_cy, max_cx, max_cy]

  # Lines of the cells around a bounding box, in X-Moto's order (with duplicates)
  each_line: (min_x, min_y, max_x, max_y, callback) ->
    [min_cx, min_cy, max_cx, max_cy] = @cells(min_x, min_y, max_x, max_y)

    for cx in [min_cx..max_cx] by 1
      for cy in [min_cy..max_cy] by 1
        for line in @grid[cx + cy * @grid_width]
          return true if callback(line) == true
    false

  # collideCircle: contacts of a circle (x, y, r) with the lines
  # [{ x, y, normal_x, normal_y, depth, grip }] (positions in floats)
  collide_circle: (x, y, r) ->
    x = F(x)
    y = F(y)
    r = F(r)

    contacts = []

    @each_dynamic_line(F(x - r), F(y - r), F(x + r), F(y + r), (line) =>
      count = contacts.length
      @collide_circle_and_line(line, x, y, r, contacts)
      @dynamic_touched = true if contacts.length != count
      false
    )

    @each_line(F(x - r), F(y - r), F(x + r), F(y + r), (line) =>
      @collide_circle_and_line(line, x, y, r, contacts)
      false
    )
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
      [wx, wy] = CollisionSystem.normalize(-dx1, -dy1)
      depth = CollisionSystem.depth(x, y, r, line.x1, line.y1)
      @add_contact(contacts, line.x1, line.y1, wx, wy, depth, line.grip)

    dx2 = F(line.x2 - x)
    dy2 = F(line.y2 - y)
    if F(Math.sqrt(F(F(dx2 * dx2) + F(dy2 * dy2)))) <= F(r + SMALL)
      [wx, wy] = CollisionSystem.normalize(-dx2, -dy2)
      depth = CollisionSystem.depth(x, y, r, line.x2, line.y2)
      @add_contact(contacts, line.x2, line.y2, wx, wy, depth, line.grip)

    # Intersection points
    hits = CollisionSystem.intersect_line_circle(x, y, r, line.x1, line.y1, line.x2, line.y2)
    if hits.length > 0
      [wx, wy] = CollisionSystem.normalize(enx, eny)
      depth = CollisionSystem.circle_line_depth(x, y, r, line.x1, line.y1, line.x2, line.y2)
      @add_contact(contacts, hits[0].x, hits[0].y, wx, wy, depth, line.grip)
      @add_contact(contacts, hits[1].x, hits[1].y, wx, wy, depth, line.grip) if hits.length > 1

    return

  # _SetWheelContactParams + _AddContactToList (no contact closer than 10cm to another one)
  add_contact: (contacts, x, y, normal_x, normal_y, depth, grip) ->
    [normal_x, normal_y] = CollisionSystem.normalize(normal_x, normal_y)
    depth = 0.0 if depth < MIN_DEPTH

    for contact in contacts
      return if Math.abs(contact.x - x) < MERGE && Math.abs(contact.y - y) < MERGE

    contacts.push({ x: x, y: y, normal_x: normal_x, normal_y: normal_y, depth: depth, grip: grip })

  # checkCircle: does the circle touch a line?
  check_circle: (x, y, r) ->
    x = F(x)
    y = F(y)
    r = F(r)

    check = (line) => @check_circle_and_line(line, x, y, r)
    @each_dynamic_line(F(x - r), F(y - r), F(x + r), F(y + r), check) ||
      @each_line(F(x - r), F(y - r), F(x + r), F(y + r), check)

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

    CollisionSystem.intersect_line_circle(x, y, r, line.x1, line.y1, line.x2, line.y2).length > 0

  # collideLine (only "does it cross a line?" is used): both sides are solid
  check_line: (x1, y1, x2, y2) ->
    x1 = F(x1)
    y1 = F(y1)
    x2 = F(x2)
    y2 = F(y2)

    check = (line) ->
      vx = F(line.x2 - line.x1)
      vy = F(line.y2 - line.y1)
      return false if Math.abs(vx) < SMALL && Math.abs(vy) < SMALL

      CollisionSystem.intersect_line_line(x1, y1, x2, y2, line.x1, line.y1, line.x2, line.y2)

    min_x = Math.min(x1, x2)
    min_y = Math.min(y1, y2)
    max_x = Math.max(x1, x2)
    max_y = Math.max(y1, y2)

    if @each_dynamic_line(min_x, min_y, max_x, max_y, check)
      @dynamic_touched = true
      return true

    @each_line(min_x, min_y, max_x, max_y, check)

  # Vector2f::normalize
  @normalize: (x, y) ->
    length = F(Math.sqrt(F(F(x * x) + F(y * y))))
    [F(x / length), F(y / length)]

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
      [nx, ny] = CollisionSystem.normalize(nx, ny)
      f = F(F(rx * nx) + F(ry * ny))
      return r - Math.abs(f)
    0

  # intersectLineCircle2f (helpers/VMath.cpp): 0, 1 or 2 points
  @intersect_line_circle: (cx, cy, r, a0x, a0y, a1x, a1y) ->
    # aabb check
    circle_0_x = F(cx - r)
    circle_0_y = F(cy - r)
    circle_1_x = F(cx + r)
    circle_1_y = F(cy + r)

    return [] if Math.max(a0x, a1x) < circle_0_x || Math.min(a0x, a1x) > circle_1_x
    return [] if Math.max(a0y, a1y) < circle_0_y || Math.min(a0y, a1y) > circle_1_y

    rdx = F(a1x - a0x)
    rdy = F(a1y - a0y)
    return [] if Math.abs(rdx) < COMPARE && Math.abs(rdy) < COMPARE # almostEqual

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

      point = (i) ->
        i = F(i)
        { x: F(a0x + F(rdx * i)), y: F(a0y + F(rdy * i)) }

      if in1 && in2
        return [point(i1), point(i2)]
      else if in1
        return [point(i1)]
      else if in2
        return [point(i2)]
    []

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
