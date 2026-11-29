# Thin rendering layer between the game and the graphics engine.
#
# Conventions (same as the physics world):
#  - The Y axis points up and angles are counter-clockwise radians.
#  - Screen coordinates (camera layers, sky) start at the bottom-left corner
#    of the canvas.
#  - A texture is identified by its image (`assets.get(name)`).
#
# Every backend implements the same node types:
#  - Group:  container with position/scale/rotation (camera and parallax layers)
#  - Sprite: textured rectangle with an anchor, size, mirror and animation frames
#  - Mesh:   textured triangles with repeated texture (blocks, edges, limits)
#  - Tiling: screen-sized rectangle with a repeated, scrolling texture (sky)
#  - Lines:  rectangles for debug drawings (culling)
#
# All nodes have: set_position(x, y), set_rotation(angle), set_visible(bool),
# is_visible() and a `label` (for debugging).
#
# Depth (backends with `renderer.supports_depth`, ignored otherwise):
#  - group.set_depth(z): distance from the screen plane in pixels (positive = toward the camera)
#  - renderer.set_view(view): perspective camera looking at the center of the screen plane
#    ({ fov, yaw, pitch, roll } in degrees, optional x, y offset in pixels), or null
#    for the flat (orthographic) view

Render =
  backend: undefined

  backends: ->
    pixi:  PixiBackend
    three: ThreeBackend

  # Select the backend by name ('pixi' or 'three')
  use: (name) ->
    @backend = @backends()[name]
    throw new Error("XMoto error: unknown renderer \"#{name}\"") unless @backend
    @backend

  # Resolves with a renderer: { canvas, gl, supports_depth, render(stage), resize(width, height), set_view(view), destroy() }
  create_renderer: (options) ->
    @backend.create_renderer(options)

  group: (label) ->
    new @backend.Group(label)

  # images: array of images (several images = animation frames)
  # options: width, height, anchor_x, anchor_y (0..1 from bottom-left), blend ('normal' or 'add'),
  #          static (true if it never moves once the level is built: can be batched)
  sprite: (images, options = {}) ->
    new @backend.Sprite(images, options)

  # geometry: { positions: Float32Array [x0, y0, x1, y1, ...], uvs: Float32Array, indices: Uint32Array }
  # Texture is repeated outside of the [0, 1] uv range.
  # options: tint (0xRRGGBB), alpha (0..1)
  mesh: (images, geometry, options = {}) ->
    new @backend.Mesh(images, geometry, options)

  # options: tint (0xRRGGBB), blend ('normal' or 'add')
  tiling: (images, width, height, options = {}) ->
    new @backend.Tiling(images, width, height, options)

  lines: (label) ->
    new @backend.Lines(label)

  # Called once the level is built (engine-specific optimizations, ex. merging
  # meshes into fewer draw calls). Nodes keep working, but meshes may no longer
  # be hidden individually.
  optimize: (stage) ->
    @backend.optimize?(stage)

  # Hook for engine-specific devtools
  devtools: (stage, renderer) ->
    @backend.devtools?(stage, renderer)

  # Frame to display for a looping animation (times in ms, delay in seconds).
  # Some theme animations have no delay (ex. MetallicaWrecker): they stay on the first frame.
  frame_index: (now, start, delay, frames_count) ->
    return 0 unless delay > 0
    Math.floor((now - start) / 1000.0 / delay) % frames_count

  # { r, g, b } (0..255) => 0xRRGGBB
  color: (color) ->
    (color.r << 16) + (color.g << 8) + color.b
