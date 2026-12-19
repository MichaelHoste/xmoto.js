AABB = planck.AABB

# The bike of the player (or of a ghost): controls, entities, death and
# rendering. The physics are in BikePhysics (port of the original X-Moto).
class Moto

  LANDING_AIR       = 60  # (steps: 0.6s with both wheels in the air, see landing)
  LANDING_SPEED     = 4   # (m/s: falling faster when a wheel touches)
  VIBRATION_LANDING = 50  # (ms: a phone, between a strawberry, 25, and a crash)

  # new_physics: builds the physics of the bike (BikePhysics by default,
  # ReplayBikePhysics for the official replays)
  constructor: (level, ghost = false, new_physics = null) ->
    @level       = level
    @assets      = level.assets
    @ghost       = ghost
    @new_physics = new_physics
    @dead     = false
    @finished = false
    @rider    = new Rider(level, this)
    @touching = [] # entities touched (Biker::m_EntitiesTouching)

  load_assets: ->
    for part, textures of Constants.textures
      @assets.moto.push(if @ghost then textures.ghost else textures.player)

  # position, direction: where the bike starts (the start of the level by default)
  init: (position = @level.entities.player_start, direction = 1) ->
    @init_physics(position, direction)
    @init_graphics()

  init_physics: (position, direction) ->
    @physics  = if @new_physics then @new_physics(position, direction) else new BikePhysics(@level.collision, position, direction)
    @previous = @render_state() # state of the previous step (interpolation)
    @current  = @previous

  destroy: ->
    quad.destroy() for quad in @quads
    @rider.destroy()

  # Back to the start with the same sprites (ReplayPlayer going back in time:
  # rebuilt, the bike would disappear for a moment)
  rewind: (position = @level.entities.player_start, direction = 1) ->
    @dead        = false
    @finished    = false
    @end_time    = null
    @touching    = []
    @last_input  = {}
    @somersaults = null
    @init_physics(position, direction)

  # One step of physics (1/100s). input: up, down, left, right, space.
  # The entities and the events of the step are managed by the GameScene
  # (except for the ghosts, which only replay a run)
  move: (input = @level.input) ->
    @update_controller(input)

    if @finished
      @physics.update_change_dir() # the direction change still animates
      @current  = @render_state()
      @previous = @current
      return

    @previous = @current
    @physics.step(@level.scene.time)
    @current  = @render_state()
    if this == @level.scene.player()
      @script_hooks()
      @landing() if @level.options.mobile # (only a phone vibrates)

    # the head touched the level: the rider dies at the end of the step
    if @physics.head_touched
      @physics.head_touched = false
      if @ghost
        @kill()
      else
        @level.scene.create_event(=> @level.scene.kill_player())

  # The keys drive the controller when they are pressed or released, like the
  # events of StatePlaying::handleInput: the last key pressed wins (ex. brake
  # while accelerating, then release the brake to accelerate again).
  update_controller: (input) ->
    controller = @physics.controller
    last       = @last_input || {}

    # released keys
    controller.set_throttle(0) if last.up    && !input.up
    controller.set_brake(0)    if last.down  && !input.down
    controller.set_pull(0)     if last.left  && !input.left
    controller.set_pull(0)     if last.right && !input.right

    # pressed keys
    controller.set_throttle(1) if !last.up    && input.up
    controller.set_brake(1)    if !last.down  && input.down
    controller.set_pull(-1)    if !last.right && input.right # clockwise
    controller.set_pull(1)     if !last.left  && input.left  # counterclockwise

    controller.set_change_dir(true) if input.space

    @last_input = { up: input.up, down: input.down, left: input.left, right: input.right }

  kill: ->
    return if @dead || @finished
    @physics.kill()
    @dead     = true
    @end_time = @level.scene.time # (time panel)
    @level.listeners.kill_moto(this) if !@ghost
    @level.camera.player_dead(this)

  # Scene::resussitePlayer + setPlayerPosition (checkpoint): the same bike
  # (gravity and forces of the script are kept)
  revive_at: (position, direction) ->
    if @dead
      @dead                 = false
      @physics.dead         = false
      @physics.wheel_detach = false
    @physics.teleport(position, direction)
    @last_input = {}
    @current    = @render_state()
    @previous   = @current

  win: ->
    @finish()
    @level.listeners.trigger_ends(this)

  # The level changes the bike (Game.SetGravity, SetPlayerPosition,
  # AddForceToPlayer)
  @apply_bike_event: (moto, type, args, time) ->
    physics = moto.physics

    switch type
      when 'gravity'
        physics.set_gravity(args[0], args[1])
      when 'position'
        if !moto.dead
          physics.teleport({ x: args[0], y: args[1] }, args[2])
          moto.last_input = {} # (the controller was emptied: the held keys are pressed again)
          moto.current    = moto.render_state()
          moto.previous   = moto.current
      when 'force'
        physics.add_body_force(time, args[0], args[1], args[2], args[3])

  # The hooks of PlayerLocalBiker for the script (SceneOnBikerHooks): a wheel
  # starts or stops touching the level (during the physics in X-Moto), a
  # somersault is done (after the physics, if the rider is alive)
  script_hooks: ->
    scene   = @level.scene
    physics = @physics

    if physics.front_contacts? # (not the bikes that follow a replay)
      for [wheel, contacts] in [[1, physics.front_contacts], [2, physics.rear_contacts]]
        touching = contacts > 0
        if touching != (@wheels_touching?[wheel] ? false)
          @wheels_touching ?= {}
          @wheels_touching[wheel] = touching
          scene.wheel_touches(wheel, touching)

    return if @dead
    @somersaults ?= new SomersaultCounter()
    counterclock = @somersaults.update(physics.state.frame_rot)
    scene.somersault_done(counterclock) if counterclock?

  # The landing of a big jump: a phone vibrates (TouchControls#vibrate). Both
  # wheels in the air at least LANDING_AIR steps, then one touches while the
  # bike falls faster than LANDING_SPEED (4m/s: a fall of ~80cm; measured, a
  # jump of a ramp lands at 5.5m/s, the bumps of the ground under 3m/s)
  landing: ->
    if @dead
      @air_steps = 0
    else if !@on_ground()
      @air_steps  = (@air_steps || 0) + 1
      @fall_speed = -@physics.frame.lvel_y # (the last one before touching)
    else
      @level.touch_controls?.vibrate(VIBRATION_LANDING) if @air_steps >= LANDING_AIR && @fall_speed >= LANDING_SPEED
      @air_steps = 0

  # A wheel touches the level. A watched replay only has the positions of the
  # wheels: a wheel closer to a line than its radius and the precision of the
  # positions (4cm, see AGENTS.md)
  on_ground: ->
    physics = @physics
    return physics.front_contacts > 0 || physics.rear_contacts > 0 if physics.front_contacts?
    radius = Constants.physics.bike_wheel_radius + 0.04
    for wheel in [physics.state.front_wheel, physics.state.rear_wheel]
      return true if @level.collision.collide_circle(wheel.x, wheel.y, radius).length > 0
    false

  # Scene::_UpdateEntities: entities touched by the head, the wheels or the
  # body of the rider (from the state of the last step)
  update_entities: ->
    F     = Math.fround
    state = @physics.state
    p     = @physics.p
    head  = if @physics.dir == 1 then state.head else state.head2

    # bounding box of the bike and its rider (+ 0.5m): the entities of the
    # cells of the grid around it
    margin = F(0.5)
    xs     = [F(F(head.x - p.rider_head_size) - margin), F(F(state.front_wheel.x - p.bike_wheel_radius) - margin), F(F(state.rear_wheel.x - p.bike_wheel_radius) - margin)]
    ys     = [F(F(head.y - p.rider_head_size) - margin), F(F(state.front_wheel.y - p.bike_wheel_radius) - margin), F(F(state.rear_wheel.y - p.bike_wheel_radius) - margin)]
    xs2    = [F(F(head.x + p.rider_head_size) + margin), F(F(state.front_wheel.x + p.bike_wheel_radius) + margin), F(F(state.rear_wheel.x + p.bike_wheel_radius) + margin)]
    ys2    = [F(F(head.y + p.rider_head_size) + margin), F(F(state.front_wheel.y + p.bike_wheel_radius) + margin), F(F(state.rear_wheel.y + p.bike_wheel_radius) + margin)]

    suffix = if @physics.dir == 1 then '' else '2'
    body   = (state["#{name}#{suffix}"] for name in ['foot', 'knee', 'lower_body', 'shoulder', 'elbow', 'hand'])

    # (even of size 0: X-Moto touches them, ex. flowers with r="0.0")
    for entity in @level.entities.near(Math.min(xs...), Math.min(ys...), Math.max(xs2...), Math.max(ys2...))
      position = entity.position
      r        = entity.size.r

      touch = Moto.circle_touch_circle(position, r, head, p.rider_head_size) ||
              Moto.circle_touch_circle(position, r, state.front_wheel, p.bike_wheel_radius) ||
              Moto.circle_touch_circle(position, r, state.rear_wheel,  p.bike_wheel_radius) ||
              @touch_body_except_head(entity, body)

      # Biker::setTouching: an entity stays touched until the bike is around
      # it again without touching it (ex. a flower touched before a
      # teleportation: the last strawberry wins, Scene::_KillEntity)
      index = @touching.indexOf(entity)
      if touch && index == -1
        @touching.push(entity)
        @level.scene.touch_entity(this, entity)
      else if !touch && index != -1
        @touching.splice(index, 1)

  # Scene::touchEntityBodyExceptHead
  touch_body_except_head: (entity, points) ->
    for i in [0...points.length - 1]
      a = points[i]
      b = points[i + 1]
      hits = CollisionSystem.intersect_line_circle(Math.fround(entity.position.x), Math.fround(entity.position.y), Math.fround(entity.size.r), a.x, a.y, b.x, b.y)
      return true if hits.length > 0

    false

  @circle_touch_circle: (c1, r1, c2, r2) ->
    F  = Math.fround
    dx = F(F(c2.x) - F(c1.x))
    dy = F(F(c2.y) - F(c1.y))
    r  = F(F(r1) + F(r2))
    F(F(dx * dx) + F(dy * dy)) <= F(r * r)

  # The end of the level is reached (or the end of the replay of a ghost):
  # the bike doesn't move anymore
  finish: ->
    @end_time = @level.scene.time if !@finished # (time panel)
    @finished = true

  sound_options: ->
    position = @physics.state.center

    return {
      filters: [@level.sounds.stereo_filter(position)]
      volume:  @level.sounds.volume(position)
    }

  # Angular velocity of the engine wheel (rad/s, positive forward)
  engine_speed: ->
    if @physics.dir == 1 then -@physics.rear_wheel.avel else @physics.front_wheel.avel

  # Velocity of the frame, in meters per second of the real time
  velocity: ->
    return { x: 0, y: 0 } if @finished
    factor = Constants.physics.simulation_speed_factor
    { x: @physics.frame.lvel_x * factor, y: @physics.frame.lvel_y * factor }

  # Knee of the rider (the camera follows it after a death), between the last 2 steps or not
  knee_position: (interpolated = false) ->
    b = @current.rider.knee
    return { x: b.x, y: b.y } if !interpolated
    alpha = @level.physics.alpha ? 1
    a     = @previous.rider.knee
    { x: a.x + (b.x - a.x) * alpha, y: a.y + (b.y - a.y) * alpha }

  # Center of the frame, between the last 2 steps (like the drawing)
  position: ->
    alpha = @level.physics.alpha ? 1
    a     = @previous.center
    b     = @current.center
    { x: a.x + (b.x - a.x) * alpha, y: a.y + (b.y - a.y) * alpha }

  # RENDERING

  init_graphics: ->
    container = @level.layers.static_level
    textures  = {}
    for part, names of Constants.textures
      textures[part] = PIXI.Texture.from(@assets.get_url(if @ghost then names.ghost else names.player))

    # from back to front, like GameRenderer::_RenderBike
    @front_wheel_quad = new TexturedQuad(textures.wheel, container, 'front_wheel')
    @rear_wheel_quad  = new TexturedQuad(textures.wheel, container, 'rear_wheel')
    @rear_quad        = new TexturedQuad(textures.rear,  container, 'swing_arm')
    @front_quad       = new TexturedQuad(textures.front, container, 'fork')
    @body_quad        = new TexturedQuad(textures.body,  container, 'body')

    @quads = [@front_wheel_quad, @rear_wheel_quad, @rear_quad, @front_quad, @body_quad]

    @rider.init_graphics(textures, container)

  # Points needed to draw the bike and the rider, from the physics state
  render_state: ->
    s      = @physics.state
    suffix = if @physics.dir == 1 then '' else '2'

    rider = {}
    for name in ['foot', 'knee', 'lower_body', 'shoulder', 'elbow', 'hand', 'head']
      point       = s["#{name}#{suffix}"]
      rider[name] = { x: point.x, y: point.y }

    {
      dir:                @physics.dir
      change_dir_per:     @physics.change_dir_per
      center:             { x: s.center.x,      y: s.center.y      }
      front_wheel:        { x: s.front_wheel.x, y: s.front_wheel.y }
      rear_wheel:         { x: s.rear_wheel.x,  y: s.rear_wheel.y  }
      swing_anchor:       { x: s.swing_anchor.x,  y: s.swing_anchor.y  }
      swing_anchor2:      { x: s.swing_anchor2.x, y: s.swing_anchor2.y }
      front_anchor:       { x: s.front_anchor.x,  y: s.front_anchor.y  }
      front_anchor2:      { x: s.front_anchor2.x, y: s.front_anchor2.y }
      frame_angle:        Math.atan2(s.frame_rot[2],       s.frame_rot[0])
      front_wheel_angle:  Math.atan2(s.front_wheel_rot[2], s.front_wheel_rot[0])
      rear_wheel_angle:   Math.atan2(s.rear_wheel_rot[2],  s.rear_wheel_rot[0])
      render_front:       !@physics.wheel_detach || @ghost # (X-Moto always draws the fork of ghosts)
      rider:              rider
    }

  # State between the last 2 steps of physics (alpha: 0 to 1)
  interpolated_state: (alpha) ->
    a = @previous
    b = @current
    return b if alpha >= 1 || a.dir != b.dir

    lerp       = (u, v) -> u + (v - u) * alpha
    lerp_point = (u, v) -> { x: lerp(u.x, v.x), y: lerp(u.y, v.y) }
    lerp_angle = (u, v) ->
      d = v - u
      d -= 2 * Math.PI while d >  Math.PI
      d += 2 * Math.PI while d < -Math.PI
      u + d * alpha

    rider = {}
    rider[name] = lerp_point(a.rider[name], b.rider[name]) for name of b.rider

    {
      dir:               b.dir
      change_dir_per:    lerp(a.change_dir_per, b.change_dir_per)
      center:            lerp_point(a.center,        b.center)
      front_wheel:       lerp_point(a.front_wheel,   b.front_wheel)
      rear_wheel:        lerp_point(a.rear_wheel,    b.rear_wheel)
      swing_anchor:      lerp_point(a.swing_anchor,  b.swing_anchor)
      swing_anchor2:     lerp_point(a.swing_anchor2, b.swing_anchor2)
      front_anchor:      lerp_point(a.front_anchor,  b.front_anchor)
      front_anchor2:     lerp_point(a.front_anchor2, b.front_anchor2)
      frame_angle:       lerp_angle(a.frame_angle,       b.frame_angle)
      front_wheel_angle: lerp_angle(a.front_wheel_angle, b.front_wheel_angle)
      rear_wheel_angle:  lerp_angle(a.rear_wheel_angle,  b.rear_wheel_angle)
      render_front:      b.render_front
      rider:             rider
    }

  update: ->
    state = @interpolated_state(@level.physics.alpha ? 1)
    @aabb = @compute_aabb(state)

    visible = !Constants.debug_physics && @visible()
    quad.set_visible(visible) for quad in @quads
    @rider.set_visible(visible)

    if visible
      @draw(state)
      @rider.draw(state)

  # GameRenderer::_RenderBike
  draw: (s) ->
    r = Constants.physics.bike_wheel_radius

    # wheels
    front_center = @draw_wheel(@front_wheel_quad, s.front_wheel, s.front_wheel_angle, r)
    rear_center  = @draw_wheel(@rear_wheel_quad,  s.rear_wheel,  s.rear_wheel_angle,  r)

    # swing arm
    if s.dir == 1
      [sv, n] = Moto.axis(s.swing_anchor, rear_center)
      p0 = Moto.add(s.rear_wheel,   n,  0.07, sv, -0.08)
      p1 = Moto.add(s.swing_anchor, n,  0.07, sv,  0)
      p2 = Moto.add(s.swing_anchor, n, -0.07, sv,  0)
      p3 = Moto.add(s.rear_wheel,   n, -0.07, sv, -0.08)
    else
      [sv, n] = Moto.axis(s.swing_anchor2, front_center)
      p0 = Moto.add(s.front_wheel,   n,  0.07, sv, -0.08)
      p1 = Moto.add(s.swing_anchor2, n,  0.07, sv,  0)
      p2 = Moto.add(s.swing_anchor2, n, -0.07, sv,  0)
      p3 = Moto.add(s.front_wheel,   n, -0.07, sv, -0.08)

    [p0, p1, p2, p3] = (@change_dir_position(s, p) for p in [p0, p1, p2, p3])
    @rear_quad.section(p0, p1, p2, p3)

    # front suspension
    if s.dir == 1
      [sv, n] = Moto.axis(s.front_anchor, front_center)
      p0 = Moto.add(s.front_wheel,  n,  0.04, sv, -0.05)
      p1 = Moto.add(s.front_anchor, n,  0.04, sv, -0.35)
      p2 = Moto.add(s.front_anchor, n, -0.04, sv, -0.35)
      p3 = Moto.add(s.front_wheel,  n, -0.04, sv, -0.05)
    else
      [sv, n] = Moto.axis(s.front_anchor2, rear_center)
      p0 = Moto.add(s.rear_wheel,    n,  0.04, sv, -0.05)
      p1 = Moto.add(s.front_anchor2, n,  0.04, sv, -0.35)
      p2 = Moto.add(s.front_anchor2, n, -0.04, sv, -0.35)
      p3 = Moto.add(s.rear_wheel,    n, -0.04, sv, -0.05)

    [p0, p1, p2, p3] = (@change_dir_position(s, p) for p in [p0, p1, p2, p3])
    @front_quad.set_visible(s.render_front)
    @front_quad.section(p3, p0, p1, p2)

    # body (frame)
    cos = Math.cos(s.frame_angle)
    sin = Math.sin(s.frame_angle)
    corner = (x, y) => @change_dir_position(s, { x: s.center.x + x * cos - y * sin, y: s.center.y + x * sin + y * cos })
    p0 = corner(-1.0,  0.5)
    p1 = corner( 1.0,  0.5)
    p2 = corner( 1.0, -0.5)
    p3 = corner(-1.0, -0.5)

    if s.dir == 1
      @body_quad.section(p3, p2, p1, p0)
    else
      @body_quad.section(p2, p3, p0, p1)

  # Draws a wheel, returns the center of its quad
  draw_wheel: (quad, center, angle, r) ->
    cos = Math.cos(angle)
    sin = Math.sin(angle)
    corner = (x, y) -> { x: center.x + x * cos - y * sin, y: center.y + x * sin + y * cos }
    p0 = corner(-r,  r)
    p1 = corner( r,  r)
    p2 = corner( r, -r)
    p3 = corner(-r, -r)
    quad.section(p0, p1, p2, p3)
    center

  # Normalized vector from b to a, and its normal
  @axis: (a, b) ->
    x = a.x - b.x
    y = a.y - b.y
    l = Math.sqrt(x * x + y * y) || 1
    sv = { x: x / l, y: y / l }
    [sv, { x: -sv.y, y: sv.x }]

  # point + n * a + sv * b
  @add: (point, n, a, sv, b) ->
    { x: point.x + n.x * a + sv.x * b, y: point.y + n.y * a + sv.y * b }

  # GameRenderer::calculateChangeDirPosition: mirror around the vertical axis
  # of the frame while the bike changes direction
  change_dir_position: (s, point) ->
    return point if s.change_dir_per >= 1

    c   = s.center
    s1x = -Math.sin(s.frame_angle)
    s1y =  Math.cos(s.frame_angle)
    px  = point.x - c.x
    py  = point.y - c.y
    d   = px * s1x + py * s1y
    s2x = px - s1x * d
    s2y = py - s1y * d
    k   = 2.0 * (s.change_dir_per - 1.0)

    { x: px + s2x * k + c.x, y: py + s2y * k + c.y }

  # estimation of aabb of moto + rider (based on wheels and head)
  compute_aabb: (state) ->
    r      = Constants.physics.bike_wheel_radius + 0.5
    points = [state.front_wheel, state.rear_wheel].concat(point for name, point of state.rider)

    aabb = new AABB()
    aabb.lowerBound.set(Math.min((p.x for p in points)...) - r, Math.min((p.y for p in points)...) - r)
    aabb.upperBound.set(Math.max((p.x for p in points)...) + r, Math.max((p.y for p in points)...) + r)
    aabb

  visible: ->
    AABB.testOverlap(@aabb, @level.camera.aabb)


