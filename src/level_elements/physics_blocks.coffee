# Physics blocks of X-Moto: the blocks with <position physics="true"> are
# bodies of Chipmunk (src/chipmunk/), pushed by the wheels of the bikes,
# connected by the joints of the level (entities "Joint"), moved by the
# scripts (SetPhysicsBlockSelfRotation, SetPhysicsBlockTranslation,
# SetPhysicsBlockPos). Port of:
#
#   - src/xmscene/ChipmunkWorld.cpp: the space, its gravity, and the wheels:
#     2 bodies for each bike, pinned to 2 anchors that follow the wheels of the
#     bike (the bike isn't moved by the blocks: only the blocks move)
#   - src/xmscene/Block.cpp (loadToPlay, updatePhysics, setPhysicsPosition):
#     the static lines of the level for Chipmunk, the bodies of the physics
#     blocks (centered on the mean of their vertices, convex polygons of the
#     BSP or a circle), and the move of the blocks after each step
#   - src/xmscene/Level.cpp (maxPhysicBlocksSize, nbPhysicBlocks,
#     updatePhysics) and Entity.cpp (Joint::loadToPlay)
#   - src/xmoto/BSP.cpp (PhysicsBlocksBSP: the convex polygons of a block)
#   - src/xmoto/ScriptDynamicObjects.cpp (SPhysicBlockSelfRotation,
#     SPhysicBlockTranslation)
#
# Floats like X-Moto (Math.fround where it uses float). Chipmunk units are
# meters x 10 (CHIP_SCALE_RATIO), the gravity x 3.6.
#
# Use (see init, step, update_wheels):
#
#   physics_blocks = new PhysicsBlocks(level)
#   physics_blocks.parse(xml)         # with the other parsers
#   physics_blocks.init([moto])       # after the blocks (dynamic states) and the bike
#   physics_blocks.step()             # each 1/100 s, before the zones/entities/script
#   physics_blocks.update_wheels([moto]) # each 1/100 s, after the bikes moved

F32 = Math.fround

