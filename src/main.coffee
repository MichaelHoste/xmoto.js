$.xmoto = (level_filename, options = {}) ->
  initialize = ->
    options = load_options(options)
    load_id = $.xmoto.load_id = ($.xmoto.load_id || 0) + 1 # a newer load cancels this one

    window.cancelAnimationFrame(window.game_loop)

    # Release the previous level (its engine sound) and its renderer (GPU memory and WebGL context).
    # Not window.level: pages may use that name (ex. index.html with ?level=3)
    $.xmoto.level?.destroy()
    $.xmoto.level = null
    window.xmoto_renderer?.destroy()
    window.xmoto_renderer = null

    $.extend(Constants.lighting, options.lighting) if typeof options.lighting == 'object'
    SoundPlayer.set_muted(!options.sound)
    options.lit = Lighting.enabled(options) # lit materials
    renderer    = await Render.create_renderer(options)

    # Another level was asked while the renderer was created
    if load_id != $.xmoto.load_id
      renderer.destroy()
      return

    window.xmoto_renderer = renderer
    bind_render_to_dom(renderer, options)
    main_loop(level_filename, renderer, options, load_id)

  load_options = (options) ->
    defaults =

      # Selectors
      container:  '#xmoto'      # empty div where the game will be created
      loading:    '#loading'    # loading selector
      chrono:     '#chrono'     # chrono selector
      level_name: '#level-name' # level name selector

      # Size
      width:  800
      height: 600

      # Replays
      replays:  []   # [ { replay: , follow: , name: , picture: }, ... ]
      playable: true # if false, just watch replays

      # Zoom
      zoom: Constants.default_scale.x # Zoom of camera

      # Camera effects (shake, tilt, speed field of view), see Constants.camera_effects
      camera_effects: true

      # Sounds and engine, can also be set with ?sound=false in the URL
      sound: $.url().param('sound') != 'false'

      # Merge static meshes/sprites into fewer draw calls once the level is built, see Render.optimize
      optimize: true

      # 2.5D blocks with side walls, see Constants.extrude
      extrude: true

      # Specks floating in the air, darker corners and blurred far layers, see
      # Constants.air, Constants.vignette and Constants.focus
      air:      true
      vignette: true
      focus:    true

      # Lights, relief and fog, see Constants.lighting (true, false, or an object
      # overriding Constants.lighting, ex. { fog: 0 })
      lighting: true

      # Paths
      levels_path:  '/data/Levels'  # Path where are the levels (ex. /data/Levels/l1.lvl)
      scores_path:  '/scores'       # Path where to POST a score
      replays_path: '/data/Replays' # Path where all the replay files are stored (ex. /data/Replays/1.replay)

    options = $.extend(defaults, options)

    Constants.default_scale =
      x:  options.zoom
      y: -options.zoom

    return options

  bind_render_to_dom = (renderer, options) ->
    container = $(options.container)

    container.find('canvas').remove()         # Remove old canvas
    container.css('height', options.height)   # Force height of parent
    container[0].appendChild(renderer.canvas) # Add rendering canvas to container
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

  main_loop = (level_filename, renderer, options, load_id) ->
    container_selector = $(options.container)

    stats_fps = bind_stats_fps(container_selector) if Constants.debug
    stats_ms  = bind_stats_ms(container_selector)  if Constants.debug

    level = $.xmoto.level = new Level(renderer, options)

    level.load_from_file(level_filename, =>
      # Another level was asked while this one was loading: it never starts
      if load_id != $.xmoto.load_id
        level.destroy()
        return

      level.init(renderer)

      update = =>
        stats_fps.begin() if Constants.debug
        stats_ms.begin()  if Constants.debug

        level.update()
        renderer.render(level.stage) if !Constants.debug_physics
        window.game_loop = requestAnimationFrame(update)

        stats_fps.end() if Constants.debug
        stats_ms.end()  if Constants.debug

      update()
    )

  initialize()
