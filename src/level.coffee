class Level

  # Counter at the bottom center of the screen, like Trackmania (HUD text, see
  # Render.text). Bigger in a bigger window, like the level (see set_scale).
  CHRONO =
    font:               'Times'
    size:               24 # pixels
    color:              0xFFFFFF
    opacity:            0.8  # (of the text: readable on any background, like subtitles)
    background:         0x000000
    background_opacity: 0.3  # (mostly see-through)
    padding_x:          8
    padding_y:          3
    anchor_x:           0.5 # | the middle of its bottom...
    anchor_y:           0   # /
  CHRONO_MARGIN = 18 # ...this far from the bottom of the screen (pixels)

  constructor: (renderer, options) ->
    @renderer    = renderer
    @options     = options
    @window_zoom = 1 # zoom of the level relative to the window (full screen: see set_scale)
    @time        = 0 # ms since the first frame of the level, clock for the game

    window.level = @ # to get access through console

    @show_loading()

    # Context
    @debug_ctx   = $('#xmoto-debug')[0].getContext('2d') # Debug canvas to validate physics shapes/joints (?debug=true&debug_physics=true)
    @stage = Render.group(@options.container) # id of div

    # Debug
    @init_debug_physics()
    @init_devtools()

    # Level independant objects
    @assets    = new Assets(this)
    @camera    = new Camera(this)
    @physics   = new Physics(this)
    @input     = new Input(this)
    @listeners = new Listeners(this)
    @moto      = new Moto(this)
    @particles = new Particles(this)
    @sparks    = new Sparks(this)
    @dirt      = new Dirt(this)
    @motes     = new Motes(this)

    # Level dependent objects
    @infos        = new Infos(this)
    @replacements = new Replacements(this)
    @layers       = new Layers(this)
    @sky          = new Sky(this)
    @lighting     = new Lighting(this)
    @blocks       = new Blocks(this)
    @limits       = new Limits(this)
    @script       = new Script(this)
    @entities     = new Entities(this)
    @sounds       = new Sounds(this)

    # Replay: actual run of the player (not saved yet)
    @replay = new Replay(this)

    # Ghosts: previous saved run of various players (included himself)
    @ghosts = new Ghosts(this)

    # Manage fullscreen on/off
    @bind_fullscreen()

  load_from_file: (filename, callback) ->
    @assets.parse_theme( =>
      $.ajax({
        type:     "GET",
        url:      "#{@options.data_path}/Levels/#{filename}",
        dataType: "xml",
        success:  (xml) -> @load_level(xml, callback)
        context:  @
      })
    )

  load_level: (xml, callback) ->
    @infos       .parse(xml)
    @replacements.parse(xml)
    @sky         .parse(xml)
    @layers      .parse(xml)
    @blocks      .parse(xml)
    @limits      .parse(xml)
    @script      .parse(xml)
    @entities    .parse(xml)
    @sounds      .parse(xml)

    @sky     .load_assets()
    @blocks  .load_assets()
    @limits  .load_assets()
    @entities.load_assets()
    @sounds  .load_assets()
    @moto    .load_assets()
    @ghosts  .load_assets()

    @assets.load(callback)

  init: ->
    @sky      .init()
    @lighting .init()
    @layers   .init()
    @blocks   .init()
    @limits   .init()
    @entities .init()
    @sounds   .init()
    @particles.init() # (drawn behind the moto)
    @dirt     .init()
    @motes    .init()
    @renderer.set_vignette(if @options.vignette != false then Constants.vignette else 0)
    @renderer.set_focus(if @options.focus != false && @camera.depth_enabled() then @layers.blurred_layers() else [])
    @moto     .init()
    @ghosts   .init()
    @sparks   .init() # (drawn over the moto)
    @physics  .init()
    @input    .init()
    @camera   .init()
    @listeners.init()

    # Fewer draw calls (except when debugging culling, to see hidden blocks)
    Render.optimize(@stage) if !Constants.debug_culling && @options.optimize != false

    @hide_loading()
    @show_level_name()
    @chrono = Render.text(CHRONO)
    @chrono.set_label('chrono')
    @renderer.add_hud(@chrono)
    @init_timer()

  # frame_time: given by requestAnimationFrame
  update: (frame_time) ->
    @first_frame_time ?= frame_time
    @time = frame_time - @first_frame_time

    @physics.update()

    live_player = @options.playable  && !@moto.dead
    live_replay = !@options.playable && !@ghosts.player.moto.dead

    @update_timer() if live_player || live_replay
    @chrono.set_position(@options.width / 2, Math.round(CHRONO_MARGIN * @window_zoom)) # (the screen can change: fullscreen)

    @camera   .update_view() # before elements, that adapt to the view (sky margin, culling)
    @camera   .place_layers() # (and the culling)
    @lighting .update()
    @sky      .update()
    @layers   .update()
    @limits   .update()
    @entities .update()
    @sounds   .update()
    @camera   .update()
    @blocks   .update()
    @moto     .update() if @options.playable
    @ghosts   .update()
    @particles.update()
    @sparks   .update()
    @dirt     .update()
    @motes    .update()

  show_loading: ->
    $(@options.loading).show()

  hide_loading: ->
    $(@options.loading).hide()

  show_level_name: ->
    selector = $(@options.level_name)
    selector.text(@infos.name)

    # Force animation refresh
    selector.removeClass('fade-out')
    selector[0].offsetWidth
    selector.addClass('fade-out')

  init_timer: ->
    @start_time = @time # in ms

  update_timer: ->
    new_time = @time - @start_time
    elapsed  = Math.floor(new_time / 10)
    minutes  = Math.floor(elapsed / 6000)
    seconds  = Math.floor(elapsed / 100) % 60
    cents    = elapsed % 100

    text = "#{@pad(seconds)}:#{@pad(cents)}"
    text = "#{minutes}:#{text}" if minutes > 0 # show minutes only if needed

    @chrono.set_text(text)

  pad: (n) ->
    String(n).padStart(2, '0')

  got_strawberries: ->
    for strawberry in @entities.strawberries
      if strawberry.display
        return false
    return true

  respawn_strawberries: ->
    for entity in @entities.strawberries
      entity.display = true

  # Level replaced by another one (the renderer is released by $.xmoto)
  destroy: ->
    @destroyed = true
    @sounds.destroy()
    @input.destroy()

  restart: ->
    @replay = new Replay(this)

    @ghosts.reload()

    @dirt.clear()
    @moto.destroy()
    @moto = new Moto(this)
    @moto.init()
    @sparks.over_moto()

    @respawn_strawberries()
    @camera.reset()

    @init_timer()
    @update_timer()

  init_debug_physics: ->
    if Constants.debug_physics
      $("#{@options.container} > canvas").hide()
      $('#xmoto-debug').show()

  init_devtools: ->
    Render.devtools(@stage, @renderer)

  toggle_fullscreen: ->
    if document.fullscreenElement
      document.exitFullscreen()
    else
      $(@options.container)[0].requestFullscreen()

  bind_fullscreen: ->
    @bind_fullscreen_double_click()
    @bind_fullscreen_button()
    @bind_fullscreen_change()

  bind_fullscreen_double_click: ->
    $(@options.container).off('dblclick') # unbind if level changed to avoid binding several times
                         .on('dblclick', => @toggle_fullscreen())

  bind_fullscreen_button: (container_selector, level) ->
    $(@options.container).find('.fullscreen-button')
                         .off('click') # unbind if level changed to avoid binding several times
                         .on('click', => @toggle_fullscreen())

  show_fullscreen_button: ->
    $(@options.container).find('.fullscreen-button').show()

  hide_fullscreen_button: ->
    $(@options.container).find('.fullscreen-button').hide()

  # Zoom (pixels per level unit) for a game size: the window shows the level at
  # its zoom, the full screen shows Constants.fullscreen_zoom_out times more of
  # it, and the zoom out is linear in between (with the size).
  scale_for_size: (width, height) ->
    ratio        = Math.min(width        / @window_size.width, height        / @window_size.height) # size, relative to the window
    screen_ratio = Math.min(screen.width / @window_size.width, screen.height / @window_size.height)
    progress     = if screen_ratio > 1 then Math.max(0, Math.min(1, (ratio - 1) / (screen_ratio - 1))) else 0
    zoom_out     = 1 + (Constants.fullscreen_zoom_out - 1) * progress

    x: @window_scale.x * ratio / zoom_out
    y: @window_scale.y * ratio / zoom_out

  # Zoom of the camera; the texts on the screen (HUD) and the sky grow with it,
  # relative to the window (see scale_for_size)
  set_scale: (scale) ->
    Constants.default_scale = scale
    @camera.scale.x = scale.x
    @camera.scale.y = scale.y

    @window_zoom = scale.x / @window_scale.x
    @chrono.set_scale(@window_zoom)

  # The game fills the full screen: the size of the page in full screen, not
  # screen.width/height (on a Mac with a notch, the full screen is shorter than
  # the screen: the bottom of the game was below it). Fitted again when it
  # changes while in full screen (ex. browser zoom). @fullscreen: only once the
  # size of the window is saved (the window can be resized before the
  # 'fullscreenchange' event: the size of the full screen was saved instead).
  bind_fullscreen_change: ->
    $(document).off('fullscreenchange webkitfullscreenchange mozfullscreenchange MSFullscreenChange') # unbind if level changed to avoid binding several times
               .on('fullscreenchange webkitfullscreenchange mozfullscreenchange MSFullscreenChange', =>
      if document.fullscreenElement
        unless @fullscreen
          @fullscreen = true
          @hide_fullscreen_button()
          @window_size  = { width: @options.width, height: @options.height }
          @window_scale = { x: Constants.default_scale.x, y: Constants.default_scale.y }
        @fit_fullscreen()
      else if @fullscreen
        @fullscreen = false
        @show_fullscreen_button()
        @resize(@window_size.width, @window_size.height)
        @set_scale(@window_scale)
    )

    $(window).off('resize.xmoto').on('resize.xmoto', => @fit_fullscreen() if @fullscreen && document.fullscreenElement)

  fit_fullscreen: ->
    width  = window.innerWidth
    height = window.innerHeight
    return if width == @options.width && height == @options.height

    @resize(width, height)
    @set_scale(@scale_for_size(width, height))

  resize: (width, height) ->
    @renderer.resize(width, height)
    @options.width  = width
    @options.height = height

    debug_canvas = $('#xmoto-debug')[0]
    if debug_canvas
      debug_canvas.width   = width
      debug_canvas.height  = height
      @debug_ctx.lineWidth = 0.03 # must be redefined
