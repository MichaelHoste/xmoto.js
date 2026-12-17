# The run of the player recorded as an X-Moto replay (.rpl), like X-Moto
# records it (src/xmoto/Replay.cpp: createReplay, storeState, storeBlocks,
# finishReplay, saveReplay_1 and saveReplay_3; Scene::getSerializedBikeState;
# SceneEvent::serialize). OfficialReplay reads it back.
#
# - Each step, after its events (end of Scene::updateLevel): the events done
#   by the level (scene.recorded) and, 25 times per second, the state of the
#   bike (SerializedBikeState, 44 bytes) and, in the levels with physics
#   blocks, their positions (only when they moved enough).
# - At the end of the level (Universe::finalizeReplay): the last state, the
#   finish time.
# - The file: format 3 in the levels with physics blocks, else 1
#   (Universe::saveReplayTemporary).
class ReplayRecorder

  FRAME_RATE       = 25  # XMSession::replayFrameRate
  STATE_SIZE       = 44  # sizeof(SerializedBikeState)
  STATES_PER_CHUNK = 512

  DIR_LEFT  = 0x01 # SER_BIKE_STATE_DIR_LEFT
  DIR_RIGHT = 0x02 # SER_BIKE_STATE_DIR_RIGHT

  # EntitySpeciality of the entities (MGE_EntityDestroyed)
  SPECIALITIES =
    PlayerStart:    2 # ET_ISSTART
    EndOfLevel:     3 # ET_MAKEWIN
    Wrecker:        4 # ET_KILL
    Strawberry:     5 # ET_ISTOTAKE
    ParticleSource: 6 # ET_PARTICLES_SOURCE
    Joint:          7 # ET_JOINT
    Checkpoint:     8 # ET_CHECKPOINT
  ET_NONE = 1

  # Replay::isPhysicBlockToSave
  MIN_DIFFMOVE          = 0.1
  MIN_DIFFROTATION      = 0.1
  MIN_FARDIFFTIME1      = 15
  MIN_FARPLAYERLENGTH1  = 5.0
  MIN_FARDIFFTIME2      = 80
  MIN_FARPLAYERLENGTH2  = 10.0
  MIN_FARDIFFTIME3      = 150
  MIN_LONGDIFFTIME      = 500
  MIN_LONGDIFFMOVE      = 0.05
  MIN_LONGDIFFROTATION  = 0.05

  constructor: (level) ->
    @level           = level
    @states          = []                  # SerializedBikeState (44 bytes each)
    @events          = new ReplayWriter()  # the events, serialized
    @recorded        = 0                   # events of scene.recorded already serialized
    @last_state_time = -100                # m_lastStateSerializationTime
    @moving_blocks   = null                # m_movingBlocksForSaving: { id, states: [{ time, x, y, rotation }] }
    @closed          = false
    @finished        = false
    @finish_time     = 0
    @no_saving       = false               # (back to a checkpoint: this run can't be saved)

  # Only the runs played by the player (not a watched replay, not the replay check)
  active: ->
    !@closed && @level.options.playable && !@level.options.check_replay

  # End of Scene::updateLevel (after executeEvents)
  step: ->
    return if !@active()
    scene = @level.scene
    @record_events()

    if scene.time - @last_state_time >= 100.0 / FRAME_RATE
      @last_state_time = scene.time
      moto = @level.moto
      if !moto.dead && !moto.finished
        @store_state(moto, scene.time)
        @store_blocks(scene.time, false)

  # Universe::finalizeReplay: the last state, the finish time
  finish: (finished) ->
    return if !@active()
    scene = @level.scene
    @record_events()
    @store_state(@level.moto, scene.time)
    @store_blocks(scene.time, true)
    @closed      = true
    @finished    = finished
    @finish_time = if finished then scene.time else 0

  # A finished run that can be saved
  savable: ->
    @closed && @finished && !@no_saving

  # Scene::executeEvents with the recorder: SceneEvent::serialize
  record_events: ->
    recorded = @level.scene.recorded
    while @recorded < recorded.length
      @serialize_event(recorded[@recorded++])

  serialize_event: (event) ->
    type = OfficialReplay.event_type(event.type)
    return if !type? # (not an event of X-Moto)
    [name, fields] = OfficialReplay.EVENTS[type]
    return if fields.length == 0 && name.indexOf('Player') == 0 # (the events of the players are never saved)

    values = event
    if event.type == 'EntityDestroyed'
      entity = @level.entities.find(event.id)
      values =
        id:          event.id
        entity_type: if entity then (SPECIALITIES[entity.typeid] || ET_NONE) else ET_NONE
        size:        if entity then entity.size.r else 0
        x:           if entity then entity.position.x else 0
        y:           if entity then entity.position.y else 0

    w = @events
    w.float(ReplayRecorder.time_to_float(event.time))
    w.int(type)
    for [field, kind] in fields
      value = values[field]
      switch kind
        when 'string'               then w.string(String(value ? ''))
        when 'int'                  then w.int(value | 0)
        when 'float'                then w.float(value ? 0)
        when 'bool'                 then w.byte(if value then 1 else 0)
        when 'time'                 then w.float(ReplayRecorder.time_to_float(value | 0))
        when 'period', 'self_period' then w.float(ReplayRecorder.time_to_float((value | 0) * 100))
    return

  # GameApp::timeToFloat: hundredths => seconds (+0.001 so that 100 isn't 0.99999)
  @time_to_float: (time) ->
    Math.fround(time / 100.0 + 0.001)

  # Scene::getSerializedBikeState
  store_state: (moto, time) ->
    F      = Math.fround
    p      = moto.physics
    s      = p.state
    right  = p.dir == 1
    suffix = if right then '' else '2'
    rider  = (s[name + suffix] for name in ['elbow', 'shoulder', 'lower_body', 'knee'])

    max_x = F(0)
    max_y = F(0)
    for point in [s.front_wheel, s.rear_wheel].concat(rider) when point
      dx = Math.abs(F(s.center.x - point.x))
      dy = Math.abs(F(s.center.y - point.y))
      max_x = dx if dx > max_x
      max_y = dy if dy > max_y

    bytes = new Uint8Array(STATE_SIZE)
    view  = new DataView(bytes.buffer)
    view.setUint8(0, if right then DIR_RIGHT else DIR_LEFT)
    view.setFloat32(4,  ReplayRecorder.time_to_float(time), true)
    view.setFloat32(8,  s.center.x, true)
    view.setFloat32(12, s.center.y, true)
    view.setFloat32(16, max_x, true)
    view.setFloat32(20, max_y, true)
    view.setUint16(24, ReplayRecorder.matrix_to_16_bits(s.rear_wheel_rot),  true)
    view.setUint16(26, ReplayRecorder.matrix_to_16_bits(s.front_wheel_rot), true)
    view.setUint16(28, ReplayRecorder.matrix_to_16_bits(s.frame_rot),       true)

    settings = p.p
    rpm = Math.trunc(F(F(F(p.engine_rpm - settings.engine_rpm_min) / settings.engine_rpm_max) * 255.0)) # (sic: / max)
    view.setUint8(30, Math.max(0, Math.min(255, rpm)))

    coord = (offset, point) ->
      view.setInt8(offset,     ReplayRecorder.coord_to_8_bits(s.center.x, max_x, point.x))
      view.setInt8(offset + 1, ReplayRecorder.coord_to_8_bits(s.center.y, max_y, point.y))
    coord(31, s.rear_wheel)
    coord(33, s.front_wheel)
    coord(35 + 2 * i, point) for point, i in rider when point

    @states.push(bytes)

  # BikeState::_MatrixTo16Bits: the first column, 8 bits each
  @matrix_to_16_bits: (m) ->
    F = Math.fround
    c = (value) -> Math.max(0, Math.min(255, Math.trunc(F(F(value * 127.0) + 127.0))))
    (c(m[0]) << 8) | c(m[2])

  # BikeState::_MapCoordTo8Bits (a division by 0 gives -127, like the (int)
  # of X-Moto on x86)
  @coord_to_8_bits: (ref, max, coord) ->
    F = Math.fround
    n = F(F(127.0 * F(coord - ref)) / max)
    n = if isFinite(n) then Math.trunc(n) else -127
    Math.max(-127, Math.min(127, n))

  # Replay::storeBlocks: the physics blocks that moved enough
  store_blocks: (time, force_save_all) ->
    physics_blocks = @level.physics_blocks
    return if !physics_blocks?.space # (Level::isPhysics)

    @moving_blocks ?= ({ id: b.block.id, states: [] } for b in physics_blocks.blocks)
    center = @level.moto.physics.state.center

    for physics_block, i in physics_blocks.blocks
      saved    = @moving_blocks[i]
      position = ReplayRecorder.dynamic_position(physics_block)
      rotation = ReplayRecorder.dynamic_rotation(physics_block)
      if @physics_block_to_save(time, saved.states, position, rotation, center, force_save_all)
        saved.states.push({ time: time, x: position.x, y: position.y, rotation: rotation })
    return

  # DynamicPosition and DynamicRotation of the block (PhysicsBlocks#update_block)
  @dynamic_position: (physics_block) ->
    state = physics_block.js_block?.dynamic_state
    if state && !physics_block.offset then state.position else physics_block.position

  @dynamic_rotation: (physics_block) ->
    state = physics_block.js_block?.dynamic_state
    if state && !physics_block.offset then state.rotation else physics_block.rotation

  # Replay::isPhysicBlockToSave
  physics_block_to_save: (time, states, position, rotation, center, force_save_all) ->
    F = Math.fround
    return true if force_save_all || states.length == 0

    previous = states[states.length - 1]
    return false if time < previous.time + MIN_FARDIFFTIME1

    dx       = F(center.x - position.x)
    dy       = F(center.y - position.y)
    distance = F(Math.sqrt(F(F(dx * dx) + F(dy * dy))))

    moved = (limit, limit_rotation) ->
      Math.abs(F(previous.x - position.x)) > limit ||
      Math.abs(F(previous.y - position.y)) > limit ||
      Math.abs(F(previous.rotation - rotation)) > limit_rotation

    if moved(MIN_DIFFMOVE, MIN_DIFFROTATION)
      return false if distance >= MIN_FARPLAYERLENGTH1 && time <= previous.time + MIN_FARDIFFTIME2
      return false if distance >= MIN_FARPLAYERLENGTH2 && time <= previous.time + MIN_FARDIFFTIME3
      return true

    return false if time <= previous.time + MIN_LONGDIFFTIME
    moved(MIN_LONGDIFFMOVE, MIN_LONGDIFFROTATION)

  # The .rpl file (Replay::saveReplay_3 or saveReplay_1): a promise of its bytes
  file: (player_name) ->
    physics = @moving_blocks? # (Level::isPhysics)
    header  = new ReplayWriter()
    header.byte(if physics then 3 else 1)
    header.int(0x12345678) # endianness guard
    header.short_string(@level.infos.identifier || '')
    header.short_string(player_name || '')
    header.float(FRAME_RATE)
    header.int(STATE_SIZE)
    header.byte(if @finished then 1 else 0)
    header.float(ReplayRecorder.time_to_float(@finish_time))

    events = @events.bytes()
    chunks = (@states.slice(i, i + STATES_PER_CHUNK) for i in [0...@states.length] by STATES_PER_CHUNK)
    concat = (parts) -> ReplayWriter.concat(parts)

    if physics
      data = new ReplayWriter()
      data.int(events.length)
      data.raw(events)
      data.int(chunks.length)
      for chunk in chunks
        data.int(chunk.length)
        data.raw(concat(chunk))

      moved = (m for m in @moving_blocks when m.states.length > 1) # (one state: the block didn't move)
      data.int(moved.length)
      for m in moved
        data.string(m.id)
        data.int(m.states.length)
        for s in m.states
          data.int(s.time)
          data.float(s.x)
          data.float(s.y)
          data.float(s.rotation)

      raw = data.bytes()
      ReplayWriter.deflate(raw).then((compressed) ->
        header.int(raw.length)
        header.int(compressed.length)
        header.raw(compressed)
        header.bytes()
      )
    else
      parts = [ReplayWriter.deflate(events)].concat(ReplayWriter.deflate(concat(chunk)) for chunk in chunks)
      Promise.all(parts).then((compressed) ->
        header.int(events.length)
        header.byte(1) # compressed
        header.int(compressed[0].length)
        header.raw(compressed[0])
        header.int(chunks.length)
        for chunk, i in chunks
          header.int(chunk.length)
          header.byte(1) # compressed
          header.int(compressed[i + 1].length)
          header.raw(compressed[i + 1])
        header.bytes()
      )


