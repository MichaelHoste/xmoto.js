AABB = planck.AABB

class Limits

  constructor: (level) ->
    @level  = level
    @assets = level.assets

  parse: (xml) ->
    xml_limits = $(xml).find('limits')

    # CAREFUL ! The limits on files are not real, some polygons could be outside
    # => It seems to be the limits where the player can go

    @player =
      left:   parseFloat(xml_limits.attr('left'))
      right:  parseFloat(xml_limits.attr('right'))
      top:    parseFloat(xml_limits.attr('top'))
      bottom: parseFloat(xml_limits.attr('bottom'))

    @screen =
      left:   @player.left   - 20
      right:  @player.right  + 20
      top:    @player.top    + 20
      bottom: @player.bottom - 20

    @size =
      x: @screen.right - @screen.left
      y: @screen.top   - @screen.bottom

    # Each wall is a rectangle (in Y-up world coords) — its AABB, physics polygon,
    # and Mesh are all derived from these four bounds.
    @walls = [
      { name: 'left',   left: @screen.left,  right: @player.left,   bottom: @screen.bottom, top: @screen.top    }
      { name: 'right',  left: @player.right, right: @screen.right,  bottom: @screen.bottom, top: @screen.top    }
      { name: 'bottom', left: @player.left,  right: @player.right,  bottom: @screen.bottom, top: @player.bottom }
      { name: 'top',    left: @player.left,  right: @player.right,  bottom: @player.top,    top: @screen.top    }
    ]

    # Compute AABB
    for wall in @walls
      wall.aabb = @compute_aabb(wall)

    texture        = @level.infos.border || 'dirt'
    texture_params = @assets.theme.texture_params(texture)

    if !texture_params
      console.error("XMoto error: border texture \"#{texture}\" was not found in the theme, falling back to dirt.")
      texture        = 'dirt'
      texture_params = @assets.theme.texture_params(texture)

    if texture_params.frames_count
      @frames_count  = texture_params.frames_count
      @delay         = texture_params.delay
      @texture_names = @texture_names(texture_params)
    else
      @texture_names = [texture_params.file]

    return this

  load_assets: ->
    @assets.textures.push(texture_name) for texture_name in @texture_names

  init: ->
    @init_physics()
    @init_graphics()
    @init_culling_debug()

  init_physics: ->
    ground = Constants.ground

    for wall in @walls
      vertices = [
        { x: wall.left,  y: wall.top    }
        { x: wall.left,  y: wall.bottom }
        { x: wall.right, y: wall.bottom }
        { x: wall.right, y: wall.top    }
      ]

      user_data =
        name: 'ground'

      @level.physics.create_polygon(vertices, { x: 0, y: 0 }, 0, 'static', user_data, {
        density:     ground.density,
        restitution: ground.restitution,
        friction:    ground.friction
      })

  init_graphics: ->
    images = (@assets.get(name) for name in @texture_names)

    if @frames_count
      @animation_start = performance.now()

    for wall in @walls
      # Four corners: TL, TR, BR, BL.
      corners = [
        { x: wall.left,  y: wall.top    }
        { x: wall.right, y: wall.top    }
        { x: wall.right, y: wall.bottom }
        { x: wall.left,  y: wall.bottom }
      ]

      positions = new Float32Array(8)
      uvs       = new Float32Array(8)
      uv_scale  = 64.0 / images[0].width # Same world-space UV formula as Blocks so the texture stays continuous

      for corner, i in corners
        positions[i * 2]     = corner.x
        positions[i * 2 + 1] = corner.y
        uvs[i * 2]           = uv_scale * corner.x
        uvs[i * 2 + 1]       = uv_scale * corner.y

      wall.graphic = Render.mesh(images, {
        positions: positions
        uvs:       uvs
        indices:   new Uint32Array([0, 1, 2, 0, 2, 3])
      }, {
        normal_map: Constants.lighting.normal_maps
        depth:      'front' if @level.layers.occlusion() # hides the moto inside the thickness, like blocks
      })
      wall.graphic.set_label("limit (#{wall.name})")

      @level.layers.static_level.add(wall.graphic)

      wall.sides = @build_sides(wall, corners, images, uv_scale) if @level.blocks.extrusion_enabled()

  # 2.5D: the limits have the thickness of the blocks (ex. the bottom limit is
  # the floor at the start of some levels), with side walls going back
  build_sides: (wall, corners, images, uv_scale) ->
    contour = new Float32Array(8)
    for corner, i in corners
      contour[i * 2]     = corner.x
      contour[i * 2 + 1] = corner.y

    parts = [
      images:      images
      uv_scale:    uv_scale
      v_per_pixel: uv_scale / Constants.default_scale.x
      depth:       ('wall' if @level.layers.occlusion())
    ]

    for sides in Render.walls(contour, Constants.extrude.depth, parts)
      sides.set_label("limit (#{wall.name}) (walls)")
      @level.layers.walls.add(sides)
      sides

  init_culling_debug: ->
    if Constants.debug_culling
      @culling_debug = Render.lines('culling (limits)')
      @level.layers.translate_layer.add(@culling_debug)

  update: ->
    now = performance.now()

    if !Constants.debug_physics
      for wall in @walls
        wall.graphic.set_visible(@visible(wall))
        sides.set_visible(wall.graphic.is_visible()) for sides in wall.sides ? []
        @update_animation(wall, now)

    if Constants.debug_culling
      @draw_debug_culling()

  update_animation: (wall, now) ->
    if wall.graphic.is_visible() && @frames_count
      wall.graphic.set_frame(Render.frame_index(now, @animation_start, @delay, @frames_count))
      sides.set_frame(wall.graphic.frame) for sides in wall.sides ? []

  draw_debug_culling: ->
    @culling_debug.clear()

    for wall in @walls
      if wall.graphic.is_visible()
        @culling_debug.box( # (the box tested, see visible)
          wall.aabb.lowerBound.x,
          wall.aabb.lowerBound.y,
          wall.aabb.upperBound.x - wall.aabb.lowerBound.x,
          wall.aabb.upperBound.y - wall.aabb.lowerBound.y,
          (if wall.sides then -Constants.extrude.depth else 0), 0
        )

    line_width = 0.04 * Constants.default_scale.x / @level.camera.scale.x

    @culling_debug.stroke(width: line_width, color: 0xC778C7, alpha: 0.7)

  visible: (wall) ->
    @level.renderer.sees(@level.layers.static_level, wall.aabb, (if wall.sides then -Constants.extrude.depth else 0), 0) # (seen by the camera of this frame)

  compute_aabb: (wall) ->
    aabb = new AABB()
    aabb.lowerBound.set(wall.left,  wall.bottom)
    aabb.upperBound.set(wall.right, wall.top)

    return aabb

  texture_names: (texture_params) ->
    for frame_i in [0..texture_params.frames_count - 1]
      "#{texture_params.file_base}#{(frame_i/100.0).toFixed(2).toString().substring(2)}.#{texture_params.file_extension}"
