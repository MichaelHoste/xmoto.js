# Dust thrown by the rear (driven) wheel when the throttle makes it spin on the
# ground: soft puffs colored like the ground, thrown backward and up, growing
# and fading out. Visual only (no physics), all drawn in one draw call
# (Render.particles), lit like the level, inside the 2.5D blocks with the moto.
class Particles

  MAX       = 120         # particles at the same time
  RATE      = 3.0         # particles per second per m/s of wheel surface speed...
  MAX_RATE  = 60          # ...up to this
  MIN_SPEED = 2.0         # m/s of wheel surface speed: no dust below
  CONTACT   = 0.08        # units between the wheel and the ground to throw dust
  LIFE      = [0.45, 0.9] # seconds
  SIZE      = [0.15, 0.7] # units, at birth and at the end
  ALPHA     = 0.65
  GRAVITY   = 2.0         # units/s² (dust floats)
  DRAG      = 2.0         # 1/s
  DUST      = { r: 0.82, g: 0.76, b: 0.66 } # mixed with the color of the ground

  constructor: (level) ->
    @level  = level
    @list   = []
    @spawn  = 0         # particles to throw (fractional)
    @colors = new Map() # block => dust color
    @time   = null

  init: ->
    return unless Constants.dust > 0 && @level.options.playable

    @graphics = Render.particles([Render.glow('255, 255, 255')], MAX, { depth: ('test' if @level.layers.occlusion()) })
    @graphics.set_label('dust')
    @level.layers.static_level.add(@graphics)

  update: ->
    return unless @graphics

    now   = performance.now()
    dt    = if @time? then Math.min(0.05, (now - @time) / 1000) else 0
    @time = now

    @emit(dt)
    @move(dt)
    @graphics.set_particles(@list)

  emit: (dt) ->
    moto = @level.moto
    return if moto.dead || !@level.input.up

    wheel  = moto.left_wheel # driven wheel
    radius = Constants.left_wheel.radius
    ground = moto.ground_below(wheel.getPosition(), radius + CONTACT)
    speed  = Math.abs(wheel.getAngularVelocity()) * radius
    return unless ground && speed >= MIN_SPEED

    @spawn += Math.min(MAX_RATE, RATE * speed) * Constants.dust * dt

    backward = { x: -ground.normal.y * moto.mirror, y: ground.normal.x * moto.mirror } # along the ground
    color    = @color(ground.block)
    depth    = @level.layers.entity_depth(0)
    spread   = if depth then 0.35 * Constants.extrude.depth else 0

    while @spawn >= 1
      @spawn -= 1
      @list.shift() if @list.length >= MAX

      along = 1.0 + Math.random() * 2.5
      up    = 0.3 + Math.random() * 1.4
      @list.push(
        x:     ground.point.x
        y:     ground.point.y + 0.05
        z:     depth + (Math.random() * 2 - 1) * spread
        vx:    backward.x * along + ground.normal.x * up
        vy:    backward.y * along + ground.normal.y * up
        life:  0
        end:   LIFE[0] + Math.random() * (LIFE[1] - LIFE[0])
        size:  SIZE[0]
        angle: Math.random() * Math.PI * 2
        spin:  (Math.random() - 0.5) * 3
        r:     color.r
        g:     color.g
        b:     color.b
        alpha: 0
      )

  move: (dt) ->
    for p in @list
      p.life  += dt
      p.vx    -= p.vx * DRAG * dt
      p.vy    -= p.vy * DRAG * dt + GRAVITY * dt
      p.x     += p.vx * dt
      p.y     += p.vy * dt
      p.angle += p.spin * dt

      k       = Math.min(1, p.life / p.end)
      p.size  = SIZE[0] + (SIZE[1] - SIZE[0]) * Math.sqrt(k)
      p.alpha = ALPHA * Math.min(1, k * 8) * (1 - k) * (1 - k) # quick fade in, slow fade out

    @list = (p for p in @list when p.life < p.end)

  # Dust color of a block: its texture's main color (with its tint), mixed with a light dust color
  color: (block) ->
    return DUST unless block

    unless @colors.has(block)
      name  = block.texture_name ? block.texture_names?[0]
      image = @level.assets.get(name) if name
      base  = if image then Render.average_color(image) else DUST
      tint  = block.usetexture?.color ? { r: 255, g: 255, b: 255 }
      @colors.set(block,
        r: 0.5 * base.r * tint.r / 255 + 0.5 * DUST.r
        g: 0.5 * base.g * tint.g / 255 + 0.5 * DUST.g
        b: 0.5 * base.b * tint.b / 255 + 0.5 * DUST.b
      )

    @colors.get(block)
