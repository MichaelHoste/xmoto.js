AABB = planck.AABB

# Camera of the original X-Moto (src/xmscene/Camera.cpp): it looks 1.7m ahead
# of the bike in its direction, swings faster when the bike changes direction,
# zooms out at high speed ("active zoom"), and follows the knee of the rider
# when he dies, while the screen gets darker.
class Camera

  HORIZONTAL_OFFSET  = 1.7  # normal_hoffset (look ahead)
  VERTICAL_OFFSET    = 2.0  # normal_voffset (with a sideways gravity)
  CAMERA_OFFSET_X    = 0.6  # CAMERA_OFFSETX_DEFAULT
  CAMERA_OFFSET_Y    = 0.0  # CAMERA_OFFSETY_DEFAULT
  SMOOTHNESS         = 0.5  # CAMERA_SMOOTHNESS
  MOVE_SPEED         = 0.01 # v_move_camera_max
  MOVE_SPEED_FAST    = 0.05 # after a direction change
  ZOOM_DEFAULT       = 0.24 # height of the screen = 2 / zoom (meters)
  ZOOM_NO_AUTOZOOM   = 0.195
  ROTATION_SPEED     = 1.0  # degrees per frame of X-Moto (50 frames per second)
  ZOOM_FAR           = 0.18
  ZOOM_SPEED         = 0.0004
  SPEED_ZOOM_OUT     = 24.0 # km/h (BikePhysics.linear_velocity)
  SPEED_ZOOM_IN      = 15.0
  ZOOM_DELAY         = 1000 # ms above/below these speeds before zooming
  SHADE_ALPHA        = 150 / 255 # dark screen after death
  SHADE_TIME         = 0.3       # seconds

  constructor: (level) ->
    @level   = level
    @options = level.options

    # level unities * scale = pixels
    @scale =
      x: Constants.default_scale.x
      y: Constants.default_scale.y

    @aabb = new AABB()
    @reset()

  # Camera::prepareForNewLevel
  reset: ->
    @zoom           = ZOOM_DEFAULT # m_fScale (Constants.default_scale is the scale at this zoom)
    @use_zoom       = Constants.automatic_scale # active zoom (until a script changes the zoom)
    @offset         = { x: CAMERA_OFFSET_X, y: CAMERA_OFFSET_Y } # m_cameraOffsetX/Y
    @reset_rotation()
    @manual_factor ?= 1.0          # mouse wheel
    @shift          = { x: 0, y: 0 } # m_fCurrentHorizontal/VerticalScrollShift
    @recenter_fast  = true
    @previous_dir   = null
    @death_offset   = null
    @death_time     = null
    @zoom_timer_in  = 0
    @zoom_timer_out = 0
    @active_zoom    = 'none'
    @shade.alpha    = 0 if @shade
    @snap           = true # the first position is not smoothed (setScroll(false))

  init: ->
    if Constants.manual_scale && Constants.debug # (the zoom with the mouse wheel: debug mode only)
      @init_scroll()

    if Constants.debug_culling
      @culling = new PIXI.Graphics()
      @culling.label = 'culling (window)'
      @culling.alpha = 0.2
      @level.layers.translate_layer.addChild(@culling)

    # Dark screen after death (GameRenderer::_RenderScreenShadow)
    @shade = new PIXI.Graphics()
    @shade.label = 'death shade'
    @shade.rect(0, 0, 1, 1).fill(0x000000)
    @shade.alpha = 0
    @level.stage.addChild(@shade)

    @move()
    @compute_aabb()

  restart: ->
    @reset()
    @move()

  # Camera::initCamera (checkpoint): offset and zoom, the rotation stays
  init_camera: ->
    @offset       = { x: CAMERA_OFFSET_X, y: CAMERA_OFFSET_Y }
    @zoom         = if @use_zoom then ZOOM_DEFAULT else ZOOM_NO_AUTOZOOM
    @death_offset = null
    @death_time   = null
    @shade.alpha  = 0 if @shade
    @reset_active_zoom()

  reset_rotation: ->
    @rotation         = 0.0 # degrees
    @desired_rotation = 0.0
    @rotation_speed   = ROTATION_SPEED

  # SCRIPTS (Game.CameraZoom, CameraMove, SetCameraPosition, CameraRotate...)

  # Camera::desactiveActionZoom
  stop_active_zoom: ->
    if @use_zoom
      @use_zoom = false
      @zoom     = ZOOM_NO_AUTOZOOM

  script_zoom: (zoom) ->
    @stop_active_zoom()
    @zoom = Math.max(0, @zoom + zoom)

  script_move: (x, y) ->
    @stop_active_zoom()
    @offset.x += x
    @offset.y += y

  # Camera::setCameraPosition: the camera is at (x, y), and then follows the bike from there
  script_set_position: (x, y) ->
    @stop_active_zoom()
    base = @base_position()
    @offset.x = -base.x + @shift.x + x
    @offset.y = -base.y + @shift.y + y

  set_desired_rotation: (angle) ->
    @desired_rotation = angle * 180.0 / Math.PI

  set_rotation_speed: (speed) ->
    @rotation_speed = speed * 180.0 / Math.PI

  # Camera::adaptRotationAngleToGravity
  adapt_rotation_to_gravity: ->
    gravity = @active_object().physics.gravity

    if gravity.x == 0.0
      @desired_rotation = if gravity.y > 0 then 180.0 else 0.0
      return

    v_x = gravity.x
    v_y = -gravity.y

    angle = if v_x > 0.0
      if v_y > 0.0 then Math.atan(v_y / v_x) else -Math.atan(-v_y / v_x)
    else
      if v_y > 0.0 then Math.PI - Math.atan(v_y / -v_x) else Math.PI + Math.atan(-v_y / -v_x)

    angle = angle * 180.0 / Math.PI - 90.0
    @desired_rotation = Math.trunc(angle + 360.0) % 360

  # Camera::guessDesiredAngleRotation (X-Moto turns at each frame: half the speed per step)
  update_rotation: ->
    speed = @rotation_speed / 2

    if Math.abs(@desired_rotation - @rotation) <= speed * 3.0
      @rotation = @desired_rotation
      return

    if @desired_rotation < 0.0
      @desired_rotation = Math.trunc(@desired_rotation) % 360 + 360
    else if @desired_rotation >= 360.0
      @desired_rotation = Math.trunc(@desired_rotation) % 360

    diff = if @rotation > @desired_rotation then @rotation - @desired_rotation else @rotation - @desired_rotation + 360.0

    # rotate in the fastest way
    @rotation = if diff <= 180.0 then @rotation - speed + 360.0 else @rotation + speed + 360.0
    @rotation -= Math.trunc(@rotation / 360) * 360.0
  active_object: ->
    if @level.options.playable
      @level.moto
    else
      @level.ghosts.player.moto

  # The followed rider died (Camera::setPlayerDead)
  player_dead: (moto) ->
    return if moto != @active_object()
    knee          = moto.knee_position()
    center        = moto.physics.state.center
    @death_offset = { x: Math.fround(center.x - knee.x), y: Math.fround(center.y - knee.y) }
    @death_time   = @level.time

  # Every step of physics (Camera::setScroll, 100 times per second like StateScene::update)
  move: ->
    moto = @active_object()
    return if !moto || !moto.physics

    dir     = moto.physics.dir
    gravity = moto.physics.gravity

    @update_rotation()

    @recenter_fast = true if @previous_dir? && @previous_dir != dir
    @previous_dir  = dir
    move_max       = if @recenter_fast then MOVE_SPEED_FAST else MOVE_SPEED

    @update_death_offset() if moto.dead && @death_offset

    # guessDesiredCameraPosition: look ahead, in the direction of the bike
    desired_x = gravity.y * HORIZONTAL_OFFSET / 9.81
    desired_x = -desired_x if dir == -1
    desired_y = gravity.x * VERTICAL_OFFSET / 9.81
    desired_y = -desired_y if dir == 1
    desired_x = Math.max(-HORIZONTAL_OFFSET, Math.min(HORIZONTAL_OFFSET, desired_x))
    desired_y = Math.max(-VERTICAL_OFFSET,   Math.min(VERTICAL_OFFSET,   desired_y))

    @update_zoom(moto) if @use_zoom

    @recenter_fast = false if Math.abs(desired_x - @shift.x) < move_max

    for [axis, desired] in [['x', desired_x], ['y', desired_y]]
      if desired != @shift[axis]
        d = desired - @shift[axis]
        if Math.abs(d) < 0.01 || @snap
          @shift[axis] = desired
        else
          @shift[axis] += move_max * d * SMOOTHNESS

    @snap = false

    zoom     = @zoom * @manual_factor
    @scale.x = Constants.default_scale.x * zoom / ZOOM_DEFAULT
    @scale.y = Constants.default_scale.y * zoom / ZOOM_DEFAULT

    @compute_aabb()

  # The death offset fades (with the same conditions as X-Moto)
  update_death_offset: ->
    o = @death_offset

    if o.x != 0.0 && o.y != 0.0
      if Math.abs(o.x) > 0.015
        o.x += if o.x > 0.0 then -0.01 else 0.01
      else
        o.x = 0.0

    if o.y != 0.0
      if Math.abs(o.x) > 0.015
        o.y += if o.y > 0.0 then -0.01 else 0.01
      else
        o.y = 0.0

  # Camera::guessDesiredCameraZoom (once per step)
  update_zoom: (moto) ->
    speed = moto.physics.linear_velocity()

    if speed > SPEED_ZOOM_OUT
      @zoom_timer_out += 10
      @zoom_timer_in   = 0
      @active_zoom     = 'out' if @zoom_timer_out > ZOOM_DELAY
    else if speed < SPEED_ZOOM_IN
      @zoom_timer_in  += 10
      @zoom_timer_out  = 0
      @active_zoom     = 'in' if @zoom_timer_in > ZOOM_DELAY
    else
      @reset_active_zoom()

    switch @active_zoom
      when 'in'
        if @zoom <= ZOOM_DEFAULT then @zoom += ZOOM_SPEED else @reset_active_zoom()
      when 'out'
        if @zoom >= ZOOM_FAR then @zoom -= ZOOM_SPEED else @reset_active_zoom()

  reset_active_zoom: ->
    @zoom_timer_in  = 0
    @zoom_timer_out = 0
    @active_zoom    = 'none'

  update: ->
    if Constants.debug_physics
      ctx = @level.debug_ctx

      ctx.save()

      ctx.translate(@options.width/2, @options.height/2) # Center of canvas
      ctx.scale(@scale.x, @scale.y)                      # Scale (zoom)
      ctx.translate(-@target().x, -@target().y)          # Camera on moto

      @level.physics.draw()

      ctx.restore()
    else
      t = @target()

      @update_shade()

      @level.layers.scale_layer.x = @options.width  / 2
      @level.layers.scale_layer.y = @options.height / 2

      @level.layers.scale_layer.scale.x = @scale.x
      @level.layers.scale_layer.scale.y = -@scale.y
      @level.layers.scale_layer.rotation = -@rotation * Math.PI / 180 # (rotation of the camera by the scripts)

      @level.layers.translate_layer.x = -t.x
      @level.layers.translate_layer.y = t.y

      # Containers for parallax scale/translate transforms
      delta_x     = 5 # Special delta so that x parallax is exactly the same as original XMOTO
      level_left  = @level.limits.player.left + delta_x
      level_top   = @level.limits.player.top
      aabb_factor = if Constants.debug_culling then 0.6 else 1.0

      for parallax, i in @level.layers.list
        scale_layer     = @level.layers.parallax_scale_layers[i]
        translate_layer = @level.layers.parallax_translate_layers[i]

        scale_layer.x = @options.width  / 2
        scale_layer.y = @options.height / 2

        # Blend between the camera's current scale and the default scale based on
        # parallax depth (z). z=1 (parallax=1,1) follows the camera zoom like the
        # main level; z=0 (distant parallax) keeps a constant default scale.
        z = (parallax.x + parallax.y) / 2.0
        effective_scale_x = z * @scale.x + (1.0 - z) * Constants.default_scale.x
        effective_scale_y = z * @scale.y + (1.0 - z) * Constants.default_scale.y

        scale_layer.scale.x =  effective_scale_x
        scale_layer.scale.y = -effective_scale_y
        scale_layer.rotation = -@rotation * Math.PI / 180

        # Half-viewport in this parallax layer's world coords, derived from its
        # effective scale (NOT the default scale — each layer has its own zoom).
        half_w = @options.width  / (2.0 * effective_scale_x)
        half_h = @options.height / (2.0 * Math.abs(effective_scale_y))

        # Anchored to the level's top-left corner so that parallax=1 matches the
        # main level (translate=(-t.x, t.y)) and parallax=0 stays frozen there.
        # The Y has an extra (1-parallax.y) * half_h correction because parallax
        # layers anchor at the viewport TOP edge, not its centre.
        translate_layer.x = -(level_left + parallax.x * (t.x - level_left))
        translate_layer.y =   level_top  + parallax.y * (t.y - level_top) - half_h * (1.0 - parallax.y)

        # Per-layer AABB in world coords, used by blocks/edges for visibility culling.
        # Centre matches the parallax viewport centre; size matches its effective scale.
        cx = -translate_layer.x
        cy =  translate_layer.y
        hw = half_w * aabb_factor
        hh = half_h * aabb_factor

        parallax.camera_aabb ?= new AABB()
        parallax.camera_aabb.lowerBound.set(cx - hw, cy - hh)
        parallax.camera_aabb.upperBound.set(cx + hw, cy + hh)

      # Opaque culling to see where sprites are "filtered out"
      if Constants.debug_culling
        size_x = @options.width  /  @scale.x * 0.6
        size_y = @options.height / -@scale.y * 0.6

        @culling.clear()
        @culling.rect(-size_x/2, -size_y/2, size_x, size_y)
        @culling.fill(0x333333)

        @culling.x = t.x
        @culling.y = -t.y

  # Dark screen, 0.3s after the death of the rider
  update_shade: ->
    @shade.width  = @options.width
    @shade.height = @options.height

    if @death_time? && @active_object().dead
      @shade.alpha = SHADE_ALPHA * Math.min(1, (@level.time - @death_time) / 1000 / SHADE_TIME)
    else
      @shade.alpha = 0

  # Position of the camera (Camera::getCameraPositionX/Y): the bike (or the
  # knee of its dead rider), between the last 2 steps, plus the look ahead
  target: ->
    base = @base_position(true)
    {
      x: base.x - @shift.x + @offset.x
      y: base.y - @shift.y + @offset.y
    }

  # The bike, or the knee of its dead rider (-m_Scroll without the shift)
  base_position: (interpolated = false) ->
    moto = @active_object()
    if moto.dead && @death_offset
      knee = moto.knee_position(interpolated)
      { x: knee.x + @death_offset.x, y: knee.y + @death_offset.y }
    else if interpolated
      moto.position()
    else
      moto.current.center

  # If there are some issues on other systems than MacOS,
  # check this to find a solution : http://stackoverflow.com/questions/5527601/normalizing-mousewheel-speed-across-browsers
  init_scroll : ->
    scroll = (event) =>
      if event.wheelDelta
        delta = event.wheelDelta/40
      else if event.detail
        delta = -event.detail
      else
        delta = 0

      # zoom / dezoom (on top of the zoom of the camera)
      @manual_factor += (@manual_factor / 200) * delta
      @manual_factor  = Math.max(0.5, Math.min(2.0, @manual_factor))

      return event.preventDefault() && false # defensive for old browsers

    # Add scroll to game div container
    container = $(@level.options.container)[0]
    container.addEventListener('DOMMouseScroll', scroll, false)
    container.addEventListener('mousewheel',     scroll, false)

  compute_aabb: ->
    factor = if Constants.debug_culling then 0.6 else 1.0

    size_x =   @options.width  * factor / @scale.x
    size_y = - @options.height * factor / @scale.y

    t = @target()

    half_w = size_x / 2
    half_h = size_y / 2

    @aabb.lowerBound.set(t.x - half_w, t.y - half_h)
    @aabb.upperBound.set(t.x + half_w, t.y + half_h)
