# Physics of the bike and its rider, ported from the original X-Moto
# (src/xmscene/BikePlayer.cpp, PlayerLocalBiker), with the same values
# (bin/Physics/original.xml, see Constants.physics).
#
#  * The bike is 3 bodies: a frame and 2 wheels, held together by springs
#    (no joints): the suspensions pull each wheel to its place on the frame.
#  * Only the wheels touch the level (CollisionSystem).
#  * The rider is 2 ragdolls (one for each direction) pulled to the footpeg
#    and to the handlebar by springs. The rider doesn't push the bike: he is
#    only drawn, and his head kills him when it touches the level. When he
#    dies, the springs are released and his joints touch the level.
#  * The world runs at 60% of the real time (simulation_speed_factor).
#
# X-Moto computes a lot of these values with 32-bit floats: Math.fround (F)
# keeps the same results, so that it behaves like the original game.

F = Math.fround

class BikePhysics

  STILL_EPS    = 0.02 # the bike sleeps when it doesn't move for STILL_FRAMES steps
  STILL_FRAMES = 20
  MEMBER_RAY   = F(0.1) # radius of the joints of the dead rider
  DETACH_GRIP  = F(0.8) # grip of the joints of the dead rider

  BODIES = [
    'frame', 'rear_wheel', 'front_wheel',
    'torso', 'lower_leg', 'upper_leg', 'lower_arm', 'upper_arm', 'foot_anchor', 'hand_anchor',
    'torso2', 'lower_leg2', 'upper_leg2', 'lower_arm2', 'upper_arm2', 'foot_anchor2', 'hand_anchor2'
  ]

  # position: point on the ground between the wheels (player start)
  # direction: 1 = right, -1 = left
  constructor: (collision, position, direction = 1, settings = Constants.physics) ->
    @collision  = collision
    @p          = BikePhysics.float_settings(settings)
    @controller = new BikeController()
    @anchors    = BikePhysics.anchors(@p)

    @dead                 = false
    @head_touched         = false # set during a step: the rider dies at the end of the step
    @wheel_detach         = false
    @body_detach          = false
    @change_dir_per       = 1.0   # animation of the direction change (0 to 1)
    @still_frames         = 0
    @attitude_con         = 0
    @next_attitude_con    = F(-1000)
    @last_attitude_dir    = 0
    @first_physics_update = true
    @clear_dynamic_touched = false # a dynamic block was touched during the last step
    @wheel_spin           = false
    @front_contacts       = 0 # number of contacts of the wheels with the level
    @rear_contacts        = 0
    @engine_rpm           = @p.engine_rpm_min
    @squeek               = 0 # how fast the suspensions move (0 to 1), for the sounds
    @gravity              = { x: 0, y: -@p.world_gravity } # can be changed by the level (Game.SetGravity)
    @external_forces      = [] # Game.AddForceToPlayer

    @init_physics()
    @init_to_position(position, direction)

  # Settings in 32-bit floats, like X-Moto's PhysicsSettings
  @float_settings: (settings) ->
    p = {}
    p[key] = F(value) for key, value of settings
    p

  # BikeAnchors::update: positions relative to the center of the frame
  @anchors: (p) ->
    half   = (a, b) -> { x: F(F(a.x + b.x) * F(0.5)), y: F(F(a.y + b.y) * F(0.5)) }
    mirror = (a) -> { x: -a.x, y: a.y }

    elbow     = { x: p.rider_elbow_x,     y: p.rider_elbow_y     }
    hand      = { x: p.rider_hand_x,      y: p.rider_hand_y      }
    shoulder  = { x: p.rider_shoulder_x,  y: p.rider_shoulder_y  }
    lowerbody = { x: p.rider_lowerbody_x, y: p.rider_lowerbody_y }
    knee      = { x: p.rider_knee_x,      y: p.rider_knee_y      }
    foot      = { x: p.rider_foot_x,      y: p.rider_foot_y      }

    tp = { x: 0, y: F(-p.mass_elevation) }

    {
      ground: tp
      rear:   { x: F(0 + F(F(-0.5) * p.bike_wheel_base)), y: F(tp.y + p.bike_wheel_radius) }
      front:  { x: F(0 + F(F( 0.5) * p.bike_wheel_base)), y: F(tp.y + p.bike_wheel_radius) }
      ar:     { x:  p.bike_rear_suspension_anchor_x,  y: p.bike_rear_suspension_anchor_y  }
      ar2:    { x: -p.bike_rear_suspension_anchor_x,  y: p.bike_rear_suspension_anchor_y  }
      af:     { x:  p.bike_front_suspension_anchor_x, y: p.bike_front_suspension_anchor_y }
      af2:    { x: -p.bike_front_suspension_anchor_x, y: p.bike_front_suspension_anchor_y }

      lower_arm:  half(elbow, hand),          lower_arm2: half(mirror(elbow), mirror(hand))
      upper_arm:  half(elbow, shoulder),      upper_arm2: half(mirror(elbow), mirror(shoulder))
      lower_leg:  half(foot, knee),           lower_leg2: half(mirror(foot), mirror(knee))
      upper_leg:  half(lowerbody, knee),      upper_leg2: half(mirror(lowerbody), mirror(knee))
      torso:      half(lowerbody, shoulder),  torso2:     half(mirror(lowerbody), mirror(shoulder))
      hand:       hand,                       hand2:      mirror(hand)
      foot:       foot,                       foot2:      mirror(foot)

      joints:
        knee:      knee
        lowerbody: lowerbody
        shoulder:  shoulder
        elbow:     elbow
        foot:      foot
        hand:      hand
    }

  # initPhysics
  init_physics: ->
    seed   = if @world then @world.seed else 0 # (ODE's random generator is global)
    @world = new OdeWorld(@p.world_erp, @p.world_cfm, @p.simulation_step_iterations)
    @world.seed    = seed
    @world.gravity = { x: @gravity.x, y: @gravity.y }
    @contacts = []

  # PlayerLocalBiker::initToPosition: the bike is placed again (Game.SetPlayerPosition, checkpoints)
  teleport: (position, direction) ->
    return if @dead
    @controller.stop_controls() # Biker::clearStates
    @init_physics()
    @still_frames         = 0
    @first_physics_update = true
    @next_attitude_con    = F(-1000)
    @attitude_con         = 0
    @init_to_position(position, direction)

  # Scene::setGravity (the bike wakes up)
  set_gravity: (x, y) ->
    @gravity      = { x: F(x), y: F(y) }
    @still_frames = 0 if !@dead

  # PlayerLocalBiker::addBodyForce: force on the frame from time + start to
  # time + end (end 0: forever), times in hundredths
  add_body_force: (time, x, y, start, end) ->
    @external_forces.push(
      start: time + start
      end:   if end == 0 then 0 else time + end
      x:     F(x)
      y:     F(y)
    )

  # PlayerLocalBiker::determineForceToAdd
  force_to_add: (time) ->
    x = 0
    y = 0
    for force in @external_forces
      if force.start <= time && (force.end >= time || force.end == 0)
        x = F(x + force.x)
        y = F(y + force.y)

    # (X-Moto skips the force after a removed one)
    i = 0
    while i < @external_forces.length
      force = @external_forces[i]
      @external_forces.splice(i, 1) if force.end < time && force.end != 0
      i++

    { x: x, y: y }

  # initToPosition: position is the point on the ground between the wheels
  init_to_position: (position, direction) ->
    @state = BikePhysics.empty_state()
    @dir   = direction

    start =
      x: F(F(position.x) - @anchors.ground.x)
      y: F(F(position.y) - @anchors.ground.y)

    @prepare_bike(start)
    @prepare_rider(start)
    @set_body_detach(false)
    @update_game_state()

  @empty_state: ->
    state = {}
    for name in [
      'rear_wheel', 'front_wheel', 'center',
      'swing_anchor', 'swing_anchor2', 'front_anchor', 'front_anchor2',
      'wanted_foot', 'wanted_hand', 'wanted_foot2', 'wanted_hand2',
      'hand', 'elbow', 'shoulder', 'lower_body', 'knee', 'foot', 'head',
      'hand2', 'elbow2', 'shoulder2', 'lower_body2', 'knee2', 'foot2', 'head2',
      'r_front_wheel', 'r_rear_wheel',
      'prev_fq', 'prev_rq', 'prev_pfq', 'prev_phq', 'prev_pfq2', 'prev_phq2'
    ]
      state[name] = { x: 0, y: 0 }

    state.frame_rot       = [1, 0, 0, 1]
    state.front_wheel_rot = [1, 0, 0, 1]
    state.rear_wheel_rot  = [1, 0, 0, 1]
    state

  # prepareBikePhysics
  prepare_bike: (start) ->
    p = @p
    a = @anchors

    @front_wheel = @world.create_body()
    @rear_wheel  = @world.create_body()
    @frame       = @world.create_body()

    @rear_wheel.set_position(F(start.x + a.rear.x), F(start.y + a.rear.y))
    @rear_wheel.set_sphere_mass(p.bike_wheel_mass, p.bike_wheel_radius)

    @front_wheel.set_position(F(start.x + a.front.x), F(start.y + a.front.y))
    @front_wheel.set_sphere_mass(p.bike_wheel_mass, p.bike_wheel_radius)

    @frame.set_position(start.x, start.y)
    @frame.set_box_mass(p.bike_frame_mass, p.inertial_length, p.inertial_height)

  # prepareRider
  prepare_rider: (start) ->
    p = @p
    a = @anchors

    body = (anchor, mass) =>
      b = @world.create_body()
      b.set_position(F(start.x + anchor.x), F(start.y + anchor.y))
      b.set_sphere_mass(mass, 0.4)
      b

    @torso       = body(a.torso,     p.rider_torso_mass)
    @lower_leg   = body(a.lower_leg, p.rider_lowerleg_mass)
    @upper_leg   = body(a.upper_leg, p.rider_upperleg_mass)
    @lower_arm   = body(a.lower_arm, p.rider_lowerarm_mass)
    @upper_arm   = body(a.upper_arm, p.rider_upperarm_mass)
    @foot_anchor = body(a.foot,      p.rider_foot_mass)
    @hand_anchor = body(a.hand,      p.rider_hand_mass)

    @torso2       = body(a.torso2,     p.rider_torso_mass)
    @lower_leg2   = body(a.lower_leg2, p.rider_lowerleg_mass)
    @upper_leg2   = body(a.upper_leg2, p.rider_upperleg_mass)
    @lower_arm2   = body(a.lower_arm2, p.rider_lowerarm_mass)
    @upper_arm2   = body(a.upper_arm2, p.rider_upperarm_mass)
    @foot_anchor2 = body(a.foot2,      p.rider_foot_mass)
    @hand_anchor2 = body(a.hand2,      p.rider_hand_mass)

    hinge = (body1, body2, anchor, mirror) =>
      joint = new OdeHinge(@world)
      joint.attach(body1, body2)
      joint.set_anchor(F(start.x + mirror * anchor.x), F(start.y + anchor.y))
      joint.set_stops(0, 0)
      joint.stop_erp = p.rider_anchors_erp
      joint.stop_cfm = p.rider_anchors_cfm
      joint

    j = a.joints

    @knee_hinge       = hinge(@lower_leg,   @upper_leg,   j.knee,       1)
    @lower_body_hinge = hinge(@upper_leg,   @torso,       j.lowerbody,  1)
    @shoulder_hinge   = hinge(@torso,       @upper_arm,   j.shoulder,   1)
    @elbow_hinge      = hinge(@upper_arm,   @lower_arm,   j.elbow,      1)
    @foot_hinge       = hinge(@foot_anchor, @lower_leg,   j.foot,       1)
    @hand_hinge       = hinge(@lower_arm,   @hand_anchor, j.hand,       1)

    @knee_hinge2       = hinge(@lower_leg2,   @upper_leg2,   j.knee,      -1)
    @lower_body_hinge2 = hinge(@upper_leg2,   @torso2,       j.lowerbody, -1)
    @shoulder_hinge2   = hinge(@torso2,       @upper_arm2,   j.shoulder,  -1)
    @elbow_hinge2      = hinge(@upper_arm2,   @lower_arm2,   j.elbow,     -1)
    @foot_hinge2       = hinge(@foot_anchor2, @lower_leg2,   j.foot,      -1)
    @hand_hinge2       = hinge(@lower_arm2,   @hand_anchor2, j.hand,      -1)

  # setBodyDetach: the dead rider becomes a ragdoll with limits on his joints
  set_body_detach: (state) ->
    @body_detach = state

    if state
      half_pi = 3.14159 / 2.0

      @knee_hinge .set_stops(0.0, half_pi)
      @knee_hinge2.set_stops(-half_pi, -0.0)
      @lower_body_hinge .set_stops(-1.4, -1.2)
      @lower_body_hinge2.set_stops( 1.2,  1.4)
      @shoulder_hinge .set_stops(-1.9, 0.8)
      @shoulder_hinge2.set_stops(-0.8, 1.9)
      @elbow_hinge .set_stops(-1.5, 1.0)
      @elbow_hinge2.set_stops(-1.0, 1.5)

      for joint in [@knee_hinge, @knee_hinge2, @lower_body_hinge, @lower_body_hinge2,
                    @shoulder_hinge, @shoulder_hinge2, @elbow_hinge, @elbow_hinge2]
        joint.stop_cfm = 0.2

  # Back to life (only when a ghost is restored from a snapshot of its replay)
  revive: ->
    @dead        = false
    @body_detach = false
    for joint in [@knee_hinge, @knee_hinge2, @lower_body_hinge, @lower_body_hinge2,
                  @shoulder_hinge, @shoulder_hinge2, @elbow_hinge, @elbow_hinge2]
      joint.set_stops(0, 0)
      joint.stop_cfm = @p.rider_anchors_cfm

  # The player dies (Scene::killPlayer)
  kill: ->
    return if @dead
    @dead = true
    @set_body_detach(true)
    @controller.stop_controls()

  # One step of 1/100s (Biker::updateToTime + PlayerLocalBiker::updateToTime)
  # time: in hundredths of a second, starts at 1
  step: (time) ->
    @update_change_dir()
    @update_physics(time)
    @update_game_state()

    return if @dead

    # change of direction
    if @controller.change_dir
      @controller.change_dir = false
      @dir                   = -@dir
      @change_dir_per        = 0.0

  # Animation of the direction change (Biker::updateToTime, even dead or finished)
  update_change_dir: ->
    if @change_dir_per < 1.0
      @change_dir_per = F(@change_dir_per + 1 * 3.0 / 100.0)
      @change_dir_per = 1.0 if @change_dir_per > 1.0

  # updatePhysics
  update_physics: (time) ->
    p  = @p
    s  = @state
    c  = @controller

    @wheel_spin = false
    @world.gravity = { x: @gravity.x, y: @gravity.y } # dWorldSetGravity

    # sleep when nothing moves
    if Math.abs(@front_wheel.lvel_x) < STILL_EPS && Math.abs(@front_wheel.lvel_y) < STILL_EPS &&
       Math.abs(@rear_wheel.lvel_x)  < STILL_EPS && Math.abs(@rear_wheel.lvel_y)  < STILL_EPS &&
       Math.abs(@frame.lvel_x)       < STILL_EPS && Math.abs(@frame.lvel_y)       < STILL_EPS
      @still_frames++
    else
      @still_frames = 0

    sleep = false
    if @still_frames > STILL_FRAMES && !@clear_dynamic_touched
      sleep = true
      @frame_bodies_enabled(false)
    else
      @frame_bodies_enabled(true)

    # external force (Game.AddForceToPlayer)
    force = @force_to_add(time)
    if force.x != 0 || force.y != 0
      @still_frames = 0
      @frame.enable()
      @frame.add_force(force.x, force.y)

    if !sleep
      # front suspension
      fq_x  = F(s.r_front_wheel.x - s.front_wheel.x)
      fq_y  = F(s.r_front_wheel.y - s.front_wheel.y)
      fqv_x = F(fq_x - s.prev_fq.x)
      fqv_y = F(fq_y - s.prev_fq.y)
      ft_x  = F(F(fq_x * p.bike_suspensions_spring) + F(fqv_x * p.bike_suspensions_damp))
      ft_y  = F(F(fq_y * p.bike_suspensions_spring) + F(fqv_y * p.bike_suspensions_damp))
      if !@wheel_detach || @dir == -1
        @front_wheel.add_force(ft_x, ft_y)
        @frame.add_force_at_pos(-ft_x, -ft_y, s.r_front_wheel.x, s.r_front_wheel.y)
      s.prev_fq = { x: fq_x, y: fq_y }

      # rear suspension
      rq_x  = F(s.r_rear_wheel.x - s.rear_wheel.x)
      rq_y  = F(s.r_rear_wheel.y - s.rear_wheel.y)
      rqv_x = F(rq_x - s.prev_rq.x)
      rqv_y = F(rq_y - s.prev_rq.y)
      rt_x  = F(F(rq_x * p.bike_suspensions_spring) + F(rqv_x * p.bike_suspensions_damp))
      rt_y  = F(F(rq_y * p.bike_suspensions_spring) + F(rqv_y * p.bike_suspensions_damp))
      if !@wheel_detach || @dir == 1
        @rear_wheel.add_force(rt_x, rt_y)
        @frame.add_force_at_pos(-rt_x, -rt_y, s.r_rear_wheel.x, s.r_rear_wheel.y)
      s.prev_rq = { x: rq_x, y: rq_y }

      # how fast the suspensions move ("squeek"), for the sounds
      squeek = Math.max(Math.hypot(fqv_x, fqv_y), Math.hypot(rqv_x, rqv_y)) - 0.01
      @squeek = if squeek > 0 then Math.min(1, squeek / 0.11) else 0

    # attitude control (left/right keys): a kick every 0.6s, which fades out
    if !@dead
      pull = c.pull
      if pull != 0 && (time / 100.0 > @next_attitude_con || pull * @last_attitude_dir < 0)
        @attitude_con      = F(pull * p.rider_attitude_torque)
        @last_attitude_dir = @attitude_con
        @next_attitude_con = F(time / 100.0 + F(F(0.6) * Math.abs(pull)))

    if @attitude_con != 0
      @still_frames = 0
      @frame_bodies_enabled(true)
      @frame.add_torque(@attitude_con)

    @attitude_con = F(@attitude_con * p.rider_attitude_defactor)
    @attitude_con = 0 if Math.abs(@attitude_con) < 100

    rear_w  = F(@rear_wheel.avel)
    front_w = F(@front_wheel.avel)

    # roll resistance of the wheels
    if !sleep
      for [wheel, w] in [[@rear_wheel, rear_w], [@front_wheel, front_w]]
        if w > -p.bike_wheel_roll_velocity_max && w < p.bike_wheel_roll_velocity_max
          wheel.add_torque(-wheel.avel * p.bike_wheel_roll_resistance)
        else
          wheel.add_torque(-wheel.avel * p.bike_wheel_roll_resistance_max)

    # engine rpm (sound)
    if !@dead
      f = if @dir == 1 then -rear_w else front_w
      f = 0 if f < 0
      rpm = F(p.engine_rpm_min + F(F(F(p.engine_rpm_max - p.engine_rpm_min) * F(f / p.bike_wheel_roll_velocity_max)) * c.drive))
      @engine_rpm = Math.min(Math.max(rpm, p.engine_rpm_min), p.engine_rpm_max)

    # engine and brakes
    if !@dead
      if c.drive < 0
        if !sleep
          @rear_wheel .add_torque(@rear_wheel.avel  * p.bike_brake_factor * c.drive)
          @front_wheel.add_torque(@front_wheel.avel * p.bike_brake_factor * c.drive)
      else if c.drive > 0
        torque = F(F(p.engine_power_max * p.engine_damp) * c.drive)
        if @dir == 1
          if rear_w > -p.bike_wheel_roll_velocity_max
            @still_frames = 0
            @frame_bodies_enabled(true)
            @rear_wheel.add_torque(-torque)
        else
          if front_w < p.bike_wheel_roll_velocity_max
            @still_frames = 0
            @frame_bodies_enabled(true)
            @front_wheel.add_torque(torque)

    # wheels against the level
    @collision.dynamic_touched = false
    @front_contacts = @collide_wheel(@front_wheel, s.front_wheel, front_w, @dir == -1)
    @rear_contacts  = @collide_wheel(@rear_wheel,  s.rear_wheel,  rear_w,  @dir ==  1)

    # joints of the dead rider against the level
    if @body_detach
      suffix = if @dir == 1 then '' else '2'
      @collide_member(s["shoulder#{suffix}"],   [@["torso#{suffix}"],     @["upper_arm#{suffix}"]])
      @collide_member(s["lower_body#{suffix}"], [@["torso#{suffix}"],     @["upper_leg#{suffix}"]])
      @collide_member(s["elbow#{suffix}"],      [@["upper_arm#{suffix}"], @["lower_arm#{suffix}"]])
      @collide_member(s["hand#{suffix}"],       [@["lower_arm#{suffix}"]])
      @collide_member(s["knee#{suffix}"],       [@["upper_leg#{suffix}"], @["lower_leg#{suffix}"]])
      @collide_member(s["foot#{suffix}"],       [@["lower_leg#{suffix}"]])

    # head against the level
    head = if @dir == 1 then s.head else s.head2
    @head_touched = true if @intersect_head(head, p.rider_head_size, @prev_active_head)
    @prev_active_head = { x: head.x, y: head.y }

    @prev_front_wheel = { x: s.front_wheel.x, y: s.front_wheel.y }
    @prev_rear_wheel  = { x: s.rear_wheel.x,  y: s.rear_wheel.y  }

    # the rider follows the bike: springs on his foot and his hand
    @rider_spring('wanted_foot',  'foot',  'prev_pfq',  @foot_anchor)
    @rider_spring('wanted_hand',  'hand',  'prev_phq',  @hand_anchor)
    @rider_spring('wanted_foot2', 'foot2', 'prev_pfq2', @foot_anchor2)
    @rider_spring('wanted_hand2', 'hand2', 'prev_phq2', @hand_anchor2)

    # simulation step
    @world.quick_step((1 / 100.0) * p.simulation_speed_factor)

    contact.detach() for contact in @contacts
    @contacts = []

    @clear_dynamic_touched = @collision.dynamic_touched
    @first_physics_update  = false

  frame_bodies_enabled: (enabled) ->
    for body in [@front_wheel, @rear_wheel, @frame]
      if enabled then body.enable() else body.disable()

  # intersectWheelLevel + contacts on the wheel (returns the number of contacts)
  collide_wheel: (wheel, position, w, engine_wheel) ->
    contacts = @collision.collide_circle(position.x, position.y, @p.bike_wheel_radius)

    if contacts.length > 0 && @dead && @linear_velocity() > @p.dead_wheel_detach_speed
      @wheel_detach = true

    # a dynamic block wakes the bike up
    @frame_bodies_enabled(true) if @collision.dynamic_touched

    if !wheel.disabled
      for contact in contacts
        @add_contact(wheel, contact, contact.grip)

      # particles of the engine wheel
      if engine_wheel && !@dead && Math.abs(w) > 5 && @controller.drive > 0 && contacts.length > 0
        last = contacts[contacts.length - 1]
        @wheel_spin       = true
        @wheel_spin_point = { x: last.x, y: last.y }

    contacts.length

  # intersectBodyLevel + contacts on the members around this joint
  collide_member: (position, bodies) ->
    for contact in @collision.collide_circle(position.x, position.y, MEMBER_RAY)
      for body in bodies
        @add_contact(body, contact, DETACH_GRIP)

  add_contact: (body, contact, mu) ->
    joint = new OdeContact(@world, contact.x, contact.y, contact.normal_x, contact.normal_y, contact.depth, mu)
    joint.attach(body)
    @contacts.push(joint)

  # intersectHeadLevel: the head touches the level, or crossed a line since the last step
  intersect_head: (position, radius, last_position) ->
    return true if @collision.check_circle(position.x, position.y, radius)

    if !@first_physics_update
      return true if @collision.check_line(last_position.x, last_position.y, position.x, position.y)

    false

  rider_spring: (wanted_name, name, prev_name, anchor_body) ->
    s = @state
    p = @p

    q_x  = F(s[wanted_name].x - s[name].x)
    q_y  = F(s[wanted_name].y - s[name].y)
    qv_x = F(q_x - s[prev_name].x)
    qv_y = F(q_y - s[prev_name].y)
    t_x  = F(F(q_x * p.rider_spring) + F(qv_x * p.rider_damp))
    t_y  = F(F(q_y * p.rider_spring) + F(qv_y * p.rider_damp))

    anchor_body.add_force(t_x, t_y) if !@body_detach
    s[prev_name] = { x: q_x, y: q_y }

  # getBikeLinearVel: km/h (of the 2 wheels together, like X-Moto)
  linear_velocity: ->
    s = @state
    return 0 if !@prev_front_wheel

    dx = F(F(s.rear_wheel.x + s.front_wheel.x) - F(@prev_rear_wheel.x + @prev_front_wheel.x))
    dy = F(F(s.rear_wheel.y + s.front_wheel.y) - F(@prev_rear_wheel.y + @prev_front_wheel.y))
    speed = F(3.6 * 100 * F(Math.sqrt(F(F(dx * dx) + F(dy * dy)))))
    if speed > 500 then 0 else speed

  # updateGameState: read the bodies, compute the points used by the physics and the rendering
  update_game_state: ->
    s = @state
    a = @anchors

    s.rear_wheel  = { x: F(@rear_wheel.pos_x),  y: F(@rear_wheel.pos_y)  }
    s.front_wheel = { x: F(@front_wheel.pos_x), y: F(@front_wheel.pos_y) }
    s.center      = { x: F(@frame.pos_x),       y: F(@frame.pos_y)       }

    s.frame_rot       = [F(@frame.r0),       F(@frame.r1),       F(@frame.r4),       F(@frame.r5)]
    s.front_wheel_rot = [F(@front_wheel.r0), F(@front_wheel.r1), F(@front_wheel.r4), F(@front_wheel.r5)]
    s.rear_wheel_rot  = [F(@rear_wheel.r0),  F(@rear_wheel.r1),  F(@rear_wheel.r4),  F(@rear_wheel.r5)]

    s.swing_anchor  = @frame_point(a.ar)
    s.swing_anchor2 = @frame_point(a.ar2)
    s.front_anchor  = @frame_point(a.af)
    s.front_anchor2 = @frame_point(a.af2)

    s.wanted_foot  = @frame_point(a.foot)
    s.wanted_hand  = @frame_point(a.hand)
    s.wanted_foot2 = @frame_point(a.foot2)
    s.wanted_hand2 = @frame_point(a.hand2)

    s.hand       = @hinge_anchor(@hand_hinge)
    s.elbow      = @hinge_anchor(@elbow_hinge)
    s.shoulder   = @hinge_anchor(@shoulder_hinge)
    s.lower_body = @hinge_anchor(@lower_body_hinge)
    s.knee       = @hinge_anchor(@knee_hinge)
    s.foot       = @hinge_anchor(@foot_hinge)

    s.hand2       = @hinge_anchor(@hand_hinge2)
    s.elbow2      = @hinge_anchor(@elbow_hinge2)
    s.shoulder2   = @hinge_anchor(@shoulder_hinge2)
    s.lower_body2 = @hinge_anchor(@lower_body_hinge2)
    s.knee2       = @hinge_anchor(@knee_hinge2)
    s.foot2       = @hinge_anchor(@foot_hinge2)

    s.head  = @head_position(s.shoulder,  s.lower_body)
    s.head2 = @head_position(s.shoulder2, s.lower_body2)

    s.r_front_wheel = @frame_point(a.front)
    s.r_rear_wheel  = @frame_point(a.rear)

  frame_point: (anchor) ->
    r = @state.frame_rot
    c = @state.center
    {
      x: F(F(F(anchor.x * r[0]) + F(anchor.y * r[1])) + c.x)
      y: F(F(F(anchor.x * r[2]) + F(anchor.y * r[3])) + c.y)
    }

  hinge_anchor: (hinge) ->
    point = hinge.anchor()
    { x: F(point.x), y: F(point.y) }

  head_position: (shoulder, lower_body) ->
    [vx, vy] = CollisionSystem.normalize(F(shoulder.x - lower_body.x), F(shoulder.y - lower_body.y))
    neck = @p.rider_neck_length
    { x: F(shoulder.x + F(vx * neck)), y: F(shoulder.y + F(vy * neck)) }

  # angle of the frame (radians)
  angle: ->
    Math.atan2(@state.frame_rot[2], @state.frame_rot[0])

  # Whole state, to save it in replays and restore it in ghosts
  snapshot: ->
    values = []
    for name in BODIES
      b = @[name]
      values.push(b.pos_x, b.pos_y, b.q_w, b.q_z, b.lvel_x, b.lvel_y, b.avel)

    s = @state
    for name in ['prev_fq', 'prev_rq', 'prev_pfq', 'prev_phq', 'prev_pfq2', 'prev_phq2']
      values.push(s[name].x, s[name].y)

    for point in [@prev_active_head, @prev_front_wheel, @prev_rear_wheel]
      values.push((point || { x: 0 }).x, (point || { y: 0 }).y)

    values.push(
      @dir, @change_dir_per, @attitude_con, @next_attitude_con, @last_attitude_dir,
      @still_frames, @world.seed,
      (if @dead then 1 else 0), (if @wheel_detach then 1 else 0), (if @first_physics_update then 1 else 0),
      (if @clear_dynamic_touched then 1 else 0)
    )
    values

  restore: (values) ->
    i = 0
    for name in BODIES
      b = @[name]
      b.pos_x  = values[i++]
      b.pos_y  = values[i++]
      b.q_w    = values[i++]
      b.q_z    = values[i++]
      b.lvel_x = values[i++]
      b.lvel_y = values[i++]
      b.avel   = values[i++]
      b.set_quaternion(b.q_w, b.q_z)

    s = @state
    for name in ['prev_fq', 'prev_rq', 'prev_pfq', 'prev_phq', 'prev_pfq2', 'prev_phq2']
      s[name] = { x: values[i++], y: values[i++] }

    @prev_active_head = { x: values[i++], y: values[i++] }
    @prev_front_wheel = { x: values[i++], y: values[i++] }
    @prev_rear_wheel  = { x: values[i++], y: values[i++] }

    @dir                  = values[i++]
    @change_dir_per       = values[i++]
    @attitude_con         = values[i++]
    @next_attitude_con    = values[i++]
    @last_attitude_dir    = values[i++]
    @still_frames         = values[i++]
    @world.seed           = values[i++] >>> 0
    dead                  = values[i++] == 1
    @wheel_detach         = values[i++] == 1
    @first_physics_update  = values[i++] == 1
    @clear_dynamic_touched = values[i++] == 1

    if dead && !@dead
      @kill()
    else if !dead && @dead
      @revive()

    @update_game_state()


# BikeControllerPlayer: drive (-1 brake, 1 throttle), pull (1 = counterclockwise)
class BikeController

  constructor: ->
    @stop_controls()

  stop_controls: ->
    @drive      = 0
    @pull       = 0
    @change_dir = false
    @throttle   = 0
    @brake      = 0

  set_throttle: (throttle) ->
    @throttle = throttle
    if @throttle > 0
      @drive = @throttle
    else if @throttle == 0
      @drive = -@brake

  set_brake: (brake) ->
    @brake = brake
    if @brake > 0
      @drive = -@brake
    else if @brake == 0
      @drive = @throttle

  set_pull: (pull) ->
    @pull = pull

  set_change_dir: (change_dir) ->
    @change_dir = change_dir
