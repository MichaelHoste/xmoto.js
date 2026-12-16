AABB = planck.AABB

class Blocks

  constructor: (level) ->
    @level  = level
    @assets = level.assets

    @blocks = []
    @by_id  = {}

  parse: (xml) ->
    xml_blocks = $(xml).find('block')

    for xml_block in xml_blocks
      block =
        id: $(xml_block).attr('id')
        position:
          x:          parseFloat($(xml_block).find('position').attr('x'))
          y:          parseFloat($(xml_block).find('position').attr('y'))
          dynamic:    $(xml_block).find('position').attr('dynamic')    == 'true'
          physics:    $(xml_block).find('position').attr('physics')    == 'true' # (implies dynamic in X-Moto)
          background: $(xml_block).find('position').attr('background') == 'true'
          islayer:    $(xml_block).find('position').attr('islayer')    == 'true'
          layerid:    do ->
                        attr = $(xml_block).find('position').attr('layerid')
                        if attr? then parseInt(attr) else undefined # integer or undefined if no attribute
        usetexture:
          id:    $(xml_block).find('usetexture').attr('id')
          scale: parseFloat($(xml_block).find('usetexture').attr('scale')) || 1.0
          color:
            r: @parse_color(xml_block, 'r')
            g: @parse_color(xml_block, 'g')
            b: @parse_color(xml_block, 'b')
            a: @parse_color(xml_block, 'a')
        physics:
          grip:   parseFloat($(xml_block).find('physics').attr('grip'))
        vertices: []

      block.no_collision  =  block.position.background                                     # background                   => no collision (old syntax)
      block.no_collision ||= block.position.islayer && block.position.layerid != undefined # layer with specific layerid  => no collision

      # 'dirt' fallback if no texture or 'default'
      block.usetexture.id = 'dirt' if !block.usetexture.id || block.usetexture.id == 'default'

      texture_params = @assets.theme.texture_params(block.usetexture.id)

      if !texture_params
        console.error("XMoto error: block texture \"#{block.usetexture.id}\" was not found in the theme, falling back to dirt.")
        block.usetexture.id = 'dirt'
        texture_params      = @assets.theme.texture_params(block.usetexture.id)

      if texture_params.frames_count
        block.frames_count  = texture_params.frames_count
        block.delay         = texture_params.delay
        block.texture_names = @texture_names(texture_params)
      else
        block.texture_name = texture_params.file

      for xml_vertex in $(xml_block).find('vertex')
        vertex =
          x:          @parse_coordinate(xml_vertex, 'x')
          y:          @parse_coordinate(xml_vertex, 'y')
          absolute_x: @parse_coordinate(xml_vertex, 'x') + block.position.x # | absolutes positions are practical
          absolute_y: @parse_coordinate(xml_vertex, 'y') + block.position.y # / for edges creation
          edge:       $(xml_vertex).attr('edge')

        block.vertices.push(vertex)

      # Only keep Blocks of more than 3 vertices (and create edges)
      if block.vertices.length >= 3
        block.edges = new Edges(@level, block, xml_block)
        block.edges.parse()

        @blocks.push(block)
      else
        if block.vertices.length == 0
          console.warn("XMoto warning: block #{block.id} was ignored because it has no vertices.")
        else
          console.error("XMoto error: block #{block.id} was ignored because it has only #{block.vertices.length} vertices.")

    @in_file_order = @blocks.slice() # collisions are defined in this order (like X-Moto)
    @by_id[block.id] ?= block for block in @in_file_order # (X-Moto takes the first one)
    @blocks.sort(@sort_blocks_by_texture)

    return this

  load_assets: ->
    for block in @blocks
      if block.frames_count
        @assets.textures.push(texture_name) for texture_name in block.texture_names
      else
        @assets.textures.push(block.texture_name)

      block.edges.load_assets()

  init: ->
    @init_physics()
    @init_graphics()
    @init_culling_debug()

    for block in @blocks
      block.edges.init()

  init_physics: ->
    ground = Constants.ground

    for block in @blocks
      if !block.no_collision
        user_data =
          name: 'ground'

        # create_polygon_with_chains / create_polygon_with_rectangles / create_polygon_with_edges / create_polygon
        @level.physics.create_polygon_with_chains(block.vertices, block.position, 0, 'static', user_data, {
          density:     ground.density,
          restitution: ground.restitution
          friction:    ground.friction
        })

  init_graphics: ->
    for block in @blocks
      block.aabb = @compute_aabb(block)

      # Build polygon in world PIXI coordinates (y inverted)
      block.points = block.vertices.map((v) ->
        new PIXI.Point(v.absolute_x, -v.absolute_y)
      )

      # Load block texture(s)
      if block.frames_count
        block.textures        = (PIXI.Texture.from(@assets.get_url(name)) for name in block.texture_names)
        block.current_frame   = 0
        texture.source.addressMode = 'repeat' for texture in block.textures
      else
        block.texture = PIXI.Texture.from(@assets.get_url(block.texture_name))
        block.texture.source.addressMode = 'repeat'

      block.graphics       = @build_mesh(block)
      block.graphics.label = block.id

      @level.layers.layer_for_block(block).addChild(block.graphics)

  # Every block (static or animated) is rendered as a Mesh (faster!).
  # Animated blocks swap mesh.texture between frame textures
  build_mesh: (block) ->
    texture  = if block.frames_count then block.textures[0] else block.texture
    source   = texture.source
    uv_scale = block.usetexture.scale * 64.0 / source.width

    positions = new Float32Array(block.points.length * 2)
    uvs       = new Float32Array(block.points.length * 2)

    for point, i in block.points
      positions[i * 2]     = point.x
      positions[i * 2 + 1] = point.y
      uvs[i * 2]           =  uv_scale * point.x
      uvs[i * 2 + 1]       = -uv_scale * point.y

    indices = new Uint32Array(
      PIXI.earcut(positions) # Polygon Triangulation
    )

    geometry = new PIXI.MeshGeometry({
      positions: positions
      uvs:       uvs
      indices:   indices
    })

    mesh = new PIXI.Mesh({
      geometry: geometry
      texture:  texture
    })

    # Add tint to mesh
    color      = block.usetexture.color
    mesh.tint  = (color.r << 16) + (color.g << 8) + color.b
    mesh.alpha = color.a / 255.0

    mesh

  # One Graphic is created in each block layer (parallax or static)
  # for drawing culling rectangles. It's because parallax layers
  # have their own scale/translate reference
  init_culling_debug: ->
    if Constants.debug_culling
      @culling_debug_graphics = {} # { label => graphics }

      for block in @blocks
        layer = @level.layers.layer_for_block(block)

        if !@culling_debug_graphics[layer.label]
          graphics          = new PIXI.Graphics()
          graphics.label    = "culling (blocks - #{layer.label})"
          graphics.parallax = layer.parallax # needed for later
          layer.addChild(graphics)

          @culling_debug_graphics[layer.label] = graphics

  # DYNAMIC BLOCKS (moved by the scripts, like X-Moto's Block)

  # Initial state: position of the block, vertices relative to it, no rotation.
  # The blocks with physics are centered on the mean of their vertices.
  init_dynamic_states: ->
    F = Math.fround

    for block in @blocks
      vertices = ({ x: F(v.x), y: F(v.y) } for v in block.vertices)
      position = { x: F(block.position.x), y: F(block.position.y) }

      if block.position.physics
        tx = F(0)
        ty = F(0)
        for v in vertices
          tx = F(tx + v.x)
          ty = F(ty + v.y)
        mdx = F(tx / vertices.length)
        mdy = F(ty / vertices.length)
        vertices   = ({ x: F(v.x - mdx), y: F(v.y - mdy) } for v in vertices)
        position.x = F(position.x + mdx)
        position.y = F(position.y + mdy)

      block.dynamic_state =
        dynamic:   block.position.dynamic || block.position.physics
        vertices:  vertices
        initial:   { x: position.x, y: position.y }
        position:  position
        rotation:  F(0)
        center:    { x: F(0), y: F(0) }
        collision: null  # lines in the CollisionSystem
        moved:     false

  # Block::updateCollisionLines: vertices rotated around the center, + position
  dynamic_lines: (block, grip) ->
    F  = Math.fround
    s  = block.dynamic_state
    r0 = F(Math.cos(s.rotation))
    r1 = F(-F(Math.sin(s.rotation)))
    r2 = F(Math.sin(s.rotation))
    r3 = r0
    c  = s.center
    px = F(s.position.x + c.x)
    py = F(s.position.y + c.y)

    points = for v in s.vertices
      dx = F(v.x - c.x)
      dy = F(v.y - c.y)
      { x: F(F(F(dx * r0) + F(dy * r1)) + px), y: F(F(F(dx * r2) + F(dy * r3)) + py) }

    for point, i in points
      next = points[(i + 1) % points.length]
      [point.x, point.y, next.x, next.y, grip]

  # Scene::MoveBlock
  move_block: (block, x, y) ->
    s = block.dynamic_state
    return if !s.dynamic
    F = Math.fround
    s.position = { x: F(s.position.x + F(x)), y: F(s.position.y + F(y)) }
    @level.collision.translate_dynamic_block(s.collision, F(x), F(y)) if s.collision
    s.moved = true

  # Scene::SetBlockPos (setDynamicPositionAccordingToCenter)
  set_block_position: (block, x, y) ->
    s = block.dynamic_state
    return if !s.dynamic
    F        = Math.fround
    position = { x: F(F(x) - s.center.x), y: F(F(y) - s.center.y) }
    dx       = F(position.x - s.position.x)
    dy       = F(position.y - s.position.y)
    s.position = position
    @level.collision.translate_dynamic_block(s.collision, dx, dy) if s.collision
    s.moved = true

  # Scene::SetBlockCenter (center of rotation, relative to the block)
  set_block_center: (block, x, y) ->
    s = block.dynamic_state
    return if !s.dynamic
    s.center = { x: Math.fround(x), y: Math.fround(y) }

  # Scene::SetBlockRotation
  set_block_rotation: (block, angle) ->
    s = block.dynamic_state
    return if !s.dynamic
    s.rotation = Math.fround(angle)
    if s.collision
      @level.collision.update_dynamic_block(s.collision, @dynamic_lines(block, s.collision.grip))
    s.moved = true

  # Draws a moved block (and its edges) where it is: the meshes are in level
  # coordinates, so they are rotated around (initial position + center) and
  # moved to (position + center)
  apply_dynamic_transform: (block) ->
    s       = block.dynamic_state
    meshes  = [block.graphics].concat(polygon.graphics for polygon in block.edges.polygons when polygon.graphics)

    for mesh in meshes
      mesh.pivot.set(s.initial.x + s.center.x, -(s.initial.y + s.center.y))
      mesh.position.set(s.position.x + s.center.x, -(s.position.y + s.center.y))
      mesh.rotation = -s.rotation

  update: ->
    if !Constants.debug_physics
      for block in @blocks
        @apply_dynamic_transform(block) if block.dynamic_state?.moved
        block.graphics.visible = block.dynamic_state?.moved || @visible(block)
        block.edges.update()

        if block.frames_count && block.graphics.visible
          @update_animation(block)

    if Constants.debug_culling
      @draw_debug_culling()

  update_animation: (block) ->
    elapsed = @level.time / 1000.0
    frame   = if block.delay > 0 then Math.floor(elapsed / block.delay) % block.frames_count else 0 # (some theme animations have no delay, ex. MetallicaWrecker: first frame)

    if frame != block.current_frame
      block.current_frame    = frame
      block.graphics.texture = block.textures[frame]

  draw_debug_culling: ->
    culling_debugs = Object.values(@culling_debug_graphics)

    for culling_debug in culling_debugs
      culling_debug.clear()

    for block in @blocks
      if block.aabb && block.graphics.visible
        layer         = @level.layers.layer_for_block(block)
        culling_debug = @culling_debug_graphics[layer.label]
        culling_debug.rect(
          block.aabb.lowerBound.x,
          -block.aabb.upperBound.y,
          block.aabb.upperBound.x - block.aabb.lowerBound.x,
          block.aabb.upperBound.y - block.aabb.lowerBound.y
        )

    # Parallax layers use a fixed 1px stroke (pixelLine) to stay readable
    for calling_debug in Object.values(@culling_debug_graphics)
      if calling_debug.parallax
        calling_debug.stroke(color: 0xC7C778, alpha: 0.7, pixelLine: true)
      else
        line_width = 0.04 * Constants.default_scale.x / @level.camera.scale.x
        calling_debug.stroke(width: line_width, color: 0xC7C778, alpha: 0.7)

  visible: (block) ->
    if block.position.islayer && block.position.layerid != undefined
      parallax_layer = @level.layers.list[block.position.layerid]
      AABB.testOverlap(block.aabb, parallax_layer.camera_aabb)
    else
      AABB.testOverlap(block.aabb, @level.camera.aabb)

  compute_aabb: (block) ->
    x_positions = block.vertices.map((v) -> v.absolute_x)
    y_positions = block.vertices.map((v) -> v.absolute_y)

    aabb = new AABB()
    aabb.lowerBound.set(Math.min.apply(null, x_positions), Math.min.apply(null, y_positions))
    aabb.upperBound.set(Math.max.apply(null, x_positions), Math.max.apply(null, y_positions))

    return aabb

  texture_names: (texture_params) ->
    for frame_i in [0..texture_params.frames_count - 1]
      "#{texture_params.file_base}#{(frame_i/100.0).toFixed(2).toString().substring(2)}.#{texture_params.file_extension}"

  parse_color: (xml_block, channel) ->
    value = $(xml_block).find('usetexture').attr("color_#{channel}")
    if value? then parseInt(value) else 255 # to manage that if NaN => 255, but if 0 => 0

  # Some levels have malformed vertex coordinates with a duplicated sign (e.g. "--0.366141")
  parse_coordinate: (xml_vertex, axis) ->
    value = $(xml_vertex).attr(axis).replaceAll('--', '-')
    parseFloat(value)

  # Blocks drawing is sorted by textures + order in XML (if same texture)
  # http://wiki.xmoto.tuxfamily.org/index.php?title=Others_tips_to_make_levels#Parallax_layers
  sort_blocks_by_texture: (a, b) ->
    return 1  if a.usetexture.id > b.usetexture.id
    return -1 if a.usetexture.id < b.usetexture.id
    return 0
