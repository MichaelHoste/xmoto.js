class Layers

  constructor: (level) ->
    @level  = level
    @assets = level.assets
    @list   = []

    # Camera layers
    @scale_layer     = undefined
    @translate_layer = undefined

    # Static layers
    @static_background = undefined
    @static_level      = undefined
    @static_foreground = undefined

    # Parallax layers — each has its own scale/translate containers
    @parallax_scale_layers     = [] # direct children of stage for scaling
    @parallax_translate_layers = [] # translate containers inside their container with parallax values
    @parallax_layers           = [] # parallax blocks

  parse: (xml) ->
    xml_layers = $(xml).find('layeroffsets layeroffset')

    for xml_layer, i in xml_layers
      layer =
        x:          parseFloat($(xml_layer).attr('x'))
        y:          parseFloat($(xml_layer).attr('y'))
        frontlayer: $(xml_layer).attr('frontlayer') == 'true'

      layer.name = $(xml_layer).attr('name') || "parallax-#{if layer.frontlayer then 'front' else 'back'}-#{i}"

      @list.push(layer)

    return this

  init: ->
    @init_camera_layers()
    @init_static_layers()
    @init_parallax_layers()

    @assemble_layers()

  # Layers for easier camera control
  init_camera_layers: ->
    @scale_layer     = Render.group('level - scale')
    @translate_layer = Render.group('level - translate')

  # Static level layers
  init_static_layers: ->
    @background_blocks = Render.group('background blocks') # blocks with background="true" (2.5D: further back)
    @background_walls  = Render.group('background walls')  # | their side walls,
    @background_front  = Render.group('background front')  # / then their front faces and edges
    @walls             = Render.group('walls')      # side walls of 2.5D blocks: behind every front face
    @static_background = Render.group('background') # entity.z < 0
    @static_level      = Render.group('level')      # entity.z = 0 or blocks with classic blocks
    @static_foreground = Render.group('foreground') # entity.z > 0 or blocks with islayer="true" and no layerid

  init_parallax_layers: ->
    for parallax_data in @list
      scale_layer     = Render.group("#{parallax_data.name} - scale")
      translate_layer = Render.group("#{parallax_data.name} - translate")
      parallax_layer  = Render.group("#{parallax_data.name}")

      parallax_layer.parallax = true

      scale_layer.add(translate_layer)
      translate_layer.add(parallax_layer)

      @parallax_scale_layers.push(scale_layer)
      @parallax_translate_layers.push(translate_layer)
      @parallax_layers.push(parallax_layer)

  assemble_layers: ->
    ### Structure is like this
    Root
     - Sky
     - n Scale > Translate > Parallax layers with frontlayer="false"
     - Scale
       -> Translate
         -> background-blocks (walls, front)
         -> walls
         -> static-background
         -> static-level
         -> static-foreground
     - n Scale > Translate > Parallax layers with frontlayer="true"
    ###

    for parallax, i in @list
      if !parallax.frontlayer
        @level.stage.add(@parallax_scale_layers[i])

    @level.stage.add(@scale_layer)
    @scale_layer.add(@translate_layer)
    @background_blocks.add(@background_walls)
    @background_blocks.add(@background_front)
    @translate_layer.add(@background_blocks)
    @translate_layer.add(@walls)
    @translate_layer.add(@static_background)
    @translate_layer.add(@static_level)
    @translate_layer.add(@static_foreground)

    for parallax, i in @list
      if parallax.frontlayer
        @level.stage.add(@parallax_scale_layers[i])

  layer_for_block: (block) ->
    if block.position.background
      @background_front
    else if block.position.islayer
      if block.position.layerid != undefined
        @parallax_layers[block.position.layerid]
      else
        @static_foreground
    else
      @static_level

  # 2.5D blocks: depth (pixels, negative = behind the level plane) of the moto
  # and of the sprites of entities, inside the thickness of the blocks. The moto
  # and z = 0 entities (strawberries, wreckers, ...) are in the middle, background
  # entities (z < 0) further back and foreground ones (z > 0) closer to the front,
  # so turning the camera shows them on the top of the ground, around the moto.
  ENTITY_DEPTHS = { background: 0.85, level: 0.5, foreground: 0.15 } # fraction of the thickness

  entity_depth: (z = 0) ->
    return 0 unless @occlusion()
    fraction = if z < 0 then ENTITY_DEPTHS.background else if z > 0 then ENTITY_DEPTHS.foreground else ENTITY_DEPTHS.level
    -fraction * Constants.extrude.depth

  # Group of the side walls of a 2.5D block
  walls_for_block: (block) ->
    if block.position.background then @background_walls else @walls

  # 2.5D: blocks with background="true" (and the layers moving with the level,
  # behind it) are just behind the blocks of the level
  # (Constants.extrude.background), so turning the camera separates them from
  # the ground. They overlap the back of the level blocks a little, so that no
  # gap shows where they touch. A compensating scale around the camera target
  # keeps them exactly where they were at rest (like the parallax layers).
  BACKGROUND_OVERLAP = 4 # pixels

  update_background_depth: (target) ->
    depth = @background_transform()
    return unless depth

    @background_blocks.set_depth(depth.z)
    @background_blocks.set_scale(depth.scale, depth.scale)
    @background_blocks.set_position(target.x * (1 - depth.scale), target.y * (1 - depth.scale))

  # { z, scale } of the background blocks: just behind the level blocks, with a
  # scale compensating the perspective of the current camera (also when the
  # field of view widens with speed), so that they always meet the level blocks
  # where they did at rest. Undefined when not in 2.5D.
  background_transform: ->
    depth = @background_depth()
    return unless depth

    distance = @level.camera.current_view_distance()
    { z: -depth, scale: (distance + depth) / distance }

  # Parallax layers moving exactly with the level and drawn behind it (ex. the
  # dark walls of the caves of 7388) are background scenery too: 2.5D places
  # them like the blocks with background="true"
  background_layer: (parallax) ->
    !parallax.frontlayer && parallax.x == 1 && parallax.y == 1 && @background_depth() > 0

  background_depth: ->
    return 0 unless Constants.extrude.background && @level.blocks.extrusion_enabled()
    Math.max(0, Constants.extrude.depth - BACKGROUND_OVERLAP)

  # Moto and sprites inside 2.5D blocks, hidden by the blocks in front of them
  occlusion: ->
    !!(Constants.extrude.entities && @level.blocks.extrusion_enabled())

  update: ->
