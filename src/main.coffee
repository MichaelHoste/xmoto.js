$.xmoto = (level_filename, options = {}) ->
  # (the same level again, with a new renderer: the gear changed the
  # antialiasing or the resolution, TouchControls)
  raw_options   = options
  $.xmoto.reload = -> $.xmoto(level_filename, raw_options)

  initialize = ->
    # the previous level stops (its music, sounds, keys), and gives back the
    # scale of the page if it was in fullscreen (load_options reads it)
    window.cancelAnimationFrame(window.game_loop)
    previous = window.xmoto_level
    previous?.destroy()
    previous?.renderer?.destroy() # (its WebGL context: a phone keeps few of them)
    window.xmoto_level = null

    options    = load_options(options)
    resolution = renderer_resolution(options)

    renderer = await PIXI.autoDetectRenderer({
      preference:            'webgl', # or 'webgpu' or 'canvas'
      width:                 options.width,
      height:                options.height,
      background:            0xFFFFFF,
      resolution:            resolution,
      autoDensity:           !!options.mobile || resolution != 1, # (the canvas keeps its size on the page)
      clearBeforeRender:     false, # No need to clear, we paint the entire canvas
      #textureGCActive:       false, # We manage texture GC manually (`renderer.gc.enabled` can be toggled)
      powerPreference:       'high-performance' # Hint for GPU power preference (WebGL & WebGPU).
      antialias:              GameSettings.get('antialiasing', options.mobile) # Way better rendering ("false" by default in Pixi, for performance): a computer, not a phone by default (GameSettings)
      #preserveDrawingBuffer: true  # Need to be true when capturing with "toDataUrl" (may have low performance impact)
      #transparent: true            # May be useful later (moto on website)
    })

    bind_render_to_dom(renderer, options)
    main_loop(level_filename, renderer, options)

  load_options = (options) ->
    defaults =

      # Selectors
      container:  '#xmoto'      # empty div where the game will be created
      loading:    '#loading'    # loading selector
      level_name: '#level-name' # level name selector

      # Size
      width:  800
      height: 600

      # Replays (official X-Moto replays, OfficialReplay)
      replays:       []    # [ { official: , follow: , name: , label: (the text under the ghost) }, ... ]
      playable:      true  # if false, just watch the replay that is followed
      exit_replay:   null  # function: the × of the bar of a watched replay (ReplayPlayer)
      mobile:        false # a phone or a tablet: the whole screen, touch controls (TouchControls, mobile.js)
      levels_block:  null  # element: the level played and the list of levels (index.html, #levels-block), at the top right of a phone (TouchControls)
      local_records: true  # best runs of the player kept in the browser (LocalRecords), with their ghost
      world_record:  null  # { time: (hundredths), player:, replay: (url) } shown under the time (time panel), its ghost (Ghosts)
      watch_replay:  null  # function('record' or 'personal'): the ▶ of a ghost in the bar (ReplayPlayer)

      # Zoom
      zoom: Constants.default_scale.x # Zoom of camera

      # Paths
      data_path: 'data' # Path of the data folder. Expected subdirectories: Levels, Textures, Themes, Sounds

    options = $.extend(defaults, options)

    Constants.default_scale =
      x:  options.zoom
      y: -options.zoom

    return options

  # The pixels drawn per pixel of the page: the ones of the screen, at most 2
  # (GameSettings: the gear of a phone, ?resolution=1.5)
  renderer_resolution = (options) ->
    GameSettings.get('resolution', options.mobile)

  bind_render_to_dom = (renderer, options) ->
    container = $(options.container)

    container.find('canvas').remove()         # Remove old canvas
    container.css('height', options.height)   # Force height of parent
    container[0].appendChild(renderer.canvas) # Add PixiJS canvas to container
    debug_canvas_html = '<canvas id="xmoto-debug" width="' + options.width + '" height="' + options.height + '"></canvas>'
    container.append(debug_canvas_html)       # Add debug canvas to container (physics)
    $('#xmoto-debug').hide()                  # Hide debug canvas

  bind_stats_fps = (container_selector) ->
    stats = new Stats()
    stats.showPanel(0) # 0: fps, 1: ms, 2: mb, 3+: custom
    $(container_selector)[0].appendChild(stats.dom)
    $(container_selector).find('div:last').addClass('stats-fps')
    stats

  bind_stats_ms = (container_selector) ->
    stats = new Stats()
    stats.showPanel(1) # 0: fps, 1: ms, 2: mb, 3+: custom
    $(container_selector)[0].appendChild(stats.dom)
    $(container_selector).find('div:last').addClass('stats-ms')
    stats

  # ?fps=true: over the game, the frames per second, the time of an update
  # (physics, script, sounds) and of a render (on the processor: the graphics
  # chip draws after it), and the resolution drawn (the pixels of the canvas,
  # its size on the page, the pixels drawn per pixel of the page). Twice a second
  bind_fps_meter = (container_selector, renderer) ->
    container_selector.find('.fps-meter').remove() # (the one of the previous level)
    element = $('<div class="fps-meter"></div>').appendTo(container_selector)[0]
    frames  = 0
    update  = 0
    render  = 0
    since   = performance.now()

    (update_ms, render_ms) ->
      frames += 1
      update += update_ms
      render += render_ms
      now = performance.now()
      return if now - since < 500
      canvas = renderer.canvas
      element.textContent = "#{Math.round(frames * 1000 / (now - since))} fps | " +
        "update #{(update / frames).toFixed(1)}ms | render #{(render / frames).toFixed(1)}ms | " +
        "#{canvas.width}×#{canvas.height}px (#{canvas.clientWidth}×#{canvas.clientHeight} ×#{renderer.resolution})"
      frames = update = render = 0
      since  = now

  main_loop = (level_filename, renderer, options) ->
    container_selector = $(options.container)

    stats_fps = bind_stats_fps(container_selector) if Constants.debug
    stats_ms  = bind_stats_ms(container_selector)  if Constants.debug
    container_selector.find('.fps-meter').remove()
    fps_meter = null

    level = new Level(renderer, options)
    window.xmoto_level = level

    level.load_from_file(level_filename, =>
      return if window.xmoto_level != level # another level was asked during the loading
      level.init(renderer)

      update = (time) =>
        # (the fps meter: ?fps=true, or the gear of a phone, at once)
        if GameSettings.get('fps', options.mobile) != !!fps_meter
          if fps_meter
            container_selector.find('.fps-meter').remove()
            fps_meter = null
          else
            fps_meter = bind_fps_meter(container_selector, renderer)

        stats_fps.begin() if Constants.debug
        stats_ms.begin()  if Constants.debug

        start = performance.now() if fps_meter
        level.update(time)
        updated = performance.now() if fps_meter
        renderer.render(level.stage, { clear: false }) if !Constants.debug_physics
        fps_meter(updated - start, performance.now() - updated) if fps_meter
        window.game_loop = requestAnimationFrame(update)

        stats_fps.end() if Constants.debug
        stats_ms.end()  if Constants.debug

      window.game_loop = requestAnimationFrame(update)
    )

  initialize()
