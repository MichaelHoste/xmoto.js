class Sounds

  MAX_AUDIBLE_PAN = 6  # After 6 "half-screen" (screen pan goes from -1 to 1), sound is no more audible
  DB_FADE_RANGE   = 60 # dB attenuation from full volume (0dB) down to silence (60dB = 0.001x volume)
  DB_TO_LINEAR    = 20 # standard dB -> linear amplitude divisor

  MUTED_KEY = 'xmoto-js-original-muted' # (localStorage)

  # The sound button of the bar (ReplayPlayer): all the sounds of the game
  # (music, sounds, engine) off, kept by the browser
  @muted: try localStorage.getItem(MUTED_KEY) == 'true' catch then false

  @set_muted: (muted) ->
    Sounds.muted = muted
    try localStorage.setItem(MUTED_KEY, String(muted))
    Sounds.apply_muted()

  # (only a change: muteAll/unmuteAll set the volume of all the sounds
  # playing again, ex. the music of the level left, fading out: stop_music)
  @apply_muted: ->
    return if !!PIXI.sound.context.muted == Sounds.muted
    if Sounds.muted then PIXI.sound.muteAll() else PIXI.sound.unmuteAll()

  constructor: (level) ->
    @level  = level
    @assets = level.assets
    Sounds.apply_muted()

    @engine = new EngineSound(level)
    @list   = {} # sounds of the level, from the theme (event name => theme sound)

  parse: (xml) ->
    # Sounds available to all levels
    sound_names = ['EndOfLevel', 'Headcrash']

    # Only when strawberries (or equivalent) in the level
    if $(xml).find('entity[typeid="Strawberry"]').length
      sound_names.push('PickUpStrawberry')

    # Only when checkpoint in the level
    if $(xml).find('entity[typeid="Checkpoint"]').length
      sound_names.push('Checkpoint')

    for sound_name in sound_names
      @list[sound_name] = @theme_sound(sound_name)

  # Get infos (file) from theme. The level can replace a sound by another one
  # of the theme (theme_replacements in level XML)
  theme_sound: (name) ->
    new_name = @level.replacements.sounds[name]

    if new_name
      sound = @assets.theme.sound_params(new_name)
      return sound if sound
      console.error("XMoto error: sound \"#{new_name}\" was not found in the theme, falling back to #{name}.")

    @assets.theme.sound_params(name)

  load_assets: ->
    # sounds of the theme played by the script of the level
    for name in @level.script.sound_names()
      sound = @assets.theme.sound_params(name)
      @list[name.toLowerCase()] = sound if sound

    for name, sound of @list
      @assets.sounds.push(sound.file)

  # Game.PlaySound(name, volume)
  play_script_sound: (name, volume = 1.0) ->
    return if @level.silent
    sound = @list[name.toLowerCase()] || @list[name]
    if !sound
      console.warn("XMoto warning: PlaySound(\"#{name}\") failed: sound not found.")
      return
    Sounds.play(sound.file.replace(/\.[^.]+$/, ''), { volume: Math.max(0, Math.min(1, volume)) })

  # Music of the level (<music name=""/> or Game.PlayMusic): '' or 'None' stops it
  play_music: (name) ->
    return if @music && name == @music_name
    @music_name = name
    @stop_music()

    return if @destroyed || !Constants.music || !name || name.toLowerCase() == 'none'
    return if new URLSearchParams(location.search).get('music') == 'off' # (SOUND INVESTIGATION, temporary branch)

    music = @assets.theme.music_params(name)
    if !music
      console.warn("XMoto warning: PlayMusic(\"#{name}\") failed: music not found.")
      return

    @music = PIXI.sound.Sound.from(
      url:      "#{@assets.data_path}/Textures/Musics/#{music.file}"
      preload:  true
      loop:     true
      volume:   0.5
      autoPlay: true
      loaded:   (error, sound) -> sound.destroy() if sound?.stopped_while_loading # (see stop_music)
    )
  # The level is left (another one is loaded): its music and engine stop
  destroy: ->
    @destroyed = true
    @stop_music()
    @engine.destroy()

  stop_music: ->
    return if !@music
    music  = @music
    @music = null
    # (playing: a short fade first, stopped dead in the middle of a wave, it pops)
    if music.isLoaded && @fade_out(music)
      setTimeout((-> music.stop(); music.destroy()), 80)
      return
    music.stop() # (before the end of the loading, it cancels the autoPlay)
    # (pixi-sound throws when the loading of a destroyed sound ends: a music
    # still loading, ex. when another level is loaded at once, is destroyed
    # once loaded)
    if music.isLoaded
      music.destroy()
    else
      music.stopped_while_loading = true

  # The volume of the instances of a sound playing goes down to 0 in a few
  # hundredths (their gain nodes, Web Audio: false if there's none)
  fade_out: (sound) ->
    context = PIXI.sound.context?.audioContext
    gains   = (instance._gain?.gain for instance in (sound.instances || []))
    return false if !context || !gains.length || gains.some((gain) -> !gain)
    now = context.currentTime
    for gain in gains
      gain.cancelScheduledValues(now)
      gain.setValueAtTime(gain.value, now)
      gain.setTargetAtTime(0, now, 0.01)
    true

  init: ->
    @engine.init()
    @play_music(@level.infos.music) if !@music

  update: ->
    @update_engine()

  # Drives the procedural motor with the speed of the engine wheel and the throttle
  # of the bike that is followed by the camera
  update_engine: ->
    moto        = @level.camera.active_object()
    rpm         = Math.abs(moto.engine_speed())
    rpm_norm    = Math.min(1, rpm / Constants.physics.bike_wheel_roll_velocity_max)
    throttle    = if moto.dead || moto.finished || moto.physics.controller.drive <= 0 then 0 else 1

    @engine.update(rpm_norm, throttle)

  # Relative "pan" value for the position relative to the screen
  #         -----------
  #         |         |
  #         |         |
  #         -----------
  #  <1    -1 ....... 1    >=1
  audio_pan: (position) ->
    camera = @level.camera
    center = camera.target().x
    half_w = @level.options.width / 2

    (position.x - center) * camera.scale.x / half_w

  clamp: (value, min, max) ->
      Math.max(min, Math.min(max, value))

  db_to_linear: (db) ->
    Math.pow(10, -db / DB_TO_LINEAR)

  stereo_filter: (position) ->
    pan = @audio_pan(position)
    pan = @clamp(pan, -1, 1) # force in [-1...1] => 100% left on left screen border and above
                             #                   => 100% right on right screen border and above

    new PIXI.sound.filters.StereoFilter(pan)

  volume: (position) ->
    pan = @audio_pan(position)

    distance_past_screen = Math.max(0, Math.abs(pan) - 1) # Sounds on the screen (|pan| <= 1) get no attenuation.
    fade_zone_width      = MAX_AUDIBLE_PAN - 1            # Attenuation distance outside the screen

    return 0 if distance_past_screen >= fade_zone_width # too far, not audible

    fade_fraction = distance_past_screen / fade_zone_width
    fade_fraction = @clamp(fade_fraction, 0, 1) # force in [0...1]

    @db_to_linear(fade_fraction * DB_FADE_RANGE)

  # Play a sound of the theme, or the one that replaces it in this level (ex. 'PickUpStrawberry')
  play_theme_sound: (name, options) ->
    return if !@list[name] || @level.silent
    file = @list[name].file
    Sounds.play(file.replace(/\.[^.]+$/, ''), options) # PixiJS names the sounds by file, without extension

  @play: (name, options) ->
    no_volume = options.volume? && options.volume == 0

    PIXI.sound.play(name, options) unless no_volume
