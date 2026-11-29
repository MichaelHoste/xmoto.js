# Three.js implementation of the rendering layer (see render.coffee).
#
# XMoto.js was first rendered with PixiJS, and the choices below reproduce its
# rendering (the reference screenshots of test/visual were made with it):
#
#  - The screen is in pixels (Y-up, origin at the bottom-left of the canvas),
#    seen by an orthographic camera (flat view) or a perspective camera (depth
#    view, see set_view). Camera and parallax layers are groups.
#  - Draw order is the order of the scene graph (painter's algorithm):
#    `sortObjects = false`, every material is "transparent" (one render list)
#    and depth test/write are disabled.
#  - No color management (colors and textures are used as-is, like PixiJS).
#  - Textures are premultiplied on upload and blended as premultiplied
#    (ONE, ONE_MINUS_SRC_ALPHA), like PixiJS. The tint is premultiplied by
#    the alpha, so `color * texture` stays premultiplied.
#  - UVs follow the PixiJS convention: v = 0 is the top of the image (flipY = false).
#  - Linear filtering, no mipmaps.

ThreeBackend =
  name: 'three'

  create_renderer: (options) ->
    THREE.ColorManagement.enabled = false

    engine = new THREE.WebGLRenderer({
      antialias:       true
      powerPreference: 'high-performance'
    })
    engine.outputColorSpace = THREE.LinearSRGBColorSpace
    engine.sortObjects      = false
    engine.setClearColor(0xFFFFFF, 1)

    new ThreeRenderer(engine, options.width, options.height)

  # One texture per image (and per wrapping mode)
  textures: new Map()

  texture: (image, repeat = false) ->
    cache = @textures.get(image)
    @textures.set(image, cache = {}) unless cache

    key = if repeat then 'repeat' else 'clamp'

    cache[key] ?= do ->
      texture = new THREE.Texture(image)
      texture.flipY            = false
      texture.premultiplyAlpha = true
      texture.generateMipmaps  = false
      texture.minFilter        = THREE.LinearFilter
      texture.magFilter        = THREE.LinearFilter
      texture.colorSpace       = THREE.NoColorSpace

      if repeat
        texture.wrapS = THREE.RepeatWrapping
        texture.wrapT = THREE.RepeatWrapping

      texture.needsUpdate = true
      texture

  # options: tint (0xRRGGBB), alpha (0..1), blend ('normal' or 'add'),
  #          vertex_colors (tint and alpha come from a premultiplied rgba "color" attribute)
  material: (texture, options = {}) ->
    material = new THREE.MeshBasicMaterial({
      map:             texture
      transparent:     true
      depthTest:       false
      depthWrite:      false
      side:            THREE.DoubleSide # mirrored sprites have reversed triangles
      forceSinglePass: true             # Three.js draws transparent double-sided objects twice (back, then front faces) otherwise
      vertexColors:    !!options.vertex_colors
    })

    material.blending      = THREE.CustomBlending
    material.blendEquation = THREE.AddEquation
    material.blendSrc      = THREE.OneFactor
    material.blendDst      = if options.blend == 'add' then THREE.OneFactor else THREE.OneMinusSrcAlphaFactor

    ThreeBackend.set_tint(material, options.tint ? 0xFFFFFF, options.alpha ? 1)
    material

  # Premultiplied tint: rgb * alpha
  set_tint: (material, tint, alpha) ->
    material.color.setHex(tint).multiplyScalar(alpha)
    material.opacity = alpha

  # Draw calls: each mesh/sprite is one draw call, while PixiJS batched
  # everything automatically. Once the level is built, consecutive nodes of a
  # group that never move and look the same (same merge key: textures and blend;
  # mesh tints are vertex colors) are merged into one mesh: blocks, edges, limits and static
  # sprites (entities). Draw order is kept: the nodes are consecutive and their
  # triangles are drawn in the same order. Visibility stays exact (see
  # ThreeMergedMesh), so merging never adds draw calls.
  #
  # The children list of each group is rebuilt in one pass (levels can have
  # thousands of meshes in one group).
  optimize: (group) ->
    children = []
    run      = []

    flush = =>
      if run.length > 1
        merged = @merge(run)
        merged.object.parent = group.object
        children.push(merged.object)  # same place in the draw order as the run
      else
        children.push(node.object) for node in run
      run = []

    for object in group.object.children
      node = object.userData.node

      if node?.merge_key
        flush() if run.length && run[0].merge_key != node.merge_key
        run.push(node)
      else
        flush()
        @optimize(node) if node instanceof ThreeGroup
        children.push(object)

    flush()
    group.object.children = children

  merge: (nodes) ->
    merged = new ThreeMergedMesh(nodes)

    for node in nodes
      node.object.parent = null
      node.object.geometry.dispose() if node instanceof ThreeMesh # (sprites share the unit quad)
      node.merged_into = merged

    merged

  # Nodes with the same key look the same
  merge_key: (textures, options) ->
    [(texture.uuid for texture in textures).join(','), options.blend || 'normal', !!options.vertex_colors].join('|')

  # Unit square (0,0)-(1,1) with PixiJS-style uvs (v = 0 at the top), shared by all sprites
  unit_quad: ->
    @_unit_quad ?= do ->
      geometry = new THREE.BufferGeometry()
      geometry.setAttribute('position', new THREE.Float32BufferAttribute([0, 0, 0,  1, 0, 0,  1, 1, 0,  0, 1, 0], 3))
      geometry.setAttribute('uv',       new THREE.Float32BufferAttribute([0, 1,     1, 1,     1, 0,     0, 0], 2))
      geometry.setIndex([0, 1, 2, 0, 2, 3])
      geometry

