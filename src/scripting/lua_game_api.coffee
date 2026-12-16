# The "Game" library of the Lua scripts of the levels (port of X-Moto's
# src/xmoto/LuaLibGame.cpp). Most functions create an event, done at the end
# of the step (GameScene.execute_events), like in X-Moto.
class LuaGameApi

  TIMER_DELAY_DEFAULT = 100
  TIMER_LOOPS_DEFAULT = 0
  MESSAGE_DURATION    = 500 # MOTOGAME_DEFAULT_GAME_MESSAGE_DURATION

  # Keys of the actions (GetKeyByAction)
  ACTION_KEYS =
    Drive:           'Up'
    Brake:           'Down'
    PullBack:        'Left'
    PushForward:     'Right'
    ChangeDir:       'Space'

  constructor: (scene) ->
    @scene = scene
    @level = scene.level

  # ARGUMENTS (luaL_checkstring, luaL_checknumber, X_luaL_check_number)

  error: (message) ->
    if typeof LuaError != 'undefined' then new LuaError(message) else new Error(message)

  type_name: (value) ->
    return 'nil'      if !value?
    return 'table'    if typeof LuaTable != 'undefined' && value instanceof LuaTable
    return 'function' if typeof value == 'function'
    typeof value # number, string, boolean

  to_number: (value) ->
    return value if typeof value == 'number'
    if typeof value == 'string'
      if typeof LuaVM != 'undefined' && LuaVM.to_number
        number = LuaVM.to_number(value)
        return number if number?
      else if value.trim() != '' && !isNaN(Number(value))
        return Number(value)
    null

  # luaL_checkstring: a string or a number
  string: (args, i, name) ->
    value = args[i - 1]
    if typeof value == 'string'
      value
    else if typeof value == 'number'
      if typeof LuaVM != 'undefined' && LuaVM.to_string then LuaVM.to_string(value) else String(value)
    else
      throw @error("bad argument ##{i} to '#{name}' (string expected, got #{@type_name(value)})")

  # luaL_checknumber
  number: (args, i, name) ->
    number = @to_number(args[i - 1])
    throw @error("bad argument ##{i} to '#{name}' (number expected, got #{@type_name(args[i - 1])})") if !number?
    number

  # X_luaL_check_number: like luaL_checknumber, but a string that gives 0 is refused
  xnumber: (args, i, name) ->
    number = @number(args, i, name)
    if number == 0 && typeof args[i - 1] != 'number'
      throw @error("bad argument ##{i} to '#{name}' (number expected, got #{@type_name(args[i - 1])})")
    number

  # (int) cast of C
  int: (value) ->
    Math.trunc(value)

  count: (args, from, to = from) ->
    throw @error('Invalid number of arguments') if args.length < from || args.length > to

  player_number: (args, i, name) ->
    player = @int(@xnumber(args, i, name))
    throw @error('Invalid player number') if player != 0
    player

  # OBJECTS OF THE LEVEL

  block: (id) -> @level.blocks.by_id[id]
  entity: (id) -> @level.entities.by_id[id]

  # Event on a block that must exist (X-Moto throws an exception, which stops the level)
  block_event: (id, action) ->
    @scene.create_event(=>
      block = @block(id)
      if !block
        @scene.fail("Block '#{id}' doesn't exist")
      else
        action(block)
    )

  entity_event: (id, action) ->
    @scene.create_event(=>
      entity = @entity(id)
      if !entity
        @scene.fail("Entity '#{id}' doesn't exist")
      else
        action(entity)
    )

  # THE FUNCTIONS

  functions: ->
    api    = this
    scene  = @scene
    level  = @level
    blocks = @level.blocks
    camera = @level.camera

    f = {}
    define = (name, fn) -> f[name] = (args...) -> fn.call(api, args, name)

    define 'GetTime', (args, name) ->
      @count(args, 0)
      scene.time / 100.0

    define 'Message', (args, name) ->
      text = ''
      for i in [1..args.length] by 1
        part = @string(args, i, name)
        text += part if part != ''
      scene.create_event(=> scene.messages.add(text, MESSAGE_DURATION))
      undefined

    define 'Log', (args, name) ->
      console.log("XMoto script: #{(@string(args, i, name) for i in [1..args.length] by 1).join('')}")
      undefined

    define 'ClearMessages', (args, name) ->
      @count(args, 0)
      scene.create_event(=> scene.messages.clear())
      undefined

    define 'IsPlayerInZone', (args, name) ->
      scene.player_in_zone(@string(args, 1, name))

    define 'IsAPlayerInZone', (args, name) ->
      id = @string(args, 1, name)
      @player_number(args, 2, name)
      scene.player_in_zone(id)

    # BLOCKS

    define 'MoveBlock', (args, name) ->
      [id, x, y] = [@string(args, 1, name), @xnumber(args, 2, name), @xnumber(args, 3, name)]
      @block_event(id, (block) -> blocks.move_block(block, x, y))
      undefined

    define 'GetBlockPos', (args, name) ->
      block = @block(@string(args, 1, name))
      return [0, 0] if !block
      position = block.dynamic_state.position
      [position.x, position.y]

    setBlockPos = (args, name) ->
      [id, x, y] = [@string(args, 1, name), @xnumber(args, 2, name), @xnumber(args, 3, name)]
      @block_event(id, (block) ->
        blocks.set_block_position(block, x, y)
        scene.level.physics_blocks.set_position(block, x, y) if block.position.physics
      )
      undefined

    define 'SetBlockPos',        setBlockPos
    define 'SetPhysicsBlockPos', setBlockPos

    define 'SetBlockCenter', (args, name) ->
      [id, x, y] = [@string(args, 1, name), @xnumber(args, 2, name), @xnumber(args, 3, name)]
      @block_event(id, (block) -> blocks.set_block_center(block, x, y))
      undefined

    define 'SetBlockRotation', (args, name) ->
      [id, angle] = [@string(args, 1, name), @xnumber(args, 2, name)]
      @block_event(id, (block) -> blocks.set_block_rotation(block, angle))
      undefined

    define 'SetDynamicBlockRotation', (args, name) ->
      [id, angle, radius] = [@string(args, 1, name), @xnumber(args, 2, name), @xnumber(args, 3, name)]
      [period, start, end] = (@int(@xnumber(args, i, name)) for i in [4, 5, 6])
      scene.create_event(-> scene.add_dynamic_object(new SDynamicRotation('block', id, angle, radius, period, start, end)))
      undefined

    define 'SetDynamicBlockTranslation', (args, name) ->
      [id, x, y] = [@string(args, 1, name), @xnumber(args, 2, name), @xnumber(args, 3, name)]
      [period, start, end] = (@int(@xnumber(args, i, name)) for i in [4, 5, 6])
      scene.create_event(-> scene.add_dynamic_object(new SDynamicTranslation('block', id, x, y, period, start, end)))
      undefined

    define 'SetDynamicBlockSelfRotation', (args, name) ->
      id = @string(args, 1, name)
      [period, start, end] = (@int(@xnumber(args, i, name)) for i in [2, 3, 4])
      scene.create_event(-> scene.add_dynamic_object(new SDynamicSelfRotation('block', id, period, start, end)))
      undefined

    define 'SetDynamicBlockNone', (args, name) ->
      id = @string(args, 1, name)
      scene.create_event(-> scene.remove_dynamic_objects_of(id))
      undefined

    # Blocks moved by Chipmunk in X-Moto (not simulated here: they move like dynamic blocks)
    define 'SetPhysicsBlockSelfRotation', (args, name) ->
      id = @string(args, 1, name)
      [torque, start, end] = (@int(@xnumber(args, i, name)) for i in [2, 3, 4])
      scene.create_event(-> scene.add_dynamic_object(new SPhysicBlockSelfRotation(id, start, end, torque)))
      undefined

    define 'SetPhysicsBlockTranslation', (args, name) ->
      [id, x, y] = [@string(args, 1, name), @xnumber(args, 2, name), @xnumber(args, 3, name)]
      [period, start, end] = (@int(@xnumber(args, i, name)) for i in [4, 5, 6])
      scene.create_event(-> scene.add_dynamic_object(new SPhysicBlockTranslation(id, x, y, period, start, end)))
      undefined

    # ENTITIES

    define 'GetEntityPos', (args, name) ->
      entity = @entity(@string(args, 1, name))
      return [0, 0] if !entity
      [entity.position.x, entity.position.y]

    define 'SetEntityPos', (args, name) ->
      [id, x, y] = [@string(args, 1, name), @xnumber(args, 2, name), @xnumber(args, 3, name)]
      @entity_event(id, (entity) -> level.entities.set_position(entity, x, y))
      undefined

    define 'GetEntityRadius', (args, name) ->
      entity = @entity(@string(args, 1, name))
      if entity then entity.size.r else 0

    define 'IsEntityTouched', (args, name) ->
      entity = @entity(@string(args, 1, name))
      if entity && entity in scene.player().touching then 1 else 0

    define 'KillEntity', (args, name) ->
      id     = @string(args, 1, name)
      entity = @entity(id)
      throw @error("Entity '#{id}' doesn't exist") if !entity
      scene.create_event(-> scene.destroy_entity(entity))
      undefined

    define 'RemainingStrawberries', (args, name) ->
      scene.remaining_strawberries()

    define 'SetDynamicEntityRotation', (args, name) ->
      [id, angle, radius] = [@string(args, 1, name), @xnumber(args, 2, name), @xnumber(args, 3, name)]
      [period, start, end] = (@int(@xnumber(args, i, name)) for i in [4, 5, 6])
      scene.create_event(-> scene.add_dynamic_object(new SDynamicRotation('entity', id, angle, radius, period, start, end)))
      undefined

    define 'SetDynamicEntityTranslation', (args, name) ->
      [id, x, y] = [@string(args, 1, name), @xnumber(args, 2, name), @xnumber(args, 3, name)]
      [period, start, end] = (@int(@xnumber(args, i, name)) for i in [4, 5, 6])
      scene.create_event(-> scene.add_dynamic_object(new SDynamicTranslation('entity', id, x, y, period, start, end)))
      undefined

    define 'SetDynamicEntitySelfRotation', (args, name) ->
      id = @string(args, 1, name)
      [period, start, end] = (@int(@xnumber(args, i, name)) for i in [2, 3, 4])
      scene.create_event(-> scene.add_dynamic_object(new SDynamicSelfRotation('entity', id, period, start, end)))
      undefined

    define 'SetDynamicEntityNone', (args, name) ->
      id = @string(args, 1, name)
      scene.create_event(-> scene.remove_dynamic_objects_of(id))
      undefined

    # PLAYER

    define 'SetGravity', (args, name) ->
      [x, y] = [@xnumber(args, 1, name), @xnumber(args, 2, name)]
      scene.create_event(->
        scene.bike_event('gravity', x, y)
        scene.level.physics_blocks.set_gravity(x, y)
      )
      undefined

    define 'GetGravity', (args, name) ->
      gravity = scene.player().physics.gravity
      [gravity.x, gravity.y]

    setPlayerPosition = (args, name) ->
      [x, y] = [@xnumber(args, 1, name), @xnumber(args, 2, name)]
      right  = @xnumber(args, 3, name) > 0
      @player_number(args, 4, name) if name == 'SetAPlayerPosition'
      scene.create_event(-> scene.bike_event('position', x, y, (if right then 1 else -1)))
      undefined

    define 'SetPlayerPosition',  setPlayerPosition
    define 'SetAPlayerPosition', setPlayerPosition

    getPlayerPosition = (args, name) ->
      @player_number(args, 1, name) if name == 'GetAPlayerPosition'
      physics = scene.player().physics
      center  = physics.state.center
      [center.x, center.y, (if physics.dir == 1 then 0 else 1)] # DD_RIGHT = 0, DD_LEFT = 1

    define 'GetPlayerPosition',  getPlayerPosition
    define 'GetAPlayerPosition', getPlayerPosition

    define 'AddForceToPlayer', (args, name) ->
      [x, y]       = [@xnumber(args, 1, name), @xnumber(args, 2, name)]
      [start, end] = [@int(@xnumber(args, 3, name)), @int(@xnumber(args, 4, name))]
      @player_number(args, 5, name)
      scene.create_event(-> scene.bike_event('force', x, y, start, end))
      undefined

    define 'KillPlayer', (args, name) ->
      scene.create_event(-> scene.kill_player())
      undefined

    define 'KillAPlayer', (args, name) ->
      @player_number(args, 1, name)
      scene.create_event(-> scene.kill_player())
      undefined

    define 'WinPlayer', (args, name) ->
      scene.make_player_win()
      undefined

    define 'WinAPlayer', (args, name) ->
      @player_number(args, 1, name)
      scene.make_player_win()
      undefined

    define 'NumberOfPlayers', (args, name) -> 1

    define 'AddPenaltyTime', (args, name) ->
      time = @int(@xnumber(args, 1, name) * 100)
      scene.create_event(-> scene.time += time if time > 0)
      undefined

    define 'GetPlayerVelocity', (args, name) ->
      @player_number(args, 1, name)
      scene.player().physics.linear_velocity()

    define 'GetPlayerSpeed', (args, name) ->
      @player_number(args, 1, name)
      physics = scene.player().physics
      w       = if physics.dir == 1 then physics.rear_wheel.avel else physics.front_wheel.avel
      Math.fround(Math.abs(w * physics.p.bike_wheel_radius * 3.6))

    define 'GetPlayerAngle', (args, name) ->
      @player_number(args, 1, name)
      rot   = scene.player().physics.state.frame_rot
      angle = Math.acos(rot[0])
      angle = 2 * Math.fround(3.14159) - angle if rot[2] < 0.0
      angle

    define 'GetPlayerProfileName', (args, name) -> '*deprecated*'

    # KEYS

    define 'SetKeyHook', (args, name) ->
      key = @string(args, 1, name)
      fn  = @string(args, 2, name)
      scene.key_hooks.push(key: key.toUpperCase(), function: fn) if scene.key_hooks.length < 16
      undefined

    define 'GetKeyByAction', (args, name) ->
      ACTION_KEYS[@string(args, 1, name)] || '?'

    define 'GetKeyByActionTech', (args, name) ->
      ACTION_KEYS[@string(args, 1, name)] || '?'

    # CAMERA

    define 'CameraZoom', (args, name) ->
      zoom = @xnumber(args, 1, name)
      scene.create_event(-> camera.script_zoom(zoom))
      undefined

    define 'CameraMove', (args, name) ->
      [x, y] = [@xnumber(args, 1, name), @xnumber(args, 2, name)]
      scene.create_event(-> camera.script_move(x, y))
      undefined

    define 'SetCameraPosition', (args, name) ->
      [x, y] = [@xnumber(args, 1, name), @xnumber(args, 2, name)]
      scene.create_event(-> camera.script_set_position(x, y))
      undefined

    define 'CameraRotate', (args, name) ->
      angle = @xnumber(args, 1, name)
      scene.create_event(-> camera.set_desired_rotation(angle))
      undefined

    define 'CameraAdaptToGravity', (args, name) ->
      scene.create_event(-> camera.adapt_rotation_to_gravity())
      undefined

    define 'SetCameraRotationSpeed', (args, name) ->
      speed = @xnumber(args, 1, name)
      scene.create_event(-> camera.set_rotation_speed(speed))
      undefined

    # ARROWS (tutorials)

    define 'PlaceInGameArrow', (args, name) ->
      [x, y, angle] = (@xnumber(args, i, name) for i in [1, 2, 3])
      scene.create_event(-> scene.arrow.place_in_game(x, y, angle))
      undefined

    define 'PlaceScreenArrow', (args, name) ->
      [x, y, angle] = (@xnumber(args, i, name) for i in [1, 2, 3])
      scene.create_event(-> scene.arrow.place_on_screen(x, y, angle))
      undefined

    define 'HideArrow', (args, name) ->
      scene.create_event(-> scene.arrow.hide())
      undefined

    # SOUNDS

    define 'PlaySound', (args, name) ->
      sound  = @string(args, 1, name)
      volume = if args.length == 1 then 1.0 else @xnumber(args, 2, name)
      scene.create_event(-> level.sounds.play_script_sound(sound, volume))
      undefined

    define 'PlayMusic', (args, name) ->
      music = @string(args, 1, name)
      scene.create_event(-> level.sounds.play_music(music))
      undefined

    define 'StopMusic', (args, name) ->
      scene.create_event(-> level.sounds.play_music(''))
      undefined

    # TIMERS (by tuhoojabotti)

    define 'StartTimer', (args, name) ->
      @count(args, 1, 3)
      timer_name = @string(args, 1, name)
      timer      = scene.timer(timer_name)
      delay      = TIMER_DELAY_DEFAULT
      loops      = TIMER_LOOPS_DEFAULT

      if args.length > 1
        delay = @int(@number(args, 2, name))
        throw @error("StartTimer: delay can't be smaller than 1.") if delay < 1
      if args.length > 2
        loops = @int(@number(args, 3, name))
        throw @error("StartTimer: loops can't be smaller than 0.") if loops < 0

      if !timer
        scene.create_timer(timer_name, delay, loops)
      else if args.length == 1
        timer.running = true
      else
        timer.delay     = delay
        timer.last_call = scene.time
        timer.loops     = loops
        timer.calls     = 1
        timer.running   = true
      undefined

    define 'SetTimerDelay', (args, name) ->
      @count(args, 2)
      timer = scene.timer(@string(args, 1, name))
      delay = @int(@number(args, 2, name))
      throw @error("An error occurred, timer doesn't exist!") if !timer
      timer.delay = delay
      undefined

    define 'StopTimer', (args, name) ->
      @count(args, 1)
      timer = scene.timer(@string(args, 1, name))
      throw @error("An error occurred, timer doesn't exist!") if !timer
      timer.running = false
      undefined

    f
