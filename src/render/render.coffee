# Thin rendering layer between the game and the graphics engine (Three.js,
# see three_backend.coffee). The game never uses the engine directly.
#
# Conventions (same as the physics world):
#  - The Y axis points up and angles are counter-clockwise radians.
#  - Screen coordinates (camera layers, sky) start at the bottom-left corner
#    of the canvas.
#  - A texture is identified by its image (`assets.get(name)`).
#
# Node types:
#  - Group:  container with position/scale/rotation (camera and parallax layers)
#  - Sprite: textured rectangle with an anchor, size, mirror and animation frames
#  - Mesh:   textured triangles with repeated texture (blocks, edges, limits)
#  - Tiling: screen-sized rectangle with a repeated, scrolling texture (sky)
#  - Lines:  rectangles for debug drawings (culling)
#  - Text:   text on the screen (HUD), at a constant size
#
# All nodes have: set_position(x, y), set_rotation(angle), set_visible(bool),
# is_visible(), set_depth_mode(mode) (see ThreeBackend.DEPTH_MODES) and a
# `label` (for debugging).
#
# Depth:
#  - group.set_depth(z): distance from the screen plane in pixels (positive = toward the camera)
#  - renderer.set_view(view): perspective camera looking at the center of the screen plane
#    ({ fov, yaw, pitch, roll } in degrees, optional x, y offset in pixels), or null
#    for the flat (orthographic) view

