AABB = planck.AABB

class Camera

  # Parallax factors are clamped to place layers at a finite depth: 0.05 is 19x
  # farther than the level plane, 5 is 80% of the way from the plane to the camera.
  MIN_PARALLAX = 0.05
  MAX_PARALLAX = 5.0

  # Mouse orbit (depth view): hold the mouse button on the canvas and drag to
  # turn the camera around the moto; it comes back when the button is released.
  ORBIT_DEGREES_PER_PIXEL = 0.15
  ORBIT_MAX_YAW           = 25 # narrow: enough to see the depth, without
  ORBIT_MAX_PITCH         = 15 # showing the borders of the layers
  ORBIT_RETURN_TIME       = 0.35 # seconds (time constant)
  ORBIT_PIVOT_ANGLE       = 4    # degrees of orbit to fully pivot on the moto

  # Automatic zoom (Constants.automatic_scale): the camera zooms out a little
  # with the speed, and comes back faster when the moto slows down
  AUTO_ZOOM_MAX   = 0.2  # zooms out up to 20% (sees 20% more of the level)...
  AUTO_ZOOM_SPEED = 25   # ...at this speed (m/s) and above
  AUTO_ZOOM_OUT   = 1.0  # seconds (time constant) to zoom out
  AUTO_ZOOM_IN    = 0.4  # seconds to come back

  # Intro (camera effect, Constants.camera_effects.intro): at the start of a
  # level, the camera flies from the end of the level back to the moto, turned
  # and zoomed out a bit. The ride (physics, chrono) starts at its end; any key
  # or click skips it.
  INTRO_MIN_TIME  = 2.5  # seconds
  INTRO_MAX_TIME  = 4.5
  INTRO_SPEED     = 40   # units per second (longer levels: faster, up to INTRO_MAX_TIME)
  INTRO_YAW       = 22   # degrees at the start of the intro
  INTRO_PITCH     = 10
  INTRO_ZOOM_OUT  = 0.35 # zooms out by up to 35% in the middle of the flight

  constructor: (level) ->
    @level   = level
    @options = level.options

    # level unities * scale = pixels
    @scale =
      x: Constants.default_scale.x
      y: Constants.default_scale.y

    # x and y translate on the target view
    @translate =
      x: 0
      y: 0

    @aabb = new AABB()

    @effects = new CameraEffects(this) # shake, tilt, speed field of view (depth view only)
    @view    = null                    # current perspective view (null = flat)

  init: ->
    # The zoom follows the game (automatic_scale); the player can only change it
    # with the mouse wheel in debug mode
    if Constants.manual_scale && Constants.debug
      @init_scroll()

    @init_orbit()

    if Constants.debug_culling
      @culling = Render.lines('culling (window)')
      @culling.set_alpha(0.2)
      @level.layers.translate_layer.add(@culling)

    @compute_aabb()

  # New ride (restart): default zoom, no look-ahead nor effects left from the previous one
  reset: ->
    @end_intro() if @intro
    @scale.x     = Constants.default_scale.x
    @scale.y     = Constants.default_scale.y
    @translate.x = 0
    @translate.y = 0
    @effects.reset()

  active_object: ->
    if @level.options.playable
      @level.moto.body
    else
      @level.ghosts.player.moto.body

  move: ->
    if Constants.automatic_scale
      velocity = @active_object().getLinearVelocity()
      speed    = Math2D.distance_between_points({x: 0, y: 0}, velocity)
      target   = Constants.default_scale.x / (1.0 + AUTO_ZOOM_MAX * Math.min(1.0, speed / AUTO_ZOOM_SPEED)) * @effects.crash_zoom()
      time     = if target < @scale.x then AUTO_ZOOM_OUT else AUTO_ZOOM_IN
      blend    = 1.0 - Math.exp(-@level.physics.step_ms / 1000.0 / time)

      @scale.x += (target - @scale.x) * blend
      @scale.y  = @scale.x * Constants.default_scale.y / Constants.default_scale.x

      @translate.x = @translate.x * 0.97 + velocity.x/3.0 * 0.03
      @translate.y = @translate.y * 0.99 + velocity.y/3.0 * 0.01

    @effects.step(@level.physics.step_ms / 1000.0) if @depth_enabled()

    @compute_aabb()

  # DEPTH (Three.js)
  #
  # The level plane (z = 0) is seen by a perspective camera at `view_distance`.
  # A layer moving at `parallax` times the camera speed is placed at the depth
  # where perspective gives this exact parallax:
  #
  #   z = distance * (1 - 1 / parallax)   (parallax < 1 => behind, > 1 => in front)
  #
  # and scaled by (distance - z) / distance around the screen center, so that it
  # keeps its size on screen. With the camera at rest, the result is identical
  # to the flat rendering (parallax still comes from the layer positions below),
  # but moving/rotating the camera now shows the real depth between layers.

  depth_enabled: ->
    Constants.depth

  # Distance (pixels) between the camera and the level plane, for a field of view
  # (default: the base one, used to place the layers; effects can widen the
  # actual field of view, which moves the camera closer: dolly zoom)
  view_distance: (fov = Constants.camera.fov) ->
    (@options.height / 2) / Math.tan(fov / 2 * Math.PI / 180)

  # Perspective view of this frame: base camera + effects (null = flat).
  # Called once per frame, before the elements are updated.
  update_view: ->
    @view = if @depth_enabled() then @effects.view() else null
    @apply_intro_view() if @view && @intro
    @apply_orbit() if @view

  # INTRO

  intro_enabled: ->
    @options.playable && @options.intro != false && @effects.enabled() && Constants.camera_effects.intro > 0

  start_intro: ->
    return unless @intro_enabled()

    end = @level.entities.list.find((entity) -> entity.typeid == 'EndOfLevel')
    return unless end

    start    = @target()
    distance = Math.hypot(end.position.x - start.x, end.position.y - start.y)
    duration = Math.min(INTRO_MAX_TIME, Math.max(INTRO_MIN_TIME, distance / INTRO_SPEED))

    @intro =
      from:     { x: end.position.x, y: end.position.y }
      start:    performance.now()
      duration: duration * 1000
      progress: 0
      skip:     => @end_intro()

    document.addEventListener('keydown',     @intro.skip)
    document.addEventListener('pointerdown', @intro.skip)

  # Each frame during the intro (the physics doesn't run)
  update_intro: ->
    @intro.progress = Math.min(1, (performance.now() - @intro.start) / @intro.duration)
    return @end_intro() if @intro.progress >= 1

    # Zoomed out in the middle of the flight
    zoom     = 1 - INTRO_ZOOM_OUT * Math.sin(Math.PI * @intro_ease())
    @scale.x = Constants.default_scale.x * zoom
    @scale.y = Constants.default_scale.y * zoom
    @compute_aabb()

  end_intro: ->
    document.removeEventListener('keydown',     @intro.skip)
    document.removeEventListener('pointerdown', @intro.skip)
    @intro   = null
    @scale.x = Constants.default_scale.x
    @scale.y = Constants.default_scale.y
    @compute_aabb()
    @level.physics.resume()
    @level.init_timer()

  # Smooth start and end of the flight (0..1)
  intro_ease: ->
    k = @intro.progress
    k * k * (3 - 2 * k)

  apply_intro_view: ->
    rest = 1 - @intro_ease()
    @view.yaw   += INTRO_YAW   * rest
    @view.pitch += INTRO_PITCH * rest

  # MOUSE ORBIT

  init_orbit: ->
    @orbit  = { yaw: 0, pitch: 0, dragging: false, last: null, time: null }
    canvas  = @level.renderer.canvas
    canvas.style.cursor = 'grab'

    move = (event) =>
      @orbit.yaw   -= (event.clientX - @orbit.last.x) * ORBIT_DEGREES_PER_PIXEL
      @orbit.pitch += (event.clientY - @orbit.last.y) * ORBIT_DEGREES_PER_PIXEL
      @orbit.yaw    = Math.max(-ORBIT_MAX_YAW,   Math.min(ORBIT_MAX_YAW,   @orbit.yaw))
      @orbit.pitch  = Math.max(-ORBIT_MAX_PITCH, Math.min(ORBIT_MAX_PITCH, @orbit.pitch))
      @orbit.last   = { x: event.clientX, y: event.clientY }

    release = =>
      @orbit.dragging     = false
      canvas.style.cursor = 'grab'
      window.removeEventListener('mousemove', move)
      window.removeEventListener('mouseup',   release)

    canvas.addEventListener('mousedown', (event) =>
      return unless event.button == 0 && @depth_enabled()
      event.preventDefault() # no text selection while dragging
      @orbit.dragging     = true
      @orbit.last         = { x: event.clientX, y: event.clientY }
      canvas.style.cursor = 'grabbing'
      window.addEventListener('mousemove', move)
      window.addEventListener('mouseup',   release)
    )

  # Adds the orbit to the view: the camera turns around the moto (the view
  # pivots on it as soon as the orbit starts), and smoothly comes back once
  # the mouse button is released.
  apply_orbit: ->
    now   = performance.now()
    dt    = if @orbit.time? then Math.min(0.1, (now - @orbit.time) / 1000) else 0
    @orbit.time = now

    unless @orbit.dragging
      factor        = Math.exp(-dt / ORBIT_RETURN_TIME)
      @orbit.yaw   *= factor
      @orbit.pitch *= factor
      @orbit.yaw = @orbit.pitch = 0 if Math.abs(@orbit.yaw) + Math.abs(@orbit.pitch) < 0.01

    @view.yaw   += @orbit.yaw
    @view.pitch += @orbit.pitch

    # (the crash camera turns too, see CameraEffects)
    angle = Math.abs(@orbit.yaw) + Math.abs(@orbit.pitch) + @effects.crash_angle()
    return if angle == 0 || @intro

    # Pivot on the moto (it can be off-center with the look-ahead): offset of the
    # moto from the screen center, in pixels
    moto   = @active_object().getPosition()
    t      = @target()
    weight = Math.min(1, angle / ORBIT_PIVOT_ANGLE)
    @view.x += weight * (moto.x - t.x) *  @scale.x
    @view.y += weight * (moto.y - t.y) * -@scale.y

  view_angles: ->
    return 0 unless @view
    Math.abs(@view.yaw) + Math.abs(@view.pitch) + Math.abs(@view.roll)

  # { z, scale } of a layer moving at `parallax` times the camera speed
  depth_for_parallax: (parallax) ->
    return { z: 0, scale: 1 } unless @depth_enabled()

    parallax = Math.min(Math.max(parallax, MIN_PARALLAX), MAX_PARALLAX)
    distance = @view_distance()
    z        = distance * (1 - 1 / parallax)

    { z: z, scale: (distance - z) / distance }

  # Margin (in the layer's pixels, on each side of the screen) needed by a
  # screen-sized layer at `depth` (the sky) to fill the view of a rotated or
  # shaken camera.
  screen_margin: (depth) ->
    return 0 unless @view

    distance   = @view_distance(@view.fov)
    half_diag  = Math.sqrt(@options.width * @options.width + @options.height * @options.height) / 2
    view_angle = Math.min(Math.atan(half_diag / distance) + @view_angles() * Math.PI / 180, 85 * Math.PI / 180)
    margin     = distance * Math.tan(view_angle) - Math.min(@options.width, @options.height) / 2
    margin    += Math.abs(@view.x) + Math.abs(@view.y)

    # The layer looks smaller when the camera is closer than the base distance (wider field of view)
    on_screen_scale = distance / (distance - depth.z) * depth.scale
    margin / on_screen_scale

  # A rotated camera (or a wider field of view) sees more of the level: grow the culling AABBs
  view_margin: ->
    return 1.0 unless @view

    fov_ratio = Math.tan(@view.fov / 2 * Math.PI / 180) / Math.tan(Constants.camera.fov / 2 * Math.PI / 180)
    margin    = (1.0 + Math.min(2.0, @view_angles() / 15.0)) * Math.max(1.0, fov_ratio)

    # 2.5D blocks: their walls (and background blocks) go back and appear inside the screen near the borders
    margin *= 1.0 + 2 * (Constants.extrude.depth + Constants.extrude.background) / @view_distance() if Constants.extrude.enabled && @options.extrude != false
    margin

  update: ->
    @level.renderer.set_view(@view)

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

      # Screen center, zoom, then camera target at the center
      @level.layers.scale_layer.set_position(@options.width / 2, @options.height / 2)
      @level.layers.scale_layer.set_scale(@scale.x, -@scale.y)
      @level.layers.translate_layer.set_position(-t.x, -t.y)
      @level.layers.update_background_depth(t)

      # Containers for parallax scale/translate transforms
      delta_x     = 5 # Special delta so that x parallax is exactly the same as original XMOTO
      level_left  = @level.limits.player.left + delta_x
      level_top   = @level.limits.player.top
      aabb_factor = (if Constants.debug_culling then 0.6 else 1.0) * @view_margin()

      for parallax, i in @level.layers.list
        scale_layer     = @level.layers.parallax_scale_layers[i]
        translate_layer = @level.layers.parallax_translate_layers[i]

        scale_layer.set_position(@options.width / 2, @options.height / 2)

        # Blend between the camera's current scale and the default scale based on
        # parallax depth (z). z=1 (parallax=1,1) follows the camera zoom like the
        # main level; z=0 (distant parallax) keeps a constant default scale.
        z = (parallax.x + parallax.y) / 2.0
        effective_scale_x = z * @scale.x + (1.0 - z) * Constants.default_scale.x
        effective_scale_y = z * @scale.y + (1.0 - z) * Constants.default_scale.y

        # Real depth of the layer (and its perspective compensation), from its
        # horizontal parallax: some levels use a much smaller vertical factor to
        # keep a layer still vertically (ex. Green Hill: x = 0.2, y = 0.02)
        depth = @depth_for_parallax(parallax.x)
        scale_layer.set_depth(depth.z)
        scale_layer.set_scale(effective_scale_x * depth.scale, -effective_scale_y * depth.scale)

        # Half-viewport in this parallax layer's world coords, derived from its
        # effective scale (NOT the default scale — each layer has its own zoom).
        half_w = @options.width  / (2.0 * effective_scale_x)
        half_h = @options.height / (2.0 * Math.abs(effective_scale_y))

        # Centre of the parallax viewport, in world coords.
        # Anchored to the level's top-left corner so that parallax=1 matches the
        # main level (centre = target) and parallax=0 stays frozen there.
        # The Y has an extra (1-parallax.y) * half_h correction because parallax
        # layers anchor at the viewport TOP edge, not its centre.
        cx = level_left + parallax.x * (t.x - level_left)
        cy = level_top  + parallax.y * (t.y - level_top) - half_h * (1.0 - parallax.y)

        translate_layer.set_position(-cx, -cy)

        # Per-layer AABB in world coords, used by blocks/edges for visibility culling.
        # Centre matches the parallax viewport centre; size matches its effective scale.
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
        @culling.set_position(t.x, t.y)

  # must be something with x and y values
  target: ->
    options  = @level.options
    position = @active_object().getPosition()

    adjusted_position =
      x: position.x + @translate.x
      y: position.y + @translate.y + 0.25

    # Intro: flying from the end of the level to the moto
    if @intro
      k = @intro_ease()
      adjusted_position =
        x: @intro.from.x + (adjusted_position.x - @intro.from.x) * k
        y: @intro.from.y + (adjusted_position.y - @intro.from.y) * k

    adjusted_position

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

      # zoom / dezoom
      @scale.x += (@scale.x/200) * delta
      @scale.y += (@scale.y/200) * delta

      # boundaries
      min_limit_x = Constants.default_scale.x / 2
      min_limit_y = Constants.default_scale.y / 2

      max_limit_x = Constants.default_scale.x * 2
      max_limit_y = Constants.default_scale.y * 2

      @scale.x = min_limit_x if @scale.x < min_limit_x
      @scale.y = min_limit_y if @scale.y > min_limit_y

      @scale.x = max_limit_x if @scale.x > max_limit_x
      @scale.y = max_limit_y if @scale.y < max_limit_y

      return event.preventDefault() && false # defensive for old browsers

    # Add scroll to game div container
    container = $(@level.options.container)[0]
    container.addEventListener('DOMMouseScroll', scroll, false)
    container.addEventListener('mousewheel',     scroll, false)

  compute_aabb: ->
    factor = (if Constants.debug_culling then 0.6 else 1.0) * @view_margin()

    size_x =   @options.width  * factor / @scale.x
    size_y = - @options.height * factor / @scale.y

    t = @target()

    half_w = size_x / 2
    half_h = size_y / 2

    @aabb.lowerBound.set(t.x - half_w, t.y - half_h)
    @aabb.upperBound.set(t.x + half_w, t.y + half_h)
