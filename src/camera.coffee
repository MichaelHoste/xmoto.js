AABB = planck.AABB

class Camera

  # Parallax factors are clamped to place layers at a finite depth: 0.05 is 19x
  # farther than the level plane, 5 is 80% of the way from the plane to the camera.
  MIN_PARALLAX = 0.05
  MAX_PARALLAX = 5.0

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

  init: ->
    if Constants.manual_scale
      @init_scroll()

    if Constants.debug_culling
      @culling = Render.lines('culling (window)')
      @culling.set_alpha(0.2)
      @level.layers.translate_layer.add(@culling)

    @compute_aabb()

  active_object: ->
    if @level.options.playable
      @level.moto.body
    else
      @level.ghosts.player.moto.body

  move: ->
    if Constants.automatic_scale
      velocity = @active_object().getLinearVelocity()

      speed = Math2D.distance_between_points({x: 0, y: 0}, velocity)
      @scale.x = @scale.x * 0.995 + (Constants.default_scale.x / (1.0 + speed/7.5)) * 0.005
      @scale.y = @scale.y * 0.995 + (Constants.default_scale.y / (1.0 + speed/7.5)) * 0.005

      @translate.x = @translate.x * 0.97 + velocity.x/3.0 * 0.03
      @translate.y = @translate.y * 0.99 + velocity.y/3.0 * 0.01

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
    Constants.depth && @level.renderer.supports_depth

  # Distance (pixels) between the camera and the level plane
  view_distance: ->
    (@options.height / 2) / Math.tan(Constants.camera.fov / 2 * Math.PI / 180)

  # { z, scale } of a layer moving at `parallax` times the camera speed
  depth_for_parallax: (parallax) ->
    return { z: 0, scale: 1 } unless @depth_enabled()

    parallax = Math.min(Math.max(parallax, MIN_PARALLAX), MAX_PARALLAX)
    distance = @view_distance()
    z        = distance * (1 - 1 / parallax)

    { z: z, scale: (distance - z) / distance }

  # Margin (pixels, on each side of the screen) needed by a screen-sized layer
  # placed very far (the sky) to fill the view of a rotated camera.
  screen_margin: ->
    return 0 unless @depth_enabled()

    distance   = @view_distance()
    half_diag  = Math.sqrt(@options.width * @options.width + @options.height * @options.height) / 2
    angles     = Math.abs(Constants.camera.yaw) + Math.abs(Constants.camera.pitch) + Math.abs(Constants.camera.roll)
    view_angle = Math.min(Math.atan(half_diag / distance) + angles * Math.PI / 180, 85 * Math.PI / 180)

    distance * Math.tan(view_angle) - Math.min(@options.width, @options.height) / 2

  # A rotated camera sees more of the level: grow the culling AABBs
  view_margin: ->
    return 1.0 unless @depth_enabled()

    angles = Math.abs(Constants.camera.yaw) + Math.abs(Constants.camera.pitch) + Math.abs(Constants.camera.roll)
    1.0 + Math.min(2.0, angles / 15.0)

  update: ->
    @level.renderer.set_view(if @depth_enabled() then Constants.camera else null)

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

        # Real depth of the layer (and its perspective compensation)
        depth = @depth_for_parallax(z)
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
