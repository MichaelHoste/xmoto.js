# A bike that follows an official X-Moto replay (OfficialReplay), like
# X-Moto's FileGhost (src/xmscene/BikeGhost.cpp): it reads the states of the
# replay and interpolates them (cubic interpolation between 4 states). It has
# the interface of BikePhysics that Moto, the camera and the scene use.
#
# X-Moto's ghost reads 2 states each time it moves its buffer forward
# (FileGhost::updateToTime calls Replay::loadState twice): it only uses 1
# state out of 2. all_states: true uses every state instead (the replay check,
# that needs the positions of the bike as precise as possible).
class ReplayBikePhysics

  INTERPOLATION_MAXIMUM_TIME  = 300
  INTERPOLATION_MAXIMUM_SPACE = 5.0

  constructor: (replay, options = {}) ->
    @replay     = replay
    @all_states = options.all_states || false
    @scene_penalties = options.penalties # (replay check) the penalties of the scene played
    @p          = BikePhysics.float_settings(Constants.physics)
    @controller = new BikeController()

    @dead           = false
    @head_touched   = false
    @wheel_detach   = false
    @wheel_spin     = false
    @change_dir_per = 1.0
    @gravity        = { x: 0, y: -@p.world_gravity }
    @teleported     = false
    @velocity       = 0
    @ended          = false # the end of the replay is reached

    @cursor = 0
    @eof    = false

    # The times of the teleportations of the script: the bike isn't
    # interpolated through them (replay check). Watched (teleports: true), the
    # bike jumps in the step where the event is applied, with the camera moves
    # of the script (X-Moto's ghost jumps at the next state it reads: up to 8
    # steps later, the camera looks at nothing meanwhile)
    @teleports = if @all_states
      (@real_time(e.time) for e in replay.events when e.type in ['SetPlayerPosition', 'SetPlayersPosition'])
    else if options.teleports
      (e.time for e in replay.events when e.type in ['SetPlayerPosition', 'SetPlayersPosition'])
    else
      []
    first   = @peek_state()
    @buffer = [first, first, first, first] # 50% of the states before the time, 50% after

    @state = {}
    @dir   = first.dir || 1
    @set_state(first)
    @engine_rpm = first.engine_rpm

    # (replay check) before its first step, the bike is at the start of the
    # level, facing right (PlayerLocalBiker::initToPosition): the first state
    # of the replay is after the first step (the player may have turned)
    if @all_states && first.game_time <= 1
      @create_rider_simulation(first.center)
      Object.assign(@state, @rider_simulation.state)
      @dir = 1

    @front_wheel = { avel: 0 }
    @rear_wheel  = { avel: 0 }
    @frame       = { lvel_x: 0, lvel_y: 0 }
    @update_velocities(@state.center)

  # Replay::peekState
  peek_state: ->
    @states()[@cursor]

  # (replay check) the states with the times of the steps, without the
  # penalties: a penalty (Game.AddPenaltyTime) moves the clock of X-Moto
  # forward, the states of the replay jump (ex. 6909, then 7003 after a
  # penalty of 0.9s at 6913, 4 steps later)
  states: ->
    return @replay.states if !@all_states
    @real_states ?= (Object.assign({}, s, { game_time: @real_time(s.game_time) }) for s in @replay.unbiased_states())

  # (the time of a state or of an event of the replay, without the penalties before it)
  real_time: (time) ->
    @replay_penalties ?= ([e.time, e.penalty] for e in @replay.events when e.type == 'PenaltyTime' && e.penalty > 0)
    real = time
    real -= penalty for [at, penalty] in @replay_penalties when at < time
    real

  # Replay::loadState: the state, then the next one (if it's not the last)
  load_state: ->
    state = @peek_state()
    @eof  = @cursor == @states().length - 1
    @cursor++ if !@eof
    state

  # FileGhost::updateToTime (time: the time of the scene, in hundredths)
  step: (time) ->
    time -= @scene_penalties() if @scene_penalties # (replay check: the times of the steps)
    @guessed = false # (replay check) the state is guessed: direction change or teleportation
    @update_change_dir()
    previous_dir    = @dir
    previous_center = @state.center
    b               = @buffer

    if @eof && b[3].game_time <= time
      # the end: the last state
      @set_state(@peek_state())
      @engine_rpm = 0
      @velocity   = 0
      @ended      = true
    else if b[2].game_time < time
      loop
        b.push(b.shift())
        if @eof
          b[3] = b[2]
          read = false
        else
          b[3] = @load_state()
          @load_state() if !@all_states # (X-Moto reads it again in its m_bikeState)
          read = true
        break if !(b[2].game_time < time && read)

      # (X-Moto shows the last state of the past here, up to 3 hundredths
      # late: the replay check interpolates instead)
      @set_state(b[1])
      @interpolate(time) if @all_states
      @set_state(b[2]) if !@all_states && @after_teleport(time)

      if b[2].game_time - b[1].game_time > 0
        dx = F(b[2].center.x - b[1].center.x)
        dy = F(b[2].center.y - b[1].center.y)
        @velocity = F(F(Math.sqrt(F(F(dx * dx) + F(dy * dy)))) * 100.0 * 3.6 * 2.0 / (b[2].game_time - b[1].game_time))
    else
      @interpolate(time)

    @change_dir_per = 0.0 if previous_dir != @dir
    @teleported     = false
    @update_velocities(previous_center)
    if @all_states
      @update_live_velocity()
      @simulate_other_rider()

  # Between the 2 states around the time, if it doesn't look like a teleportation
  interpolate: (time) ->
    b        = @buffer
    dx       = F(b[2].center.x - b[1].center.x)
    dy       = F(b[2].center.y - b[1].center.y)
    distance = F(Math.sqrt(F(F(dx * dx) + F(dy * dy))))
    can      = b[2].game_time - b[1].game_time < INTERPOLATION_MAXIMUM_TIME && distance < INTERPOLATION_MAXIMUM_SPACE && !@teleported

    # (watched) a teleportation between the 2 states: the state before it
    # stays, then the state after it
    if !@all_states && @teleport_between(b[1], b[2])
      @set_state(b[2]) if @after_teleport(time)
      return

    # (replay check) a teleportation of the script between the 2 states:
    # before it, the bike goes on (from the 2 states before); after it, the
    # state after (a teleportation is a big move: X-Moto doesn't interpolate)
    teleport = @teleports.find((t) -> t > b[1].game_time && t <= b[2].game_time)
    if teleport?
      if time < teleport
        @set_state(ReplayBikePhysics.extrapolate(b[0], b[1], time))
        @guessed = true
      else
        @set_state(b[2])
      return

    return if !can || b[2].game_time - b[1].game_time <= 0

    # (replay check) the direction changes between the 2 states: the state
    # before goes on until the middle of the interval, then the state after
    if @all_states && b[1].dir != b[2].dir
      @guessed = true
      if time - b[1].game_time < (b[2].game_time - b[1].game_time) / 2
        @set_state(if b[0].dir == b[1].dir then ReplayBikePhysics.extrapolate(b[0], b[1], time) else b[1])
      else
        @set_state(if b[3].dir == b[2].dir then ReplayBikePhysics.extrapolate(b[3], b[2], time) else b[2])
      return

    # (a teleportation before or after the interval: the spline doesn't use
    # the state on the other side of it)
    points    = b.slice()
    points[0] = b[1] if @teleport_between(b[0], b[1])
    points[3] = b[2] if @teleport_between(b[2], b[3])

    if @all_states && points[0].dir == points[1].dir && points[1].dir == points[2].dir && points[2].dir == points[3].dir
      @set_state(ReplayBikePhysics.interpolate_hermite(points, time))
    else
      t = F((time - b[1].game_time) / F(b[2].game_time - b[1].game_time))
      @set_state(ReplayBikePhysics.interpolate(points, t))

  teleport_between: (a, b) ->
    @teleports.some((t) -> t > a.game_time && t <= b.game_time)

  # (watched) the time is after a teleportation between the 2 states around
  # it: the event is applied in this step (GameScene#execute_events, the
  # events of the step before)
  after_teleport: (time) ->
    b = @buffer
    @teleports.some((t) -> t > b[1].game_time && t <= b[2].game_time && time > t)

  set_state: (state) ->
    Object.assign(@state, state)
    @dir        = state.dir if state.dir
    @engine_rpm = state.engine_rpm ? @engine_rpm
    @mirror_other_rider()

  # The replays only have the rider of the direction of the bike. X-Moto
  # simulates both: the other one stays on the bike, roughly the mirror of the
  # first one around the frame (the replay check simulates it instead:
  # simulate_other_rider)
  OTHER_RIDER = ['head', 'hand', 'elbow', 'shoulder', 'lower_body', 'knee', 'foot']

  mirror_other_rider: ->
    s      = @state
    r      = s.frame_rot
    c      = s.center
    [from, to] = if @dir == 1 then ['', '2'] else ['2', '']
    for name in OTHER_RIDER when s[name + from]
      p  = s[name + from]
      dx = p.x - c.x
      dy = p.y - c.y
      lx = r[0] * dx + r[2] * dy
      ly = r[1] * dx + r[3] * dy
      s[name + to] = { x: c.x - r[0] * lx + r[1] * ly, y: c.y - r[2] * lx + r[3] * ly }

  # For the sounds and the camera: the speed of the frame and of the engine wheel
  update_velocities: (previous_center) ->
    factor        = Constants.physics.simulation_speed_factor
    @frame.lvel_x = (@state.center.x - previous_center.x) * 100 / factor
    @frame.lvel_y = (@state.center.y - previous_center.y) * 100 / factor

    rpm  = Math.max(0, (@engine_rpm - @p.engine_rpm_min) / (@p.engine_rpm_max - @p.engine_rpm_min))
    avel = rpm * Constants.physics.bike_wheel_roll_velocity_max
    @rear_wheel.avel  = -avel
    @front_wheel.avel =  avel

    # (the engine sound, EngineSound) the replay has no keys: the RPM of
    # X-Moto is the speed of the engine wheel × the throttle (min + (max -
    # min) × speed × drive, PlayerLocalBiker). Above the min (1/255 in the
    # file), the throttle is on; the speed of the wheel: from the RPM, or the
    # wheel rolling at the speed of the bike, the fastest (coasting, the RPM
    # is the min while the wheel turns)
    @throttle           = if rpm > 0.5 / 255 then 1 else 0
    @engine_wheel_speed = Math.max(avel, Math.hypot(@frame.lvel_x, @frame.lvel_y) / Constants.physics.bike_wheel_radius)

  # Biker::updateToTime: the animation of the direction change
  update_change_dir: ->
    if @change_dir_per < 1.0
      @change_dir_per = F(@change_dir_per + 1 * 3.0 / 100.0)
      @change_dir_per = 1.0 if @change_dir_per > 1.0

  # FileGhost::getBikeLinearVel
  linear_velocity: ->
    @velocity

  # (replay check) the speed of a bike that is played, for the scripts
  # (Game.GetPlayerVelocity): like BikePhysics.linear_velocity (both wheels,
  # km/h) but over the interval between the 2 states around the time, less
  # noisy than between 2 steps (the positions of the replay are rounded)
  update_live_velocity: ->
    b  = @buffer
    dt = b[2].game_time - b[1].game_time
    return if dt <= 0 || @teleport_between(b[1], b[2])
    dx = (b[2].rear_wheel.x + b[2].front_wheel.x) - (b[1].rear_wheel.x + b[1].front_wheel.x)
    dy = (b[2].rear_wheel.y + b[2].front_wheel.y) - (b[1].rear_wheel.y + b[1].front_wheel.y)
    speed     = F(3.6 * 100 * Math.sqrt(dx * dx + dy * dy) / dt)
    @velocity = if speed > 500 then 0 else speed

  # The level moves the bike: the replay already contains it
  set_gravity: (x, y) ->
    @gravity = { x: F(x), y: F(y) }
    @rider_simulation?.set_gravity(x, y)

  teleport: (position, direction) ->
    @teleported = true # FileGhost::initToPosition
    @rider_simulation?.teleport(position, direction)
    @rider_frame = null # (the riders start again around the new position)

  # (replay check) The replays only have the rider of the direction of the
  # bike, but X-Moto simulates both, and it touches the zones with the head of
  # the rider facing right, even when the bike faces left. Both riders follow
  # the frame with springs (no control acts on them): the other rider is
  # simulated with our physics (BikePhysics), its frame following the replay.
  # (it isn't a mirror of the first one: the accelerations push both riders
  # the same way)
  create_rider_simulation: (center) ->
    a = BikePhysics.anchors(@p)
    @rider_simulation = new BikePhysics(null, { x: F(center.x + a.ground.x), y: F(center.y + a.ground.y) }, @dir)
    @rider_simulation.gravity = { x: @gravity.x, y: @gravity.y }
    @rider_simulation.frame_bodies_enabled(false) # (only the riders move)

  simulate_other_rider: ->
    s = @state
    @create_rider_simulation(s.center) if !@rider_simulation
    @rider_frame ?= { center: s.center, frame_rot: s.frame_rot }
    sim = @rider_simulation
    sim.frame_bodies_enabled(false) # (again after a teleportation)
    st  = sim.state
    a   = sim.anchors

    # PlayerLocalBiker::updatePhysics: the springs pull the riders toward the
    # frame as it was at the end of the step before
    st.center    = @rider_frame.center
    st.frame_rot = @rider_frame.frame_rot
    st.wanted_foot  = sim.frame_point(a.foot)
    st.wanted_hand  = sim.frame_point(a.hand)
    st.wanted_foot2 = sim.frame_point(a.foot2)
    st.wanted_hand2 = sim.frame_point(a.hand2)
    sim.rider_spring('wanted_foot',  'foot',  'prev_pfq',  sim.foot_anchor)
    sim.rider_spring('wanted_hand',  'hand',  'prev_phq',  sim.hand_anchor)
    sim.rider_spring('wanted_foot2', 'foot2', 'prev_pfq2', sim.foot_anchor2)
    sim.rider_spring('wanted_hand2', 'hand2', 'prev_phq2', sim.hand_anchor2)
    sim.world.gravity = { x: sim.gravity.x, y: sim.gravity.y }
    sim.world.quick_step((1 / 100.0) * @p.simulation_speed_factor)

    for name in ['hand', 'elbow', 'shoulder', 'lower_body', 'knee', 'foot']
      for suffix in ['', '2']
        st[name + suffix] = sim.hinge_anchor(sim["#{name}_hinge#{suffix}"])

    # (the rider of the direction of the bike is the one of the replay)
    other = if @dir == 1 then '2' else ''
    s[name + other] = st[name + other] for name in ['hand', 'elbow', 'shoulder', 'lower_body', 'knee', 'foot']
    s['head' + other] = sim.head_position(s['shoulder' + other], s['lower_body' + other])
    @rider_frame = { center: s.center, frame_rot: s.frame_rot }

  add_body_force: ->

  kill: ->
    @dead = true

  revive: ->
    @dead = false

  # BikeState::interpolateGameState: cubic between the 4 states, linear between
  # the 2 middle ones when the direction changes
  @interpolate: (b, t) ->
    if b[0].dir == b[1].dir && b[1].dir == b[2].dir && b[2].dir == b[3].dir
      ReplayBikePhysics.interpolate_cubic(b, t)
    else
      ReplayBikePhysics.interpolate_linear(b, t)

  # The state b moved to the time (a can be after b): each point at its own
  # speed between a and b, or at the speed of the frame if the direction
  # changes between them (the rider isn't the same)
  @extrapolate: (a, b, time) ->
    p = Object.assign({}, b)
    return p if b.game_time == a.game_time
    k  = (time - b.game_time) / (b.game_time - a.game_time)
    dx = (b.center.x - a.center.x) * k
    dy = (b.center.y - a.center.y) * k
    for name, value of b when value? && value.x? && value.y?
      own_speed = a.dir == b.dir || name in ['center', 'rear_wheel', 'front_wheel'] # (the bike: whatever the direction)
      if own_speed && a[name]?.x?
        p[name] = { x: value.x + (value.x - a[name].x) * k, y: value.y + (value.y - a[name].y) * k }
      else
        p[name] = { x: value.x + dx, y: value.y + dy }
    p

  RIDER       = ['head', 'hand', 'elbow', 'shoulder', 'lower_body', 'knee', 'foot', 'swing_anchor', 'front_anchor']
  RIDER_LEFT  = (name + '2' for name in RIDER)

  @interpolate_linear: (b, t) ->
    a = b[1]
    c = b[2]
    p = Object.assign({}, a)
    return p if a.dir != c.dir

    lerp       = (u, v) -> F(u + F(F(v - u) * t))
    lerp_point = (u, v) -> { x: lerp(u.x, v.x), y: lerp(u.y, v.y) }

    p.center      = lerp_point(a.center,      c.center)
    p.rear_wheel  = lerp_point(a.rear_wheel,  c.rear_wheel)
    p.front_wheel = lerp_point(a.front_wheel, c.front_wheel)
    p.engine_rpm  = lerp(a.engine_rpm, c.engine_rpm) if t <= 1.0
    p.frame_rot   = (lerp(a.frame_rot[i], c.frame_rot[i]) for i in [0...4])
    p.front_wheel_rot = c.front_wheel_rot
    p.rear_wheel_rot  = c.rear_wheel_rot

    for name in (if a.dir == 1 then RIDER else RIDER_LEFT) when a[name] && c[name]
      p[name] = lerp_point(a[name], c[name])

    p.game_time = a.game_time + Math.trunc(F((c.game_time - a.game_time) * t))
    p

  @interpolate_cubic: (b, t) ->
    [a, pb, c, d] = b
    p = Object.assign({}, pb)

    cubic       = (u, v, w, x) -> ReplayBikePhysics.cubic(u, v, w, x, t)
    cubic_point = (u, v, w, x) -> { x: cubic(u.x, v.x, w.x, x.x), y: cubic(u.y, v.y, w.y, x.y) }

    p.center      = cubic_point(a.center,      pb.center,      c.center,      d.center)
    p.rear_wheel  = cubic_point(a.rear_wheel,  pb.rear_wheel,  c.rear_wheel,  d.rear_wheel)
    p.front_wheel = cubic_point(a.front_wheel, pb.front_wheel, c.front_wheel, d.front_wheel)
    p.engine_rpm  = cubic(a.engine_rpm, pb.engine_rpm, c.engine_rpm, d.engine_rpm)
    p.frame_rot   = (cubic(a.frame_rot[i], pb.frame_rot[i], c.frame_rot[i], d.frame_rot[i]) for i in [0...4])

    for name in (if pb.dir == 1 then RIDER else RIDER_LEFT) when a[name] && pb[name] && c[name] && d[name]
      p[name] = cubic_point(a[name], pb[name], c[name], d[name])

    p.game_time = pb.game_time + Math.trunc(F((c.game_time - pb.game_time) * t))
    p

  # interpolation_cubic (helpers/VMath.cpp): from b (t = 0) to c (t = 1)
  @cubic: (a, b, c, d, t) ->
    t2 = F(t * t)
    x0 = F(F(F(d - c) - a) + b) # (float, then double)
    x1 = F(a - b) - x0
    x2 = F(c - a)
    F(x0 * t * t2 + x1 * t2 + x2 * t + b)

  # (replay check) the positions between b[1] and b[2] at the time, on a
  # Hermite spline that uses the times of the states (the last state of a
  # replay is often 1 to 3 hundredths after the one before): X-Moto's cubic is
  # ahead of the bike in the first half of an interval and late in the second
  # one, even at a constant speed. At the start and at the end of the replay
  # (a state repeated), the tangent is the speed of the interval.
  @interpolate_hermite: (b, time) ->
    [s0, s1, s2, s3] = b
    t0 = s0.game_time
    t1 = s1.game_time
    t2 = s2.game_time
    t3 = s3.game_time
    h  = t2 - t1
    s  = (time - t1) / h

    h00 = 2 * s * s * s - 3 * s * s + 1
    h10 = s * s * s - 2 * s * s + s
    h01 = -2 * s * s * s + 3 * s * s
    h11 = s * s * s - s * s

    value = (v0, v1, v2, v3) ->
      m1 = if t2 > t0 && t1 > t0 then (v2 - v0) / (t2 - t0) * h else v2 - v1
      m2 = if t3 > t1 && t3 > t2 then (v3 - v1) / (t3 - t1) * h else v2 - v1
      h00 * v1 + h10 * m1 + h01 * v2 + h11 * m2
    point = (name) ->
      { x: value(s0[name].x, s1[name].x, s2[name].x, s3[name].x), y: value(s0[name].y, s1[name].y, s2[name].y, s3[name].y) }

    p = Object.assign({}, s1)
    p.center      = point('center')
    p.rear_wheel  = point('rear_wheel')
    p.front_wheel = point('front_wheel')
    p.engine_rpm  = value(s0.engine_rpm, s1.engine_rpm, s2.engine_rpm, s3.engine_rpm)
    # (a rotation matrix again: the scripts read it, ex. acos in Game.GetPlayerAngle)
    c = value(s0.frame_rot[0], s1.frame_rot[0], s2.frame_rot[0], s3.frame_rot[0])
    d = value(s0.frame_rot[2], s1.frame_rot[2], s2.frame_rot[2], s3.frame_rot[2])
    l = Math.sqrt(c * c + d * d) || 1
    p.frame_rot   = [c / l, -d / l, d / l, c / l]
    for name in (if s1.dir == 1 then RIDER else RIDER_LEFT) when s0[name] && s1[name] && s2[name] && s3[name]
      p[name] = point(name)
    p.game_time = time
    p


