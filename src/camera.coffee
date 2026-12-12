class Camera

  DEBUG_CULLING = 0.6 # debug_culling: share of the screen that counts as seen (see update)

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
  AUTO_ZOOM_MAX   = 0.5  # zooms out up to 50% (sees 50% more of the level)...
  AUTO_ZOOM_SPEED = 20   # ...at this speed (m/s) and above
  AUTO_ZOOM_OUT   = 1.0  # seconds (time constant) to zoom out
  AUTO_ZOOM_IN    = 0.4  # seconds to come back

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

    @followed      = null           # body followed by the camera (see follow)
    @switch_offset = { x: 0, y: 0 } # left of the glide from the previously followed body
    @previous      = null           # scale, translate and switch_offset before the last physics step (see drawn)

    @effects = new CameraEffects(this) # shake, tilt, speed field of view (depth view only)
    @view    = null                    # current perspective view (null = flat)

  init: ->
    # The zoom follows the game (automatic_scale); the player can only change it
    # with the mouse wheel in debug mode
    if Constants.manual_scale && Constants.debug
      @init_scroll()

    @init_orbit()

  # New ride (restart): default zoom, no look-ahead nor effects left from the previous one
  reset: ->
    @scale.x     = Constants.default_scale.x
    @scale.y     = Constants.default_scale.y
    @translate.x = 0
    @translate.y = 0
    @followed      = null
    @switch_offset = { x: 0, y: 0 }
    @previous      = null
    @effects.reset()

  # Followed body: the moto, then the rider once he's dead (the switch is smooth, see follow)
  active_object: ->
    moto = if @level.options.playable then @level.moto else @level.ghosts.player.moto
    if moto.dead then moto.rider.torso else moto.body

  # When the followed body changes, the camera glides from the old one to the new one
  SWITCH_TIME = 0.25 # seconds (time constant)

  follow: ->
    followed = @active_object()
    if @followed && followed != @followed
      from = @level.physics.position(@followed)
      to   = @level.physics.position(followed)
      for offset in [@switch_offset, @previous?.switch_offset] when offset
        offset.x += from.x - to.x
        offset.y += from.y - to.y
    @followed = followed

  # Called on each physics step
  move: ->
    @follow()
    @previous =
      scale:         { x: @scale.x,         y: @scale.y }
      translate:     { x: @translate.x,     y: @translate.y }
      switch_offset: { x: @switch_offset.x, y: @switch_offset.y }

    decay = Math.exp(-@level.physics.step_ms / 1000.0 / SWITCH_TIME)
    @switch_offset.x *= decay
    @switch_offset.y *= decay

    if Constants.automatic_scale
      velocity = @active_object().getLinearVelocity()
      speed    = Math2D.distance_between_points({x: 0, y: 0}, velocity)
      target   = Constants.default_scale.x / (1.0 + AUTO_ZOOM_MAX * Math.min(1.0, speed / AUTO_ZOOM_SPEED))
      time     = if target < @scale.x then AUTO_ZOOM_OUT else AUTO_ZOOM_IN
      blend    = 1.0 - Math.exp(-@level.physics.step_ms / 1000.0 / time)

      @scale.x += (target - @scale.x) * blend
      @scale.y  = @scale.x * Constants.default_scale.y / Constants.default_scale.x

      @translate.x = @translate.x * 0.97 + velocity.x/3.0 * 0.03
      @translate.y = @translate.y * 0.99 + velocity.y/3.0 * 0.01

    @effects.step(@level.physics.step_ms / 1000.0) if @depth_enabled()

  # 'scale', 'translate' or 'switch_offset' between the last two physics steps,
  # to draw it: smooth at any refresh rate, like the moto (see Physics.position)
  drawn: (name) ->
    x: @level.physics.between(@previous?[name].x, @[name].x)
    y: @level.physics.between(@previous?[name].y, @[name].y)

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
    @apply_orbit() if @view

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

    angle = Math.abs(@orbit.yaw) + Math.abs(@orbit.pitch)
    return if angle == 0

    @view.yaw   += @orbit.yaw
    @view.pitch += @orbit.pitch

    # Pivot on the moto (it can be off-center with the look-ahead): offset of the
    # moto from the screen center, in pixels
    moto   = @level.physics.position(@active_object())
    t      = @target()
    scale  = @drawn('scale')
    weight = Math.min(1, angle / ORBIT_PIVOT_ANGLE)
    @view.x += weight * (moto.x - t.x) *  scale.x
    @view.y += weight * (moto.y - t.y) * -scale.y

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

  # Debug physics: the physics shapes on the debug canvas (after the sky)
  update: ->
    if Constants.debug_physics
      ctx = @level.debug_ctx

      ctx.save()

      ctx.translate(@options.width/2, @options.height/2) # Center of canvas
      ctx.scale(@scale.x, @scale.y)                      # Scale (zoom)
      ctx.translate(-@target().x, -@target().y)          # Camera on moto

      @level.physics.draw()

      ctx.restore()

  # Places the level and the parallax layers for this frame, then prepares the
  # culling (before the elements are updated: they cull with it)
  place_layers: ->
    @level.renderer.set_view(@view)

    unless Constants.debug_physics
      t     = @target()
      scale = @drawn('scale')

      # Screen center, zoom, then camera target at the center
      @level.layers.scale_layer.set_position(@options.width / 2, @options.height / 2)
      @level.layers.scale_layer.set_scale(scale.x, -scale.y)
      @level.layers.translate_layer.set_position(-t.x, -t.y)

      # Containers for parallax scale/translate transforms
      delta_x     = 5 # Special delta so that x parallax is exactly the same as original XMOTO
      level_left  = @level.limits.player.left + delta_x
      level_top   = @level.limits.player.top

      for parallax, i in @level.layers.list
        continue if parallax.level_plane # (in the level group, see Layers.assemble_layers)

        scale_layer     = @level.layers.parallax_scale_layers[i]
        translate_layer = @level.layers.parallax_translate_layers[i]

        scale_layer.set_position(@options.width / 2, @options.height / 2)

        # Blend between the camera's current scale and the default scale based on
        # parallax depth (z). z=1 (parallax=1,1) follows the camera zoom like the
        # main level; z=0 (distant parallax) keeps a constant default scale.
        z = (parallax.x + parallax.y) / 2.0
        effective_scale_x = z * scale.x + (1.0 - z) * Constants.default_scale.x
        effective_scale_y = z * scale.y + (1.0 - z) * Constants.default_scale.y

        # Real depth of the layer (and its perspective compensation), from its
        # horizontal parallax: some levels use a much smaller vertical factor to
        # keep a layer still vertically (ex. Green Hill: x = 0.2, y = 0.02)
        depth = @depth_for_parallax(parallax.x)
        scale_layer.set_depth(depth.z)
        scale_layer.set_scale(effective_scale_x * depth.scale, -effective_scale_y * depth.scale)

        # Half-height of the viewport in this parallax layer's world coords, derived from its
        # effective scale (NOT the default scale — each layer has its own zoom).
        half_h = @options.height / (2.0 * Math.abs(effective_scale_y))

        # Centre of the parallax viewport, in world coords.
        # Anchored to the level's top-left corner so that parallax=1 matches the
        # main level (centre = target) and parallax=0 stays frozen there.
        # The Y has an extra (1-parallax.y) * half_h correction because parallax
        # layers anchor at the viewport TOP edge, not its centre.
        cx = level_left + parallax.x * (t.x - level_left)
        cy = level_top  + parallax.y * (t.y - level_top) - half_h * (1.0 - parallax.y)

        translate_layer.set_position(-cx, -cy)

      # Culling: what the camera of this frame sees (the layers are placed). In
      # debug (debug_culling), only the middle of the screen counts as seen, to
      # watch the culling happen on screen.
      @level.renderer.begin_culling(if Constants.debug_culling then DEBUG_CULLING else 1)

  # must be something with x and y values
  target: ->
    @follow() # (the followed body can change during a physics step)
    position      = @level.physics.position(@followed)
    switch_offset = @drawn('switch_offset')
    translate     = @drawn('translate')

    adjusted_position =
      x: position.x + switch_offset.x + translate.x
      y: position.y + switch_offset.y + translate.y + 0.25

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
