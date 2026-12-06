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

    # Lit materials (see LIGHTING below) are chosen when the level is built
    ThreeBackend.lit = !!options.lit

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

  # Main color of an image: average of its visible pixels, weighted by their
  # alpha ({ r, g, b } 0..1). Cached per image.
  average_colors: new Map()

  average_color: (image) ->
    cached = @average_colors.get(image)
    return cached if cached

    canvas = document.createElement('canvas')
    canvas.width  = 16
    canvas.height = 16
    context = canvas.getContext('2d', { willReadFrequently: true })
    context.drawImage(image, 0, 0, 16, 16)
    pixels = context.getImageData(0, 0, 16, 16).data

    sum = { r: 0, g: 0, b: 0, a: 0 }
    for i in [0...pixels.length] by 4
      a = pixels[i + 3]
      sum.r += pixels[i]     * a
      sum.g += pixels[i + 1] * a
      sum.b += pixels[i + 2] * a
      sum.a += a

    color = if sum.a > 0 then { r: sum.r / sum.a / 255, g: sum.g / sum.a / 255, b: sum.b / sum.a / 255 } else { r: 0.5, g: 0.5, b: 0.5 }
    @average_colors.set(image, color)
    color

  # Overlay image: its visible pixels are mostly semi-transparent (ex. the
  # "darken", "lighten" or "Glow" edges, gradients tinting what's under them),
  # unlike images of things (grass, rocks, bricks: 78-100% of their visible
  # pixels are opaque, 0-31% for overlays). Cached per image.
  overlays: new Map()

  overlay: (image) ->
    cached = @overlays.get(image)
    return cached if cached?

    canvas = document.createElement('canvas')
    canvas.width  = 32
    canvas.height = 32
    context = canvas.getContext('2d', { willReadFrequently: true })
    context.drawImage(image, 0, 0, 32, 32)
    pixels = context.getImageData(0, 0, 32, 32).data

    visible = 0
    opaque  = 0
    for i in [3...pixels.length] by 4
      visible += 1 if pixels[i] > 10
      opaque  += 1 if pixels[i] > 200

    overlay = visible > 0 && opaque / visible < 0.5
    @overlays.set(image, overlay)
    overlay

  # Colors of the visible pixels of an image, on a 16x16 grid ([{ r, g, b } 0..1]).
  # Cached per image.
  palettes: new Map()

  palette: (image) ->
    cached = @palettes.get(image)
    return cached if cached

    canvas = document.createElement('canvas')
    canvas.width  = 16
    canvas.height = 16
    context = canvas.getContext('2d', { willReadFrequently: true })
    context.drawImage(image, 0, 0, 16, 16)
    pixels = context.getImageData(0, 0, 16, 16).data

    colors = for i in [0...pixels.length] by 4 when pixels[i + 3] > 200
      { r: pixels[i] / 255, g: pixels[i + 1] / 255, b: pixels[i + 2] / 255 }
    colors = [@average_color(image)] if colors.length == 0
    @palettes.set(image, colors)
    colors

  # Opaque copy of an image: transparent pixels take its main color (average of
  # its visible pixels, weighted by their alpha), semi-transparent ones are
  # blended over it. The image itself when it has no transparency. Cached per image.
  opaque_images: new Map()

  opaque: (image) ->
    cached = @opaque_images.get(image)
    return cached if cached

    width  = image.width
    height = image.height
    canvas = document.createElement('canvas')
    canvas.width  = width
    canvas.height = height
    context = canvas.getContext('2d', { willReadFrequently: true })
    context.drawImage(image, 0, 0)
    pixels = context.getImageData(0, 0, width, height).data

    sum = { r: 0, g: 0, b: 0, a: 0 }
    transparent = false
    for i in [0...pixels.length] by 4
      a = pixels[i + 3]
      transparent ||= a < 255
      sum.r += pixels[i]     * a
      sum.g += pixels[i + 1] * a
      sum.b += pixels[i + 2] * a
      sum.a += a

    result = image
    if transparent && sum.a > 0
      color = [sum.r / sum.a, sum.g / sum.a, sum.b / sum.a].map(Math.round).join(', ')
      context.globalCompositeOperation = 'destination-over' # behind the image
      context.fillStyle = "rgb(#{color})"
      context.fillRect(0, 0, width, height)
      result = canvas

    @opaque_images.set(image, result)
    result

  # options: tint (0xRRGGBB), alpha (0..1), blend ('normal' or 'add'),
  #          vertex_colors (tint and alpha come from a premultiplied rgba "color" attribute),
  #          unlit (never lit nor fogged: sky), lit (false: not lit but fogged),
  #          normal_map (texture, lit materials only),
  #          depth (occlusion of 2.5D blocks, see DEPTH_MODES)
  material: (texture, options = {}) ->
    lit = ThreeBackend.lit && !options.unlit && options.lit != false

    parameters =
      map:             texture
      transparent:     true
      depthTest:       false
      depthWrite:      false
      side:            THREE.DoubleSide # mirrored sprites have reversed triangles
      forceSinglePass: true             # Three.js draws transparent double-sided objects twice (back, then front faces) otherwise
      vertexColors:    !!options.vertex_colors
      fog:             !options.unlit

    if lit && options.normal_map
      parameters.normalMap   = options.normal_map
      parameters.normalScale = new THREE.Vector2(options.normal_scale ? 1, options.normal_scale ? 1)

    material = if lit then new THREE.MeshLambertMaterial(parameters) else new THREE.MeshBasicMaterial(parameters)

    material.blending      = THREE.CustomBlending
    material.blendEquation = THREE.AddEquation
    material.blendSrc      = THREE.OneFactor
    material.blendDst      = if options.blend == 'add' then THREE.OneFactor else THREE.OneMinusSrcAlphaFactor

    ThreeBackend.premultiplied_fog(material, options.blend == 'add') if material.fog

    ThreeBackend.set_tint(material, options.tint ? 0xFFFFFF, options.alpha ? 1)
    Object.assign(material, @DEPTH_MODES[options.depth]) if options.depth
    material

  # Draw order is the scene order (no depth test), except for the occlusion of
  # what stands inside 2.5D blocks (moto, sprites), hidden by the blocks in
  # front of it when the camera turns:
  #  - 'front': front faces of the blocks, always drawn (draw order) and
  #             writing their depth
  #  - 'wall':  side walls, drawn before the front faces: hidden by nearer
  #             walls and writing their depth
  #  - 'test':  hidden by what was written before (doesn't write)
  #  - 'cutout': drawn as usual, then its depth is written where it's mostly
  #             opaque (see cutout): edges (grass blades)
  DEPTH_MODES:
    front: { depthTest: true, depthWrite: true,  depthFunc: THREE.AlwaysDepth }
    wall:  { depthTest: true, depthWrite: true,  depthFunc: THREE.LessEqualDepth }
    test:  { depthTest: true, depthWrite: false, depthFunc: THREE.LessEqualDepth }

  # Depth-only copy of a mesh (child drawn right after it, same geometry): writes
  # the depth of its pixels that are opaque enough and draws nothing, so that
  # the mesh hides what's behind it without changing its look (an alpha test on
  # the mesh itself would cut its soft borders). Returns its material.
  CUTOUT_ALPHA: 0.5

  cutout: (object, texture) ->
    material = new THREE.MeshBasicMaterial(
      map:             texture
      alphaTest:       @CUTOUT_ALPHA
      colorWrite:      false
      transparent:     true # keeps its place in the draw order
      side:            THREE.DoubleSide
      forceSinglePass: true
      fog:             false
    )
    Object.assign(material, @DEPTH_MODES.front)

    mesh = new THREE.Mesh(object.geometry, material)
    mesh.name = 'depth cutout'
    object.add(mesh)
    material

  # LIGHTING
  #
  # With `lit` materials (Lambert), the scene is lit by an ambient light and a
  # "sun" (directional light). Their intensities are set so that a flat surface
  # (normal toward the camera) gets exactly the light of the unlit rendering:
  # ambient + sun * cos(sun angle) = 1. Normal maps and other lights (headlight)
  # then add relief and light on top of it.
  #
  # Three.js lights are physically based: a Lambert surface reflects
  # color * intensity / PI, so intensities are multiplied by PI.

  # Fog toward the fog color (atmospheric perspective), for premultiplied colors:
  # the fog color is multiplied by the alpha (and additive materials fade out).
  # The amount of fog is limited by `fog_max`, shared by all materials.
  fog_max: { value: 0 }

  premultiplied_fog: (material, additive) ->
    material.onBeforeCompile = (shader) ->
      shader.uniforms.fogMax = ThreeBackend.fog_max
      shader.fragmentShader  = shader.fragmentShader
        .replace('#include <fog_pars_fragment>', '#include <fog_pars_fragment>\nuniform float fogMax;')
        .replace('#include <fog_fragment>', '''
          #ifdef USE_FOG
            float fogFactor = smoothstep( fogNear, fogFar, vFogDepth ) * fogMax;
            #ifdef ADDITIVE_BLENDING
              gl_FragColor.rgb *= 1.0 - fogFactor;
            #else
              gl_FragColor.rgb = mix( gl_FragColor.rgb, fogColor * gl_FragColor.a, fogFactor );
            #endif
          #endif
        ''')
    material.defines = { ADDITIVE_BLENDING: '' } if additive

  # Normal map (tangent space) generated from an image: its brightness, stretched
  # to the full 0..1 range (dark and bright textures get the same relief), is used
  # as a height map. Cached per image. Texture rows go down while v goes up in the
  # world (PixiJS convention, flipY = false): Three.js builds the tangent frame
  # from the uvs, so the green channel follows the image rows.
  NORMAL_MAP_STRENGTH: 2.5
  normal_maps: new Map()

  normal_map: (image) ->
    cached = @normal_maps.get(image)
    return cached if cached

    width  = image.width
    height = image.height
    canvas = document.createElement('canvas')
    canvas.width  = width
    canvas.height = height
    context = canvas.getContext('2d', { willReadFrequently: true })
    context.drawImage(image, 0, 0)
    pixels = context.getImageData(0, 0, width, height).data

    heights = new Float32Array(width * height)
    lowest  = Infinity
    highest = -Infinity
    for i in [0...width * height]
      heights[i] = (0.299 * pixels[i * 4] + 0.587 * pixels[i * 4 + 1] + 0.114 * pixels[i * 4 + 2]) / 255 * pixels[i * 4 + 3] / 255
      lowest     = Math.min(lowest,  heights[i])
      highest    = Math.max(highest, heights[i])

    range = Math.max(highest - lowest, 0.01)
    heights[i] = (heights[i] - lowest) / range for i in [0...width * height]

    data     = new Uint8Array(width * height * 4)
    strength = @NORMAL_MAP_STRENGTH
    for y in [0...height]
      up   = ((y - 1 + height) % height) * width # textures repeat: wrap around
      down = ((y + 1) % height) * width
      row  = y * width
      for x in [0...width]
        left  = (x - 1 + width) % width
        right = (x + 1) % width
        nx = -(heights[row + right] - heights[row + left]) * strength
        ny = -(heights[down + x]    - heights[up + x])     * strength
        length = Math.sqrt(nx * nx + ny * ny + 1)

        i = (row + x) * 4
        data[i]     = (nx / length * 0.5 + 0.5) * 255
        data[i + 1] = (ny / length * 0.5 + 0.5) * 255
        data[i + 2] = (1  / length * 0.5 + 0.5) * 255
        data[i + 3] = 255

    texture = new THREE.DataTexture(data, width, height)
    texture.wrapS           = THREE.RepeatWrapping
    texture.wrapT           = THREE.RepeatWrapping
    texture.minFilter       = THREE.LinearFilter
    texture.magFilter       = THREE.LinearFilter
    texture.generateMipmaps = false
    texture.colorSpace      = THREE.NoColorSpace
    texture.needsUpdate     = true

    @normal_maps.set(image, texture)
    texture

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
      node.object.geometry.dispose() unless node instanceof ThreeSprite # (sprites share the unit quad)
      node.merged_into = merged

    merged

  # Nodes with the same key look the same
  merge_key: (textures, options) ->
    [(texture.uuid for texture in textures).join(','), options.blend || 'normal', !!options.vertex_colors, options.normal_map?.uuid, options.depth].join('|')

  # Every surface is flat and faces the camera: normal (0, 0, 1) for lit
  # materials. Triangles must face the camera too (counter-clockwise), else
  # double-sided lit materials flip their normal.
  normals: (count) ->
    normals = new Float32Array(count * 3)
    normals[i * 3 + 2] = 1 for i in [0...count]
    new THREE.BufferAttribute(normals, 3)

  # Indices with every triangle counter-clockwise (positions: x, y, z per vertex)
  counter_clockwise: (positions, indices) ->
    for i in [0...indices.length] by 3
      a = indices[i] * 3
      b = indices[i + 1] * 3
      c = indices[i + 2] * 3
      area = (positions[b] - positions[a]) * (positions[c + 1] - positions[a + 1]) - (positions[c] - positions[a]) * (positions[b + 1] - positions[a + 1])
      if area < 0
        [indices[i + 1], indices[i + 2]] = [indices[i + 2], indices[i + 1]]
    indices

  # Unit square (0,0)-(1,1) with PixiJS-style uvs (v = 0 at the top), shared by all sprites
  unit_quad: ->
    @_unit_quad ?= do ->
      geometry = new THREE.BufferGeometry()
      geometry.setAttribute('position', new THREE.Float32BufferAttribute([0, 0, 0,  1, 0, 0,  1, 1, 0,  0, 1, 0], 3))
      geometry.setAttribute('uv',       new THREE.Float32BufferAttribute([0, 1,     1, 1,     1, 0,     0, 0], 2))
      geometry.setAttribute('normal',   ThreeBackend.normals(4))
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

    @hud = new THREE.Scene() # drawn last, over everything, in screen pixels (see add_hud)

    @ambient = new THREE.AmbientLight(0xFFFFFF, Math.PI)
    @sun     = new THREE.DirectionalLight(0xFFFFFF, 0)
    @scene.add(@ambient, @sun) # (only used by lit materials)

    @resize(width, height)

  resize: (width, height) ->
    @engine.setSize(width, height, false) # canvas size only, CSS is managed by the page

    @width  = width
    @height = height

    @camera.right = width
    @camera.top   = height
    @camera.updateProjectionMatrix()

  # lighting: { ambient, sun, sun_direction: { x, y, z }, fog: null or { color, near, far, max } }
  #   ambient + sun * sun_direction.z (normalized) should be 1 for a flat surface
  #   to look like the unlit rendering. Fog distances are from the camera, in pixels.
  set_lighting: (lighting) ->
    @ambient.intensity = lighting.ambient * Math.PI
    @sun.intensity     = lighting.sun * Math.PI
    @sun.position.set(lighting.sun_direction.x, lighting.sun_direction.y, lighting.sun_direction.z).normalize()

    fog = lighting.fog
    if fog && fog.max > 0
      @scene.fog ?= new THREE.Fog(fog.color, fog.near, fog.far)
      @scene.fog.color.setHex(fog.color)
      @scene.fog.near = fog.near
      @scene.fog.far  = fog.far
      ThreeBackend.fog_max.value = fog.max
    else
      ThreeBackend.fog_max.value = 0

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

    # Depth test is disabled (draw order = scene order, except in 2.5D blocks,
    # see DEPTH_MODES), so a huge far plane costs nothing and keeps the farthest
    # layers (sky) visible with oblique views.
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
    @hud.traverse((object) ->
      object.geometry?.dispose()
      object.material?.dispose()
    )
    @scene.traverse((object) ->
      object.geometry?.dispose() unless object.geometry == ThreeBackend._unit_quad
      object.material?.dispose()
    )
    texture.dispose() for texture in Object.values(cache) for cache from ThreeBackend.textures.values()
    @engine.dispose()
    @engine.forceContextLoss()

  render: (stage) ->
    if stage.object.parent != @scene
      @scene.remove(@stage) if @stage # (keeps the lights)
      @stage = stage.object
      @scene.add(@stage)

    camera = if @view then @update_perspective() else @camera

    if @focus?.ready()
      @focus.render(@scene, camera, @width, @height)
    else
      @engine.render(@scene, camera)

    @vignette.render(@engine, @width / @height) if @vignette
    @render_culling_debug() if @cull?.shrink < 1
    @render_hud() if @hud.children.length

  # HUD: nodes drawn over everything (after the effects: not blurred), in
  # screen pixels from the bottom-left corner of the canvas (ex. texts)
  add_hud: (node) ->
    @hud.add(node.object)

  render_hud: ->
    auto_clear = @engine.autoClear
    @engine.autoClear = false
    @engine.render(@hud, @camera)
    @engine.autoClear = auto_clear

  # CULLING: what the camera of this frame sees, its view volume (frustum).
  # Called once per frame, after the camera has placed the layers and before
  # the elements are updated. shrink < 1 (debugging): only that share of the
  # screen, around its middle, counts as seen.
  begin_culling: (shrink = 1) ->
    @cull ?= { frustum: new THREE.Frustum(), matrix: new THREE.Matrix4(), box: new THREE.Box3(), point: new THREE.Vector3(), frame: 0 }
    camera = if @view then @update_perspective() else @camera
    camera.updateMatrixWorld()
    @cull.frame += 1
    @cull.shrink = shrink
    @cull.matrix.makeScale(1 / shrink, 1 / shrink, 1).multiply(camera.projectionMatrix).multiply(camera.matrixWorldInverse)
    @cull.frustum.setFromProjectionMatrix(@cull.matrix)

  # Does the camera see the box `aabb` (units, in the space of `group`), from
  # depth z0 to z1 (pixels, relative to the group)?
  sees: (group, aabb, z0 = 0, z1 = 0) ->
    return true unless @cull
    object = group.object
    unless object.cull_frame == @cull.frame # (its place on screen, once per frame)
      object.updateWorldMatrix(true, false)
      object.cull_frame = @cull.frame

    box   = @cull.box.makeEmpty()
    point = @cull.point
    for x in [aabb.lowerBound.x, aabb.upperBound.x]
      for y in [aabb.lowerBound.y, aabb.upperBound.y]
        for z in [z0, z1]
          box.expandByPoint(point.set(x, y, z).applyMatrix4(object.matrixWorld))
    @cull.frustum.intersectsBox(box)

  # Debugging: the share of the screen that counts as seen, greyed
  render_culling_debug: ->
    unless @cull.overlay
      material = new THREE.MeshBasicMaterial({ color: 0x333333, transparent: true, opacity: 0.2, depthTest: false, depthWrite: false })
      @cull.overlay = { scene: new THREE.Scene(), camera: new THREE.OrthographicCamera(-1, 1, 1, -1, 0, 1), quad: new THREE.Mesh(new THREE.PlaneGeometry(2, 2), material) }
      @cull.overlay.quad.frustumCulled = false
      @cull.overlay.scene.add(@cull.overlay.quad)
    @cull.overlay.quad.scale.set(@cull.shrink, @cull.shrink, 1)
    auto_clear = @engine.autoClear
    @engine.autoClear = false
    @engine.render(@cull.overlay.scene, @cull.overlay.camera)
    @engine.autoClear = auto_clear

  # Nodes of the stage drawn softly blurred, like a camera focused on the moto:
  # [{ node, blur (spread, in pixels) }], see ThreeFocus
  set_focus: (blurred) ->
    @focus ?= new ThreeFocus(@engine) if blurred.length
    @focus?.blurred = new Map([entry.node.object, entry.blur] for entry in blurred when entry.blur > 0)

  # Corners of the image darkened (0 = off), see ThreeVignette
  set_vignette: (strength) ->
    if strength > 0
      @vignette ?= new ThreeVignette()
      @vignette.strength = strength
    else
      @vignette = null # (no pass at all)

