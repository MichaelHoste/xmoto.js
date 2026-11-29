# PixiJS implementation of the rendering layer (see render.coffee).
#
# PixiJS is Y-down: every Y coordinate and angle is flipped here, and the
# whole scene sits in a `screen` container moved to the bottom of the canvas,
# so that the game can work in Y-up coordinates.

PixiBackend =
  name: 'pixi'

  create_renderer: (options) ->
    engine = await PIXI.autoDetectRenderer({
      preference:        'webgl', # or 'webgpu' or 'canvas'
      width:             options.width,
      height:            options.height,
      background:        0xFFFFFF,
      clearBeforeRender: false, # No need to clear, we paint the entire canvas
      powerPreference:   'high-performance' # Hint for GPU power preference (WebGL & WebGPU).
      antialias:         true  # Default to "false" for performance, but it doesn't seem to impact a lot, and way better rendering! (disable if needed)
    })

    new PixiRenderer(engine, options.height)

  texture: (image, repeat = false) ->
    texture = PIXI.Texture.from(image) # cached by image
    texture.source.addressMode = 'repeat' if repeat
    texture

  # To debug the stage in Chrome: https://pixijs.io/devtools/
  devtools: (stage, renderer) ->
    window.__PIXI_DEVTOOLS__ =
      stage:    renderer.screen
      renderer: renderer.engine

class PixiRenderer

  constructor: (engine, height) ->
    @engine = engine
    @canvas = engine.canvas
    @gl     = engine.gl
    @height = height

    @screen       = new PIXI.Container() # Y-up screen: origin at the bottom-left of the canvas
    @screen.label = 'screen'

    @supports_depth = false

  resize: (width, height) ->
    @engine.resize(width, height)
    @height = height

  destroy: ->
    @engine.destroy()

  set_view: (view) -> # flat only

  render: (stage) ->
    @screen.addChild(stage.engine) if stage.engine.parent != @screen
    @screen.y = @height
    @engine.render(@screen)

class PixiNode

  set_position: (x, y) ->
    @engine.x =  x
    @engine.y = -y

  set_rotation: (angle) ->
    @engine.rotation = -angle

  set_depth: (z) -> # flat only

  set_visible: (visible) ->
    @engine.visible = visible

  is_visible: ->
    @engine.visible

  set_label: (label) ->
    @label        = label
    @engine.label = label

class PixiGroup extends PixiNode

  constructor: (label) ->
    super()
    @engine = new PIXI.Container()
    @set_label(label)

  add: (child) ->
    @engine.addChild(child.engine)

  add_at: (child, index) ->
    @engine.addChildAt(child.engine, index)

  remove: (child) ->
    @engine.removeChild(child.engine)

  set_scale: (x, y) ->
    @engine.scale.set(x, y)

class PixiSprite extends PixiNode

  constructor: (images, options) ->
    super()
    @textures = (PixiBackend.texture(image) for image in images)
    @frame    = 0
    @mirror   = 1

    @engine = new PIXI.Sprite(@textures[0])
    @engine.anchor.x  = options.anchor_x ? 0.5
    @engine.anchor.y  = 1 - (options.anchor_y ? 0.5)
    @engine.blendMode = options.blend if options.blend

    @set_size(options.width, options.height) if options.width?

  set_size: (width, height) ->
    @engine.width   = width
    @engine.height  = height
    @engine.scale.x = @mirror * Math.abs(@engine.scale.x)

  # 1 = normal, -1 = horizontally mirrored
  set_mirror: (mirror) ->
    @mirror         = mirror
    @engine.scale.x = mirror * Math.abs(@engine.scale.x)

  set_frame: (frame) ->
    if frame != @frame
      @frame          = frame
      @engine.texture = @textures[frame]

class PixiMesh extends PixiNode

  constructor: (images, geometry, options) ->
    super()
    @textures = (PixiBackend.texture(image, true) for image in images)
    @frame    = 0

    positions = new Float32Array(geometry.positions)
    positions[i] = -positions[i] for i in [1...positions.length] by 2 # Y-down

    @engine = new PIXI.Mesh({
      geometry: new PIXI.MeshGeometry({ positions: positions, uvs: geometry.uvs, indices: geometry.indices })
      texture:  @textures[0]
    })

    @engine.tint  = options.tint  if options.tint?
    @engine.alpha = options.alpha if options.alpha?

  set_frame: (frame) ->
    if frame != @frame
      @frame          = frame
      @engine.texture = @textures[frame]

class PixiTiling extends PixiNode

  constructor: (images, width, height, options) ->
    super()
    @textures = (PixiBackend.texture(image) for image in images)
    @frame    = 0

    @engine = new PIXI.TilingSprite({ texture: @textures[0], width: width, height: height })
    @engine.tint      = options.tint  if options.tint?
    @engine.blendMode = options.blend if options.blend

    @set_position(0, 0)

  # (x, y) is the bottom-left corner (PixiJS places the top-left corner)
  set_position: (x, y) ->
    @x = x
    @y = y
    @engine.x = x
    @engine.y = -(y + @engine.height)

  set_size: (width, height) ->
    if @engine.width != width || @engine.height != height
      @engine.width  = width
      @engine.height = height
      @set_position(@x, @y)

  # Size (in pixels) of one texture tile = texture size * scale
  set_tile_scale: (scale) ->
    @engine.tileScale.set(scale, scale)

  # Offset (in pixels) of the tiles from the top-left corner (positive y = up)
  set_tile_offset: (x, y) ->
    @engine.tilePosition.x =  x
    @engine.tilePosition.y = -y

  set_frame: (frame) ->
    if frame != @frame
      @frame          = frame
      @engine.texture = @textures[frame]

class PixiLines extends PixiNode

  constructor: (label) ->
    super()
    @engine = new PIXI.Graphics()
    @set_label(label)

  clear: ->
    @engine.clear()

  # (x, y) is the bottom-left corner
  rect: (x, y, width, height) ->
    @engine.rect(x, -(y + height), width, height)

  fill: (color, alpha = 1) ->
    @engine.fill({ color: color, alpha: alpha })

  # options: color, alpha, width (world units) or pixel_line: true (1px line)
  stroke: (options) ->
    style = { color: options.color, alpha: options.alpha }
    style.width     = options.width if options.width?
    style.pixelLine = true          if options.pixel_line
    @engine.stroke(style)

  set_alpha: (alpha) ->
    @engine.alpha = alpha

PixiBackend.Group  = PixiGroup
PixiBackend.Sprite = PixiSprite
PixiBackend.Mesh   = PixiMesh
PixiBackend.Tiling = PixiTiling
PixiBackend.Lines  = PixiLines
