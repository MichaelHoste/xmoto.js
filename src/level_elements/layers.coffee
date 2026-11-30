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
    @depth_groups              = [] # entities inside the thickness of 2.5D blocks (see entity_group)

  parse: (xml) ->
    xml_layers = $(xml).find('layeroffsets layeroffset')

    for xml_layer, i in xml_layers
      layer =
        x:          parseFloat($(xml_layer).attr('x'))
        y:          parseFloat($(xml_layer).attr('y'))
        frontlayer: $(xml_layer).attr('frontlayer') == 'true'

      layer.name = $(xml_layer).attr('name') || "parallax-#{if layer.frontlayer then 'front' else 'back'}-#{i}"

      # A layer moving exactly with the level is drawing on the level plane (in
      # front of the level or behind it): it's placed in the level group itself
      layer.level_plane = layer.x == 1 && layer.y == 1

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
    @back              = Render.group('back')       # behind the level: 2.5D, at the back of the thickness of the blocks
    @background_blocks = Render.group('background blocks') # blocks with background="true"
    @walls             = Render.group('walls')      # side walls of 2.5D blocks: behind every front face
    @static_background = Render.group('background') # entity.z < 0
    @static_level      = Render.group('level')      # entity.z = 0 or blocks with classic blocks
    @static_foreground = Render.group('foreground') # entity.z > 0 or blocks with islayer="true" and no layerid

  init_parallax_layers: ->
    for parallax_data in @list
      scale_layer     = Render.group("#{parallax_data.name} - scale")
      translate_layer = Render.group("#{parallax_data.name} - translate")
      parallax_layer  = Render.group("#{parallax_data.name}")

      parallax_layer.parallax = true # (no relief, no 2.5D walls: drawings, not blocks of the level)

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
         -> back
           -> layers moving with the level, with frontlayer="false"
           -> background-blocks
         -> walls (2.5D)
         -> static-background
         -> static-level
         -> static-foreground
         -> layers moving with the level, with frontlayer="true"
     - n Scale > Translate > Parallax layers with frontlayer="true"

    2.5D: only the blocks of the level have a thickness. What's drawn behind
    the level (layers moving exactly with it, background blocks) stays flat at
    the back of that thickness, behind the moto and the sprites, and what's
    drawn in front of it (layers moving with it, foreground blocks) stays flat
    on the front plane. Both keep the 2D draw order.
    ###

    for parallax, i in @list
      if !parallax.frontlayer && !parallax.level_plane
        @level.stage.add(@parallax_scale_layers[i])

    @level.stage.add(@scale_layer)
    @scale_layer.add(@translate_layer)
    for parallax, i in @list when !parallax.frontlayer && parallax.level_plane
      @back.add(@parallax_layers[i])
    @back.add(@background_blocks)
    @translate_layer.add(@back)
    @translate_layer.add(@walls)
    @translate_layer.add(@static_background)
    @translate_layer.add(@static_level)
    @translate_layer.add(@static_foreground)
    for parallax, i in @list when parallax.frontlayer && parallax.level_plane
      @translate_layer.add(@parallax_layers[i])

    for parallax, i in @list
      if parallax.frontlayer && !parallax.level_plane
        @level.stage.add(@parallax_scale_layers[i])

    # At the back of the thickness, compensated like the entities (see update_depth)
    if @level.blocks.extrusion_enabled()
      @back.depth = Constants.extrude.depth
      @depth_groups.push(@back)

  layer_for_block: (block) ->
    if block.position.background
      @background_blocks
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

  # Group of `container` where entities at depth `z` (sprites, moto, dust, dirt)
  # are added: inside the thickness of the 2.5D blocks, with a scale
  # compensating the perspective (see update_depth), so that they
  # move exactly with the blocks when the camera moves, like at rest. The
  # container itself when not in 2.5D.
  entity_group: (container, z = 0) ->
    depth = -@entity_depth(z)
    return container unless depth > 0

    container.depth_groups ?= {}
    unless container.depth_groups[depth]
      group = container.depth_groups[depth] = Render.group("#{container.label} (#{depth} px back)")
      group.depth = depth
      container.add(group) # (drawn after what's already in the container, like the nodes it holds)
      @depth_groups.push(group)
    container.depth_groups[depth]

  # Entities inside the thickness of the blocks, and what's drawn behind the level
  # at the back of it (see assemble_layers): each group `depth` pixels behind
  # the level plane, scaled around the camera target to compensate the
  # perspective of the current camera (also when the field of view widens with
  # speed), so that they stay where they were at rest
  update_depth: (target) ->
    distance = @level.camera.current_view_distance()

    for group in @depth_groups
      scale = (distance + group.depth) / distance
      group.set_depth(-group.depth)
      group.set_scale(scale, scale)
      group.set_position(target.x * (1 - scale), target.y * (1 - scale))

  # Moto and sprites inside 2.5D blocks, hidden by the blocks in front of them
  occlusion: ->
    !!(Constants.extrude.entities && @level.blocks.extrusion_enabled())

  update: ->
