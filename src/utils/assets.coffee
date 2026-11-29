class Assets

  # Images are kept between levels (url => Promise of HTMLImageElement),
  # so switching level doesn't download the same textures again.
  @images: {}

  constructor: ->
    @theme = undefined

    @textures = [] # texture list
    @anims    = [] # anim list
    @effects  = [] # effect list (edge etc.)
    @sounds   = [] # Sound effects needed on every level
    @moto     = [] # moto list

    @resources = {}

  parse_theme: (callback) ->
    @theme = new Theme("modern.xml", callback)

  load: (callback) ->
    items = []
    for item in @textures
      items.push(
        id:  item
        src: "/data/Textures/Textures/#{item}"
      )
    for item in @anims
      items.push(
        id:  item
        src: "/data/Textures/Anims/#{item}"
      )
    for item in @effects
      items.push(
        id:  item
        src: "/data/Textures/Effects/#{item}"
      )
    for item in @sounds
      items.push(
        id:    item,
        src:   "/data/Sounds/#{item}"
        sound: true
      )
    for item in @moto
      items.push(
        id:  item
        src: "/data/Textures/Riders/#{item}"
      )

    items = _.uniqBy(items, 'id')

    promises = for item in items
      if item.sound then @load_sound(item) else @load_image(item)

    Promise.all(promises).then( -> callback())

  # Sounds are played by name without extension: Sounds.play('PickUpStrawberry')
  load_sound: (item) ->
    name = item.id.replace(/\.[^.]+$/, '')
    @resources[item.id] = { url: item.src }

    SoundPlayer.load(name, item.src)

  load_image: (item) ->
    Assets.images[item.src] ?= do ->
      image     = new Image()
      image.src = item.src
      image.decode().then(-> image)

    Assets.images[item.src].then((image) =>
      @resources[item.id] = { url: item.src, image: image }

      # Transitional (PixiJS): make `PIXI.Texture.from(url)` find the image
      PIXI.Cache.set(item.src, PIXI.Texture.from(image)) if !PIXI.Cache.has(item.src)
    )

  # Get an image by its name ("id")
  get: (name) ->
    @resources[name].image

  get_url: (name) ->
    @resources[name].url