class PhysicsBlocks

  CHIP_SCALE_RATIO      = 10.0 # (double)
  CHIP_GRAVITY_RATIO    = 3.6  # (double)
  CHIP_WHEEL_MASS       = F32(20.0)
  CHIP_WHEEL_FRICTION   = F32(1.0)
  CHIP_WHEEL_ELASTICITY = F32(0.1)
  CHIP_WHEEL_DAMPENING  = F32(5.0)
  CHIPMUNK_ITERATION    = 8
  TIME_STEP             = 1 / 100.0 # cpSpaceStep(space, ((double)timeStep) / 100.0)

  DEFAULT_MASS       = '30.000000' # snprintf("%f", XM_DEFAULT_PHYS_BLOCK_MASS)
  DEFAULT_FRICTION   = '0.500000'
  DEFAULT_ELASTICITY = '0.000000'
  INFINITY_MASS      = F32(5000000000000000.0) # mass="INFINITY"

  constructor: (level) ->
    @level        = level
    @descriptions = null # from parse()
    @space        = null

  # atof of C: the number at the start of the string, 0 if none
  @atof: (string) ->
    return 0 if !string?
    s = String(string).replace(/^\s+/, '')
    match = s.match(/^[+-]?(\d+\.?\d*|\.\d+)([eE][+-]?\d+)?/)
    return parseFloat(match[0]) if match
    match = s.match(/^([+-]?)(inf|nan)/i)
    if match
      return NaN if match[2].toLowerCase() == 'nan'
      return if match[1] == '-' then -Infinity else Infinity
    0

  # PARSING (what Block::readFromXml, Level::loadXML and Joint::readFromXml read)

  parse: (xml) ->
    attr = (element, name) ->
      value = $(element).attr(name)
      if value? then value else null

    blocks = for xml_block in $(xml).find('block')
      position  = $(xml_block).find('position').first()
      physics   = $(xml_block).find('physics').first()
      collision = $(xml_block).find('collision').first()

      id:          attr(xml_block, 'id') ? ''
      x:           attr(position, 'x') ? '0'
      y:           attr(position, 'y') ? '0'
      background:  attr(position, 'background') == 'true'
      dynamic:     attr(position, 'dynamic')    == 'true'
      physics:     attr(position, 'physics')    == 'true'
      layerid:     attr(position, 'layerid') ? '-1'
      has_physics: physics.length > 0
      mass:        attr(physics, 'mass')
      friction:    attr(physics, 'friction')
      elasticity:  attr(physics, 'elasticity')
      collision:   if collision.length then { type: attr(collision, 'type') ? 'None', radius: attr(collision, 'radius') ? '0.0' } else null
      vertices:    ({ x: attr(v, 'x') ? '0', y: attr(v, 'y') ? '0' } for v in $(xml_block).find('vertex'))

    joints = []
    for xml_entity in $(xml).find('entity') when $(xml_entity).attr('typeid') == 'Joint'
      position = $(xml_entity).find('position').first()
      joint    = $(xml_entity).find('joint').first()
      joints.push(
        id:    attr(xml_entity, 'id') ? ''
        x:     attr(position, 'x') ? '0'
        y:     attr(position, 'y') ? '0'
        type:  attr(joint, 'type') ? ''
        start: attr(joint, 'connection-start') ? ''
        end:   attr(joint, 'connection-end') ? ''
      )

    xml_limits = $(xml).find('limits').first()
    limits = if xml_limits.length
      left:   attr(xml_limits, 'left')   ? '-50'
      right:  attr(xml_limits, 'right')  ? '50'
      top:    attr(xml_limits, 'top')    ? '50'
      bottom: attr(xml_limits, 'bottom') ? '-50'
    else
      { left: '-50', right: '50', top: '50', bottom: '-50' }

    @set_descriptions({ blocks: blocks, joints: joints, limits: limits })
    this

  # Same data without jQuery (tests): { blocks, joints, limits } (strings)
  set_descriptions: (descriptions) ->
    @descriptions = descriptions
    this

  # The blocks as X-Moto has them (Block::readFromXml): floats, consecutive
  # identical vertices removed, the 4 blocks around the limits at the end
  # (Level::addLimits)
  xmoto_blocks: ->
    atof   = PhysicsBlocks.atof
    blocks = []

    for desc in @descriptions.blocks
      vertices = []
      last     = null
      for v in desc.vertices
        vertex = { x: F32(atof(v.x)), y: F32(atof(v.y)) }
        continue if last && last.x == vertex.x && last.y == vertex.y
        vertices.push(vertex)
        last = vertex

      if desc.has_physics
        mass_string = desc.mass ? DEFAULT_MASS
        mass        = if mass_string == 'INFINITY' then INFINITY_MASS else F32(atof(mass_string))
        friction    = F32(atof(desc.friction   ? DEFAULT_FRICTION))
        elasticity  = F32(atof(desc.elasticity ? DEFAULT_ELASTICITY))
      else
        mass       = F32(atof(DEFAULT_MASS))
        friction   = F32(atof(DEFAULT_FRICTION))
        elasticity = F32(atof(DEFAULT_ELASTICITY))

      collision_circle = !!desc.collision && desc.collision.type == 'Circle'

      blocks.push(
        desc:       desc
        id:         desc.id
        position:   { x: F32(atof(desc.x)), y: F32(atof(desc.y)) }
        background: desc.background
        physics:    desc.physics
        dynamic:    desc.dynamic || desc.physics # (physics implies dynamic)
        layer:      parseInt(desc.layerid) | 0   # atoi
        mass:       mass
        friction:   friction
        elasticity: elasticity
        circle:     collision_circle
        radius:     if desc.collision then F32(atof(desc.collision.radius)) else F32(0)
        vertices:   vertices
      )

    for vertices in PhysicsBlocks.border_blocks(@descriptions.limits)
      blocks.push(
        id: 'LEVEL_BORDER', position: { x: F32(0), y: F32(0) }, background: false, physics: false, dynamic: false, layer: -1,
        mass: F32(30), friction: F32(0.5), elasticity: F32(0), circle: false, radius: F32(0), vertices: vertices
      )

    blocks

  # Level::addLimits (floats)
  @border_blocks: (limits) ->
    atof   = PhysicsBlocks.atof
    left   = F32(atof(limits.left))
    right  = F32(atof(limits.right))
    top    = F32(atof(limits.top))
    bottom = F32(atof(limits.bottom))
    margin = F32(20)
    point  = (x, y) -> { x: F32(x), y: F32(y) }

    [
      [point(left - margin, top + margin), point(right + margin, top + margin), point(right, top), point(left, top)]
      [point(right, bottom), point(right + margin, bottom - margin), point(left - margin, bottom - margin), point(left, bottom)]
      [point(left, top), point(left, bottom), point(left - margin, bottom - margin), point(left - margin, top + margin)]
      [point(right, top), point(right + margin, top + margin), point(right + margin, bottom - margin), point(right, bottom)]
    ]

  # Level::maxPhysicBlocksSize (vertices not centered yet)
  @max_physic_blocks_size: (blocks) ->
    v_max = F32(0)
    xmin = xmax = ymin = ymax = F32(0)
    for block in blocks when block.physics
      for vertex, j in block.vertices
        if j == 0
          xmin = xmax = vertex.x
          ymin = ymax = vertex.y
        else
          xmin = vertex.x if xmin > vertex.x
          xmax = vertex.x if xmax < vertex.x
          ymin = vertex.y if ymin > vertex.y
          ymax = vertex.y if ymax < vertex.y

      width  = F32(xmax - xmin)
      height = F32(ymax - ymin)
      if width > height
        v_max = F32(v_max + width) if v_max < width
      else
        v_max = F32(v_max + height) if v_max < height
    v_max

  # INIT (ChipmunkWorld::initPhysics, Level::loadToPlay, ChipmunkWorld::addPlayer)

  # motos: the bikes whose wheels push the blocks (moto.physics.state)
  init: (motos) ->
    motos ?= if @level?.moto then [@level.moto] else []
    @space   = null
    @blocks  = []    # physics blocks: { block (X-Moto), js_block, body, shape, position, rotation, offset }
    @of_desc = new Map() # physics block of each block of the level (description)
    @players = []
    return if !@descriptions

    xm_blocks = @xmoto_blocks()
    return if !xm_blocks.some((block) -> block.physics) # (Level::isPhysics)

    @link_js_blocks(xm_blocks)

    # ChipmunkWorld::initPhysics
    @space = new CpSpace()
    CpShape.reset_id_counter()

    gravity = @level?.moto?.physics?.gravity ? { x: 0, y: -Constants.physics.world_gravity }
    @set_gravity(gravity.x, gravity.y)

    @static_body = new CpBody(CP_INFINITY, CP_INFINITY)

    dim   = PhysicsBlocks.max_physic_blocks_size(xm_blocks)
    count = (block for block in xm_blocks when block.physics).length * 10
    @space.resize_active_hash(dim, count)
    @space.resize_static_hash(dim, count)
    @space.iterations = CHIPMUNK_ITERATION

    # Block::loadToPlay of every block (Level::loadToPlay)
    @load_block(block) for block in xm_blocks

    # Joints (Joint::loadToPlay), in the order of the level
    @joint_group = 2 # Joint::m_currentCollisionGroup (static in X-Moto: here 2 at each start of a level)
    @load_joint(joint) for joint in @descriptions.joints

    @add_player(moto) for moto in motos
    this

  # The block of the game (level.blocks) of each block of X-Moto: same order
  # (the game drops the blocks of less than 3 vertices)
  link_js_blocks: (xm_blocks) ->
    js_blocks = @level?.blocks?.in_file_order ? []
    k = 0
    for block in xm_blocks when block.desc
      continue if block.desc.vertices.length < 3
      js_block = js_blocks[k++]
      js_block = null if js_block && js_block.id != block.id
      block.js_block = js_block ? (b for b in js_blocks when b.id == block.id)[0] ? null
    return

  load_block: (block) ->
    vertices = block.vertices
    n        = vertices.length

    # static lines (for Chipmunk: the segments of the static body)
    if !block.background && !block.dynamic && block.layer == -1
      for vertex, i in vertices
        next = vertices[(i + 1) % n]
        a = cpv(F32(F32(block.position.x + vertex.x) * CHIP_SCALE_RATIO), F32(F32(block.position.y + vertex.y) * CHIP_SCALE_RATIO))
        b = cpv(F32(F32(block.position.x + next.x)   * CHIP_SCALE_RATIO), F32(F32(block.position.y + next.y)   * CHIP_SCALE_RATIO))
        segment = CpShape.segment(@static_body, a, b, 0)
        segment.group = 0
        segment.u     = block.friction
        segment.e     = block.elasticity
        @space.add_static_shape(segment)

    return if !block.physics

    # centered on the mean of the vertices
    tx = F32(0)
    ty = F32(0)
    for vertex in vertices
      tx = F32(tx + vertex.x)
      ty = F32(ty + vertex.y)
    mdx = F32(tx / n)
    mdy = F32(ty / n)
    centered = ({ x: F32(v.x - mdx), y: F32(v.y - mdy) } for v in vertices)
    position = { x: F32(block.position.x + mdx), y: F32(block.position.y + mdy) }

    physics_block =
      block:    block
      js_block: block.js_block
      position: position # DynamicPosition
      rotation: F32(0)     # DynamicRotation
      body:     null
      shape:    null     # the last shape (Block::getPhysicShape)
      offset:   @js_offset(block, mdx, mdy)
    @blocks.push(physics_block)
    @of_desc.set(block.desc, physics_block)

    if block.circle && block.radius != 0
      radius = block.radius
      body   = new CpBody(block.mass, cpMomentForCircle(block.mass, radius, 0, cpvzero()))
      body.p = cpv(F32(position.x * CHIP_SCALE_RATIO), F32(position.y * CHIP_SCALE_RATIO))
      @space.add_body(body)
      physics_block.body = body

      shape = CpShape.circle(body, F32(radius * CHIP_SCALE_RATIO), cpvzero())
      shape.u = block.friction
      shape.e = block.elasticity
      shape.group = 1 if block.background
      @space.add_shape(shape)
      physics_block.shape = shape
    else
      verts  = (cpv(F32(v.x * CHIP_SCALE_RATIO), F32(v.y * CHIP_SCALE_RATIO)) for v in centered)
      body   = new CpBody(block.mass, cpMomentForPoly(block.mass, verts, cpvzero()))
      body.p = cpv(F32(position.x * CHIP_SCALE_RATIO), F32(position.y * CHIP_SCALE_RATIO))
      @space.add_body(body)
      physics_block.body = body

      bsp = new PhysicsBlocksBSP()
      for vertex, i in centered
        bsp.add_line_definition(vertex, centered[(i + 1) % n])

      try
        polys = bsp.compute()
      catch error
        console.error("XMoto error: convex polygons of the physics block #{block.id}: #{error.message}")
        polys = []

      for poly in polys
        verts = (cpv(F32(v.x * CHIP_SCALE_RATIO), F32(v.y * CHIP_SCALE_RATIO)) for v in poly)
        shape = CpShape.poly(body, verts, cpvzero())
        shape.u = block.friction
        shape.e = block.elasticity
        shape.group = 1 if block.background
        @space.add_shape(shape)
        physics_block.shape = shape
    return

  # The block of the game is centered on the mean of all its vertices (with
  # the repeated ones that X-Moto removes, see Blocks.init_dynamic_states):
  # (its mean - X-Moto's mean), in the coordinates of the block. null if same.
  js_offset: (block, mdx, mdy) ->
    vertices = block.js_block?.vertices
    return null if !vertices || vertices.length == 0
    tx = F32(0)
    ty = F32(0)
    for v in vertices
      tx = F32(tx + F32(v.x))
      ty = F32(ty + F32(v.y))
    js_mdx = F32(tx / vertices.length)
    js_mdy = F32(ty / vertices.length)
    return null if js_mdx == mdx && js_mdy == mdy
    { x: F32(js_mdx - mdx), y: F32(js_mdy - mdy) }

  # Joint::loadToPlay
  load_joint: (joint) ->
    if !joint.type || !joint.start || !joint.end
      console.warn("XMoto warning: joint #{joint.id} has no type or blocks, ignored")
      return
    block1 = @first_block(joint.start)
    block2 = @first_block(joint.end)
    if !block1 || !block2
      console.warn("XMoto warning: joint #{joint.id}: block #{if block1 then joint.end else joint.start} doesn't exist")
      return

    body1 = @of_desc.get(block1)?.body
    body2 = @of_desc.get(block2)?.body
    return if !body1 || !body2 # (not physics blocks)

    shape1 = @of_desc.get(block1).shape
    shape2 = @of_desc.get(block2).shape
    if !shape1 || !shape2
      console.warn("XMoto warning: joint #{joint.id}: block without shape")
      return

    # we don't want them to collide. if a block is already attached to a
    # joint, reuse its collision group
    group1 = shape1.group
    group2 = shape2.group
    if group1 != 0 && group1 != 1
      group = group1
    else if group2 != 0 && group2 != 1
      group = group2
    else
      group = @joint_group
      @joint_group += 1
      @joint_group = 2 if @joint_group > 31 # 0: physics blocks, 1: background, 2-31: joints

    shape1.group = group if group1 != 1
    shape2.group = group if group2 != 1

    switch joint.type
      when 'pivot'
        atof = PhysicsBlocks.atof
        v = cpv(F32(F32(atof(joint.x)) * CHIP_SCALE_RATIO), F32(F32(atof(joint.y)) * CHIP_SCALE_RATIO))
        @space.add_joint(new CpPivotJoint(body1, body2, v))
      when 'pin'
        @space.add_joint(new CpPinJoint(body1, body2, cpvzero(), cpvzero()))
    return

  # Level::getBlockById: the first block with this id (any block)
  first_block: (id) ->
    for desc in @descriptions.blocks
      return desc if desc.id == id
    null

  # ChipmunkWorld::addPlayer
  add_player: (moto) ->
    state  = moto?.physics?.state
    return if !@space || !state
    radius = F32(moto.physics.p?.bike_wheel_radius ? Constants.physics.bike_wheel_radius)

    mass         = CHIP_WHEEL_MASS
    wheel_moment = cpMomentForCircle(mass, F32(radius * CHIP_SCALE_RATIO), 0, cpvzero())

    ab = new CpBody(CP_INFINITY, CP_INFINITY)
    af = new CpBody(CP_INFINITY, CP_INFINITY)
    wb = new CpBody(mass, wheel_moment)
    wf = new CpBody(mass, wheel_moment)

    @space.add_body(wb)
    @space.add_body(wf)

    @space.add_joint(new CpPinJoint(ab, wb, cpvzero(), cpvzero()))
    @space.add_joint(new CpPinJoint(af, wf, cpvzero(), cpvzero()))

    # collision group 1: no collision with the background physics blocks
    for wheel in [wf, wb]
      shape = CpShape.circle(wheel, F32(radius * CHIP_SCALE_RATIO), cpvzero())
      shape.u = CHIP_WHEEL_FRICTION
      shape.e = CHIP_WHEEL_ELASTICITY
      shape.group = 1
      @space.add_shape(shape)

    af.p = cpv(F32(state.front_wheel.x * CHIP_SCALE_RATIO), F32(state.front_wheel.y * CHIP_SCALE_RATIO))
    ab.p = cpv(F32(state.rear_wheel.x  * CHIP_SCALE_RATIO), F32(state.rear_wheel.y  * CHIP_SCALE_RATIO))
    wf.p = cpv(af.p.x, af.p.y)
    wb.p = cpv(ab.p.x, ab.p.y)

    @players.push({ moto: moto, front_anchor: af, rear_anchor: ab, front_wheel: wf, rear_wheel: wb })

  # STEP

  # Level::updatePhysics: a step of 1/100 s, then the blocks follow their
  # bodies (Block::updatePhysics). Scene::updateLevel calls it right after
  # the time is increased, before the zones, the entities, the script timers,
  # Tick() and the dynamic objects (and the bikes).
  step: ->
    return if !@space

    @space.step(TIME_STEP)

    for physics_block in @blocks
      @update_block(physics_block)
    return

  # Block::updatePhysics. DynamicPosition and DynamicRotation of X-Moto are
  # the position and rotation of the block of the game (that the scripts can
  # also change), or kept here if it is centered elsewhere (js_offset).
  update_block: (physics_block) ->
    body     = physics_block.body
    position = { x: F32(body.p.x / CHIP_SCALE_RATIO), y: F32(body.p.y / CHIP_SCALE_RATIO) }
    state    = physics_block.js_block?.dynamic_state
    current  = if state && !physics_block.offset then state else physics_block

    moved_position = current.position.x != position.x || current.position.y != position.y
    moved_rotation = current.rotation != body.a

    physics_block.position = position if moved_position
    physics_block.rotation = body.a   if moved_rotation

    @move_js_block(physics_block, moved_position, moved_rotation) if moved_position || moved_rotation

    body.reset_forces()

  # The block of the game where X-Moto has it (setDynamicPosition: the lines
  # are translated, setDynamicRotation: they are computed again)
  move_js_block: (physics_block, moved_position, moved_rotation) ->
    js_block = physics_block.js_block
    blocks   = @level?.blocks
    return if !js_block || !blocks

    state    = js_block.dynamic_state
    center   = state.center
    offset   = physics_block.offset
    position = physics_block.position

    if offset # (see js_offset)
      rotated  = cpvrotate(offset, cpvforangle(physics_block.rotation))
      position = { x: F32(position.x + rotated.x), y: F32(position.y + rotated.y) }
      moved_position = moved_rotation = true

    if moved_position
      # set_block_position places the center of the block: X-Moto doesn't
      # (the center is 0 unless the script has changed it)
      if center.x != 0 || center.y != 0
        position = { x: F32(position.x + center.x), y: F32(position.y + center.y) }
      blocks.set_block_position(js_block, position.x, position.y)

    blocks.set_block_rotation(js_block, physics_block.rotation) if moved_rotation

  # ChipmunkWorld::updateWheelsPosition: the anchors go 1/5 of the way to the
  # wheels of the bikes. Scene::updateLevel calls it after the bikes moved
  # (updatePlayers), before the events.
  update_wheels: (motos) ->
    return if !@space
    motos ?= (player.moto for player in @players)

    for moto, i in motos
      player = @players[i]
      state  = moto?.physics?.state
      continue if !player || !state

      for [anchor, wheel_position, wheel] in [[player.front_anchor, state.front_wheel, moto.physics.front_wheel], [player.rear_anchor, state.rear_wheel, moto.physics.rear_wheel]]
        anchor.w = F32(wheel.avel) if wheel?.avel?
        dx = F32(wheel_position.x * CHIP_SCALE_RATIO - anchor.p.x)
        dy = F32(wheel_position.y * CHIP_SCALE_RATIO - anchor.p.y)
        anchor.p.x = F32(anchor.p.x + F32(dx / CHIP_WHEEL_DAMPENING))
        anchor.p.y = F32(anchor.p.y + F32(dy / CHIP_WHEEL_DAMPENING))
    return

  # SCRIPTS

  # Level::getBlockById (the first block with this id) -> getPhysicBody
  body_of: (block_id) ->
    return null if !@space
    desc = @first_block(block_id)
    if desc then @of_desc.get(desc)?.body ? null else null

  # SPhysicBlockSelfRotation::applyForce (each hundredth): body->t += torque
  apply_torque: (block_id, torque) ->
    body = @body_of(block_id)
    body.t = F32(body.t + F32(torque)) if body

  # SPhysicBlockTranslation::applyForce: cpBodyApplyForce(body, (fx, fy), 0)
  apply_force: (block_id, fx, fy) ->
    body = @body_of(block_id)
    body.apply_force(cpv(F32(fx), F32(fy)), cpvzero()) if body

  # Block::setPhysicsPosition (Scene::SetBlockPos of a physics block, after
  # setDynamicPositionAccordingToCenter): x, y in meters
  set_position: (block, x, y) ->
    id   = if typeof block == 'string' then block else block?.id
    body = @body_of(id)
    return if !body
    body.p.x = F32(F32(x) * CHIP_SCALE_RATIO)
    body.p.y = F32(F32(y) * CHIP_SCALE_RATIO)

    # (setDynamicPositionAccordingToCenter, for a block centered elsewhere)
    physics_block = @of_desc.get(@first_block(id))
    center = physics_block.js_block?.dynamic_state?.center ? { x: 0, y: 0 }
    physics_block.position = { x: F32(F32(x) - center.x), y: F32(F32(y) - center.y) }

  # ChipmunkWorld::setGravity (Game.SetGravity), in m/s2
  set_gravity: (x, y) ->
    return if !@space
    @space.gravity = cpv(F32(F32(x) * CHIP_GRAVITY_RATIO), F32(F32(y) * CHIP_GRAVITY_RATIO))

  # Restart of the level: everything as at the start (after the blocks of the
  # game were reset and the new bike created)
  reset: (motos) ->
    @init(motos)


