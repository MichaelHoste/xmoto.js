# Dust thrown by the rear (driven) wheel under throttle, and by the wheels that
# skid when braking: soft light puffs, a bit colored like the ground, growing
# and fading out. Under throttle, a wheel that grips leaves a light trail and a
# wheel that spins in place (Moto.wheel_spin: standing starts, climbs, stuck
# against a wall) throws a big cloud, backward and up. Braking dust leaves the wheel at the speed of the moto and
# stays low: it rolls forward and passes the moto as it slows down. Visual
# only (no physics), all drawn in one draw call (Render.particles), lit like the level, inside the 2.5D blocks with the moto.
class Particles

  MAX       = 300         # particles at the same time
  TRAIL     = 15          # particles per second under throttle when the wheel grips...
  MAX_RATE  = 160         # ...up to this when it spins in place
  MIN_SPEED = 1.5         # m/s of wheel surface speed: no dust below
  MIN_SKID  = 1.0         # m/s of skid when braking: no dust below
  SKID_RATE = 3.5         # particles per second per m/s of skid, per wheel...
  MAX_SKID  = 56          # ...up to this
  CONTACT   = 0.08        # units between the wheel and the ground to throw dust
  LIFE      = [0.6, 2.0]  # seconds
  SIZE      = [0.3, 1.4]  # units, at birth and at the end
  ALPHA     = 1.0
  GRAVITY   = 2.0         # units/s² (dust floats)
  DRAG      = 2.0         # 1/s
  SKID_PUSH = [0.6, 1.0]  # braking: share of the skid speed given to the dust (forward)...
  SKID_DRAG = 0.8         # ...slowing down less than the moto, to roll past it (1/s)...
  SKID_FALL = 0.8         # ...and floating along the ground, settling a little (units/s²)
  BURST       = [10, 45]  # puffs on a crash, from a slow fall...
  BURST_SPEED = 12        # ...to an impact at this speed (m/s) or more
  DUST      = { r: 0.97, g: 0.95, b: 0.9 } # light dust, mixed with a bit of the color of the ground
  GROUND    = 0.2         # share of the ground color in the dust

  constructor: (level) ->
    @level     = level
    @list      = []
    @spawn     = 0         # particles to throw (fractional)
    @skids     = [0, 0]    # particles to throw per braking wheel (fractional)
    @colors    = new Map() # block => dust color
    @last_time = 0         # level.time of the last frame

  init: ->
    return unless Constants.dust > 0 && @level.options.playable

    @graphics = Render.particles([@puff()], MAX, { depth: ('test' if @level.layers.occlusion()) })
    @graphics.set_label('dust')
    @level.layers.entity_group(@level.layers.static_level).add(@graphics) # with the moto, inside the 2.5D blocks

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

    dt         = Math.min(0.05, (@level.time - @last_time) / 1000)
    @last_time = @level.time

    @emit(dt)
    @move(dt)
    @graphics.set_particles(@list)

  emit: (dt) ->
    moto = @level.moto
    return if moto.dead

    @emit_throttle(moto, dt) if @level.input.up
    if @level.input.down
      @emit_brake(moto, moto.left_wheel,  Constants.left_wheel.radius,  0, dt)
      @emit_brake(moto, moto.right_wheel, Constants.right_wheel.radius, 1, dt)

  # The driven wheel spins: dust thrown backward and up
  emit_throttle: (moto, dt) ->
    wheel  = moto.left_wheel # driven wheel
    radius = Constants.left_wheel.radius
    ground = moto.wheel_ground(wheel, radius, CONTACT)
    speed  = Math.abs(wheel.getAngularVelocity()) * radius
    return unless ground && speed >= MIN_SPEED

    spin    = moto.wheel_spin(wheel, radius, ground)
    @spawn += (TRAIL + (MAX_RATE - TRAIL) * spin) * Constants.dust * dt

    backward = { x: -ground.normal.y * moto.mirror, y: ground.normal.x * moto.mirror } # along the ground
    while @spawn >= 1
      @spawn -= 1
      along = 0.5 + 0.5 * spin + Math.random() * (1.0 + 1.5 * spin) # a spinning wheel throws it farther...
      up    = 0.3 + 0.3 * spin + Math.random() * (0.8 + 1.4 * spin) # ...and higher
      @add(ground, backward, along, up, DRAG, GRAVITY)

  # A wheel skids on the ground: dust dragged forward at the moto speed, staying low
  emit_brake: (moto, wheel, radius, index, dt) ->
    ground = moto.wheel_ground(wheel, radius, CONTACT)
    slip   = if ground then moto.wheel_slip(wheel, ground) else 0
    if Math.abs(slip) < MIN_SKID
      @skids[index] = 0
      return

    @skids[index] += Math.min(MAX_SKID, SKID_RATE * Math.abs(slip)) * Constants.dust * dt

    forward = { x: -ground.normal.y * Math.sign(slip), y: ground.normal.x * Math.sign(slip) } # where the bottom of the wheel goes
    while @skids[index] >= 1
      @skids[index] -= 1
      along = Math.abs(slip) * (SKID_PUSH[0] + Math.random() * (SKID_PUSH[1] - SKID_PUSH[0]))
      @add(ground, forward, along, 0.2 + Math.random() * 0.6, SKID_DRAG, SKID_FALL)

  # Crash: a cloud of dust where the rider hits the ground (impact from
  # Listeners.impact), bigger with the speed, mostly thrown the way the rider goes
  burst: (impact) ->
    return unless @graphics

    tangent = { x: -impact.normal.y, y: impact.normal.x }
    along   = impact.velocity.x * tangent.x + impact.velocity.y * tangent.y # speed of the rider along the ground
    speed   = Math.hypot(impact.velocity.x, impact.velocity.y)
    count   = Math.round((BURST[0] + (BURST[1] - BURST[0]) * Math.min(1, speed / BURST_SPEED)) * Constants.dust)

    for i in [0...count]
      side = if Math.random() < 0.75 then Math.sign(along) || 1 else -(Math.sign(along) || 1) # mostly forward
      @add(impact, { x: tangent.x * side, y: tangent.y * side }, 0.5 + Math.random() * (0.5 + 0.3 * Math.abs(along)), 0.3 + Math.random() * (0.5 + 0.15 * speed), DRAG, GRAVITY)

  # New puff on the ground, thrown along it (direction, speed) and away from it (speed), slowed by drag (1/s) and gravity (units/s²)
  add: (ground, direction, along, up, drag, gravity) ->
    @list.shift() if @list.length >= MAX

    color  = @color(ground.block)
    spread = if @level.layers.occlusion() then 0.35 * Constants.extrude.depth else 0 # around the moto (its group is at its depth)

    @list.push(
      x:     ground.point.x + ground.normal.x * 0.05 # just above the ground
      y:     ground.point.y + ground.normal.y * 0.05
      z:     (Math.random() * 2 - 1) * spread
      vx:    direction.x * along + ground.normal.x * up
      vy:    direction.y * along + ground.normal.y * up
      drag:    drag
      gravity: gravity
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
      p.vx    -= p.vx * p.drag * dt
      p.vy    -= p.vy * p.drag * dt + p.gravity * dt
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



# Sparks of metal on the ground: the frame of the moto and its axles hitting
# a block hard (a burst) or sliding on it (a stream), mostly after a crash.
# Thrown from the contact the way the moto slides (they trail behind it as
# they slow down) and up, falling in arcs: bright streaks, stretched along their speed,
# cooling from white to orange and red. Visual only (no physics), all drawn in
# one draw call, not lit (they glow), over the moto (they start under it),
# inside the 2.5D blocks with it.
class Sparks

  MAX       = 500
  MIN_SPEED = 1.5          # m/s of sliding: no sparks below
  RATE      = 60           # sparks per second per m/s of sliding...
  MAX_RATE  = 700          # ...up to this, per part
  LIFE      = [0.15, 0.6]  # seconds
  THROW     = [0.5, 1.3]   # share of the sliding speed given to the spark
  KICK      = [1.0, 4.0]   # m/s away from the ground
  SCATTER   = 1.5          # m/s in a random direction
  IMPACT    = 1.5          # m/s of speed lost by a part hitting the ground: no burst below...
  BURST     = 6            # ...sparks per m/s above it
  GRAVITY   = 9.81         # units/s²
  DRAG      = 1.5          # 1/s
  SIZE      = 0.1          # units (width)
  TRAIL     = 0.06         # seconds of motion in its length
  HOT       = { r: 1.0, g: 0.95, b: 0.8 } # | color at birth...
  WARM      = { r: 1.0, g: 0.6,  b: 0.2 } # | ...halfway...
  COLD      = { r: 0.9, g: 0.2,  b: 0.05 } # / ...at the end

  constructor: (level) ->
    @level     = level
    @list      = []
    @spawns    = [0, 0, 0] # sparks to throw per part (fractional)
    @last_time = 0         # level.time of the last frame

  init: ->
    return unless Constants.sparks > 0 && @level.options.playable

    @graphics = Render.particles([@spark()], MAX, { lit: false, depth: ('test' if @level.layers.occlusion()) }) # (added light would vanish on a bright sky)
    @graphics.set_label('sparks')
    @over_moto()

    @level.physics.world.on('post-solve', (contact, impulse) => @impact(contact, impulse))

  # Bright core with a short glow (a glow is too soft: they'd look like blurry dots)
  spark: ->
    Sparks.image ?= do ->
      size     = 32
      canvas   = document.createElement('canvas')
      canvas.width  = size
      canvas.height = size
      context  = canvas.getContext('2d')
      gradient = context.createRadialGradient(size / 2, size / 2, 0, size / 2, size / 2, size / 2)
      gradient.addColorStop(0,    'rgba(255, 255, 255, 1)')
      gradient.addColorStop(0.35, 'rgba(255, 255, 255, 0.9)')
      gradient.addColorStop(0.6,  'rgba(255, 255, 255, 0.25)')
      gradient.addColorStop(1,    'rgba(255, 255, 255, 0)')
      context.fillStyle = gradient
      context.fillRect(0, 0, size, size)
      canvas

  # Drawn after the moto (called again when a new moto is created, see Level.restart)
  over_moto: ->
    return unless @graphics

    group = @level.layers.entity_group(@level.layers.static_level) # with the moto, inside the 2.5D blocks
    group.remove(@graphics)
    group.add(@graphics)

  update: ->
    return unless @graphics

    dt         = Math.min(0.05, (@level.time - @last_time) / 1000)
    @last_time = @level.time

    moto = @level.moto
    @scrape(part, i, dt) for part, i in [moto.body, moto.left_axle, moto.right_axle] # (metal parts)
    @move(dt)
    @graphics.set_particles(@list)

  scrape: (part, index, dt) ->
    ground = Moto.ground_contact(part)
    slide  = if ground then @slide(part, ground) else 0
    if Math.abs(slide) < MIN_SPEED
      @spawns[index] = 0
      return

    @spawns[index] += Math.min(MAX_RATE, RATE * Math.abs(slide)) * Constants.sparks * dt
    while @spawns[index] >= 1
      @spawns[index] -= 1
      @add(ground, slide)

  # A part hits the ground: a burst, bigger with the speed it loses (impulse
  # of the contact solver, on each physics step)
  impact: (contact, impulse) ->
    moto  = @level.moto
    metal = [moto.body, moto.left_axle, moto.right_axle]
    a     = contact.getFixtureA().getBody()
    b     = contact.getFixtureB().getBody()
    part  = if a in metal then a else if b in metal then b
    other = if part == a then b else a
    return unless part && other.getUserData()?.name == 'ground'

    hit    = impulse.normalImpulses.reduce(((sum, i) -> sum + i), 0) / part.getMass()
    ground = Moto.ground_contact(part)
    return unless hit > IMPACT && ground

    slide = @slide(part, ground)
    @add(ground, slide) for i in [0...Math.round((hit - IMPACT) * BURST * Constants.sparks)]

  # Speed (m/s) of a part along the ground at its contact, signed along (-normal.y, normal.x)
  slide: (part, ground) ->
    velocity = part.getLinearVelocityFromWorldPoint(planck.Vec2(ground.point.x, ground.point.y))
    velocity.x * -ground.normal.y + velocity.y * ground.normal.x

  # New spark at the contact `ground`, thrown along the ground (signed speed) and away from it
  add: (ground, slide) ->
    @list.shift() if @list.length >= MAX

    along   = slide * (THROW[0] + Math.random() * (THROW[1] - THROW[0]))
    kick    = KICK[0] + Math.random() * (KICK[1] - KICK[0])
    angle   = Math.random() * Math.PI * 2
    scatter = Math.random() * SCATTER
    spread  = if @level.layers.occlusion() then 0.2 * Constants.extrude.depth else 0 # around the moto (its group is at its depth)

    @list.push(
      x:     ground.point.x
      y:     ground.point.y
      z:     (Math.random() * 2 - 1) * spread
      vx:    -ground.normal.y * along + ground.normal.x * kick + Math.cos(angle) * scatter
      vy:     ground.normal.x * along + ground.normal.y * kick + Math.sin(angle) * scatter
      life:  0
      end:   LIFE[0] + Math.random() * (LIFE[1] - LIFE[0])
      size:  SIZE
      angle: 0
      r: 0, g: 0, b: 0, alpha: 0
    )

  move: (dt) ->
    for p in @list
      p.life += dt
      p.vx   -= p.vx * DRAG * dt
      p.vy   -= p.vy * DRAG * dt + GRAVITY * dt
      p.x    += p.vx * dt
      p.y    += p.vy * dt

      p.angle  = Math.atan2(p.vy, p.vx)
      p.length = Math.max(SIZE, Math.hypot(p.vx, p.vy) * TRAIL)

      k    = Math.min(1, p.life / p.end)
      from = if k < 0.5 then HOT else WARM
      to   = if k < 0.5 then WARM else COLD
      t    = if k < 0.5 then k * 2 else k * 2 - 1
      p.r  = from.r + (to.r - from.r) * t
      p.g  = from.g + (to.g - from.g) * t
      p.b  = from.b + (to.b - from.b) * t
      p.alpha = 1 - k * k

    @list = (p for p in @list when p.life < p.end)

# Small pieces of ground thrown by a slipping wheel: spinning in place
# (Moto.wheel_spin: standing starts, climbs) or locked while the moto still
# moves (braking).
# Pieces are real physics bodies: they bounce, roll and settle on the blocks,
# but never touch each other. They live in their own physics world, with a
# copy of the ground, so they can't change the physics of the motos (even
# bodies that never touch the moto change the order of its contacts, and a
# run would no longer be reproducible). Each piece takes the color of a pixel of the block texture under
# the wheel. All drawn in one draw call, lit like the level, inside the 2.5D
# blocks with the moto.
class Dirt

  MAX       = 80           # pieces at the same time (the oldest goes first)
  MIN_SLIP  = 1.5          # m/s of slip between the wheel and the ground: no dirt below
  RATE      = 2.6          # skidding wheel: pieces per second per m/s of slip above MIN_SLIP...
  MAX_SKID  = 32           # ...up to this, per wheel
  MAX_RATE  = 25           # wheel fully spinning in place: pieces per second
  CONTACT   = 0.08         # units between the wheel and the ground to throw dirt
  RADIUS    = [0.03, 0.07] # units...
  SKID_SIZE = 0.7          # ...times this when pushed by a skidding wheel (finer)
  LIFE      = [1.5, 3.0]   # seconds
  FADE      = 0.5          # seconds of fade out at the end of the life
  THROW     = [0.1, 0.3]   # spinning wheel: share of the slip velocity given to the piece (backward)...
  MAX_THROW = 4.0          # ...up to this (m/s)
  KICK      = [1.5, 4.0]   # ...and m/s away from the ground
  PUSH      = [0.4, 0.8]   # skidding wheel: share of the skid velocity given to the piece (forward)...
  MAX_PUSH  = 6.0          # ...up to this (m/s)
  LIFT      = [0.2, 0.8]   # ...and m/s away from the ground (pushed like a plough, they stay low)
  GROUP     = -1           # pieces never collide together

  constructor: (level) ->
    @level   = level
    @list    = []
    @spawns  = [0, 0] # pieces to throw per wheel (fractional)
    @palettes = new Map() # block => colors

  enabled: ->
    @level.options.playable # (pieces of the moto too, see debris; dirt: Constants.dirt)

  init: ->
    return unless @enabled()

    @graphics = Render.particles([@chip()], MAX, { depth: ('test' if @level.layers.occlusion()) })
    @graphics.set_label('dirt')
    @level.layers.entity_group(@level.layers.static_level).add(@graphics) # with the moto, inside the 2.5D blocks

    @init_world()

  # World of the pieces: the ground of the level world (static bodies, same shapes)
  init_world: ->
    @world = new planck.World({ x: 0, y: -Constants.gravity })

    level_world = @level.physics.world
    body        = level_world.getBodyList()
    while body
      if body.getUserData()?.name == 'ground'
        copy    = @world.createBody({ type: 'static', position: body.getPosition(), angle: body.getAngle() })
        fixture = body.getFixtureList()
        while fixture
          copy.createFixture(fixture.getShape(), { friction: fixture.getFriction() }) unless fixture.isSensor()
          fixture = fixture.getNext()
      body = body.getNext()

  # Small stone, lighter on its upper-left (lit) side
  chip: ->
    Dirt.chip ?= do ->
      size    = 32
      canvas  = document.createElement('canvas')
      canvas.width  = size
      canvas.height = size
      context = canvas.getContext('2d')
      points  = [[0.50, 0.06], [0.88, 0.24], [0.96, 0.62], [0.66, 0.94], [0.22, 0.88], [0.04, 0.50], [0.18, 0.16]]
      gradient = context.createLinearGradient(0, 0, size, size)
      gradient.addColorStop(0, 'rgb(255, 255, 255)')
      gradient.addColorStop(1, 'rgb(150, 150, 150)')
      context.fillStyle = gradient
      context.beginPath()
      for [x, y], i in points
        if i == 0 then context.moveTo(x * size, y * size) else context.lineTo(x * size, y * size)
      context.closePath()
      context.fill()
      canvas

  # Physics step (before the world step: bodies can't be created during it)
  step: (dt) ->
    return unless @graphics

    for p in @list
      p.life += dt
    @remove(p) for p in @list when p.life >= p.end
    Physics.remember(@world)
    @list = (p for p in @list when p.life < p.end)

    moto = @level.moto
    unless moto.dead
      @emit(moto, moto.left_wheel,  Constants.left_wheel.radius,  0, dt)
      @emit(moto, moto.right_wheel, Constants.right_wheel.radius, 1, dt)

    @world.step(dt, 4, 2) if @list.length > 0 # fewer iterations: nothing rests on the pieces

  emit: (moto, wheel, radius, index, dt) ->
    ground = moto.wheel_ground(wheel, radius, CONTACT)
    unless ground
      @spawns[index] = 0
      return

    normal = ground.normal
    along  = moto.wheel_slip(wheel, ground)
    slip   = Math.abs(along)
    return unless slip > MIN_SLIP

    direction = { x: -normal.y * Math.sign(along), y: normal.x * Math.sign(along) } # where the bottom of the wheel goes

    # The bottom of the wheel goes the way the wheel goes: it skids (braking) and
    # pushes the pieces ahead, low. Otherwise it spins and throws them back, high,
    # only when it really spins in place (not when it grips at speed).
    center = wheel.getLinearVelocity()
    skid   = (center.x * direction.x + center.y * direction.y) > 0
    rate   = if skid then RATE * (slip - MIN_SLIP) else MAX_RATE * moto.wheel_spin(wheel, radius, ground)
    @spawns[index] += Math.min((if skid then MAX_SKID else MAX_RATE), rate) * Constants.dirt * dt

    while @spawns[index] >= 1
      @spawns[index] -= 1
      if skid
        speed = Math.min(MAX_PUSH, slip * @random(PUSH))
        up    = @random(LIFT)
      else
        speed = Math.min(MAX_THROW, slip * @random(THROW))
        up    = @random(KICK)
      @add(ground, {
        x: direction.x * speed + normal.x * up
        y: direction.y * speed + normal.y * up
      }, if skid then SKID_SIZE else 1)

  add: (ground, velocity, size = 1) ->
    radius   = @random(RADIUS) * size
    position = { x: ground.point.x + ground.normal.x * (radius + 0.02), y: ground.point.y + ground.normal.y * (radius + 0.02) }
    @launch(position, velocity, radius, @color(ground.block), @random(LIFE))

  # Pieces of a moto falling apart (see Moto.break_apart): thrown from its body
  # `body`, at its speed and in all directions (mostly up), colored like it (`colors`)
  DEBRIS        = [7, 11]     # pieces
  DEBRIS_RADIUS = [0.03, 0.08] # units
  DEBRIS_LIFE   = [4.0, 7.0]  # seconds
  DEBRIS_THROW  = [1.0, 4.5]  # m/s, on top of the speed of the moto

  debris: (body, colors) ->
    return unless @graphics

    count = DEBRIS[0] + Math.floor(Math.random() * (DEBRIS[1] - DEBRIS[0] + 1))
    for i in [0...count]
      point    = body.getWorldPoint(planck.Vec2((Math.random() * 2 - 1) * 0.5, (Math.random() * 2 - 1) * 0.2))
      velocity = body.getLinearVelocityFromWorldPoint(point)
      angle    = Math.PI * (0.1 + 0.8 * Math.random()) # upward
      speed    = @random(DEBRIS_THROW)
      color    = colors[Math.floor(Math.random() * colors.length)]
      @launch(point, { x: velocity.x + Math.cos(angle) * speed, y: velocity.y + Math.sin(angle) * speed }, @random(DEBRIS_RADIUS), color, @random(DEBRIS_LIFE))

  # New piece (a physics body in the world of the pieces)
  launch: (position, velocity, radius, color, life) ->
    @remove(@list.shift()) if @list.length >= MAX

    body   = @world.createBody(
      type:           'dynamic'
      position:       planck.Vec2(position.x, position.y)
      angle:          Math.random() * Math.PI * 2
      linearVelocity: planck.Vec2(velocity.x, velocity.y)
      angularVelocity: (Math.random() - 0.5) * 30
      angularDamping: 2.0
      userData:       { name: 'dirt' }
    )
    body.createFixture(new planck.Circle(radius),
      density:            1.0
      friction:           0.9
      restitution:        0.25
      filterGroupIndex:   GROUP
    )

    spread = if @level.layers.occlusion() then 0.35 * Constants.extrude.depth else 0 # around the moto (its group is at its depth)
    @list.push(
      body:  body
      life:  0
      end:   life
      size:  radius * 2.4
      z:     (Math.random() * 2 - 1) * spread
      r:     color.r
      g:     color.g
      b:     color.b
    )

  remove: (piece) ->
    @world.destroyBody(piece.body) if piece

  # Random pixel color of the block texture (with its tint)
  color: (block) ->
    unless @palettes.has(block)
      name  = block?.texture_name ? block?.texture_names?[0]
      image = @level.assets.get(name) if name
      tint  = block?.usetexture?.color ? { r: 255, g: 255, b: 255 }
      colors = if image then Render.palette(image) else [{ r: 0.45, g: 0.35, b: 0.25 }]
      @palettes.set(block, ({ r: c.r * tint.r / 255, g: c.g * tint.g / 255, b: c.b * tint.b / 255 } for c in colors))

    colors = @palettes.get(block)
    colors[Math.floor(Math.random() * colors.length)]

  # Graphics follow the bodies (each frame)
  update: ->
    return unless @graphics

    for p in @list
      position = @level.physics.position(p.body) # (smooth, see Physics.position)
      p.x      = position.x
      p.y      = position.y
      p.angle  = @level.physics.angle(p.body)
      p.alpha  = Math.min(1, (p.end - p.life) / FADE)
    @graphics.set_particles(@list)

  # Restart: no piece left
  clear: ->
    @remove(p) for p in @list
    @list   = []
    @spawns = [0, 0]
    @graphics?.set_particles(@list)

  random: ([min, max]) ->
    min + Math.random() * (max - min)


# Specks floating in the air (dust in the light): soft dots drifting slowly
# with the wind, each one slowly appearing and fading away, then coming back
# somewhere else; colored like the sky of the level (and dimmer at night).
# The same rule for every distance (see depth_look): the farther behind the
# level plane, the dimmer (haze); the nearer the camera, the bigger and fainter
# (out of focus); perspective does the rest of the size. In three groups at different distances from the
# camera (2.5D), each drawn at its place in the scene:
#  - most of them inside the thickness of the ground, drawn before it: the
#    ground hides them (its front faces by the draw order, its side walls by
#    the depth test)
#  - some further back, drawn before what's behind the level, which hides them
#  - a few in front of the level, nearer the camera, drawn over everything
# They wrap around the view, so there are always some on screen.
class Motes

  COUNT   = 45
  GROUPS  = [ # share of the specks, depth (pixels: < 0 behind the level plane, > 0 in front)
    { name: 'far',    share: 0.2, depth: [-350, -100] }
    { name: 'ground', share: 0.7, depth: 'thickness' } # (inside the thickness of the blocks)
    { name: 'near',   share: 0.1, depth: [15, 120] }
  ]
  SIZE    = [0.08, 0.16]  # units, at the level plane (see depth_look)
  ALPHA   = 0.28          # at the level plane (added: they catch the light)
  HAZE    = 350           # pixels behind the level plane where they are half as bright
  BLUR    = 120           # pixels in front of the level plane where they are twice as big, half as bright
  DRIFT   = 0.12          # units/s, random direction
  WIND    = 0.15          # units/s to the side
  CYCLE   = [3, 6]        # seconds to appear and fade away...
  SHOWN   = 0.7           # ...visible this share of it (then invisible, and back somewhere else)
  SKY     = 0.5           # share of the hue of the sky in their color (the rest is white)

  constructor: (level) ->
    @level     = level
    @groups    = []
    @last_time = 0 # level.time of the last frame

  init: ->
    return unless Constants.air > 0 && @level.options.air != false

    # Color: white mixed with the hue of the sky; dimmer when the sky is dark
    sky        = @level.sky.average_color()
    brightest  = Math.max(sky.r, sky.g, sky.b, 0.01)
    @color     = { r: 1 - SKY + SKY * sky.r / brightest, g: 1 - SKY + SKY * sky.g / brightest, b: 1 - SKY + SKY * sky.b / brightest }
    luminance  = 0.3 * sky.r + 0.59 * sky.g + 0.11 * sky.b
    @alpha     = ALPHA * (0.4 + 0.6 * Math.min(1, luminance * 1.6))

    layers = @level.layers
    for group in GROUPS
      count    = Math.round(COUNT * group.share * Constants.air)
      continue unless count
      graphics = Render.particles([Render.glow('255, 255, 255')], count, { blend: 'add', depth: ('test' if group.name != 'near' && layers.occlusion()) }) # (hidden by the blocks' walls)
      graphics.set_label("motes (#{group.name})")

      switch group.name
        when 'far'    then layers.translate_layer.add_at(graphics, 0) # before what's behind the level
        when 'ground' then layers.static_background.add(graphics)     # before the ground
        when 'near'   then layers.translate_layer.add(graphics)       # over everything

      depth = if group.depth == 'thickness' then [-0.9 * Constants.extrude.depth, -0.1 * Constants.extrude.depth] else group.depth
      depth = [0, 0] unless layers.occlusion() # (flat)
      @groups.push({ count: count, depth: depth, graphics: graphics, list: [] })

  # Around the view (on the first update: the camera needs the moto)
  spawn: (group) ->
    view = @view()
    for i in [0...group.count]
      z    = group.depth[0] + Math.random() * (group.depth[1] - group.depth[0])
      look = @depth_look(z)
      group.list.push(
        x:     view.x + (Math.random() * 2 - 1) * view.w
        y:     view.y + (Math.random() * 2 - 1) * view.h
        z:     z
        vx:    WIND + (Math.random() * 2 - 1) * DRIFT
        vy:    (Math.random() * 2 - 1) * DRIFT
        size:  (SIZE[0] + Math.random() * (SIZE[1] - SIZE[0])) * look.size
        light: look.light # share of the brightness
        angle: 0
        phase: Math.random() * Math.PI * 2
        cycle: CYCLE[0] + Math.random() * (CYCLE[1] - CYCLE[0]) # seconds
        start: Math.random() # where it starts in its cycle (0..1)
        r:     @color.r
        g:     @color.g
        b:     @color.b
        alpha: 0
      )

  # Look of a speck at depth z (pixels, < 0 behind the level plane): { size, light } factors
  depth_look: (z) ->
    if z < 0
      size: 1, light: 1 / (1 - z / HAZE) # dimmer with the distance (haze)
    else
      size: 1 + z / BLUR, light: 1 / (1 + z / BLUR) # out of focus: bigger, fainter

  # Center and half size (units) of the zone where the specks live: the view,
  # with a margin
  view: ->
    camera = @level.camera
    target = camera.target()
    x: target.x
    y: target.y
    w: 0.65 * @level.options.width  /  camera.scale.x
    h: 0.65 * @level.options.height / -camera.scale.y

  update: ->
    return unless @groups.length

    dt         = Math.min(0.05, (@level.time - @last_time) / 1000)
    @last_time = @level.time
    t          = @level.time / 1000
    view       = @view()

    for group in @groups
      @spawn(group) unless group.list.length

      for p in group.list
        p.x += (p.vx + 0.05 * Math.sin(t * 0.7 + p.phase)) * dt
        p.y += (p.vy + 0.05 * Math.cos(t * 0.5 + p.phase)) * dt

        # Wrap around the view
        p.x -= 2 * view.w while p.x > view.x + view.w
        p.x += 2 * view.w while p.x < view.x - view.w
        p.y -= 2 * view.h while p.y > view.y + view.h
        p.y += 2 * view.h while p.y < view.y - view.h

        # Slowly appears and fades away, then invisible; back somewhere else at the next cycle
        progress = t / p.cycle + p.start
        cycle    = Math.floor(progress)
        if p.last_cycle? && cycle != p.last_cycle
          p.x = view.x + (Math.random() * 2 - 1) * view.w
          p.y = view.y + (Math.random() * 2 - 1) * view.h
        p.last_cycle = cycle
        shown   = (progress - cycle) / SHOWN
        p.alpha = if shown < 1 then @alpha * p.light * Math.pow(Math.sin(shown * Math.PI), 2) else 0

      group.graphics.set_particles(group.list)