# SomersaultCounter (src/xmoto/SomersaultCounter.cpp): counts the turns of the
# frame. update returns true (counterclockwise) or false when a somersault is
# done, else undefined
class SomersaultCounter

  PI = Math.fround(3.14159)

  constructor: ->
    @initialized = false
    @last        = 0
    @current     = 0
    @min         = 0
    @max         = 0

  # PlayerLocalBiker::getAngle
  @angle: (frame_rot) ->
    angle = Math.acos(frame_rot[0])
    angle = 2 * PI - angle if frame_rot[2] < 0
    angle

  update: (frame_rot) ->
    angle = SomersaultCounter.angle(frame_rot)
    if !@initialized
      @last        = angle
      @initialized = true
      return undefined

    diff = @last - angle
    # break the circle
    if diff >= PI / 2.0
      diff -= 2.0 * PI
    else if diff <= -PI / 2.0
      diff += 2.0 * PI

    # only if the angle changed enough (else @last stays the same)
    return undefined if diff < 0.05 && diff > -0.05

    @current += diff
    @min   = Math.min(@min, @current)
    @max   = Math.max(@max, @current)
    done   = @max - @min >= 2 * PI
    @min   = @max = @current = 0 if done
    @last  = angle

    # (X-Moto counts it as clockwise, and tells the script it's counterclock)
    if done then diff > 0.0 else undefined