class ThreeRenderer

  constructor: (engine, width, height) ->
    @engine = engine
    @canvas = engine.domElement
    @gl     = engine.getContext()

    @scene       = new THREE.Scene()
    @camera      = new THREE.OrthographicCamera(0, width, height, 0, -1000, 1000) # flat view
    @perspective = new THREE.PerspectiveCamera()                                 # depth view
    @view        = null

    @resize(width, height)

  resize: (width, height) ->
    @engine.setSize(width, height, false) # canvas size only, CSS is managed by the page

    @width  = width
    @height = height

    @camera.right = width
    @camera.top   = height
    @camera.updateProjectionMatrix()

  # null = flat (orthographic) view, or { fov, yaw, pitch, roll } (degrees)
  # and optional x, y (pixels): offset of the camera and its target (shake)
  set_view: (view) ->
    @view = view

  # The perspective camera looks at the center of the screen plane (z = 0) from
  # the distance where this plane fills the view exactly like the flat view,
  # then orbits around that center (yaw, pitch) and turns around its axis (roll).
  update_perspective: ->
    camera   = @perspective
    view     = @view
    radians  = Math.PI / 180
    distance = (@height / 2) / Math.tan(view.fov / 2 * radians)
    aspect   = @width / @height

    # Depth test is disabled (draw order = scene order), so a huge far plane costs
    # nothing and keeps the farthest layers (sky) visible with oblique views.
    if camera.fov != view.fov || camera.aspect != aspect || camera.far != distance * 1000
      camera.fov    = view.fov
      camera.aspect = aspect
      camera.near   = distance * 0.01
      camera.far    = distance * 1000
      camera.updateProjectionMatrix()

    target = new THREE.Vector3(@width / 2 + (view.x || 0), @height / 2 + (view.y || 0), 0)
    offset = new THREE.Vector3(0, 0, distance).applyEuler(new THREE.Euler(-view.pitch * radians, view.yaw * radians, 0, 'YXZ'))

    camera.position.copy(target).add(offset)
    camera.up.set(0, 1, 0)
    camera.lookAt(target)
    camera.rotateZ(view.roll * radians)
    camera

  destroy: ->
    @scene.traverse((object) ->
      object.geometry?.dispose() unless object.geometry == ThreeBackend._unit_quad
      object.material?.dispose()
    )
    texture.dispose() for texture in Object.values(cache) for cache from ThreeBackend.textures.values()
    @engine.dispose()
    @engine.forceContextLoss()

  render: (stage) ->
    if stage.object.parent != @scene
      @scene.clear()
      @scene.add(stage.object)

    @engine.render(@scene, if @view then @update_perspective() else @camera)

