$.xmoto = (level_filename, options = {}) ->
  initialize = ->
    # the previous level stops (its music, sounds, keys), and gives back the
    # scale of the page if it was in fullscreen (load_options reads it)
    window.cancelAnimationFrame(window.game_loop)
    previous = window.xmoto_level
    previous?.destroy()
    previous?.renderer?.destroy() # (its WebGL context: a phone keeps few of them)
    window.xmoto_level = null

    options = load_options(options)

    renderer = await PIXI.autoDetectRenderer({
      preference:            'webgl', # or 'webgpu' or 'canvas'
      width:                 options.width,
      height:                options.height,
      background:            0xFFFFFF,
      resolution:            (if options.mobile then Math.min(window.devicePixelRatio || 1, 2) else 1), # (a phone: sharp, at most 2 pixels per pixel of the page)
      autoDensity:           !!options.mobile,
      clearBeforeRender:     false, # No need to clear, we paint the entire canvas
      #textureGCActive:       false, # We manage texture GC manually (`renderer.gc.enabled` can be toggled)
      powerPreference:       'high-performance' # Hint for GPU power preference (WebGL & WebGPU).
      antialias:              true  # Default to "false" for performance, but it doesn't seem to impact a lot, and way better rendering! (disable if needed)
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
      open_levels:   null  # function: the button of the list of levels (TouchControls)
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

  RENDER_MODE = new URLSearchParams(location.search).get('render') || 'on' # (SOUND INVESTIGATION)
  frame_count = 0

  main_loop = (level_filename, renderer, options) ->
    container_selector = $(options.container)

    stats_fps = bind_stats_fps(container_selector) if Constants.debug
    stats_ms  = bind_stats_ms(container_selector)  if Constants.debug

    level = new Level(renderer, options)
    window.xmoto_level = level

    level.load_from_file(level_filename, =>
      return if window.xmoto_level != level # another level was asked during the loading
      level.init(renderer)

      update = (time) =>
        stats_fps.begin() if Constants.debug
        stats_ms.begin()  if Constants.debug

        level.update(time)
        # (SOUND INVESTIGATION, temporary branch: ?render=off draws nothing, half one frame out of 2)
        frame_count = (frame_count || 0) + 1
        drawn       = RENDER_MODE != 'off' && (RENDER_MODE != 'half' || frame_count % 2 == 0)
        renderer.render(level.stage, { clear: false }) if !Constants.debug_physics && drawn
        window.game_loop = requestAnimationFrame(update)

        stats_fps.end() if Constants.debug
        stats_ms.end()  if Constants.debug

      window.game_loop = requestAnimationFrame(update)
    )

  initialize()
