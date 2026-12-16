class Level

  constructor: (renderer, options) ->
    @renderer = renderer
    @options  = options
    @time     = 0 # ms since the first frame of the level, clock for the game

    window.level = @ # to get access through console

    @show_loading()

    # Context
    @debug_ctx   = $('#xmoto-debug')[0].getContext('2d') # Debug canvas to validate physics shapes/joints (?debug=true&debug_physics=true)
    @stage       = new PIXI.Container()
    @stage.label = @options.container # id of div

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

    # Level dependent objects
    @infos        = new Infos(this)
    @replacements = new Replacements(this)
    @layers       = new Layers(this)
    @sky          = new Sky(this)
    @blocks       = new Blocks(this)
    @limits       = new Limits(this)
    @script       = new Script(this)
    @entities     = new Entities(this)
    @particle_sources = new ParticleSources(this) # smoke, fire, sparkles, stars, debris
    @zones        = new Zones(this)
    @physics_blocks = new PhysicsBlocks(this)
    @sounds       = new Sounds(this)
    @scene        = new GameScene(this) # rules of the level while it's played (script, events...)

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
    @physics_blocks.parse(xml)
    @zones       .parse(xml)
    @sounds      .parse(xml)

    @sky     .load_assets()
    @blocks  .load_assets()
    @limits  .load_assets()
    @entities.load_assets()
    @particle_sources.load_assets()
    @moto    .load_assets()
    @ghosts  .load_assets()

    @script.load( =>
      @sounds.load_assets() # (with the sounds of the script)
      @assets.misc.push('Arrow.png')
      @assets.load(callback)
    )

  init: ->
    @sky      .init()
    @layers   .init()
    @blocks   .init()
    @limits   .init()
    @entities .init()
    @particle_sources.init()
    @sounds   .init()
    @blocks   .init_dynamic_states()
    @collision = @build_collision_system()
    @ghosts   .init() # ghosts are drawn behind the player
    @moto     .init()
    @physics  .init()
    @physics_blocks.init([@moto])
    @input    .init()
    @camera   .init()
    @scene    .init() # script: OnLoad()

    @hide_loading()
    @show_level_name()
    @init_timer()

  # Another level is loaded: this one stops its music, sounds and keys
  destroy: ->
    @input .destroy()
    @sounds.destroy()

  # Lines touched by the wheels (Scene::_GenerateLevel and Block::loadToPlay of X-Moto)
  build_collision_system: ->
    F      = Math.fround
    limits = @limits.player
    grip   = F(Constants.physics.bike_wheelblock_grip)

    # Blocks in the order of X-Moto: the blocks of the level, then the 4 blocks
    # around the limits (Level::addLimits)
    blocks = []
    for block in @blocks.in_file_order
      blocks.push(
        block:      block
        vertices:   ({ x: F(F(block.position.x) + F(v.x)), y: F(F(block.position.y) + F(v.y)) } for v in block.vertices)
        collision:  !block.position.background && (block.position.layerid ? -1) == -1
        dynamic:    block.dynamic_state.dynamic
        grip:       if isNaN(block.physics.grip) then 20.0 else block.physics.grip
      )

    for vertices in Level.border_blocks(limits)
      blocks.push(vertices: vertices, collision: true, dynamic: false, grip: 20.0)

    # Dimensions: the limits and every block
    min_x = F(limits.left)
    max_x = F(limits.right)
    min_y = F(limits.bottom)
    max_y = F(limits.top)
    for block in blocks
      for vertex in block.vertices
        min_x = Math.min(min_x, vertex.x)
        min_y = Math.min(min_y, vertex.y)
        max_x = Math.max(max_x, vertex.x)
        max_y = Math.max(max_y, vertex.y)

    collision = new CollisionSystem(min_x, min_y, max_x, max_y)

    for block in blocks when block.collision
      block_grip = F(F(F(block.grip) * grip) / 20.0)
      vertices   = block.vertices
      lines      = for vertex, i in vertices
        next = vertices[(i + 1) % vertices.length]
        [vertex.x, vertex.y, next.x, next.y, block_grip]

      if block.dynamic
        block.block.dynamic_state.collision = collision.define_dynamic_block(@blocks.dynamic_lines(block.block, block_grip))
      else
        collision.define_line(line...) for line in lines

    # limits of the level (the bike is inside)
    collision.define_line(limits.left,  limits.top,    limits.left,  limits.bottom, grip)
    collision.define_line(limits.left,  limits.bottom, limits.right, limits.bottom, grip)
    collision.define_line(limits.right, limits.bottom, limits.right, limits.top,    grip)
    collision.define_line(limits.right, limits.top,    limits.left,  limits.top,    grip)

    collision

  # Level::addLimits: blocks of 20m around the limits (vertices in floats)
  @border_blocks: (limits) ->
    F      = Math.fround
    margin = 20
    left   = F(limits.left)
    right  = F(limits.right)
    top    = F(limits.top)
    bottom = F(limits.bottom)
    point  = (x, y) -> { x: F(x), y: F(y) }

    [
      [point(left - margin, top + margin),    point(right + margin, top + margin),       point(right, top),                    point(left, top)]
      [point(right, bottom),                  point(right + margin, bottom - margin),    point(left - margin, bottom - margin), point(left, bottom)]
      [point(left, top),                      point(left, bottom),                       point(left - margin, bottom - margin), point(left - margin, top + margin)]
      [point(right, top),                     point(right + margin, top + margin),       point(right + margin, bottom - margin), point(right, bottom)]
    ]

  # frame_time: given by requestAnimationFrame
  update: (frame_time) ->
    @first_frame_time ?= frame_time
    @time = frame_time - @first_frame_time

    @physics.update()

    live_player = @options.playable  && !@moto.dead && !@moto.finished
    live_replay = !@options.playable && !@ghosts.player.moto.dead && !@ghosts.player.moto.finished

    @update_timer() if live_player || live_replay

    @sky      .update()
    @layers   .update()
    @limits   .update()
    @entities .update()
    @sounds   .update()
    @camera   .update()
    @blocks   .update()
    @particle_sources.render(@physics.alpha)
    @moto     .update() if @options.playable
    @ghosts   .update()
    @scene    .messages.render()
    @scene    .arrow.render()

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

  # Time of the game: 1 step of physics = 1/100s (X-Moto's m_time)
  update_timer: ->
    elapsed  = @scene.time
    minutes  = Math.floor(elapsed / 6000)
    seconds  = Math.floor(elapsed / 100) % 60
    cents    = elapsed % 100

    text = "#{@pad(seconds)}:#{@pad(cents)}"
    text = "#{minutes}:#{text}" if minutes > 0 # show minutes only if needed

    $(@options.chrono).text(text)

  pad: (n) ->
    String(n).padStart(2, '0')

  got_strawberries: ->
    @scene.remaining_strawberries() == 0

  # The level as it was at the start (blocks and entities moved by the
  # script, strawberries...)
  reset_level_state: ->
    for block in @blocks.blocks when block.dynamic_state?.moved
      for mesh in [block.graphics].concat(polygon.graphics for polygon in block.edges.polygons when polygon.graphics)
        mesh.pivot.set(0, 0)
        mesh.position.set(0, 0)
        mesh.rotation = 0

    @blocks.init_dynamic_states()
    @entities.reset()
    @particle_sources.reset()
    @collision = @build_collision_system()

  restart: ->
    @replay = new Replay(this)
    @reset_level_state()

    @ghosts.reload()

    @moto.destroy()
    @moto = new Moto(this)
    @moto.init()
    @physics_blocks.reset([@moto])

    @camera.restart()
    @scene.restart()

    @init_timer()
    @update_timer()

  # Back to the last checkpoint after a death (Scene::playToCheckpoint): the
  # time goes on, and this run can't be saved anymore
  restart_at_checkpoint: (position, direction) ->
    @replay.success   = false
    @replay.no_saving = true

    @scene.player().revive_at(position, direction)
    @camera.init_camera()

  init_debug_physics: ->
    if Constants.debug_physics
      $("#{@options.container} > canvas").hide()
      $('#xmoto-debug').show()

  # To debug the stage in Chrome: https://pixijs.io/devtools/
  init_devtools: ->
    window.__PIXI_DEVTOOLS__ =
      stage:    @stage
      renderer: @renderer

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

  bind_fullscreen_change: ->
    $(document).off('fullscreenchange webkitfullscreenchange mozfullscreenchange MSFullscreenChange') # unbind if level changed to avoid binding several times
               .on('fullscreenchange webkitfullscreenchange mozfullscreenchange MSFullscreenChange', =>
      debug_canvas = $('#xmoto-debug')[0]

      if document.fullscreenElement
        @hide_fullscreen_button()

        @original_width   = @options.width
        @original_height  = @options.height
        @original_scale_x = Constants.default_scale.x
        @original_scale_y = Constants.default_scale.y

        @renderer.resize(screen.width, screen.height)

        @options.width  = screen.width
        @options.height = screen.height

        if debug_canvas
          debug_canvas.width   = screen.width
          debug_canvas.height  = screen.height
          @debug_ctx.lineWidth = 0.03 # must be redefined

        ratio       = Math.min(screen.width / @original_width, screen.height / @original_height)
        new_scale_x = @original_scale_x * ratio
        new_scale_y = @original_scale_y * ratio

        Constants.default_scale = { x: new_scale_x, y: new_scale_y }
        @camera.scale.x = new_scale_x
        @camera.scale.y = new_scale_y
      else
        @show_fullscreen_button()

        @renderer.resize(@original_width, @original_height)
        @options.width  = @original_width
        @options.height = @original_height

        if debug_canvas
          debug_canvas.width   = @original_width
          debug_canvas.height  = @original_height
          @debug_ctx.lineWidth = 0.03 # must be redefined

        Constants.default_scale = { x: @original_scale_x, y: @original_scale_y }
        @camera.scale.x = @original_scale_x
        @camera.scale.y = @original_scale_y
    )
