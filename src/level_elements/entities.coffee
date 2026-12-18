Circle = planck.Circle
AABB   = planck.AABB

class Entities

  constructor: (level) ->
    @level        = level
    @assets       = level.assets
    @world        = level.physics.world
    @list         = []
    @player_start = { x: 0, y: 0 }
    @strawberries = []
    @interactive  = [] # entities touched by the bikes (strawberries, wreckers, end of level, checkpoints)
    @by_id        = {}
    @wreckers     = []

  parse: (xml) ->
    xml_entities = $(xml).find('entity')

    # parse entity xml
    for xml_entity in xml_entities
      entity =
        id:     $(xml_entity).attr('id')
        typeid: $(xml_entity).attr('typeid')
        size:
          r:      parseFloat($(xml_entity).find('size').attr('r') ? '0.2')
          z:      parseInt($(xml_entity).find('size').attr('z')) || undefined
          width:  do ->
                    attr = $(xml_entity).find('size').attr('width')
                    if attr? then parseFloat(attr) else undefined # integer or undefined if no attribute (will come from theme)
          height: do ->
                    attr = $(xml_entity).find('size').attr('height')
                    if attr? then parseFloat(attr) else undefined # integer or undefined if no attribute (will come from theme)
        position:
          x:        parseFloat($(xml_entity).find('position').attr('x'))
          y:        parseFloat($(xml_entity).find('position').attr('y'))
          angle:    Math.max(0, parseFloat($(xml_entity).find('position').attr('angle')) || 0) # (X-Moto ignores negative angles)
          reversed: $(xml_entity).find('position').attr('reversed') == 'true'
        center:
          x: undefined # can only come from theme
          y: undefined # can only come from theme
        params: {}

      # parse params tags
      xml_params = $(xml_entity).find('param')
      for xml_param in xml_params
        name  = $(xml_param).attr('name')
        value = $(xml_param).attr('value')
        entity.params[name] = value

      # find correct z (z can be in <size z="?"> or in <param name="z" value="?">)
      entity['z'] = entity.size.z || parseInt(entity.params.z) || 0

      # Get default values for sprite from theme
      texture_name = @entity_texture_name(entity)

      if texture_name
        theme_sprite = @assets.theme.sprite_params(texture_name)

        if theme_sprite
          entity.file           = theme_sprite.file
          entity.file_base      = theme_sprite.file_base
          entity.file_extension = theme_sprite.file_extension
          entity.frames_count   = theme_sprite.frames_count
          entity.blendmode      = theme_sprite.blendmode
          entity.theme_sprite   = theme_sprite # (its frame: @level.animations)
          entity.display        = true # if an entity has a texture, it needs to be displayed

          # Default theme values if not defined in XML
          theme_width    = theme_sprite.size.width  || 1.0
          theme_height   = theme_sprite.size.height || 1.0
          theme_center_x = theme_sprite.center.x    || 0.5
          theme_center_y = theme_sprite.center.y    || 0.5

          # - When the level overrides width/height, we keep the sprite centered on the
          #   sprite's original centerX/centerY by shifting the center by half the size delta.
          # - If level doesn't overrides width/height, we simply use theme values
          if entity.size.width
            entity.center.x = theme_center_x + (entity.size.width - theme_width)  / 2
          else
            entity.size.width = theme_width
            entity.center.x   = theme_center_x

          if entity.size.height
            entity.center.y = theme_center_y + (entity.size.height - theme_height) / 2
          else
            entity.size.height = theme_height
            entity.center.y    = theme_center_y

          entity.aabb = @compute_aabb(entity)

          # (a checkpoint: its sprite once activated, see update_checkpoint)
          entity.up_sprite = @assets.theme.sprite_params('Checkpoint_1') if entity.typeid == 'Checkpoint'
        else
          console.error("XMoto error: texture file \"#{texture_name}\" was not found in the theme and is ignored.")

      # state while playing (moved or killed by the script, taken...)
      entity.alive            = true
      entity.initial_position = { x: entity.position.x, y: entity.position.y }
      entity.draw_angle       = entity.position.angle

      @list.push(entity)
      @by_id[entity.id] ?= entity # (X-Moto takes the first one)

    # order by z-index ASC
    @list.sort((a, b) ->
      return 1  if a.z > b.z
      return -1 if a.z < b.z
      return 0
    )

    return this

  load_assets: ->
    for entity in @list
      if entity.display
        if entity.frames_count == 0
          @assets.anims.push(entity.file)
        else
          for i in [0..entity.frames_count-1]
            @assets.anims.push(@frame_name(entity, i))
        if entity.up_sprite
          for i in [0...entity.up_sprite.frames_count]
            @assets.anims.push(@frame_name(entity.up_sprite, i))

  init: ->
    @init_physics()
    @init_graphics()
    @init_culling_debug()

  init_physics: ->
    for entity in @list
      # End of level
      if entity.typeid == 'EndOfLevel'
        @init_entity_physics(entity, 'end_of_level')
        @end_of_level = entity
        @interactive.push(entity)

      # Strawberries
      else if entity.typeid == 'Strawberry'
        @init_entity_physics(entity, 'strawberry')
        @strawberries.push(entity)
        @interactive.push(entity)

      # Wreckers
      else if entity.typeid == 'Wrecker'
        @init_entity_physics(entity, 'wrecker')
        @wreckers.push(entity)
        @interactive.push(entity)

      # Checkpoints
      else if entity.typeid == 'Checkpoint'
        @interactive.push(entity)

      # Player start
      else if entity.typeid == 'PlayerStart'
        @player_start =
          x: entity.position.x
          y: entity.position.y

  init_entity_physics: (entity, name) ->
    user_data =
      name:   name
      entity: entity

    @level.physics.create_circle(entity.size.r, entity.position, 0, 'static', user_data, {
      is_sensor: true
    })

  init_graphics: ->
    for entity in @list
      if entity.z == 0
        @init_sprite(entity, @level.layers.static_level)
      else if entity.z < 0
        @init_sprite(entity, @level.layers.static_background)
      else if entity.z > 0
        @init_sprite(entity, @level.layers.static_foreground)

  init_sprite: (entity, container) ->
    if entity.frames_count
      textures = []
      for i in [0..entity.frames_count - 1]
        textures.push(PIXI.Texture.from(@assets.get_url(@frame_name(entity, i))))

      sprite = new PIXI.AnimatedSprite({ textures: textures, autoUpdate: false }) # frames from level.time (see update_animation)
    else if entity.up_sprite # (a checkpoint: its frames change once activated, see update_checkpoint)
      entity.down_textures = [PIXI.Texture.from(@assets.get_url(entity.file))]
      entity.up_textures   = (PIXI.Texture.from(@assets.get_url(@frame_name(entity.up_sprite, i))) for i in [0...entity.up_sprite.frames_count])
      sprite = new PIXI.AnimatedSprite({ textures: entity.down_textures, autoUpdate: false })
    else if entity.file
      sprite = PIXI.Sprite.from(@assets.get_url(entity.file))

    if sprite
      sprite.width     = entity.size.width
      sprite.height    = entity.size.height
      sprite.anchor.x  = entity.center.x / entity.size.width
      sprite.anchor.y  = 1 - (entity.center.y / entity.size.height)
      sprite.x         =  entity.position.x
      sprite.y         = -entity.position.y
      sprite.rotation  = -entity.position.angle
      sprite.name      = entity.params.name || entity.typeid
      sprite.blendMode = entity.blendmode
      sprite.scale.x  *= -1 if entity.position.reversed

      entity.graphics = sprite # keep reference to the sprite
      container.addChild(sprite)

  init_culling_debug: ->
    if Constants.debug_culling
      @culling_debug = new PIXI.Graphics()
      @culling_debug.label = 'culling (entities)'
      @level.layers.translate_layer.addChild(@culling_debug)

  # STATE WHILE PLAYING

  # Back to the start of the level
  reset: ->
    for entity in @list
      entity.alive      = true
      entity.draw_angle = entity.position.angle
      @set_position(entity, entity.initial_position.x, entity.initial_position.y)

  # Taken or destroyed (Level::killEntity)
  # Level::getEntityById: the first living entity with this id, else the
  # first one (several entities can have the same id)
  find: (id) ->
    for entity in @list when entity.id == id && entity.alive
      return entity
    @by_id[id]

  kill: (entity) ->
    entity.alive = false
    @grid?.remove(entity) # (Scene::_KillEntity: out of the collision system)

  # Back after a checkpoint (Level::revertEntityDestroyed)
  revive: (entity) ->
    entity.alive = true
    @grid?.add(entity)

  # Scene::SetEntityPos
  set_position: (entity, x, y) ->
    entity.position.x = Math.fround(x)
    entity.position.y = Math.fround(y)
    entity.aabb       = @compute_aabb(entity) if entity.aabb
    @grid?.move(entity) if entity.alive

  # The grid of X-Moto's collision system (cells of ~3x3m) for the entities:
  # the bike touches the entities of the cells around it, in the order of the
  # cells (Level::loadToPlay adds them all at the start)
  init_grid: (collision) ->
    @grid = new EntityGrid(collision)
    @grid.add(entity) for entity in @list when entity.alive

  # The entities of the cells around a bounding box (CollisionSystem::getEntitiesNearPosition)
  near: (min_x, min_y, max_x, max_y) ->
    @grid.near(min_x, min_y, max_x, max_y)

  # Scene::translateEntity
  translate: (entity, x, y) ->
    @set_position(entity, Math.fround(entity.position.x + x), Math.fround(entity.position.y + y))

  update: ->
    if !Constants.debug_physics
      for entity in @list
        if entity.graphics
          entity.graphics.x        =  entity.position.x
          entity.graphics.y        = -entity.position.y
          entity.graphics.rotation = -entity.draw_angle

          entity.graphics.visible = @visible(entity)
          @update_animation(entity) if entity.graphics.visible && entity.frames_count
          @update_checkpoint(entity) if entity.graphics.visible && entity.up_sprite

    if Constants.debug_culling
      @draw_debug_culling()

  update_animation: (entity) ->
    frame = @level.animations.frame(entity.theme_sprite)

    entity.graphics.currentFrame = frame if frame != entity.graphics.currentFrame

  # Checkpoint_0, then Checkpoint_1 (animated) once it's the checkpoint of the
  # player (Renderer::_GetSpriteDetails). One sprite whose frames change: the
  # 2 sprites have the same size and center in the theme
  update_checkpoint: (entity) ->
    up       = @level.scene.checkpoint?.entity == entity
    textures = if up then entity.up_textures else entity.down_textures
    entity.graphics.textures = textures if entity.graphics.textures != textures
    if up
      frame = @level.animations.frame(entity.up_sprite)
      entity.graphics.currentFrame = frame if frame != entity.graphics.currentFrame

  draw_debug_culling: ->
    @culling_debug.clear()

    for entity in @list
      if entity.aabb && entity.graphics.visible
        @culling_debug.rect(
          entity.aabb.lowerBound.x,
          -entity.aabb.upperBound.y,
          entity.aabb.upperBound.x - entity.aabb.lowerBound.x,
          entity.aabb.upperBound.y - entity.aabb.lowerBound.y
        )

    line_width = 0.04 * Constants.default_scale.x / @level.camera.scale.x

    @culling_debug.stroke(width: line_width, color: 0x78C7C7, alpha: 0.7)

  entity_texture_name: (entity) ->
    if entity.typeid == 'Sprite'
      name = entity.params.name
    else if entity.typeid == 'EndOfLevel' # hard-coded entity
      name = 'Flower'
    else if entity.typeid in ['Strawberry', 'Wrecker'] # hard-coded entities
      name = entity.typeid
    else if entity.typeid == 'Checkpoint' # hard-coded entity, not activated (its other sprite: Checkpoint_1)
      return 'Checkpoint_0' # (no theme_replacements: X-Moto only reads them for the others, Level.cpp)

    # theme_replacements in XML
    if @level.replacements.sprites[name]
      name = @level.replacements.sprites[name]

    name

  compute_aabb: (entity) ->
    # limits relative to anchor
    left   = -entity.center.x
    right  = left + entity.size.width
    bottom = -entity.center.y
    top    = bottom + entity.size.height

    corners = [
      { x: left,  y: bottom }
      { x: right, y: bottom }
      { x: right, y: top    }
      { x: left,  y: top    }
    ]

    # We always rotate the 4 corners by the entity.position.angle (usually 0!)
    # with entity.position as anchor
    xs = []
    ys = []
    for corner in corners
      rotated = Math2D.rotate_point(corner, entity.position.angle, entity.position)
      xs.push(rotated.x)
      ys.push(rotated.y)

    aabb = new AABB()
    aabb.lowerBound.set(Math.min(xs...), Math.min(ys...))
    aabb.upperBound.set(Math.max(xs...), Math.max(ys...))

    return aabb

  visible: (entity) ->
    entity.display && entity.alive && AABB.testOverlap(entity.aabb, @level.camera.aabb)

  frame_name: (entity, frame_number) ->
    "#{entity.file_base}#{(frame_number/100.0).toFixed(2).toString().substring(2)}.#{entity.file_extension}"