# Convex polygons of a polygon with a BSP tree (src/xmoto/BSP.cpp of X-Moto).
# Vertices: { x, y } (floats). compute() -> [[{ x, y }, ...], ...]
class PhysicsBlocksBSP

  PLANE_LIMIT_VALUE = 0.0001
  T_LIMIT_VALUE     = 0.0001
  VECTOR_COMPARE_EPSILON = F32(0.001)

  SPR_ON_PLANE = 0
  SPR_IN_FRONT = 1
  SPR_IN_BACK  = 2

  constructor: ->
    @errors = 0
    @lines  = []
    @polys  = []

  # BSPLine: P0, P1, Normal (normalize() throws for a null vector)
  @line: (p0, p1) ->
    vx = F32(p1.x - p0.x)
    vy = F32(p1.y - p0.y)
    nx = vy
    ny = -vx
    length = F32(Math.sqrt(F32(F32(nx * nx) + F32(ny * ny))))
    throw new Error('null vector normalize') if length == 0
    { p0: p0, p1: p1, nx: F32(nx / length), ny: F32(ny / length) }

  # Normal.dot(P0 - v)
  @distance: (line, v) ->
    F32(F32(line.nx * F32(line.p0.x - v.x)) + F32(line.ny * F32(line.p0.y - v.y)))

  add_line_definition: (p0, p1) ->
    try
      @lines.push(PhysicsBlocksBSP.line(p0, p1))
    catch error
      # can't compute normal because points are too near: forget this line
    return

  compute: ->
    root = (line.p0 for line in @lines)
    @recurse(root, @lines)
    @polys

  recurse: (sub_space, lines) ->
    best = @find_best_splitter(lines)

    if !best
      # We've found a final convex hull: cut it by each line
      poly = sub_space.slice()
      for line in lines
        temp = []
        if poly.length > 0
          @split_poly(poly, null, temp, line)
        poly = temp

      @polys.push(poly) if poly.length > 0 # (else: empty final polygon ignored)
    else
      front = []
      back  = []
      @split_lines(lines, front, back, best)

      front_space = []
      back_space  = []
      @split_poly(sub_space, front_space, back_space, best)

      @recurse(front_space, front) if front_space.length > 0
      @recurse(back_space, back)   if back_space.length > 0
    return

  find_best_splitter: (lines) ->
    best       = null
    best_score = -1

    for line in lines
      [front, back, splits] = @split_lines(lines, null, null, line, true)

      # Only qualify if both front and back is larger than 0
      if front > 0 && back > 0
        score = Math.abs(back - front) + splits * 2
        if score < best_score || best_score == -1
          best       = line
          best_score = score

    best

  split_poly: (poly, front, back, line) ->
    if poly.length == 0
      @errors++
      return

    rels     = []
    in_front = 0
    in_back  = 0

    for v in poly
      d = PhysicsBlocksBSP.distance(line, v)
      if Math.abs(d) < PLANE_LIMIT_VALUE
        rels.push(SPR_ON_PLANE)
      else if d < 0
        rels.push(SPR_IN_BACK)
        in_back++
      else
        rels.push(SPR_IN_FRONT)
        in_front++

    if in_back == 0 && in_front == 0
      # Everything is on the line
      @errors++
    else if in_back == 0 && in_front > 0
      front.push(poly...) if front
    else if in_back > 0 && in_front == 0
      back.push(poly...) if back
    else
      # We need to divide the polygon
      n = poly.length
      for i in [0...n]
        split = false
        j     = if i + 1 == n then 0 else i + 1

        if rels[i] == SPR_ON_PLANE
          front.push(poly[i]) if front
          back.push(poly[i])  if back
        else if rels[i] == SPR_IN_FRONT
          front.push(poly[i]) if front
          split = true if rels[j] == SPR_IN_BACK
        else if rels[i] == SPR_IN_BACK
          back.push(poly[i]) if back
          split = true if rels[j] == SPR_IN_FRONT

        if split
          vx  = F32(poly[j].x - poly[i].x)
          vy  = F32(poly[j].y - poly[i].y)
          den = F32(F32(vx * line.nx) + F32(vy * line.ny))
          if den == 0
            @errors++
            continue

          # -(Normal.dot(V[i] - P0)) / den
          dot = F32(F32(line.nx * F32(poly[i].x - line.p0.x)) + F32(line.ny * F32(poly[i].y - line.p0.y)))
          t   = F32(-dot / den)

          if t > -T_LIMIT_VALUE && t < 1.0 + T_LIMIT_VALUE
            sect = { x: F32(poly[i].x + F32(vx * t)), y: F32(poly[i].y + F32(vy * t)) }
            front.push(sect) if front
            back.push(sect)  if back
    return

  # probe: returns [front, back, splits] counts, else fills front and back
  split_lines: (lines, front, back, line, probe = false) ->
    num_front  = 0
    num_back   = 0
    num_splits = 0

    rel = (d) ->
      if Math.abs(d) < PLANE_LIMIT_VALUE then SPR_ON_PLANE else if d < 0 then SPR_IN_BACK else SPR_IN_FRONT

    for other in lines
      r0 = rel(PhysicsBlocksBSP.distance(line, other.p0))
      r1 = rel(PhysicsBlocksBSP.distance(line, other.p1))

      if (r0 == SPR_IN_FRONT && r1 != SPR_IN_BACK) || (r1 == SPR_IN_FRONT && r0 != SPR_IN_BACK)
        # The entire line can be regarded as being IN FRONT
        if probe then num_front++ else front.push(other)
      else if (r0 == SPR_IN_BACK && r1 != SPR_IN_FRONT) || (r1 == SPR_IN_BACK && r0 != SPR_IN_FRONT)
        # The entire line can be regarded as being IN BACK
        if probe then num_back++ else back.push(other)
      else if r0 == SPR_ON_PLANE && r1 == SPR_ON_PLANE
        # The line is approximately on the plane... find out which way it faces
        same = Math.abs(F32(line.nx - other.nx)) < VECTOR_COMPARE_EPSILON && Math.abs(F32(line.ny - other.ny)) < VECTOR_COMPARE_EPSILON
        if same
          if probe then num_back++ else back.push(other)
        else
          if probe then num_front++ else front.push(other)
      else
        # We need to perform a split
        if probe
          num_front++
          num_back++
          num_splits++
        else
          vx  = F32(other.p1.x - other.p0.x)
          vy  = F32(other.p1.y - other.p0.y)
          den = F32(F32(vx * line.nx) + F32(vy * line.ny))
          if den == 0
            @errors++
            continue

          dot = F32(F32(line.nx * F32(other.p0.x - line.p0.x)) + F32(line.ny * F32(other.p0.y - line.p0.y)))
          t   = F32(-dot / den)

          if t > -T_LIMIT_VALUE && t < 1.0 + T_LIMIT_VALUE
            sect = { x: F32(other.p0.x + F32(vx * t)), y: F32(other.p0.y + F32(vy * t)) }

            if r0 == SPR_IN_FRONT
              front.push(PhysicsBlocksBSP.line(other.p0, sect))
              back.push(PhysicsBlocksBSP.line(sect, other.p1))
            else
              front.push(PhysicsBlocksBSP.line(sect, other.p1))
              back.push(PhysicsBlocksBSP.line(other.p0, sect))
          else
            @errors++

    [num_front, num_back, num_splits]