class ThreeNode

  set_position: (x, y) ->
    @object.position.x = x
    @object.position.y = y

  set_rotation: (angle) ->
    @object.rotation.z = angle

  # Distance from the screen plane in pixels (positive = toward the camera)
  set_depth: (z) ->
    @object.position.z = z

  # When the node is merged (see ThreeBackend.optimize), its object is no longer
  # drawn but keeps its logical visibility, forwarded to the merged mesh.
  set_visible: (visible) ->
    return if visible == @object.visible
    @object.visible = visible
    @merged_into?.set_member_visible(this, visible)

  is_visible: ->
    @object.visible

  set_label: (label) ->
    @label       = label
    @object.name = label

class ThreeGroup extends ThreeNode

  constructor: (label) ->
    super()
    @object = new THREE.Group()
    @object.userData.node = this
    @set_label(label)

  add: (child) ->
    @object.add(child.object)

  add_at: (child, index) ->
    @object.add(child.object)
    children = @object.children
    children.splice(children.indexOf(child.object), 1)
    children.splice(index, 0, child.object)

  remove: (child) ->
    @object.remove(child.object)

  set_scale: (x, y) ->
    @object.scale.set(x, y, 1)

class ThreeSprite extends ThreeNode

  # The group is placed on the anchor (position, rotation, mirror) and the
  # quad inside is offset by the anchor and scaled to the sprite size.
  #
  # options.static: the sprite never moves once the level is built (entities),
  # so it can be merged with similar sprites (see ThreeBackend.optimize)
  constructor: (images, options) ->
    super()
    @textures = (ThreeBackend.texture(image) for image in images)
    @frame    = 0
    @anchor_x = options.anchor_x ? 0.5
    @anchor_y = options.anchor_y ? 0.5

    @material = ThreeBackend.material(@textures[0], { blend: options.blend })
    @quad     = new THREE.Mesh(ThreeBackend.unit_quad(), @material)

    @object = new THREE.Group()
    @object.add(@quad)
    @object.userData.node = this

    @merge_key = ThreeBackend.merge_key(@textures, { blend: options.blend }) if options.static

    @set_size(options.width ? images[0].width, options.height ? images[0].height)

  set_size: (width, height) ->
    @quad.scale.set(width, height, 1)
    @quad.position.set(-@anchor_x * width, -@anchor_y * height, 0)

  # 1 = normal, -1 = horizontally mirrored
  set_mirror: (mirror) ->
    @object.scale.x = mirror

  set_frame: (frame) ->
    if frame != @frame
      @frame        = frame
      @material.map = @textures[frame]
      @merged_into?.set_frame(frame)

  # Quad corners in the coordinates of the parent group
  merge_data: ->
    @object.updateMatrix()
    @quad.updateMatrix()
    matrix = @object.matrix.clone().multiply(@quad.matrix)

    geometry  = ThreeBackend.unit_quad()
    positions = new Float32Array(geometry.attributes.position.array)
    point     = new THREE.Vector3()

    for i in [0...4]
      point.fromArray(positions, i * 3).applyMatrix4(matrix)
      point.toArray(positions, i * 3)

    { positions: positions, uvs: geometry.attributes.uv.array, indices: geometry.index.array }

class ThreeMesh extends ThreeNode

  constructor: (images, geometry, options) ->
    super()
    @textures = (ThreeBackend.texture(image, true) for image in images)
    @frame    = 0

    count     = geometry.positions.length / 2
    positions = new Float32Array(count * 3)
    for i in [0...count]
      positions[i * 3]     = geometry.positions[i * 2]
      positions[i * 3 + 1] = geometry.positions[i * 2 + 1]

    # Tint and alpha are vertex colors (premultiplied rgba), so that meshes with
    # the same texture but different tints can be merged
    alpha  = options.alpha ? 1
    tint   = new THREE.Color(options.tint ? 0xFFFFFF).multiplyScalar(alpha)
    colors = new Float32Array(count * 4)
    for i in [0...count]
      colors[i * 4]     = tint.r
      colors[i * 4 + 1] = tint.g
      colors[i * 4 + 2] = tint.b
      colors[i * 4 + 3] = alpha

    buffer = new THREE.BufferGeometry()
    buffer.setAttribute('position', new THREE.BufferAttribute(positions, 3))
    buffer.setAttribute('uv',       new THREE.BufferAttribute(new Float32Array(geometry.uvs), 2))
    buffer.setAttribute('color',    new THREE.BufferAttribute(colors, 4))
    buffer.setIndex(new THREE.BufferAttribute(new Uint32Array(geometry.indices), 1))

    @material = ThreeBackend.material(@textures[0], { blend: options.blend, vertex_colors: true })
    @object   = new THREE.Mesh(buffer, @material)
    @object.userData.node = this

    # Meshes never move: they can always be merged (see ThreeBackend.optimize)
    @merge_key = ThreeBackend.merge_key(@textures, { blend: options.blend, vertex_colors: true })

  set_frame: (frame) ->
    if frame != @frame
      @frame        = frame
      @material.map = @textures[frame]
      @merged_into?.set_frame(frame)

  merge_data: ->
    geometry = @object.geometry
    { positions: geometry.attributes.position.array, uvs: geometry.attributes.uv.array, colors: geometry.attributes.color.array, indices: geometry.index.array }

