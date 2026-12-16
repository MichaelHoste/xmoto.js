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
class GameScene

  constructor: (level) ->
    @level = level
    @reset()

  reset: ->
    @time            = 0  # game time in hundredths (m_time: steps + penalties)
    @last_tick       = 0  # m_lastCallToEveryHundreath
    @events          = [] # { win: bool, action: -> }
    @dynamic_objects = [] # SDynamic* (moves of blocks and entities)
    @timers          = [] # ScriptTimer
    @key_hooks       = [] # { key:, function: }
    @zones_touching  = [] # zones touched by the player
    @checkpoint      = null
    @destroyed       = [] # entities destroyed (for the checkpoints)
    @delete_schedule = [] # entities destroyed during the step (m_DelSchedule)
    @vm              = null
    @messages?.remove_all()

  # Load the script of the level and call OnLoad() (Scene::playInitLevel)
  init: ->
    @messages ?= new GameMessages(@level)
    @arrow    ?= new ScriptArrow(@level)
    @load_script()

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
    @level.physics_blocks?.step()

    player = @player()
    if !player.dead && !player.finished
      @update_zones(player)
      player.update_entities()

    @update_timers()

    # Tick() every hundredth (Scene::updateLevel)
    cents = 0
    while @time - @last_tick > 1
      if @vm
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

  # Scene::executeEvents: every event but the wins (they can create other
  # events), then the wins (dying and winning in the same step is dying)
  execute_events: ->
    loop
      found = false
      i     = 0
      while i < @events.length
        if !@events[i].win
          found = true
          event = @events.splice(i, 1)[0]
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
          @create_event(=> @destroy_entity(entity, true))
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

    @delete_schedule.push(entity)

  # Scene::_KillEntity
  kill_entity: (entity) ->
    @level.entities.kill(entity)
    @destroyed.push(entity)

    # the last strawberry taken on the flower wins (an event of the next step)
    if @remaining_strawberries() == 0
      moto = @player()
      if !moto.dead && moto.touching.some((e) -> e.typeid == 'EndOfLevel')
        @create_event((=> @make_player_win()), true)

  # PLAYER

  # Scene::killPlayer
  kill_player: ->
    @player().kill()

  # Scene::makePlayerWin
  make_player_win: ->
    moto = @player()
    moto.win() if !moto.dead && !moto.finished

  # The level changes the bike (recorded in the replay for the ghosts)
  bike_event: (type, args...) ->
    moto = @player()
    @level.replay.add_bike_event(type, args, @time) if !moto.ghost
    Moto.apply_bike_event(moto, type, args, @time)

  # CHECKPOINTS

  activate_checkpoint: (entity) ->
    @checkpoint =
      entity:    entity
      destroyed: @destroyed.slice()
      dir:       @player().physics.dir

    if @level.sounds.list['Checkpoint']
      @level.sounds.play_theme_sound('Checkpoint', @player().sound_options())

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

  # KEYS (Game.SetKeyHook): called when the key is pressed
  key_pressed: (key) ->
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