# Vignette: a full-screen pass multiplied over the image, 1 in the middle and
# darker toward the corners (smoothly, from half the way to the corners)
class ThreeVignette

  constructor: ->
    @strength = 0
    @material = new THREE.ShaderMaterial(
      uniforms:
        strength: { value: 0 }
        aspect:   { value: 1 }
      vertexShader: '''
        varying vec2 vPosition;
        void main() { vPosition = position.xy; gl_Position = vec4(position.xy, 0.0, 1.0); }
      '''
      fragmentShader: '''
        uniform float strength;
        uniform float aspect;
        varying vec2 vPosition;
        void main() {
          vec2  p = vPosition * vec2(aspect, 1.0);
          float d = length(p) / length(vec2(aspect, 1.0)); // 0 in the middle, 1 in the corners
          gl_FragColor = vec4(vec3(1.0 - strength * smoothstep(0.5, 1.0, d)), 1.0);
        }
      '''
      depthTest:     false
      depthWrite:    false
      transparent:   true
      blending:      THREE.CustomBlending
      blendEquation: THREE.AddEquation
      blendSrc:      THREE.DstColorFactor # image x vignette
      blendDst:      THREE.ZeroFactor
    )
    quad = new THREE.Mesh(new THREE.PlaneGeometry(2, 2), @material)
    quad.frustumCulled = false
    @scene  = new THREE.Scene()
    @scene.add(quad)
    @camera = new THREE.OrthographicCamera(-1, 1, 1, -1, 0, 1)

  render: (engine, aspect) ->
    return unless @strength > 0
    @material.uniforms.strength.value = @strength
    @material.uniforms.aspect.value   = aspect
    auto_clear = engine.autoClear
    engine.autoClear = false
    engine.render(@scene, @camera)
    engine.autoClear = auto_clear