# Script dynamic objects of the physics blocks (ScriptDynamicObjects.cpp),
# for scene.add_dynamic_object: same interface as SDynamicObject
# (next_state(scene, cents), type, id)
class SPhysicBlockMove

  constructor: (id, start, end, period) ->
    @type   = 'block'
    @id     = id
    @time   = 0
    @start  = start
    @end    = end
    @period = period

  # SDynamicObject::nextState
  next_state: (scene, cents) ->
    return false if @time >= @end && @end != 0

    real_cents  = cents
    real_cents -= @start - @time if @start > @time
    real_cents -= @time + cents - @end if @time + cents > @end && @end != 0

    @perform_move(scene, real_cents)
    @time += cents

    !(@time >= @end && @end != 0)

  # SPhysicBlockMove::performMove
  perform_move: (scene, cents) ->
    physics_blocks = scene.level.physics_blocks
    return if !physics_blocks
    @apply_force(physics_blocks) for i in [0...cents] if cents > 0
    return


# Game.SetPhysicsBlockSelfRotation(id, torque, start, end): body->t += torque
# each hundredth
class SPhysicBlockSelfRotation extends SPhysicBlockMove

  constructor: (id, start, end, torque) ->
    super(id, start, end, 1)
    @torque = F32(torque | 0)

  apply_force: (physics_blocks) ->
    physics_blocks.apply_torque(@id, @torque)


