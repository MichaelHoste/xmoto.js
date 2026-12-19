# The messages of the game, like X-Moto's GameMessage (Scene::gameMessage,
# packGameMessages, updateGameMessages, GameRenderer::_RenderGameMessages):
#
# - the messages created less than 0.4s apart are packed in one (their lines
#   one under the other), a "once" message is replaced by the next one;
# - they stay their duration (in hundredths), then fade out; they move to
#   their place (stacked, around the middle of the screen) with a spring;
# - medium font, lines centered, white with a black copy one pixel up-left.
#   The messages of the script ('scripted', Game.Message) are under the
#   middle, on a black box at half the alpha, under the dark screen of a
#   death; the messages of the game ('game': after a death, the script
#   errors) are higher, without box, above it;
# - the time difference at a strawberry ('time', tinted) isn't in the list
#   (it would move the others): alone in its place, the next one replaces it.
class GameMessages

  PACK_TIME     = 40    # GAMEMESSAGES_PACKTIME
  LINE_GAP      = 2     # UTF8_INTERLINE_SPACE
  TIME_POSITION = 0.475 # (the time difference: X-Moto's place of a message alone, 0.5 - 0.05 / 2)

  # Font sizes (px): X-Moto's medium font, the time difference smaller. A
  # phone (~360px high, not 600): smaller, its lines stacked in pixels
  # (X-Moto's 0.049 of the height, 17.6px there, is less than a line) and
  # the messages of the script less low (X-Moto's height / 5 under the
  # middle is where a phone has its touch controls)
  SIZES =
    desktop: { text: 22, time: 18 }
    mobile:  { text: 16, time: 15 }
  MOBILE_LINE = 21 # (px: a line of 16px and its gap)
  MOBILE_DOWN = 7  # (the messages of the script: under the middle by the height / 7)

  constructor: (level) ->
    @level    = level
    @messages = []
    @time     = null # (the time difference: apart from the list)

  # Scene::gameMessage: one message per line (packed again just after), except
  # a "once" message (replaced by the next "once" message). color: the text is
  # white in X-Moto (the time difference with the ghosts is tinted here:
  # GameScene#show_ghost_time_diff)
  add: (text, duration, once = false, type = 'game', color = 0xFFFFFF) ->
    return if text == ''
    time = @level.scene.time

    if type == 'time'
      @time ?= Object.assign(@new_message(text, 0, true, type), { position: TIME_POSITION })
      Object.assign(@time, { text: text, color: color, remove_time: time + duration, alpha: 255 })
      return

    if once
      message = (m for m in @messages when m.once)[0]
      if message
        message.text        = text # (only the text, to replay a "once" message)
        message.remove_time = time + duration
        message.alpha       = 255
        message.type        = type
        message.color       = color
      else
        @messages.push(@new_message(text, time + duration, true, type, color))
    else
      for line in String(text).split("\n")
        @messages.push(@new_message(line, time + duration, false, type, color))

    @pack()
    @update()

  new_message: (text, remove_time, once, type, color = 0xFFFFFF) ->
    { text: text, remove_time: remove_time, alpha: 255, once: once, type: type, color: color, new: true, position: 0, velocity: 0, lines: 1 }

  # Scene::packGameMessages: the messages that come shortly one after the other
  # are put in one
  pack: ->
    i = @messages.length - 1
    while i > 0
      a = @messages[i - 1]
      b = @messages[i]
      if b.remove_time - a.remove_time < PACK_TIME && b.remove_time != 0 &&
         b.type == a.type && b.once == a.once && b.alpha == a.alpha
        a.text       += "\n" + b.text
        a.remove_time = b.remove_time
        @remove(b)
        @messages.splice(i, 1)
      i--

    message.lines = message.text.split("\n").length for message in @messages
    return

  # Scene::clearGameMessages
  clear: ->
    message.remove_time = 0 for message in @messages
    @time?.remove_time = 0
    return

  # A new level starts: no message
  remove_all: ->
    @remove(message) for message in @messages
    @remove(@time) if @time
    @messages = []
    @time     = null

  # Every step (Scene::updateGameMessages): fade out, and move to their place
  # (after a message is removed, X-Moto updates the previous one again, and
  # stops if it was the first one)
  update: ->
    time = @level.scene.time
    i    = 0

    while i >= 0 && i < @messages.length
      message = @messages[i]
      if !@fade(message, time)
        @messages.splice(i, 1)
        i--
        continue

      row = 0
      row += @messages[j].lines for j in [0...i]
      line   = @line_height()
      target = 0.5 - (@messages.length * line * 0.05 / 0.049) / 2.0 + line * row

      if message.new
        message.velocity = 0
        message.position = target
        message.new      = false
      else if Math.abs(target - message.position) >= 0.001
        message.velocity += (target - message.position) * 0.0005
        message.position += message.velocity

      i++

    @time = null if @time && !@fade(@time, time)
    return

  # After its duration a message fades out (false: it's gone)
  fade: (message, time) ->
    message.alpha -= 2 if time > message.remove_time
    return true if message.alpha > 0
    @remove(message)
    false

  # The height of a line, in parts of the height of the screen
  line_height: ->
    if @level.options.mobile then MOBILE_LINE / @level.options.height else 0.049

  remove: (message) ->
    if message.graphics
      message.graphics.parent?.removeChild(message.graphics)
      message.graphics.destroy({ children: true })
      message.graphics = null

  # Every frame
  render: ->
    @draw(message) for message in @messages
    @draw(@time) if @time
    return

  draw: (message) ->
    options = @level.options
    @build(message) if !message.graphics || message.graphics.source_text != message.text || message.graphics.source_color != message.color

    g = message.graphics
    @place(g, message.type) if g.parent != @level.stage
    width  = g.label_text.width
    height = g.label_text.height
    x = Math.trunc(options.width / 2 - width / 2)
    y = if message.type == 'scripted'
      Math.trunc(message.position * options.height + options.height / (if options.mobile then MOBILE_DOWN else 5))
    else
      Math.trunc(message.position * options.height)

    g.position.set(x, y)
    alpha = Math.max(0, message.alpha) / 255
    g.label_shadow.alpha = alpha
    g.label_text.alpha   = alpha

    # (drawn opaque again only when its size changes, its opacity is the one
    # of the object: a box drawn at every frame is sent again to the graphics
    # chip at every frame)
    if g.box
      if g.box_width != width || g.box_height != height
        g.box_width  = width
        g.box_height = height
        g.box.clear()
        g.box.rect(-15, -1, width + 30, height + 3).fill(0x000000)
      g.box.alpha = Math.trunc(Math.max(0, message.alpha) / 2) / 255
    return

  # The messages of the script under the dark screen of a death, the others
  # above it (_RenderGameMessages before and after _RenderScreenShadow)
  place: (graphics, type) ->
    stage = @level.stage
    shade = @level.camera.shade
    if type == 'scripted' && shade?.parent == stage
      stage.addChildAt(graphics, stage.getChildIndex(shade))
    else
      stage.addChild(graphics)

  # The text (and its box): a black copy, the white text one pixel down-right
  build: (message) ->
    @remove(message)
    sizes = SIZES[if @level.options.mobile then 'mobile' else 'desktop']
    style =
      fontFamily: 'DejaVuSans, DejaVu Sans, Verdana, sans-serif'
      fontSize:   if message.type == 'time' then sizes.time else sizes.text
      align:      'center'
      leading:    LINE_GAP

    # (a colored text, readable on any background: a thin dark outline)
    style.stroke = { color: 0x000000, width: 2.5, join: 'round' } if message.color != 0xFFFFFF

    g = new PIXI.Container()
    g.source_text  = message.text
    g.source_color = message.color
    g.box  = if message.type == 'scripted' then new PIXI.Graphics() else null
    g.label_shadow = new PIXI.Text({ text: message.text, style: Object.assign({}, style, { fill: 0x000000 }) })
    g.label_text   = new PIXI.Text({ text: message.text, style: Object.assign({}, style, { fill: message.color }) })
    g.label_text.position.set(1, 1)
    g.addChild(g.box) if g.box
    g.addChild(g.label_shadow)
    g.addChild(g.label_text)
    message.graphics = g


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
