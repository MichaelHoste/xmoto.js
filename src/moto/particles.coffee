# Dust thrown by the rear (driven) wheel when the throttle makes it spin on the
# ground: soft light puffs, a bit colored like the ground, thrown backward and up, growing
# and fading out. Visual only (no physics), all drawn in one draw call
# (Render.particles), lit like the level, inside the 2.5D blocks with the moto.
class Particles

  MAX       = 300         # particles at the same time
  RATE      = 8.0         # particles per second per m/s of wheel surface speed...
  MAX_RATE  = 160         # ...up to this
  MIN_SPEED = 1.5         # m/s of wheel surface speed: no dust below
  CONTACT   = 0.08        # units between the wheel and the ground to throw dust
  LIFE      = [0.6, 2.0]  # seconds
  SIZE      = [0.3, 1.4]  # units, at birth and at the end
  ALPHA     = 1.0
  GRAVITY   = 2.0         # units/s² (dust floats)
  DRAG      = 2.0         # 1/s
  DUST      = { r: 0.97, g: 0.95, b: 0.9 } # light dust, mixed with a bit of the color of the ground
  GROUND    = 0.2         # share of the ground color in the dust

  constructor: (level) ->
    @level  = level
    @list   = []
    @spawn  = 0         # particles to throw (fractional)
    @colors = new Map() # block => dust color
    @time   = null

  init: ->
    return unless Constants.dust > 0 && @level.options.playable

    @graphics = Render.particles([@puff()], MAX, { depth: ('test' if @level.layers.occlusion()) })
    @graphics.set_label('dust')
    @level.layers.static_level.add(@graphics)

  # Round puff, dense in the middle with soft borders (a glow is too thin for dust)
  puff: ->
    Particles.puff ?= do ->
      size     = 64
      canvas   = document.createElement('canvas')
      canvas.width  = size
      canvas.height = size
      context  = canvas.getContext('2d')
      gradient = context.createRadialGradient(size / 2, size / 2, 0, size / 2, size / 2, size / 2)
      gradient.addColorStop(0,   'rgba(255, 255, 255, 1)')
      gradient.addColorStop(0.4, 'rgba(255, 255, 255, 0.85)')
      gradient.addColorStop(0.7, 'rgba(255, 255, 255, 0.35)')
      gradient.addColorStop(1,   'rgba(255, 255, 255, 0)')
      context.fillStyle = gradient
      context.fillRect(0, 0, size, size)
      canvas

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
      up    = 0.6 + Math.random() * 2.2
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
      p.alpha = ALPHA * Math.min(1, k * 8) * Math.pow(1 - k, 1.5) # quick fade in, slow fade out

    @list = (p for p in @list when p.life < p.end)

  # Dust color of a block: a light dust color, mixed with a bit of its texture's main color (with its tint)
  color: (block) ->
    return DUST unless block

    unless @colors.has(block)
      name  = block.texture_name ? block.texture_names?[0]
      image = @level.assets.get(name) if name
      base  = if image then Render.average_color(image) else DUST
      tint  = block.usetexture?.color ? { r: 255, g: 255, b: 255 }
      @colors.set(block,
        r: GROUND * base.r * tint.r / 255 + (1 - GROUND) * DUST.r
        g: GROUND * base.g * tint.g / 255 + (1 - GROUND) * DUST.g
        b: GROUND * base.b * tint.b / 255 + (1 - GROUND) * DUST.b
      )

    @colors.get(block)