# Depth of field: the children of the stage are drawn in their order, in runs
# of the same blur. A sharp run is drawn directly; a blurred one is drawn alone
# in a transparent image (full size, antialiased like the screen), blurred (one
# separable Gaussian pass, on premultiplied colors), and laid over what's
# already drawn.
class ThreeFocus

  VERTEX = '''
    varying vec2 vUv;
    void main() { vUv = uv; gl_Position = vec4(position.xy, 0.0, 1.0); }
  '''

  BLUR = '''
    uniform sampler2D map;
    uniform vec2 step;
    varying vec2 vUv;
    void main() {
      vec4 sum = texture2D(map, vUv) * 0.227027;
      sum += (texture2D(map, vUv + step * 1.3846) + texture2D(map, vUv - step * 1.3846)) * 0.316216;
      sum += (texture2D(map, vUv + step * 3.2308) + texture2D(map, vUv - step * 3.2308)) * 0.070270;
      gl_FragColor = sum;
    }
  '''

  COPY = '''
    uniform sampler2D map;
    varying vec2 vUv;
    void main() { gl_FragColor = texture2D(map, vUv); }
  '''

  constructor: (engine) ->
    @engine  = engine
    @blurred = new Map() # object => blur
    @scene_target = new THREE.WebGLRenderTarget(1, 1, { depthBuffer: false, samples: 4 }) # (antialiased)
    @targets      = (new THREE.WebGLRenderTarget(1, 1, { depthBuffer: false }) for i in [0, 1])

    @quad_scene  = new THREE.Scene()
    @quad_camera = new THREE.OrthographicCamera(-1, 1, 1, -1, 0, 1)
    @quad        = new THREE.Mesh(new THREE.PlaneGeometry(2, 2))
    @quad.frustumCulled = false
    @quad_scene.add(@quad)

    shader = (fragment, uniforms, options = {}) -> new THREE.ShaderMaterial(Object.assign({ vertexShader: VERTEX, fragmentShader: fragment, uniforms: uniforms, depthTest: false, depthWrite: false }, options))
    @blur = shader(BLUR, { map: { value: null }, step: { value: new THREE.Vector2() } })
    @copy = shader(COPY, { map: { value: null } }, # laid over, premultiplied
      transparent: true, blending: THREE.CustomBlending, blendEquation: THREE.AddEquation
      blendSrc: THREE.OneFactor, blendDst: THREE.OneMinusSrcAlphaFactor
    )

  ready: ->
    @blurred.size > 0

  pass: (material, target) ->
    @quad.material = material
    @engine.setRenderTarget(target)
    @engine.render(@quad_scene, @quad_camera)

  render: (scene, camera, width, height) ->
    [w, h] = [Math.max(1, width), Math.max(1, height)]
    target.setSize(w, h) for target in [@scene_target, @targets...] when target.width != w || target.height != h

    stage    = (@blurred.keys().next().value).parent
    children = stage.children
    visible  = (child.visible for child in children)

    # Runs of children with the same blur (in their draw order)
    runs = []
    for child in children
      blur = @blurred.get(child) || 0
      runs.push({ blur: blur, children: [] }) unless runs.length && runs[runs.length - 1].blur == blur
      runs[runs.length - 1].children.push(child)

    auto_clear  = @engine.autoClear
    clear_color = @engine.getClearColor(new THREE.Color())
    clear_alpha = @engine.getClearAlpha()

    for run, r in runs
      child.visible = (run.children.indexOf(child) >= 0) && visible[i] for child, i in children

      if run.blur == 0
        @engine.setRenderTarget(null)
        @engine.autoClear = r == 0
        @engine.render(scene, camera)
      else
        @engine.autoClear = true
        @engine.setClearColor(0x000000, 0) # transparent
        @engine.setRenderTarget(@scene_target)
        @engine.render(scene, camera)
        @engine.setClearColor(clear_color, clear_alpha)

        @blur.uniforms.map.value = @scene_target.texture
        @blur.uniforms.step.value.set(run.blur / w, 0)
        @pass(@blur, @targets[1])
        @blur.uniforms.map.value = @targets[1].texture
        @blur.uniforms.step.value.set(0, run.blur / h)
        @pass(@blur, @targets[0])

        if r == 0
          @engine.setRenderTarget(null)
          @engine.clear()
        @copy.uniforms.map.value = @targets[0].texture
        @engine.autoClear = false
        @pass(@copy, null)

    @engine.autoClear = auto_clear
    child.visible = visible[i] for child, i in children

