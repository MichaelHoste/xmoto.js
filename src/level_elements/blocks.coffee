AABB = planck.AABB

class Blocks

  constructor: (level) ->
    @level  = level
    @assets = level.assets

    @blocks = []

  parse: (xml) ->
    xml_blocks = $(xml).find('block')

    for xml_block in xml_blocks
      block =
        id: $(xml_block).attr('id')
        position:
          x:          parseFloat($(xml_block).find('position').attr('x'))
          y:          parseFloat($(xml_block).find('position').attr('y'))
          dynamic:    $(xml_block).find('position').attr('dynamic')    == 'true'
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

    @init_walls()

  init_physics: ->
    ground = Constants.ground

    for block in @blocks
      if !block.no_collision
        user_data =
          name:  'ground'
          block: block

        # create_polygon_with_chains / create_polygon_with_rectangles / create_polygon_with_edges / create_polygon
        @level.physics.create_polygon_with_chains(block.vertices, block.position, 0, 'static', user_data, {
          density:     ground.density,
          restitution: ground.restitution
          friction:    ground.friction
        })

  init_graphics: ->
    now = performance.now()

    for block in @blocks
      block.aabb = @compute_aabb(block)

      if block.frames_count
        block.current_frame   = 0
        block.animation_start = now

      block.graphics = @build_mesh(block)
      block.graphics.set_label(block.id)

      @level.layers.layer_for_block(block).add(block.graphics)

  # 2.5D walls (after the edges are parsed: walls under an edge use its texture)
  init_walls: ->
    for block in @blocks when @extruded(block)
      block.walls = @build_walls(block)
      for walls in block.walls
        walls.set_label("#{block.id} (walls)")
        @level.layers.walls.add(walls)

  # 2.5D: the blocks of the ground (the ones the moto collides with, drawn with
  # the level or in front of it) get side walls going back, seen when the
  # camera turns (and near the screen borders). Not the drawings without
  # collision (layers, background blocks): they stay flat (see
  # Layers.assemble_layers).
  extruded: (block) ->
    @extrusion_enabled() && !block.no_collision

  extrusion_enabled: ->
    @level.options.extrude != false && Constants.extrude.enabled && Constants.depth

  # Opaque blocks of the level hide the moto and sprites standing inside the
  # thickness (ex. the bottom of the wheels when the camera looks from below).
  # Not background blocks: they stay behind the moto.
  occluder: (block, alpha) ->
    alpha == 1 && @extruded(block) && @level.layers.occlusion()

  # Walls under an edge use the edge texture, the others the block texture
  build_walls: (block) ->
    texture_names   = if block.frames_count then block.texture_names else [block.texture_name]
    images          = (@assets.get(name) for name in texture_names)
    pixels_per_unit = Constants.default_scale.x

    contour = new Float32Array(block.vertices.length * 2)
    for vertex, i in block.vertices
      contour[i * 2]     = vertex.absolute_x
      contour[i * 2 + 1] = vertex.absolute_y

    color    = block.usetexture.color
    uv_scale = block.usetexture.scale * 64.0 / images[0].width # same as the front

    parts = block.edges.wall_parts(pixels_per_unit)
    parts.push(@borrowed_wall_parts(block, parts, pixels_per_unit)...)
    parts.push(
      images:      images
      uv_scale:    uv_scale
      v_per_pixel: uv_scale / pixels_per_unit
      tint:        Render.color(color)
      alpha:       color.a / 255.0
    )
    part.depth = 'wall' for part in parts when @occluder(block, part.alpha ? 1)

    Render.walls(contour, Constants.extrude.depth, parts)

  # Edges drawn by other blocks of the level plane: some levels draw the grass of
  # the ground as a separate block (ex. in a front layer moving with the level,
  # l7388) instead of an edge of the ground. A segment of a block without its own
  # edge uses such an edge for its wall when the edge follows the segment (within
  # BORROW_DISTANCE) and goes into the block.
  BORROW_DISTANCE = 0.1 # units

  borrowed_wall_parts: (block, parts, pixels_per_unit) ->
    covered = new Set()
    covered.add(Number(i)) for i of part.segments for part in parts

    margin     = BORROW_DISTANCE
    candidates = (edge for edge in @plane_edges() when edge.block != block &&
      edge.min_x - margin <= block.aabb.upperBound.x && edge.max_x + margin >= block.aabb.lowerBound.x &&
      edge.min_y - margin <= block.aabb.upperBound.y && edge.max_y + margin >= block.aabb.lowerBound.y &&
      edge.block.edges.covers_walls(edge.polygon)) # (not overlay edges, see Edges.wall_parts)
    return [] unless candidates.length

    borrowed = new Map() # edge => part
    count    = block.vertices.length
    for i in [0...count] when !covered.has(i)
      a = { x: block.vertices[i].absolute_x,               y: block.vertices[i].absolute_y }
      b = { x: block.vertices[(i + 1) % count].absolute_x, y: block.vertices[(i + 1) % count].absolute_y }
      m = { x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 }

      for edge in candidates
        pa = @project_on(edge.surface, a); continue if pa.distance > BORROW_DISTANCE
        pb = @project_on(edge.surface, b); continue if pb.distance > BORROW_DISTANCE
        pm = @project_on(edge.surface, m); continue if pm.distance > BORROW_DISTANCE
        continue unless block.edges.inside_block(m.x, m.y - edge.polygon.theme.depth / 2) # the edge goes into this block

        borrowed.set(edge, edge.block.edges.wall_part(edge.polygon, {}, pixels_per_unit)) unless borrowed.has(edge)
        borrowed.get(edge).segments[i] = [pa.u, pb.u]
        break

    Array.from(borrowed.values())

  # Edges of the blocks of the level plane (static layers and layers moving
  # with the level): [{ block, polygon, surface, min_x, max_x, min_y, max_y }]
  plane_edges: ->
    @_plane_edges ?= do =>
      edges = []
      for block in @blocks
        layer = if block.position.islayer && block.position.layerid != undefined then @level.layers.list[block.position.layerid] else null
        continue if layer && !(layer.x == 1 && layer.y == 1)

        for polygon in block.edges.polygons
          surface = block.edges.surface(polygon)
          xs      = (p.x for p in surface)
          ys      = (p.y for p in surface)
          edges.push({ block: block, polygon: polygon, surface: surface, min_x: Math.min(xs...), max_x: Math.max(xs...), min_y: Math.min(ys...), max_y: Math.max(ys...) })
      edges

  # Closest point of a polyline [{ x, y, u }]: { distance, u }
  project_on: (polyline, point) ->
    best = { distance: Infinity, u: 0 }
    for k in [0...polyline.length - 1]
      p  = polyline[k]
      q  = polyline[k + 1]
      dx = q.x - p.x
      dy = q.y - p.y
      t  = Math.max(0, Math.min(1, ((point.x - p.x) * dx + (point.y - p.y) * dy) / ((dx * dx + dy * dy) || 1)))
      distance = Math.hypot(p.x + dx * t - point.x, p.y + dy * t - point.y)
      best = { distance: distance, u: p.u + (q.u - p.u) * t } if distance < best.distance
    best

  # Every block (static or animated) is rendered as a Mesh (faster!).
  # Animated blocks switch between frame textures
  build_mesh: (block) ->
    texture_names = if block.frames_count then block.texture_names else [block.texture_name]
    images        = (@assets.get(name) for name in texture_names)
    uv_scale      = block.usetexture.scale * 64.0 / images[0].width

    positions = new Float32Array(block.vertices.length * 2)
    uvs       = new Float32Array(block.vertices.length * 2)

    for vertex, i in block.vertices
      positions[i * 2]     = vertex.absolute_x
      positions[i * 2 + 1] = vertex.absolute_y
      uvs[i * 2]           = uv_scale * vertex.absolute_x
      uvs[i * 2 + 1]       = uv_scale * vertex.absolute_y

    indices = new Uint32Array(
      earcut(positions) # Polygon Triangulation
    )

    color = block.usetexture.color

    Render.mesh(images, { positions: positions, uvs: uvs, indices: indices }, {
      tint:  Render.color(color)
      alpha: color.a / 255.0
      normal_map: Constants.lighting.normal_maps
      lit:        !@level.layers.layer_for_block(block).parallax # far layers: no visible relief, not worth the cost
      depth:      'front' if @occluder(block, color.a / 255.0)
    })

  # One Graphic is created in each block layer (parallax or static)
  # for drawing culling rectangles. It's because parallax layers
  # have their own scale/translate reference
  init_culling_debug: ->
    if Constants.debug_culling
      @culling_debug_graphics = {} # { label => graphics }

      for block in @blocks
        layer = @level.layers.layer_for_block(block)

        if !@culling_debug_graphics[layer.label]
          graphics          = Render.lines("culling (blocks - #{layer.label})")
          graphics.parallax = layer.parallax # needed for later
          layer.add(graphics)

          @culling_debug_graphics[layer.label] = graphics

  update: ->
    if !Constants.debug_physics
      now = performance.now()

      for block in @blocks
        block.graphics.set_visible(@visible(block))
        walls.set_visible(block.graphics.is_visible()) for walls in block.walls ? []
        block.edges.update()

        if block.frames_count && block.graphics.is_visible()
          @update_animation(block, now)
          walls.set_frame(block.graphics.frame) for walls in block.walls ? [] when walls.textures.length > 1

    if Constants.debug_culling
      @draw_debug_culling()

  update_animation: (block, now) ->
    block.graphics.set_frame(Render.frame_index(now, block.animation_start, block.delay, block.frames_count))

  draw_debug_culling: ->
    culling_debugs = Object.values(@culling_debug_graphics)

    for culling_debug in culling_debugs
      culling_debug.clear()

    for block in @blocks
      if block.aabb && block.graphics.is_visible()
        layer         = @level.layers.layer_for_block(block)
        culling_debug = @culling_debug_graphics[layer.label]
        culling_debug.box( # (the box tested, see visible)
          block.aabb.lowerBound.x,
          block.aabb.lowerBound.y,
          block.aabb.upperBound.x - block.aabb.lowerBound.x,
          block.aabb.upperBound.y - block.aabb.lowerBound.y,
          (if block.walls then -Constants.extrude.depth else 0), 0
        )

    # Parallax layers use a fixed 1px stroke (pixel_line) to stay readable
    for calling_debug in Object.values(@culling_debug_graphics)
      if calling_debug.parallax
        calling_debug.stroke(color: 0xC7C778, alpha: 0.7, pixel_line: true)
      else
        line_width = 0.04 * Constants.default_scale.x / @level.camera.scale.x
        calling_debug.stroke(width: line_width, color: 0xC7C778, alpha: 0.7)

  # Seen by the camera of this frame: its box in its layer, with the thickness
  # of its walls (see ThreeRenderer.sees)
  visible: (block) ->
    @level.renderer.sees(@level.layers.layer_for_block(block), block.aabb, (if block.walls then -Constants.extrude.depth else 0), 0)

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
