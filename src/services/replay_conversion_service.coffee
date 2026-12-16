# Convert replay from object to minified string to be send to the server
# And vice versa
class ReplayConversionService

  # String is like : "keyA:199,240,569|keyB:29,40,55..."
  @inputs_to_string: (inputs) ->
    string = ''

    for key in [ 'up_down', 'up_up', 'down_down', 'down_up', 'left_down',
                 'left_up', 'right_down', 'right_up', 'space_pressed' ]
      string += "#{key}:"
      for step in inputs[key]
        string += "#{step},"
      string = string.slice(0, -1) if string[string.length - 1] == ',' # remove last ',' if any
      string += '|'
    string = string.slice(0, -1)                                       # remove last '|'

    return LZString.compressToBase64(string)

  @string_to_inputs: (string) ->
    inputs = {}
    string = LZString.decompressFromBase64(string)
    keys   = string.split('|')

    for key in keys
      splitted = key.split(':')
      name     = splitted[0]
      values   = splitted[1].split(',')

      inputs[name] = []
      if values[0] != ''
        for step, i in values
          inputs[name][i] = parseInt(step)

    return inputs

  # String is like : "physics:original@100@1234@step1=step2=step3=..." where 100 is the
  # key-step interval of the replay, 1234 its number of steps, and each step is
  # the snapshot of BikePhysics: "value1,value2,..." (full precision: the
  # physics are deterministic, so a ghost replays exactly the same run).
  # Replays made with the older physics can't be played anymore: null
  KEY_STEPS_VERSION = 'physics:original'

  @key_steps_to_string: (key_steps, steps_count) ->
    steps = []
    for step, key_step of key_steps
      steps.push((String(value) for value in key_step).join(','))

    string = "#{KEY_STEPS_VERSION}@#{Constants.replay_key_step}@#{steps_count}@#{steps.join('=')}"
    LZString.compressToBase64(string)

  # Returns { key_steps:, steps: } or null
  @string_to_key_steps: (string) ->
    string = LZString.decompressFromBase64(string)
    parts  = (string || '').split('@')

    return null if parts[0] != KEY_STEPS_VERSION

    step_interval = parseInt(parts[1])
    key_steps     = {}

    if parts[3]
      for key_step_string, i in parts[3].split('=')
        key_steps[(i + 1) * step_interval] = (parseFloat(value) for value in key_step_string.split(','))

    { key_steps: key_steps, steps: parseInt(parts[2]) }