class ThreeNode

  set_position: (x, y) ->
    @object.position.x = x
    @object.position.y = y

  set_rotation: (angle) ->
    @object.rotation.z = angle

  # Distance from the screen plane in pixels (positive = toward the camera)
  set_depth: (z) ->
    @object.position.z = z

  # Occlusion by 2.5D blocks, see ThreeBackend.DEPTH_MODES (nodes with a material)
  set_depth_mode: (mode) ->
    Object.assign(@material, ThreeBackend.DEPTH_MODES[mode]) if @material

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
    @flat     = !!options.flat

    @material = ThreeBackend.material(@textures[0], { blend: options.blend, lit: options.lit, depth: options.depth })
    @quad     = new THREE.Mesh(ThreeBackend.unit_quad(), @material)

    @object = new THREE.Group()
    @object.add(@quad)
    @object.userData.node = this

    @merge_key = ThreeBackend.merge_key(@textures, { blend: options.blend, depth: options.depth }) if options.static

    @set_size(options.width ? images[0].width, options.height ? images[0].height)
    @set_rotation(0) if @flat

  # Flat sprites lie on the ground: turned a quarter around their x axis, so
  # their height goes along the depth (the parent groups only scale x and y:
  # the height is in pixels), then rotated like the ground
  set_rotation: (angle) ->
    if @flat
      @object.rotation.set(Math.PI / 2, 0, angle, 'ZYX')
    else
      @object.rotation.z = angle

  set_alpha: (alpha) ->
    ThreeBackend.set_tint(@material, 0xFFFFFF, alpha)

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

    # Mirrored: the triangles are reversed (must stay counter-clockwise)
    indices = ThreeBackend.counter_clockwise(positions, new Uint32Array(geometry.index.array))

    { positions: positions, uvs: geometry.attributes.uv.array, indices: indices }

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
    buffer.setAttribute('normal',   ThreeBackend.normals(count))
    buffer.setIndex(new THREE.BufferAttribute(ThreeBackend.counter_clockwise(positions, new Uint32Array(geometry.indices)), 1))

    # Relief from normal maps (lit rendering, static textures only).
    # options.normal_map: strength of the relief (0 = none)
    normal_map = ThreeBackend.normal_map(images[0]) if ThreeBackend.lit && options.lit != false && options.normal_map > 0 && images.length == 1

    @material = ThreeBackend.material(@textures[0], { blend: options.blend, vertex_colors: true, normal_map: normal_map, normal_scale: options.normal_map, lit: options.lit, depth: options.depth })
    @object   = new THREE.Mesh(buffer, @material)
    @object.userData.node = this
    @cutout   = ThreeBackend.cutout(@object, @textures[0]) if options.depth == 'cutout'

    # Meshes never move: they can always be merged (see ThreeBackend.optimize)
    @merge_key = ThreeBackend.merge_key(@textures, { blend: options.blend, vertex_colors: true, normal_map: normal_map, depth: options.depth })

  set_frame: (frame) ->
    if frame != @frame
      @frame        = frame
      @material.map = @textures[frame]
      @cutout?.map  = @textures[frame]
      @merged_into?.set_frame(frame)

  merge_data: ->
    geometry = @object.geometry
    { positions: geometry.attributes.position.array, uvs: geometry.attributes.uv.array, colors: geometry.attributes.color.array, indices: geometry.index.array }

