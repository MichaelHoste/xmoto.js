AABB = planck.AABB

class Moto

  constructor: (level, ghost = false) ->
    @level  = level
    @assets = level.assets
    @world  = level.physics.world
    @mirror = 1                    # 1 = right-oriented, -1 = left-oriented
    @dead   = false
    @ghost  = ghost
    @rider  = new Rider(level, this)

  destroy: ->
    @rider.destroy()

    # physics
    @world.destroyBody(@body)
    @world.destroyBody(@left_wheel)
    @world.destroyBody(@right_wheel)
    @world.destroyBody(@left_axle)
    @world.destroyBody(@right_axle)

    # graphics
    @remove_node(@body_sprite)
    @remove_node(@left_wheel_sprite)
    @remove_node(@right_wheel_sprite)
    @remove_node(@left_axle_sprite)
    @remove_node(@right_axle_sprite)
    @remove_node(@headlight)
    @remove_node(@headlight_glow)
    @remove_node(@taillight)
    @remove_node(@taillight_glow)
    @remove_node(shadow.sprite) for shadow in (@shadows || [])

  load_assets: ->
    parts = [ Constants.body, Constants.left_wheel, Constants.right_wheel,
              Constants.left_axle, Constants.right_axle ]
    for part in parts
      if @ghost
        @assets.moto.push(part.ghost_texture)
      else
        @assets.moto.push(part.texture)

    @rider.load_assets()

  init: ->
    @init_physics()
    @init_graphics()

  init_physics: ->
    @player_start = @level.entities.player_start

    @body         = @create_body()
    @left_wheel   = @create_wheel(Constants.left_wheel)
    @right_wheel  = @create_wheel(Constants.right_wheel)
    @left_axle    = @create_axle(Constants.left_axle)
    @right_axle   = @create_axle(Constants.right_axle)

    @left_revolute_joint  = @create_revolute_joint(@left_axle,  @left_wheel)
    @right_revolute_joint = @create_revolute_joint(@right_axle, @right_wheel)

    @left_prismatic_joint  = @create_prismatic_joint(@left_axle,  Constants.left_suspension)
    @right_prismatic_joint = @create_prismatic_joint(@right_axle, Constants.right_suspension)

    @rider.init_physics()

  init_graphics: ->
    # Body and wheels are centered on their physics body
    sprite_options =
      body:        { width: Constants.body.texture_size.x,     height: Constants.body.texture_size.y     }
      left_wheel:  { width: 2 * Constants.left_wheel.radius,  height: 2 * Constants.left_wheel.radius  }
      right_wheel: { width: 2 * Constants.right_wheel.radius, height: 2 * Constants.right_wheel.radius }
      left_axle:   { anchor_x: 0.0 } # size is computed on each update
      right_axle:  { anchor_x: 0.0 }

    @init_shadows() # under the moto

    # Create and add sprites to the scene
    for part in ['body', 'left_wheel', 'right_wheel', 'left_axle', 'right_axle']
      if @ghost
        asset_name = Constants[part].ghost_texture
      else
        asset_name = Constants[part].texture

      sprite = Render.sprite([@assets.get(asset_name)], sprite_options[part])
      sprite.set_label(part)

      @["#{part}_sprite"] = sprite
      @add_node(sprite)

    @init_headlight() if !@ghost && @level.lighting.headlight_intensity() > 0

    @rider.init_graphics()

    @init_headlight_glow() if @headlight                                                         # | glows over
    @init_taillight() if !@ghost && @level.lighting.enabled() && Constants.lighting.taillight > 0 # / the rider

  # Moto sprites and lights: in the level, inside the thickness of 2.5D blocks
  # (hidden by the blocks in front of them)
  add_node: (node) ->
    node.set_depth_mode('test') if @level.layers.occlusion()
    @level.layers.entity_group(@level.layers.static_level).add(node) # (inside the thickness of 2.5D blocks)

  remove_node: (node) ->
    @level.layers.entity_group(@level.layers.static_level).remove(node) if node

  # Soft shadow under each wheel, lying on the top of the 2.5D ground (it shows
  # when the camera turns) and fading out when the wheel leaves the ground
  SHADOW_DISTANCE = 1.5  # wheel height above the ground where the shadow is gone (units)
  SHADOW_ALPHA    = 0.75

  init_shadows: ->
    return if @ghost || !@level.layers.occlusion()

    @shadows = for wheel in [@left_wheel, @right_wheel]
      sprite = Render.sprite([Render.glow('0, 0, 0')], {
        width:  2.6 * Constants.left_wheel.radius
        height: 0.8 * Constants.extrude.depth # pixels, along the depth
        lit:    false
        flat:   true
      })
      sprite.set_label('shadow')
      @add_node(sprite)
      { sprite: sprite, wheel: wheel }

  update_shadows: (visible) ->
    return unless @shadows

    for shadow in @shadows
      center = @level.physics.position(shadow.wheel)
      radius = Constants.left_wheel.radius
      ground = @ground_below(center, radius + SHADOW_DISTANCE) if visible

      shadow.sprite.set_visible(!!ground)
      continue unless ground

      height = Math.max(0, ground.distance - radius) / SHADOW_DISTANCE
      shadow.sprite.set_position(ground.point.x + ground.normal.x * 0.01, ground.point.y + ground.normal.y * 0.01) # just above the ground
      shadow.sprite.set_rotation(Math.atan2(ground.normal.y, ground.normal.x) - Math.PI / 2)
      shadow.sprite.set_alpha(SHADOW_ALPHA * (1 - height) * (1 - height))

  # Closest ground under a point (straight down): { point, normal, distance, block } or undefined
  ground_below: (from, distance) ->
    ground = undefined
    @world.rayCast(planck.Vec2(from.x, from.y), planck.Vec2(from.x, from.y - distance), (fixture, point, normal, fraction) ->
      return -1 if fixture.isSensor() || fixture.getBody().getUserData()?.name != 'ground'
      ground = { point: { x: point.x, y: point.y }, normal: { x: normal.x, y: normal.y }, distance: fraction * distance, block: fixture.getBody().getUserData().block }
      fraction # keep looking for a closer one
    )
    ground

  # Ground under a wheel: { point, normal, distance, block } or undefined.
  # Its contacts with the ground when it touches it (exact point and slope, even
  # on steep climbs where the ground isn't straight below the wheel), else the
  # ground straight below, up to `gap` units under the wheel.
  wheel_ground: (wheel, radius, gap) ->
    ground = Moto.ground_contact(wheel)
    ground.distance = radius if ground
    ground ? @ground_below(wheel.getPosition(), radius + gap)

  # Where a body touches the ground: { point, normal (ground -> body), block } or undefined
  @ground_contact: (body) ->
    edge = body.getContactList()
    while edge
      contact = edge.contact
      data    = edge.other.getUserData()
      if contact.isTouching() && data?.name == 'ground' && !contact.getFixtureA().isSensor() && !contact.getFixtureB().isSensor()
        manifold = contact.getWorldManifold(null)
        if manifold?.points?.length
          sign  = if contact.getFixtureA().getBody() == body then -1 else 1 # normal: from A to B, we want ground -> body
          point = manifold.points[0]
          return { point: { x: point.x, y: point.y }, normal: { x: sign * manifold.normal.x, y: sign * manifold.normal.y }, block: data.block }
      edge = edge.next
    undefined

  # Slip of a wheel on the ground found by wheel_ground: velocity (m/s) of the
  # bottom of the wheel along the ground, signed in the direction of
  # (-normal.y, normal.x). 0 when the wheel rolls, the wheel surface speed when
  # it spins in place, the moto speed when it's locked and skids.
  wheel_slip: (wheel, ground) ->
    velocity = wheel.getLinearVelocityFromWorldPoint(planck.Vec2(ground.point.x, ground.point.y))
    velocity.x * -ground.normal.y + velocity.y * ground.normal.x

  # How much a driven wheel spins in place, from 0 (it grips) to 1 (wheelspin):
  # the share of its rim speed lost in slip, from SPIN_SHARE[0] to SPIN_SHARE[1],
  # full only above SPIN_SLIP m/s of slip. Measured under full throttle: 70-100%
  # when accelerating below 10 m/s, 15-45% at 10-15 m/s, 10-30% beyond, 100%
  # when stuck against a wall.
  SPIN_SHARE = [0.3, 0.9]
  SPIN_SLIP  = 8.0

  wheel_spin: (wheel, radius, ground) ->
    slip  = Math.abs(@wheel_slip(wheel, ground))
    rim   = Math.abs(wheel.getAngularVelocity()) * radius
    share = slip / Math.max(rim, 0.5)
    k     = Math.max(0, Math.min(1, (share - SPIN_SHARE[0]) / (SPIN_SHARE[1] - SPIN_SHARE[0])))
    k * k * (3 - 2 * k) * Math.min(1, slip / SPIN_SLIP) # smoothstep

  # Spot light at the front of the moto, lighting the ground ahead
  init_headlight: ->
    # High enough in front of the level plane for its light to hit the ground
    # (a light close to the plane would only graze it)
    distance   = @level.camera.view_distance()
    @headlight = Render.spot_light(
      height:   distance * 0.3       # pixels in front of the level plane
      reach:    { x: 5.0, y: -1.5 }  # point lit on the plane
      range:    distance * 1.2       # fades out before the far parallax layers
      angle:    28
      penumbra: 0.9
      color:    0xFFF2D0
    )
    @headlight.set_label('headlight')
    @add_node(@headlight)

  # Small, discreet warm glow on the headlight (additive: a darker color = a softer glow)
  init_headlight_glow: ->
    @headlight_glow = Render.sprite([Render.glow('120, 110, 90')], { width: 0.2, height: 0.2, blend: 'add', lit: false })
    @headlight_glow.set_label('headlight glow')
    @add_node(@headlight_glow)

  # Small red light at the rear of the moto: a glow (always) and a red light on
  # its surroundings (lit rendering)
  # Blinks when the rider crashes, then turns off
  TAILLIGHT_BLINKS      = 4    # number of blinks
  TAILLIGHT_BLINK_STEPS = 18   # physics steps per half blink (100 steps/s)

  init_taillight: ->
    # Small and a bit stretched, behind the moto: like a light trail
    @taillight_glow = Render.sprite([Render.glow('255, 20, 10')], { width: 0.5, height: 0.32, blend: 'add', lit: false })
    @taillight_glow.set_label('taillight glow')
    @add_node(@taillight_glow)

    if @level.lighting.headlight_intensity() > 0 # same light as the headlight (strong in dark levels)
      @taillight = Render.point_light(
        height: 25                                  # pixels in front of the level plane
        range:  @level.camera.view_distance() * 0.25
        color:  0xFF2010
      )
      @taillight.set_label('taillight')
      @add_node(@taillight)

  move: (input = @level.input) ->
    moto_acceleration = Constants.moto_acceleration
    biker_force       = Constants.biker_force

    if not @dead
      # Accelerate
      if input.up
        @left_wheel.applyTorque(- @mirror * moto_acceleration)

      # Brakes
      if input.down
        # block wheels
        @right_wheel.setAngularVelocity(0)
        @left_wheel.setAngularVelocity(0)

      # Back wheeling
      if (input.left && @mirror == 1) || (input.right && @mirror == -1)
        @wheeling(biker_force)

      # Front wheeling
      if (input.right && @mirror == 1) || (input.left && @mirror == -1)
        biker_force = -biker_force * 0.8 # a bit less force for front wheeling
        @wheeling(biker_force)

      if input.space
        @flip()

    if !input.up && !input.down
      # Engine brake
      v = @left_wheel.getAngularVelocity()
      @left_wheel.applyTorque(if Math.abs(v) >= 0.2 then -v/10 else 0)

      # Friction on right wheel
      v = @right_wheel.getAngularVelocity()
      @right_wheel.applyTorque(if Math.abs(v) >= 0.2 then -v/100 else 0)

    # Left wheel suspension
    back_force = Constants.left_suspension.back_force
    rigidity   = Constants.left_suspension.rigidity
    @left_prismatic_joint.setMaxMotorForce(rigidity+Math.abs(rigidity*100*Math.pow(@left_prismatic_joint.getJointTranslation(), 2)))
    @left_prismatic_joint.setMotorSpeed(-back_force*@left_prismatic_joint.getJointTranslation())

    # Right wheel suspension
    back_force = Constants.right_suspension.back_force
    rigidity   = Constants.right_suspension.rigidity
    @right_prismatic_joint.setMaxMotorForce(rigidity+Math.abs(rigidity*100*Math.pow(@right_prismatic_joint.getJointTranslation(), 2)))
    @right_prismatic_joint.setMotorSpeed(-back_force*@right_prismatic_joint.getJointTranslation())

    # Drag (air resistance)
    air_density        = Constants.air_density
    object_penetration = 0.025
    squared_speed      = Math.pow(@body.getLinearVelocity().x, 2)
    drag_force         = air_density * squared_speed * object_penetration
    @body.setLinearDamping(drag_force)

    # Limitation of wheel rotation speed (and by extension, of moto)
    if @right_wheel.getAngularVelocity() > Constants.max_moto_speed
      @right_wheel.setAngularVelocity(Constants.max_moto_speed)
    else if @right_wheel.getAngularVelocity() < -Constants.max_moto_speed
      @right_wheel.setAngularVelocity(-Constants.max_moto_speed)

    if @left_wheel.getAngularVelocity() > Constants.max_moto_speed
      @left_wheel.setAngularVelocity(Constants.max_moto_speed)
    else if @left_wheel.getAngularVelocity() < -Constants.max_moto_speed
      @left_wheel.setAngularVelocity(-Constants.max_moto_speed)

  # The rider is dead (see Listeners.kill_moto), hitting the ground at `impact`
  # (see Listeners.impact) or not (ex. wreckers). The frame of the moto slides
  # like metal on the ground and, rarely, on a fast crash, a wheel or both come
  # off (see break_apart).
  ONE_WHEEL   = { speed: 12.0, chance: 0.2 } # m/s of the moto when the rider dies (43 km/h): 20% chance to lose a wheel
  TWO_WHEELS  = { share: 0.9,  chance: 0.1 } # 90% of the max speed of the moto (79 km/h): 10% chance to lose both
  WHEEL_POP   = [1.0, 3.0] # m/s given to a wheel coming off (up, and to a random side)
  WRECK       = { friction: 0.35, restitution: 0.1 } # frame of the crashed moto: metal sliding on the ground
                                                     # (with its own values, it vaulted high when it hit the ground spinning)
  DEBRIS_COLORS = [ # pieces flying off: the fairing (red, white) and the frame (black, grey)
    { r: 0.85, g: 0.12, b: 0.1 }, { r: 0.85, g: 0.12, b: 0.1 }, { r: 0.95, g: 0.95, b: 0.95 }
    { r: 0.12, g: 0.12, b: 0.12 }, { r: 0.6, g: 0.6, b: 0.65 }
  ]

  crash: (impact) ->
    @rider.go_limp()
    return if @ghost

    @level.particles.burst(impact) if impact

    velocity  = @body.getLinearVelocity()
    speed     = Math.hypot(velocity.x, velocity.y)
    max_speed = Constants.max_moto_speed * Constants.left_wheel.radius # (wheels at their max rotation speed)
    wheels    =
      if speed >= TWO_WHEELS.share * max_speed && Math.random() < TWO_WHEELS.chance then ['left', 'right']
      else if speed >= ONE_WHEEL.speed && Math.random() < ONE_WHEEL.chance then [if Math.random() < 0.5 then 'left' else 'right']
      else []

    # (the world is locked during a contact callback, see Rider.go_limp)
    @world.queueUpdate =>
      @wreck()
      @break_apart(wheels) if wheels.length

  wreck: ->
    for part in [@body, @left_axle, @right_axle]
      fixture = part.getFixtureList()
      fixture.setFriction(WRECK.friction)
      fixture.setRestitution(WRECK.restitution)
      edge = part.getContactList()
      while edge # (contacts already there keep the values they had when they were created)
        edge.contact.resetFriction()
        edge.contact.resetRestitution()
        edge = edge.next

  # Wheels (sides) come off their axles, keeping their speed and spin (they
  # bounce and roll away), and pieces of the moto fly (see Dirt.debris)
  break_apart: (sides) ->
    for side in sides
      joint  = @["#{side}_revolute_joint"]
      anchor = joint.getLocalAnchorA()
      @["#{side}_wheel_anchor"]  = { x: anchor.x, y: anchor.y } # where the wheel was on its axle (see wheel_center)
      @["#{side}_revolute_joint"] = null
      @world.destroyJoint(joint)

      wheel    = @["#{side}_wheel"]
      velocity = wheel.getLinearVelocity()
      pop      = WHEEL_POP[0] + Math.random() * (WHEEL_POP[1] - WHEEL_POP[0])
      wheel.setLinearVelocity(planck.Vec2(velocity.x + (Math.random() * 2 - 1) * pop, velocity.y + pop))

    @level.dirt.debris(@body, DEBRIS_COLORS)

  # Center of a wheel to draw its axle: where it was on the axle once it came off (see break_apart)
  wheel_center: (side) ->
    return @level.physics.position(@["#{side}_wheel"]) if @["#{side}_revolute_joint"]

    axle = @["#{side}_axle"]
    Math2D.rotate_point(@["#{side}_wheel_anchor"], @level.physics.angle(axle), @level.physics.position(axle))

  wheeling: (force) ->
    moto_angle = @mirror * @body.getAngle()

    @body.applyTorque(@mirror * force * 0.50)

    force_torso   = Math2D.rotate_point({x: @mirror * (-force), y: 0}, moto_angle, {x: 0, y: 0})
    force_torso.y = @mirror * force_torso.y
    @rider.torso.applyForce(force_torso, @rider.torso.getWorldCenter())

    force_leg   = Math2D.rotate_point({x: @mirror * force, y: 0}, moto_angle, {x: 0, y: 0})
    force_leg.y = @mirror * force_leg.y
    @rider.lower_leg.applyForce(force_leg, @rider.lower_leg.getWorldCenter())

  flip: ->
    if !@dead
      MotoFlipService.run(this)

  sound_options: ->
    position = @rider.torso.getPosition()

    return {
      pan:    @level.sounds.pan(position)
      volume: @level.sounds.volume(position)
    }

  create_body: ->
    position =
      x: @player_start.x + @mirror * Constants.body.position.x
      y: @player_start.y +           Constants.body.position.y

    vertices = Constants.body.vertices.map((vertex) => { x: @mirror * vertex.x, y: vertex.y })

    user_data =
      name: 'moto'
      type: if @ghost then 'ghost' else 'player'
      moto: this

    @level.physics.create_polygon(vertices, position, 0, 'dynamic', user_data, {
      density:            Constants.body.density
      restitution:        Constants.body.restitution
      friction:           Constants.body.friction
      is_sensor:          !Constants.body.collisions
      filter_group_index: -1 # parts of moto/rider don't collide with themselves
    })

  create_wheel: (part_constants) ->
    position =
      x: @player_start.x + @mirror * part_constants.position.x
      y: @player_start.y +           part_constants.position.y

    user_data =
      name: 'moto'
      type: if @ghost then 'ghost' else 'player'
      moto: this

    @level.physics.create_circle(part_constants.radius, position, 0, 'dynamic', user_data, {
      density:            part_constants.density
      restitution:        part_constants.restitution
      friction:           part_constants.friction
      is_sensor:          !part_constants.collisions
      filter_group_index: -1 # parts of moto/rider don't collide with themselves
    })

  create_axle: (part_constants) ->
    position =
      x: @player_start.x + @mirror * part_constants.position.x
      y: @player_start.y +           part_constants.position.y

    vertices = part_constants.vertices.map((vertex) => { x: @mirror * vertex.x, y: vertex.y })

    user_data =
      name: 'moto'
      type: if @ghost then 'ghost' else 'player'
      moto: this

    @level.physics.create_polygon(vertices, position, 0, 'dynamic', user_data, {
      density:            part_constants.density
      restitution:        part_constants.restitution
      friction:           part_constants.friction
      is_sensor:          !part_constants.collisions
      filter_group_index: -1 # parts of moto/rider don't collide with themselves
    })

  create_revolute_joint: (axle, wheel) ->
    # TODO? https://piqnt.com/planck.js/docs/api/interfaces/RevoluteJointOpt.html#interface-revolutejointopt
    opts = {}
      #maxMotorTorque: 10 # The maximum motor torque used to achieve the desired motor speed
      #motorSpeed:      0 # The desired motor speed. Usually in radians per second.
      #enableMotor: true  # A flag to enable the joint motor.

    joint = new planck.RevoluteJoint(opts, axle, wheel, wheel.getWorldCenter())

    @world.createJoint(joint)

  create_prismatic_joint: (axle, part_constants) ->
    angle = part_constants.angle

    axis  =
      x: @mirror * angle.x
      y: angle.y

    opts =
      enableLimit:      true
      lowerTranslation: part_constants.lower_translation
      upperTranslation: part_constants.upper_translation
      enableMotor:      true
      collideConnected: false

    joint = new planck.PrismaticJoint(opts, @body, axle, axle.getWorldCenter(), axis)

    @world.createJoint(joint)

  update: ->
    @aabb = @compute_aabb()

    if !Constants.debug_physics
      visible = @visible()

      @update_wheel(     @left_wheel,  Constants.left_wheel,  visible)
      @update_wheel(     @right_wheel, Constants.right_wheel, visible)
      @update_left_axle( @left_axle,   Constants.left_axle,   visible)
      @update_right_axle(@right_axle,  Constants.right_axle,  visible)
      @update_body(      @body,        Constants.body,        visible)
      @update_shadows(visible)

      @rider.update(visible)

  update_wheel: (part, part_constants, visible) ->
    if part_constants.position.x < 0
      wheel_sprite = @left_wheel_sprite
    else
      wheel_sprite = @right_wheel_sprite

    wheel_sprite.set_visible(visible)

    if visible
      position = @level.physics.position(part)

      wheel_sprite.set_position(position.x, position.y)
      wheel_sprite.set_rotation(@level.physics.angle(part))
      wheel_sprite.set_mirror(@mirror)

  update_body: (part, part_constants, visible) ->
    @body_sprite.set_visible(visible)

    position = @level.physics.position(part)
    angle    = @level.physics.angle(part)

    if visible
      @body_sprite.set_position(position.x, position.y)
      @body_sprite.set_rotation(angle)
      @body_sprite.set_mirror(@mirror)

    if @headlight
      light = Math2D.rotate_point({ x: 0.55 * @mirror, y: 0.15 }, angle, position) # front of the body

      @headlight.set_position(light.x, light.y)
      @headlight.set_rotation(angle)
      @headlight.set_mirror(@mirror)
      @headlight.set_intensity(if @dead then 0 else @level.lighting.headlight_intensity())

      glow = Math2D.rotate_point({ x: 0.56 * @mirror, y: 0.2 }, angle, position) # headlight on the front plate
      @headlight_glow.set_position(glow.x, glow.y)
      @headlight_glow.set_visible(visible && !@dead)

    if @taillight_glow
      rear    = Math2D.rotate_point({ x: -0.88 * @mirror, y: 0.1 }, angle, position) # just behind the rear of the body
      shining = @taillight_on()

      @taillight_glow.set_position(rear.x, rear.y)
      @taillight_glow.set_rotation(angle)
      @taillight_glow.set_visible(visible && shining)

      if @taillight
        @taillight.set_position(rear.x, rear.y)
        @taillight.set_intensity(if shining then 0.6 * Constants.lighting.taillight * @level.lighting.headlight_intensity() else 0)

  # On while riding; after a crash it blinks TAILLIGHT_BLINKS times, then stays off
  # (timed with physics steps)
  taillight_on: ->
    return true unless @dead

    @death_step ?= @level.physics.steps
    half_blinks  = Math.floor((@level.physics.steps - @death_step) / TAILLIGHT_BLINK_STEPS)
    half_blinks < 2 * TAILLIGHT_BLINKS && half_blinks % 2 == 1

  update_left_axle: (part, part_constants, visible) ->
    axle_thickness = 0.09

    wheel_position = @wheel_center('left')
    wheel_position =
      x: wheel_position.x - @mirror * axle_thickness/2.0
      y: wheel_position.y - 0.025

    # Position relative to center of body
    axle_position =
      x: -0.17 * @mirror
      y: -0.30

    texture = if @ghost then part_constants.ghost_texture else part_constants.texture
    @update_axle_common(wheel_position, axle_position, axle_thickness, texture, 'left', visible)

  update_right_axle: (part, part_constants, visible) ->
    axle_thickness = 0.07

    wheel_position = @wheel_center('right')
    wheel_position =
      x: wheel_position.x + @mirror * axle_thickness/2.0 - @mirror * 0.03
      y: wheel_position.y - 0.045

    # Position relative to center of body
    axle_position =
      x: 0.52 * @mirror
      y: 0.025

    texture = if @ghost then part_constants.ghost_texture else part_constants.texture
    @update_axle_common(wheel_position, axle_position, axle_thickness, texture, 'right', visible)

  update_axle_common: (wheel_position, axle_position, axle_thickness, texture, side, visible) ->
    axle_sprite = @["#{side}_axle_sprite"]
    axle_sprite.set_visible(visible)

    if visible
      body_position = @level.physics.position(@body)
      body_angle    = @level.physics.angle(@body)

      # Adjusted position depending of rotation of body
      axle_adjusted_position = Math2D.rotate_point(axle_position, body_angle, body_position)

      # Distance
      distance = Math2D.distance_between_points(wheel_position, axle_adjusted_position)

      # Angle
      angle = Math2D.angle_between_points(axle_adjusted_position, wheel_position) + @mirror * Math.PI/2

      axle_sprite.set_mirror(@mirror)
      axle_sprite.set_size(distance, axle_thickness)
      axle_sprite.set_position(wheel_position.x, wheel_position.y)
      axle_sprite.set_rotation(angle)

  # estimation of aabb of moto + rider (based on wheels and head)
  compute_aabb: ->
    # lower position of wheels or head (in case or looping)
    lower1 = @left_wheel.getFixtureList().getAABB(0).lowerBound
    lower2 = @right_wheel.getFixtureList().getAABB(0).lowerBound
    lower3 = @rider.head.getFixtureList().getAABB(0).lowerBound

    # upper position of wheels or head (in case or looping)
    upper1 = @left_wheel.getFixtureList().getAABB(0).upperBound
    upper2 = @right_wheel.getFixtureList().getAABB(0).upperBound
    upper3 = @rider.head.getFixtureList().getAABB(0).upperBound

    aabb = new AABB()
    aabb.lowerBound.set(Math.min(lower1.x, lower2.x, lower3.x), Math.min(lower1.y, lower2.y, lower3.y))
    aabb.upperBound.set(Math.max(upper1.x, upper2.x, upper3.x), Math.max(upper1.y, upper2.y, upper3.y))

    return aabb

  visible: ->
    @level.renderer.sees(@level.layers.entity_group(@level.layers.static_level), @aabb) # (seen by the camera of this frame, at its depth)
