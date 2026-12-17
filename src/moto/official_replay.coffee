# Replays of the original X-Moto (.rpl files of xmoto.org and of the game):
# port of Replay::openReplay (src/xmoto/Replay.cpp), formats 0, 1 and 3.
#
# They don't contain the keys pressed: they contain the state of the bike 25
# times per second (SerializedBikeState: the frame in floats, the wheels and the
# rider in 8 bits around it), the events of the level with their time (entities
# destroyed, messages and every Game.* action of the script) and, in format 3,
# the positions of the physics blocks.
#
#   OfficialReplay.load(source).then (replay) -> ...
#   source: an url, an ArrayBuffer, a typed array or a Blob/File
F = Math.fround

class OfficialReplay

  STATE_SIZE = 44 # sizeof(SerializedBikeState)

  DIR_LEFT  = 0x01 # SER_BIKE_STATE_DIR_LEFT
  DIR_RIGHT = 0x02 # SER_BIKE_STATE_DIR_RIGHT

  # GameEventType (src/xmoto/GameEvents.h) and what is serialized after the
  # time and the type (SceneEvent::serialize, then the event's own serialize).
  # The events of the players (deaths, zones, entities touched) are never saved.
  EVENTS =
    0:  ['PlayersDie',                  []]
    1:  ['PlayersEnterZone',            []]
    2:  ['PlayersLeaveZone',            []]
    3:  ['PlayersToucheEntity',         []]
    4:  ['EntityDestroyed',             [['id', 'string'], ['entity_type', 'int'], ['size', 'float'], ['x', 'float'], ['y', 'float']]]
    5:  ['ClearMessages',               []]
    6:  ['PlaceInGameArrow',            [['x', 'float'], ['y', 'float'], ['angle', 'float']]]
    7:  ['PlaceScreenArrow',            [['x', 'float'], ['y', 'float'], ['angle', 'float']]]
    8:  ['HideArrow',                   []]
    9:  ['Message',                     [['text', 'string']]]
    10: ['MoveBlock',                   [['id', 'string'], ['x', 'float'], ['y', 'float']]]
    11: ['SetBlockPos',                 [['id', 'string'], ['x', 'float'], ['y', 'float']]]
    12: ['SetGravity',                  [['x', 'float'], ['y', 'float']]]
    13: ['SetPlayersPosition',          [['x', 'float'], ['y', 'float'], ['right', 'bool']]]
    14: ['SetEntityPos',                [['id', 'string'], ['x', 'float'], ['y', 'float']]]
    15: ['SetBlockCenter',              [['id', 'string'], ['x', 'float'], ['y', 'float']]]
    16: ['SetBlockRotation',            [['id', 'string'], ['angle', 'float']]]
    17: ['SetDynamicEntityRotation',    [['id', 'string'], ['angle', 'float'], ['radius', 'float'], ['period', 'period'], ['start', 'int'], ['end', 'int']]]
    18: ['SetDynamicEntityTranslation', [['id', 'string'], ['x', 'float'], ['y', 'float'], ['period', 'period'], ['start', 'int'], ['end', 'int']]]
    19: ['SetDynamicEntityNone',        [['id', 'string']]]
    20: ['CameraZoom',                  [['zoom', 'float']]]
    21: ['CameraMove',                  [['x', 'float'], ['y', 'float']]]
    22: ['SetDynamicBlockRotation',     [['id', 'string'], ['angle', 'float'], ['radius', 'float'], ['period', 'period'], ['start', 'int'], ['end', 'int']]]
    23: ['SetDynamicBlockTranslation',  [['id', 'string'], ['x', 'float'], ['y', 'float'], ['period', 'period'], ['start', 'int'], ['end', 'int']]]
    24: ['SetDynamicBlockNone',         [['id', 'string']]]
    25: ['PenaltyTime',                 [['penalty', 'time']]] # (not 'time': the time of the event)
    26: ['PlayerDies',                  []]
    27: ['PlayerEntersZone',            []]
    28: ['PlayerLeavesZone',            []]
    29: ['PlayerTouchesEntity',         []]
    30: ['SetPlayerPosition',           [['x', 'float'], ['y', 'float'], ['right', 'bool'], ['player', 'int']]]
    31: ['SetDynamicBlockSelfRotation', [['id', 'string'], ['period', 'self_period'], ['start', 'int'], ['end', 'int']]]
    32: ['SetDynamicEntitySelfRotation',[['id', 'string'], ['period', 'self_period'], ['start', 'int'], ['end', 'int']]]
    33: ['CameraRotate',                [['angle', 'float']]]
    34: ['CameraAdaptToGravity',        []]
    35: ['AddForceToPlayer',            [['x', 'float'], ['y', 'float'], ['start', 'int'], ['end', 'int'], ['player', 'int']]]
    36: ['SetCameraRotationSpeed',      [['speed', 'float']]]
    37: ['PlaySound',                   [['name', 'string'], ['volume', 'float']]]
    38: ['PlayMusic',                   [['name', 'string']]]
    39: ['StopMusic',                   []]
    41: ['SetPhysicsBlockSelfRotation', [['id', 'string'], ['torque', 'int'], ['start', 'int'], ['end', 'int']]]
    42: ['SetPhysicsBlockTranslation',  [['id', 'string'], ['x', 'float'], ['y', 'float'], ['period', 'period'], ['start', 'int'], ['end', 'int']]]
    43: ['CameraSetPos',                [['x', 'float'], ['y', 'float']]]

  @EVENTS: EVENTS

  # The number of an event (GameEventType) from its name (ReplayRecorder)
  @event_type: (name) ->
    if !OfficialReplay.event_types
      OfficialReplay.event_types = {}
      OfficialReplay.event_types[event[0]] = Number(type) for type, event of EVENTS
    OfficialReplay.event_types[name]

  @load: (source) ->
    bytes = if typeof source == 'string'
      fetch(source).then((response) ->
        throw new Error("XMoto replay: #{source} (#{response.status})") if !response.ok
        response.arrayBuffer()
      )
    else if source instanceof Blob
      source.arrayBuffer()
    else
      Promise.resolve(source)

    bytes.then((buffer) -> OfficialReplay.parse(buffer))

  # zlib's uncompress (DecompressionStream "deflate" is the zlib format)
  @inflate: (bytes) ->
    stream = new Blob([bytes]).stream().pipeThrough(new DecompressionStream('deflate'))
    new Response(stream).arrayBuffer().then((buffer) -> new Uint8Array(buffer))

  # GameApp::floatToTime: seconds (float) => hundredths
  @float_to_time: (seconds) ->
    Math.trunc(seconds * 100.0)

  @parse: (buffer) ->
    bytes = if buffer instanceof Uint8Array then buffer else new Uint8Array(buffer.buffer ? buffer, buffer.byteOffset ? 0, buffer.byteLength)
    file  = new ReplayReader(bytes)

    replay         = new OfficialReplay()
    replay.version = file.byte()
    throw new Error("XMoto replay: unsupported version (#{replay.version})") if replay.version not in [0, 1, 3]
    throw new Error("XMoto replay: wrong endianness") if file.int() != 0x12345678

    replay.level_id    = file.short_string()
    replay.player      = file.short_string()
    replay.frame_rate  = file.float()
    replay.state_size  = file.int()
    replay.finished    = file.byte() != 0
    replay.finish_time = OfficialReplay.float_to_time(file.float())
    throw new Error("XMoto replay: unknown state size (#{replay.state_size})") if replay.state_size < STATE_SIZE - 1

    if replay.version == 3
      size       = file.int()
      compressed = file.int()
      OfficialReplay.inflate(file.bytes(compressed)).then((data) ->
        throw new Error("XMoto replay: wrong size of data") if data.length != size
        replay.read_3(new ReplayReader(data))
        replay
      )
    else
      replay.read_1(file).then(-> replay)

  # Replay::openReplay_1 (formats 0 and 1): events and chunks compressed one by one
  read_1: (file) ->
    events = Promise.resolve(new Uint8Array(0))
    if @version == 1
      size = file.int()
      if file.byte() != 0
        events = OfficialReplay.inflate(file.bytes(file.int()))
      else
        events = Promise.resolve(file.bytes(size))

    chunks = for i in [0...file.int()]
      count = file.int()
      if file.byte() != 0
        OfficialReplay.inflate(file.bytes(file.int()))
      else
        Promise.resolve(file.bytes(count * @state_size))

    Promise.all([events].concat(chunks)).then((parts) =>
      @events = @read_events(new ReplayReader(parts[0]))
      @read_states(parts.slice(1))
      @moving_blocks = []
    )

  # Replay::openReplay_3: one compressed block with the events, the chunks and
  # the positions of the physics blocks
  read_3: (data) ->
    @events = @read_events(new ReplayReader(data.bytes(data.int())))

    chunks = for i in [0...data.int()]
      data.bytes(data.int() * @state_size)
    @read_states(chunks)

    @moving_blocks = for i in [0...data.int()]
      name   = data.string()
      states = for j in [0...data.int()]
        { time: data.int(), x: data.float(), y: data.float(), rotation: data.float() }
      { id: name, states: states }

  # Scene::unserializeGameEvents
  read_events: (data) ->
    events = []
    while data.remaining() > 0
      time = OfficialReplay.float_to_time(data.float())
      type = data.int()
      throw new Error("XMoto replay: can't read the event of type #{type}") if !EVENTS[type]
      [name, fields] = EVENTS[type]

      event = { time: time, type: name }
      for [field, kind] in fields
        event[field] = switch kind
          when 'string'      then data.string()
          when 'int'         then data.int()
          when 'float'       then data.float()
          when 'bool'        then data.byte() != 0
          when 'time'        then OfficialReplay.float_to_time(data.float())
          when 'period'      then Math.trunc(OfficialReplay.float_to_time(data.float()) / 100)
          when 'self_period' then OfficialReplay.float_to_time(F(data.float() / 100))
      events.push(event)
    events

  read_states: (chunks) ->
    @chunks = chunks
    @states = @decode_states(false)
    throw new Error("XMoto replay: no state") if !@states.length

  decode_states: (unbiased) ->
    settings = BikePhysics.float_settings(Constants.physics)
    anchors  = BikePhysics.anchors(settings)

    states = []
    for chunk in @chunks
      view = new DataView(chunk.buffer, chunk.byteOffset, chunk.byteLength)
      for offset in [0...chunk.byteLength] by @state_size
        states.push(OfficialReplay.decode_state(view, offset, settings, anchors, unbiased))
    states

  # The states for the replay check: the positions of the wheels and of the
  # rider are in the middle of their 8-bit interval (X-Moto truncates them
  # toward the frame: decoded as X-Moto does, they are a bit too close to it)
  unbiased_states: ->
    @unbiased ?= @decode_states(true)

  # BikeState::convertStateFromReplay: the state of the bike from the
  # SerializedBikeState (the positions of the rider are those of its direction)
  @decode_state: (view, o, p, a, unbiased = false) ->
    flags     = view.getUint8(o)
    frame_x   = view.getFloat32(o + 8,  true)
    frame_y   = view.getFloat32(o + 12, true)
    max_x     = view.getFloat32(o + 16, true)
    max_y     = view.getFloat32(o + 20, true)
    coord     = (ref, max, offset) ->
      c = view.getInt8(o + offset)
      c += Math.sign(c) * 0.5 if unbiased && Math.abs(c) < 127 # (_MapCoordTo8Bits truncates, except for the farthest point: 127)
      F(ref + F(F(c / 127.0) * max))
    point     = (offset) -> { x: coord(frame_x, max_x, offset), y: coord(frame_y, max_y, offset + 1) }

    s =
      game_time:       OfficialReplay.float_to_time(view.getFloat32(o + 4, true))
      dir:             if flags & DIR_RIGHT then 1 else if flags & DIR_LEFT then -1 else 0
      center:          { x: frame_x, y: frame_y }
      rear_wheel:      point(31)
      front_wheel:     point(33)
      rear_wheel_rot:  OfficialReplay.matrix(view.getUint16(o + 24, true))
      front_wheel_rot: OfficialReplay.matrix(view.getUint16(o + 26, true))
      frame_rot:       OfficialReplay.matrix(view.getUint16(o + 28, true))
      engine_rpm:      F(p.engine_rpm_min + F(F(F(p.engine_rpm_max - p.engine_rpm_min) * view.getUint8(o + 30)) / 255.0))

    frame_point = (anchor) ->
      r = s.frame_rot
      { x: F(F(F(anchor.x * r[0]) + F(anchor.y * r[1])) + frame_x), y: F(F(F(anchor.x * r[2]) + F(anchor.y * r[3])) + frame_y) }

    s.swing_anchor  = frame_point(a.ar)
    s.front_anchor  = frame_point(a.af)
    s.swing_anchor2 = frame_point(a.ar2)
    s.front_anchor2 = frame_point(a.af2)
    s.r_front_wheel = frame_point(a.front)
    s.r_rear_wheel  = frame_point(a.rear)

    suffix = if s.dir == -1 then '2' else ''
    if s.dir != 0
      s["hand#{suffix}"]       = frame_point(if s.dir == 1 then a.hand else a.hand2)
      s["foot#{suffix}"]       = frame_point(if s.dir == 1 then a.foot else a.foot2)
      s["elbow#{suffix}"]      = point(35)
      s["shoulder#{suffix}"]   = point(37)
      s["lower_body#{suffix}"] = point(39)
      s["knee#{suffix}"]       = point(41)
      s["head#{suffix}"]       = OfficialReplay.head(s["shoulder#{suffix}"], s["lower_body#{suffix}"], p.rider_neck_length)
    s

  # BikeState::_16BitsToMatrix: the first column in 2 x 8 bits, normalized
  @matrix: (n16) ->
    m0 = F((((n16 & 0xff00) >> 8) - 127.0) / 127.0)
    m2 = F(((n16 & 0xff) - 127.0) / 127.0)
    d  = F(Math.sqrt(F(F(m0 * m0) + F(m2 * m2))))
    return [1, 0, 0, 1] if d == 0
    m0 = F(m0 / d)
    m2 = F(m2 / d)
    [m0, -m2, m2, m0]

  # HeadP: the shoulder + the neck, in the direction of the torso
  @head: (shoulder, lower_body, neck) ->
    vx = F(shoulder.x - lower_body.x)
    vy = F(shoulder.y - lower_body.y)
    l  = F(Math.sqrt(F(F(vx * vx) + F(vy * vy))))
    return { x: shoulder.x, y: shoulder.y } if l == 0
    { x: F(shoulder.x + F(F(vx / l) * neck)), y: F(shoulder.y + F(F(vy / l) * neck)) }