# Side walls of extruded polygons (2.5D blocks), going back from the level
# plane (z = 0) to z = -depth (pixels). Built with THREE.ExtrudeGeometry: only
# its side walls are kept (the front of a block is its usual mesh), and each
# wall is matched with the polygon segment it comes from, so that each segment
# can have its own texture (block texture, or the edge texture of the segment).
ThreeExtrusion =

  # Side walls of the polygon: { positions, normals, walls: [{ start, segment }] }
  # (6 vertices per wall, starting at `start`; segment i goes from vertex i to i + 1)
  build: (contour, depth) ->
    count  = contour.length / 2
    points = (new THREE.Vector2(contour[i * 2], contour[i * 2 + 1]) for i in [0...count])

    extruded = new THREE.ExtrudeGeometry(new THREE.Shape(points), { depth: depth, steps: 1, bevelEnabled: false })
    extruded.translate(0, 0, -depth)

    group     = extruded.groups[1] # [0]: front and back caps, [1]: side walls
    positions = extruded.attributes.position.array.slice(group.start * 3, (group.start + group.count) * 3)
    normals   = extruded.attributes.normal.array.slice(group.start * 3, (group.start + group.count) * 3)
    extruded.dispose()

    # Segments by their two ends (THREE may reverse the contour or skip duplicate points)
    key      = (x, y) -> "#{Math.round(x * 1e4)},#{Math.round(y * 1e4)}"
    segments = {}
    for i in [0...count]
      j = (i + 1) % count
      segments[key(contour[i * 2], contour[i * 2 + 1]) + '|' + key(contour[j * 2], contour[j * 2 + 1])] = i
      segments[key(contour[j * 2], contour[j * 2 + 1]) + '|' + key(contour[i * 2], contour[i * 2 + 1])] = i

    walls = []
    for start in [0...positions.length / 3] by 6
      front = [] # the 2 ends of the wall on the level plane
      for v in [start...start + 6] when Math.abs(positions[v * 3 + 2]) < 1e-6
        k = key(positions[v * 3], positions[v * 3 + 1])
        front.push(k) unless k in front
      segment = if front.length == 2 then segments[front[0] + '|' + front[1]] else undefined
      walls.push({ start: start, segment: segment ? -1 })

    { positions: positions, normals: normals, walls: walls, depth: depth }

