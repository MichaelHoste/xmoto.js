# The rules of a level while it's played (port of the parts of X-Moto's Scene,
# src/xmscene/Scene.cpp, that are not the physics of the bike): the clock,
# the events of each step, the zones and entities touched by the player, the
# Lua script of the level (Game.* in LuaGameApi), its timers, the blocks and
# entities that it moves, the messages and the checkpoints.
#
# Each step of 1/100s (Scene::updateLevel):
#   before_players: time + 1, messages, zones, entities, script timers,
#                   Tick() of the script, moves of the dynamic blocks/entities
#   (ghosts and player move)
#   execute_events: the events of the step (deaths first, then wins)
#
# Most events have a type and the values of X-Moto's SceneEvent of the same
# name ({ type: 'SetBlockPos', id:, x:, y: }): they are done by apply_event and
# logged in @recorded, like X-Moto records them in its replays. When an
# official replay is watched, the level isn't played (@play_events is false):
# its recorded events are applied instead.
class GameScene

  MESSAGE_DURATION = 500 # MOTOGAME_DEFAULT_GAME_MESSAGE_DURATION
  # (a phone, a strawberry taken: 2 short pulses, like the 2 peaks of its
  # sound in its first 50ms; softer than one long one, the motor of the phone
  # doesn't get to its full speed. A crash: Listeners#kill_moto)
  VIBRATION_STRAWBERRY = [18, 14, 12] # (ms: on, off, on)
  DIFF_AHEAD  = 0x3DFF6A # (the time difference with the ghosts: earlier, green)
  DIFF_BEHIND = 0xFF5959 # (later, red)

  # StateDeadJust
  DEAD_MESSAGE_DURATION = 260
  JUSTDEAD_RESTART      = 'Press ENTER to try again'
  JUSTDEAD_CHECKPOINT   = 'Press BACKSPACE to return to Checkpoint'
  TOUCH_RESTART         = 'Tap to try again'                # (on a phone: TouchControls)
  TOUCH_CHECKPOINT      = 'Tap to return to the checkpoint'

  constructor: (level) ->
    @level = level
    @reset()

  reset: ->
    @time            = 0  # game time in hundredths (m_time: steps + penalties)
    @penalties       = 0  # the penalties in @time
    @last_tick       = 0  # m_lastCallToEveryHundreath
    @events          = [] # { win: bool, action: -> }
    @dynamic_objects = [] # SDynamic* (moves of blocks and entities)
    @timers          = [] # ScriptTimer
    @key_hooks       = [] # { key:, function: }
    @zones_touching  = [] # zones touched by the player
    @checkpoint      = null
    @destroyed       = [] # entities destroyed (for the checkpoints)
    @delete_schedule = [] # entities destroyed during the step (m_DelSchedule)
    @recorded        = [] # events done, with their time (what X-Moto saves in its replays)
    @taken_times     = [] # the times the strawberries were taken (m_myLastStrawberries)
    @vm              = null
    @messages?.remove_all()

  # Load the script of the level (Scene::prePlayLevel) and call OnLoad()
  # (Scene::playInitLevel). When a replay is watched, the script is loaded
  # but not played: no OnLoad(), Tick() or hooks
  init: ->
    @messages ?= new GameMessages(@level)
    @arrow    ?= new ScriptArrow(@level)
    @load_script()

  # The rules of the level are played (zones, entities, script), except when
  # an official replay is watched: its events are applied (m_playEvents)
  play_events: ->
    !@level.ghosts.player?.official

  restart: ->
    @reset()
    @init()
    @level.sounds.play_music(@level.infos.music) # (the script may have changed it)
    @level.camera.reset_rotation()
    @arrow?.hide()

  # The bike that plays the level: the player, or the followed ghost when a
  # replay is watched (the script reacts to it)
  player: ->
    @level.camera.active_object()

  # SCRIPT

  load_script: ->
    code = @level.script.code
    return if !code || !code.trim() || typeof LuaVM == 'undefined'

    try
      @vm = new LuaVM({ print: (text) -> console.log("XMoto script: #{text}") })
      @api = new LuaGameApi(this)
      @vm.register('Game', @api.functions())
      @vm.load(code, @level.infos.identifier || 'level')
      # The actions of the main chunk are done at once and not recorded: X-Moto
      # does them in Scene::prePlayLevel, before the replay is created. When a
      # replay is watched, they are done in the first step (not in the replay)
      @execute_events(false) if @play_events()
      return if !@play_events()
      result = @call('OnLoad')
      @fail('OnLoad script function failed !') if result != undefined && !result # (nil is false, like lua_toboolean)
    catch error
      @fail("OnLoad script function failed !\n#{error.message}")

  # Calls a global function of the script (LuaLibBase::scriptCallBool/Void).
  # Returns undefined if the function doesn't exist, else its first result
  call: (name, args...) ->
    return undefined if !@vm || !@vm.has_function(name)
    results = @vm.call(name, args...)
    if results.length then results[0] else null

  # MyTable.MyFunction(args) if it exists (LuaLibBase::scriptCallTblVoid)
  call_method: (table, name, args...) ->
    return if !@vm
    try
      @vm.call_method(table, name, args...)
    catch error
      @fail("failed to invoke (tbl,void) #{table}.#{name}(): #{error.message}")

  # A script error stops the level in X-Moto: here the script is stopped and
  # the error is shown
  fail: (message) ->
    console.error("XMoto script error: #{message}")
    @messages?.add("Script error: #{message.split("\n").pop()}", 1000)
    @vm = null

  # STEP

  before_players: ->
    @time += 1
    @messages.update()

    if @play_events()
      @level.physics_blocks?.step()

      player = @player()
      if !player.dead && !player.finished
        @update_zones(player)
        player.update_entities()

    @update_timers()

    # Tick() every hundredth (Scene::updateLevel)
    cents = 0
    while @time - @last_tick > 1
      if @vm && @play_events()
        try
          result = @call('Tick')
          @fail('level script Tick() returned false') if result != undefined && !result
        catch error
          @fail("failed to invoke (bool) Tick(): #{error.message}")
      cents      += 1
      @last_tick += 1

    @next_state_dynamic_objects(cents)

  # EVENTS

  create_event: (action, win = false) ->
    @events.push({ win: win, action: action })

  # An event of X-Moto ({ type:, values... }), with the time of its creation
  create_typed_event: (event) ->
    event.time = @time
    @events.push({ win: false, action: (=> @apply_event(event)), record: event })

  # Scene::executeEvents: every event but the wins (they can create other
  # events), then the wins (dying and winning in the same step is dying)
  execute_events: (record = true) ->
    loop
      found = false
      i     = 0
      while i < @events.length
        if !@events[i].win
          found = true
          event = @events.splice(i, 1)[0]
          @recorded.push(event.record) if event.record && record # (X-Moto serializes it before its action)
          event.action()
        else
          i++
      break if !found

    while @events.length
      @events.shift().action()

    @process_delete_schedule()

  # Entities scheduled for termination (end of Scene::updateLevel)
  process_delete_schedule: ->
    schedule         = @delete_schedule
    @delete_schedule = []
    @kill_entity(entity) for entity in schedule

  # ZONES

  # Scene::_UpdateZones (wheels and HeadP, even when the rider looks left)
  update_zones: (moto) ->
    state = moto.physics.state
    p     = moto.physics.p

    for zone in @level.zones.list
      touch = Zones.circle_touch(zone, state.front_wheel, p.bike_wheel_radius) ||
              Zones.circle_touch(zone, state.rear_wheel,  p.bike_wheel_radius) ||
              Zones.circle_touch(zone, state.head,        p.rider_head_size)

      if touch && zone not in @zones_touching
        @zones_touching.push(zone)
        do (zone) => @create_event(=>
          @call_method(zone.id, 'OnEnter')
          @call_method(zone.id, 'OnEnterBy', 0)
        )
      else if !touch && zone in @zones_touching
        @zones_touching.splice(@zones_touching.indexOf(zone), 1)
        do (zone) => @create_event(=>
          @call_method(zone.id, 'OnLeave')
          @call_method(zone.id, 'OnLeaveBy', 0)
        )

  player_in_zone: (id) ->
    @zones_touching.some((zone) -> zone.id == id)

  # ENTITIES

  # The player starts to touch an entity (Scene::touchEntity, as an event)
  touch_entity: (moto, entity) ->
    @create_event(=>
      @call_method(entity.id, 'Touch')
      @call_method(entity.id, 'TouchBy', 0)

      switch entity.typeid
        when 'EndOfLevel'
          @create_event((=> @make_player_win()), true) if @remaining_strawberries() == 0
        when 'Wrecker'
          @create_event(=> @kill_player())
        when 'Strawberry'
          @create_typed_event({ type: 'EntityDestroyed', id: entity.id, taken: true })
        when 'Checkpoint'
          @activate_checkpoint(entity)
    )

  remaining_strawberries: ->
    (entity for entity in @level.entities.strawberries when entity.alive).length

  # Scene::entityDestroyed: the entity disappears at the end of the step
  destroy_entity: (entity, taken_by_player = false) ->
    return if !entity.alive || entity in @delete_schedule

    if entity.typeid == 'Strawberry'
      @level.particle_sources.spawn_stars(entity.position, @time)
      @level.sounds.play_theme_sound('PickUpStrawberry', @player().sound_options())
      @show_ghost_time_diff() if @play_events()
      @level.touch_controls?.vibrate(VIBRATION_STRAWBERRY)

    @delete_schedule.push(entity)

  # Scene::entityDestroyed ("update timediff") and DisplayDiffFromGhost: the
  # time of the strawberry is compared with the same strawberry (the 1st, the
  # 2nd...) of the ghosts raced against (the world record, the best run),
  # the biggest difference is shown ("+0.25": later than the ghost, in
  # seconds) for half the time of a message: green when earlier than the
  # ghost, red when later (white in X-Moto)
  show_ghost_time_diff: ->
    @taken_times.push(@time)
    ghosts = @level.ghosts.references()
    return if ghosts.length == 0

    diff = null
    for ghost in ghosts
      ghost.update_diff_to_player(@taken_times)
      diff = ghost.diff_to_player if diff == null || ghost.diff_to_player > diff
    color = if diff < 0 then DIFF_AHEAD else if diff > 0 then DIFF_BEHIND else 0xFFFFFF
    @messages.add(GameScene.format_diff(diff), MESSAGE_DURATION / 2, true, 'time', color)

  # "%+.2f" of the difference in hundredths
  @format_diff: (diff) ->
    "#{if diff < 0 then '-' else '+'}#{(Math.abs(diff) / 100).toFixed(2)}"

  # Scene::_KillEntity
  kill_entity: (entity) ->
    @level.entities.kill(entity)
    @destroyed.push(entity)

    # the last strawberry taken on the flower wins (an event of the next step)
    if @remaining_strawberries() == 0
      moto = @player()
      if !moto.dead && moto.touching.some((e) -> e.typeid == 'EndOfLevel')
        @create_event((=> @make_player_win()), true)

  # EVENTS OF THE SCRIPT (and of the official replays): SceneEvent::doAction

  apply_event: (e) ->
    level  = @level
    blocks = level.blocks

    switch e.type
      when 'Message'        then @messages.add(e.text, MESSAGE_DURATION, false, 'scripted')
      when 'ClearMessages'  then @messages.clear()

      when 'MoveBlock'      then @with_block(e.id, (block) -> blocks.move_block(block, e.x, e.y))
      when 'SetBlockCenter' then @with_block(e.id, (block) -> blocks.set_block_center(block, e.x, e.y))
      when 'SetBlockRotation' then @with_block(e.id, (block) -> blocks.set_block_rotation(block, e.angle))
      when 'SetBlockPos'
        @with_block(e.id, (block) ->
          blocks.set_block_position(block, e.x, e.y)
          level.physics_blocks.set_position(block, e.x, e.y) if block.position.physics
        )

      when 'SetDynamicBlockRotation'      then @add_dynamic_object(new SDynamicRotation('block', e.id, e.angle, e.radius, e.period, e.start, e.end))
      when 'SetDynamicBlockTranslation'   then @add_dynamic_object(new SDynamicTranslation('block', e.id, e.x, e.y, e.period, e.start, e.end))
      when 'SetDynamicBlockSelfRotation'  then @add_dynamic_object(new SDynamicSelfRotation('block', e.id, e.period, e.start, e.end))
      when 'SetDynamicEntityRotation'     then @add_dynamic_object(new SDynamicRotation('entity', e.id, e.angle, e.radius, e.period, e.start, e.end))
      when 'SetDynamicEntityTranslation'  then @add_dynamic_object(new SDynamicTranslation('entity', e.id, e.x, e.y, e.period, e.start, e.end))
      when 'SetDynamicEntitySelfRotation' then @add_dynamic_object(new SDynamicSelfRotation('entity', e.id, e.period, e.start, e.end))
      when 'SetDynamicBlockNone', 'SetDynamicEntityNone' then @remove_dynamic_objects_of(e.id)
      when 'SetPhysicsBlockSelfRotation'  then @add_dynamic_object(new SPhysicBlockSelfRotation(e.id, e.start, e.end, e.torque))
      when 'SetPhysicsBlockTranslation'   then @add_dynamic_object(new SPhysicBlockTranslation(e.id, e.x, e.y, e.period, e.start, e.end))

      when 'EntityDestroyed'
        entity = level.entities.find(e.id)
        @destroy_entity(entity, e.taken) if entity
      when 'SetEntityPos' then @with_entity(e.id, (entity) -> level.entities.set_position(entity, e.x, e.y))

      when 'SetGravity'
        @bike_event('gravity', e.x, e.y)
        level.physics_blocks.set_gravity(e.x, e.y)
      when 'SetPlayerPosition', 'SetPlayersPosition'
        @bike_event('position', e.x, e.y, (if e.right then 1 else -1))
      when 'AddForceToPlayer' then @bike_event('force', e.x, e.y, e.start, e.end)
      when 'PenaltyTime'
        if e.penalty > 0
          @time      += e.penalty
          @penalties += e.penalty

      when 'CameraZoom'             then level.camera.script_zoom(e.zoom)
      when 'CameraMove'             then level.camera.script_move(e.x, e.y)
      when 'CameraSetPos'           then level.camera.script_set_position(e.x, e.y)
      when 'CameraRotate'           then level.camera.set_desired_rotation(e.angle)
      when 'CameraAdaptToGravity'   then level.camera.adapt_rotation_to_gravity()
      when 'SetCameraRotationSpeed' then level.camera.set_rotation_speed(e.speed)

      when 'PlaceInGameArrow' then @arrow.place_in_game(e.x, e.y, e.angle)
      when 'PlaceScreenArrow' then @arrow.place_on_screen(e.x, e.y, e.angle)
      when 'HideArrow'        then @arrow.hide()

      when 'PlaySound' then level.sounds.play_script_sound(e.name, e.volume)
      when 'PlayMusic' then level.sounds.play_music(e.name)
      when 'StopMusic' then level.sounds.play_music('')

  # A block of the event must exist (X-Moto throws an exception, which stops
  # the level): the events of a replay are just ignored
  with_block: (id, action) ->
    block = @level.blocks.by_id[id]
    if block
      action(block)
    else if @play_events()
      @fail("Block '#{id}' doesn't exist")

  with_entity: (id, action) ->
    entity = @level.entities.find(id)
    if entity
      action(entity)
    else if @play_events()
      @fail("Entity '#{id}' doesn't exist")

  # PLAYER

  # (a watched replay has no player in X-Moto, only ghosts: what the script
  # does to the players, ex. from a timer, does nothing)

  # Scene::killPlayer
  kill_player: ->
    return if !@play_events()
    @player().kill()

  # Scene::makePlayerWin
  make_player_win: ->
    return if !@play_events()
    moto = @player()
    moto.win() if !moto.dead && !moto.finished

  # The level changes the bike of the player
  bike_event: (type, args...) ->
    return if !@play_events()
    Moto.apply_bike_event(@player(), type, args, @time)

  # CHECKPOINTS

  activate_checkpoint: (entity) ->
    @checkpoint =
      entity:    entity
      destroyed: @destroyed.slice()
      dir:       @player().physics.dir

    if @level.sounds.list['Checkpoint']
      @level.sounds.play_theme_sound('Checkpoint', @player().sound_options())

  # StateDeadJust::enter: the messages are cleared, and how to go on is shown
  # (X-Moto adds "Press ESC to display the menu": there's no such menu here)
  show_dead_message: ->
    @messages.clear()
    if @level.touch_controls?.active()
      # (a tap: back to the checkpoint if there is one, else the level again;
      # one line, in the middle of the screen)
      text = if @checkpoint then TOUCH_CHECKPOINT else TOUCH_RESTART
    else
      text  = if @checkpoint then JUSTDEAD_CHECKPOINT else ''
      text += "\n" + JUSTDEAD_RESTART
    @messages.add(text, DEAD_MESSAGE_DURATION, true)

  # Scene::playToCheckpoint (Backspace after a death)
  play_to_checkpoint: ->
    return if !@checkpoint

    @messages.clear()

    position = @checkpoint.entity.position
    @level.restart_at_checkpoint(position, @checkpoint.dir)
    @zones_touching = []

    # the entities destroyed after the checkpoint come back
    for entity in @destroyed when entity not in @checkpoint.destroyed
      @level.entities.revive(entity)
    @destroyed = @checkpoint.destroyed.slice()

    @call_method(@checkpoint.entity.id, 'OnUse')

  # TIMERS (ScriptTimer)

  timer: (name) ->
    @timers.find((timer) -> timer.name == name)

  create_timer: (name, delay, loops) ->
    @timers.push(name: name, delay: delay, loops: loops, last_call: @time, running: true, calls: 1)

  update_timers: ->
    i = 0
    while i < @timers.length
      timer = @timers[i]
      if timer.running
        if @time > timer.last_call + timer.delay
          timer.last_call = @time
          @call_method(timer.name, 'Tick', timer.calls)
          timer.calls++
      else
        timer.last_call = @time

      if timer.loops != 0 && timer.loops < timer.calls
        @timers.splice(i, 1)
      else
        i++

  # DYNAMIC BLOCKS AND ENTITIES (ScriptDynamicObjects)

  add_dynamic_object: (object) ->
    @dynamic_objects.push(object)

  remove_dynamic_objects_of: (id) ->
    @dynamic_objects = (object for object in @dynamic_objects when object.id != id)

  next_state_dynamic_objects: (cents) ->
    i = 0
    while i < @dynamic_objects.length
      if @dynamic_objects[i].next_state(this, cents) == false
        @dynamic_objects.splice(i, 1)
      else
        i++

  # HOOKS OF THE BIKE (SceneOnBikerHooks): the script is called at once

  # wheel: 1 (front), 2 (rear)
  wheel_touches: (wheel, touching) ->
    return if !@play_events()
    @call_hook("OnWheel#{wheel}Touchs", (if touching then 1 else 0))
    @call_hook("OnWheel#{wheel}TouchsBy", (if touching then 1 else 0), 0)

  somersault_done: (counterclock) ->
    return if !@play_events()
    @call_hook('OnSomersault', (if counterclock then 1 else 0))
    @call_hook('OnSomersaultBy', (if counterclock then 1 else 0), 0)

  call_hook: (name, args...) ->
    try
      @call(name, args...)
    catch error
      @fail("failed to invoke (void) #{name}(): #{error.message}")

  # KEYS (Game.SetKeyHook): called when the key is pressed
  key_pressed: (key) ->
    return false if !@play_events()
    player = @player()
    return false if player.dead || player.finished
    called = false
    for hook in @key_hooks when hook.key == key
      try
        @call(hook.function)
      catch error
        @fail("failed to invoke (void) #{hook.function}(): #{error.message}")
      called = true
    called
