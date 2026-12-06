class Sky

  # XMoto scrolls each sky layer by one texture every N seconds
  # Keep the 25:15 base:drift ratio to match the original
  @SKY_WIND   = 25 # seconds — base sky
  @DRIFT_WIND = 15 # seconds — drift layer

  # Should we remove this? To compensate camera zoom but we don't use it anymore
  @FOV_COMPENSATION  = 0.5

  constructor: (level) ->
    @level   = level
    @assets  = level.assets
    @options = level.options

  parse: (xml) ->
    xml_sky = $(xml).find('level info sky')

    @name = xml_sky.text() || 'sky1'

    @color =
      r: @parse_color(xml_sky, 'color_r')
      g: @parse_color(xml_sky, 'color_g')
      b: @parse_color(xml_sky, 'color_b')
      a: @parse_color(xml_sky, 'color_a')

    @drift_color =
      r: @parse_color(xml_sky, 'driftColor_r')
      g: @parse_color(xml_sky, 'driftColor_g')
      b: @parse_color(xml_sky, 'driftColor_b')
      a: @parse_color(xml_sky, 'driftColor_a')

    @zoom       = @parse_float(xml_sky.attr('zoom'),      1.0)
    @drift_zoom = @parse_float(xml_sky.attr('driftZoom'), 1.0)
    @offset     = @parse_float(xml_sky.attr('offset'),    0.015)
    @drifted    = xml_sky.attr('drifted') == 'true'     # Enable the secondary scrolling drift layer
    @blend_name = xml_sky.attr('BlendTexture') || @name # Empty => the drift layer reuses the sky texture
    @use_params = xml_sky.attr('use_params') == 'true'  # Not found in C++ code, can be ignored

    # Apply legacy values for some skies if no advanced options are used.
    if !@has_advanced_options(xml_sky)
      @apply_old_xmoto_values()

    # Get texture filenames from theme (can be animated!)
    # (1) For sky
    sky_params = @assets.theme.texture_params(@name)

    if !sky_params
      console.error("XMoto error: sky texture \"#{@name}\" was not found in the theme, falling back to sky1.")
      @name      = 'sky1'
      sky_params = @assets.theme.texture_params(@name)

    if sky_params.frames_count
      @sky_frames_count = sky_params.frames_count
      @sky_delay        = sky_params.delay
      @sky_filenames    = @texture_names(sky_params)
    else
      @sky_filenames = [sky_params.file]

    # (2) For drifted sky
    drifted_sky_params = @assets.theme.texture_params(@blend_name)

    if !drifted_sky_params
      console.error("XMoto error: sky blend texture \"#{@blend_name}\" was not found in the theme, falling back to sky1.")
      @blend_name         = 'sky1'
      drifted_sky_params = @assets.theme.texture_params(@blend_name)

    if drifted_sky_params.frames_count
      @drifted_sky_frames_count = drifted_sky_params.frames_count
      @drifted_sky_delay        = drifted_sky_params.delay
      @drifted_sky_filenames    = @texture_names(drifted_sky_params)
    else
      @drifted_sky_filenames = [drifted_sky_params.file]

    return this

  # Detect if XMoto should fallback to the legacy per-texture presets (XMoto Level.cpp: v_useAdvancedOptions).
  has_advanced_options: (xml_sky) ->
    ['zoom', 'offset', 'color_r', 'color_g', 'color_b', 'color_a', 'drifted', 'BlendTexture'].some((attr) ->
      xml_sky.attr(attr)?
    )

  # Specific xmoto values for certain skies (only if no advanced options are used)
  # => https://github.com/xmoto/xmoto/blob/539984a84e8b1ad6f1ab7f90f92e5af9c9878e1c/src/xmscene/SkyApparence.cpp#L46
  apply_old_xmoto_values: ->
    switch @name
      when 'sky1'
        @zoom = 2.0
      when 'sky2'
        @zoom = 1.53
      when 'Sky2Drift'
        @zoom        = 1.53
        @drift_zoom  = 1.17
        @drifted     = true
        @color       = { r: 128, g: 128, b: 128, a: 128 }
        @drift_color = { r: 255, g: 128, b: 128, a: 128 }

  load_assets: ->
    # static/animated files for both skies
    for sky_filename in @sky_filenames.concat(@drifted_sky_filenames)
      @assets.textures.push(sky_filename)

  init: ->
    @init_graphics()

  init_graphics: ->
    # Fixed on the root level of stage (not influenced by the camera scale/translation),
    # placed at the deepest depth around the screen center (see update_depth)
    @depth_group  = Render.group('sky - depth')
    @center_group = Render.group('sky - center')
    @depth_group.add(@center_group)
    @level.stage.add_at(@depth_group, 0)

    @init_sky()
    @init_drifting_sky() if @drifted

  init_sky: ->
    @sky = @create_layer(@sky_filenames, @zoom, @color, 'normal', @sky_frames_count, @sky_delay)
    @sky.graphics.set_label("sky")

    @center_group.add(@sky.graphics)

  # Second tiling texture drifting over the sky (moving clouds / atmosphere).
  init_drifting_sky: ->
    # Additive so the drift combines with the sky instead of hiding it
    @drift = @create_layer(@drifted_sky_filenames, @drift_zoom, @drift_color, 'add', @drifted_sky_frames_count, @drifted_sky_delay)
    @drift.graphics.set_label("sky drift")

    @center_group.add(@drift.graphics) # Just above the sky, below the game world

  # Average color of the sky ({ r, g, b } 0..1, with its tint), for the fog
  average_color: ->
    image  = @assets.get(@sky_filenames[0])
    canvas = document.createElement('canvas')
    canvas.width  = 16
    canvas.height = 16
    context = canvas.getContext('2d', { willReadFrequently: true })
    context.drawImage(image, 0, 0, 16, 16)
    pixels = context.getImageData(0, 0, 16, 16).data

    sum = { r: 0, g: 0, b: 0 }
    for i in [0...pixels.length] by 4
      sum.r += pixels[i]
      sum.g += pixels[i + 1]
      sum.b += pixels[i + 2]

    count = pixels.length / 4
    r: sum.r / count / 255 * @color.r / 255
    g: sum.g / count / 255 * @color.g / 255
    b: sum.b / count / 255 * @color.b / 255

  create_layer: (filenames, zoom, color, blend, frames_count, delay) ->
    images = (@assets.get(name) for name in filenames)

    # Tint (alpha is ignored in original code)
    graphics:        Render.tiling(images, @options.width, @options.height, { tint: Render.color(color), blend: blend })
    base_tile_size:  zoom * @options.width # XMoto maps 1/zoom tiles across the window width
    tile_size:       null # (see update_layer)
    texture_width:   images[0].width
    frames_count:    frames_count
    delay:           delay
    animation_start: performance.now()

  update: ->
    ctx = @level.debug_ctx
    now = performance.now()

    if Constants.debug_physics
      ctx.beginPath()
      ctx.moveTo(@options.width, @options.height)
      ctx.lineTo(0,              @options.height)
      ctx.lineTo(0,              0)
      ctx.lineTo(@options.width, 0)
      ctx.closePath()

      ctx.fillStyle = "#222228"
      ctx.fill()
    else
      @update_depth()
      @update_sky(now)
      @update_drifting_sky(now) if @drifted

  # Deepest layer of the level (no-op in flat rendering)
  update_depth: ->
    depth = @depth = @level.camera.depth_for_parallax(0)

    @depth_group.set_position(@options.width / 2, @options.height / 2)
    @depth_group.set_scale(depth.scale, depth.scale)
    @depth_group.set_depth(depth.z)
    @center_group.set_position(-@options.width / 2, -@options.height / 2)

  update_sky: (now) ->
    # Only skies that are drifted get the constant "wind". Classic skies just track the camera.
    wind_period = if @drifted then Sky.SKY_WIND else undefined
    @update_layer(@sky, now, wind_period)

  update_drifting_sky: (now) ->
    # Drifted skies always have the wind
    @update_layer(@drift, now, Sky.DRIFT_WIND)

  # wind_period: seconds to scroll one texture tile (undefined = no wind)
  update_layer: (layer, now, wind_period) ->
    # Screen + margin on each side, so that a rotated camera never sees the borders
    # (screen size changes when going in/out fullscreen)
    margin = @level.camera.screen_margin(@depth)
    layer.graphics.set_position(-margin, -margin)
    layer.graphics.set_size(@options.width + 2 * margin, @options.height + 2 * margin)

    # On-screen size of one texture tile: bigger with the zoom of the level (full
    # screen, browser zoom in full screen, see Level.set_scale), like the level
    tile_px = layer.base_tile_size * @level.window_zoom
    unless tile_px == layer.tile_size
      layer.tile_size = tile_px
      layer.graphics.set_tile_scale(tile_px / layer.texture_width)

    target   = @level.camera.target()
    parallax = @offset * tile_px * Sky.FOV_COMPENSATION  # camera parallax factor
    wind     = if wind_period then now / 1000.0 * tile_px / wind_period else 0

    # camera position + parallax + wind (right → left).
    # Tiles start at the top-left corner, moved by the margin: shift them back.
    layer.graphics.set_tile_offset(-target.x * parallax - wind + margin, -target.y * parallax - margin)

    if layer.frames_count
      layer.graphics.set_frame(Render.frame_index(now, layer.animation_start, layer.delay, layer.frames_count))

  texture_names: (texture_params) ->
    for frame_i in [0..texture_params.frames_count - 1]
      "#{texture_params.file_base}#{(frame_i/100.0).toFixed(2).toString().substring(2)}.#{texture_params.file_extension}"

  parse_color: (xml_sky, name) ->
    value = $(xml_sky).attr(name)
    if value? then parseInt(value) else 255 # to manage that if NaN => 255, but if 0 => 0

  parse_float: (value, fallback) ->
    if value? then parseFloat(value) else fallback
