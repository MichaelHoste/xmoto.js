class CameraEffects

  # Visual camera effects for the perspective (depth) view, added on top of
  # Constants.camera. They only change how the scene is looked at: culling,
  # sounds and parallax keep using the logical camera (Camera.target).
  #
  #  - Shake: a "trauma" value (0..1) raised by hard landings and crashes,
  #    decaying over time. An impact raises the trauma to its own level (it
  #    doesn't add up, so long impacts don't saturate). The shake amplitude is
  #    trauma², so small bumps stay subtle and big impacts are strong.
  #  - Tilt: the camera orbits a few degrees with the moto velocity, so the
  #    layers reveal their depth while riding (looking ahead when going fast).
  #  - Speed field of view: the field of view widens with speed while the level
  #    plane keeps its size (dolly zoom): far layers recede, near layers grow.
  #
  # Everything is updated on physics steps (fixed 100 steps/s) with smooth
  # deterministic noise, so effects don't depend on the frame rate, and drawn
  # between the last two steps (see Physics.between).

  # Shake (measured: riding/valleys change the velocity by up to ~1 m/s in one step,
  # hard landings and impacts by 2.5 to 5 m/s)
  LANDING_THRESHOLD = 1.0  # m/s of velocity change in one step
  LANDING_TRAUMA    = 0.18 # trauma per m/s above the threshold
  LANDING_MAX       = 0.8
  CRASH_TRAUMA      = 0.9
  TRAUMA_DECAY      = 1.3  # trauma lost per second
  SHAKE_OFFSET      = 14   # max offset (pixels)
  SHAKE_ANGLE       = 1.5  # max yaw/pitch (degrees)
  SHAKE_ROLL        = 2.5  # max roll (degrees)

  # Tilt
  TILT_YAW_PER_SPEED   = 0.35 # degrees per m/s of horizontal speed
  TILT_PITCH_PER_SPEED = 0.30 # degrees per m/s of vertical speed
  TILT_MAX_YAW         = 7
  TILT_MAX_PITCH       = 5
  TILT_SMOOTHING       = 0.6  # seconds

  # Speed field of view
  FOV_PER_SPEED  = 0.5 # degrees per m/s
  FOV_MAX        = 12  # degrees
  FOV_SMOOTHING  = 0.5 # seconds

  constructor: (camera) ->
    @camera = camera
    @level  = camera.level
    @reset()

  reset: ->
    @time     = 0
    @trauma   = 0
    @yaw      = 0
    @pitch    = 0
    @fov      = 0
    @body     = null
    @velocity = null
    @was_dead = false
    @previous = null # values before the last step

  enabled: ->
    @level.options.camera_effects != false && Constants.camera_effects.enabled

  # Called on each physics step (dt in seconds)
  step: (dt) ->
    return unless @enabled()

    @previous = { @time, @trauma, @yaw, @pitch, @fov }

    @time += dt

    body     = @camera.active_object()
    data     = body.getUserData()
    moto     = data?.moto ? data?.rider?.moto # (the rider once he's dead, see Camera.active_object)
    velocity = body.getLinearVelocity()

    # New moto (restart) or the rider after a crash: no impact from the switch
    if body != @body
      @body     = body
      @velocity = { x: velocity.x, y: velocity.y }
      @was_dead = false

    # Hard landing/impact: sudden velocity change
    delta = Math.hypot(velocity.x - @velocity.x, velocity.y - @velocity.y)
    @raise_trauma(Math.min((delta - LANDING_THRESHOLD) * LANDING_TRAUMA, LANDING_MAX)) if delta > LANDING_THRESHOLD
    @velocity.x = velocity.x
    @velocity.y = velocity.y

    # Crash
    dead = moto?.dead
    @raise_trauma(CRASH_TRAUMA) if dead && !@was_dead
    @was_dead = dead

    @trauma = Math.max(0, @trauma - TRAUMA_DECAY * dt)

    # Tilt and field of view follow the velocity (smoothed)
    strength     = Constants.camera_effects
    target_yaw   = @clamp(-velocity.x * TILT_YAW_PER_SPEED,   TILT_MAX_YAW)   * strength.tilt
    target_pitch = @clamp(-velocity.y * TILT_PITCH_PER_SPEED, TILT_MAX_PITCH) * strength.tilt
    target_fov   = Math.min(Math.hypot(velocity.x, velocity.y) * FOV_PER_SPEED, FOV_MAX) * strength.speed_fov

    @yaw   = @smooth(@yaw,   target_yaw,   TILT_SMOOTHING, dt)
    @pitch = @smooth(@pitch, target_pitch, TILT_SMOOTHING, dt)
    @fov   = @smooth(@fov,   target_fov,   FOV_SMOOTHING,  dt)

  raise_trauma: (amount) ->
    @trauma = Math.max(@trauma, Math.min(1, amount))

  # View = base camera (Constants.camera) + effects
  # { fov, yaw, pitch, roll (degrees), x, y (pixels) }
  view: ->
    base = Constants.camera
    view = { fov: base.fov, yaw: base.yaw, pitch: base.pitch, roll: base.roll, x: 0, y: 0 }

    return view unless @enabled()

    drawn  = (name) => @level.physics.between(@previous?[name], @[name])
    trauma = drawn('trauma')
    shake  = trauma * trauma * Constants.camera_effects.shake
    t      = drawn('time')

    view.fov   += drawn('fov')
    view.yaw   += drawn('yaw')   + shake * SHAKE_ANGLE  * @noise(t, 0)
    view.pitch += drawn('pitch') + shake * SHAKE_ANGLE  * @noise(t, 1)
    view.roll  +=                  shake * SHAKE_ROLL   * @noise(t, 2)
    view.x      =                  shake * SHAKE_OFFSET * @noise(t, 3)
    view.y      =                  shake * SHAKE_OFFSET * @noise(t, 4)
    view

  # Smooth deterministic noise in [-1, 1] (one channel per value)
  noise: (t, channel) ->
    phase = channel * 1.7
    (Math.sin(t * 17.3 + phase) + 0.6 * Math.sin(t * 29.1 + phase * 2.3) + 0.3 * Math.sin(t * 47.9 + phase * 3.1)) / 1.9

  # Exponential smoothing with a time constant (seconds)
  smooth: (value, target, time_constant, dt) ->
    value + (target - value) * (1 - Math.exp(-dt / time_constant))

  clamp: (value, max) ->
    Math.max(-max, Math.min(max, value))