class ThreeWalls extends ThreeNode

  WALL_SHADE = 0.7 # walls are a bit darker than the front, even without lighting
  BEVEL      = 16  # pixels: rounded front edge (shading only, see constructor)

  # extrusion: from ThreeExtrusion.build, walls: the walls of this mesh
  # uv(wall, x, y, z): uv of a vertex, options: tint, alpha, blend.
  # Walls are solid: transparent parts of the texture (grass blades of an edge)
  # take the main color of the texture.
  #
  # Rounded front edge: each wall is split in a front strip (BEVEL pixels deep)
  # and the rest. Over the strip, the normal turns from the front (0, 0, 1) to
  # the wall's one, and the shade from the front's (1) to WALL_SHADE, so the
  # front face and the top of a block meet like on a rounded edge. Only the
  # shading is rounded: a real bevel would shrink the front face, which must
  # stay the same at rest.
  constructor: (images, extrusion, walls, uv, options) ->
    super()
    @textures = (ThreeBackend.texture(ThreeBackend.opaque(image), true) for image in images)
    @frame    = 0

    depth     = extrusion.depth
    bevel     = Math.min(BEVEL, depth / 2)
    count     = walls.length * 12
    positions = new Float32Array(count * 3)
    normals   = new Float32Array(count * 3)
    uvs       = new Float32Array(count * 2)
    shades    = new Float32Array(count)

    for wall, w in walls
      for strip in [0, 1] # 0: front strip, 1: the rest (same triangles, other depths)
        for v in [0...6]
          source = (wall.start + v) * 3
          i      = w * 12 + strip * 6 + v
          front  = extrusion.positions[source + 2] > -depth / 2 # vertex on the level plane
          z      = if strip == 0 then (if front then 0 else -bevel) else (if front then -bevel else -depth)
          x      = extrusion.positions[source]
          y      = extrusion.positions[source + 1]

          positions[i * 3]     = x
          positions[i * 3 + 1] = y
          positions[i * 3 + 2] = z
          [uvs[i * 2], uvs[i * 2 + 1]] = uv(wall, x, y, z)

          if z == 0 # front of the rounded edge: like the front face
            normals[i * 3 + 2] = 1
            shades[i] = 1
          else
            normals[i * 3]     = extrusion.normals[source]
            normals[i * 3 + 1] = extrusion.normals[source + 1]
            normals[i * 3 + 2] = extrusion.normals[source + 2]
            shades[i] = WALL_SHADE

    alpha  = options.alpha ? 1
    tint   = new THREE.Color(options.tint ? 0xFFFFFF).multiplyScalar(alpha)
    colors = new Float32Array(count * 4)
    for i in [0...count]
      colors[i * 4]     = tint.r * shades[i]
      colors[i * 4 + 1] = tint.g * shades[i]
      colors[i * 4 + 2] = tint.b * shades[i]
      colors[i * 4 + 3] = alpha

    buffer = new THREE.BufferGeometry()
    buffer.setAttribute('position', new THREE.BufferAttribute(positions, 3))
    buffer.setAttribute('normal',   new THREE.BufferAttribute(normals, 3))
    buffer.setAttribute('uv',       new THREE.BufferAttribute(uvs, 2))
    buffer.setAttribute('color',    new THREE.BufferAttribute(colors, 4))
    buffer.setIndex(new THREE.BufferAttribute(Uint32Array.from({ length: count }, (_, i) -> i), 1))

    @material = ThreeBackend.material(@textures[0], { blend: options.blend, vertex_colors: true, depth: options.depth })
    @object   = new THREE.Mesh(buffer, @material)
    @object.userData.node = this

    @merge_key = ThreeBackend.merge_key(@textures, { blend: options.blend, vertex_colors: true, depth: options.depth }) + '|walls'

  set_frame: (frame) ->
    if frame != @frame
      @frame        = frame
      @material.map = @textures[frame]
      @merged_into?.set_frame(frame)

  merge_data: ->
    geometry = @object.geometry
    { positions: geometry.attributes.position.array, uvs: geometry.attributes.uv.array, colors: geometry.attributes.color.array, normals: geometry.attributes.normal.array, indices: geometry.index.array }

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
    normals = ThreeBackend.normals(vertices) # (0, 0, 1) unless the members have their own (walls)
    for data, i in datas when data.normals
      normals.array.set(data.normals, @ranges.get(members[i]).start * 3)

    buffer.setAttribute('normal',   normals)
    buffer.setIndex(new THREE.BufferAttribute(index, 1))
    buffer.computeBoundingSphere() # with every member visible (collapsed ones stay inside)

    @object = new THREE.Mesh(buffer, @material)
    @object.userData.node = this
    @cutout = ThreeBackend.cutout(@object, @textures[@frame]) if members[0].cutout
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
      @cutout?.map  = @textures[frame]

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

    @material = ThreeBackend.material(@textures[0], { tint: options.tint, blend: options.blend, unlit: true })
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

# Up to `count` particles (textured quads) in one draw call. Their positions,
# sizes and colors are set on each frame with set_particles.
class ThreeParticles extends ThreeNode

  constructor: (images, count, options) ->
    super()
    @count   = count
    texture  = ThreeBackend.texture(images[0])

    @positions = new THREE.BufferAttribute(new Float32Array(count * 4 * 3), 3)
    @colors    = new THREE.BufferAttribute(new Float32Array(count * 4 * 4), 4)
    @positions.setUsage(THREE.DynamicDrawUsage)
    @colors.setUsage(THREE.DynamicDrawUsage)

    uvs     = new Float32Array(count * 4 * 2)
    indices = new Uint32Array(count * 6)
    for i in [0...count]
      uvs.set([0, 1, 1, 1, 1, 0, 0, 0], i * 8)
      indices.set([i * 4, i * 4 + 1, i * 4 + 2, i * 4, i * 4 + 2, i * 4 + 3], i * 6) # counter-clockwise

    buffer = new THREE.BufferGeometry()
    buffer.setAttribute('position', @positions)
    buffer.setAttribute('color',    @colors)
    buffer.setAttribute('uv',       new THREE.BufferAttribute(uvs, 2))
    buffer.setAttribute('normal',   ThreeBackend.normals(count * 4))
    buffer.setIndex(new THREE.BufferAttribute(indices, 1))
    buffer.setDrawRange(0, 0)

    @material = ThreeBackend.material(texture, { blend: options.blend, vertex_colors: true, lit: options.lit, depth: options.depth })
    @object   = new THREE.Mesh(buffer, @material)
    @object.frustumCulled = false # moving: no bounding sphere
    @object.userData.node = this

  # particles: [{ x, y (units), z (pixels), size (units), angle, r, g, b (0..1), alpha }]
  # (optional length (units): stretched along its angle, ex. streaks)
  set_particles: (particles) ->
    n         = Math.min(@count, particles.length)
    positions = @positions.array
    colors    = @colors.array

    for i in [0...n]
      p    = particles[i]
      half = p.size / 2
      long = (p.length ? p.size) / 2
      cos  = Math.cos(p.angle)
      sin  = Math.sin(p.angle)
      for [cx, cy], k in [[-1, -1], [1, -1], [1, 1], [-1, 1]]
        j = (i * 4 + k) * 3
        positions[j]     = p.x + cx * long * cos - cy * half * sin
        positions[j + 1] = p.y + cx * long * sin + cy * half * cos
        positions[j + 2] = p.z
        c = (i * 4 + k) * 4
        colors[c]     = p.r * p.alpha # premultiplied
        colors[c + 1] = p.g * p.alpha
        colors[c + 2] = p.b * p.alpha
        colors[c + 3] = p.alpha

    @positions.clearUpdateRanges()
    @colors.clearUpdateRanges()
    @positions.addUpdateRange(0, n * 12)
    @colors.addUpdateRange(0, n * 16)
    @positions.needsUpdate = true
    @colors.needsUpdate    = true
    @object.geometry.setDrawRange(0, n * 6)

