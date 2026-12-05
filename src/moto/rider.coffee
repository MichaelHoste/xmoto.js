class Rider

  constructor: (level, moto) ->
    @level  = level
    @assets = level.assets
    @world  = level.physics.world
    @moto   = moto
    @mirror = moto.mirror
    @ghost  = moto.ghost

  destroy: ->
    @world.destroyBody(@head)
    @world.destroyBody(@torso)
    @world.destroyBody(@lower_leg)
    @world.destroyBody(@upper_leg)
    @world.destroyBody(@lower_arm)
    @world.destroyBody(@upper_arm)

    for part in ['torso', 'lower_leg', 'upper_leg', 'lower_arm', 'upper_arm']
      @moto.remove_node(@["#{part}_sprite"])

  load_assets: ->
    parts = [ Constants.torso, Constants.upper_leg, Constants.lower_leg,
              Constants.upper_arm, Constants.lower_arm ]
    for part in parts
      if @ghost
        @assets.moto.push(part.ghost_texture)
      else
        @assets.moto.push(part.texture)

  init_physics: ->
    @player_start = @level.entities.player_start

    @head      = @create_head()
    @torso     = @create_part(Constants.torso,     'torso')
    @lower_leg = @create_part(Constants.lower_leg, 'lower_leg')
    @upper_leg = @create_part(Constants.upper_leg, 'upper_leg')
    @lower_arm = @create_part(Constants.lower_arm, 'lower_arm')
    @upper_arm = @create_part(Constants.upper_arm, 'upper_arm')

    @neck_joint     = @create_neck_joint()
    @ankle_joint    = @create_joint(Constants.ankle,    @lower_leg, @moto.body)
    @wrist_joint    = @create_joint(Constants.wrist,    @lower_arm, @moto.body)
    @knee_joint     = @create_joint(Constants.knee,     @lower_leg, @upper_leg)
    @elbow_joint    = @create_joint(Constants.elbow,    @upper_arm, @lower_arm)
    @shoulder_joint = @create_joint(Constants.shoulder, @upper_arm, @torso, true)
    @hip_joint      = @create_joint(Constants.hip,      @upper_leg, @torso, true)

  init_graphics: ->
    for part in ['torso', 'upper_leg', 'lower_leg', 'upper_arm', 'lower_arm']
      if @ghost
        asset_name = Constants[part].ghost_texture
      else
        asset_name = Constants[part].texture

      sprite = Render.sprite([@assets.get(asset_name)], {
        width:  Constants[part].texture_size.x
        height: Constants[part].texture_size.y
      })
      sprite.set_label(part)

      @["#{part}_sprite"] = sprite
      @moto.add_node(sprite)

  position: ->
    @moto.body.getPosition()
  eject: ->
    if !@moto.dead
      @level.listeners.kill_moto(@moto)

      force_vector            = { x: 200.0, y: 0 }
      eject_angle             = @moto.body.getAngle() + Math.PI/4.0 # 45 degrees
      adjusted_force_vector   = Math2D.rotate_point(force_vector, eject_angle, { x: 0, y: 0 })
      adjusted_force_vector.x *= @mirror

      Sounds.play('WilhelmScream', @moto.sound_options())

      @torso.applyForce(adjusted_force_vector, @torso.getWorldCenter())

  # Ragdoll after a crash: the rider lets go of the moto, and the joints get
  # the range of a real body (they keep the narrow range of the riding pose
  # while riding: with it, the dead rider stayed stiff in that pose), with a
  # little friction so the limbs flop and settle instead of swinging freely.
  # Degrees from the riding pose, + bends the joint (moto facing right)
  LIMP_RANGES =
    knee:     [-95,  40] # straight leg <-> heel against the thigh
    hip:      [-80,  60] # body straight <-> knee against the chest
    elbow:    [-50, 100] # straight arm <-> hand on the shoulder
    shoulder: [-60, 160] # arm behind the back <-> raised above the head
  LIMP_FRICTION = 0.02 # N·m
  LIMP_BOUNCE   = 0.9  # restitution of the feet after the crash (like the other parts, see Constants)

  go_limp: ->
    for name, [min, max] of LIMP_RANGES
      joint          = @["#{name}_joint"]
      [lower, upper] = if @mirror == 1 then [min, max] else [-max, -min]
      joint.setLimits(lower * Math.PI / 180, upper * Math.PI / 180)
      joint.enableLimit(true)
      joint.enableMotor(true)
      joint.setMotorSpeed(0)
      joint.setMaxMotorTorque(LIMP_FRICTION)

    # Called from the 'begin-contact' listener while the world is mid-step
    # (locked), where world.destroyJoint() silently no-ops
    @world.queueUpdate =>
      feet = @lower_leg.getFixtureList()
      feet.setRestitution(LIMP_BOUNCE)
      edge = @lower_leg.getContactList()
      while edge # (contacts already there keep the values they had when they were created)
        edge.contact.resetRestitution()
        edge = edge.next

      @world.destroyJoint(@ankle_joint)
      @world.destroyJoint(@wrist_joint)

  create_head: ->
    position =
      x: @player_start.x + @mirror * Constants.head.position.x
      y: @player_start.y +           Constants.head.position.y

    user_data =
      name:  'rider'
      type:  if @ghost then 'ghost' else 'player'
      part:  'head'
      rider: this

    @level.physics.create_circle(Constants.head.radius, position, 0, 'dynamic', user_data, {
      density:            Constants.head.density
      restitution:        Constants.head.restitution
      friction:           Constants.head.friction
      is_sensor:          !Constants.head.collisions
      filter_group_index: -1 # parts of moto/rider don't collide with themselves
    })

  create_part: (part_constants, name) ->
    position =
      x: @player_start.x + @mirror * part_constants.position.x
      y: @player_start.y +           part_constants.position.y

    angle    = @mirror * part_constants.angle
    vertices = part_constants.vertices.map((vertex) => { x: @mirror * vertex.x, y: vertex.y })

    user_data =
      name:  'rider'
      type:  if @ghost then 'ghost' else 'player'
      part:  name
      rider: this

    @level.physics.create_polygon(vertices, position, angle, 'dynamic', user_data, {
      density:            part_constants.density
      restitution:        part_constants.restitution
      friction:           part_constants.friction
      is_sensor:          !part_constants.collisions
      filter_group_index: -1 # parts of moto/rider don't collide with themselves
    })

  create_neck_joint: ->
    position = @head.getWorldCenter()

    axe =
      x: position.x
      y: position.y

    opts = {}

    joint = new planck.RevoluteJoint(opts, @head, @torso, axe)

    @world.createJoint(joint)

  create_joint: (joint_constants, part1, part2, invert_joint=false) ->
    position = part1.getWorldCenter()

    axe =
      x: position.x + @mirror * joint_constants.axe_position.x
      y: position.y +           joint_constants.axe_position.y

    opts =
      enableLimit: true
      lowerAngle:  if @mirror == 1 then -Math.PI/15  else -Math.PI/108
      upperAngle:  if @mirror == 1 then  Math.PI/108 else  Math.PI/15

    if invert_joint
      joint = new planck.RevoluteJoint(opts, part2, part1, axe)
    else
      joint = new planck.RevoluteJoint(opts, part1, part2, axe)

    @world.createJoint(joint)

  update: (visible) ->
    if !Constants.debug_physics
      @update_part(@torso,     'torso',     visible)
      @update_part(@upper_leg, 'upper_leg', visible)
      @update_part(@lower_leg, 'lower_leg', visible)
      @update_part(@upper_arm, 'upper_arm', visible)
      @update_part(@lower_arm, 'lower_arm', visible)

  update_part: (part, name, visible) ->
    sprite = @["#{name}_sprite"]
    sprite.set_visible(visible)

    if visible
      position = @level.physics.position(part)

      sprite.set_position(position.x, position.y)
      sprite.set_rotation(@level.physics.angle(part))
      sprite.set_mirror(@mirror)
