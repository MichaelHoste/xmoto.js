# Particles of X-Moto: the "ParticleSource" entities of the levels (Smoke,
# Fire, Sparkle), the stars of a strawberry that is taken and the debris of
# the wheel that spins.
#
# Port of src/xmscene/Entity.cpp (ParticlesSource*, EntityParticle and its
# subclasses), Scene::updatePlayers / Scene::entityDestroyed (debris and
# stars) and GameRenderer::_RenderParticles (src/xmoto/Renderer.cpp).
#
#  - X-Moto updates the particles in Level::updateToTime, every other step of
#    1/100s (m_halfUpdate), and each source only when its time increment has
#    passed (ex. smoke: time > last + 5, so every 6 hundredths). The particles
#    move by fixed steps (0.025s per update), whatever the real time.
#  - The random numbers come from NotSoRandom: a table of 1024 numbers read
#    in a loop. X-Moto fills it with rand() after srand(time): here it's filled
#    by the rand() of the C standard (seed 1), so the particles are the same at
#    each run.
#  - Sources with z < 0 (the default, z only comes from <param name="z">) are
#    drawn behind the blocks of the level; z >= 0, the stars and the debris
#    are drawn in front of the bikes, behind the sprites with z > 0.
#  - X-Moto updates every source of the level and stops creating particles
#    after 512 (for all the sources): in the levels with hundreds of sources,
#    the ones near the bike were often empty. Here only the sources near the
#    camera live (UPDATE_MARGIN), and they share the 512 particles.

class NotSoRandom

  SIZE = 1024

  # rand() of the C standard (ISO C, seed 1): (rand() & 0x7fff) / 0x7fff
  @table: do ->
    table = new Float32Array(SIZE)
    seed  = 1
    for i in [0...SIZE]
      seed     = (Math.imul(seed, 1103515245) + 12345) >>> 0
      table[i] = ((seed >>> 16) & 0x7fff) / 0x7fff
    table

  @current: 0

  @reset: ->
    NotSoRandom.current = 0

  # NotSoRandom::randomNum (in floats, like X-Moto)
  @random_num: (min, max) ->
    NotSoRandom.current = (NotSoRandom.current + 1) & (SIZE - 1)
    Math.fround(min + Math.fround(max - min) * NotSoRandom.table[NotSoRandom.current])

