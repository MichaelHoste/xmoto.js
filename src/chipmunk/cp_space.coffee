# Chipmunk of X-Moto: cpSpace.h, cpSpace.c (see cp_vect.coffee)
#
# No collision pair functions (X-Moto doesn't set any: every pair collides).

F32 = Math.fround

CP_CONTACT_PERSISTENCE = 3 # cp_contact_persistence

class CpSpace

  DEFAULT_DIM_SIZE   = 100.0
  DEFAULT_COUNT      = 1000
  DEFAULT_ITERATIONS = 10

  # cpSpaceNew
  constructor: ->
    @iterations = DEFAULT_ITERATIONS

    @gravity = cpvzero()
    @damping = F32(1)

    @stamp = 0

    bbfunc = (shape) -> shape.bb
    @staticShapes = new CpSpaceHash(DEFAULT_DIM_SIZE, DEFAULT_COUNT, bbfunc)
    @activeShapes = new CpSpaceHash(DEFAULT_DIM_SIZE, DEFAULT_COUNT, bbfunc)

    @bodies   = []
    @arbiters = []
    # Persistent contacts: arbiter of each pair of shapes (the order of this
    # set has no effect: it is only searched and cleaned)
    @contactSet = new Map()

    @joints = []

    # queryFunc, bound once
    @query_func = (a, b) => @query(a, b)

  add_shape: (shape) ->
    @activeShapes.insert(shape, shape.id, shape.bb)
    shape

  add_static_shape: (shape) ->
    @staticShapes.insert(shape, shape.id, shape.bb)
    shape

  add_body: (body) ->
    @bodies.push(body)
    body

  add_joint: (joint) ->
    @joints.push(joint)
    joint

  remove_shape: (shape) ->
    @activeShapes.remove(shape, shape.id)

  remove_static_shape: (shape) ->
    @staticShapes.remove(shape, shape.id)

  # cpArrayDeleteObj: the last element takes the place of the deleted one
  @array_delete_obj: (array, obj) ->
    index = array.indexOf(obj)
    return if index == -1
    last = array.pop()
    array[index] = last if index < array.length

  remove_body: (body) ->
    CpSpace.array_delete_obj(@bodies, body)

  remove_joint: (joint) ->
    CpSpace.array_delete_obj(@joints, joint)

  resize_static_hash: (dim, count) ->
    @staticShapes.resize(dim, count)
    @staticShapes.rehash()

  resize_active_hash: (dim, count) ->
    @activeShapes.resize(dim, count)

  rehash_static: ->
    @staticShapes.each((shape) -> shape.cache_bb())
    @staticShapes.rehash()

  # Key of a pair of shapes in contactSet (either order, like contactSetEql)
  pair_key: (a, b) ->
    if a.id < b.id then a.id * 4294967296 + b.id else b.id * 4294967296 + a.id

  # queryReject
  query_reject: (a, b) ->
    # BBoxes must overlap
    !cpBBintersects(a.bb, b.bb) ||
    # Don't collide shapes attached to the same body.
    a.body == b.body ||
    # Don't collide objects in the same non-zero group
    (a.group && b.group && a.group == b.group) ||
    # Don't collide objects that don't share at least on layer.
    !(a.layers & b.layers)

  # queryFunc: callback of the spatial hashes
  query: (a, b) ->
    # Reject any of the simple cases (queryReject, the boxes inlined)
    abb = a.bb
    bbb = b.bb
    return 0 if !(abb.l <= bbb.r && bbb.l <= abb.r && abb.b <= bbb.t && bbb.b <= abb.t)
    return 0 if @query_reject(a, b)

    # Shape 'a' should have the lower shape type. (required by cpCollideShapes() )
    if a.type > b.type
      temp = a
      a = b
      b = temp

    # Narrow-phase collision detection.
    contacts = cpCollideShapes(a, b)
    return 0 if !contacts || contacts.length == 0

    # (the default collision pair function accepts every collision)

    # Get an arbiter from space->contactSet for the two shapes.
    # This is where the persistant contact magic comes from.
    key = @pair_key(a, b)
    arb = @contactSet.get(key)
    if !arb
      arb = new CpArbiter(a, b, @stamp)
      @contactSet.set(key, arb)

    # Timestamp the arbiter.
    arb.stamp = @stamp
    arb.a = a
    arb.b = b
    # Inject the new contact points into the arbiter.
    arb.inject(contacts)

    # Add the arbiter to the list of active arbiters.
    @arbiters.push(arb)

    contacts.length

  # cpSpaceStep
  step: (dt) ->
    return if !dt
    dt     = F32(dt)
    dt_inv = F32(1 / dt)

    bodies   = @bodies
    arbiters = @arbiters
    joints   = @joints

    # Empty the arbiter list.
    @contactSet.forEach((arb, key) =>
      @contactSet.delete(key) if (@stamp - arb.stamp) > CP_CONTACT_PERSISTENCE
    )
    arbiters.length = 0

    # Integrate velocities.
    damping = F32(Math.pow(F32(1 / @damping), -dt))
    body.update_velocity(@gravity, damping, dt) for body in bodies

    # Pre-cache BBoxes and shape data.
    @activeShapes.each((shape) -> shape.cache_bb())

    # Collide!
    @activeShapes.each((shape) => @staticShapes.query(shape, shape.bb, @query_func))
    @activeShapes.query_rehash(@query_func)

    # Prestep the arbiters.
    arb.pre_step(dt_inv) for arb in arbiters

    # Prestep the joints.
    joint.pre_step(dt_inv) for joint in joints

    # Run the impulse solver.
    for i in [0...@iterations]
      arb.apply_impulse() for arb in arbiters
      joint.apply_impulse() for joint in joints

    # Integrate positions.
    body.update_position(dt) for body in bodies

    # Increment the stamp.
    @stamp++
    return