# TEXT on the screen, at a constant size (HUD, see ThreeRenderer.add_hud).
# The characters of a font are drawn once into a texture (glyph atlas, see
# ThreeFont); a text is a row of quads, one per character, showing its glyph
# (see ThreeText). Changing a text only rewrites a few vertices (no texture
# upload): one draw call per text, its background box included.

class ThreeFont

  CHARACTERS = (String.fromCharCode(c) for c in [32..126]).join('') + 'àâäçéèêëîïôöùûüÀÂÄÇÉÈÊËÎÏÔÖÙÛÜ°€'
  DIGITS     = '0123456789'
  PAD        = 2   # pixels around each glyph (antialiasing, overhangs)
  WIDTH      = 512 # of the atlas (pixels)

  # css: CSS font, ex. '20px Times'
  @get: (css) ->
    ThreeFont.fonts ?= new Map()
    ThreeFont.fonts.set(css, new ThreeFont(css)) unless ThreeFont.fonts.has(css)
    ThreeFont.fonts.get(css)

  constructor: (css) ->
    canvas  = document.createElement('canvas')
    context = canvas.getContext('2d')
    context.font = css

    metrics     = context.measureText('Hg')
    @ascent     = Math.ceil(metrics.fontBoundingBoxAscent)
    @line       = @ascent + Math.ceil(metrics.fontBoundingBoxDescent) # line height (pixels)
    digit_width = Math.max((context.measureText(d).width for d in DIGITS)...) # all digits as wide (counters don't shake)

    # Glyph cells, row by row; a white cell first (background boxes)
    cell_height = @line + 2 * PAD
    cells       = [{ char: null, width: 1 }].concat({ char: c, width: (if c in DIGITS then digit_width else context.measureText(c).width) } for c in CHARACTERS)
    x = 0
    y = 0
    for cell in cells
      w = Math.ceil(cell.width) + 2 * PAD
      if x + w > WIDTH
        x  = 0
        y += cell_height
      cell.x = x
      cell.y = y
      cell.w = w
      x += w

    canvas.width  = WIDTH
    canvas.height = y + cell_height
    context.font  = css # (reset with the size)
    context.fillStyle    = 'white'
    context.textBaseline = 'alphabetic'
    context.textAlign    = 'center'

    @glyphs = {}
    for cell in cells
      if cell.char == null
        context.fillRect(cell.x, cell.y, cell.w, cell_height)
        @white = { u: (cell.x + cell.w / 2) / canvas.width, v: (cell.y + cell_height / 2) / canvas.height }
      else
        context.fillText(cell.char, cell.x + cell.w / 2, cell.y + PAD + @ascent)
        @glyphs[cell.char] =
          advance: cell.width # pixels to the next character
          w:  cell.w          # | quad (pixels), from PAD before the character
          h:  cell_height     # /
          u0: cell.x / canvas.width
          u1: (cell.x + cell.w) / canvas.width
          v0: cell.y / canvas.height
          v1: (cell.y + cell_height) / canvas.height

    @texture = ThreeBackend.texture(canvas)

  # Width of a text (pixels)
  measure: (text) ->
    width = 0
    width += (@glyphs[c] ? @glyphs['?']).advance for c in text
    width

