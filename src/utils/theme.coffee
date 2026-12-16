class Theme

  constructor: (path, callback) ->
    @path     = path
    @callback = callback

    @sprites  = {} # in /Anims/    folder
    @edges    = {} # in /Effects/  folder
    @textures = {} # in /Textures/ folder
    @sounds   = {} # in /Sounds/   folder
    @musics   = {} # in /Musics/   folder

    $.ajax({
      type:     "GET",
      url:      path,
      dataType: "xml",
      cache:    false # Never keep theme in cache
      success:  @load_theme
      context:  @
    })

  load_theme: (xml) ->
    xml_sprites = $(xml).find('sprite')

    for xml_sprite in xml_sprites
      name = $(xml_sprite).attr('name').toLowerCase()

      if $(xml_sprite).attr('type') == 'Entity'
        # No collision between animated and non-animated entities (see Textures below)
        @sprites[name] =
          file:           $(xml_sprite).attr('file')
          file_base:      $(xml_sprite).attr('fileBase')
          file_extension: $(xml_sprite).attr('fileExtension')
          size:
            width:  parseFloat($(xml_sprite).attr('width'))
            height: parseFloat($(xml_sprite).attr('height'))
          center:
            x: parseFloat($(xml_sprite).attr('centerX'))
            y: parseFloat($(xml_sprite).attr('centerY'))
          frames_count: $(xml_sprite).find('frame').length
          delay: parseFloat($(xml_sprite).attr('delay'))
          blendmode: $(xml_sprite).attr('blendmode') || 'normal' # YellowFlare has 'add' in theme

      else if $(xml_sprite).attr('type') == 'EdgeEffect'
        @edges[name] =
          file:  $(xml_sprite).attr('file')
          scale: parseFloat($(xml_sprite).attr('scale'))
          depth: parseFloat($(xml_sprite).attr('depth'))
          color: # default if not overriden by edge materials
            r: 255
            g: 255
            b: 255
            a: 255

      else if $(xml_sprite).attr('type') == 'Texture'
        # The same texture sometimes exists as both animated an non-animated (like "Lava", "Water1", "Water2", ...)
        # => We load both and prefix with the animated with "animated_"
        animated = $(xml_sprite).find('frame').length > 1

        texture =
          file:           $(xml_sprite).attr('file')
          file_base:      $(xml_sprite).attr('fileBase')
          file_extension: $(xml_sprite).attr('fileExtension')
          frames_count:   $(xml_sprite).find('frame').length
          delay:          parseFloat($(xml_sprite).attr('delay'))

        if animated
          @textures["animated_#{name}"] = texture
        else
          @textures[name] = texture

    xml_sounds = $(xml).find('sound')

    for xml_sound in xml_sounds
      name = $(xml_sound).attr('name').toLowerCase()

      @sounds[name] =
        file:  $(xml_sound).attr('file')

    for xml_music in $(xml).find('music')
      @musics[$(xml_music).attr('name').toLowerCase()] =
        file: $(xml_music).attr('file')

    @callback()

  music_params: (name) ->
    @musics[name.toLowerCase()]

  sprite_params: (name) ->
    @sprites[name.toLowerCase()]

  edge_params: (name) ->
    @edges[name.toLowerCase()]

  # We always return the animated first
  texture_params: (name) ->
    @textures["animated_#{name.toLowerCase()}"] || @textures[name.toLowerCase()]

  sound_params: (name) ->
    @sounds[name.toLowerCase()]