# One mesh made of several sprites/meshes with the same merge key, consecutive
# in draw order. The merged nodes stay usable by the game but are no longer
# drawn: their animation frame and visibility changes are forwarded here.
#
# Visibility is exact: a hidden member (culled, or a picked strawberry) has its
# vertices collapsed into one point (zero-area triangles, nothing is drawn) and
# only that part of the buffer is uploaded again. The merged mesh itself is
# hidden when all its members are.
class ThreeMergedMesh extends ThreeNode

  constructor: (members) ->
    super()
    @textures = members[0].textures
    @frame    = members[0].frame
    @material = members[0].material

    datas    = (member.merge_data() for member in members)
    vertices = 0
    indices  = 0
    for data in datas
      vertices += data.positions.length / 3
      indices  += data.indices.length

    positions = new Float32Array(vertices * 3)
    uvs       = new Float32Array(vertices * 2)
    colors    = new Float32Array(vertices * 4) if datas[0].colors
    index     = new Uint32Array(indices)
    @ranges   = new Map() # member => { start, count } (vertices)

    vertex_offset = 0
    index_offset  = 0
    for data, i in datas
      count = data.positions.length / 3

      positions.set(data.positions, vertex_offset * 3)
      uvs.set(data.uvs, vertex_offset * 2)
      colors.set(data.colors, vertex_offset * 4) if colors
      index[index_offset + j] = data.indices[j] + vertex_offset for j in [0...data.indices.length]

      @ranges.set(members[i], { start: vertex_offset, count: count })
      vertex_offset += count
      index_offset  += data.indices.length

    @original  = new Float32Array(positions) # to restore hidden members
    @positions = new THREE.BufferAttribute(positions, 3)

    buffer = new THREE.BufferGeometry()
    buffer.setAttribute('position', @positions)
    buffer.setAttribute('uv',       new THREE.BufferAttribute(uvs, 2))
    buffer.setAttribute('color',    new THREE.BufferAttribute(colors, 4)) if colors
    buffer.setIndex(new THREE.BufferAttribute(index, 1))
    buffer.computeBoundingSphere() # with every member visible (collapsed ones stay inside)

    @object = new THREE.Mesh(buffer, @material)
    @object.userData.node = this
    @set_label("merged (#{members.length})")

    @visible_members = members.length
    for member in members when !member.object.visible
      @set_member_visible(member, false)

  set_member_visible: (member, visible) ->
    range = @ranges.get(member)
    array = @positions.array
    start = range.start * 3
    end   = (range.start + range.count) * 3

    if visible
      array.set(@original.subarray(start, end), start)
    else
      for i in [start...end] by 3
        array[i]     = array[start]
        array[i + 1] = array[start + 1]
        array[i + 2] = array[start + 2]

    @positions.addUpdateRange(start, end - start)
    @positions.needsUpdate = true

    @visible_members += if visible then 1 else -1
    @object.visible   = @visible_members > 0

  set_frame: (frame) ->
    if frame != @frame
      @frame        = frame
      @material.map = @textures[frame]