class ThreeText extends ThreeNode

  # options: font (CSS family, ex. 'Times'), size (pixels), color (0xRRGGBB),
  #          opacity (0..1, of the whole text and its box), max_length (characters),
  #          anchor_x, anchor_y (0..1 from bottom-left of the box: where set_position places it),
  #          background (0xRRGGBB or null: box behind the text), padding_x, padding_y,
  #          min_width (pixels, of the box)
  constructor: (options) ->
    super()
    @options = Object.assign({ font: 'sans-serif', size: 16, color: 0xFFFFFF, opacity: 1, max_length: 32, anchor_x: 0, anchor_y: 0, background: null, padding_x: 0, padding_y: 0, min_width: 0 }, options)
    @scale   = 1
    @font    = @font_at(@scale)
    count    = @options.max_length + 1 # (+ the box)

    @positions = new THREE.BufferAttribute(new Float32Array(count * 4 * 3), 3)
    @uvs       = new THREE.BufferAttribute(new Float32Array(count * 4 * 2), 2)
    @colors    = new THREE.BufferAttribute(new Float32Array(count * 4 * 4), 4)
    attribute.setUsage(THREE.DynamicDrawUsage) for attribute in [@positions, @uvs, @colors]

    indices = new Uint32Array(count * 6)
    indices.set([i * 4, i * 4 + 1, i * 4 + 2, i * 4, i * 4 + 2, i * 4 + 3], i * 6) for i in [0...count] # counter-clockwise

    buffer = new THREE.BufferGeometry()
    buffer.setAttribute('position', @positions)
    buffer.setAttribute('uv',       @uvs)
    buffer.setAttribute('color',    @colors)
    buffer.setIndex(new THREE.BufferAttribute(indices, 1))
    buffer.setDrawRange(0, 0)

    @material = ThreeBackend.material(@font.texture, { vertex_colors: true, unlit: true })
    @object   = new THREE.Mesh(buffer, @material)
    @object.frustumCulled = false
    @object.userData.node = this
    @text = null

  # Size of the text, its box and its padding (1 = the size of the options):
  # the font is drawn at this size (sharp, no stretched glyphs)
  set_scale: (scale) ->
    return if scale == @scale
    @scale         = scale
    @font          = @font_at(scale)
    @material.map  = @font.texture
    text  = @text
    @text = null
    @set_text(text) if text?

  font_at: (scale) ->
    ThreeFont.get("#{Math.max(1, Math.round(@options.size * scale))}px #{@options.font}")

  set_text: (text) ->
    text = String(text).slice(0, @options.max_length)
    return if text == @text
    @text = text

    o       = @options
    font    = @font
    padding = { x: Math.round(o.padding_x * @scale), y: Math.round(o.padding_y * @scale) }
    width   = font.measure(text)
    box_w   = Math.max(Math.round(o.min_width * @scale), width + 2 * padding.x)
    box_h   = font.line + 2 * padding.y
    left   = Math.round(-o.anchor_x * box_w) # (whole pixels: one texel per pixel, sharp)
    bottom = Math.round(-o.anchor_y * box_h)
    quads  = 0

    # Colors are premultiplied. With a box, the glyphs are added to it (alpha 0):
    # like the opacity of a whole HTML element, the box doesn't show through them.
    color   = new THREE.Color(o.color)
    opacity = o.opacity
    if o.background?
      back = new THREE.Color(o.background)
      @quad(quads++, left, bottom, box_w, box_h, font.white.u, font.white.v, font.white.u, font.white.v, back, opacity, opacity)
    glyph_alpha = if o.background? then 0 else opacity

    x   = Math.round(left + (box_w - width) / 2) # centered in the box
    top = bottom + padding.y + font.line
    for c in text
      glyph = font.glyphs[c] ? font.glyphs['?']
      @quad(quads++, x - 2, top + 2 - glyph.h, glyph.w, glyph.h, glyph.u0, glyph.v1, glyph.u1, glyph.v0, color, opacity, glyph_alpha) # (2: PAD of the font)
      x += glyph.advance

    @width  = box_w
    @height = box_h
    for attribute in [@positions, @uvs, @colors]
      attribute.clearUpdateRanges()
      attribute.addUpdateRange(0, quads * 4 * attribute.itemSize)
      attribute.needsUpdate = true
    @object.geometry.setDrawRange(0, quads * 6)

  # Quad n: x, y, w, h (pixels, from its bottom-left corner), uvs of its
  # bottom-left (u0, v0) and top-right (u1, v1) corners, color (premultiplied by
  # `opacity`) and alpha
  quad: (n, x, y, w, h, u0, v0, u1, v1, color, opacity, alpha) ->
    for [cx, cy], k in [[0, 0], [1, 0], [1, 1], [0, 1]]
      i = n * 4 + k
      @positions.array.set([x + cx * w, y + cy * h, 0], i * 3)
      @uvs.array.set([(if cx then u1 else u0), (if cy then v1 else v0)], i * 2)
      @colors.array.set([color.r * opacity, color.g * opacity, color.b * opacity, alpha], i * 4)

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
    @rects.push([x, y, x + width, y + height, 0, 0])

  # Box from depth z0 to z1 (pixels): drawn with its 12 edges (stroke only)
  box: (x, y, width, height, z0, z1) ->
    @rects.push([x, y, x + width, y + height, z0, z1])

  fill: (color, alpha = 1) ->
    positions = []
    for [x0, y0, x1, y1, z] in @rects
      positions.push(x0, y0, z,  x1, y0, z,  x1, y1, z,  x0, y0, z,  x1, y1, z,  x0, y1, z)

    @add_object(THREE.Mesh, positions, color, alpha)

  # options: color, alpha (width and pixel_line are ignored: always 1px)
  stroke: (options) ->
    positions = []
    for [x0, y0, x1, y1, z0, z1] in @rects
      for z in (if z0 == z1 then [z0] else [z0, z1])
        positions.push(x0, y0, z,  x1, y0, z,   x1, y0, z,  x1, y1, z,
                       x1, y1, z,  x0, y1, z,   x0, y1, z,  x0, y0, z)
      if z0 != z1 # (edges between the two faces)
        positions.push(x0, y0, z0,  x0, y0, z1,   x1, y0, z0,  x1, y0, z1,
                       x1, y1, z0,  x1, y1, z1,   x0, y1, z0,  x0, y1, z1)

    @add_object(THREE.LineSegments, positions, options.color, options.alpha ? 1)

  set_alpha: (alpha) ->
    @alpha = alpha

  add_object: (type, positions, color, alpha) ->
    geometry = new THREE.BufferGeometry()
    geometry.setAttribute('position', new THREE.Float32BufferAttribute(positions, 3))

    options  = { color: color, transparent: true, opacity: alpha * @alpha, depthTest: false, depthWrite: false, side: THREE.DoubleSide, forceSinglePass: true, fog: false }
    material = if type == THREE.Mesh then new THREE.MeshBasicMaterial(options) else new THREE.LineBasicMaterial(options)

    object = new type(geometry, material)
    object.frustumCulled = false
    @object.add(object)

class ThreeSpotLight extends ThreeNode

  # Spot light at `height` pixels in front of its position (toward the camera),
  # lighting a point `reach` ahead (local units) on the plane. Its light fades
  # out at `range` pixels from it (so it doesn't light far parallax layers).
  # Only lit materials receive it.
  constructor: (options) ->
    super()
    @light = new THREE.SpotLight(options.color ? 0xFFFFFF, 0, options.range, options.angle * Math.PI / 180, options.penumbra, 0)
    @light.position.set(0, 0, options.height)
    @light.target.position.set(options.reach.x, options.reach.y, 0)

    @object = new THREE.Group()
    @object.add(@light, @light.target)

  set_intensity: (intensity) ->
    @light.intensity = intensity * Math.PI

  # 1 = toward +x, -1 = toward -x
  set_mirror: (mirror) ->
    @object.scale.x = mirror

class ThreePointLight extends ThreeNode

  # Point light at `height` pixels in front of its position (toward the
  # camera), fading out at `range` pixels. Only lit materials receive it.
  constructor: (options) ->
    super()
    @light = new THREE.PointLight(options.color ? 0xFFFFFF, 0, options.range, 1)
    @light.position.set(0, 0, options.height)

    @object = new THREE.Group()
    @object.add(@light)

  set_intensity: (intensity) ->
    @light.intensity = intensity * Math.PI

ThreeBackend.Group  = ThreeGroup
ThreeBackend.PointLight = ThreePointLight
ThreeBackend.Walls     = ThreeWalls
ThreeBackend.Extrusion = ThreeExtrusion
ThreeBackend.SpotLight = ThreeSpotLight
ThreeBackend.Sprite = ThreeSprite
ThreeBackend.Mesh   = ThreeMesh
ThreeBackend.Tiling = ThreeTiling
ThreeBackend.Lines  = ThreeLines
ThreeBackend.Particles = ThreeParticles
ThreeBackend.Text      = ThreeText
