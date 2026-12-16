class Assets

  constructor: (level) ->
    @level   = level
    @options = level.options

    @data_path = @options.data_path
    @theme     = undefined

    @textures = [] # texture list
    @anims    = [] # anim list
    @effects  = [] # effect list (edge etc.)
    @sounds   = [] # Sound effects needed on every level
    @moto     = [] # moto list
    @misc     = [] # other textures (arrow of the scripts)
    @fonts    = [] # fonts (time panel)

    @resources = {}

  parse_theme: (callback) ->
    @theme = new Theme("#{@data_path}/Themes/modern.xml", callback)

  load: (callback) ->
    items = []
    for item in @textures
      items.push(
        id:  item
        src: "#{@data_path}/Textures/Textures/#{item}"
      )
    for item in @anims
      items.push(
        id:  item
        src: "#{@data_path}/Textures/Anims/#{item}"
      )
    for item in @effects
      items.push(
        id:  item
        src: "#{@data_path}/Textures/Effects/#{item}"
      )
    for item in @sounds
      items.push(
        id: item,
        src: "#{@data_path}/Sounds/#{item}"
      )
    for item in @moto
      items.push(
        id:  item
        src: "#{@data_path}/Textures/Riders/#{item}"
      )
    for item in @misc
      items.push(
        id:  item
        src: "#{@data_path}/Textures/Misc/#{item}"
      )
    for item in @fonts
      items.push(
        id:  item
        src: "#{@data_path}/Textures/Fonts/#{item}"
      )

    items = _.uniqBy(items, 'id');
    urls  = _.map(items, (item) -> item.src)

    PIXI.Assets.load(urls).then( =>
      for item in items
        @resources[item.id] = { url: item.src }

      callback()
    )

  # Get an asset by its name ("id")
  get: (name) ->
    @resources[name].data

  get_url: (name) ->
    @resources[name].url
