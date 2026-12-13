class SoundPlayer

  # Plays sound effects (Web Audio) and owns the AudioContext shared with the
  # procedural engine (EngineSound).
  #
  # Sound graph for each play:  buffer source -> gain (volume) -> stereo panner -> speakers

  @buffers: {} # file => AudioBuffer (kept between levels)
  @muted:   false

  # Mute/unmute everything (sound effects and engine): the shared context is
  # suspended while muted, and user gestures don't resume it.
  @set_muted: (muted) ->
    @muted = muted
    ctx    = @context()
    if muted then ctx.suspend() else ctx.resume()

  # A single shared AudioContext across every level/game, so we don't leak a
  # context per `.xmoto()` load (the engine of a replaced level is stopped, see Level.destroy).
  @context: ->
    unless window.__xmoto_audio_ctx
      window.__xmoto_audio_ctx = new (window.AudioContext || window.webkitAudioContext)()
      @unlock_on_user_gesture(window.__xmoto_audio_ctx)

    window.__xmoto_audio_ctx

  # Autoplay policy: the context starts "suspended" until the first user gesture.
  @unlock_on_user_gesture: (ctx) ->
    unlock = ->
      ctx.resume() if ctx.state == 'suspended' && !SoundPlayer.muted

    document.addEventListener('keydown',     unlock)
    document.addEventListener('pointerdown', unlock)

  # Load and decode a sound file. A missing/broken sound is logged but doesn't
  # prevent the level from loading.
  @load: (file, url) ->
    return Promise.resolve(@buffers[file]) if @buffers[file]

    fetch(url)
      .then((response) ->
        throw new Error("HTTP #{response.status}") unless response.ok
        response.arrayBuffer()
      )
      .then((data)   => @context().decodeAudioData(data))
      .then((buffer) => @buffers[file] = buffer)
      .catch((error) -> console.error("XMoto error: sound \"#{url}\" could not be loaded (#{error.message || error})."))

  # options:
  #   volume: 0..1  (default 1)
  #   pan:   -1..1  (-1 = left, 1 = right, default 0)
  @play: (file, options = {}) ->
    buffer = @buffers[file]
    return if !buffer || @muted || options.volume == 0

    ctx = @context()

    source        = ctx.createBufferSource()
    source.buffer = buffer

    gain            = ctx.createGain()
    gain.gain.value = options.volume ? 1

    panner           = ctx.createStereoPanner()
    panner.pan.value = options.pan ? 0

    source.connect(gain)
    gain.connect(panner)
    panner.connect(ctx.destination)

    source.start()
