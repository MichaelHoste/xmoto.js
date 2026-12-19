class EngineSound

  FADE_OUT = 0.08 # (s) the level left, the voices fade out (time constant 0.01s) before they stop

  # A phone: its speaker plays nearly nothing under ~300Hz, and the idle
  # engine is 15 to 120Hz: it was silent. So at idle (only), pulses in its
  # range are added: the harmonics of a sawtooth around `pitch`, the ear hears
  # the beat of the engine from them; their rate wobbles a little, like the
  # uneven firing of an idle (see build_phone_idle)
  PHONE_IDLE =
    level:  0.04  # (their volume, before the master volume of the engine)
    rate:   0.83  # (pulses per second, times the fundamental: 25 at idle, a two-stroke)
    pitch:  430   # (Hz: the center of the band of the harmonics)
    width:  0.7   # (Q of the band: wide, softer than a narrow one)
    wobble: [[3.1, 30], [7.3, 20]] # (the irregularity of the beat: [Hz, cents] of each wobble of the rate)

  # Procedurally-synthesized motorcycle engine (layered Web Audio voices).
  #
  #   Wheel RPM  -> pitch/frequency of the tone (idle .. redline)
  #   Throttle   -> loudness, harmonic richness, exhaust texture ("load")
  #
  # The "up" key is the throttle: wheel speed alone never produces a
  # full-throttle character. When coasting (no throttle) at high RPM the tone
  # stays low and quiet, with a bold idle floor.
  #
  # Built with each level, in the AudioContext of pixi-sound, resumed after a
  # gesture of the player (EngineSound.unlock: autoplay).

  constructor: (level) ->
    @level    = level
    @ctx      = null
    @running  = false

    @rpm      = 0 # smoothed 0..1
    @throttle = 0 # smoothed 0..1

  idle_hz:     30  # fundamental at standstill (deep)
  range_hz:    95  # fundamental sweep to redline (~125 Hz)
  coast_vol: 0.20  # idle floor: bold, audible ticking while rolling/stopped
  throttle_vol: 0.55 # volume under full throttle

  # The AudioContext of pixi-sound (the music and the sounds of the game):
  # one for the whole page. A second one (it was the engine's own) is a second
  # stream of sound on a phone, and they crackle. (Without Web Audio in
  # pixi-sound: an own one, shared by the levels)
  audio_context: ->
    context = PIXI.sound?.context?.audioContext
    return context if context && !PIXI.sound.useLegacy
    Context = window.AudioContext || window.webkitAudioContext
    window.__xmoto_audio_ctx ?= new Context()

  init: ->
    @ctx = @audio_context()
    @build_graph()
    EngineSound.unlock(@ctx)

  # Autoplay policy: the sound starts after a gesture of the player. On a
  # phone, the start of a touch (pointerdown, touchstart) isn't one for the
  # browser, its end is (touchend, pointerup): every gesture tries until the
  # sound runs (like pixi-sound's own unlock, which doesn't listen to the keys)
  @unlock: (ctx) ->
    return if ctx.state != 'suspended' || EngineSound.unlocking
    EngineSound.unlocking = true
    events = ['keydown', 'pointerup', 'touchend', 'click', 'mousedown']
    resume = ->
      ctx.resume().then(->
        return if ctx.state != 'running'
        document.removeEventListener(event, resume, true) for event in events
        EngineSound.unlocking = false
      ).catch(->)
    document.addEventListener(event, resume, true) for event in events

  build_graph: ->
    ctx = @ctx

    # Dynamics safety net: keeps the summed voices from hard-clipping.
    @compressor = ctx.createDynamicsCompressor()
    @compressor.connect(ctx.destination)

    @master = ctx.createGain()
    @master.gain.value = 0
    @master.connect(@compressor)

    # Whole voice stack passes through one lowpass, so we can sweep the tone's
    # brightness with a single cutoff instead of many per-voice filters.
    @lowpass = ctx.createBiquadFilter()
    @lowpass.type = 'lowpass'
    @lowpass.frequency.value = 500
    @lowpass.Q.value = 0.7
    @lowpass.connect(@master)

    voices = [
      { type: 'sine',     ratio: 0.5, gain: 0.32 } # sub "thump" (half the fundamental)
      { type: 'sawtooth', ratio: 1.0, gain: 0.50 } # fundamental
      { type: 'square',   ratio: 2.0, gain: 0.20 } # 2nd harmonic
      { type: 'sawtooth', ratio: 3.0, gain: 0.13 } # 3rd harmonic
      { type: 'sawtooth', ratio: 4.0, gain: 0.08 } # 4th harmonic
    ]

    @voices = []
    for v in voices
      osc = ctx.createOscillator()
      osc.type = v.type
      osc.frequency.value = @idle_hz * v.ratio
      osc.start()

      gain = ctx.createGain()
      gain.gain.value = v.gain
      osc.connect(gain)
      gain.connect(@lowpass)

      # Each voice gets its own tiny detune/beat/phase so the stack produces
      # beating, chuggy irregularities instead of a sterile harmonic sine.
      @voices.push({
        ratio:     v.ratio
        base_gain: v.gain
        osc:       osc
        gain:      gain
        detune:    0.002 + Math.random() * 0.006
        beat:      5 + Math.random() * 11
        phase:     Math.random() * Math.PI * 2
      })

    @build_phone_idle() if @level.options.mobile

    # Exhaust / mechanical texture: looped white noise through a bandpass.
    # Only audible while throttling, so idling stays clean.
    @noise_filter = ctx.createBiquadFilter()
    @noise_filter.type = 'bandpass'
    @noise_filter.frequency.value = 900
    @noise_filter.Q.value = 0.8

    @noise_gain = ctx.createGain()
    @noise_gain.gain.value = 0
    @noise_filter.connect(@noise_gain)
    @noise_gain.connect(@master)

    noise = ctx.createBufferSource()
    noise.buffer = @make_noise_buffer()
    noise.loop = true
    noise.start()
    noise.connect(@noise_filter)
    @noise = noise

  # (PHONE_IDLE: a sawtooth, slow sines on its detune (the wobbles), a band
  # around its pitch, a volume that follows the idle; through the master,
  # they follow the chug and the volume)
  build_phone_idle: ->
    ctx    = @ctx
    osc    = ctx.createOscillator()
    filter = ctx.createBiquadFilter()
    gain   = ctx.createGain()
    osc.type               = 'sawtooth'
    osc.frequency.value    = @idle_hz * PHONE_IDLE.rate
    filter.type            = 'bandpass'
    filter.frequency.value = PHONE_IDLE.pitch
    filter.Q.value         = PHONE_IDLE.width
    gain.gain.value        = 0
    osc.connect(filter)
    filter.connect(gain)
    gain.connect(@master)

    wobbles = for [hz, cents] in PHONE_IDLE.wobble
      wobble = ctx.createOscillator()
      depth  = ctx.createGain()
      wobble.frequency.value = hz
      depth.gain.value       = cents
      wobble.connect(depth)
      depth.connect(osc.detune)
      wobble

    source.start() for source in [osc].concat(wobbles)
    @phone_idle = { osc: osc, gain: gain, sources: [osc].concat(wobbles) }

  # (only at idle: the throttle and the revs take them away, the sound under
  # load doesn't change)
  update_phone_idle: (freq, idle, thr, now) ->
    @phone_idle.osc.frequency.setTargetAtTime(freq * PHONE_IDLE.rate, now, 0.02)
    @phone_idle.gain.gain.setTargetAtTime(PHONE_IDLE.level * idle * (1 - thr), now, 0.03)

  # The level is left: its voices stop (the AudioContext is shared), after a
  # short fade (stopped dead in the middle of a wave, they pop)
  destroy: ->
    return if !@ctx
    now = @ctx.currentTime
    @master.gain.cancelScheduledValues(now)
    @master.gain.setValueAtTime(@master.gain.value, now)
    @master.gain.setTargetAtTime(0, now, 0.01)
    voice.osc.stop(now + FADE_OUT) for voice in @voices
    source.stop(now + FADE_OUT) for source in @phone_idle.sources if @phone_idle
    @noise.stop(now + FADE_OUT)
    compressor = @compressor
    setTimeout((-> compressor.disconnect()), FADE_OUT * 1000 + 50)
    @ctx = null

  make_noise_buffer: ->
    ctx  = @ctx
    len  = Math.floor(ctx.sampleRate)
    buf  = ctx.createBuffer(1, len, ctx.sampleRate)
    data = buf.getChannelData(0)
    for i in [0...len]
      data[i] = Math.random() * 2 - 1
    buf

  # Called once per frame (from Sounds.update) with live inputs.
  update: (rpm01, throttle01) ->
    ctx = @ctx
    return if !ctx

    unless @running
      return if ctx.state == 'suspended' # still waiting for a user gesture
      @running = true

    # One-pole smoothing of the jittery per-frame inputs (after a move in time
    # in a watched replay, ReplayPlayer#seek: the new values at once)
    @rpm      += (rpm01 - @rpm) * (if @snap then 1 else 0.14)
    @throttle += (throttle01 - @throttle) * (if @snap then 1 else 0.20)
    @snap      = false

    rpm = @rpm
    thr = @throttle
    now = ctx.currentTime

    TWO_PI = 2 * Math.PI

    # Compress wheel speed so the engine stays deep until real revs build up,
    # instead of ramping to a high whine early.
    rpm_eff = Math.pow(rpm, 1.3)

    # Pitch follows wheel speed, but relaxing the throttle pulls the note back
    # down toward idle (like easing off). Full pitch needs throttle too.
    effort = 0.45 + 0.55 * thr
    freq   = @idle_hz + @range_hz * rpm_eff * effort

    idle = 1 - rpm_eff

    # Rough-idle wobble: uneven firing / lag at low RPM, evens out higher up
    # (deliberately slow: a lazy, loping idle)
    wobble = idle * (0.006 * Math.sin(now * TWO_PI * 5.6) +
                     0.004 * Math.sin(now * TWO_PI * 9.9 + 1))
    # Slow "chug" from the firing cadence, mostly at idle (bold, slow pulse)
    chug   = idle * 0.045 * (0.5 + 0.5 * Math.sin(now * TWO_PI * 1.5))
    # Load rumble under throttle (felt through the frame)
    rumble = thr * 0.015 * Math.sin(now * TWO_PI * 31)

    for voice in @voices
      # Per-voice detune creates beating roughness, strongest at idle
      detune = 1 + voice.detune * (0.35 + idle * 0.55) *
                Math.sin(now * TWO_PI * voice.beat + voice.phase)
      voice.osc.frequency.setTargetAtTime(freq * voice.ratio * detune, now, 0.02)

      # Harmonics fatten up under load (throttle), lean while coasting
      g = voice.base_gain * (1 + thr * (voice.ratio - 0.5) * 0.30) *
          (1 + wobble * voice.ratio * 0.5)
      voice.gain.gain.setTargetAtTime(g, now, 0.02)

    # Brightness is gated by throttle: muffled + low on lift-off, opens up
    # under load. This keeps the tone from sounding shrill while coasting.
    brightness = 0.3 + 0.5 * thr
    @lowpass.frequency.setTargetAtTime(
      100 + (rpm_eff * 700 + thr * 200) * brightness, now, 0.03)

    # Mechanical/exhaust texture: only under load (at idle, a wind)
    @noise_gain.gain.setTargetAtTime(thr * (0.12 + idle * 0.02), now, 0.03)
    @noise_filter.frequency.setTargetAtTime(300 + rpm_eff * 900, now, 0.03)

    @update_phone_idle(freq, idle, thr, now) if @phone_idle

    # Master: bold idle floor + throttle-driven load, with chug/rumble motion
    volume  = @coast_vol + thr * (@throttle_vol - @coast_vol)
    volume += chug + rumble
    volume *= (1 + wobble * 0.6)
    moto    = @level.camera.active_object()
    volume  = 0 if moto.dead || moto.finished # (Biker::updateToTime: no engine sound once dead or finished)
    volume  = 0 if @level.paused || @level.silent     # (a watched replay paused)
    volume  = 0 if Sounds.muted                       # (the sound button of the bar)
    @master.gain.setTargetAtTime(volume, now, 0.03)
