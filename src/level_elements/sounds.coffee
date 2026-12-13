class Sounds

  # Sounds of the level: which file to play for each event, and how it sounds
  # from where it happens on the screen (the files are played by SoundPlayer).

  SILENT_AT     = 6  # distance from the center of the screen where sounds are no more audible (1 = border of the screen)
  DB_FADE_RANGE = 60 # dB attenuation from full volume (0dB) down to silence (60dB = 0.001x volume)
  DB_TO_LINEAR  = 20 # standard dB -> linear amplitude divisor

  constructor: (level) ->
    @level  = level
    @assets = level.assets

    @engine = new EngineSound(level)
    @brakes = new BrakeSound(level)
    @files  = {} # sounds of the level (name => file)

  parse: (xml) ->
    @files['WilhelmScream'] = 'WilhelmScream.ogg' # custom one for eject (not in the theme)

    # Sounds available to all levels
    names = ['EndOfLevel', 'Headcrash']

    # Only when strawberries (or equivalent) in the level
    if $(xml).find('entity[typeid="Strawberry"]').length
      names.push('PickUpStrawberry')

    # Only when checkpoint in the level
    if $(xml).find('entity[typeid="Checkpoint"]').length
      names.push('Checkpoint')

    for name in names
      @files[name] = @theme_file(name)

  # File of a sound in the theme. The level can replace a sound by another one
  # of the theme (theme_replacements in level XML)
  theme_file: (name) ->
    theme    = @assets.theme
    new_name = @level.replacements.sounds[name]

    if !new_name
      return theme.sound_params(name).file
    else if theme.sound_params(new_name)
      return theme.sound_params(new_name).file
    else
      console.error("XMoto error: sound \"#{new_name}\" was not found in the theme, falling back to #{name}.")
      return theme.sound_params(name).file

  load_assets: ->
    for name, file of @files
      @assets.sounds.push(file)

  init: ->
    @engine.init()
    @brakes.init()

  update: ->
    @update_engine()
    @brakes.update() if @level.options.playable

  destroy: ->
    @engine.destroy()
    @brakes.destroy()

  # Drives the procedural motor with the live rear-wheel speed and throttle (the "up" key).
  update_engine: ->
    moto        = @level.moto
    rpm         = Math.abs(moto.left_wheel.getAngularVelocity())
    rpm_norm    = Math.min(1, rpm / Constants.max_moto_speed)
    throttle    = if moto.dead then 0 else (if @level.input.up then 1 else 0)

    @engine.update(rpm_norm, throttle)

  # Play a sound where it happens in the level: play('PickUpStrawberry', entity.position)
  play: (name, position) ->
    x = @screen_x(position)

    SoundPlayer.play(@files[name], {
      pan:    Math.max(-1, Math.min(1, x)) # 100% left on the left border of the screen and beyond, same on the right
      volume: @volume(x)
    })

  # Horizontal position relative to the screen
  #         -----------
  #         |         |
  #         |         |
  #         -----------
  #  <-1   -1 .. 0 .. 1    >1
  screen_x: (position) ->
    camera = @level.camera
    (position.x - camera.target().x) * camera.scale.x / (@level.options.width / 2)

  # Full volume on the screen, then fades with the distance from its border
  volume: (x) ->
    fade = (Math.abs(x) - 1) / (SILENT_AT - 1) # 0 = border of the screen, 1 = too far

    return 1 if fade <= 0
    return 0 if fade >= 1

    Math.pow(10, -fade * DB_FADE_RANGE / DB_TO_LINEAR)