# A ghost (or the watched bike) from an official X-Moto replay
class OfficialGhost

  JUMP = 5.0 # INTERPOLATION_MAXIMUM_SPACE (FileGhost::updateToTime)

  constructor: (level, replay, transparent = true, options = {}) ->
    @level       = level
    @replay      = replay
    @official    = true
    @transparent = transparent
    @options     = options
    @moto        = @new_moto()

  new_moto: ->
    new Moto(@level, @transparent, => new ReplayBikePhysics(@replay, @options))

  init: ->
    @moto.init()
    @reset_events()
    @diff_to_player = 0 # (FileGhost::initLastToTakeEntities)

  # FileGhost::initLastToTakeEntities: the times the replay took the strawberries
  taken_times: ->
    entities = @level.entities
    @taken ?= (e.time for e in @replay.events when e.type == 'EntityDestroyed' && entities.find(e.id)?.typeid == 'Strawberry')

  # FileGhost::updateDiffToPlayer: the time of the last strawberry of the
  # player minus the time of the same strawberry of the ghost (unchanged if it
  # didn't take as many)
  update_diff_to_player: (player_times) ->
    n     = player_times.length
    taken = @taken_times()
    return if n == 0 || taken.length < n
    @diff_to_player = player_times[n - 1] - taken[n - 1]

  reload: ->
    @moto.destroy()
    @moto = @new_moto()
    @init()

  # Back to the start of the replay, with the same sprites (ReplayPlayer)
  rewind: ->
    @moto.rewind()
    @reset_events()

  reset_events: ->
    @passed = 0
    @moving_blocks = ({ id: m.id, states: m.states, read: 0 } for m in @replay.moving_blocks || [])

  move: ->
    @moto.move({})
    physics = @moto.physics

    # a jump (a teleportation): not drawn between the 2 steps, like X-Moto
    # doesn't interpolate the states that are too far
    a = @moto.previous.center
    b = @moto.current.center
    @moto.previous = @moto.current if Math.hypot(b.x - a.x, b.y - a.y) >= JUMP

    if physics.ended && !@moto.finished && !@moto.dead
      if @replay.finished
        @moto.finish()
        @moto.end_time = @replay.finish_time
        # the watched replay reaches the end: the sound of the end of the
        # level (X-Moto plays none when it shows a replay)
        @level.sounds.play_theme_sound('EndOfLevel', @moto.sound_options()) if @moto == @level.scene.player()
      else
        @moto.dead     = true
        @moto.end_time = physics.state.game_time
        physics.kill()

    @execute_events() if @moto == @level.scene.player()

  # FileGhost::execReplayEvents: the watched replay plays the events of the
  # level (those of the step before)
  execute_events: ->
    events = @replay.events
    scene  = @level.scene
    while @passed < events.length && events[@passed].time < scene.time
      scene.apply_event(events[@passed])
      @passed++

    # (a move in time of ReplayPlayer: only at its end, they only depend on the time)
    @apply_moving_blocks(scene.time) if !@level.silent

  # The physics blocks where the replay recorded them (format 3), interpolated
  # in between (execReplayEvents: SetBlockPos, SetBlockRotation)
  apply_moving_blocks: (time) ->
    blocks = @level.blocks
    for m in @moving_blocks when m.states.length
      block = blocks.by_id[m.id]
      continue if !block
      m.read++ while m.read < m.states.length && m.states[m.read].time < time
      if m.read >= m.states.length
        # (after its last state: there, once, if a move in time skipped it)
        if !m.last_applied
          s = m.states[m.states.length - 1]
          blocks.set_block_position(block, s.x, s.y)
          blocks.set_block_rotation(block, s.rotation)
          m.last_applied = true
        continue

      s = m.states[m.read]
      if s.time == time
        blocks.set_block_position(block, s.x, s.y)
        blocks.set_block_rotation(block, s.rotation)
      else if m.read > 0
        p = m.states[m.read - 1]
        t = F((time - p.time) / (s.time - p.time))
        blocks.set_block_position(block, F(p.x + F(F(s.x - p.x) * t)), F(p.y + F(F(s.y - p.y) * t)))
        blocks.set_block_rotation(block, OfficialGhost.interpolate_angle(p.rotation, s.rotation, t))

  # interpolateAngle (helpers/VMath.cpp)
  @interpolate_angle: (r1, r2, t) ->
    turn = (a, b) -> (a - b >= 0 && a - b < Math.PI) || (b - a >= 0 && b - a < Math.PI)
    return F(r1 + F(F(r2 - r1) * t)) if turn(r1, r2)
    r1 += 2 * Math.PI while r1 < 0
    r2 += 2 * Math.PI while r2 < 0
    r1 -= 2 * Math.PI while r1 > 2 * Math.PI
    r2 -= 2 * Math.PI while r2 > 2 * Math.PI
    if !turn(r1, r2)
      if r1 - r2 > 0 then r2 += 2 * Math.PI else r1 += 2 * Math.PI
    F(r1 + (r2 - r1) * t)

  update: ->
    @moto.update()
