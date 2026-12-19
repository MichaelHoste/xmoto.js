# Time of the game drawn in the canvas, like X-Moto's GameRenderer::renderTimePanel:
# top left corner, medium font (DejaVu Sans, 22px), white with a black copy
# one pixel up-left ("shadow effect"), "mm:ss:cc". The time of the bike
# followed by the camera stops when it dies or finishes.
# On its right, the strawberries left (GameRenderer::_RenderGameStatus).
# Under it, in the small font (StateScene::setScoresTimes): the best time of
# the player (LocalRecords; X-Moto shows "best of all the profiles / best of
# the profile": one player here, so once) and the world record
# (options.world_record).
#
# The time changes at every frame: it's drawn with a bitmap font (its
# characters drawn once in a texture, then only placed). A PIXI.Text would be
# drawn again on a canvas and sent to the graphics chip at each frame, twice
# (the text and its shadow): it doubled the time of a render. The other texts
# change rarely: PIXI.Text.
class TimePanel

  HIGHSCORE_NONE = '--:--:--' # GAMETEXT_HIGHSCORE_NONE (X-Moto 0.6.3; "--:--" in the later sources)
  ROOM_NAME      = 'WR'    # the room of the world records

  FONT_SIZE       = 22
  SMALL_FONT_SIZE = 14
  RECORD_WIDTH    = 0.45 # (the line of the world record: its player is cut at this part of the width of the screen)
  MARGIN          = 8  # px from the corner (X-Moto draws at 0, 0: here, the
                       # border of the page or of the screen is too close)

  # Square of the strawberries left ("dude::where are these values from ???")
  STATUS_X1 = 125
  STATUS_Y1 = 2
  STATUS_X2 = 100
  STATUS_Y2 = 27

  constructor: (level) ->
    @level = level

  load_assets: ->
    @level.assets.fonts.push('DejaVuSans.ttf')

    for name in ['Strawberry', 'Flower']
      @level.assets.anims.push(file) for file in @sprite_files(@sprite_params(name))

  init: ->
    style =
      fontFamily: 'DejaVuSans, DejaVu Sans, Verdana, sans-serif'
      fontSize:   FONT_SIZE

    # (the bitmap font of the time: white, the shadow is tinted black)
    font    = @time_font(style)
    @shadow = new PIXI.BitmapText({ text: '', style: { fontFamily: font, fontSize: FONT_SIZE } })
    @text   = new PIXI.BitmapText({ text: '', style: { fontFamily: font, fontSize: FONT_SIZE } })
    @shadow.tint = 0x000000
    @shadow.position.set(0, 0)
    @text  .position.set(1, 1)

    @container = new PIXI.Container()
    @container.position.set(MARGIN, MARGIN)
    @container.addChild(@shadow)
    @container.addChild(@text)

    small_style   = Object.assign({}, style, { fontSize: SMALL_FONT_SIZE })
    @best_times   = @shadowed_text(small_style, 28)
    @world_record = @shadowed_text(small_style, 48)

    @init_status(style)

  # The bitmap font of the time ("mm:ss:cc" and "--:--:--"), at the resolution
  # of the renderer (a phone: 2 pixels per pixel, sharp), installed once
  time_font: (style) ->
    resolution = @level.renderer?.resolution || 1
    name       = "xmoto-time-#{resolution}"
    if !PIXI.Cache.has("#{name}-bitmap")
      PIXI.BitmapFont.install({ name: name, style: Object.assign({ fill: 0xFFFFFF }, style), chars: '0123456789:-', resolution: resolution })
    name

  # White with a black copy one pixel up-left, at y (printString with the
  # shadow effect)
  shadowed_text: (style, y) ->
    shadow = new PIXI.Text({ text: '', style: Object.assign({}, style, { fill: 0x000000 }) })
    text   = new PIXI.Text({ text: '', style: Object.assign({}, style, { fill: 0xFFFFFF }) })
    shadow.position.set(0, y)
    text  .position.set(1, y + 1)
    @container.addChild(shadow)
    @container.addChild(text)
    { shadow: shadow, text: text }

  set_text: (item, value) ->
    return if item.text.text == value
    item.shadow.text = value
    item.text.text   = value

  # The best time of the player and the world record (GameApp::getWorldRecord)
  render_scores: ->
    best = if @level.personal_best? then TimePanel.format(@level.personal_best) else HIGHSCORE_NONE
    @set_text(@best_times, best)

    record = @level.options.world_record
    if !record
      @set_text(@world_record, "#{HIGHSCORE_NONE}: #{ROOM_NAME}")
      return

    # (a long name of player is cut, "…", at 45% of the width of the screen:
    # once, when the record or the width changes)
    return if record == @record_shown && @level.options.width == @record_width
    @record_shown = record
    @record_width = @level.options.width
    label  = (player) -> "#{TimePanel.format(record.time)}: #{ROOM_NAME} (#{player})"
    player = record.player
    @set_text(@world_record, label(player))
    while @world_record.text.width > @level.options.width * RECORD_WIDTH && player.length > 1
      player = player.slice(0, -1)
      @set_text(@world_record, label("#{player.trimEnd()}…"))

  # The animated strawberry of the level (Level::strawberrySprite), the
  # flower (Level::flowerSprite) when they are all taken, and the number
  # left: small font, yellow, centered on the sprite
  init_status: (style) ->
    @strawberry = @status_sprite(@sprite_params('Strawberry'))
    @flower     = @status_sprite(@sprite_params('Flower'))
    @count      = new PIXI.Text({ text: '', style: Object.assign({}, style, { fill: 0xFFFF00, fontSize: SMALL_FONT_SIZE }) })

    for item in [@strawberry, @flower, @count] when item
      @container.addChild(item)

  status_sprite: (params) ->
    return null if !params

    files    = @sprite_files(params)
    textures = (PIXI.Texture.from(@level.assets.get_url(file)) for file in files)
    return null if textures.length == 0

    sprite           = new PIXI.AnimatedSprite({ textures: textures, autoUpdate: false })
    sprite.params    = params
    sprite.blendMode = params.blendmode
    sprite.position.set(STATUS_X2, STATUS_Y1)
    sprite.width     = STATUS_X1 - STATUS_X2
    sprite.height    = STATUS_Y2 - STATUS_Y1
    sprite.visible   = false
    sprite

  # Sprite of the theme with the replacements of the level (theme_replacements)
  sprite_params: (name) ->
    name = @level.replacements.sprites[name] || name
    @level.assets.theme.sprite_params(name)

  sprite_files: (params) ->
    return [] if !params

    if params.frames_count > 0
      for i in [0...params.frames_count]
        "#{params.file_base}#{(i/100.0).toFixed(2).toString().substring(2)}.#{params.file_extension}"
    else if params.file
      [params.file]
    else
      []

  # Every frame, above everything else
  render: ->
    stage = @level.stage
    stage.addChild(@container) if @container.parent != stage || stage.children[stage.children.length - 1] != @container

    value = TimePanel.format(@time())
    if @text.text != value
      @shadow.text = value
      @text.text   = value

    @render_status()
    @render_scores()

  render_status: ->
    left   = @level.scene.remaining_strawberries() # Level::countToTakeEntities
    sprite = if left > 0 then @strawberry else @flower

    for item in [@strawberry, @flower] when item
      item.visible = item == sprite

    if sprite
      frame = @level.animations.frame(sprite.params) # (the same frame as the entities)
      sprite.currentFrame = frame if frame != sprite.currentFrame

    text = if left > 0 then String(left) else ''
    if @count.text != text
      @count.text = text
      @count.position.set(
        Math.trunc((STATUS_X1 + STATUS_X2) / 2 - @count.width  / 2),
        Math.trunc((STATUS_Y1 + STATUS_Y2) / 2 - @count.height / 2)
      )

  time: ->
    moto = @level.camera.active_object()
    if moto && (moto.dead || moto.finished) && moto.end_time?
      moto.end_time
    else
      @level.scene.time

  # formatTime (helpers/Text.cpp): hundredths => "mm:ss:cc", like X-Moto 0.6.3
  # ("%02d:%02d:%02d"; "mm:ss.cc" in the later sources)
  @format: (time) ->
    minutes  = Math.floor(time / 6000)
    seconds  = Math.floor((time - minutes * 6000) / 100)
    cents    = time - minutes * 6000 - seconds * 100
    pad      = (n) -> String(n).padStart(2, '0')

    "#{pad(minutes)}:#{pad(seconds)}:#{pad(cents)}"
