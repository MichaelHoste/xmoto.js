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

  SUN_DIRECTION = { x: -0.5, y: 0.7, z: 1.0 } # toward the sun (from the upper-left, in front)

  # Fog from just behind the level plane to `FOG_FAR` times its distance, with
  # at most FOG_MAX of the fog color (distant layers stay visible)
  FOG_NEAR = 1.05
  FOG_FAR  = 12.0
  FOG_MAX  = 0.45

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
    @darkness  = 1 - (0.299 * sky.r + 0.587 * sky.g + 0.114 * sky.b)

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

    @level.renderer.set_lighting(
      ambient:       ambient
      sun:           (1 - ambient) / direction.z # flat surfaces: ambient + sun * cos = 1
      sun_direction: direction
      fog:           fog
    )