# X-Moto's ElementHandler<Entity> (src/xmoto/Collision.cpp): each entity is in
# the cells touched by its bounding box (its position +/- its radius)
class EntityGrid

  constructor: (collision) ->
    @min_x  = collision.min_x
    @min_y  = collision.min_y
    @width  = collision.grid_width
    @height = collision.grid_height
    @width_divisor  = Math.fround(@width  / Math.fround(collision.max_x - @min_x))
    @height_divisor = Math.fround(@height / Math.fround(collision.max_y - @min_y))
    @cells  = ([] for i in [0...(@width * @height)])
    @check  = 0

  # my_floor and the clamps of X-Moto (the cells beyond the grid are skipped)
  each_cell: (min_x, min_y, max_x, max_y, callback) ->
    F     = Math.fround
    floor = (x) -> (if (ix = Math.trunc(x)) >= 0 then ix else ix - 1)
    min_cx = floor(F(F(F(min_x - @min_x) - 0.01) * @width_divisor))
    min_cy = floor(F(F(F(min_y - @min_y) - 0.01) * @height_divisor))
    max_cx = floor(F(F(F(max_x - @min_x) + 0.01) * @width_divisor))
    max_cy = floor(F(F(F(max_y - @min_y) + 0.01) * @height_divisor))
    min_cx = 0 if min_cx < 0
    min_cy = 0 if min_cy < 0
    for i in [min_cx..Math.min(max_cx, @width - 1)] by 1 when i >= 0
      for j in [min_cy..Math.min(max_cy, @height - 1)] by 1 when j >= 0
        callback(i + j * @width)
    return

  add: (entity) ->
    F = Math.fround
    r = F(entity.size.r)
    entity.grid_cells = []
    @each_cell F(entity.position.x - r), F(entity.position.y - r), F(entity.position.x + r), F(entity.position.y + r), (cell) =>
      entity.grid_cells.push(cell)
      @cells[cell].push(entity)

  remove: (entity) ->
    for cell in entity.grid_cells || []
      list = @cells[cell]
      list.splice(i, 1) if (i = list.indexOf(entity)) != -1
    entity.grid_cells = []

  move: (entity) ->
    @remove(entity)
    @add(entity)

  # getElementsNearPosition: each entity once, in the order of the cells
  near: (min_x, min_y, max_x, max_y) ->
    @check++
    result = []
    @each_cell min_x, min_y, max_x, max_y, (cell) =>
      for entity in @cells[cell] when entity.grid_check != @check
        entity.grid_check = @check
        result.push(entity)
    result