class ThreeTiling extends ThreeNode

  # Screen-sized quad whose uvs are computed like a PixiJS TilingSprite:
  # tiles start at the top-left corner, shifted by the tile offset.
  constructor: (images, width, height, options) ->
    super()
    @textures    = (ThreeBackend.texture(image, true) for image in images)
    @frame       = 0
    @tile_scale  = 1
    @tile_offset = { x: 0, y: 0 }

    @positions = new THREE.Float32BufferAttribute(new Float32Array(12), 3)
    @uvs       = new THREE.Float32BufferAttribute(new Float32Array(8),  2)

    buffer = new THREE.BufferGeometry()
    buffer.setAttribute('position', @positions)
    buffer.setAttribute('uv',       @uvs)
    buffer.setIndex([0, 1, 2, 0, 2, 3])

    @material = ThreeBackend.material(@textures[0], { tint: options.tint, blend: options.blend })
    @object   = new THREE.Mesh(buffer, @material)
    @object.frustumCulled = false

    @set_size(width, height)

  set_size: (width, height) ->
    return if width == @width && height == @height

    @width  = width
    @height = height

    # bottom-left, bottom-right, top-right, top-left
    @positions.array.set([0, 0, 0,  width, 0, 0,  width, height, 0,  0, height, 0])
    @positions.needsUpdate = true
    @update_uvs()

  # Size (in pixels) of one texture tile = texture size * scale
  set_tile_scale: (scale) ->
    @tile_scale = scale
    @update_uvs()

  # Offset (in pixels) of the tiles from the top-left corner (positive y = up)
  set_tile_offset: (x, y) ->
    return if x == @tile_offset.x && y == @tile_offset.y

    @tile_offset.x = x
    @tile_offset.y = y
    @update_uvs()

  set_frame: (frame) ->
    if frame != @frame
      @frame        = frame
      @material.map = @textures[frame]
      @update_uvs()

  update_uvs: ->
    return unless @width

    image  = @textures[@frame].image
    tile_w = image.width  * @tile_scale
    tile_h = image.height * @tile_scale

    # Pixels from the top-left corner (Y-down) => uvs
    left   = (0       - @tile_offset.x) / tile_w
    right  = (@width  - @tile_offset.x) / tile_w
    top    = (0       + @tile_offset.y) / tile_h
    bottom = (@height + @tile_offset.y) / tile_h

    @uvs.array.set([left, bottom,  right, bottom,  right, top,  left, top])
    @uvs.needsUpdate = true

class ThreeLines extends ThreeNode

  # Debug rectangles, rebuilt on each frame (clear, rect..., stroke/fill).
  # Lines are always 1px wide (WebGL limitation).
  constructor: (label) ->
    super()
    @object = new THREE.Group()
    @rects  = []
    @alpha  = 1
    @set_label(label)

  clear: ->
    for child in @object.children.slice()
      @object.remove(child)
      child.geometry.dispose()
      child.material.dispose()
    @rects = []

  # (x, y) is the bottom-left corner
  rect: (x, y, width, height) ->
    @rects.push([x, y, x + width, y + height])

  fill: (color, alpha = 1) ->
    positions = []
    for [x0, y0, x1, y1] in @rects
      positions.push(x0, y0, 0,  x1, y0, 0,  x1, y1, 0,  x0, y0, 0,  x1, y1, 0,  x0, y1, 0)

    @add_object(THREE.Mesh, positions, color, alpha)

  # options: color, alpha (width and pixel_line are ignored: always 1px)
  stroke: (options) ->
    positions = []
    for [x0, y0, x1, y1] in @rects
      positions.push(x0, y0, 0,  x1, y0, 0,   x1, y0, 0,  x1, y1, 0,
                     x1, y1, 0,  x0, y1, 0,   x0, y1, 0,  x0, y0, 0)

    @add_object(THREE.LineSegments, positions, options.color, options.alpha ? 1)

  set_alpha: (alpha) ->
    @alpha = alpha

  add_object: (type, positions, color, alpha) ->
    geometry = new THREE.BufferGeometry()
    geometry.setAttribute('position', new THREE.Float32BufferAttribute(positions, 3))

    options  = { color: color, transparent: true, opacity: alpha * @alpha, depthTest: false, depthWrite: false, side: THREE.DoubleSide, forceSinglePass: true }
    material = if type == THREE.Mesh then new THREE.MeshBasicMaterial(options) else new THREE.LineBasicMaterial(options)

    object = new type(geometry, material)
    object.frustumCulled = false
    @object.add(object)

ThreeBackend.Group  = ThreeGroup
ThreeBackend.Sprite = ThreeSprite
ThreeBackend.Mesh   = ThreeMesh
ThreeBackend.Tiling = ThreeTiling
ThreeBackend.Lines  = ThreeLines
