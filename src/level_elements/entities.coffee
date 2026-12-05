Circle = planck.Circle
AABB   = planck.AABB

class Entities

  # Animated entities play at 0.96x the theme speed (same speed as the previous
  # PIXI.AnimatedSprite with animationSpeed = (1 / delay) / 100 * 1.6 at 60 ticks/s)
  ANIMATION_SPEED_FACTOR = 0.96

  constructor: (level) ->
    @level        = level
    @assets       = level.assets
    @world        = level.physics.world
    @list         = []
    @player_start = { x: 0, y: 0 }
    @strawberries = []
    @wreckers     = []

  parse: (xml) ->
    xml_entities = $(xml).find('entity')

    # parse entity xml
    for xml_entity in xml_entities
      entity =
        id:     $(xml_entity).attr('id')
        typeid: $(xml_entity).attr('typeid')
        size:
          r:      parseFloat($(xml_entity).find('size').attr('r'))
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
          angle:    parseFloat($(xml_entity).find('position').attr('angle')) || 0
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
          entity.delay          = theme_sprite.delay
          entity.frames_count   = theme_sprite.frames_count
          entity.blendmode      = theme_sprite.blendmode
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
        else
          console.error("XMoto error: texture file \"#{texture_name}\" was not found in the theme and is ignored.")

      @list.push(entity)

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

      # Strawberries
      else if entity.typeid == 'Strawberry'
        @init_entity_physics(entity, 'strawberry')
        @strawberries.push(entity)

      # Wreckers
      else if entity.typeid == 'Wrecker'
        @init_entity_physics(entity, 'wrecker')
        @wreckers.push(entity)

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
      images = (@assets.get(@frame_name(entity, i)) for i in [0..entity.frames_count - 1])
      entity.animation_start = performance.now()
    else if entity.file
      images = [@assets.get(entity.file)]

    if images
      sprite = Render.sprite(images, {
        width:    entity.size.width
        height:   entity.size.height
        anchor_x: entity.center.x / entity.size.width
        anchor_y: entity.center.y / entity.size.height
        blend:    entity.blendmode
        static:   true # never moves: can be batched with similar sprites
        depth:    'test' if @level.layers.occlusion()
      })
      sprite.set_position(entity.position.x, entity.position.y)
      sprite.set_rotation(entity.position.angle)
      sprite.set_mirror(-1) if entity.position.reversed
      sprite.set_label(entity.params.name || entity.typeid)

      entity.graphics = sprite # keep reference to the sprite
      entity.group = @level.layers.entity_group(container, entity.z) # (inside the thickness of 2.5D blocks)
      entity.group.add(sprite)

  init_culling_debug: ->
    if Constants.debug_culling
      @culling_debug = new Map() # group of the sprites => lines (squares drawn at the depth of the sprites)

  update: ->
    if !Constants.debug_physics
      now = performance.now()

      for entity in @list
        if entity.graphics
          visible = @visible(entity)
          entity.graphics.set_visible(visible)

          if visible && entity.frames_count
            delay = entity.delay / ANIMATION_SPEED_FACTOR
            entity.graphics.set_frame(Render.frame_index(now, entity.animation_start, delay, entity.frames_count))

    if Constants.debug_culling
      @draw_debug_culling()

  draw_debug_culling: ->
    lines.clear() for lines from @culling_debug.values()

    for entity in @list
      if entity.aabb && entity.graphics.is_visible()
        unless @culling_debug.has(entity.group)
          lines = Render.lines('culling (entities)')
          entity.group.add(lines)
          @culling_debug.set(entity.group, lines)
        @culling_debug.get(entity.group).rect(
          entity.aabb.lowerBound.x,
          entity.aabb.lowerBound.y,
          entity.aabb.upperBound.x - entity.aabb.lowerBound.x,
          entity.aabb.upperBound.y - entity.aabb.lowerBound.y
        )

    line_width = 0.04 * Constants.default_scale.x / @level.camera.scale.x

    lines.stroke(width: line_width, color: 0x78C7C7, alpha: 0.7) for lines from @culling_debug.values()

  entity_texture_name: (entity) ->
    if entity.typeid == 'Sprite'
      name = entity.params.name
    else if entity.typeid == 'EndOfLevel' # hard-coded entity
      name = 'Flower'
    else if entity.typeid in ['Strawberry', 'Wrecker'] # hard-coded entities
      name = entity.typeid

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
    entity.display && @level.renderer.sees(entity.group, entity.aabb) # (seen by the camera of this frame, at its depth)

  frame_name: (entity, frame_number) ->
    "#{entity.file_base}#{(frame_number/100.0).toFixed(2).toString().substring(2)}.#{entity.file_extension}"