class ParticleSources

  F = Math.fround

  MAX_PARTICLES = 512   # PARTICLESSOURCE_TOTAL_MAX_PARTICLES
  RENDER_MARGIN = 5.0   # ENTITY_OFFSET of GameRenderer::_RenderParticles (around the screen)
  UPDATE_MARGIN = 10.0  # only the sources near the camera are updated (their smoke rises ~4m)
  DEFAULT_Z     = -1.0  # ENTITY_DEFAULT_Z
  SQRT2         = Math.sqrt(2)

  SPARKLE_DELAY_MIN = 150 # PS_SPARKLE_DELAY_MIN
  SPARKLE_DELAY_MAX = 250 # PS_SPARKLE_DELAY_MAX

  # PARTICLES_SOURCE_*_TIME_INCREMENT
  INCREMENTS =
    Smoke:   5
    Fire:    4
    Star:    2
    Debris:  2
    Sparkle: 1

  # Sprites of type "Effect" of the theme (hard-coded in Entity::createEntity),
  # in data/Textures/Effects/
  EFFECT_FILES =
    smoke1:  'Smoke1.png'
    smoke2:  'Smoke2.png'
    fire:    'Fire1.png'   # Fire and Sparkle
    debris:  'Debris1.png'

  # Order of drawing (the sources are sorted by type, smoke 1 then smoke 2)
  GROUPS = ['smoke1', 'smoke2', 'fire', 'star', 'debris', 'sparkle']

  # Steps of the colors (ints of floats, like X-Moto)
  SMOKE_ALPHA_STEP   = Math.trunc(F(120 * F(0.025)))           # 3
  FIRE_BLUE_STEP     = Math.trunc(F(400 * F(0.04)))            # 16
  FIRE_ALPHA_STEP    = Math.trunc(F(250 * F(0.04)))            # 10
  SPARKLE_ALPHA_STEP = Math.trunc(F(250) * (F(0.04) / 1.5))    # 6
  DEBRIS_ALPHA_STEP  = Math.trunc(F(120 * F(0.025)))           # 3

  TIME_STEP = F(0.025) # EntityParticle::updateToTime

  constructor: (level) ->
    @level     = level
    @assets    = level.assets
    @sources   = [] # ParticleSource entities of the level
    @externals = [] # stars of the strawberries and debris of the bike (Level::EntitiesExterns)
    @count     = 0  # ParticlesSource::m_totalOfParticles
    @collected = false
    @reset_state()

  reset_state: ->
    @half_update = true # Scene::m_halfUpdate
    @debris      = @new_source('Debris', { x: 0, y: 0 }, 1.0) # "BikeDebris" (Scene::prePlayLevel)
    @externals   = [@debris]
    NotSoRandom.reset()

  # The sources among the entities of the level (Entity::createEntity)
  collect: ->
    return if @collected
    @collected = true

    for entity in @level.entities.list when entity.typeid == 'ParticleSource'
      type = entity.params.type
      if !INCREMENTS[type]
        console.error("XMoto error: entity \"#{entity.id}\" has an invalid particle type \"#{type}\" and is ignored.")
        continue

      z = if entity.params.z? then parseFloat(entity.params.z) else DEFAULT_Z # only <param name="z">, like X-Moto
      z = DEFAULT_Z if isNaN(z)

      source        = @new_source(type, entity.position, z)
      source.entity = entity
      @sources.push(source)

  new_source: (type, position, z) ->
    type:         type
    position:     position # the position of the entity (moved by the scripts)
    z:            z
    increment:    INCREMENTS[type]
    last_time:    0        # m_lastParticleTime
    last_sparkle: 0        # m_last_time of ParticlesSourceSparkle
    particles:    []
    visible:      false

  star_sprite: ->
    name = @level.replacements?.sprites['Star'] || 'Star' # Level::m_rSpriteForStar
    @assets.theme.sprite_params(name) || @assets.theme.sprite_params('Star')

  star_files: ->
    sprite = @star_sprite()
    return [] if !sprite

    if sprite.frames_count > 0
      (@frame_name(sprite, i) for i in [0...sprite.frames_count])
    else if sprite.file
      [sprite.file]
    else
      []

  frame_name: (sprite, frame_number) ->
    "#{sprite.file_base}#{(frame_number/100.0).toFixed(2).toString().substring(2)}.#{sprite.file_extension}"

  # After @level.entities.parse (the stars and the debris are always needed)
  load_assets: ->
    @collect()

    for group, file of EFFECT_FILES
      @assets.effects.push(file)

    for file in @star_files()
      @assets.anims.push(file)

  init: ->
    @collect()

    @textures = {}
    for group, file of EFFECT_FILES
      @textures[group] = PIXI.Texture.from(@assets.get_url(file))
    @textures.sparkle = @textures.fire

    @star_textures = (PIXI.Texture.from(@assets.get_url(file)) for file in @star_files())
    @star_delay    = @star_sprite()?.delay || 0
    @textures.star = @star_textures[0] || PIXI.Texture.EMPTY

    @back  = @create_layer('particles (back)')
    @front = @create_layer('particles (front)')

    # back: behind the blocks of the level (after the background sprites)
    # front: in front of the bikes, behind the sprites with z > 0
    @level.layers.static_level.addChildAt(@back.container, 0)
    @level.layers.static_foreground.addChildAt(@front.container, 0)

  create_layer: (label) ->
    layer =
      container: new PIXI.Container()
      groups:    {}

    layer.container.label = label

    for name in GROUPS
      group =
        container: new PIXI.Container()
        pool:      [] # sprites of dead particles
      group.container.label = "#{label} - #{name}"
      layer.container.addChild(group.container)
      layer.groups[name] = group

    layer

  # Back to the start of the level
  reset: ->
    for source in @sources
      @clear(source)
      source.last_time    = 0
      source.last_sparkle = 0

    @clear(source) for source in @externals
    @reset_state()

  # Once per step of 1/100s, before the time of the scene increases
  # (Scene::updateLevel calls Level::updateToTime with m_time, every other step)
  update_physics: (time) ->
    if @half_update
      @half_update = false
      @update_sources(time)
    else
      @half_update = true

  update_sources: (time) ->
    aabb = @level.camera.aabb

    for source in @sources
      if source.entity.alive && @near(source.position, aabb, UPDATE_MARGIN)
        @update_source(source, time)
      else if source.particles.length
        @clear(source)

    i = 0
    while i < @externals.length
      source = @externals[i]
      @update_source(source, time)

      # the stars are kept until their particles are dead
      if source.type == 'Star' && source.particles.length == 0
        @externals.splice(i, 1)
      else
        i++

  # A strawberry is taken (Scene::entityDestroyed): 3 stars at its position
  spawn_stars: (position, time = @level.scene.time) ->
    source = @new_source('Star', { x: position.x, y: position.y }, 1.0)
    @add_particle(source, time) for i in [0...3]
    @externals.push(source)

  # The wheel spins (Scene::updatePlayers, after the bike's step): debris at
  # the point of contact, 70% of the time
  wheel_spin: (point, time = @level.scene.time) ->
    if NotSoRandom.random_num(0, 1) < 0.7
      @debris.position = { x: point.x, y: point.y }
      @add_particle(@debris, time)

  # ParticlesSource*::updateToTime
  update_source: (source, time) ->
    updated = false

    if time > source.last_time + source.increment
      i = 0
      while i < source.particles.length
        particle = source.particles[i]
        if time > particle.kill_time
          @remove_particle(particle)
          source.particles.splice(i, 1)
        else
          @update_particle(particle, time)
          i++
      source.last_time = time
      updated          = true
    else if time < source.last_time - source.increment # back in the past
      @clear(source)

    switch source.type
      when 'Smoke'
        @add_particle(source, time) if updated && NotSoRandom.random_num(0, 5) < 1
      when 'Fire'
        @add_particle(source, time) if updated
      when 'Sparkle'
        if time > source.last_sparkle + NotSoRandom.random_num(SPARKLE_DELAY_MIN, SPARKLE_DELAY_MAX)
          source.last_sparkle = time
          i = 0
          while i < NotSoRandom.random_num(4, 10) # (a new number at each loop, like X-Moto)
            @add_particle(source, time)
            i++

  # ParticlesSource*::addParticle and *Particle::init
  add_particle: (source, time) ->
    return if @count >= MAX_PARTICLES

    R = NotSoRandom.random_num

    particle =
      type:      source.type
      x:         source.position.x
      y:         source.position.y
      vx:        0
      vy:        0
      ax:        0
      ay:        0
      ang:       0
      ang_vel:   0
      kill_time: time
      size:      0.5
      r:         255
      g:         255
      b:         255
      a:         255
      seed:      0
      group:     null
      front:     source.z >= 0

    switch source.type
      when 'Smoke'
        particle.vx        = R(-0.6, 0.6)
        particle.vy        = R(0.2, 0.6)
        particle.kill_time = time + 1000
        particle.group     = if R(0, 1) < 0.5 then 'smoke2' else 'smoke1'
        cc                 = Math.trunc(R(0, 50))
        particle.r         = particle.g = particle.b = cc
        particle.size      = R(0, 0.2)
        particle.ang_vel   = R(-60, 60)

      when 'Fire', 'Sparkle'
        particle.vx        = if source.type == 'Fire' then R(-1, 1) else R(-4, 4)
        particle.vy        = if source.type == 'Fire' then R(0.1, 0.3) else R(0, 2)
        particle.kill_time = time + 500
        particle.group     = if source.type == 'Fire' then 'fire' else 'sparkle'
        particle.seed      = R(0, 100)
        particle.size      = if source.type == 'Fire' then F(0.17) else F(0.05)
        particle.b         = 0

      when 'Star'
        particle.vx        = R(-2, 2) # (randomNum of stdlib in X-Moto)
        particle.vy        = R(0, 2)
        particle.kill_time = time + 500
        particle.group     = 'star'
        particle.ang_vel   = R(-60, 60)
        particle.ay        = -4

      when 'Debris'
        vx                 = R(-2, 2) # (randomNum of stdlib in X-Moto)
        vy                 = R(0, 2)
        particle.kill_time = time + 300
        particle.group     = 'debris'
        particle.ang_vel   = R(-60, 60)
        particle.ay        = -4
        cc                 = Math.trunc(R(0, 250))
        particle.r         = particle.g = particle.b = cc
        factor             = R(1.5, 0.5)
        particle.vx        = vx * factor + R(-0.2, 0.2)
        particle.vy        = vy * factor + R(-0.2, 0.2)
        particle.size      = R(0.02, 0.04)

    source.particles.push(particle)
    @count++

    @attach_sprite(particle) if @back # (no sprites before init)
    particle

  # EntityParticle::updateToTime and the updateToTime of the subclasses
  update_particle: (p, time) ->
    p.vx      += p.ax * TIME_STEP
    p.vy      += p.ay * TIME_STEP
    p.x       += p.vx * TIME_STEP
    p.y       += p.vy * TIME_STEP
    p.ang     += p.ang_vel * TIME_STEP

    R = NotSoRandom.random_num

    switch p.type
      when 'Smoke'
        p.size += TIME_STEP * 1.0  # grow
        p.ax    = 0.2              # accelerate upwards
        p.ay    = 0.5
        c       = (p.r + Math.trunc(F(R(40, 50) * TIME_STEP))) & 0xFF
        a       = p.a - SMOKE_ALPHA_STEP
        if a >= 0
          p.r = p.g = p.b = c
          p.a = a
        else
          p.kill_time = time

      when 'Fire', 'Sparkle'
        g   = p.g - Math.trunc(F(R(190, 210) * F(0.04)))
        p.g = Math.max(0, g)
        b   = p.b - Math.trunc(F(R(400, 400) * F(0.04)))
        p.b = Math.max(0, b)
        a   = p.a - (if p.type == 'Fire' then FIRE_ALPHA_STEP else SPARKLE_ALPHA_STEP)
        if a >= 0
          p.a = a
        else
          p.kill_time = time

        if p.type == 'Fire'
          p.vx = Math.sin((time + p.seed) * R(5, 15)) * F(0.004) + Math.sin((time - p.seed) * 0.1) * 0.3
          p.ay = 3.0
        else
          p.ay = -1.0

      when 'Debris'
        gravity = @gravity()
        factor  = -5.5 / -@world_gravity()
        p.ax    = gravity.x * factor
        p.ay    = gravity.y * factor
        a       = p.a - DEBRIS_ALPHA_STEP
        if a >= 0
          p.a = a
        else
          p.kill_time = time

    return

  gravity: ->
    @level.moto?.physics?.gravity || { x: 0, y: -@world_gravity() }

  world_gravity: ->
    (Constants?.physics?.world_gravity) || 9.81

  clear: (source) ->
    @remove_particle(particle) for particle in source.particles
    source.particles = []

  remove_particle: (particle) ->
    @count--
    if particle.sprite
      particle.sprite.visible = false
      particle.sprite_group.pool.push(particle.sprite)
      particle.sprite = null

  # A sprite of the pool of its group, on top of the others of the group
  # (X-Moto draws the particles from the oldest to the newest)
  attach_sprite: (particle) ->
    layer = if particle.front then @front else @back
    group = layer.groups[particle.group]

    sprite = group.pool.pop()
    if !sprite
      sprite = new PIXI.Sprite(@textures[particle.group])
      sprite.anchor.set(0.5)
    group.container.addChild(sprite) # (moved on top if it was already there)

    texture = @textures[particle.group]
    sprite.texture = texture if sprite.texture != texture # (frame of the stars)

    sprite.visible        = false # until the next render
    particle.sprite       = sprite
    particle.sprite_group = group

  # Once per frame
  render: (alpha) ->
    return if !@back

    @update_star_texture()

    aabb = @level.camera.aabb
    for source in @sources when source.particles.length
      visible = @near(source.position, aabb, RENDER_MARGIN + (source.entity.size.r || 0))
      @draw_particle(particle, visible) for particle in source.particles

    for source in @externals
      @draw_particle(particle, true) for particle in source.particles

    return

  # GameRenderer::_RenderParticleDraw: a square whose corners are at "size"
  # from the center (diagonal = 2 * size), turned by 45° + angle. The texture
  # is mirrored by the order of its corners (p1, p2, p3, p4 counter-clockwise
  # get the texture coordinates (0,0), (1,0), (1,1), (0,1)).
  draw_particle: (particle, visible) ->
    sprite = particle.sprite
    return if !sprite

    sprite.visible = visible
    return if !visible

    texture = sprite.texture
    size    = particle.size * SQRT2

    sprite.x        =  particle.x
    sprite.y        = -particle.y
    sprite.rotation = Math.PI / 4 - particle.ang * Math.PI / 180
    sprite.scale.set(-size / texture.width, size / texture.height)
    sprite.tint     = (particle.r << 16) | (particle.g << 8) | particle.b
    sprite.alpha    = particle.a / 255

  # All the stars show the current frame of the "Star" animation
  update_star_texture: ->
    return if @star_textures.length < 2

    frame   = if @star_delay > 0 then Math.floor(@level.time / 1000.0 / @star_delay) % @star_textures.length else 0
    texture = @star_textures[frame]
    return if texture == @textures.star

    @textures.star = texture
    for layer in [@back, @front]
      for sprite in layer.groups.star.container.children
        sprite.texture = texture

  near: (position, aabb, margin) ->
    position.x >= aabb.lowerBound.x - margin && position.x <= aabb.upperBound.x + margin &&
    position.y >= aabb.lowerBound.y - margin && position.y <= aabb.upperBound.y + margin

  # Number of particles (for debugging)
  particles_count: ->
    @count
