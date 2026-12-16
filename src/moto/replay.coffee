# Sere here for replay informations :
# https://github.com/MichaelHoste/xmoto.js/issues/8
class Replay

  constructor: (level) ->
    @level   = level
    @success = false
    @steps   = 0
    @inputs  =
      up_down:       []
      up_up:         []
      down_down:     []
      down_up:       []
      left_down:     []
      left_up:       []
      right_down:    []
      right_up:      []
      space_pressed: []
    @key_steps   = {}
    @bike_events = [] # [step, type, args]: changes of the bike by the level (gravity...)

  clone: ->
    new_replay = new Replay(@level)
    new_replay.success     = @success
    new_replay.steps       = @steps
    new_replay.time        = @time
    new_replay.bike_events = @bike_events.map((event) -> [event[0], event[1], event[2].slice(), event[3]])

    # Copy inputs
    for key in [ 'up_down', 'up_up', 'down_down', 'down_up', 'left_down',
                 'left_up', 'right_down', 'right_up', 'space_pressed' ]
      new_replay.inputs[key] = @inputs[key].slice() # copy array

    # Copy key-steps (snapshots of BikePhysics)
    for key, value of @key_steps
      new_replay.key_steps[key] = value.slice()

    return new_replay

  # The level changed the bike at this step (Game.SetGravity, SetPlayerPosition,
  # AddForceToPlayer): the ghosts do the same
  add_bike_event: (type, args, time) ->
    @bike_events.push([@level.physics.steps, type, args, time])
    @bike_events_by_step = null

  bike_events_at: (step) ->
    if !@bike_events_by_step
      @bike_events_by_step = {}
      (@bike_events_by_step[event[0]] ?= []).push(event) for event in @bike_events
    @bike_events_by_step[step] || []

  add_step: ->
    @steps = @level.physics.steps
    @add_inputs()
    @add_key_steps()

  add_inputs: ->
    input = @level.input

    for key in [ 'up', 'down', 'left', 'right']
      if input[key] && @is_up(key)
        @inputs["#{key}_down"].push(@steps)
      else if !input[key] && @is_down(key)
        @inputs["#{key}_up"].push(@steps)

    if input.space
      @inputs['space_pressed'].push(@steps)

  add_key_steps: ->
    if @steps % Constants.replay_key_step == 0 && @level.moto.physics.snapshot
      @key_steps[@steps.toString()] = @level.moto.physics.snapshot()

  # TODO dichotomic search
  last: (input) ->
    last_element = null
    input_length = @inputs[input].length

    steps = @level.physics.steps
    for element, i in @inputs[input]
      if element <= steps && (i+1 > input_length-1 || @inputs[input][i+1] > steps)
        last_element = element
        break

    return last_element

  is_up: (key) ->
    @last("#{key}_up") >= @last("#{key}_down")

  is_down: (key) ->
    @last("#{key}_down") >= @last("#{key}_up")

  is_pressed: (key) ->
    @last("#{key}_pressed") == @level.physics.steps

  # Returns false if the replay was made with another physics (not playable)
  load: (data) ->
    splitted  = data.split("\n")
    key_steps = ReplayConversionService.string_to_key_steps(splitted[1])
    return false if !key_steps

    @inputs      = ReplayConversionService.string_to_inputs(splitted[0])
    @key_steps   = key_steps.key_steps
    @steps       = key_steps.steps
    @bike_events = if splitted[2] then JSON.parse(LZString.decompressFromBase64(splitted[2])) else []
    @success     = true
    true

  save: ->
    inputs_string    = ReplayConversionService.inputs_to_string(@inputs)
    key_steps_string = ReplayConversionService.key_steps_to_string(@key_steps, @steps)
    replay_string    = inputs_string + "\n" + key_steps_string
    replay_string   += "\n" + LZString.compressToBase64(JSON.stringify(@bike_events)) if @bike_events.length

    $.post(@level.options.scores_path,
      level:  @level.infos.identifier
      time:   @level.scene.time # hundredths (with the penalties of the level)
      steps:  @steps
      replay: replay_string
    )
