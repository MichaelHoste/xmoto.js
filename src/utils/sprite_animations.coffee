# Frames of the animated sprites of the theme (entities, animated textures of
# the blocks, the limits and the sky, the stars), like X-Moto's
# AnimationSprite::getCurrentFrame:
#
# - a sprite of the theme is one object shared by everything that shows it
#   (all the strawberries show the same frame), its frame only moves when it
#   is drawn;
# - X-Moto draws 50 times per second (DisplayMaxRenderFPS) and a frame stays
#   until the first draw strictly after its delay (32-bit floats), then the
#   clock of the sprite restarts at that draw: the frames last longer than
#   their delay (0.04s => 0.06s, 0.05s => 0.06s, 0.1s => 0.12s);
# - a sprite without delay in the theme has 0.1s (global_delay of
#   Theme::newAnimationSpriteFromXML).
class SpriteAnimations

  RENDER_PERIOD = 20  # ms between 2 draws of X-Moto (50 fps)
  DEFAULT_DELAY = 0.1

  constructor: (level) ->
    @level  = level
    @states = new Map() # theme params => { frame, frame_time, delay }

  # Current frame of the sprite of the theme (params: frames_count, delay),
  # to call when it is drawn
  frame: (params) ->
    frames_count = params.frames_count
    return 0 if !(frames_count > 1) # (m_animation false)

    state = @states.get(params)
    if !state
      delay = if isFinite(params.delay) then params.delay else DEFAULT_DELAY
      state = { frame: 0, frame_time: Math.fround(0), delay: Math.fround(delay) } # (loadTextures: m_fFrameTime at the load)
      @states.set(params, state)

    real_time = Math.fround(Math.floor(@level.time / RENDER_PERIOD) * RENDER_PERIOD / 1000) # time of the draw

    if real_time > Math.fround(state.frame_time + state.delay)
      state.frame_time = real_time
      state.frame      = (state.frame + 1) % frames_count

    state.frame
