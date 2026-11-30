class Lighting

  # Lights of the level (lit rendering, see "LIGHTING" in three_backend.coffee):
  #
  #  - Ambient light + a "sun" from the upper-left, in front of the level. For
  #    a flat surface they add up to the light of the unlit rendering, so the
  #    level looks the same; the sun reveals the relief of the normal maps
  #    generated from block/edge textures.
  #  - Moto headlight (see Moto.init_headlight), stronger in dark levels.
  #  - Fog (depth view): far parallax layers fade toward the average color of
  #    the sky (atmospheric perspective). The sky itself is never fogged.
  #  - Bloom (Constants.lighting.bloom): the brightest parts of the image glow.
  #  - Mood (Constants.lighting.mood): the ambient light takes a bit of the hue
  #    of the sky, and the sun the opposite, so that a flat surface still gets
  #    white light (the level keeps its colors) while the relief, the 2.5D walls
  #    and the moto get cool shades and warm lights. Levels with a very dark sky
  #    (nights) are also a bit darker, which brings out the headlight.

  SUN_DIRECTION = { x: -0.5, y: 0.7, z: 1.0 } # toward the sun (from the upper-left, in front)

  # Fog from just behind the level plane to `FOG_FAR` times its distance, with
  # at most FOG_MAX of the fog color (distant layers stay visible)
  FOG_NEAR = 1.05
  FOG_FAR  = 12.0
  FOG_MAX  = 0.45

  # Bloom: the brightest parts of the image (lights, glows, white clouds) glow
  BLOOM = { strength: 0.35, threshold: 0.8, knee: 0.2, radius: 1.5 }

  # Mood
  MOOD_HUE       = 0.25 # share of the sky hue in the ambient light
  MOOD_HUE_MAX   = 1.6  # (hue of a saturated sky, per channel)
  NIGHT_DARKNESS = 0.8  # skies darker than this make the level darker...
  NIGHT_DIM      = 0.3  # ...by up to 30% (black sky)

  constructor: (level) ->
    @level   = level
    @options = level.options

  # Lit materials are chosen when the renderer is created (see main.coffee)
  @enabled: (options) ->
    options.lighting != false && Constants.lighting.enabled

  enabled: ->
    Lighting.enabled(@options)

  init: ->
    return unless @enabled()

    sky        = @level.sky.average_color() # { r, g, b } 0..1
    @fog_color = (Math.round(sky.r * 255) << 16) + (Math.round(sky.g * 255) << 8) + Math.round(sky.b * 255)
    luminance  = 0.299 * sky.r + 0.587 * sky.g + 0.114 * sky.b
    @darkness  = 1 - luminance

    # Hue of the sky (same luminance as white)
    @sky_hue = for channel in [sky.r, sky.g, sky.b]
      if luminance > 0.01 then Math.min(MOOD_HUE_MAX, channel / luminance) else 1

  # Headlight intensity: strong in dark levels, subtle in bright ones
  headlight_intensity: ->
    return 0 unless @enabled()
    Constants.lighting.headlight * (0.2 + 1.3 * (@darkness ? 0))

  update: ->
    return unless @enabled()

    length    = Math.hypot(SUN_DIRECTION.x, SUN_DIRECTION.y, SUN_DIRECTION.z)
    direction = { x: SUN_DIRECTION.x / length, y: SUN_DIRECTION.y / length, z: SUN_DIRECTION.z / length }
    ambient   = Constants.lighting.ambient

    fog = null
    if @level.camera.view # depth view only
      distance = @level.camera.view_distance()
      fog =
        color: @fog_color
        near:  distance * FOG_NEAR
        far:   distance * FOG_FAR
        max:   FOG_MAX * Constants.lighting.fog

    # Mood: ambient color toward the hue of the sky, sun color such that a flat
    # surface still gets white light (ambient * ambient_color + (1 - ambient) * sun_color = 1)
    mood          = Constants.lighting.mood
    ambient_color = (1 + (hue - 1) * MOOD_HUE * mood for hue in @sky_hue)
    sun_color     = (Math.max(0, (1 - ambient * color) / (1 - ambient)) for color in ambient_color)
    night         = Math.max(0, Math.min(1, (@darkness - NIGHT_DARKNESS) / (1 - NIGHT_DARKNESS)))
    brightness    = 1 - NIGHT_DIM * night * mood

    @level.renderer.set_lighting(
      ambient:       ambient * brightness
      ambient_color: ambient_color
      sun:           (1 - ambient) / direction.z * brightness # flat surfaces: ambient + sun * cos = 1
      sun_color:     sun_color
      sun_direction: direction
      fog:           fog
      bloom:         if Constants.lighting.bloom > 0 then Object.assign({}, BLOOM, strength: BLOOM.strength * Constants.lighting.bloom) else null
    )
