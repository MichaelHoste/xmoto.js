# Chipmunk of X-Moto: cpShape.c, cpPolyShape.c (see cp_vect.coffee)
#
# One class for the 3 kinds of shapes (the C code dispatches with function
# pointers): type CP_CIRCLE_SHAPE (c, r, tc), CP_SEGMENT_SHAPE (a, b, n, r,
# ta, tb, tn) or CP_POLY_SHAPE (verts, axes, tVerts, tAxes).

F32 = Math.fround

CP_CIRCLE_SHAPE  = 0
CP_SEGMENT_SHAPE = 1
CP_POLY_SHAPE    = 2
CP_NUM_SHAPES    = 3

class CpShape

  @id_counter: 0

  # cpResetShapeIdCounter
  @reset_id_counter: ->
    CpShape.id_counter = 0

  # cpCircleShapeNew(body, radius, offset)
  @circle: (body, radius, offset) ->
    shape = new CpShape(CP_CIRCLE_SHAPE, body)
    shape.c = offset
    shape.r = F32(radius)
    shape.init()

  # cpSegmentShapeNew(body, a, b, r)
  @segment: (body, a, b, r) ->
    shape = new CpShape(CP_SEGMENT_SHAPE, body)
    shape.a = a
    shape.b = b
    shape.n = cpvperp(cpvnormalize(cpvsub(b, a)))
    shape.r = F32(r)
    shape.init()

  # cpPolyShapeNew(body, numVerts, verts, offset)
  @poly: (body, verts, offset) ->
    shape    = new CpShape(CP_POLY_SHAPE, body)
    numVerts = verts.length
    shape.numVerts = numVerts
    shape.verts    = []
    shape.axes     = []

    for i in [0...numVerts]
      a = cpvadd(offset, verts[i])
      b = cpvadd(offset, verts[(i + 1) % numVerts])
      n = cpvnormalize(cpvperp(cpvsub(b, a)))

      shape.verts.push(a)
      shape.axes.push({ n: n, d: cpvdot(n, a) })

    shape.tVerts = (cpvzero() for i in [0...numVerts])
    shape.tAxes  = ({ n: cpvzero(), d: 0 } for i in [0...numVerts])
    shape.init()

  constructor: (type, body) ->
    @type = type
    @body = body

  # cpShapeInit
  init: ->
    @id = CpShape.id_counter
    CpShape.id_counter++

    @e         = 0
    @u         = 0
    @surface_v = cpvzero()

    @collision_type = 0
    @group          = 0
    @layers         = 0xFFFF

    @data = null

    @cache_bb()
    this

  # cpShapeCacheBB
  cache_bb: ->
    body = @body
    @bb  = switch @type
      when CP_CIRCLE_SHAPE  then @circle_cache_data(body.p, body.rot)
      when CP_SEGMENT_SHAPE then @segment_cache_data(body.p, body.rot)
      else                       @poly_cache_data(body.p, body.rot)

  circle_cache_data: (p, rot) ->
    @tc = cpvadd(p, cpvrotate(@c, rot))
    cpBBNew(F32(@tc.x - @r), F32(@tc.y - @r), F32(@tc.x + @r), F32(@tc.y + @r))

  segment_cache_data: (p, rot) ->
    @ta = cpvadd(p, cpvrotate(@a, rot))
    @tb = cpvadd(p, cpvrotate(@b, rot))
    @tn = cpvrotate(@n, rot)

    if @ta.x < @tb.x
      l = @ta.x
      r = @tb.x
    else
      l = @tb.x
      r = @ta.x

    if @ta.y < @tb.y
      s = @ta.y
      t = @tb.y
    else
      s = @tb.y
      t = @ta.y

    rad = @r
    cpBBNew(F32(l - rad), F32(s - rad), F32(r + rad), F32(t + rad))

  poly_cache_data: (p, rot) ->
    # cpPolyShapeTransformAxes
    for i in [0...@numVerts]
      n = cpvrotate(@axes[i].n, rot)
      @tAxes[i] = { n: n, d: F32(cpvdot(p, n) + @axes[i].d) }

    # cpPolyShapeTransformVerts
    for i in [0...@numVerts]
      @tVerts[i] = cpvadd(p, cpvrotate(@verts[i], rot))

    verts = @tVerts
    l = r = verts[0].x
    b = t = verts[0].y

    for i in [1...@numVerts] by 1
      v = verts[i]

      l = cpfmin(l, v.x)
      r = cpfmax(r, v.x)

      b = cpfmin(b, v.y)
      t = cpfmax(t, v.y)

    cpBBNew(l, b, r, t)

  # cpPolyShapeValueOnAxis: minimum distance of the polygon to the axis
  poly_value_on_axis: (n, d) ->
    verts = @tVerts
    min   = cpvdot(n, verts[0])

    for i in [1...@numVerts] by 1
      min = cpfmin(min, cpvdot(n, verts[i]))

    F32(min - d)

  # cpPolyShapeContainsVert
  poly_contains_vert: (v) ->
    axes = @tAxes

    for i in [0...@numVerts]
      dist = F32(cpvdot(axes[i].n, v) - axes[i].d)
      return false if dist > 0.0

    true