# Little-endian reader of X-Moto files (XMFS::read* and DBuffer >>)
class ReplayReader

  constructor: (bytes) ->
    @data   = bytes
    @view   = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength)
    @offset = 0

  remaining: ->
    @data.length - @offset

  check: (size) ->
    throw new Error("XMoto replay: unexpected end of file") if @offset + size > @data.length

  byte: ->
    @check(1)
    @view.getInt8(@offset++)

  int: ->
    @check(4)
    value = @view.getInt32(@offset, true)
    @offset += 4
    value

  float: ->
    @check(4)
    value = @view.getFloat32(@offset, true)
    @offset += 4
    value

  bytes: (size) ->
    @check(size)
    part = @data.subarray(@offset, @offset + size)
    @offset += size
    part

  # UTF-8, until the first NUL (X-Moto builds its strings from C strings)
  text: (size) ->
    bytes = @bytes(size)
    end   = bytes.indexOf(0)
    bytes = bytes.subarray(0, end) if end != -1
    new TextDecoder('utf-8').decode(bytes)

  # XMFS::readString: 1 byte of length
  short_string: ->
    size = @byte() & 0xff
    @text(size)

  # DBuffer >> std::string: 4 bytes of length
  string: ->
    size = @int()
    throw new Error("XMoto replay: wrong string") if size < 0 || size >= 512
    @text(size)

# For the pages (index.html opens the dropped .rpl files)
window.OfficialReplay = OfficialReplay if typeof window != 'undefined'
