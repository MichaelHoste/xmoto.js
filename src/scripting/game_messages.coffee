# Messages of the scripts (Game.Message), like X-Moto's GameMessage
# (Scene::gameMessage/updateGameMessages, GameRenderer::_RenderGameMessages):
# centered text, under the middle of the screen, that fades out after its
# duration (in hundredths).
class GameMessages

  constructor: (level) ->
    @level    = level
    @messages = []

  # Scene::gameMessage: one message per line, except a "once" message (all
  # its lines in one message, replaced by the next "once" message)
  add: (text, duration, once = false) ->
    return if text == ''
    scene = @level.scene

    if once
      message = (m for m in @messages when m.once)[0]
      if message
        message.text        = text
        message.remove_time = scene.time + duration
        message.alpha       = 255
        message.graphics?.text = text
      else
        @messages.push({ text: text, remove_time: scene.time + duration, alpha: 255, position: null, velocity: 0, once: true })
      @update()
      return

    for line in String(text).split("\n")
      @messages.push(
        text:        line
        remove_time: scene.time + duration
        alpha:       255
        position:    null
        velocity:    0
      )

    @update()

  clear: ->
    for message in @messages
      message.remove_time = 0
    @update()

  # A new level starts: no message
  remove_all: ->
    @remove(message) for message in @messages
    @messages = []

  # Every step: fade out, and move to their place (Scene::updateGameMessages)
  update: ->
    time = @level.scene.time
    i    = 0

    while i < @messages.length
      message = @messages[i]
      if time > message.remove_time
        message.alpha -= 2
        if message.alpha <= 0
          @remove(message)
          @messages.splice(i, 1)
          continue

      target = 0.5 - (@messages.length * 0.05) / 2.0 + 0.049 * i

      if !message.position?
        message.position = target
      else if Math.abs(target - message.position) >= 0.001
        message.velocity += (target - message.position) * 0.0005
        message.position += message.velocity

      i++

  remove: (message) ->
    if message.graphics
      message.graphics.parent?.removeChild(message.graphics)
      message.graphics.destroy()

  # Every frame
  render: ->
    options = @level.options

    for message in @messages
      if !message.graphics
        message.graphics = new PIXI.Text({
          text: message.text
          style:
            fontFamily: 'Verdana, Geneva, sans-serif'
            fontSize:   Math.round(18 * options.height / 600)
            fill:       0xFFFFFF
            dropShadow: { color: 0x000000, blur: 2, distance: 1, alpha: 0.8 }
        })
        message.graphics.anchor.set(0.5, 0)
        @level.stage.addChild(message.graphics)

      message.graphics.x     = options.width / 2
      message.graphics.y     = message.position * options.height + options.height / 5
      message.graphics.alpha = Math.max(0, message.alpha) / 255


# Arrow shown by the scripts (Game.PlaceInGameArrow, PlaceScreenArrow, HideArrow),
# like GameRenderer::_RenderGameMessages: 100px wide, on a point of the level
# (at a fixed zoom of 60px per meter) or of the screen (800x600 coordinates).
class ScriptArrow

  ZOOM = 60.0
  SIZE = 50.0

  constructor: (level) ->
    @level = level
    @mode  = 0 # 0: hidden, 1: in the level, 2: on the screen

  place_in_game: (x, y, angle) ->
    @mode  = 1
    @x     = x
    @y     = y
    @angle = angle

  place_on_screen: (x, y, angle) ->
    @mode  = 2
    @x     = x
    @y     = y
    @angle = angle

  hide: ->
    @mode = 0

  render: ->
    if !@quad
      texture = PIXI.Texture.from(@level.assets.get_url('Arrow.png'))
      @quad   = new TexturedQuad(texture, @level.stage, 'script arrow')

    @quad.set_visible(@mode != 0)
    return if @mode == 0

    options = @level.options
    ratio   = options.height / 600

    if @mode == 1
      camera = @level.camera.target()
      cx     = options.width  / 2 + (@x - camera.x) * ZOOM * ratio
      cy     = options.height / 2 - (@y - camera.y) * ZOOM * ratio
    else
      cx = options.width  * @x / 800.0
      cy = options.height * @y / 600.0

    # Vector2f::rotateXY (in screen coordinates, Y-down)
    corner = (degrees) =>
      rad = (degrees + @angle) * Math.PI / 180
      { x: cx + Math.cos(rad) * SIZE * ratio, y: -(cy + Math.sin(rad) * SIZE * ratio) }

    # _RenderAlphaBlendedSectionSP(p1, p2, p3, p4) -> drawImage(p4, p3, p2, p1)
    @quad.set(corner(270), corner(180), corner(90), corner(0))
