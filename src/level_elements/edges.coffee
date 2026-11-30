# New Edges implementation:
# -> 1 polygon for the continuous vertices with texture
# -> MeshGeometry with uvs for texture position
# -> 1 GPU call for full edge

AABB = planck.AABB

class Edges

  constructor: (level, block, xml_block) ->
    @level     = level
    @block     = block
    @xml_block = xml_block
    @assets    = @level.assets

    @polygons  = [] # Each polygon is an edge that was created using the contiguous vertices sharing the same edge texture
    @materials = [] # Edges could use custom materials (with tint/alpha)

  parse: ->
    xml_edges = $(@xml_block).find('edges')

    @angle      = parseFloat(xml_edges.attr('angle')) # Not currently used!
    @drawmethod = xml_edges.attr('drawmethod')        # Not currently used! Could be: 'angle' | 'in' | 'out'

    for xml_material in xml_edges.find('material')
      @materials.push(
        name:  $(xml_material).attr('name') # Name of new material
        edge:  $(xml_material).attr('edge') # Name of original texture
        scale: parseFloat($(xml_material).attr('scale'))
        depth: parseFloat($(xml_material).attr('depth'))
        color:
          r: @parse_color(xml_material, 'r')
          g: @parse_color(xml_material, 'g')
          b: @parse_color(xml_material, 'b')
          a: @parse_color(xml_material, 'a')
      )

    # Create polygons for run of successive edge vertices (needed before load_assets)
    runs = @extract_runs(@block.vertices)

    for run in runs
      theme = @edge_params(run.texture)

      # Some theme edges have no scale/depth (ex. "rock_edge"): they can't be drawn
      if isNaN(theme.scale) || isNaN(theme.depth)
        console.error("XMoto error: edge \"#{run.texture}\" has no scale/depth in the theme and is ignored.")
        continue

      polygon      = @build_edge_polygon(@block.vertices, run, theme)
      polygon.aabb = @compute_aabb(polygon)
      @polygons.push(polygon)

  # Find maximal runs of consecutive vertices sharing the same edge texture.
  extract_runs: (vertices) ->
    n    = vertices.length
    runs = []
    i    = 0

    while i < n
      if vertices[i].edge
        texture = vertices[i].edge
        j = i + 1
        j += 1 while j < n && vertices[j].edge == texture
        runs.push({ start: i, end: j - 1, texture: texture })
        i = j
      else
        i += 1

    # Wrapping runs (first and last with same texture and continuous positions) are merged.
    if runs.length >= 2
      first = runs[0]
      last  = runs[runs.length - 1]

      if first.start == 0 && last.end == n-1 && first.texture == last.texture
        first.start = last.start
        runs.pop()

    return runs

  # Find the correct params for the edge.
  # 1. from <edges><material>..., override the theme with depth/scale/colors (tints)
  # 2. from theme directly
  #
  # Always returns a copy: the theme's params are shared by every block of the
  # level, so a material must not change them (it would leak its scale/depth to
  # the next blocks and its color to every strip using the same theme edge).
  edge_params: (name) ->
    material = @materials.find((material) -> material.name == name)
    theme    = @assets.theme.edge_params(if material then material.edge else name)

    return theme unless theme

    edge_params       = Object.assign({}, theme)
    edge_params.color = Object.assign({}, theme.color)

    if material
      edge_params.scale = material.scale if !isNaN(material.scale) # | Override scale/depth from theme if param exists in material
      edge_params.depth = material.depth if !isNaN(material.depth) # /
      edge_params.color = material.color # Always override rgba colors

    edge_params

  # Build the geometry for a single edge polygon run.
  # Collects the surface vertices from run.start through (run.end + 1),
  # then builds a triangle strip projecting downward by theme.depth.
  build_edge_polygon: (vertices, run, theme) ->
    n     = vertices.length
    depth = theme.depth
    scale = theme.scale

    # Collect surface vertices along this edge segment (may wrap)
    surface = []
    span    = ((run.end - run.start + n) % n) + 1 # handles end of run that may be the start vertex!
    i       = run.start
    for k in [0..span]
      v = vertices[i % n]
      surface.push({ x: v.absolute_x, y: v.absolute_y })
      i = (i + 1) % n

    surface_count = surface.length

    # Cumulative arc length along the surface → U texture coordinate
    lengths = [0]
    for s in [1...surface_count]
      dx = surface[s].x - surface[s-1].x
      dy = surface[s].y - surface[s-1].y
      lengths.push(lengths[s-1] + Math.sqrt(dx * dx + dy * dy))

    # Build vertex pairs: top row (surface vertices in order),
    # then bottom row (same vertices reversed, offset by -depth)
    poly_vertices = []
    uvs           = []
    for s in [0...surface_count]
      v = surface[s]
      poly_vertices.push({ x: v.x, y: v.y })
      uvs.push(lengths[s] * scale, 0.0)
    for s in [0...surface_count]
      v = surface[surface_count - 1 - s]
      poly_vertices.push({ x: v.x, y: v.y - depth })
      uvs.push(lengths[surface_count - 1 - s] * scale, 0.99)

    # Triangle strip indices (2 triangles per segment)
    indices = []
    for s in [0...surface_count - 1]
      bot_curr = 2 * surface_count - 1 - s
      bot_next = 2 * surface_count - 2 - s
      indices.push(s, s + 1, bot_curr)
      indices.push(s + 1, bot_next, bot_curr)

    # Segments of the block covered by this edge, with their u range (for 2.5D walls)
    segments = {}
    for k in [0...surface_count - 1]
      segments[(run.start + k) % n] = [lengths[k] * scale, lengths[k + 1] * scale]

    return {
      theme:    theme
      vertices: poly_vertices
      uvs:      new Float32Array(uvs)
      indices:  new Uint32Array(indices)
      segments: segments
    }

  load_assets: ->
    for polygon in @polygons
      @assets.effects.push(polygon.theme.file)

  init: ->
    @init_graphics()

  init_graphics: ->
    for polygon in @polygons
      positions = new Float32Array(polygon.vertices.length * 2)

      for v, i in polygon.vertices
        positions[i * 2]     = v.x
        positions[i * 2 + 1] = v.y

      color = polygon.theme.color

      polygon.graphics = Render.mesh([@assets.get(polygon.theme.file)], {
        positions: positions
        uvs:       polygon.uvs
        indices:   polygon.indices
      }, {
        tint:  Render.color(color)
        alpha: color.a / 255.0
        normal_map: Constants.lighting.normal_maps
        lit:        !@level.layers.layer_for_block(@block).parallax # far layers: no visible relief, not worth the cost
        depth:      'cutout' if @hides_moto(polygon)
      })
      polygon.graphics.set_label("Edge (#{@block.graphics.label})")

      @level.layers.layer_for_block(@block).add(polygon.graphics)

  # 2.5D: edges sticking out of their block (ex. grass blades above the ground)
  # hide the moto and sprites behind them, like their block. Most edges go into
  # the block (that already hides what's behind them): no need.
  hides_moto: (polygon) ->
    return false unless @level.blocks.occluder(@block, polygon.theme.color.a / 255.0)

    # Middle of the strip under the middle of each segment of the surface
    surface_count = polygon.vertices.length / 2
    for s in [0...surface_count - 1]
      a = polygon.vertices[s]
      b = polygon.vertices[s + 1]
      return true unless @inside_block((a.x + b.x) / 2, (a.y + b.y) / 2 - polygon.theme.depth / 2)
    false

  # Point in the polygon of the block (even-odd rule)
  inside_block: (x, y) ->
    vertices = @block.vertices
    inside   = false
    j        = vertices.length - 1
    for vertex, i in vertices
      [xi, yi] = [vertex.absolute_x, vertex.absolute_y]
      [xj, yj] = [vertices[j].absolute_x, vertices[j].absolute_y]
      inside   = !inside if (yi > y) != (yj > y) && x < (xj - xi) * (y - yi) / (yj - yi) + xi
      j = i
    inside

  # Parts of the 2.5D walls covered by edges: the edge texture continues on the
  # wall, from the front (v = 0, like the surface of the edge) toward the back.
  # Not overlay edges (ex. "darken"): they tint the front face, the walls keep
  # the texture of the block (else they would be black).
  wall_parts: (pixels_per_unit) ->
    @wall_part(polygon, polygon.segments, pixels_per_unit) for polygon in @polygons when @covers_walls(polygon)

  covers_walls: (polygon) ->
    !Render.overlay(@assets.get(polygon.theme.file))

  # segments: { segment index of the block: [u0, u1] }
  wall_part: (polygon, segments, pixels_per_unit) ->
    color = polygon.theme.color
    depth = Math.abs(polygon.theme.depth) || 1

    images:      [@assets.get(polygon.theme.file)]
    segments:    segments
    v_per_pixel: 0.99 / (depth * pixels_per_unit) # the edge depth (world units) covers the texture
    v_max:       0.99
    tint:        Render.color(color)
    alpha:       color.a / 255.0

  # Surface of an edge polygon: [{ x, y, u }] (its first half of vertices)
  surface: (polygon) ->
    for s in [0...polygon.vertices.length / 2]
      { x: polygon.vertices[s].x, y: polygon.vertices[s].y, u: polygon.uvs[s * 2] }

  # only display edges present on the screen zone
  update: ->
    if !Constants.debug_physics
      block_visible = @block.graphics.is_visible()

      for polygon in @polygons
        polygon.graphics.set_visible(block_visible && @visible(polygon))

  parse_color: (xml_material, channel) ->
    value = $(xml_material).attr("color_#{channel}")
    if value? then parseInt(value) else 255 # to manage that if NaN => 255, but if 0 => 0

  visible: (polygon) ->
    if @block.position.islayer && @block.position.layerid != undefined
      parallax_layer = @level.layers.list[@block.position.layerid]
      AABB.testOverlap(polygon.aabb, parallax_layer.camera_aabb)
    else
      AABB.testOverlap(polygon.aabb, @level.camera.aabb)

  compute_aabb: (polygon) ->
    x_positions = polygon.vertices.map((v) -> v.x)
    y_positions = polygon.vertices.map((v) -> v.y)

    aabb = new AABB()
    aabb.lowerBound.set(Math.min.apply(null, x_positions), Math.min.apply(null, y_positions))
    aabb.upperBound.set(Math.max.apply(null, x_positions), Math.max.apply(null, y_positions))

    return aabb