# Game.SetPhysicsBlockTranslation(id, x, y, period, start, end): forces back
# and forth on (x, y)
class SPhysicBlockTranslation extends SPhysicBlockMove

  MULT = F32(25000.0)

  constructor: (id, x, y, period, start, end) ->
    super(id, start, end, period)
    @x = F32(x)
    @y = F32(y)

    @sens_up = true
    z = F32(Math.sqrt(F32(F32(@x * @x) + F32(@y * @y))))

    @speed = F32(0)
    @speed = F32(F32(z * 2) / F32(period)) if period != 0

    @move_x = F32(0)
    @move_y = F32(0)
    if z != 0
      @move_x = F32(F32(@speed * @x) / z)
      @move_y = F32(F32(@speed * @y) / z)

    @total_move_x = F32(0)
    @total_move_y = F32(0)

  apply_force: (physics_blocks) ->
    return if !physics_blocks.body_of(@id)

    x = if @sens_up then @move_x else -@move_x
    y = if @sens_up then @move_y else -@move_y

    @total_move_x = F32(@total_move_x + (if @sens_up then Math.abs(x) else -Math.abs(x)))
    @total_move_y = F32(@total_move_y + (if @sens_up then Math.abs(y) else -Math.abs(y)))

    if (@total_move_x < 0 || @total_move_x > Math.abs(@x)) || (@total_move_y < 0 || @total_move_y > Math.abs(@y))
      @sens_up = !@sens_up

    physics_blocks.apply_force(@id, F32(x * MULT), F32(y * MULT))
