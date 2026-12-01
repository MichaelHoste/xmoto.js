class BrakeSound

  # Procedural sounds of the brakes and suspensions (Web Audio, like EngineSound):
  #
  #  - Wheel slide: looped noise through a band-pass filter, louder and brighter
  #    with the speed of the wheels skidding on the ground while braking, with a
  #    grainy flutter (dirt scraping under the tyre).
  #  - Suspension crush: a short low thump with a little crunch when a
  #    suspension compresses fast (the front diving when braking, landings),
  #    plus a harder knock when it reaches the end of its travel.

  # Wheel slide
  SKID_MIN    = 1.0  # m/s of skid: silent below
  SKID_FULL   = 12.0 # m/s of skid: full volume
  SKID_VOLUME = 0.32
  CONTACT     = 0.08 # units between the wheel and the ground

  # Suspension crush (joint speed: positive = compressing, measured: 1.5 to
  # 9 m/s for the front dive when braking, 2 to 2.5 m/s on landings, mostly
  # below 1.5 m/s on bumps while riding)
  CRUSH_MIN      = 1.0  # m/s: no sound below
  CRUSH_FULL     = 2.5  # m/s: full volume
  CRUSH_VOLUME   = 0.5
  CRUSH_COOLDOWN = 0.18 # seconds between two thumps of the same suspension
  BOTTOM_OUT     = 0.19 # travel where the suspension hits its end (upper limit: 0.20)

  constructor: (level) ->
    @level = level
    @ctx   = null

  init: ->
    @ctx = SoundPlayer.context() # shared context, unlocked after the first user gesture
    ctx  = @ctx

    @output = ctx.createGain()
    @output.gain.value = 1
    @output.connect(ctx.destination)

    # Wheel slide: noise -> band-pass -> gain
    @noise_buffer = @make_noise_buffer()

    @skid_filter = ctx.createBiquadFilter()
    @skid_filter.type = 'bandpass'
    @skid_filter.frequency.value = 700
    @skid_filter.Q.value = 0.9

    @skid_gain = ctx.createGain()
    @skid_gain.gain.value = 0

    @skid_noise = ctx.createBufferSource()
    @skid_noise.buffer = @noise_buffer
    @skid_noise.loop   = true
    @skid_noise.connect(@skid_filter)
    @skid_filter.connect(@skid_gain)
    @skid_gain.connect(@output)
    @skid_noise.start()

    @last_crush = [-Infinity, -Infinity] # game time of the last thump of each suspension
    @bottomed   = [false, false]

  make_noise_buffer: ->
    length = Math.floor(@ctx.sampleRate)
    buffer = @ctx.createBuffer(1, length, @ctx.sampleRate)
    data   = buffer.getChannelData(0)
    data[i] = Math.random() * 2 - 1 for i in [0...length]
    buffer

  # Called once per frame (from Sounds.update)
  update: ->
    return unless @output && @ctx.state == 'running'

    moto = @level.moto
    now  = @ctx.currentTime

    # Wheel slide: the fastest skidding wheel while braking
    skid = 0
    if !moto.dead && @level.input.down
      for [wheel, radius] in [[moto.left_wheel, Constants.left_wheel.radius], [moto.right_wheel, Constants.right_wheel.radius]]
        ground = moto.wheel_ground(wheel, radius, CONTACT)
        skid   = Math.max(skid, Math.abs(moto.wheel_slip(wheel, ground))) if ground

    amount  = Math.max(0, Math.min(1, (skid - SKID_MIN) / (SKID_FULL - SKID_MIN)))
    flutter = 0.75 + 0.25 * Math.random() # grainy scraping
    @skid_gain.gain.setTargetAtTime(SKID_VOLUME * amount * flutter, now, 0.04)
    @skid_filter.frequency.setTargetAtTime(500 + 1300 * amount, now, 0.05)

    # Suspension crush
    return if moto.dead
    time = performance.now() / 1000 # (game time, see CRUSH_COOLDOWN)
    for joint, i in [moto.left_prismatic_joint, moto.right_prismatic_joint]
      speed = joint.getJointSpeed()
      if speed > CRUSH_MIN && time - @last_crush[i] > CRUSH_COOLDOWN
        @last_crush[i] = time
        @thump(Math.min(1, (speed - CRUSH_MIN) / (CRUSH_FULL - CRUSH_MIN)))

      bottomed = joint.getJointTranslation() > BOTTOM_OUT
      @knock() if bottomed && !@bottomed[i] && speed > CRUSH_MIN
      @bottomed[i] = bottomed

  # Low thump (falling pitch) with a little crunch of filtered noise
  thump: (strength) ->
    ctx    = @ctx
    now    = ctx.currentTime
    volume = CRUSH_VOLUME * (0.2 + 0.8 * strength * strength) # light ones stay discreet

    body = ctx.createOscillator()
    body.type = 'sine'
    body.frequency.setValueAtTime(95, now)
    body.frequency.exponentialRampToValueAtTime(45, now + 0.14)
    @envelope(body, volume, 0.005, 0.16)

    crunch = ctx.createBufferSource()
    crunch.buffer = @noise_buffer
    filter = ctx.createBiquadFilter()
    filter.type = 'lowpass'
    filter.frequency.value = 450 + 500 * strength
    crunch.connect(filter)
    @envelope(filter, volume * 0.45, 0.003, 0.09, crunch)

  # End of the travel: short metallic knock
  knock: ->
    ctx = @ctx
    hit = ctx.createBufferSource()
    hit.buffer = @noise_buffer
    filter = ctx.createBiquadFilter()
    filter.type = 'bandpass'
    filter.frequency.value = 1400
    filter.Q.value = 3
    hit.connect(filter)
    @envelope(filter, CRUSH_VOLUME * 0.5, 0.002, 0.06, hit)

  # Plays `node` (started source, or the last node of a chain started from `source`)
  # with an attack/decay envelope, then frees it
  envelope: (node, volume, attack, decay, source = node) ->
    ctx  = @ctx
    now  = ctx.currentTime
    gain = ctx.createGain()
    gain.gain.setValueAtTime(0, now)
    gain.gain.linearRampToValueAtTime(volume, now + attack)
    gain.gain.exponentialRampToValueAtTime(0.0001, now + attack + decay)
    node.connect(gain)
    gain.connect(@output)
    source.start(now, Math.random() * 0.5) if source.buffer # (a random part of the noise)
    source.start(now) unless source.buffer
    source.stop(now + attack + decay + 0.05)
    source.onended = -> gain.disconnect()

  # Level replaced: stop for good (the audio context is shared between levels)
  destroy: ->
    return unless @output
    @skid_noise.stop()
    @output.disconnect()
    @output = null