Render =

  # Resolves with a renderer: { canvas, gl, render(stage), resize(width, height),
  # set_view(view), set_lighting(lighting), add_hud(node), destroy() }. options.lit: lit materials.
  create_renderer: (options) ->
    ThreeBackend.create_renderer(options)

  group: (label) ->
    new ThreeBackend.Group(label)

  # images: array of images (several images = animation frames)
  # options: width, height, anchor_x, anchor_y (0..1 from bottom-left), blend ('normal' or 'add'),
  #          static (true if it never moves once the level is built: can be batched),
  #          lit (false: not lit, ex. glows), depth ('test': hidden by 2.5D blocks in front of it),
  #          flat (true: lies on the ground, the rotation being the angle of the
  #          ground, with its height along the depth, in pixels: shadows)
  # Sprites also have set_mirror(mirror), set_frame(frame), set_alpha(alpha)
  sprite: (images, options = {}) ->
    new ThreeBackend.Sprite(images, options)

  # geometry: { positions: Float32Array [x0, y0, x1, y1, ...], uvs: Float32Array, indices: Uint32Array }
  # Texture is repeated outside of the [0, 1] uv range.
  # options: tint (0xRRGGBB), alpha (0..1), normal_map (relief strength, lit rendering only),
  #          lit (false: not lit, ex. far parallax layers),
  #          depth ('front' or 'cutout': hides what's inside 2.5D blocks, see ThreeBackend.DEPTH_MODES)
  mesh: (images, geometry, options = {}) ->
    new ThreeBackend.Mesh(images, geometry, options)

  # options: tint (0xRRGGBB), blend ('normal' or 'add')
  tiling: (images, width, height, options = {}) ->
    new ThreeBackend.Tiling(images, width, height, options)

  lines: (label) ->
    new ThreeBackend.Lines(label)

  # Up to `count` particles in one draw call, set on each frame with
  # set_particles([{ x, y (units), z (pixels), size, angle, r, g, b, alpha }])
  # options: blend, depth ('test': hidden by 2.5D blocks in front of them)
  particles: (images, count, options = {}) ->
    new ThreeBackend.Particles(images, count, options)

  # Text on the screen, at a constant size (HUD: renderer.add_hud(text)), set with
  # set_text(text), resized with set_scale(scale)
  # options: font (CSS family, ex. 'Times'), size (pixels), color (0xRRGGBB), opacity, max_length,
  #          anchor_x, anchor_y (0..1 from bottom-left), background (0xRRGGBB, box
  #          behind the text), background_opacity, padding_x, padding_y, min_width (pixels, of the box)
  text: (options) ->
    new ThreeBackend.Text(options)

  # Main color of an image ({ r, g, b } 0..1)
  average_color: (image) ->
    ThreeBackend.average_color(image)

  # True when the visible pixels of an image are mostly semi-transparent (a
  # gradient tinting what's under it, not the image of a thing)
  overlay: (image) ->
    ThreeBackend.overlay(image)

  # Colors of the visible pixels of an image ([{ r, g, b } 0..1], on a small grid)
  palette: (image) ->
    ThreeBackend.palette(image)

  # Side walls of a polygon extruded toward the back (2.5D blocks), see ThreeWalls.
  # Returns one node per part (texture).
  #
  # contour: Float32Array [x0, y0, x1, y1, ...] (world units), segment i goes from vertex i to i + 1
  # depth:   pixels
  # parts:   [{ images, tint, alpha, ... }] with either
  #   - segments: { segment index: [u0, u1] } (u along the segment) and
  #     v_per_pixel, v_max (v along the depth): ex. edge textures
  #   - or nothing: every other segment, with world-space uvs (uv_scale per world
  #     unit along the wall, v_per_pixel along the depth): the block texture
  #   and depth ('wall': hides what's inside 2.5D blocks, see ThreeBackend.DEPTH_MODES)
  walls: (contour, depth, parts) ->
    extrusion = ThreeBackend.Extrusion.build(contour, depth)
    count     = contour.length / 2
    used      = new Set()
    nodes     = []

    for part in parts when part.segments
      walls = (wall for wall in extrusion.walls when part.segments[wall.segment]?)
      continue unless walls.length
      used.add(wall) for wall in walls

      uv = (wall, x, y, z) ->
        [u0, u1] = part.segments[wall.segment]
        i  = wall.segment
        j  = (i + 1) % count
        dx = contour[j * 2]     - contour[i * 2]
        dy = contour[j * 2 + 1] - contour[i * 2 + 1]
        t  = ((x - contour[i * 2]) * dx + (y - contour[i * 2 + 1]) * dy) / ((dx * dx + dy * dy) || 1)
        [u0 + (u1 - u0) * t, Math.min(-z * part.v_per_pixel, part.v_max)]

      nodes.push(new ThreeBackend.Walls(part.images, extrusion, walls, uv, part))

    # Block texture walls first: edges (often the top of the ground) are drawn over them
    for part in parts when !part.segments
      walls = (wall for wall in extrusion.walls when !used.has(wall))
      continue unless walls.length

      uv = (wall, x, y, z) ->
        # Like THREE's WorldUVGenerator: u follows the main direction of the wall
        i = wall.start * 3
        horizontal = Math.abs(extrusion.positions[i + 1] - extrusion.positions[i + 4]) < Math.abs(extrusion.positions[i] - extrusion.positions[i + 3])
        [(if horizontal then x else y) * part.uv_scale, z * part.v_per_pixel]

      nodes.unshift(new ThreeBackend.Walls(part.images, extrusion, walls, uv, part))

    nodes

  # Spot light (lit rendering), see ThreeSpotLight
  # options: height (pixels in front of the plane), reach { x, y } (point lit
  # on the plane), range (pixels), angle (degrees), penumbra (0..1), color
  spot_light: (options) ->
    new ThreeBackend.SpotLight(options)

  # Point light (lit rendering), see ThreePointLight
  # options: height (pixels in front of the plane), range (pixels), color
  point_light: (options) ->
    new ThreeBackend.PointLight(options)

  # Radial glow image (canvas, usable as a sprite image), cached by color
  glows: {}

  glow: (color) ->
    @glows[color] ?= do ->
      size   = 64
      canvas = document.createElement('canvas')
      canvas.width  = size
      canvas.height = size
      context  = canvas.getContext('2d')
      gradient = context.createRadialGradient(size / 2, size / 2, 0, size / 2, size / 2, size / 2)
      gradient.addColorStop(0,    "rgba(#{color}, 1)")
      gradient.addColorStop(0.25, "rgba(#{color}, 0.6)")
      gradient.addColorStop(1,    "rgba(#{color}, 0)")
      context.fillStyle = gradient
      context.fillRect(0, 0, size, size)
      canvas

  # Called once the level is built: merges static meshes/sprites into fewer
  # draw calls. Nodes keep working as before.
  optimize: (stage) ->
    ThreeBackend.optimize(stage)

  # Hook for engine-specific devtools
  devtools: (stage, renderer) ->
    ThreeBackend.devtools?(stage, renderer)

  # Frame to display for a looping animation (times in ms, delay in seconds).
  # Some theme animations have no delay (ex. MetallicaWrecker): they stay on the first frame.
  frame_index: (now, start, delay, frames_count) ->
    return 0 unless delay > 0
    Math.floor((now - start) / 1000.0 / delay) % frames_count

  # { r, g, b } (0..255) => 0xRRGGBB
  color: (color) ->
    (color.r << 16) + (color.g << 8) + color.b