# Little-endian writer of X-Moto files (XMFS::write* and DBuffer <<)
class ReplayWriter

  constructor: ->
    @buffer = new Uint8Array(1024)
    @view   = new DataView(@buffer.buffer)
    @length = 0

  reserve: (size) ->
    return if @length + size <= @buffer.length
    bigger = new Uint8Array(Math.max(@buffer.length * 2, @length + size))
    bigger.set(@buffer.subarray(0, @length))
    @buffer = bigger
    @view   = new DataView(@buffer.buffer)

  byte: (value) ->
    @reserve(1)
    @view.setUint8(@length, value & 0xff)
    @length += 1

  int: (value) ->
    @reserve(4)
    @view.setInt32(@length, value, true)
    @length += 4

  float: (value) ->
    @reserve(4)
    @view.setFloat32(@length, value, true)
    @length += 4

  raw: (bytes) ->
    @reserve(bytes.length)
    @buffer.set(bytes, @length)
    @length += bytes.length

  # XMFS::writeString: 1 byte of length
  short_string: (text) ->
    bytes = new TextEncoder().encode(text).subarray(0, 255)
    @byte(bytes.length)
    @raw(bytes)

  # DBuffer << std::string: 4 bytes of length
  string: (text) ->
    bytes = new TextEncoder().encode(text)
    @int(bytes.length)
    @raw(bytes)

  bytes: ->
    @buffer.slice(0, @length)

  @concat: (parts) ->
    size   = 0
    size  += part.length for part in parts
    result = new Uint8Array(size)
    offset = 0
    for part in parts
      result.set(part, offset)
      offset += part.length
    result

  # zlib's compress (CompressionStream "deflate" is the zlib format)
  @deflate: (bytes) ->
    stream = new Blob([bytes]).stream().pipeThrough(new CompressionStream('deflate'))
    new Response(stream).arrayBuffer().then((buffer) -> new Uint8Array(buffer))
